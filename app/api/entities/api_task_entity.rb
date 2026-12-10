module Entities
  class APITaskEntity < Grape::Entity
    expose :task do
      expose :id
      expose :name
      expose :source
    end
  end
end