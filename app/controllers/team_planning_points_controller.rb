# frozen_string_literal: true

# Stichpunkte auf dem Board und im Wochenwechsel. Antwortet mit JSON:
#   { id:, message: }   oder   { error: }
class TeamPlanningPointsController < ApplicationController
  before_action :require_login
  before_action :find_user
  before_action :find_point, except: :create

  rescue_from RedmineTeamPlanning::Planner::Error do |e|
    render json: { error: e.message }, status: 422
  end

  def create
    project = Project.visible.find_by(id: params[:project_id])
    point = points.create(period_key: params[:period].to_s, project: project, text: params[:text])
    respond(l(:notice_team_planning_point_created), id: point.id)
  end

  def update
    done = params.key?(:done) ? ActiveModel::Type::Boolean.new.cast(params[:done]) : nil
    point = points.update(@point, text: params.key?(:text) ? params[:text].to_s : nil, done: done)
    respond(point ? l(:notice_successful_update) : l(:notice_team_planning_point_removed), id: point&.id)
  end

  def destroy
    points.destroy(@point)
    respond(l(:notice_team_planning_point_removed))
  end

  # Auswahl für "Ticket daraus erstellen": Projekte unter dem Hauptprojekt mit Trackern
  # und den Personen, denen sich dort etwas zuweisen lässt
  def ticket_options
    projects = points.ticket_projects(@point)
    render json: {
      subject: @point.text, project_name: @point.project.name, period: @point.period.label, me: @user.id,
      projects: projects.map do |project|
        default_tracker = RedmineTeamPlanning::Settings.tracker_for(project)
        { id: project.id, name: project.self_and_ancestors.map(&:name).join(' » '),
          trackers: project.trackers.map { |tracker| { id: tracker.id, name: tracker.name, default: tracker == default_tracker } },
          members: project.assignable_users.select { |member| member.is_a?(User) }.sort_by { |member| member.name.downcase }
                          .map { |member| { id: member.id, name: member.name } } }
      end
    }
  end

  def convert
    project = Project.visible.find_by(id: params[:project_id])
    issue = points.convert(@point, project: project, subject: params[:subject], assigned_to_id: params[:assigned_to_id],
                                   tracker_id: params[:tracker_id], description: params[:description],
                                   estimated_hours: parse_hours(params[:estimated_hours]))
    message = if issue.assigned_to_id == @user.id
                l(:notice_team_planning_point_ticket_planned, issue: "##{issue.id}", period: @point.period.label)
              elsif issue.assigned_to
                l(:notice_team_planning_point_ticket_assigned, issue: "##{issue.id}", name: issue.assigned_to.name)
              else
                l(:notice_team_planning_point_ticket_pool, issue: "##{issue.id}")
              end
    respond(message, issue_id: issue.id)
  end

  private

  def planner
    @planner ||= RedmineTeamPlanning::Planner.new(@user)
  end

  def points
    @points ||= RedmineTeamPlanning::Points.new(planner)
  end

  def find_user
    @user = params[:user_id].present? ? User.active.find_by(id: params[:user_id]) : User.current
    return if @user && RedmineTeamPlanning::Access.view?(User.current, @user)

    render json: { error: l(:error_team_planning_not_allowed) }, status: :forbidden
  end

  def find_point
    @point = points.find(params[:id])
    render json: { error: l(:error_team_planning_point_missing) }, status: :not_found unless @point
  end

  def respond(message, extra = {})
    TeamPlanningMailer.deliver_plan_changed(@user, User.current, message) unless @user == User.current
    render json: { message: message }.merge(extra)
  end

  def parse_hours(value)
    return nil if value.blank?

    number = value.to_s.tr(',', '.').to_f
    number.positive? ? number : nil
  end
end
