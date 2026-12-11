# frozen_string_literal: true

require File.expand_path('../test_helper', __dir__)

class PointsTest < ActiveSupport::TestCase
  include RedmineTeamPlanning::TestHelper
  fixtures(*RedmineTeamPlanning::TestHelper::FIXTURES)

  def setup
    setup_team_planning
    User.current = @jsmith
    @planner = planner_for(@jsmith)
    @points = RedmineTeamPlanning::Points.new(@planner)
    @key = MONDAY.iso8601
  end

  def test_anlegen_ordnet_dem_hauptprojekt_zu
    point = @points.create(period_key: @key, project: Project.find(3), text: '  Bilder aus Dieburg fehlen  ')
    assert_equal Project.find(1), point.project, 'Unterprojekt zählt zum Hauptprojekt'
    assert_equal 'Bilder aus Dieburg fehlen', point.text
    assert_equal @planner.current_period, point.period
    assert_equal point, @points.find(point.id)
  end

  def test_aendern_abhaken_und_leeren
    point = @points.create(period_key: @key, project: @project, text: 'Alt')
    @points.update(point, text: 'Neu')
    @points.update(point, done: true)
    assert_equal ['Neu', true], [point.reload.text, point.done]

    assert_nil @points.update(point, text: '   '), 'leerer Text entfernt den Stichpunkt'
    assert_nil TeamPlanningPoint.find_by(id: point.id)
  end

  def test_leerer_text_wird_nicht_angelegt
    assert_raises(RedmineTeamPlanning::Planner::Error) { @points.create(period_key: @key, project: @project, text: ' ') }
  end

  def test_fremde_planung_ohne_recht_nicht_aenderbar
    User.current = @dlopper
    foreign = RedmineTeamPlanning::Points.new(planner_for(@jsmith, @dlopper))
    assert_raises(RedmineTeamPlanning::Planner::Error) { foreign.create(period_key: @key, project: @project, text: 'Nein') }
  end

  def test_ticket_fuer_mich_ersetzt_den_stichpunkt_im_zeitraum
    point = @points.create(period_key: @key, project: @project, text: 'Newsletter-Teaser')
    issue = @points.convert(point, project: @project, subject: 'Newsletter-Teaser bauen', assigned_to_id: @jsmith.id,
                                   description: 'Für die Adventsaktion', estimated_hours: 2)

    assert_equal ['Newsletter-Teaser bauen', @jsmith.id, 2.0], [issue.subject, issue.assigned_to_id, issue.estimated_hours]
    assert_equal ['ticket', issue.id], [point.reload.result, point.issue_id]
    assert_equal [issue.id], @planner.items(@planner.current_period).map(&:issue_id)
    assert_empty @planner.points(@planner.current_period)
    assert_empty @planner.point_references(@planner.current_period)
  end

  def test_ticket_fuer_jemand_anderen_bleibt_als_verweis
    point = @points.create(period_key: @key, project: @project, text: 'Layout prüfen')
    issue = @points.convert(point, project: @project, subject: 'Layout prüfen', assigned_to_id: @dlopper.id)

    assert_equal @dlopper.id, issue.assigned_to_id
    assert_empty @planner.items(@planner.current_period)
    assert_equal [point.id], @planner.point_references(@planner.current_period).map(&:id)
    assert_includes planner_for(@dlopper).backlog.map(&:id), issue.id
  end

  def test_ticket_ohne_zuweisung_geht_in_den_pool
    point = @points.create(period_key: @key, project: @project, text: 'Idee')
    issue = @points.convert(point, project: @project, subject: 'Idee')

    assert_nil issue.assigned_to_id
    assert_empty @planner.point_references(@planner.current_period)
    assert_includes @planner.pool.map(&:id), issue.id
  end

  def test_ticket_nur_unter_dem_hauptprojekt
    point = @points.create(period_key: @key, project: @project, text: 'Falsches Projekt')
    assert_includes @points.ticket_projects(point), @project
    assert_raises(RedmineTeamPlanning::Planner::Error) do
      @points.convert(point, project: Project.find(2), subject: 'Falsches Projekt')
    end
    assert_nil point.reload.result
  end
end
