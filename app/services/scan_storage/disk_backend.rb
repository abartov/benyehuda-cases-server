require 'fileutils'

class ScanStorage
  # Local-disk stand-in for S3, used in development and test.
  class DiskBackend
    # Stands in for an S3 folder marker (a key ending in '/'), as a file can't be named ''.
    # Never clashes with a real file: folder and file names starting with '.' are never stored.
    FOLDER_MARKER = '.folder'.freeze

    def self.root
      @root ||= Rails.root.join('tmp', 'scan_storage', Rails.env)
    end

    def root
      self.class.root
    end

    def path_for(key)
      path = root.join(key).cleanpath
      raise ArgumentError, 'invalid key' unless path.to_s.start_with?("#{root}/")

      path
    end

    def list(prefix)
      base = root.to_s + '/'
      Dir.glob(root.join('**', '*').to_s, File::FNM_DOTMATCH).select { |f| File.file?(f) }.filter_map do |f|
        key = f.delete_prefix(base)
        key = key.delete_suffix(FOLDER_MARKER) if File.basename(key) == FOLDER_MARKER
        next unless key.start_with?(prefix)

        { key: key, size: File.size(f), last_modified: File.mtime(f) }
      end
    end

    # Names of the immediate subfolders and files under prefix (which ends with '/').
    def children(prefix)
      dir = path_for(prefix)
      return { folders: [], files: [] } unless dir.directory?

      entries = dir.children
      # Like S3, where a folder exists only while some object lies under it: skip directories with no files.
      folders = entries.select { |e| e.directory? && Dir.glob(e.join('**', '*').to_s, File::FNM_DOTMATCH).any? { |f| File.file?(f) } }
      { folders: folders.map { |e| e.basename.to_s },
        files: entries.select(&:file?).map { |e| e.basename.to_s } - [FOLDER_MARKER] }
    end

    def put(key, io, _content_type = nil)
      path = file_for(key)
      FileUtils.mkdir_p(path.dirname)
      io.rewind if io.respond_to?(:rewind)
      File.binwrite(path, io.read)
    end

    def get(key)
      File.binread(file_for(key))
    end

    def download(key, path)
      FileUtils.cp(file_for(key), path)
    end

    def delete(key)
      FileUtils.rm_f(file_for(key))
    end

    def delete_prefix(prefix)
      list(prefix).each { |o| delete(o[:key]) }
    end

    def url(key, _expires_in)
      rel = key.delete_prefix("#{ScanStorage::ROOT}/")
      folder, filename = File.split(rel)
      Rails.application.routes.url_helpers.file_scan_folders_path(folder: folder, filename: filename,
                                                                  t: (File.mtime(path_for(key)).to_f * 1000).to_i)
    end

    private

    def file_for(key)
      key.end_with?('/') ? path_for("#{key}#{FOLDER_MARKER}") : path_for(key)
    end
  end
end
