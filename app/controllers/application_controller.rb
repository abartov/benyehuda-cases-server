class ApplicationController < ActionController::Base
  require 'aasm'
  require 'gravtastic'
  include Astrails::Auth::Controller

  helper :all
  protect_from_forgery
  config.relative_url_root = "" # workaround for https://github.com/rails/rails/issues/9619

protected
  def default_index_with_search!
    begin
      index!
    rescue Riddle::ConnectionError
      flash[:error] = t('common.search_is_not_available_at_this_moment_please_try_again_later')
      redirect_to "/"
    end
  end

  def default_locale
    'he'
  end

  def detect_locale_from(source)
    case source
    when :params
      params[:locale]
    when :session
      session[:locale] rescue 'he'
    when :cookie
      cookies[:locale]
    when :domain
      parse_host_and_port_for_locale[0]
    when :header, :default
      default_locale
    else
      raise "unknown source #{source}"
    end
  end

  def home_path; dashboard_path end
  helper_method :home_path

  def require_editor_or_admin
    return false if false == require_user
    return true if current_user.admin_or_editor?

    flash[:error] = t('common.you_must_be_an_admin_or_editor')
    redirect_to home_path
    return false
  end

  def require_volunteer
    return false if false == require_user
    return true if current_user.is_volunteer? || current_user.admin_or_editor?

    flash[:error] = t('common.you_must_be_a_volunteer')
    redirect_to home_path
    return false
  end

  def set_task
    @task = Task.find(params[:task_id])
  end

  def require_task_participant
    return false unless require_user
    return true if current_user.try(:is_admin?)
    return true if task.participant?(current_user) # participant

    flash[:error] = t('common.only_participant_can_see_this_page')
    redirect_to task_path(task)
    return false
  end

  before_action :check_anniversary
 # def setup_will_paginate
#    WillPaginate::ViewHelpers.pagination_options[:previous_label] = s_('paginator - previous page|&laquo; Previous')
#    WillPaginate::ViewHelpers.pagination_options[:next_label] = s_('paginator - previous page|Next &raquo;')
 # end
  def check_anniversary
    return unless current_user
    return unless current_user.activated_at.present?
    return unless current_user.near_anniversary?
    return if current_user.disabled?
    return if current_user.on_break?

    # Only show the message once per session
    return if session[:anniversary_shown]

    years = current_user.years_since_joining
    flash.now[:notice] = I18n.t('anniversary.user_message', years: years)
    session[:anniversary_shown] = true
  end
end
