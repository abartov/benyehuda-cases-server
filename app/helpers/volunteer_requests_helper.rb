module VolunteerRequestsHelper
  def confirm_button(volunteer_request)
    link_to t('common.confirm'), volunteer_request_path(volunteer_request), :method => :put, :confirm => t('are_you_sure')
  end
end
