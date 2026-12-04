class AssignmentsController < ApplicationController
  before_action :require_editor_or_admin, :set_task

  def create
    @task.assign_by_user_ids!(current_user.id, params[:assignee_id])
    flash[:notice] = t('assignments.task_has_been_reassigned')
    redirect_to dashboard_path
  rescue ActiveRecord::RecordInvalid => e
    flash[:error] = e.record.errors.full_messages.to_sentence
    redirect_to dashboard_path
  end

  def edit
    @skip_assignment_links = true
    @task.editor ||= current_user
  end

  def update
    @task.assign_by_user_ids!(params[:task][:editor_id], params[:task][:assignee_id])
    flash[:notice] = t('assignments.task_has_been_reassigned')
    redirect_to task_path(@task)
  rescue ActiveRecord::RecordInvalid
    render :action => "edit"
  end
end
