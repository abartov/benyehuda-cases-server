module Entities
  class APIUserWithTokenEntity < APIUserEntity
    expose :token do |user, options|
      user.api_tokens.valid.first.token
    end
  end
end