class ConvertTaskStatesToI18nKeys < ActiveRecord::Migration[6.1]
  TASK_STATE_VALUES = {
    'unassigned' => 'task_state.unassigned',
    'assigned' => 'task_state.assigned_work_in_progress',
    'stuck' => 'task_state.editors_help_required',
    'partial' => 'task_state.partialy_ready',
    'waits_for_editor' => 'task_state.waits_for_editor_s_approvement',
    'rejected' => 'task_state.rejected_by_editor',
    'approved' => 'task_state.approved_by_editor',
    'ready_to_publish' => 'task_state.ready_to_publish',
    'other_task_creat' => 'task_state.another_task_created',
    'techedit' => 'task_state.technical_editing'
  }.freeze

  OLD_TASK_STATE_VALUES = {
    'unassigned' => 'task state|Unassigned',
    'assigned' => 'task state|Assigned/Work in Progress',
    'stuck' => 'task state|Editors Help Required',
    'partial' => 'task state|Partialy Ready',
    'waits_for_editor' => "task state|Waits for Editor's approvement",
    'rejected' => 'task state|Rejected by Editor',
    'approved' => 'task state|Approved by Editor',
    'ready_to_publish' => 'task state|Ready to Publish',
    'other_task_creat' => 'task state|Another Task Created',
    'techedit' => 'task state|Technical editing'
  }.freeze

  def up
    TASK_STATE_VALUES.each do |name, value|
      execute "UPDATE task_states SET value = #{quote(value)} WHERE name = #{quote(name)}"
    end
  end

  def down
    OLD_TASK_STATE_VALUES.each do |name, value|
      execute "UPDATE task_states SET value = #{quote(value)} WHERE name = #{quote(name)}"
    end
  end
end