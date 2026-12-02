class UsersController < InheritedResources::Base
  before_action :require_admin, only: %i[index destroy]
  before_action :require_no_user, only: %i[new create]
  before_action :require_owner, only: %i[edit update]
  before_action :require_owner, only: %i[edit update take_break]
  before_action :require_owner_or_public_profile, only: :show

  respond_to :html, :js

  actions :create, :update, :index, :destroy, :cancel_task_request

  @@index_name = ENV['is_staging'] == 'true' ? 'staging_user' : 'user'

  def index
    default_index_with_search!
  end

  def new
    @user = User.new
  end

  def take_break
    @user = User.find(params[:id])
    if @user.is_volunteer?
      @user.on_break = true
      flash[:notice] = t('users.take_break.you_re_now_on_break_request_a_new_task_to_come_out_of_break')
      @user.save!
    end
    redirect_to action: :show
  end

  def create
    pps = params.require(:user).permit(:avatar, :name, :email, :password)
    params = user_params
    @user = build_resource
    @user.email = params[:user] && params[:user][:email] || @user.email
    @user.is_admin = true if User.count.zero?
    if @user.save_without_session_maintenance
      @user.deliver_activation_instructions!
      flash[:notice] =
        t('users.create.your_account_has_been_created_please_check_your_e_mail_for_your')
      redirect_to '/'
    else
      render action: :new
    end
  end

  def update
    @user = User.find(params[:id])
    return _remove_avatar if 'true' == params[:remove_avatar]

    uparams = user_params
    # manual update protected attributes
    if current_user.is_admin?
      @user.is_admin = uparams.delete(:is_admin)
      @user.is_volunteer = uparams.delete(:is_volunteer)
      @user.is_editor = uparams.delete(:is_editor)
      @user.email = uparams[:email] || @user.email
    else
      uparams.delete(:is_admin)
      uparams.delete(:is_volunteer)
      uparams.delete(:is_editor)
    end
    update_resource(resource, uparams)
    if @user.saved_change_to_email_frequency?
      # The scheduled digest run only visits users whose *current* preference is
      # throttled, so whatever is still buffered has to be dealt with here.
      ResolveBufferedNotifications.call(recipient_email: @user.email_recipient,
                                        new_frequency: @user.email_frequency)
    end
    render action: :show
  end

  def destroy
    @user = User.find(params[:id])
    if @user.id == current_user.id
      flash[:error] = t('users.destroy.you_cannot_remove_your_own_account')
      redirect_to users_path
      return
    end
    if 'true' == params[:enable]
      @user.update_attribute(:disabled_at, nil)
      flash[:notice] = t('users.destroy.user_enabled')
      redirect_to user_path(@user)
    else
      @user.update_attribute(:disabled_at, Time.zone.now)
      flash[:notice] = t('users.destroy.user_disabled')
      redirect_to users_path
    end
  end

  def cancel_task_request
    @user = User.find(params[:id])
    return unless current_user.is_admin? or current_user == @user

    @user.clear_task_requested!
    flash[:notice] = t('users.cancelled_task_request', name: @user.name)
    redirect_to '/'
  end

  def recent_tasks
    @user = User.find(params[:id])
    return unless current_user.admin_or_editor?

    @recent_tasks = @user.assigned_tasks.order('updated_at DESC').limit(10)
    render partial: 'recent_tasks', locals: { tasks: @recent_tasks }
  end

  def send_anniversary_greeting
    @user = User.find(params[:id])
    return unless current_user.admin_or_editor?

    if @user.suppress_anniversary_greeting?
      render json: { success: false, error: I18n.t('anniversary.greeting_suppressed') }, status: :unprocessable_entity
      return
    end

    message = params[:message]

    # Send email (or buffer it, if the recipient asked to be emailed in digests)
    NotificationService.call(mailer_method: :anniversary_greeting,
                             recipient_email: @user.email_recipient,
                             args: [@user, current_user, message])

    # Update congratulated_at timestamp
    @user.update_attribute(:congratulated_at, Time.zone.now)

    render json: { success: true }
  rescue => e
    render json: { success: false, error: e.message }, status: :unprocessable_entity
  end

  protected

  def public_profile?
    true == params[:public_profile]
  end
  helper_method :public_profile?

  def require_owner_or_public_profile
    return require_owner unless public_profile?

    return false unless require_user
    return true unless resource # let it fail
    # allow colunteers to see public profiles of admins and editors
    return true if current_user.is_volunteer? && resource.admin_or_editor?
    # allow editors and admins to see public profile of volunteers
    return true if resource.is_volunteer? && current_user.admin_or_editor?
    # allow users to see own profiles
    return true if resource.id == current_user.id

    flash[:error] = t('users.only_registered_activists_allowed_to_access_this_page')
    redirect_to '/'
    false
  end

  def require_owner
    return false unless require_user
    return true unless resource # let it fail
    return true if current_user.try(:is_admin?)
    return true if resource == current_user # owner

    flash[:error] = t('common.only_the_owner_can_see_this_page')
    redirect_to '/'
    false
  end

  def collection
    if params[:query].blank?
      @users ||= end_of_association_chain.send('true' == params[:all] ? :by_id : :enabled).active_first.paginate(
        page: params[:page], per_page: params[:per_page]
      )
    else
      q = params[:query].gsub('@', '\\@')
      @users ||= User.send('true' == params[:all] ? :sp_all : :sp_enabled).sp_active_first.search(q, indices: [@@index_name]).paginate(
        page: params[:page], per_page: params[:per_page]
      )
    end
  end

  def resource
    @user ||= params[:id] ? User.find(params[:id]) : current_user
  end

  def _remove_avatar
    @user.avatar = nil
    @user.save
    redirect_to user_path(@user)
  end

  def user_params
    params.require('user').permit(:name, :email, :notify_on_comments, :notify_on_status, :suppress_anniversary_greeting,
                                  :email_frequency, :zehut, :is_admin, :is_editor,
                                  :is_volunteer, :avatar, user_properties: {}, volunteer_properties: {}, editor_properties: {})
    # params.permit!
  end
end
