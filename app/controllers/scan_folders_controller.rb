class ScanFoldersController < ApplicationController
  before_action :require_admin
  before_action :load_scan_folder, except: %i[index new create new_folder create_folder destroy_folder file sync browse]
  helper_method :display_url
  rescue_from ScanFolder::InvalidState, with: :invalid_state

  PER_PAGE = 25

  def index
    @statuses = ScanFolder::STATUSES
    @all_tags = FolderTag.order(:name)
    @tag_ids = Array(params[:tag_ids]).reject(&:blank?)
    @scan_folders = ScanFolder.with_status(params[:status]).expiring_in(params[:expiration_year]).name_like(params[:q]).tagged_with_all(@tag_ids)
                              .includes(:folder_tags).order(created_at: :desc)
                              .paginate(page: params[:page], per_page: PER_PAGE)
  end

  # Modal content: thumbnails plus title/author form.
  # JSON: just the current title/author (e.g. to prefill the create-task dialog), without listing files.
  def show
    respond_to do |format|
      format.html do
        @files = @scan_folder.files
        render partial: 'scan_folders/modal', locals: { scan_folder: @scan_folder, files: @files }
      end
      format.json { render json: { title: @scan_folder.title, author: @scan_folder.author } }
    end
  end

  def new
    # ScanUploadFileLimit sends uploads Rack refused for holding too many files back here.
    flash.now[:error] = I18n.t('scans.too_many_files', max: ScanUploadFileLimit::MAX_FILES) if params[:error] == 'too_many_files'
  end

  # JSON listing of one level of the raw scans tree (blank path: the root).
  def browse
    path = params[:path].to_s
    found = ScanStorage.browse(path)
    render json: { folders: found[:folders].map { |n| { name: n, path: path.empty? ? n : "#{path}/#{n}" } },
                   files: found[:files] }
  rescue ArgumentError
    head :bad_request
  end

  def create
    name = params[:name].to_s.strip
    parent = params[:parent].to_s # verbatim: a picked storage path, whose names may have edge whitespace
    files = Array(params[:files]).select { |f| f.respond_to?(:original_filename) }
    return upload_error(:name_required) if name.blank? || name.include?('/') || name.start_with?('.')
    return upload_error(:files_required) if files.empty?
    return upload_error(:not_a_scan) unless files.all? { |f| ScanStorage.scan_file?(f.original_filename) }
    return upload_error(:files_too_large, max: ScanFolder::MAX_FILE_SIZE / 1.megabyte) if files.any? { |f| f.size >= ScanFolder::MAX_FILE_SIZE }
    return upload_error(:duplicate_filenames) if files.map { |f| File.basename(f.original_filename) }.uniq.size < files.size
    return upload_error(:invalid_parent) if parent.present? && !(ScanStorage.valid_folder_path?(parent) && ScanStorage.folder_exists?(parent))

    # Under a parent, the folder gets the same tags and expiration year SyncScanFolders would give it.
    ancestors = parent.present? ? parent.split('/') : []
    name = (ancestors + [name]).join('/')
    return upload_error(:name_taken) if ScanStorage.folder_exists?(name)

    # The unique row reserves the name atomically before anything is written: a concurrent upload or
    # scheduled discovery of the same name finds it (or makes us fail here) instead of racing us.
    begin
      @scan_folder = ScanFolder.create!(name: name, status: 'uploading', comment: params[:comment].presence,
                                     title: params[:title].to_s.strip.presence, author: params[:author].to_s.strip.presence,
                                     copyright_expiration_year: SyncScanFolders.expiration_year_from(ancestors.last),
                                     tag_names: ancestors)
    rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique
      return upload_error(:name_taken)
    end

    uploaded = []
    begin
      files.each do |f|
        filename = File.basename(f.original_filename)
        ScanStorage.upload(name, filename, f.tempfile, content_type: f.content_type)
        uploaded << filename
      end
    rescue StandardError
      # Remove only what this attempt wrote, then release the name.
      uploaded.each { |filename| ScanStorage.delete_file(name, filename) }
      @scan_folder.destroy
      raise
    end
    @scan_folder.update!(status: 'raw') # only now can it be approved or converted
    flash[:notice] = I18n.t('scans.folder_created')
    redirect_to scan_folders_path
  end

  def new_folder; end

  # An empty folder (no scans, so no ScanFolder record), for later uploads to be placed under.
  def create_folder
    name = params[:name].to_s.strip
    parent = params[:parent].to_s # verbatim, as in #create
    return folder_error(:name_required) if name.blank? || name.include?('/') || name.start_with?('.')
    return folder_error(:invalid_parent) if parent.present? && !(ScanStorage.valid_folder_path?(parent) && ScanStorage.folder_exists?(parent))

    path = parent.present? ? "#{parent}/#{name}" : name
    return folder_error(:name_taken) if ScanStorage.folder_exists?(path) || ScanFolder.exists?(name: path)

    ScanStorage.create_folder(path)
    flash[:notice] = I18n.t('scans.empty_folder_created', folder: path)
    redirect_to new_scan_folder_path(parent: path) # ready to upload into it
  end

  # Deletes an empty folder (as made by #create_folder); refuses any folder holding something.
  def destroy_folder
    path = params[:path].to_s
    unless ScanStorage.valid_folder_path?(path) && ScanStorage.empty_folder?(path)
      return render json: { error: I18n.t('scans.folder_not_empty') }, status: :unprocessable_entity
    end

    ScanStorage.delete_empty_folder(path)
    # An ancestor with no marker of its own vanished too if the deleted marker was all it held, so the
    # picker refreshes from the nearest ancestor still there ('' for the root).
    ancestors = path.split('/')[0...-1]
    surviving = ancestors.size.downto(1).map { |n| ancestors.first(n).join('/') }.find { |a| ScanStorage.folder_exists?(a) }
    render json: { ok: true, message: I18n.t('scans.empty_folder_deleted', folder: path), refresh: surviving.to_s }
  end

  # Same logic as the scheduled `scans:sync` job.
  def sync
    created = SyncScanFolders.call
    flash[:notice] = I18n.t('scans.sync_done', count: created)
    redirect_to scan_folders_path
  end

  def file
    path = ScanStorage.disk_path(params[:folder].to_s, File.basename(params[:filename].to_s))
    return head :not_found unless path && File.file?(path)

    send_file path, disposition: :inline
  end

  def update
    @scan_folder.update!(params.permit(:title, :author, :comment))
    render json: { ok: true, message: I18n.t('scans.saved'),
                   display_name: helpers.scan_folder_label(@scan_folder) }
  end

  def destroy
    @scan_folder.soft_delete!
    flash[:notice] = I18n.t('scans.folder_deleted')
    redirect_back fallback_location: scan_folders_path
  end

  def approve
    @scan_folder.approve!
    redirect_back fallback_location: scan_folders_path
  end

  def postpone
    year = params[:expiration_year].presence ||
           ScanFolder.expiration_from_death_year(params[:year_of_death])
    @scan_folder.postpone!(expiration_year: year, tag_names: requested_tag_names)
    redirect_back fallback_location: scan_folders_path
  end

  def add_tags
    names = requested_tag_names.map(&:strip).reject(&:blank?)
    if names.empty?
      flash[:error] = I18n.t('scans.tags_required')
    else
      @scan_folder.add_tags!(names)
      flash[:notice] = I18n.t('scans.tags_added')
    end
    redirect_back fallback_location: scan_folders_path
  end

  # Untags the folder only; the tag itself (and its use on other folders) stays.
  def remove_tag
    tag = FolderTag.find(params.require(:tag_id))
    @scan_folder.folder_taggings.where(folder_tag: tag).destroy_all
    flash[:notice] = I18n.t('scans.tag_removed', tag: tag.name)
    redirect_back fallback_location: scan_folders_path
  end

  def create_task
    task = CreateTaskFromScanFolder.call(@scan_folder, user: current_user, title: params[:title],
                                                       author: params[:author])
    flash[:notice] = I18n.t('scans.task_created')
    flash[:reminder] = I18n.t('scans.task_metadata_reminder')
    redirect_to task_path(task)
  rescue CreateTaskFromScanFolder::Error, ActiveRecord::RecordInvalid => e
    flash[:error] = e.message
    redirect_back fallback_location: scan_folders_path
  end

  # Browser-displayable JPEG of a (TIFF) scan, same pixel dimensions as the original.
  def preview
    send_data ScanStorage.preview(@scan_folder.name, file_name), type: 'image/jpeg', disposition: :inline
  end

  def delete_file
    ScanStorage.delete_file(@scan_folder.name, file_name)
    head :no_content
  end

  def rotate_file
    ScanStorage.rotate(@scan_folder.name, file_name)
    render json: { url: display_url(@scan_folder, file_name) }
  end

  def crop_file
    ScanStorage.crop(@scan_folder.name, file_name, x: params[:x], y: params[:y], width: params[:width],
                                                    height: params[:height])
    render json: { url: display_url(@scan_folder, file_name) }
  end

  # Renders each page of a PDF into a PNG in the same folder.
  def split_pdf
    names = ScanStorage.split_pdf(@scan_folder.name, file_name)
    render json: { files: names, message: I18n.t('scans.split_pdf_done', count: names.size) }
  rescue ScanStorage::SplitError, ArgumentError => e
    render json: { error: I18n.t('scans.split_pdf_failed', error: e.message) }, status: :unprocessable_content
  end

  private

  # URL for an <img>/Cropper: TIFFs go through the JPEG preview, as browsers can't display them.
  # Signed S3 URLs are returned untouched (altering the query string would invalidate the signature).
  def display_url(scan_folder, filename)
    if ScanStorage.tiff_file?(filename)
      preview_scan_folder_path(scan_folder, filename: filename, t: (Time.now.to_f * 1000).to_i)
    else
      ScanStorage.presigned_url(scan_folder.name, filename)
    end
  end

  # Names of the tags chosen from the list (tag_ids[]) plus new ones typed in (comma-separated, Latin or Arabic comma).
  def requested_tag_names
    Array(params[:tag_ids]).reject(&:blank?).map { |id| FolderTag.find(id).name } +
      params[:new_tags].to_s.split(/[,،]/)
  end

  def load_scan_folder
    @scan_folder = ScanFolder.find(params[:id])
  end

  # Only ever a bare file name: never lets a request escape the folder.
  def file_name
    File.basename(params.require(:filename).to_s)
  end

  def invalid_state(error)
    flash[:error] = error.message
    redirect_back fallback_location: scan_folders_path
  end

  def folder_error(key)
    flash.now[:error] = I18n.t("scans.#{key}")
    render :new_folder
  end

  def upload_error(key, **interpolations)
    flash.now[:error] = I18n.t("scans.#{key}", **interpolations)
    render :new
  end
end
