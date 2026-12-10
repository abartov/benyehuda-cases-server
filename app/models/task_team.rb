class TaskTeam < ApplicationRecord
  belongs_to :team
  belongs_to :task, required: false
end
