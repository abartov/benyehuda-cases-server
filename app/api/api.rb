class API < Grape::API
  prefix 'api'
  format :json
  mount Login
  mount QueryByTitle
  mount CreateTask

  rescue_from Grape::Exceptions::ValidationErrors do |e|
    error!(
      {
        status: e.status,
        error_msg: e.message,
      },
      400
    )
  end
end