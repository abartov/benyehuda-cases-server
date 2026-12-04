module Astrails
  module Auth
    class Mailer < ActionMailer::Base
      def password_reset_instructions(user)
        @domain = domain
        @user = user 
        @edit_password_url = edit_password_url(user.perishable_token)       
        mail to: user.email_recipient, from: "Project Ben-Yehuda <editor@benyehuda.org>", subject: (I18n.t('astrails.auth.mailer.password_reset_instructions_subject') % {:domain => domain})
      end

      def password_reset_confirmation(user)
        @domain = domain
        @user = user 
        @login_url = login_url
        mail to: user.email_recipient, from: "Project Ben-Yehuda <editor@benyehuda.org>", subject: (I18n.t('astrails.auth.mailer.password_reset_confirmation_subject') % {:domain => domain})
      end

      def activation_instructions(user)
        @domain = domain
        @user = user 
        @account_activation_url = activate_url(user.perishable_token)
        mail to: user.email_recipient, from: "Project Ben-Yehuda <editor@benyehuda.org>", subject: (I18n.t('astrails.auth.mailer.activation_instructions_subject') % {:domain => domain})
      end

      def activation_confirmation(user)
        @domain = domain
        @user = user 
        @login_url = login_url
        mail to: user.email_recipient, from: "Project Ben-Yehuda <editor@benyehuda.org>", subject: (I18n.t('astrails.auth.mailer.activation_confirmation_subject') % {:domain => domain})
      end

      protected

      def domain
        @domain ||= SiteConstants::APP_HOSTNAME
      end
    end
  end
end
