# frozen_string_literal: true

# Meine Woche, Planung (Board), Wochenwechsel und Team
class TeamPlanningController < ApplicationController
  before_action :require_login
  before_action :find_user, except: %i[team update_round closings]
  before_action :authorize_view, except: %i[team update_round closings]
  before_action :authorize_use, only: %i[team update_round closings]
  before_action :require_team_page, only: %i[team update_round closings]

  helper :team_planning
  # Abschnitt „Zeiten der Woche“ im Wochenwechsel
  helper WorkHoursHelper if RedmineTeamPlanning::WorkHours.installed?
  include TeamPlanningHelper

  # Meine Woche: ein offener Zeitraum im Detail, je Projekt
  def week
    @planner = RedmineTeamPlanning::Planner.new(@user)
    @period = shown_period
    return render_404 unless @period
    # Block "Planung" auf Meine Seite lädt sich nach Änderungen selbst neu
    if params[:partial] == 'widget'
      return render(partial: 'team_planning/widget', locals: { planner: @planner, past: params[:past].present? })
    end
    return unless params[:partial] == 'week'

    render partial: 'team_planning/week', locals: { planner: @planner, period: @period, extra: extra_projects }
  end

  # Wichtig-Liste, Rückblick und Notizen eines offenen Zeitraums speichern
  # (automatisch beim Tippen, JSON)
  def update_week
    @planner = RedmineTeamPlanning::Planner.new(@user)
    period = shown_period
    return render(json: { error: l(:error_team_planning_unknown_period) }, status: 404) unless period
    return render(json: { error: l(:error_team_planning_not_allowed) }, status: 403) unless @planner.editable?

    review = params.fetch(:review, {}).permit(:good, :bad, :change).to_h
    period.important_points = Array(params[:important]) if params.key?(:important)
    review.each { |key, text| period["review_#{key}"] = text.presence }
    period.notes = params[:notes].to_s.presence if params.key?(:notes)
    period.save!
    render json: { saved: true }
  end

  # Planung: das Board über die Zeiträume hinweg
  def board
    @planner = RedmineTeamPlanning::Planner.new(@user)
    # Im Board durch frühere Zeiträume blättern: ?past=YYYY-MM-DD
    @past = @planner.closed_period(params[:past]) if params[:past].present?
    return unless params[:partial] == 'board'

    # view=next: nur Backlog und nächster Zeitraum (Wochenwechsel, Abschnitt "Plan")
    render partial: 'team_planning/board', locals: { planner: @planner, past: @past, only_next: params[:view] == 'next' }
  end

  # Alle abgeschlossenen Zeiträume einer Person
  def periods
    @planner = RedmineTeamPlanning::Planner.new(@user)
    @periods = @planner.closed_periods.includes(:items).to_a
  end

  # Ein abgeschlossener Zeitraum: Bilanz, Tickets, Rückblick, Notizen der Runde
  def period
    @planner = RedmineTeamPlanning::Planner.new(@user)
    @period = @planner.closed_period(params[:starts_on])
    return render_404 unless @period

    @editing = params[:edit].present? && @planner.editable?
  end

  # Nachträglich ändern: Rückblick, Fokus und Notizen der Teamrunden im Zeitraum
  def update_period
    @planner = RedmineTeamPlanning::Planner.new(@user)
    @period = @planner.closed_period(params[:starts_on])
    return render_404 unless @period
    return deny_access unless @planner.editable?

    review = params.fetch(:period, {}).permit(:review_good, :review_bad, :review_change, :notes, :deep_dive, :outlook).to_h
    important = params.dig(:period, :important)
    TeamPlanningPeriod.transaction do
      @period.important_points = important.to_s.lines unless important.nil?
      @period.update!(review.transform_values(&:presence))
      notes = params.fetch(:rounds, {}).permit!.to_h
      @planner.round_notes(@period).where(id: notes.keys.map(&:to_i)).each do |round|
        round.update!(notes: notes[round.id.to_s].to_s)
      end
    end
    notify_owner(l(:text_team_planning_change_review, period: @period.label)) unless @user == User.current
    flash[:notice] = l(:notice_successful_update)
    redirect_to team_planning_period_path(@period.starts_on.iso8601, user_param)
  end

  def close
    @planner = RedmineTeamPlanning::Planner.new(@user)
    @closing = RedmineTeamPlanning::Closing.new(@planner)
  end

  # Zwischenstand speichern, ohne abzuschließen: per Knopf (Weiterleitung)
  # oder automatisch beim Tippen (JSON)
  def save_close_draft
    @planner = RedmineTeamPlanning::Planner.new(@user)
    @closing = RedmineTeamPlanning::Closing.new(@planner)
    period = @closing.save_draft(**closing_params)
    return render(json: { saved: true }) if request.xhr?

    flash[:notice] = l(:notice_team_planning_draft_saved, period: period.label)
    redirect_to team_planning_close_path(user_param)
  rescue RedmineTeamPlanning::Planner::Error => e
    return render(json: { error: e.message }, status: 422) if request.xhr?

    flash.now[:error] = e.message
    render :close, status: 422
  end

  def close_period
    @planner = RedmineTeamPlanning::Planner.new(@user)
    @closing = RedmineTeamPlanning::Closing.new(@planner)
    period = @closing.call(**closing_params)
    flash[:notice] = l(:notice_team_planning_period_closed, period: period.label, next: @planner.current_period.label)
    notify_owner(l(:text_team_planning_change_closed, period: period.label))
    redirect_to team_planning_path(user_param)
  rescue RedmineTeamPlanning::Planner::Error => e
    flash.now[:error] = e.message
    render :close, status: 422
  end

  def team
    @team_round = RedmineTeamPlanning::TeamRound.new
    @mode = params[:mode] == 'project' ? 'project' : 'person'
  end

  # Wer hat seinen Zeitraum abgeschlossen? (?week=YYYY-MM-DD, sonst die
  # Woche vor der nächsten Teamrunde)
  def closings
    @overview = RedmineTeamPlanning::ClosingOverview.new(User.current, week: params[:week])
  end

  def update_round
    team_round = RedmineTeamPlanning::TeamRound.new
    round = team_round.round
    round.notes = params[:notes].to_s if params.key?(:notes)
    round.goal_list = Array(params[:goals]) if params.key?(:goals) && RedmineTeamPlanning::Settings.team_goals?
    round.save!
    render json: { saved: true }
  end

  def settings
    planner = RedmineTeamPlanning::Planner.new(@user)
    planner.update_settings(weeks: params[:weeks], limit: params[:limit])
    render json: { message: l(:notice_team_planning_settings_saved) }
  rescue RedmineTeamPlanning::Planner::Error => e
    render json: { error: e.message }, status: 422
  end

  private

  def find_user
    @user = params[:user_id].present? ? User.active.find_by(id: params[:user_id]) : User.current
    render_404 unless @user
  end

  def authorize_view
    deny_access unless RedmineTeamPlanning::Access.view?(User.current, @user)
  end

  # Seite "Team" samt Abschlüssen lässt sich in den Einstellungen abschalten
  def require_team_page
    render_404 unless RedmineTeamPlanning::Settings.team_page?
  end

  def authorize_use
    deny_access unless RedmineTeamPlanning::Access.use?(User.current)
  end

  # Der gezeigte offene Zeitraum: der laufende oder ?period=YYYY-MM-DD
  def shown_period
    return @planner.current_period if params[:period].blank?

    @planner.periods.find { |period| period.starts_on.iso8601 == params[:period].to_s }
  end

  # Projekte, die für diese Ansicht zusätzlich als leere Gruppe erscheinen
  # ("+ Projekt hinzufügen", ?projects[]=)
  def extra_projects
    Project.visible.where(id: Array(params[:projects]).map(&:to_i)).to_a
  end

  # Eingaben des Wochenwechsels. Nur was das Formular mitschickt, wird
  # geschrieben (wk: Kennzeichen für das vollständige Formular – ohne
  # angekreuzte Kästchen käme sonst kein Schlüssel an)
  def closing_params
    input = {}
    full = params[:wk].present?
    input[:decisions] = params[:decisions]&.to_unsafe_h || {} if params[:decisions].present? || full
    input[:points] = params[:points]&.to_unsafe_h || {} if params[:points].present? || full
    # Dauerthemen: je Thema "keep" oder "end" (Wochenwechsel); die Liste end_standing[] gilt weiter
    if params[:standing].present?
      input[:end_standing] = params[:standing].to_unsafe_h.select { |_, decision| decision == 'end' }.keys
    elsif params.key?(:end_standing) || full
      input[:end_standing] = Array(params[:end_standing])
    end
    input[:done] = Array(params[:done]) if params.key?(:done) || full
    input[:review] = params[:review].permit(:good, :bad, :change).to_h.symbolize_keys if params[:review].present?
    input[:standing_notes] = params[:standing_notes].to_unsafe_h if params[:standing_notes].present?
    input[:important] = Array(params[:important]) if params.key?(:important) || full
    %i[notes deep_dive outlook focus].each { |key| input[key] = params[key].to_s if params.key?(key) }
    input
  end

  def user_param
    @user == User.current ? {} : { user_id: @user.id }
  end

  def notify_owner(change)
    TeamPlanningMailer.deliver_plan_changed(@user, User.current, change)
  end
end
