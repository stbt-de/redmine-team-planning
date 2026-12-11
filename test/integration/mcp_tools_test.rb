# frozen_string_literal: true

require File.expand_path('../test_helper', __dir__)

# Werkzeuge für den MCP-Server von redmine_mcp_plugin. Laufen nur mit dem
# Plugin (WITH_MCP=1 dev/run-tests.sh); ohne wird geprüft, dass nichts
# angemeldet wird.
class TeamPlanningMcpToolsTest < ActiveSupport::TestCase
  include RedmineTeamPlanning::TestHelper

  fixtures(*RedmineTeamPlanning::TestHelper::FIXTURES)

  MCP_INSTALLED = Redmine::Plugin.installed?(:redmine_mcp_plugin)
  NAMES = %w[plan_week plan_set_important plan_add_point plan_update_point plan_issue].freeze

  def setup
    setup_team_planning
    travel_to MONDAY.in_time_zone.change(hour: 10) + 2.days
    return unless MCP_INSTALLED

    @mcp_settings = Setting.plugin_redmine_mcp_plugin
    Setting.plugin_redmine_mcp_plugin = RedmineMcpPlugin::Settings::DEFAULTS.merge('read_only' => '0')
    Setting.clear_cache
  end

  def teardown
    travel_back
    return unless MCP_INSTALLED

    Setting.plugin_redmine_mcp_plugin = @mcp_settings
    Setting.clear_cache
  end

  def server_for(user)
    User.current = user
    RedmineMcpPlugin::McpServer.build(
      tools: RedmineMcpPlugin::Registry.all.select { |tool| tool.available_to?(user, oauth_scopes: nil) },
      server_context: { user: user, auth: { mode: :api_key } }
    )
  end

  def call(user, name, arguments = {})
    server_for(user).handle({ jsonrpc: '2.0', id: 2, method: 'tools/call', params: { name: name, arguments: arguments } })[:result]
  end

  def data(result)
    assert_not result[:isError], result.inspect
    result[:structuredContent].deep_stringify_keys
  end

  def tool_names(user)
    server_for(user).handle({ jsonrpc: '2.0', id: 1, method: 'tools/list', params: {} })[:result][:tools].map { |tool| tool[:name] }
  end

  def test_ohne_mcp_plugin_wird_nichts_angemeldet
    skip 'redmine_mcp_plugin installiert' if MCP_INSTALLED

    assert_not TeamPlanningMcp::Registration.available?
    assert_not TeamPlanningMcp::Registration.install
  end

  def test_werkzeuge_stehen_in_der_liste_mit_herkunft
    skip 'ohne redmine_mcp_plugin' unless MCP_INSTALLED

    names = tool_names(@jsmith)
    assert_includes names, 'get_issue' # die eigenen des MCP-Plugins bleiben
    NAMES.each { |name| assert_includes names, name }
    assert_equal 'redmine_team_planning', RedmineMcpPlugin::Registry.source_of(TeamPlanningMcp::Tools::PlanWeek)
    # lesend ein Leserecht, schreibend ein Schreibrecht: sonst lehnt das MCP-Plugin die Anmeldung beim Start ab
    assert_equal [:view_issues, false], [TeamPlanningMcp::Tools::PlanWeek.mcp_permission, TeamPlanningMcp::Tools::PlanWeek.write?]
    assert((TeamPlanningMcp::Tools::ALL - [TeamPlanningMcp::Tools::PlanWeek]).all? { |tool| tool.write? && tool.mcp_permission == :add_issues })
  end

  def test_nur_lesen_blendet_schreibende_aus
    skip 'ohne redmine_mcp_plugin' unless MCP_INSTALLED

    Setting.plugin_redmine_mcp_plugin = RedmineMcpPlugin::Settings::DEFAULTS.merge('read_only' => '1')
    Setting.clear_cache
    assert_equal ['plan_week'], tool_names(@jsmith).grep(/\Aplan_/)
  end

  # Das Recht "eigene Planung" ist kein OAuth-Scope; ohne es gibt es die
  # Werkzeuge trotzdem nicht, auch nicht bei direktem Aufruf
  def test_ohne_recht_zu_planen_keine_werkzeuge
    skip 'ohne redmine_mcp_plugin' unless MCP_INSTALLED

    Role.all.each { |role| role.remove_permission!(:use_team_planning) }
    assert_empty tool_names(@jsmith).grep(/\Aplan_/)
    result = TeamPlanningMcp::Tools::PlanWeek.call(server_context: { user: @jsmith, auth: { mode: :api_key } })
    assert result.error?
  end

  def test_woche_lesen_wichtig_setzen_stichpunkt_und_ticket
    skip 'ohne redmine_mcp_plugin' unless MCP_INSTALLED

    planned = create_issue(assigned_to: @jsmith, project: Project.find(3), subject: 'Adventsaktion')
    planner_for(@jsmith).move(planned, to: MONDAY.iso8601)

    week = data(call(@jsmith, 'plan_week'))
    assert_equal ['KW 48', 'running'], week['period'].values_at('label', 'state')
    assert_equal [Project.find(1).name], week['projects'].map { |project| project['name'] }
    assert_equal [[planned.id, false]], week['projects'].first['issues'].map { |issue| issue.values_at('id', 'done') }

    important = data(call(@jsmith, 'plan_set_important', { important: ['Lagerräumung', ' ', 'Gewinnspiel'] }))
    assert_equal %w[Lagerräumung Gewinnspiel], important['important']

    point = data(call(@jsmith, 'plan_add_point', { project: 'ecookbook', text: 'Agentur anrufen' }))
    assert_equal ['Agentur anrufen', false], point.values_at('text', 'done')
    assert data(call(@jsmith, 'plan_update_point', { id: point['id'], done: true }))['done']
    assert data(call(@jsmith, 'plan_update_point', { id: point['id'], text: '' }))['removed']
    assert_not TeamPlanningPoint.exists?(point['id'])

    pool = create_issue(subject: 'Aus dem Pool')
    moved = data(call(@jsmith, 'plan_issue', { issue_id: pool.id, period: (MONDAY + 8).iso8601 }))
    assert_equal ['KW 49', 'pool', true], moved.values_at('period', 'moved_from', 'assigned_to_you')
    assert_equal @jsmith.id, pool.reload.assigned_to_id

    following = data(call(@jsmith, 'plan_week', { period: (MONDAY + 7).iso8601 }))
    assert_equal 'planned', following['period']['state']
    assert_equal [pool.id], following['projects'].flat_map { |project| project['issues'] }.map { |issue| issue['id'] }
    assert_equal %w[Lagerräumung Gewinnspiel], data(call(@jsmith, 'plan_week'))['important']
  end

  def test_fehler_als_werkzeugfehler
    skip 'ohne redmine_mcp_plugin' unless MCP_INSTALLED

    result = call(@jsmith, 'plan_week', { period: '2020-01-06' })
    assert result[:isError]
    assert_match(/No open period/, result[:content].first[:text])
    assert call(@jsmith, 'plan_update_point', { id: 999_999, done: true })[:isError]
    assert call(@jsmith, 'plan_issue', { issue_id: 999_999 })[:isError]
    # fremde Stichpunkte sind nicht erreichbar
    foreign = RedmineTeamPlanning::Points.new(planner_for(@dlopper)).create(period_key: MONDAY.iso8601, project: Project.find(1), text: 'Fremd')
    assert call(@jsmith, 'plan_update_point', { id: foreign.id, text: 'Geändert' })[:isError]
    assert_equal 'Fremd', foreign.reload.text
  end
end
