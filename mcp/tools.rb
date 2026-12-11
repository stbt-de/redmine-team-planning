# frozen_string_literal: true

# Werkzeuge für den MCP-Server des Plugins redmine_mcp_plugin. Geladen nur,
# wenn das Plugin installiert ist (mcp/registration.rb) – deshalb außerhalb
# von lib/, das Zeitwerk sonst immer laden würde.
#
# Jedes Werkzeug arbeitet an der eigenen Planung der angemeldeten Person
# ("Meine Woche"), mit Redmines Rechten und den OAuth-Scopes des Tokens;
# schreibende Werkzeuge erscheinen nur, wenn das MCP-Plugin nicht im
# Nur-Lesen-Modus läuft.
module TeamPlanningMcp
  module Tools
    class Base < RedmineMcpPlugin::Tools::Base
      PERIOD = { 'type' => 'string', 'format' => 'date',
                 'description' => 'Any day of an open period (YYYY-MM-DD). Omit for the running period.' }.freeze

      # Das MCP-Plugin kennt nur Redmines eigene Rechte als OAuth-Scopes, das
      # Recht "eigene Planung" gehört nicht dazu. Die Werkzeuge geben deshalb
      # als Scope das nächstliegende an – lesend view_issues, schreibend
      # add_issues (die DSL vererbt es nicht, daher hier für jede Klasse) – und
      # prüfen zusätzlich, ob die Rolle der Person planen darf (plans?).
      def self.inherited(tool)
        super
        tool.permission :view_issues
      end

      class << self
        def write(*args)
          permission :add_issues if args.first == true
          super
        end

        def available_to?(user, oauth_scopes:)
          super && plans?(user, oauth_scopes)
        end

        # Hat die Person das Recht "eigene Planung"? Ohne die Einengung durch
        # die Scopes des Tokens geprüft: das Recht ist kein OAuth-Scope.
        def plans?(user, oauth_scopes)
          role_allows?(user, oauth_scopes: oauth_scopes, permissions: [:use_team_planning])
        end
      end

      def run(arguments)
        return refusal unless self.class.plans?(user, oauth_scopes)

        # Redmine prüft Workflow und Zuweisung gegen User.current
        User.current = user
        super
      end

      private

      # Der Planer meldet fachliche Fehler (unbekannter Zeitraum, fehlendes
      # Recht am Ticket) als eigene Ausnahme; das MCP-Plugin zeigt nur seine
      # ToolError als Antwort des Werkzeugs
      def perform(arguments)
        work(arguments)
      rescue RedmineTeamPlanning::Planner::Error => e
        raise RedmineMcpPlugin::ToolError, e.message
      end

      def planner
        @planner ||= RedmineTeamPlanning::Planner.new(user, user)
      end

      # Offener Zeitraum zu einem Tag; ohne Angabe der laufende
      def period_for(arguments)
        return planner.current_period if arguments['period'].blank?

        date = Date.iso8601(arguments['period'].to_s)
        planner.periods.find { |period| period.include?(date) } ||
          raise(RedmineMcpPlugin::ToolError, "No open period contains #{date}. Open periods: #{open_periods}.")
      rescue Date::Error
        raise RedmineMcpPlugin::ToolError, 'period must be a date (YYYY-MM-DD).'
      end

      def open_periods
        planner.periods.map { |period| "#{period.label} (#{period.starts_on}..#{period.ends_on})" }.join(', ')
      end

      def week_payload(period)
        running = period.equal?(planner.periods.first)
        {
          period: { label: period.label, starts_on: period.starts_on.iso8601, ends_on: period.ends_on.iso8601,
                    state: running ? 'running' : 'planned', absence_days: period.absence_days },
          important: period.important_points,
          projects: planner.groups(period).map { |group| group_payload(group, period, running) },
          hours_booked: running ? planner.booked_hours(period).round(2) : nil
        }.compact
      end

      def group_payload(group, period, running)
        {
          id: group.project.id, identifier: group.project.identifier, name: group.project.name,
          ongoing_topics: group.standings.map do |standing|
            issue_payload(standing.issue).merge(running ? { hours_booked: planner.booked_for(standing.issue, period).round(2) } : {})
          end,
          issues: group.items.map do |item|
            issue_payload(item.issue).merge(
              done: planner.done?(item), planned_hours: item.planned_hours&.to_f, long_running: item.long?,
              hours_booked: running ? planner.booked_for(item.issue, period).round(2) : nil
            ).compact
          end,
          points: group.points.map { |point| point_payload(point) }
        }
      end

      def issue_payload(issue)
        { id: issue.id, subject: issue.subject, project: issue.project.name, status: issue.status.name }
      end

      def point_payload(point)
        { id: point.id, text: point.text, done: point.done, project: point.project.name }
      end
    end

    class PlanWeek < Base
      tool_name 'plan_week'
      title 'Planning: show week'
      description 'Team Planning: the plan of the authenticated user for one period (usually a week) – what matters, ' \
                  'and per project the ongoing topics, the planned issues (done or open, hours) and the points ' \
                  '(free notes without an issue). Without period: the running one.'
      input_schema('type' => 'object', 'properties' => { 'period' => PERIOD }, 'additionalProperties' => false)

      private

      def work(arguments)
        week_payload(period_for(arguments))
      end
    end

    class PlanSetImportant < Base
      tool_name 'plan_set_important'
      title 'Planning: set what matters'
      description 'Team Planning: replaces the list "what matters in this period" of the authenticated user. ' \
                  'Send the complete list in order; read it with plan_week first when you only want to add a point.'
      write true
      input_schema(
        'type' => 'object',
        'properties' => {
          'important' => { 'type' => 'array', 'items' => { 'type' => 'string', 'maxLength' => 300 },
                           'description' => 'All points, most important first. An empty list clears it.' },
          'period' => PERIOD
        },
        'required' => %w[important],
        'additionalProperties' => false
      )

      private

      def work(arguments)
        period = planner.period_for(period_for(arguments).starts_on)
        period.important_points = Array(arguments['important'])
        period.save!
        { period: period.label, important: period.important_points }
      end
    end

    class PlanAddPoint < Base
      tool_name 'plan_add_point'
      title 'Planning: add point'
      description 'Team Planning: adds a point (a free note without an issue: a question, an idea, a reminder) to a ' \
                  'project in the plan of the authenticated user. The point is filed under the main project.'
      write true
      input_schema(
        'type' => 'object',
        'properties' => {
          'project' => { 'type' => %w[string integer], 'description' => 'Project identifier or numeric id.' },
          'text' => { 'type' => 'string', 'maxLength' => 500, 'description' => 'The point, one line.' },
          'period' => PERIOD
        },
        'required' => %w[project text],
        'additionalProperties' => false
      )

      private

      def work(arguments)
        period = period_for(arguments)
        point = RedmineTeamPlanning::Points.new(planner).create(period_key: period.starts_on, project: fetch_project(arguments['project']),
                                                               text: arguments['text'])
        point_payload(point).merge(period: period.label)
      end
    end

    class PlanUpdatePoint < Base
      tool_name 'plan_update_point'
      title 'Planning: change point'
      description 'Team Planning: ticks a point of the authenticated user off (done), reopens it, or changes its text. ' \
                  'An empty text removes the point. Ids come from plan_week.'
      write true
      input_schema(
        'type' => 'object',
        'properties' => {
          'id' => { 'type' => 'integer', 'description' => 'Id of the point.' },
          'done' => { 'type' => 'boolean', 'description' => 'true: ticked off, false: open again.' },
          'text' => { 'type' => 'string', 'maxLength' => 500, 'description' => 'New text; empty removes the point.' }
        },
        'required' => %w[id],
        'additionalProperties' => false
      )

      private

      def work(arguments)
        points = RedmineTeamPlanning::Points.new(planner)
        point = points.find(arguments['id'])
        raise RedmineMcpPlugin::ToolError, "Point #{arguments['id']} not found in an open period." unless point

        updated = points.update(point, text: arguments.key?('text') ? arguments['text'].to_s : nil,
                                       done: arguments.key?('done') ? arguments['done'] == true : nil)
        updated ? point_payload(updated) : { id: point.id, removed: true }
      end
    end

    class PlanIssue < Base
      tool_name 'plan_issue'
      title 'Planning: plan issue'
      description 'Team Planning: puts an existing open issue into a period of the authenticated user (or moves it ' \
                  'there from another period, the backlog or "later"). An unassigned issue is assigned to the user.'
      write true
      input_schema(
        'type' => 'object',
        'properties' => { 'issue_id' => { 'type' => 'integer', 'description' => 'Issue to plan.' }, 'period' => PERIOD },
        'required' => %w[issue_id],
        'additionalProperties' => false
      )

      private

      def work(arguments)
        issue = Issue.visible(user).open.find_by(id: arguments['issue_id'])
        raise RedmineMcpPlugin::ToolError, "No visible open issue ##{arguments['issue_id']}." unless issue

        period = period_for(arguments)
        result = planner.move(issue, to: period.starts_on.iso8601)
        issue_payload(issue.reload).merge(period: period.label, moved_from: result[:from], assigned_to_you: result[:assigned])
      end
    end

    ALL = [PlanWeek, PlanSetImportant, PlanAddPoint, PlanUpdatePoint, PlanIssue].freeze
  end
end
