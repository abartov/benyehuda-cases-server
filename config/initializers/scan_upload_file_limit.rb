require Rails.root.join('lib/scan_upload_file_limit')

# Rack's default (128) refuses the 128th file of a request, too few for a scanned book's pages.
Rack::Utils.multipart_file_limit = ScanUploadFileLimit::MAX_FILES + 1

Rails.application.config.middleware.insert_before Rack::MethodOverride, ScanUploadFileLimit
