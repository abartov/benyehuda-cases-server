class ActivationInstructionsController < ApplicationController
  before_action :require_admin

  def create
    user = User.find(params[:user_id])
    user.deliver_activation_instructions!
    flash[:notice] = t('users.activation_instructions_sent', email: user.email)
    redirect_to users_path(:page => params[:page], :query => params[:query], :all => params[:all])
  end
end
