# frozen_string_literal: true

module TeamPlanningHelper
  # Eigener Name: der Helfer hängt auch an MyController und darf Redmines
  # format_hours dort nicht ersetzen (sonst „1:30 h h“ in anderen Blöcken)
  def team_planning_hours(value)
    "#{format('%g', value.to_f.round(2)).tr('.', ',')} h"
  end

  def team_planning_user_param(user)
    user == User.current ? {} : { user_id: user.id }
  end

  # Personen, deren Planung der Betrachter sehen darf (eigene zuerst)
  def team_planning_people
    people = RedmineTeamPlanning::Access.team_members.select { |u| RedmineTeamPlanning::Access.view?(User.current, u) }
    people = [User.current] + (people - [User.current]) if RedmineTeamPlanning::Access.use?(User.current)
    people.uniq
  end

  def team_planning_person_select(user, url_options = {})
    options = team_planning_people.map do |person|
      label = person == User.current ? "#{person.name} (#{l(:label_team_planning_me)})" : person.name
      [label, url_for(url_options.merge(user_id: person == User.current ? nil : person.id))]
    end
    select_tag 'team_planning_user', options_for_select(options, url_for(url_options.merge(user_id: user == User.current ? nil : user.id))),
               class: 'team-planning-person', data: { navigate: true }, 'aria-label': l(:label_team_planning_person)
  end

  # Adressen und Orte für team_planning.js: data-* am Board (Planung) und an
  # der Woche (Meine Woche). current: der Zeitraum, in den "normale Aufgabe"
  # und "+ Ticket hinzufügen" einplanen; shown: Zeiträume im Menü "Verschieben nach"
  def team_planning_board_data(planner, current:, shown: planner.periods)
    up = team_planning_user_param(planner.user)
    locations = [['backlog', l(:label_team_planning_backlog)]] + shown.map { |period| [period.starts_on.iso8601, period.label] } +
                [['later', l(:label_team_planning_later)], ['standing', l(:label_team_planning_standing)]]
    {
      editable: planner.editable?, current: current.starts_on.iso8601,
      move_url: team_planning_move_path(0, up), item_url: team_planning_item_path(0, up),
      done_options_url: team_planning_done_options_path(0, up), complete_url: team_planning_complete_path(0, up),
      reopen_url: team_planning_reopen_path(0, up), unassign_url: team_planning_unassign_path(0, up),
      end_standing_url: team_planning_end_standing_path(0, up),
      points_url: team_planning_points_path(up), point_url: team_planning_point_path(0, up),
      point_ticket_url: team_planning_point_ticket_path(0, up),
      create_url: team_planning_issues_path(up), search_url: team_planning_issue_search_path(up),
      futures: planner.periods.drop(1).map { |period| [period.last_workday - 4, period.label] },
      locations: locations
    }
  end

  # Projekt-Icon aus redmine_project_icons, falls vorhanden; sonst ein Kürzel
  def team_planning_project_mark(project)
    root = project.root
    color = format('#%06x', (root.id * 2_654_435_761) % 0xFFFFFF & 0x777777)
    content_tag(:span, root.name.to_s.first.upcase, class: 'tp-picon', style: "background-color: #{color}",
                                                    title: project.name, 'aria-hidden': true)
  end

  def team_planning_status_class(issue, planner)
    return 'is-done' if planner.done_status_ids.include?(issue.status_id)

    "status-#{issue.status_id}"
  end

  def team_planning_result_label(result)
    l(:"label_team_planning_result_#{result}") if result.present?
  end

  # Rückblick und Notizen mit Redmines Textformatierung (Markdown oder
  # Textile wie in Tickets, #123 wird zum Link); leer: Gedankenstrich
  def team_planning_text(text)
    return content_tag(:p, '–', class: 'tp-hint') if text.blank?

    content_tag(:div, textilizable(text), class: 'wiki tp-wiki')
  end

  # Erste Zeilen als schlichter Text für Übersichten, ohne Formatierungszeichen
  def team_planning_text_lines(text, count = 1)
    text.to_s.lines.map { |line| team_planning_plain_line(line) }.reject(&:blank?).first(count)
  end

  def team_planning_plain_line(line)
    line.strip
        .sub(/\A(?:[-*+]\s+(?:\[[ xX]\]\s+)?|\d+[.)]\s+|#+\s+|>\s*)/, '') # Liste, Aufgabe, Überschrift, Zitat
        .gsub(/!?\[([^\]]*)\]\([^)]*\)/, '\1')                         # Links und Bilder
        .gsub(/(\*\*|__|~~|`)/, '')                                    # fett, durchgestrichen, Code
        .gsub(/(?<![\w*])[*_](\S(?:.*?\S)?)[*_](?![\w*])/, '\1')        # kursiv
        .strip
  end

  # Stand einer Person in den Abschlüssen (ClosingOverview::Entry)
  def team_planning_closing_state(entry, overview)
    period = entry.period
    case entry.state
    when :closed then l(:text_team_planning_closed_on, date: format_date(period.closed_at))
    when :running then l(:label_team_planning_closing_running, week: "KW #{period.ends_on.cweek}")
    when :open
      if period.ends_on < overview.week_start
        l(:label_team_planning_closing_behind, period: period.label)
      else
        l(:label_team_planning_closing_open)
      end
    else l(:label_team_planning_closing_none)
    end
  end

  def team_planning_people_count(count)
    count == 1 ? l(:label_team_planning_day_one) : l(:label_team_planning_days, count: count)
  end
end
