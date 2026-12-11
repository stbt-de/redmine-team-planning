# frozen_string_literal: true

require File.expand_path('../test_helper', __dir__)

class ClosingTest < ActiveSupport::TestCase
  include RedmineTeamPlanning::TestHelper
  fixtures(*RedmineTeamPlanning::TestHelper::FIXTURES)

  def setup
    setup_team_planning
    User.current = @jsmith
    @planner = planner_for(@jsmith, today: MONDAY + 4)
    @key = MONDAY.iso8601
  end

  # Voreinstellung statt Pflicht-Entscheidung: alles Offene geht mit
  def test_offenes_geht_ohne_entscheidung_in_den_naechsten_zeitraum
    issue = create_issue(assigned_to: @jsmith)
    @planner.move(issue, to: @key)
    closing = RedmineTeamPlanning::Closing.new(@planner)
    assert_equal({ issue.id => 'next' }, closing.decisions)

    closed = closing.call
    assert closed.closed?
    assert_equal 'carried', closed.items.find_by(issue_id: issue.id).result
    assert_equal [issue.id], @planner.items(@planner.current_period).map(&:issue_id)
  end

  def test_zwischenstand_speichern_schliesst_nicht_ab
    to_backlog = create_issue(assigned_to: @jsmith)
    stays = create_issue(assigned_to: @jsmith)
    standing = create_issue(assigned_to: @jsmith)
    [to_backlog, stays].each { |issue| @planner.move(issue, to: @key) }
    @planner.move(standing, to: 'standing')
    closing = RedmineTeamPlanning::Closing.new(@planner)

    closing.save_draft(decisions: { to_backlog.id.to_s => 'backlog', stays.id.to_s => 'next' },
                       review: { good: 'Lief', bad: '', change: '' }, notes: 'Merken',
                       standing_notes: { standing.id.to_s => 'Updates eingespielt' },
                       important: ['Advent fertig', '', 'Lagerräumung'], deep_dive: 'Gutscheincode', outlook: 'Videoschnitt',
                       done: %w[review open unbekannt])

    period = @planner.current_period.reload
    assert_nil period.closed_at
    assert_equal 'Lief', period.review_good
    assert_equal 'Merken', period.notes
    assert_equal 'Updates eingespielt', period.standing_note(standing.id)
    assert_equal %w[review open], period.sections_done
    closing = RedmineTeamPlanning::Closing.new(planner_for(@jsmith, today: MONDAY + 4))
    assert_equal({ to_backlog.id => 'backlog', stays.id => 'next' }, closing.decisions)
    upcoming = closing.next_period
    assert_equal ['Advent fertig', 'Lagerräumung'], upcoming.important_points
    assert_equal 'Gutscheincode', upcoming.deep_dive
    assert_equal 'Videoschnitt', upcoming.outlook

    # Ein zweites Speichern ohne die Entscheidungen lässt sie stehen
    closing.save_draft(notes: 'Merken, zweiter Stand')
    assert_equal 'backlog', RedmineTeamPlanning::Closing.new(planner_for(@jsmith, today: MONDAY + 4)).decisions[to_backlog.id]

    # Abschließen ohne weitere Eingaben wendet den Zwischenstand an
    closed = RedmineTeamPlanning::Closing.new(planner_for(@jsmith, today: MONDAY + 4)).call
    assert_equal 'backlog', closed.items.find_by(issue_id: to_backlog.id).result
    assert_equal 'carried', closed.items.find_by(issue_id: stays.id).result
    assert_nil closed.reload.close_draft
  end

  def test_stichpunkte_gehen_mit_oder_sind_erledigt
    points = RedmineTeamPlanning::Points.new(@planner)
    goes = points.create(period_key: @key, project: @project, text: 'Kooperation anfragen')
    ticked = points.create(period_key: @key, project: @project, text: 'Gewinnspiel weiterleiten')
    decided = points.create(period_key: @key, project: @project, text: 'Magazinbeitrag')
    points.update(ticked, done: true)
    closing = RedmineTeamPlanning::Closing.new(@planner)
    assert_equal [goes.id, decided.id].sort, closing.open_points.map(&:id).sort

    closed = closing.call(points: { decided.id.to_s => 'done' })
    assert_equal({ goes.id => 'carried', ticked.id => 'done', decided.id => 'done' },
                 closed.points.to_h { |point| [point.id, point.result] })
    carried = @planner.points(@planner.current_period)
    assert_equal ['Kooperation anfragen'], carried.map(&:text)
    assert_equal 1, carried.first.carries
  end

  def test_abschluss_uebertraegt_legt_zurueck_und_schliesst
    to_next = create_issue(assigned_to: @jsmith)
    to_backlog = create_issue(assigned_to: @jsmith)
    to_close = create_issue(assigned_to: @jsmith)
    done = create_issue(assigned_to: @jsmith)
    long = create_issue(assigned_to: @jsmith)
    standing = create_issue(assigned_to: @jsmith)
    [to_next, to_backlog, to_close, done, long].each { |i| @planner.move(i, to: @key) }
    @planner.update_item(long, kind: 'long', until_on: (MONDAY + 14).iso8601)
    @planner.move(standing, to: 'standing')
    done.update!(status: IssueStatus.find(5))

    closed = RedmineTeamPlanning::Closing.new(@planner).call(
      decisions: { to_next.id.to_s => 'next', to_backlog.id.to_s => 'backlog', to_close.id.to_s => 'close' },
      review: { good: 'Gewinnspiel lief', bad: 'Video fehlt', change: '' }, focus: 'Advent fertig',
      notes: "Agentur wegen Videos anrufen\n- Rechnung prüfen"
    )

    assert closed.closed?
    assert_equal 'Gewinnspiel lief', closed.review_good
    assert_equal "Agentur wegen Videos anrufen\n- Rechnung prüfen", closed.notes
    results = closed.items.to_h { |item| [item.issue_id, item.result] }
    assert_equal({ to_next.id => 'carried', to_backlog.id => 'backlog', to_close.id => 'closed', done.id => 'done',
                   long.id => 'carried' }, results)

    current = @planner.current_period
    assert_equal MONDAY + 7, current.starts_on
    assert_equal ['Advent fertig'], current.important_points
    assert_equal [to_next.id, long.id].sort, @planner.items(current).map(&:issue_id).sort
    assert(@planner.items(current).all? { |item| item.origin == 'carried' })
    assert @planner.items(current).find { |item| item.issue_id == long.id }.long?
    assert to_close.reload.closed?
    assert_includes @planner.backlog.map(&:id), to_backlog.id
    assert_equal [standing.id], @planner.standings.map(&:issue_id), 'Dauerthemen laufen weiter'
    assert_equal 1, @planner.carries(to_next)
    assert_equal closed, @planner.past_period
  end

  def test_langlaeufer_nach_der_zielwoche_laesst_sich_entscheiden
    long = create_issue(assigned_to: @jsmith)
    @planner.move(long, to: @key)
    @planner.update_item(long, kind: 'long', until_on: MONDAY.iso8601)
    closing = RedmineTeamPlanning::Closing.new(@planner)
    assert_equal [long.id], closing.open_items.map(&:issue_id)
    assert_empty closing.automatic_items
  end

  def test_dauerthema_beim_abschluss_beenden
    standing = create_issue(assigned_to: @jsmith)
    @planner.move(standing, to: 'standing')
    RedmineTeamPlanning::Closing.new(@planner).call(decisions: {}, end_standing: [standing.id])
    assert_empty @planner.standings
    assert standing.reload.closed?
  end

  def test_dreimal_uebertragen_wird_gezaehlt
    issue = create_issue(assigned_to: @jsmith)
    @planner.move(issue, to: @key)
    3.times do |n|
      planner = planner_for(@jsmith, today: MONDAY + (7 * n) + 4)
      RedmineTeamPlanning::Closing.new(planner).call(decisions: { issue.id => 'next' })
    end
    assert_equal 3, planner_for(@jsmith, today: MONDAY + 25).carries(issue)
  end
end
