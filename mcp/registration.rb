# frozen_string_literal: true

# Meldet die Team-Planning-Werkzeuge beim MCP-Server von redmine_mcp_plugin an
# (https://github.com/joaoperfig/redmine_mcp_plugin), über dessen Schnittstelle
# Registry.register (seit Dezember 2026). Ohne das Plugin oder mit einem
# älteren Stand ohne diese Schnittstelle passiert nichts. Läuft bei jedem
# Laden der Plugins (init.rb) – nach einem Neuladen im Development-Modus
# werden die Klassen neu definiert.
module TeamPlanningMcp
  module Registration
    module_function

    def available?
      Redmine::Plugin.installed?(:redmine_mcp_plugin) && defined?(::MCP::Tool) &&
        defined?(RedmineMcpPlugin::Registry) && defined?(RedmineMcpPlugin::Tools::Base) &&
        RedmineMcpPlugin::Registry.respond_to?(:register)
    end

    def install
      return false unless available?

      silence_warnings { load File.expand_path('tools.rb', __dir__) }
      RedmineMcpPlugin::Registry.register(*TeamPlanningMcp::Tools::ALL, plugin: :redmine_team_planning)
      true
    end
  end
end
