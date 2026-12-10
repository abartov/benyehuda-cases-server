module TasksHelper
  TASK_EVENTS = {
    # editor
    'approve' => 'task_event.approve',
    'reject' => 'task_event.reject',
    'complete' => 'task_event.mark_as_completed',
    'create_other_task' => 'task_event.create_other_task',
    # assignee
    'finish' => 'task_event.finish',
    'abandon' => 'task_event.abandon',
    'help_required' => 'task_event.need_editor_s_help',
    'finish_partially' => 'task_event.mark_as_finished_partly',
    'to_techedit' => 'task_event.mark_for_technical_editing'
  }

  def order_direction(param)
    param == 'ASC' ? 'DESC' : 'ASC'
  end

  def modal_sort_dir_for(property)
    current_property = params.dig(:order_by, :property)
    current_dir = params.dig(:order_by, :dir)
    (current_property.to_s == property.to_s && current_dir.present?) ? (current_dir == 'ASC' ? 'DESC' : 'ASC') : 'ASC'
  end

  def modal_state_sort_dir
    current_dir = params.dig(:order_by_state, :dir)
    current_dir.present? ? (current_dir == 'ASC' ? 'DESC' : 'ASC') : 'ASC'
  end

  def modal_sort_path(sort_params)
    safe_params = params.permit(:assignee_id, :per_page, :kind, :genre, :team, :full_nikkud, :query).to_h.symbolize_keys
    tasks_path(safe_params.merge(sort_params))
  end

  def sorting_path_for_current_context(params_to_merge = {})
    # Determine the correct path based on the current controller
    case controller_name
    when 'tasks'
      tasks_path(params_to_merge)
    when 'dashboards'
      dashboard_path(params_to_merge)
    when 'report'
      url_for(params.to_unsafe_h.merge(params_to_merge))
    else
      # For other contexts, default to current path with params
      url_for(params.to_unsafe_h.merge(params_to_merge))
    end
  end

  def textify_event(event)
    t(TASK_EVENTS[event])
  end

  def textify_full_nikud(task)
    task.full_nikkud ? t('common.full_nikkud') : t('no')
  end

  def textify_rashi(task)
    [true, 1, '1'].include?(task.rashi) ? t('yes') : t('no')
  end

  def has_rejection_errors?
    !@task.valid?
    # @task.rejection_comment && !@task.rejection_comment.errors.blank?
  end

  def has_abandoning_errors?
    false
    # @task.abandoning_comment && !@task.abandoning_comment.errors.blank?
  end

  def link_to_task_participant_email(task, role, text)
    return if task.send(role).blank? || task.send(role).disabled?
    return if :assignee == role && !task.editor?(current_user)

    mail_to task.send(role).email, text, body: task_url(task),
                                         subject: t('tasks.email_subject', task: task.id.to_s)
  end

  def toggle_chained_js
    "jQuery('#new_task_link, #new_task_container').toggle();"
  end

  def task_kinds_for_select
    Task.kind_ids.map { |key, _value| [key.to_s.tr('_', ' '), key.to_s] }
  end

  def task_states_for_select
    Task.aasm.states.collect(&:name).collect(&:to_s).map { |s| [Task.textify_state(s), s] }
  end

  def task_difficulties_for_select
    Task::DIFFICULTIES.keys.map { |k| [Task.textify_difficulty(k), k] }
  end

  def task_length_for_select
    [[t('task_length.short'), 'short'], [t('task_length.medium'), 'medium'], [t('task_length.long'), 'long']]
  end

  def task_priorities_for_select
    Task::PRIORITIES.keys.map { |k| [Task.textify_priority(k), k] }
  end

  def commentable_event_form(event)
    return unless @task.send("can_be_#{event}ed?")

    content_tag(:div, id: "#{event}_task") do
      concat render(partial: "tasks/#{event}")
    end
  end
end
