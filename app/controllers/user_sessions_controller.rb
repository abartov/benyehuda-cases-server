class UserSessionsController < InheritedResources::Base
  unloadable
  actions :new, :create, :destroy
  before_action :load_authlogic
  before_action :require_user, :only => :destroy
  defaults :singleton => true

  def do_create(object, &block)
    respond_with_dual_blocks(object, {}, &block)
  end

  def new
    params.permit!
    super
  end
  def create
    @user_session = UserSession.create(email: params[:user_session][:email], password: params[:user_session][:password], remember_me: params[:user_session][:remember_me])
    do_create(@user_session) do |success, failure|
      success.html do
        unless current_user.nil?
          if current_user.disabled?
            flash[:error] = t('user_sessions.create.your_account_has_been_disabled_please_contact_support')
            flash.delete(:notice)
            current_user_session.destroy
            redirect_to login_path
          else
            redirect_to home_path
          end
        else
          current_user_session.destroy unless current_user_session.nil?
          redirect_to home_path
        end
      end
    end
  end

  def destroy
    current_user_session.destroy unless current_user_session.nil?
    redirect_to login_path
  end

  private
  def resource
    @object ||= current_user_session
  end
  def load_authlogic
    Authlogic::Session::Base.controller = Authlogic::ControllerAdapters::RailsAdapter.new(self) if Authlogic::Session::Base.controller.nil?
  end
  
end
