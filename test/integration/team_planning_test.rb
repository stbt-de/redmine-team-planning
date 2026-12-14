# frozen_string_literal: true

require File.expand_path('../test_helper', __dir__)

class TeamPlanningIntegrationTest < Redmine::IntegrationTest
  include RedmineTeamPlanning::TestHelper
  fixtures(*RedmineTeamPlanning::TestHelper::FIXTURES)

  def setup
    setup_team_planning
    travel_to MONDAY.in_time_zone.change(hour: 10) + 2.days
    User.where(id: [1, 2, 3]).update_all(language: 'de')
    log_user('jsmith', 'jsmith')
  end

  def log_in_as(login, password)
    reset!
    log_user(login, password)
  end

  def teardown
    travel_back
  end

  def json
    JSON.parse(response.body)
  end

  def test_board_zeigt_spalten_und_menue
    issue = create_issue(assigned_to: @jsmith, subject: 'Landingpage Ostern')
    get '/team_planning/board'
    assert_response :success
    assert_select '#top-menu a.team-planning', text: 'Planung'
    assert_select '.tp-col', minimum: 6 # Backlog, 4 Zeiträume, Später
    assert_select '.tp-cards[data-location=backlog] .tp-card[data-issue-id=?]', issue.id.to_s
    assert_select '.tp-cards[data-location=?]', MONDAY.iso8601
    assert_select 'a.tp-btn-primary', text: 'KW 48 abschließen · KW 49 planen'
    assert_select 'link[href*=team_planning]'
  end

  def test_ziehen_buchen_abhaken_ueber_json
    issue = create_issue(assigned_to: @jsmith)
    post "/team_planning/issues/#{issue.id}/move", params: { to: MONDAY.iso8601, position: 0 }, as: :json
    assert_response :success
    assert_match(/KW 48/, json['message'])
    assert_equal 'backlog', json.dig('undo', 'params', 'to')

    patch "/team_planning/issues/#{issue.id}", params: { planned_hours: '1,5' }, as: :json
    assert_response :success
    assert_equal 1.5, TeamPlanningItem.find_by(issue_id: issue.id).planned_hours.to_f

    post "/team_planning/issues/#{issue.id}/time", params: { hours: '0,5' }, as: :json
    assert_response :success
    entry = TimeEntry.where(issue_id: issue.id, user_id: @jsmith.id).last
    assert_equal 0.5, entry.hours

    delete "/team_planning/issues/#{issue.id}/time/#{entry.id}", as: :json
    assert_response :success
    assert_not TimeEntry.exists?(entry.id)

    get "/team_planning/issues/#{issue.id}/done_options"
    assert_equal [], json
    post "/team_planning/issues/#{issue.id}/complete", as: :json
    assert_response :success
    assert TeamPlanningItem.find_by(issue_id: issue.id).done
  end

  # Regression (23.11.2026, Browser-Test): Der Block schickt spent_on leer,
  # wenn der Zeitraum keinen Tag bis heute hat; Redmine meldete "Datum muss
  # ausgefüllt werden". Leeres Datum heißt jetzt: heute.
  def test_buchen_ohne_datum_bucht_auf_heute
    issue = create_issue(assigned_to: @jsmith)
    post "/team_planning/issues/#{issue.id}/time", params: { hours: '1', spent_on: '', comments: '', activity_id: '' }, as: :json
    assert_response :success, response.body
    assert_equal Date.current, TimeEntry.where(issue_id: issue.id).last.spent_on
  end

  def test_aufgabe_anlegen_und_abwesenheit
    post '/team_planning/issues', params: { subject: 'Neue Aufgabe', project_id: 1, to: (MONDAY + 7).iso8601 }, as: :json
    assert_response :success
    issue = Issue.find(json['issue_id'])
    assert_equal @jsmith, issue.assigned_to

    patch "/team_planning/periods/#{(MONDAY + 7).iso8601}/absence", params: { days: 2 }, as: :json
    assert_response :success
    assert_equal 2, TeamPlanningPeriod.find_by(user_id: @jsmith.id, starts_on: MONDAY + 7).absence_days
  end

  def test_fehler_kommen_als_json
    issue = create_issue(assigned_to: @jsmith)
    post "/team_planning/issues/#{issue.id}/move", params: { to: '2020-01-06' }, as: :json
    assert_response 422
    assert json['error'].present?
  end

  def test_fremde_planung_nur_lesen_fuer_mitarbeitende
    issue = create_issue(assigned_to: @jsmith)
    log_in_as('dlopper', 'foo')
    get "/team_planning?user_id=#{@jsmith.id}"
    assert_response :success
    assert_select '.tp-board.is-readonly'
    assert_select '.tp-banner', text: /Nur lesen/

    post "/team_planning/issues/#{issue.id}/move?user_id=#{@jsmith.id}", params: { to: MONDAY.iso8601 }, as: :json
    assert_response 422
    assert_equal 'backlog', planner_for(@jsmith).location(issue)
  end

  def test_projektleitung_bearbeitet_fremde_planung_mit_mail
    issue = create_issue(assigned_to: @dlopper)
    ActionMailer::Base.deliveries.clear
    perform_enqueued_jobs do
      post "/team_planning/issues/#{issue.id}/move?user_id=#{@dlopper.id}", params: { to: MONDAY.iso8601 }, as: :json
    end
    assert_response :success
    assert_equal MONDAY.iso8601, planner_for(@dlopper).location(issue)
    assert_equal [@dlopper.mail], ActionMailer::Base.deliveries.last&.to
  end

  def test_ohne_recht_kein_zugriff
    Role.find(2).remove_permission!(:use_team_planning, :view_others_team_planning)
    log_in_as('dlopper', 'foo')
    get '/team_planning'
    assert_response 403
  end

  # --- Zeiten der Woche (dev/run-tests.sh mit WITH_WORK_HOURS=1) -------------

  # Mit Work Hours und hinterlegter Arbeitszeit: gebucht gegen geplant, je Tag
  def test_abschluss_zeigt_zeiten_der_woche
    skip 'Plugin Work Hours nicht installiert' unless RedmineTeamPlanning::WorkHours.installed?

    RedmineWorkHours::Schedule.new(@jsmith).update('1' => '8', '2' => '8', '3' => '8', '4' => '8', '5' => '8')
    TimeEntry.where(user_id: @jsmith.id).delete_all
    issue = create_issue(assigned_to: @jsmith)
    TimeEntry.create!(project: issue.project, issue: issue, user: @jsmith, author: @jsmith, hours: 10, spent_on: MONDAY,
                      activity: TimeEntryActivity.shared.active.first)
    get '/team_planning/close'
    assert_response :success
    assert_select '#tp-s-times .wh-overview-figure', text: /75 %/
    assert_select '#tp-s-times .wh-overview-days li', 5
    assert_select '#tp-s-times .wh-overview-note.wh-off', 4
    assert_select 'link[href*=work_hours]'
    # kein eigener Abschnitt in der Leiste: ein Hinweis, kein Schritt
    assert_select '.tp-flow-link', 5
  end

  def test_abschluss_ohne_arbeitszeit_ohne_zeiten
    get '/team_planning/close'
    assert_response :success
    assert_select '#tp-s-times', 0
  end

  def test_abschliessen_ueber_formular
    issue = create_issue(assigned_to: @jsmith)
    planner_for(@jsmith).move(issue, to: MONDAY.iso8601)
    get '/team_planning/close'
    assert_response :success
    assert_select "input[type=radio][name='decisions[#{issue.id}]'][form=tp-close-form]", 3
    assert_select "input[type=radio][name='decisions[#{issue.id}]'][value=next][checked]", 1, 'Voreinstellung: geht mit'
    assert_select 'textarea#notes.wiki-edit'
    # Fünf Abschnitte mit Leiste, im Plan das Board mit Backlog und nächstem Zeitraum
    assert_select '.tp-flow-nav a.tp-flow-link', 5
    assert_select 'section.tp-flow-section', 5
    assert_select '#tp-s-plan .tp-board.is-next-only .tp-col', 2
    assert_select "#tp-s-plan .tp-col[data-period=?]", (MONDAY + 7).iso8601
    assert_select "#tp-s-plan [data-tp-carried-row='decisions[#{issue.id}]']"

    post '/team_planning/close', params: { decisions: { issue.id => 'next' }, review: { good: 'Lief' }, focus: 'Fokus',
                                           notes: 'Nur für mich' }
    assert_redirected_to '/team_planning'
    follow_redirect!
    assert_select '.flash.notice', text: /KW 48 abgeschlossen/
    closed = TeamPlanningPeriod.find_by(user_id: @jsmith.id, starts_on: MONDAY)
    assert_equal 'Lief', closed.review_good
    assert_equal 'Nur für mich', closed.notes
  end

  # Immer abschließbar: ohne Entscheidung geht das Offene mit
  def test_abschluss_ohne_entscheidung_nimmt_offenes_mit
    issue = create_issue(assigned_to: @jsmith)
    planner_for(@jsmith).move(issue, to: MONDAY.iso8601)
    post '/team_planning/close', params: { wk: '1' }
    assert_redirected_to '/team_planning'
    assert_equal [issue.id], planner_for(@jsmith).items(planner_for(@jsmith).current_period).map(&:issue_id)
  end

  def test_zwischenstand_automatisch_und_per_knopf
    issue = create_issue(assigned_to: @jsmith)
    planner_for(@jsmith).move(issue, to: MONDAY.iso8601)
    params = { wk: '1', decisions: { issue.id => 'backlog' }, review: { good: 'Lief' }, important: ['Advent', ''],
               deep_dive: 'Gutscheincode', outlook: 'Videoschnitt', notes: 'Merken', done: %w[review] }

    post '/team_planning/close/draft', params: params, xhr: true
    assert_response :success
    assert json['saved']
    period = TeamPlanningPeriod.find_by(user_id: @jsmith.id, starts_on: MONDAY)
    assert_nil period.closed_at
    assert_equal 'Lief', period.review_good

    post '/team_planning/close/draft', params: params
    assert_redirected_to '/team_planning/close'
    follow_redirect!
    assert_select '.flash.notice', text: /Zwischenstand gespeichert/
    assert_select "input[type=radio][name='decisions[#{issue.id}]'][value=backlog][checked]"
    assert_select 'input#tp-done-review[checked]'
    assert_select 'input#tp-done-open[checked]', 0
    assert_select '.tp-flow-link.is-done', 1
    assert_select "input[name='important[]'][value=Advent]"
    assert_select 'textarea#deep_dive', text: /Gutscheincode/
    assert_select 'textarea#outlook', text: /Videoschnitt/
    assert_select 'textarea#review_good', text: /Lief/

    # Ohne angekreuzten Abschnitt ist keiner mehr erledigt
    post '/team_planning/close/draft', params: params.except(:done), xhr: true
    assert_empty period.reload.sections_done
  end

  # Dauerthemen stehen im Wochenwechsel bei "Offenes" (weiterlaufen oder
  # beenden), nicht im Rückblick: dort stand sonst ein einzelnes Dauerthema
  # wie das einzige Ticket der Woche
  def test_wochenwechsel_dauerthemen_stehen_bei_offenem
    standing = create_issue(assigned_to: @jsmith, subject: 'Social Media')
    open_issue = create_issue(assigned_to: @jsmith, subject: 'Noch offen')
    planner = planner_for(@jsmith)
    planner.move(standing, to: 'standing')
    planner.move(open_issue, to: MONDAY.iso8601)

    get '/team_planning/close'
    assert_response :success
    assert_select '#tp-s-review .tp-nothing-done', text: /nichts abgehakt/
    assert_select '#tp-s-review a', text: 'Social Media', count: 0
    assert_select '#tp-s-open h3', text: /Offenes und Dauerthemen aus KW 48/
    assert_select '#tp-s-open .tp-standing-row a', text: 'Social Media'
    assert_select "#tp-s-open input[type=radio][name=?][value=keep][checked]", "standing[#{standing.id}]"
    assert_select "#tp-s-open input[name=?]", "standing_notes[#{standing.id}]"

    # "Läuft weiter" lässt das Dauerthema stehen, "Beenden" schließt es
    post '/team_planning/close/draft', params: { wk: '1', standing: { standing.id => 'keep' } }, xhr: true
    assert_empty RedmineTeamPlanning::Closing.new(planner_for(@jsmith)).ending_standings
    post '/team_planning/close', params: { wk: '1', standing: { standing.id => 'end' }, standing_notes: { standing.id => '3 Beiträge' } }
    assert_redirected_to '/team_planning'
    assert standing.reload.closed?
    assert_not TeamPlanningStanding.exists?(user_id: @jsmith.id, issue_id: standing.id)
    assert_equal '3 Beiträge', TeamPlanningPeriod.find_by(user_id: @jsmith.id, starts_on: MONDAY).standing_note(standing.id)
  end

  def test_stichpunkte_ueber_json
    post '/team_planning/points', params: { period: MONDAY.iso8601, project_id: 1, text: 'Kooperation anfragen' }, as: :json
    assert_response :success
    point = TeamPlanningPoint.find(json['id'])
    assert_equal 'Kooperation anfragen', point.text

    patch "/team_planning/points/#{point.id}", params: { done: true }, as: :json
    assert point.reload.done
    patch "/team_planning/points/#{point.id}", params: { text: 'Kooperation: Apfelstern' }, as: :json
    assert_equal 'Kooperation: Apfelstern', point.reload.text

    get '/team_planning/board'
    assert_select ".tp-col[data-period=?] .tp-group .tp-point[data-point-id=?] input[value=?]", MONDAY.iso8601, point.id.to_s,
                  'Kooperation: Apfelstern'
    assert_select ".tp-col[data-period=?] .tp-group .tp-point.is-new input", MONDAY.iso8601

    get "/team_planning/points/#{point.id}/ticket"
    assert_response :success
    assert_equal 'Kooperation: Apfelstern', json['subject']
    assert_includes json['projects'].map { |project| project['id'] }, 1
    assert_includes json['projects'].first['members'].map { |member| member['id'] }, @jsmith.id

    post "/team_planning/points/#{point.id}/ticket", params: { project_id: 1, subject: 'Kooperation mit Apfelstern',
                                                               assigned_to_id: @jsmith.id }, as: :json
    assert_response :success
    issue = Issue.find(json['issue_id'])
    assert_equal ['Kooperation mit Apfelstern', @jsmith.id], [issue.subject, issue.assigned_to_id]
    assert_match(/KW 48/, json['message'])

    delete "/team_planning/points/#{point.id}", as: :json
    assert_response :not_found, 'der Stichpunkt ist jetzt ein Ticket'
  end

  def test_board_gliedert_den_zeitraum_nach_projekt
    issue = create_issue(assigned_to: @jsmith, project: Project.find(3))
    planner_for(@jsmith).move(issue, to: MONDAY.iso8601)
    get '/team_planning/board'
    assert_select ".tp-col[data-period=?] .tp-group", MONDAY.iso8601, 1
    assert_select '.tp-group .tp-group-head', text: /eCookbook/
    assert_select ".tp-group .tp-cards[data-location=?] .tp-card[data-issue-id=?]", MONDAY.iso8601, issue.id.to_s
    assert_select '.tp-col .tp-meter', minimum: 1
  end

  def test_obergrenze_abgeschaltet
    Setting.plugin_redmine_team_planning = RedmineTeamPlanning::Settings::DEFAULTS.merge('use_limit' => '0')
    get '/team_planning/board'
    assert_select '.tp-col .tp-meter', 0
    assert_select '.tp-col-count', text: /0 Tickets/
    assert_select '#team-planning-board[data-limit]', 0
    get '/team_planning/team'
    assert_response :success
    assert_select '.tp-person .tp-meter', 0
  end

  def test_teamrunde_mit_notizen
    get '/team_planning/team'
    assert_response :success
    assert_select '.tp-person', minimum: 2
    patch '/team_planning/round', params: { notes: 'Aktionen im Dezember' }, as: :json
    assert_response :success
    assert_equal 'Aktionen im Dezember', TeamPlanningRound.find_by(held_on: MONDAY + 7).notes
    get '/team_planning/team?mode=project'
    assert_response :success
  end

  def test_block_auf_meine_seite
    issue = create_issue(assigned_to: @jsmith, subject: 'Im Plan')
    planner_for(@jsmith).move(issue, to: MONDAY.iso8601)
    @jsmith.pref.my_page_layout = { 'top' => ['team_plan'] }
    @jsmith.pref.save!
    get '/my/page'
    assert_response :success
    assert_select '#block-team_plan .tp-wrow[data-issue-id=?]', issue.id.to_s
    assert_select '#block-team_plan .tp-wbook button[data-hours]', 3
  end

  # Regression: Redmine sucht den Namen des Blocks unter my.blocks.team_plan.
  # Ohne diesen Schlüssel stand in der Auswahl „Team plan“ statt „Planung“.
  def test_block_heisst_in_der_auswahl_planung
    with_settings default_language: 'de' do
      @jsmith.update!(language: 'de')
      get '/my/page'
      assert_response :success
      assert_select 'select#block-select option[value=team_plan]', text: 'Planung'
    end
  end

  # Regression: TeamPlanningHelper hing an MyController und ersetzte dort
  # Redmines format_hours (mit eigenem „ h“). Redmines Block „Aufgewendete
  # Zeit“ und andere Zeit-Blöcke zeigten dadurch „1,5 h h“.
  def test_meine_seite_behaelt_redmines_stundenformat
    TimeEntry.create!(project: @project, issue: Issue.find(1), user: @jsmith, author: @jsmith, hours: 1.5,
                      spent_on: @jsmith.today, activity: TimeEntryActivity.shared.active.first)
    @jsmith.pref.my_page_layout = { 'top' => %w[team_plan timelog] }
    @jsmith.pref.save!
    get '/my/page'
    assert_response :success
    assert_select '#block-timelog'
    assert_no_match(/\d h h\b/, response.body)
  end

  # Reiter: Meine Woche, Planung, Team – auf allen Seiten gleich
  def test_reiter_auf_allen_seiten
    %w[/team_planning /team_planning/board /team_planning/team /team_planning/closings /team_planning/periods
       /team_planning/close].each do |path|
      get path
      assert_response :success, path
      assert_select 'nav.tp-tabs a', 2
      assert_select 'nav.tp-tabs a[href=?]', '/team_planning', text: 'Meine Woche'
      assert_select 'nav.tp-tabs a[href=?]', '/team_planning/team', text: 'Team'
    end
    # Das Board ist kein Reiter: Knopf auf "Meine Woche", von dort ein Link zurück
    get '/team_planning'
    assert_select 'nav.tp-tabs a.selected', text: 'Meine Woche'
    assert_select '.tp-tools a[href=?]', '/team_planning/board', text: 'Über mehrere Wochen planen'
    get '/team_planning/board'
    assert_select 'nav.tp-tabs a.selected', text: 'Meine Woche'
    assert_select '.tp-tools a[href=?]', '/team_planning', text: '‹ Meine Woche'
    get '/team_planning/team'
    assert_select 'nav.tp-tabs a.selected', text: 'Team'
    # Abschlüsse hängen an der Team-Seite
    assert_select '.tp-tools a[href=?]', '/team_planning/closings', text: 'Abschlüsse'
  end

  def test_seite_team_ist_abschaltbar
    Setting.plugin_redmine_team_planning = RedmineTeamPlanning::Settings::DEFAULTS.merge('team_page' => '0')
    get '/team_planning'
    assert_response :success
    assert_select 'nav.tp-tabs', 0, 'mit nur einem Reiter entfällt die Leiste'
    %w[/team_planning/team /team_planning/closings].each do |path|
      get path
      assert_response :not_found, path
    end
    patch '/team_planning/round', params: { notes: 'Heimlich' }, as: :json
    assert_response :not_found
    assert_not RedmineTeamPlanning::TeamRound.new(nil, today: MONDAY).reminder_due?((MONDAY + 6).in_time_zone.change(hour: 17))
  end

  # --- Meine Woche -----------------------------------------------------------

  def test_meine_woche_zeigt_den_laufenden_zeitraum_je_projekt
    issue = create_issue(assigned_to: @jsmith, project: Project.find(3), subject: 'Adventsaktion')
    planner_for(@jsmith).move(issue, to: MONDAY.iso8601)
    planner_for(@jsmith).current_period.update!(important: "Lagerräumung\nGewinnspiel")

    get '/team_planning'
    assert_response :success
    assert_select 'h2', text: /Meine Woche\s+KW 48/
    assert_select '.tp-seg a[aria-pressed=true]', text: 'KW 48 · läuft'
    assert_select '.tp-seg a[href=?]', "/team_planning?period=#{(MONDAY + 7).iso8601}", text: 'KW 49 ›'
    assert_select 'a.tp-btn-primary[href=?]', '/team_planning/close', text: 'Wochenwechsel: KW 48 abschließen · KW 49 planen'
    assert_select '[data-tp-week] [data-tp-rows] > .tp-row input[name=?]', 'important[]', 3 # zwei Punkte und das freie Feld
    assert_select '[data-tp-rows] input[value=?]', 'Gewinnspiel'
    assert_select '.tp-week .tp-group', 1
    assert_select '.tp-week .tp-group[data-group-project=?] .tp-card[data-issue-id=?]', '1', issue.id.to_s
    assert_select '.tp-week .tp-group [data-tp-ticket-add=?]', '1'
    assert_select '.tp-week [data-tp-project-add]'
    assert_select '.tp-week .tp-col', 0
    assert_select 'textarea[data-tp-week-field=?]', 'review.good'
    assert_select 'textarea[data-tp-week-field=?]', 'notes'
  end

  def test_meine_woche_speichert_ohne_abzuschliessen
    patch '/team_planning/week', params: { period: MONDAY.iso8601, important: ['Lagerräumung', ' ', 'Gewinnspiel'],
                                           review: { bad: 'Zu viele Unterbrechungen' }, notes: 'Agentur anrufen' }, as: :json
    assert_response :success
    period = planner_for(@jsmith).current_period
    assert_equal %w[Lagerräumung Gewinnspiel], period.important_points
    assert_equal ['Zu viele Unterbrechungen', 'Agentur anrufen', nil], [period.review_bad, period.notes, period.closed_at]

    # nur was mitkommt, wird geschrieben; eine leere Liste leert
    patch '/team_planning/week', params: { period: MONDAY.iso8601, important: [] }, as: :json
    assert_equal [[], 'Agentur anrufen'], [period.reload.important_points, period.notes]

    # der Rückblick steht danach im Wochenwechsel
    get '/team_planning/close'
    assert_select 'textarea', text: /Zu viele Unterbrechungen/
  end

  def test_naechste_woche_ansehen_und_vorbereiten
    following = (MONDAY + 7).iso8601
    get '/team_planning', params: { period: following }
    assert_response :success
    assert_select '.tp-seg a[aria-pressed=true]', text: 'KW 49 · geplant'
    assert_select '.tp-seg a[href=?]', '/team_planning', text: '‹ KW 48'
    assert_select 'a.tp-btn-primary', 0, 'Wochenwechsel nur am laufenden Zeitraum'
    assert_select 'textarea[data-tp-week-field=?]', 'review.good', 0

    patch '/team_planning/week', params: { period: following, important: ['Weihnachtsversand'] }, as: :json
    assert_response :success
    assert_equal ['Weihnachtsversand'], TeamPlanningPeriod.find_by(user_id: @jsmith.id, starts_on: MONDAY + 7).important_points

    get '/team_planning', params: { period: '2020-01-06' }
    assert_response :not_found
    patch '/team_planning/week', params: { period: '2020-01-06', important: ['x'] }, as: :json
    assert_response :not_found
  end

  def test_woche_einer_anderen_person_nur_lesen
    planner_for(@jsmith).current_period.update!(important: 'Lagerräumung', notes: 'Agentur anrufen')
    log_in_as('dlopper', 'foo')
    get '/team_planning', params: { user_id: @jsmith.id }
    assert_response :success
    assert_select 'h2', text: /Woche von John Smith/
    assert_select '.tp-banner a[href=?]', '/team_planning', text: 'Zurück zu meiner Woche'
    assert_select '[data-tp-week]', 0
    assert_select '.tp-important-read li', text: 'Lagerräumung'
    assert_select '[data-tp-ticket-add], [data-tp-project-add]', 0
    assert_select '.tp-week-more', text: /Agentur anrufen/

    patch '/team_planning/week', params: { user_id: @jsmith.id, period: MONDAY.iso8601, important: ['Fremd'] }, as: :json
    assert_response :forbidden
  end

  # "+ Projekt hinzufügen": ein Projekt ohne Einträge erscheint nur, solange
  # die Ansicht es mitschickt
  def test_projekt_ohne_eintraege_hinzufuegen
    get '/team_planning', params: { partial: 'week', period: MONDAY.iso8601 }
    assert_select '.tp-group', 0
    assert_select '[data-tp-project-pick=?]', '1'

    get '/team_planning', params: { partial: 'week', period: MONDAY.iso8601, projects: ['1'] }
    assert_select '.tp-group[data-group-project=?]', '1' do
      assert_select '.tp-group-blank'
      assert_select '[data-tp-project-remove=?]', '1'
      assert_select '.tp-point.is-new input'
      assert_select '[data-tp-ticket-add=?]', '1'
    end
    assert_select '[data-tp-project-pick=?]', '1', 0
  end

  def test_tickets_eines_projekts_suchen
    mine = create_issue(assigned_to: @jsmith, project: Project.find(1), subject: 'Feed: neue Holzarten')
    other = create_issue(assigned_to: @dlopper, project: Project.find(3), subject: 'Customizer: Bilder')
    planned = create_issue(assigned_to: @jsmith, project: Project.find(1), subject: 'Feed: schon geplant')
    planner_for(@jsmith).move(planned, to: MONDAY.iso8601)

    get '/team_planning/issues/search', params: { project_id: 1 }
    assert_response :success
    ids = json['issues'].map { |issue| issue['id'] }
    assert_includes ids, mine.id
    assert_not_includes ids, other.id, 'ohne Suchtext nur das eigene Backlog'
    assert_not_includes ids, planned.id
    assert_equal 'dir zugewiesen', json['issues'].find { |issue| issue['id'] == mine.id }['note']
    assert_includes json['projects'].map { |project| project['id'] }, 3, 'Unterprojekte zum Anlegen'

    get '/team_planning/issues/search', params: { project_id: 1, q: 'customizer' }
    assert_equal [[other.id, "bei #{@dlopper.name}"]], json['issues'].map { |issue| [issue['id'], issue['note']] }
    get '/team_planning/issues/search', params: { project_id: 1, q: "##{mine.id}" }
    assert_equal [mine.id], json['issues'].map { |issue| issue['id'] }
  end

  # Suche über alle Projekte: nur mit Suchtext, je Ticket mit seinem Hauptprojekt
  def test_tickets_ueber_alle_projekte_suchen
    here = create_issue(assigned_to: @jsmith, project: Project.find(3), subject: 'Feed: neue Holzarten')
    there = create_issue(project: Project.find(2), subject: 'Feed woanders')

    get '/team_planning/issues/search'
    assert_response :success
    assert_empty json['issues'], 'ohne Suchtext keine Treffer über alle Projekte'

    get '/team_planning/issues/search', params: { q: 'feed' }
    found = json['issues'].to_h { |issue| [issue['id'], issue['project']] }
    assert_equal Project.find(1).name, found[here.id], 'Unterprojekt zählt zum Hauptprojekt'
    assert_equal Project.find(2).name, found[there.id]
    assert_empty json['projects']

    get '/team_planning'
    assert_select '.tp-week .tp-global-search input.tp-global-q'
  end

  # Block auf Meine Seite: je Projekt gegliedert, mit Stichpunkten, Suche und
  # "Ticket hinzufügen"; lädt sich über ?partial=widget selbst neu
  def test_block_zeigt_die_woche_je_projekt
    issue = create_issue(assigned_to: @jsmith, project: Project.find(3), subject: 'Im Plan')
    standing = create_issue(assigned_to: @jsmith, subject: 'Social Media')
    planner = planner_for(@jsmith)
    planner.move(issue, to: MONDAY.iso8601)
    planner.move(standing, to: 'standing')
    planner.current_period.update!(important: "Lagerräumung\nGewinnspiel")
    point = RedmineTeamPlanning::Points.new(planner).create(period_key: MONDAY.iso8601, project: Project.find(1), text: 'Agentur anrufen')
    @jsmith.pref.my_page_layout = { 'top' => ['team_plan'] }
    @jsmith.pref.save!

    get '/my/page'
    assert_response :success
    assert_select '#team-planning-board.tp-widget[data-board-url=?]', '/team_planning?partial=widget'
    assert_select '.tp-wboard[data-search-url][data-points-url]'
    assert_select '.tp-wimportant li', 2
    assert_select '.tp-wboard .tp-global-q'
    assert_select '.tp-wgroup[data-group-project=?]', '1' do
      assert_select '.tp-wrow[data-issue-id=?] [data-tp-check]', issue.id.to_s
      assert_select '.tp-wrow[data-issue-id=?] [data-tp-check]', standing.id.to_s, 0
      assert_select '.tp-wrow[data-issue-id=?] form[data-tp-book]', standing.id.to_s
      assert_select '.tp-point[data-point-id=?] input[value=?]', point.id.to_s, 'Agentur anrufen'
      assert_select '.tp-point.is-new input'
      assert_select '[data-tp-ticket-add=?]', '1'
    end
    assert_select '.tp-widget a[href=?]', '/team_planning', text: 'Woche öffnen'

    get '/team_planning', params: { partial: 'widget' }
    assert_response :success
    assert_select '.tp-wboard .tp-wgroup', 1
    assert_select '#top-menu', 0, 'nur der Inhalt des Blocks'

    # abgeschlossener Zeitraum: nachbuchen, sonst nur lesen
    closed_period(@jsmith, MONDAY - 7)
    get '/team_planning', params: { partial: 'widget', past: 1 }
    assert_select '.tp-wboard.is-readonly[data-editable=false]'
    assert_select '.tp-global-q, [data-tp-ticket-add], .tp-point.is-new', 0
  end

  def test_ziele_des_teams_sind_abschaltbar
    get '/team_planning/team'
    assert_select '[data-tp-saved-rows]', 0, 'ohne Einstellung keine Ziele'
    patch '/team_planning/round', params: { goals: ['Heimlich'] }, as: :json
    assert_nil TeamPlanningRound.find_by(held_on: MONDAY + 7)&.goals

    Setting.plugin_redmine_team_planning = RedmineTeamPlanning::Settings::DEFAULTS.merge('team_goals' => '1')
    patch '/team_planning/round', params: { goals: ['Adventsaktionen live', ''] }, as: :json
    assert_response :success
    round = TeamPlanningRound.find_by(held_on: MONDAY + 7)
    assert_equal ['Adventsaktionen live'], round.goal_list
    patch '/team_planning/round', params: { notes: 'Notiz' }, as: :json
    assert_equal ['Adventsaktionen live'], round.reload.goal_list, 'Notizen lassen die Ziele stehen'

    get '/team_planning/team'
    assert_select 'h2', text: /Team\s+KW 49/
    assert_select '[data-tp-saved-rows] input[value=?]', 'Adventsaktionen live'
    assert_select '.tp-person a[href=?]', "/team_planning?user_id=#{@dlopper.id}", text: 'Woche öffnen'
  end

  def test_abschluesse_zeigen_stand_je_person
    planner_for(@jsmith).current_period
    RedmineTeamPlanning::Closing.new(planner_for(@jsmith)).call(decisions: {})
    planner_for(@dlopper).current_period
    get '/team_planning/closings'
    assert_response :success
    assert_select 'h2', text: /Abschlüsse · KW 48/
    assert_select '.tp-closing-row', text: /#{@jsmith.name}.*abgeschlossen am/m
    assert_select '.tp-closing-row a[href=?]', "/team_planning/periods/#{MONDAY.iso8601}", text: 'Details und Rückblick'
    assert_select '.tp-closing-row .tp-state.is-open', minimum: 1
    assert_select '.tp-sub', text: /1 von \d+ abgeschlossen/

    get '/team_planning/closings', params: { week: (MONDAY - 7).iso8601 }
    assert_select 'h2', text: /KW 47/
    assert_select 'a.tp-btn', text: 'Woche vor der Teamrunde'
  end

  def test_abschluesse_nur_fuer_planende
    Role.find_each { |role| role.remove_permission!(:use_team_planning) }
    get '/team_planning/closings'
    assert_response :forbidden
  end

  def test_einstellungen_speichern
    log_in_as('admin', 'admin')
    get '/settings/plugin/redmine_team_planning'
    assert_response :success
    post '/settings/plugin/redmine_team_planning', params: { settings: {
      done_actions: { '0' => { label: 'Abrechnen', status_id: '3', assign: 'role:1', comment: '1', project_ids: [''] },
                      '1' => { label: '', status_id: '' } },
      meeting_wday: '2', reminder_enabled: '1'
    } }
    assert_response :redirect
    actions = RedmineTeamPlanning::Settings.done_actions
    assert_equal 1, actions.size
    assert_equal({ 'label' => 'Abrechnen', 'status_id' => 3, 'assign' => 'role:1', 'comment' => true, 'project_ids' => [] },
                 actions.first.except('id'))
    assert_equal 2, RedmineTeamPlanning::Settings.meeting_wday
  end

  def test_erledigt_status_automatisch_oder_selbst_gewaehlt
    IssueStatus.find(3).update!(name: '✅ Resolved')
    log_in_as('admin', 'admin')
    get '/settings/plugin/redmine_team_planning'
    assert_response :success
    assert_select 'input[name=?][value=auto][checked]', 'settings[done_status_mode]'
    # Vorbelegt ist, was gerade zählt; abgeschaltet, solange "Automatisch" gilt
    assert_select 'input#settings_done_status_3[checked][disabled]'
    assert_select 'input#settings_done_status_5[checked]'
    assert_select 'input#settings_done_status_1:not([checked])'

    post '/settings/plugin/redmine_team_planning', params: { settings: {
      done_status_mode: 'custom', done_status_ids: ['', '3', '5', '6']
    } }
    assert_response :redirect
    assert_equal [3, 5, 6], RedmineTeamPlanning::Settings.done_status_ids.sort
    get '/settings/plugin/redmine_team_planning'
    assert_select 'input[name=?][value=custom][checked]', 'settings[done_status_mode]'
    assert_select 'input#settings_done_status_3[checked]:not([disabled])'

    post '/settings/plugin/redmine_team_planning', params: { settings: { done_status_mode: 'auto' } }
    assert_includes RedmineTeamPlanning::Settings.done_status_ids, 3
    assert_not RedmineTeamPlanning::Settings.done_statuses_customized?
  end

  # --- Frühere Zeiträume ------------------------------------------------------

  def closed_period(user, starts_on, **attributes)
    TeamPlanningPeriod.create!(user: user, starts_on: starts_on, weeks: 1, closed_at: starts_on.to_time + 5.days, **attributes)
  end

  def test_detailseite_eines_abgeschlossenen_zeitraums
    issue = create_issue(assigned_to: @jsmith, subject: 'Startseite überarbeiten')
    period = closed_period(@jsmith, MONDAY - 14, focus: 'Startseite fertig', review_good: 'Abstimmung lief schnell',
                                                 review_bad: 'Zu viele Unterbrechungen', review_change: 'Fokuszeit am Vormittag')
    TeamPlanningItem.create!(period: period, issue: issue, position: 1, kind: 'normal', origin: 'planned', result: 'done')
    TeamPlanningRound.create!(held_on: MONDAY - 14, notes: 'Urlaubsplanung bis Freitag')
    TeamPlanningRound.create!(held_on: MONDAY - 7, notes: 'Notiz aus der Folgewoche')

    get "/team_planning/periods/#{(MONDAY - 14).iso8601}"
    assert_response :success
    assert_select 'h2', 'KW 46'
    assert_select '.tp-list-row', text: /Startseite überarbeiten/
    assert_select '.tp-pill.tp-result-done'
    assert_select '.tp-review-cols', text: /Abstimmung lief schnell/
    assert_select '.tp-review-cols', text: /Zu viele Unterbrechungen/
    assert_select '.tp-review-cols', text: /Fokuszeit am Vormittag/
    assert_select '.tp-panel', text: /Startseite fertig/
    assert_select '.tp-round-note', text: /Urlaubsplanung bis Freitag/
    assert_select '.tp-round-note', text: /Notiz aus der Folgewoche/, count: 0
  end

  def test_detailseite_nur_fuer_abgeschlossene_zeitraeume
    TeamPlanningPeriod.create!(user: @jsmith, starts_on: MONDAY, weeks: 1)
    get "/team_planning/periods/#{MONDAY.iso8601}"
    assert_response 404
    get '/team_planning/periods/2026-02-30'
    assert_response 404
  end

  def test_fremde_zeitraeume_nur_mit_recht
    closed_period(@jsmith, MONDAY - 7, review_good: 'Gut so')
    log_in_as('dlopper', 'foo')
    get "/team_planning/periods/#{(MONDAY - 7).iso8601}", params: { user_id: @jsmith.id }
    assert_response :success
    assert_select '.tp-review-cols', text: /Gut so/

    Role.find(2).remove_permission!(:view_others_team_planning)
    get "/team_planning/periods/#{(MONDAY - 7).iso8601}", params: { user_id: @jsmith.id }
    assert_response 403
    get '/team_planning/periods', params: { user_id: @jsmith.id }
    assert_response 403
  end

  def test_uebersicht_und_blaettern_im_board
    closed_period(@jsmith, MONDAY - 14, review_good: 'Älterer Rückblick')
    closed_period(@jsmith, MONDAY - 7, review_good: 'Neuerer Rückblick')

    get '/team_planning/periods'
    assert_response :success
    assert_select 'a.tp-period-link', 2
    assert_select '.tp-period-row', text: /Älterer Rückblick/

    # Board zeigt den letzten Zeitraum, blättert zum älteren und zurück
    get '/team_planning/board', params: { partial: 'board' }
    assert_select '.tp-col.is-past[data-past-on=?]', (MONDAY - 7).iso8601
    assert_select '[data-tp-past-nav=?]', (MONDAY - 14).iso8601
    get '/team_planning/board', params: { partial: 'board', past: (MONDAY - 14).iso8601 }
    assert_select '.tp-col.is-past[data-past-on=?]', (MONDAY - 14).iso8601
    assert_select '[data-tp-past-nav=?]', (MONDAY - 7).iso8601
    assert_select 'a[href=?]', "/team_planning/periods/#{(MONDAY - 14).iso8601}"
  end

  def test_zeitraum_nachtraeglich_bearbeiten
    period = closed_period(@jsmith, MONDAY - 7, review_good: 'Alt gut', focus: 'Alter Fokus')
    round = TeamPlanningRound.create!(held_on: MONDAY - 7, notes: 'Alte Notiz')
    path = "/team_planning/periods/#{(MONDAY - 7).iso8601}"

    get path
    assert_select 'a[href=?]', "#{path}?edit=1"
    get path, params: { edit: 1 }
    assert_select 'form.tp-period-form textarea#period_review_good', text: /Alt gut/
    assert_select "textarea#round_#{round.id}", text: /Alte Notiz/
    # Editor nur bei den Notizen, der Rückblick bleibt schlicht
    assert_select "textarea#round_#{round.id}.wiki-edit"
    assert_select 'textarea#period_review_good.wiki-edit', 0

    assert_select 'textarea#period_notes.wiki-edit'
    patch path, params: { period: { review_good: 'Neu gut', review_bad: 'Neu weniger gut', review_change: '', important: "Neuer Fokus\nZweiter Punkt",
                                    notes: '**Merken:** Angebot nachfassen' },
                          rounds: { round.id.to_s => 'Neue Notiz' } }
    assert_redirected_to path
    period.reload
    assert_equal 'Neu gut', period.review_good
    assert_equal 'Neu weniger gut', period.review_bad
    assert_nil period.review_change
    assert_equal ['Neuer Fokus', 'Zweiter Punkt'], period.important_points
    assert_equal '**Merken:** Angebot nachfassen', period.notes
    get path
    assert_select '.tp-personal-notes .wiki strong', 'Merken:'
    assert_equal 'Neue Notiz', round.reload.notes
  end

  def test_zeitraum_bearbeiten_nur_mit_recht
    period = closed_period(@jsmith, MONDAY - 7, review_good: 'Bleibt')
    path = "/team_planning/periods/#{(MONDAY - 7).iso8601}"
    log_in_as('dlopper', 'foo') # darf fremde Planung nur ansehen
    get path, params: { user_id: @jsmith.id, edit: 1 }
    assert_response :success
    assert_select 'form.tp-period-form', 0
    assert_select 'a[href*="edit=1"]', 0
    patch path, params: { user_id: @jsmith.id, period: { review_good: 'Geändert' } }
    assert_response 403
    assert_equal 'Bleibt', period.reload.review_good
  end

  def test_projektleitung_bearbeitet_fremden_rueckblick_mit_mail
    period = closed_period(@dlopper, MONDAY - 7, review_good: 'Alt')
    ActionMailer::Base.deliveries.clear
    perform_enqueued_jobs do
      patch "/team_planning/periods/#{(MONDAY - 7).iso8601}", params: { user_id: @dlopper.id, period: { review_good: 'Ergänzt' } }
    end
    assert_response :redirect
    assert_equal 'Ergänzt', period.reload.review_good
    assert(ActionMailer::Base.deliveries.any? { |m| m.to.include?(@dlopper.mail) })
  end

  def test_rueckblick_und_notizen_mit_textformatierung
    issue = create_issue(assigned_to: @jsmith, subject: 'Verlinktes Ticket')
    closed_period(@jsmith, MONDAY - 7, review_good: "**Wichtig** war\n\n- Punkt eins\n- Punkt zwei\n\n<script>alert(1)</script>",
                                       review_bad: "- **Fett** und `Code` am Anfang")
    TeamPlanningRound.create!(held_on: MONDAY - 7, notes: "Siehe ##{issue.id}\n\n1. erstens\n2. zweitens")

    with_settings text_formatting: 'common_mark' do
      get "/team_planning/periods/#{(MONDAY - 7).iso8601}"
      assert_response :success
      assert_select '.tp-review-cols .wiki strong', 'Wichtig'
      assert_select '.tp-review-cols .wiki li', 3
      assert_select '.tp-review-cols script', 0
      assert_select '.tp-round-note .wiki a[href=?]', "/issues/#{issue.id}"
      assert_select '.tp-round-note .wiki ol li', 2

      # Kurzfassungen ohne Markdown-Zeichen
      get '/team_planning/periods'
      assert_select '.tp-period-review', text: /Wichtig war/
      assert_select '.tp-period-review', text: /Fett und Code am Anfang/
      assert_select '.tp-period-review', text: /\*\*|`/, count: 0
    end
  end
end
