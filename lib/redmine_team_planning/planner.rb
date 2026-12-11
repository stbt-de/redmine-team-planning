# frozen_string_literal: true

module RedmineTeamPlanning
  # Planung einer Person, gesehen von einem Betrachter.
  #
  # Orte eines Tickets im Plan:
  #   "backlog"     offen, der Person zugewiesen, nirgends eingeplant
  #   "pool"        offen, niemandem zugewiesen (nur als Quelle)
  #   "standing"    Dauerthema, läuft jede Woche mit
  #   "later"       vorgemerkt ohne Zeitraum
  #   "YYYY-MM-DD"  in dem offenen Zeitraum, der an diesem Tag beginnt
  #
  # Der laufende Zeitraum ist der früheste nicht abgeschlossene; es folgen
  # drei weitere mit der eingestellten Länge.
  #
  # Innerhalb eines Zeitraums ist der Plan nach Projekt gegliedert: dem
  # obersten Projekt, das der Betrachter sehen darf. Je Projekt stehen
  # Dauerthemen, Tickets und Stichpunkte (freie Punkte ohne Ticket).
  class Planner
    class Error < StandardError; end

    FUTURE_PERIODS = 3

    # Ein Hauptprojekt in einem Zeitraum. references: Stichpunkte, aus denen ein
    # Ticket für jemand anderen wurde (nur als Verweis)
    Group = Struct.new(:project, :standings, :items, :points, :references, keyword_init: true)

    attr_reader :user, :viewer, :today

    def initialize(user, viewer = User.current, today: nil)
      @user = user
      @viewer = viewer
      @today = today || viewer.today
    end

    def editable?
      Access.edit?(viewer, user)
    end

    def own?
      viewer == user
    end

    def setting
      @setting ||= TeamPlanningUserSetting.for(user)
    end

    def weeks
      setting.weeks
    end

    def limit
      setting.item_limit
    end

    # Obergrenze je Zeitraum anzeigen? (Einstellung des Plugins)
    def limit?
      Settings.limit?
    end

    # --- Hauptprojekte ------------------------------------------------------

    # Hauptprojekt eines Projekts: das oberste Projekt darüber, das der Betrachter
    # sehen darf (ein privates Hauptprojekt verrät sonst seinen Namen)
    def main_project_for(project)
      @main_project_cache ||= {}
      @main_project_cache[project.id] ||= begin
        root = project.parent_id.nil? ? project : project.root
        if root.visible?(viewer)
          root
        else
          Project.visible(viewer)
                 .where("#{Project.table_name}.lft <= ? AND #{Project.table_name}.rgt >= ?", project.lft, project.rgt)
                 .reorder(:lft).first || project
        end
      end
    end

    # Hauptprojekte, für die sich ein Stichpunkt anlegen lässt: die der Projekte,
    # in denen die Person Mitglied ist
    def main_projects
      user.projects.active.to_a.select { |project| project.visible?(viewer) }
          .map { |project| main_project_for(project) }.uniq.sort_by { |project| project.name.downcase }
    end

    # Hauptprojekte, die sich einer Woche hinzufügen lassen: alle sichtbaren,
    # aktiven, die dort noch nicht vorkommen
    def addable_projects(groups)
      visible = Project.visible(viewer).active.to_a
      roots = visible.select { |project| project.parent_id.nil? }
      # sichtbare Unterprojekte, deren Hauptprojekt der Betrachter nicht sieht
      orphans = visible.reject do |project|
        project.parent_id.nil? || roots.any? { |root| root.lft < project.lft && root.rgt > project.rgt }
      end
      taken = groups.map { |group| group.project.id }
      (roots + orphans.map { |project| main_project_for(project) }).uniq
        .reject { |project| taken.include?(project.id) }.sort_by { |project| project.name.downcase }
    end

    # Projekte unter einem Hauptprojekt, in denen der Betrachter Tickets anlegen darf
    def ticket_projects(main)
      main.self_and_descendants.active.to_a.select { |project| viewer.allowed_to?(:add_issues, project) }
    end

    # Tickets, die noch nirgends eingeplant sind: unter einem Hauptprojekt
    # oder (main: nil) über alle Projekte. Ohne Suchtext: die der Person
    # zugewiesenen des Hauptprojekts; mit Suchtext (Titel oder Nummer): alle
    # offenen, egal wem zugewiesen. Über alle Projekte nur mit Suchtext.
    def candidates(main, query = nil, limit: 20)
      table = Issue.table_name
      query = query.to_s.strip
      return [] if main.nil? && query.empty?

      scope = plannable_issues.where.not(id: planned_issue_ids).where.not(status_id: done_status_ids)
      scope = scope.where(project_id: main.self_and_descendants.select(:id)) if main
      if query.empty?
        scope = scope.where(assigned_to_id: user.id)
      else
        like = "%#{Issue.sanitize_sql_like(query.downcase)}%"
        number = query.delete_prefix('#')
        scope = if number.match?(/\A\d+\z/)
                  scope.where("#{table}.id = ? OR LOWER(#{table}.subject) LIKE ?", number.to_i, like)
                else
                  scope.where("LOWER(#{table}.subject) LIKE ?", like)
                end
      end
      scope.includes(:status, :project, :assigned_to).order(priority_id: :desc, id: :desc).limit(limit).to_a
    end

    # Der Plan eines Zeitraums je Projekt, nach Name sortiert. extra:
    # Projekte, die auch ohne Einträge als leere Gruppe erscheinen
    def groups(period, standings: true, extra: [])
      list = {}
      fetch = lambda do |main|
        list[main.id] ||= Group.new(project: main, standings: [], items: [], points: [], references: [])
      end
      self.standings.each { |standing| fetch.call(main_project_for(standing.issue.project)).standings << standing } if standings
      items(period).each { |item| fetch.call(main_project_for(item.issue.project)).items << item }
      points(period).each { |point| fetch.call(main_project_for(point.project)).points << point }
      point_references(period).each { |point| fetch.call(main_project_for(point.project)).references << point }
      extra.each { |project| fetch.call(main_project_for(project)) }
      list.values.sort_by { |group| group.project.name.downcase }
    end

    # --- Zeiträume ---------------------------------------------------------

    def self.monday(date)
      date - (date.cwday - 1)
    end

    def current_period
      @current_period ||= user_periods.open.order(:starts_on).first ||
                          TeamPlanningPeriod.create!(user: user, starts_on: self.class.monday(today), weeks: weeks)
    end

    # Laufender und folgende Zeiträume; noch nicht angelegte bleiben ungespeichert
    def periods
      @periods ||= begin
        list = [current_period]
        start = current_period.ends_on + 1
        FUTURE_PERIODS.times do
          period = user_periods.open.find_by(starts_on: start) ||
                   TeamPlanningPeriod.new(user: user, starts_on: start, weeks: weeks)
          list << period
          start = period.ends_on + 1
        end
        list
      end
    end

    def period_for(key)
      date = key.is_a?(Date) ? key : Date.iso8601(key.to_s)
      period = periods.find { |p| p.starts_on == date }
      raise Error, l(:error_team_planning_unknown_period) unless period

      period.save! if period.new_record?
      period
    rescue Date::Error
      raise Error, l(:error_team_planning_unknown_period)
    end

    def past_period
      closed_periods.first
    end

    # Abgeschlossene Zeiträume, neueste zuerst
    def closed_periods
      user_periods.closed.order(starts_on: :desc)
    end

    # Abgeschlossener Zeitraum nach Beginn ("YYYY-MM-DD"), nil wenn unbekannt
    def closed_period(key)
      date = key.is_a?(Date) ? key : Date.iso8601(key.to_s)
      user_periods.closed.find_by(starts_on: date)
    rescue Date::Error
      nil
    end

    def older_closed_period(period)
      user_periods.closed.where(starts_on: ...period.starts_on).order(starts_on: :desc).first
    end

    def newer_closed_period(period)
      user_periods.closed.where('starts_on > ?', period.starts_on).order(:starts_on).first
    end

    # Notizen der Teamrunden, die in diesem Zeitraum stattfanden
    def round_notes(period)
      TeamPlanningRound.where(held_on: period.starts_on..period.ends_on).where.not(notes: [nil, '']).order(:held_on)
    end

    def effective_limit(period)
      days = period.workdays
      absent = period.absence_days.clamp(0, days)
      return 0 if absent >= days

      [(limit * (days - absent).to_f / days).round, 1].max
    end

    # --- Inhalte -----------------------------------------------------------

    # Tickets des Zeitraums, nach Projekt und darin nach Reihenfolge
    def items(period)
      return [] if period.new_record?

      visible_only(ordered(period.items.includes(issue: %i[status project tracker priority assigned_to]).to_a))
    end

    # Offene und abgehakte Stichpunkte des Zeitraums (ohne mitgenommene und
    # zu Tickets gewordene)
    def points(period)
      return [] if period.new_record?

      scope = period.closed? ? period.points.where(result: [nil, 'done', 'carried']) : period.points.active
      scope.includes(:project).to_a.select { |point| point.project&.visible?(viewer) }
    end

    # Stichpunkte, aus denen ein Ticket für jemand anderen wurde
    def point_references(period)
      return [] if period.new_record?

      period.points.where(result: 'ticket').includes(:project, issue: %i[status assigned_to]).to_a.select do |point|
        issue = point.issue
        issue && !issue.closed? && issue.assigned_to_id.present? && issue.assigned_to_id != user.id && issue.visible?(viewer)
      end
    end

    # Tickets, die der Betrachter nicht sehen darf, erscheinen nur als Anzahl
    def hidden_count(period)
      return 0 if period.new_record?

      period.items.size - items(period).size
    end

    def standings
      visible_only(TeamPlanningStanding.where(user_id: user.id).includes(issue: %i[status project]).order(:position, :id)
        .to_a).reject { |s| s.issue.closed? }
    end

    def later_items
      visible_only(TeamPlanningLaterItem.where(user_id: user.id).includes(issue: %i[status project]).order(:position, :id)
        .to_a)
    end

    def backlog
      plannable_issues.where(assigned_to_id: user.id)
           .where.not(id: planned_issue_ids).where.not(status_id: done_status_ids)
           .includes(:status, :project, :priority).order(priority_id: :desc, id: :desc).limit(300).to_a
    end

    def pool
      plannable_issues.where(assigned_to_id: nil)
           .where(updated_on: Settings.pool_months.months.ago..)
           .where.not(status_id: done_status_ids)
           .includes(:status, :project, :priority).order(priority_id: :desc, updated_on: :desc).limit(300).to_a
    end

    def done?(item)
      item.done || done_status_ids.include?(item.issue.status_id)
    end

    def done_status_ids
      @done_status_ids ||= Settings.done_status_ids
    end

    # Wie oft wurde das Ticket bei dieser Person schon weitergeschoben?
    def carries(issue)
      carry_counts[issue.id].to_i
    end

    def counted_items(period)
      items(period)
    end

    # --- Stunden -----------------------------------------------------------

    def booked_hours(period)
      time_entries(period).sum(:hours).to_f
    end

    def booked_for(issue, period)
      time_entries(period).where(issue_id: issue.id).sum(:hours).to_f
    end

    # Gebucht im Zeitraum auf Tickets, die weder geplant noch Dauerthema sind
    def booked_outside(period)
      inside = items(period).map(&:issue_id) + standings.map(&:issue_id)
      time_entries(period).where.not(issue_id: inside).or(time_entries(period).where(issue_id: nil)).sum(:hours).to_f
    end

    def booked_by_day(period)
      time_entries(period).group(:spent_on).sum(:hours).transform_values(&:to_f)
    end

    # --- Wo steht ein Ticket? ---------------------------------------------

    def location(issue)
      return 'standing' if TeamPlanningStanding.exists?(user_id: user.id, issue_id: issue.id)
      return 'later' if TeamPlanningLaterItem.exists?(user_id: user.id, issue_id: issue.id)

      item = open_items.find_by(issue_id: issue.id)
      return item.period.starts_on.iso8601 if item

      issue.assigned_to_id.nil? ? 'pool' : 'backlog'
    end

    def position_in(issue, location)
      case location
      when 'standing' then TeamPlanningStanding.where(user_id: user.id).order(:position, :id).pluck(:issue_id).index(issue.id)
      when 'later' then TeamPlanningLaterItem.where(user_id: user.id).order(:position, :id).pluck(:issue_id).index(issue.id)
      when /\A\d{4}-\d{2}-\d{2}\z/ then ordered(period_for(location).items.includes(issue: :project).to_a).map(&:issue_id).index(issue.id)
      end
    end

    # --- Änderungen --------------------------------------------------------

    # Verschiebt ein Ticket. Aus dem Pool wird es der Person zugewiesen.
    # Gibt zurück, wie es rückgängig zu machen ist.
    def move(issue, to:, position: nil)
      ensure_editable!
      from = location(issue)
      from_position = position_in(issue, from)
      assigned = false
      kept = nil

      TeamPlanningItem.transaction do
        if issue.assigned_to_id.nil? && to != 'pool'
          assign!(issue, user)
          assigned = true
        end
        kept = remove_from_plan(issue)
        place(issue, to, position, kept, from)
      end
      reset
      { from: from, position: from_position, assigned: assigned }
    end

    # Legt eine Aufgabe an und plant sie gleich ein
    def create_issue(subject:, project:, to:)
      ensure_editable!
      issue = Issue.new(project: project, author: viewer, subject: subject.to_s.strip,
                        tracker: Settings.tracker_for(project), priority: IssuePriority.default)
      issue.assigned_to = user unless to == 'pool'
      raise Error, l(:error_team_planning_not_allowed) unless viewer.allowed_to?(:add_issues, project)

      Issue.transaction do
        unless issue.save
          raise Error, issue.errors.full_messages.to_sentence
        end

        place(issue, to, nil, nil, 'backlog') unless %w[pool backlog].include?(to)
      end
      reset
      issue
    end

    def update_item(issue, attributes)
      ensure_editable!
      item = open_items.find_by(issue_id: issue.id)
      raise Error, l(:error_team_planning_not_planned) unless item

      previous = item.slice(:planned_hours, :kind, :until_on, :carry_ack).select { |key, _| attributes.key?(key.to_sym) || (key == 'until_on' && attributes.key?(:kind)) }
      item.planned_hours = attributes[:planned_hours].presence if attributes.key?(:planned_hours)
      item.carry_ack = attributes[:carry_ack].to_i if attributes.key?(:carry_ack)
      if attributes.key?(:kind)
        item.kind = attributes[:kind]
        item.until_on = item.long? ? attributes[:until_on].presence : nil
      end
      raise Error, item.errors.full_messages.to_sentence unless item.save

      reset
      previous
    end

    def set_absence(period_key, days)
      ensure_editable!
      period = period_for(period_key)
      previous = period.absence_days
      period.update!(absence_days: days.to_i.clamp(0, period.workdays))
      reset
      previous
    end

    def update_settings(weeks: nil, limit: nil)
      ensure_editable!
      TeamPlanningUserSetting.transaction do
        old_weeks = setting.weeks
        setting.weeks = weeks.to_i if weeks.present?
        setting.item_limit = limit.to_i if limit.present?
        raise Error, setting.errors.full_messages.to_sentence unless setting.save

        regroup_future_periods if setting.weeks != old_weeks
      end
      reset
    end

    # Aus dem Plan nehmen und die Zuweisung entfernen: zurück in den Pool
    def unassign(issue)
      ensure_editable!
      TeamPlanningItem.transaction do
        remove_from_plan(issue)
        assign!(issue, nil)
      end
      reset
    end

    def reset
      @periods = @current_period = @carry_counts = nil
      @open_items = nil
    end

    def ensure_editable!
      raise Error, l(:error_team_planning_not_allowed) unless editable?
    end

    private

    def l(*args)
      ::I18n.t(*args)
    end

    # Reihenfolge wie auf dem Board: nach Projekt, darin nach Position. Die
    # Position zählt über den ganzen Zeitraum, deshalb zuerst nach Projekt.
    def ordered(items)
      items.sort_by { |item| [main_project_for(item.issue.project).name.downcase, item.position, item.id.to_i] }
    end

    # Offene, sichtbare Tickets aus aktiven Projekten. Issue.visible lässt
    # geschlossene Projekte drin; dort ist alles schreibgeschützt.
    def plannable_issues
      Issue.visible(viewer).open.joins(:project).where(projects: { status: Project::STATUS_ACTIVE })
    end

    def user_periods
      TeamPlanningPeriod.where(user_id: user.id)
    end

    def open_items
      TeamPlanningItem.joins(:period).merge(user_periods.open).where(team_planning_periods: { user_id: user.id })
    end

    def planned_issue_ids
      open_items.pluck(:issue_id) +
        TeamPlanningStanding.where(user_id: user.id).pluck(:issue_id) +
        TeamPlanningLaterItem.where(user_id: user.id).pluck(:issue_id)
    end

    def carry_counts
      @carry_counts ||= TeamPlanningItem.joins(:period).where(team_planning_periods: { user_id: user.id },
                                                               result: 'carried').group(:issue_id).count
    end

    def visible_only(records)
      ids = Issue.visible(viewer).where(id: records.map(&:issue_id)).pluck(:id).to_set
      records.select { |record| ids.include?(record.issue_id) }
    end

    def time_entries(period)
      scope = TimeEntry.where(user_id: user.id, spent_on: period.starts_on..period.ends_on)
      own? ? scope : scope.merge(TimeEntry.visible(viewer))
    end

    # Entfernt das Ticket aus offenen Zeiträumen, Später und Dauerthemen.
    # Gibt die Eigenschaften des Plan-Eintrags zurück (Stunden, Langläufer).
    def remove_from_plan(issue)
      kept = nil
      open_items.where(issue_id: issue.id).find_each do |item|
        kept = item.slice(:kind, :until_on, :planned_hours, :origin, :carry_ack)
        item.destroy
      end
      TeamPlanningStanding.where(user_id: user.id, issue_id: issue.id).delete_all
      TeamPlanningLaterItem.where(user_id: user.id, issue_id: issue.id).delete_all
      kept
    end

    def place(issue, to, position, kept, from)
      case to
      when 'backlog', 'pool'
        nil
      when 'standing'
        insert(TeamPlanningStanding.where(user_id: user.id), TeamPlanningStanding.new(user: user, issue: issue), position)
      when 'later'
        insert(TeamPlanningLaterItem.where(user_id: user.id), TeamPlanningLaterItem.new(user: user, issue: issue), position)
      else
        period = period_for(to)
        item = TeamPlanningItem.new(period: period, issue: issue, **(kept || {}).symbolize_keys.except(:origin))
        item.origin = origin_for(period, from, kept)
        insert_item(period, item, position)
      end
    end

    # Ungeplant: kam in den laufenden Zeitraum, nachdem er begonnen hat
    def origin_for(period, from, kept)
      if period == current_period && current_period.starts_on < today && from != period.starts_on.iso8601
        'unplanned'
      elsif kept && kept['origin'] == 'carried'
        'carried'
      else
        'planned'
      end
    end

    # Ticket an die Stelle setzen, an der es auf dem Board liegt: position
    # zählt in der Reihenfolge nach Projekt (siehe ordered)
    def insert_item(period, item, position)
      list = ordered(period.items.includes(issue: :project).to_a)
      list.insert(position.nil? ? list.size : position.to_i.clamp(0, list.size), item)
      list.each_with_index do |entry, n|
        entry.position = n
        entry.save! if entry.new_record? || entry.position_changed?
      end
    end

    def insert(scope, record, position)
      list = scope.order(:position, :id).to_a
      index = position.nil? ? list.size : position.to_i.clamp(0, list.size)
      list.insert(index, record)
      list.each_with_index do |entry, n|
        entry.position = n
        entry.save! if entry.new_record? || entry.position_changed?
      end
    end

    def assign!(issue, assignee)
      issue.init_journal(viewer)
      issue.safe_attributes = { 'assigned_to_id' => assignee&.id.to_s }
      if issue.assigned_to_id != assignee&.id
        raise Error, l(:error_team_planning_cannot_assign)
      end
      raise Error, issue.errors.full_messages.to_sentence unless issue.save
    end

    # Neue Länge: künftige Zeiträume neu einteilen, Tickets behalten ihre
    # Reihenfolge und landen im Zeitraum, in dem ihr alter Zeitraum begann
    def regroup_future_periods
      future = user_periods.open.where('starts_on > ?', current_period.starts_on).order(:starts_on).to_a
      moved = future.flat_map { |period| period.items.map { |item| [period.starts_on, item.attributes] } }
      future.each(&:destroy)
      reset
      moved.each do |starts_on, attributes|
        target = periods.drop(1).find { |p| p.include?(starts_on) }
        if target
          target.save! if target.new_record?
          TeamPlanningItem.create!(attributes.except('id', 'period_id', 'created_at', 'updated_at')
            .merge('period_id' => target.id, 'position' => target.items.count))
        else
          insert(TeamPlanningLaterItem.where(user_id: user.id),
                 TeamPlanningLaterItem.new(user: user, issue_id: attributes['issue_id']), nil)
        end
      end
    end
  end
end
