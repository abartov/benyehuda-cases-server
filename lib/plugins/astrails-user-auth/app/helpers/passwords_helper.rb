module PasswordsHelper
  def password_edit_title
    if logged_in?
      I18n.t('common.change_password')
    elsif @user.active?
      I18n.t('common.password_reset')
    else
      I18n.t('common.activate_account')
    end
  end

  def password_edit_submit
    if logged_in?
      I18n.t('common.change')
    elsif @user.active?
      I18n.t('common.reset')
    else
      I18n.t('common.activate')
    end
  end
end