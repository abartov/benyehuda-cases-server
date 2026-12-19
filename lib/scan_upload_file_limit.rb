# Rack refuses multipart bodies holding too many files (Rack::Utils.multipart_file_limit), raising while
# Rack::MethodOverride parses the body, before Rails sees the request; unhandled, Puma answers with a bare 500.
# For a raw-scan upload, this sends the uploader back to the form with an explanation instead. It has to
# redirect rather than set a flash: the session and flash middleware sit after Rack::MethodOverride.
class ScanUploadFileLimit
  MAX_FILES = 1000 # files in one raw-scan upload (Rack's limit is set one higher: it refuses the limit-th file)

  def initialize(app)
    @app = app
  end

  def call(env)
    @app.call(env)
  rescue Rack::Multipart::MultipartPartLimitError
    raise unless env['REQUEST_METHOD'] == 'POST' && env['PATH_INFO'] == '/scan_folders'

    [303, { 'location' => "#{env['SCRIPT_NAME']}/scan_folders/new?error=too_many_files",
            'content-type' => 'text/html' }, []]
  end
end
