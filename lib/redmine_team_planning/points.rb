# frozen_string_literal: true

module RedmineTeamPlanning
  # Stichpunkte im Plan einer Person: anlegen, ändern, abhaken, entfernen
  # und zu einem Ticket machen. Geändert wird nur in offenen Zeiträumen.
  class Points
    attr_reader :planner

    def initialize(planner)
      @planner = planner
    end

    # Stichpunkt der Person in einem offenen Zeitraum; nil, wenn unbekannt
    def find(id)
      TeamPlanningPoint.active.joins(:period)
                       .where(team_planning_periods: { user_id: planner.user.id, closed_at: nil })
                       .find_by(id: id)
    end

    def create(period_key:, project:, text:)
      planner.ensure_editable!
      raise Planner::Error, I18n.t(:error_team_planning_project_missing) unless project&.visible?(planner.viewer)

      period = planner.period_for(period_key)
      main = planner.main_project_for(project)
      point = period.points.build(project: main, text: text.to_s.strip,
                                  position: period.points.maximum(:position).to_i + 1)
      raise Planner::Error, point.errors.full_messages.to_sentence unless point.save

      point
    end

    # Leerer Text entfernt den Stichpunkt
    def update(point, text: nil, done: nil)
      planner.ensure_editable!
      return destroy(point) if !text.nil? && text.to_s.strip.empty?

      point.text = text.to_s.strip unless text.nil?
      point.done = done unless done.nil?
      raise Planner::Error, point.errors.full_messages.to_sentence unless point.save

      point
    end

    def destroy(point)
      planner.ensure_editable!
      point.destroy
      nil
    end

    # Projekte unter dem Hauptprojekt, in denen der Betrachter Tickets anlegen darf, mit
    # Trackern und den Personen, denen sich dort etwas zuweisen lässt
    def ticket_projects(point)
      planner.ticket_projects(point.project)
    end

    # Macht aus dem Stichpunkt ein Ticket. Der Person selbst zugewiesen
    # ersetzt es den Stichpunkt im selben Zeitraum; jemand anderem
    # zugewiesen bleibt es als Verweis stehen; ohne Zuweisung geht es in den Pool.
    def convert(point, project:, subject:, assigned_to_id: nil, tracker_id: nil, description: nil, estimated_hours: nil)
      planner.ensure_editable!
      unless project && ticket_projects(point).include?(project)
        raise Planner::Error, I18n.t(:error_team_planning_project_missing)
      end

      issue = Issue.new(project: project, author: planner.viewer, subject: subject.to_s.strip,
                        priority: IssuePriority.default, description: description.presence)
      issue.tracker = project.trackers.find_by(id: tracker_id) || Settings.tracker_for(project)
      issue.estimated_hours = estimated_hours if estimated_hours
      assignee = project.assignable_users.detect { |user| user.id == assigned_to_id.to_i } if assigned_to_id.present?
      raise Planner::Error, I18n.t(:error_team_planning_cannot_assign) if assigned_to_id.present? && assignee.nil?

      issue.assigned_to = assignee
      TeamPlanningPoint.transaction do
        raise Planner::Error, issue.errors.full_messages.to_sentence unless issue.save

        point.update!(result: 'ticket', issue: issue)
        planner.move(issue, to: point.period.starts_on.iso8601) if assignee == planner.user
      end
      planner.reset
      issue
    end
  end
end
