require 'mini_magick'
require 'open3'
require 'tmpdir'

# Thin wrapper over the S3 raw-ingestion area. Every key lives under ROOT.
class ScanStorage
  ROOT = 'raw_scans'.freeze
  SCAN_EXTS = %w[jpg jpeg png tif tiff pdf docx].freeze # docx: OCRed text accompanying the scans
  IMAGE_EXTS = %w[jpg jpeg png tif tiff].freeze
  SPLIT_RESOLUTION = 200 # DPI of the page images rendered from a PDF
  SPLIT_LOCK_TIMEOUT = 30 # seconds to wait for another split into the same folder

  class SplitError < StandardError; end

  class << self
    # Dev and test use local disk; set SCAN_STORAGE=s3 (or =disk) to override.
    def backend
      @backend ||= begin
        kind = ENV['SCAN_STORAGE'].presence || (Rails.env.production? ? 's3' : 'disk')
        case kind
        when 's3' then ScanStorage::S3Backend.new
        when 'disk' then ScanStorage::DiskBackend.new
        else raise ArgumentError, "Unsupported SCAN_STORAGE #{kind.inspect} (expected 's3' or 'disk')"
        end
      end
    end

    attr_writer :backend

    # Kept for specs that stub the AWS client.
    def client=(client)
      @backend = client && ScanStorage::S3Backend.new(client)
    end

    def folder_prefix(name)
      "#{ROOT}/#{name}/"
    end

    def key_for(folder, filename)
      "#{folder_prefix(folder)}#{filename}"
    end

    def scan_file?(key)
      SCAN_EXTS.include?(File.extname(key).delete('.').downcase)
    end

    def tiff_file?(key)
      %w[tif tiff].include?(File.extname(key).delete('.').downcase)
    end

    def pdf_file?(key)
      File.extname(key).delete('.').casecmp?('pdf')
    end

    def docx_file?(key)
      File.extname(key).delete('.').casecmp?('docx')
    end

    def image_file?(key)
      IMAGE_EXTS.include?(File.extname(key).delete('.').downcase)
    end

    # Every object under the root (or under a given prefix).
    def list_objects(prefix = "#{ROOT}/")
      backend.list(prefix)
    end

    # Direct (non-recursive) scan files of a folder, naturally sorted by file name.
    def list_files(folder)
      prefix = folder_prefix(folder)
      list_objects(prefix).filter_map do |o|
        rel = o[:key].delete_prefix(prefix)
        next if rel.empty? || rel.include?('/') || !scan_file?(rel)

        o.merge(name: rel)
      end.sort_by { |f| natural_key(f[:name]) }
    end

    # Folders (names relative to ROOT) directly holding scan files, each paired with
    # its ancestor folder names: [['עם עובד/A', ['עם עובד']], ...]
    def discover_folders
      folders = list_objects.filter_map do |o|
        rel = o[:key].delete_prefix("#{ROOT}/")
        # A folder marker ('a/b.pdf/') is no scan, though its name may end like one.
        next unless rel.include?('/') && !rel.end_with?('/') && scan_file?(rel)

        File.dirname(rel)
      end.uniq
      folders.map { |f| [f, f.split('/')[0...-1]] }
    end

    # A folder path relative to ROOT ('a/b'): no leading, trailing or doubled slashes, and no
    # segment starting with '.', so it can't escape ROOT or name hidden entries.
    def valid_folder_path?(path)
      path = path.to_s
      path.present? && path.split('/', -1).all? { |seg| seg.present? && !seg.start_with?('.') }
    end

    # Immediate subfolders and files of a folder (blank: ROOT itself), each naturally sorted.
    def browse(folder)
      folder = folder.to_s
      raise ArgumentError, 'invalid folder path' unless folder.empty? || valid_folder_path?(folder)

      found = backend.children(folder.empty? ? "#{ROOT}/" : folder_prefix(folder))
      found.transform_values { |names| names.sort_by { |n| natural_key(n) } }
    end

    def folder_exists?(folder)
      list_objects(folder_prefix(folder)).any?
    end

    # An empty folder, to place uploads under later: S3's zero-byte folder marker object, keyed by the
    # folder's prefix. It holds no scans, so it never becomes a ScanFolder itself.
    def create_folder(folder)
      raise ArgumentError, 'invalid folder path' unless valid_folder_path?(folder)

      backend.put(folder_prefix(folder), StringIO.new(''), 'application/x-directory')
    end

    # True if the folder exists and holds nothing but its own folder marker.
    def empty_folder?(folder)
      objects = list_objects(folder_prefix(folder))
      objects.any? && objects.all? { |o| o[:key] == folder_prefix(folder) }
    end

    # Deletes an empty folder's marker, and only that object: anything uploaded under the folder
    # meanwhile is kept (and keeps the folder in existence).
    def delete_empty_folder(folder)
      raise ArgumentError, 'invalid folder path' unless valid_folder_path?(folder)

      backend.delete(folder_prefix(folder))
    end

    def upload(folder, filename, io, content_type: nil)
      backend.put(key_for(folder, filename), io, content_type)
    end

    def delete_file(folder, filename)
      backend.delete(key_for(folder, filename))
    end

    def delete_folder(folder)
      backend.delete_prefix(folder_prefix(folder))
    end

    # Deletes only the objects directly inside the folder, never those of nested folders (which are
    # separate ScanFolders). Failures propagate, so callers never mark a folder done with files left.
    def delete_direct_files(folder)
      prefix = folder_prefix(folder)
      list_objects(prefix).each do |o|
        backend.delete(o[:key]) unless o[:key].delete_prefix(prefix).include?('/')
      end
    end

    # JPEG rendering (same pixel dimensions) of an image, for formats browsers can't display (TIFF).
    def preview(folder, filename)
      image = MiniMagick::Image.read(read(folder, filename))
      image.format('jpeg', 0)
      image.to_blob
    end

    def read(folder, filename)
      backend.get(key_for(folder, filename))
    end

    # Yields the file, opened from a temp copy bearing its own name (so its type can be detected),
    # without loading it into memory; the copy is removed afterwards.
    def download(folder, filename)
      Dir.mktmpdir('scan') do |dir|
        path = File.join(dir, File.basename(filename))
        backend.download(key_for(folder, filename), path)
        File.open(path, 'rb') { |file| yield file }
      end
    end

    # A URL the browser can fetch the file from.
    def presigned_url(folder, filename, expires_in: 3600)
      backend.url(key_for(folder, filename), expires_in)
    end

    # Absolute path of a disk-backed file (nil for S3); used to serve it.
    def disk_path(folder, filename)
      backend.is_a?(ScanStorage::DiskBackend) ? backend.path_for(key_for(folder, filename)) : nil
    end

    # Rotates an image clockwise by +degrees+ (default 90), overwriting the original.
    def rotate(folder, filename, degrees = 90)
      transform(folder, filename) { |img| img.rotate(degrees.to_i) }
    end

    # Crops to the rectangle (pixels in the original image's coordinates), overwriting the original.
    def crop(folder, filename, x:, y:, width:, height:)
      transform(folder, filename) do |img|
        img.combine_options do |c|
          c.crop "#{width.to_i}x#{height.to_i}+#{x.to_i}+#{y.to_i}"
          c << '+repage'
        end
      end
    end

    # Renders every page of a PDF into its own PNG ("book.pdf" -> "book-1.png", "book-2.png", ...),
    # added to the same folder; the PDF itself is kept. Returns the new file names, in page order.
    # Refuses (writing nothing) if any of the target names already exists in the folder.
    def split_pdf(folder, filename)
      raise ArgumentError, 'not a PDF' unless pdf_file?(filename)

      base = File.basename(filename, File.extname(filename))
      Dir.mktmpdir('split_pdf') do |dir|
        pdf = File.join(dir, 'source.pdf')
        File.binwrite(pdf, read(folder, filename))
        out = File.join(dir, 'pages')
        Dir.mkdir(out)
        # Fixed output pattern, so nothing in the user's file name can be read as a format directive.
        _stdout, stderr, status = Open3.capture3('mutool', 'convert', '-O', "resolution=#{SPLIT_RESOLUTION}",
                                                 '-o', File.join(out, 'page-%d.png'), pdf)
        raise SplitError, stderr.strip.presence || 'mutool failed' unless status.success?

        pages = Dir.children(out).filter_map { |f| f[/\Apage-(\d+)\.png\z/, 1]&.to_i }.sort
        raise SplitError, 'no pages rendered' if pages.empty?

        names = pages.map { |n| "#{base}-#{n}.png" }
        # The check and the uploads must not interleave with another split into this folder
        # (e.g. of "book.pdf" and "book.PDF", which yield the same names).
        with_folder_lock(folder) do
          existing = names & list_files(folder).map { |f| f[:name] }
          raise SplitError, I18n.t('scans.split_pdf_exists', files: existing.join(', ')) if existing.any?

          uploaded = []
          begin
            pages.zip(names).each do |n, name|
              File.open(File.join(out, "page-#{n}.png"), 'rb') { |io| upload(folder, name, io, content_type: 'image/png') }
              uploaded << name
            end
          rescue StandardError => e
            # Remove this attempt's pages, so a retry isn't blocked by them.
            uploaded.each { |name| delete_file(folder, name) }
            raise SplitError, e.message
          end
        end
        names
      end
    rescue Errno::ENOENT => e
      raise SplitError, e.message
    end

    # Sorts "file2.jpg" before "file11.jpg": digit runs compare numerically.
    def natural_key(str)
      str.to_s.downcase.scan(/\d+|\D+/).map { |p| p =~ /\A\d+\z/ ? [0, p.to_i, ''] : [1, 0, p] }
    end

    private

    # Cross-process mutex (a MySQL named lock) per folder.
    def with_folder_lock(folder)
      conn = ActiveRecord::Base.connection
      name = conn.quote("scan_split:#{Digest::SHA1.hexdigest(folder)}")
      raise SplitError, I18n.t('scans.split_pdf_busy') unless conn.select_value("SELECT GET_LOCK(#{name}, #{SPLIT_LOCK_TIMEOUT})").to_i == 1

      begin
        yield
      ensure
        conn.select_value("SELECT RELEASE_LOCK(#{name})")
      end
    end

    def transform(folder, filename)
      raise ArgumentError, 'not an image' unless image_file?(filename)

      image = MiniMagick::Image.read(read(folder, filename))
      yield image
      backend.put(key_for(folder, filename), StringIO.new(image.to_blob), Marcel::MimeType.for(name: filename))
    end
  end
end
