module TabsHelper
  TABS = [
    {:name => :site_notices, :title => 'tabs.site_notices', :path => "/site_notices", :if => :is_admin?},
    {:name => :object_prefs, :title => 'tabs.object_prefs', :path => "/properties", :if => :is_admin?},
    {:name => :reports, :title => 'common.reports', :path => "/report", :if => :is_admin?},
    {:name => :profile, :title => 'tabs.profile', :path => "/profile"},
    {:name => :volunteer_requests, :title => 'tabs.volunteer_requests', :path => "/volunteer_requests", :if => :admin_or_editor?},
    {name: :teams, title: I18n.t(:teams), path: "/teams", if: :is_admin?},
    {:name => :users, :title => 'tabs.users', :path => "/users", :if => :is_admin?},
    {name: :scans, title: 'tabs.scans', path: "/scan_folders", if: :is_admin?},
    {:name => :tasks_admin, :title => 'tabs.tasks_admin', :path => "/admin/tasks", :if => :admin_or_editor?},
    {:name => :dashboard, :title => 'tabs.dashboard', :path => "/dashboard"},
  ].freeze

  def tabs_by_name
    @tabs_by_name ||= TABS.inject({}) do |res, tab|
      res[tab[:name]] = tab
      res
    end
  end

  def set_tab(name, page_title = nil)
    name = name.to_sym
    @current_tab = name
    case page_title
    when String
      @page_title = page_title
      render_page_title
    when NilClass
      @page_title ||= t(tabs_by_name[name][:title])
      render_page_title
    end
  end

  def render_page_title
    content_tag(:h1, @page_title.html_safe)
  end
end
