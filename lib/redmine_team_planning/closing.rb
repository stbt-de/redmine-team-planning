# frozen_string_literal: true

module RedmineTeamPlanning
  # Wochenwechsel: den laufenden Zeitraum abschließen und den nächsten
  # vorbereiten.
  #
  # Alles Offene geht von selbst in den nächsten Zeitraum mit; entschieden
  # werden nur die Ausnahmen (Ticket: Backlog oder schließen, Stichpunkt:
  # erledigt). Langläufer (bis zu ihrer Zielwoche) und Dauerthemen laufen
  # ohnehin weiter.
  #
  # Vor dem Abschluss lässt sich alles als Zwischenstand speichern
  # (save_draft): Rückblick, Notizen und was am Dauerthema gemacht wurde im
  # laufenden Zeitraum; "wichtig", "detaillierter reingehen" und Ausblick im
  # nächsten; die Entscheidungen und die erledigten Abschnitte im
  # Zwischenstand (close_draft). Am Plan ändert das nichts.
  class Closing
    DECISIONS = %w[next backlog close].freeze
    POINT_DECISIONS = %w[next done].freeze

    attr_reader :planner

    def initialize(planner)
      @planner = planner
    end

    def period
      planner.current_period
    end

    def next_period
      planner.periods[1]
    end

    def items
      planner.items(period)
    end

    def done_items
      items.select { |item| planner.done?(item) }
    end

    # Langläufer, deren Zielwoche nicht vor dem nächsten Zeitraum liegt
    def automatic_items
      items.reject { |item| planner.done?(item) }.select do |item|
        item.long? && (item.until_on.nil? || item.until_on >= next_period.starts_on)
      end
    end

    def open_items
      items.reject { |item| planner.done?(item) } - automatic_items
    end

    def points
      planner.points(period)
    end

    def done_points
      points.select(&:done)
    end

    def open_points
      points.reject(&:done)
    end

    # --- Zwischenstand -------------------------------------------------------

    # Entscheidung je offenem Ticket; ohne Eintrag: "next"
    def decisions
      saved = period.close_draft_data.fetch('decisions', {}).to_h.transform_keys(&:to_i)
      open_items.to_h { |item| [item.issue_id, DECISIONS.include?(saved[item.issue_id]) ? saved[item.issue_id] : 'next'] }
    end

    # Entscheidung je offenem Stichpunkt; ohne Eintrag: "next"
    def point_decisions
      saved = period.close_draft_data.fetch('points', {}).to_h.transform_keys(&:to_i)
      open_points.to_h { |point| [point.id, POINT_DECISIONS.include?(saved[point.id]) ? saved[point.id] : 'next'] }
    end

    def ending_standings
      Array(period.close_draft_data['end_standing']).map(&:to_i)
    end

    # Zwischenstand speichern, ohne abzuschließen
    def save_draft(**input)
      planner.ensure_editable!
      TeamPlanningPeriod.transaction { write(input, draft: true) }
      period
    end

    # Abschließen. input wie save_draft:
    #   decisions: { issue_id => next|backlog|close }, points: { id => next|done },
    #   end_standing: [issue_id], review: { good:, bad:, change: }, notes:,
    #   standing_notes: { issue_id => Text }, important: [Text], deep_dive:, outlook:,
    #   done: [Abschnitt]
    def call(**input)
      planner.ensure_editable!
      closed_period = period
      TeamPlanningPeriod.transaction do
        write(input, draft: false)
        ticket_decisions = decisions
        open_point_decisions = point_decisions
        target = next_period
        target.save! if target.new_record?
        position = target.items.maximum(:position).to_i + 1

        done_items.each { |item| item.update!(result: 'done') }
        automatic_items.each do |item|
          item.update!(result: 'carried')
          position = carry(item, target, position)
        end
        open_items.each do |item|
          case ticket_decisions[item.issue_id]
          when 'backlog'
            item.update!(result: 'backlog')
          when 'close'
            close_issue(item.issue)
            item.update!(result: 'closed')
          else
            item.update!(result: 'carried')
            position = carry(item, target, position)
          end
        end
        done_points.each { |point| point.update!(result: 'done') }
        open_points.each do |point|
          if open_point_decisions[point.id] == 'done'
            point.update!(done: true, result: 'done')
          else
            carry_point(point, target)
          end
        end
        ending_standings.each { |issue_id| end_standing!(issue_id) }

        closed_period.update!(closed_at: Time.current, close_draft: nil)
      end
      planner.reset
      closed_period
    end

    # Dauerthema beenden: Ticket schließen und aus den Dauerthemen nehmen
    def end_standing!(issue_id)
      standing = TeamPlanningStanding.find_by(user_id: planner.user.id, issue_id: issue_id)
      return unless standing

      close_issue(standing.issue) unless standing.issue.closed?
      standing.destroy
    end

    private

    # Schreibt die Eingaben; fehlende Schlüssel bleiben, wie sie sind
    def write(input, draft:)
      current = period
      review = input[:review] || {}
      current.review_good = review[:good].presence if review.key?(:good)
      current.review_bad = review[:bad].presence if review.key?(:bad)
      current.review_change = review[:change].presence if review.key?(:change)
      current.notes = input[:notes].presence if input.key?(:notes)
      current.standing_notes_data = input[:standing_notes] if input.key?(:standing_notes)
      current.close_draft = draft_json(input, current.close_draft_data)
      current.save!

      target = next_period
      # focus: früherer Name von "wichtig" (ein Satz)
      target.important_points = input[:important] if input.key?(:important)
      target.important_points = [input[:focus]] if input[:focus].present? && !input.key?(:important)
      target.deep_dive = input[:deep_dive].presence if input.key?(:deep_dive)
      target.outlook = input[:outlook].presence if input.key?(:outlook)
      target.save! if !draft || target.persisted? || target.changed?
    end

    def draft_json(input, saved)
      data = saved.dup
      if input.key?(:decisions)
        ids = open_items.map(&:issue_id)
        data['decisions'] = input[:decisions].to_h.transform_keys(&:to_i)
                                             .select { |id, value| ids.include?(id) && DECISIONS.include?(value) && value != 'next' }
                                             .transform_keys(&:to_s)
      end
      if input.key?(:points)
        ids = open_points.map(&:id)
        data['points'] = input[:points].to_h.transform_keys(&:to_i)
                                       .select { |id, value| ids.include?(id) && value == 'done' }.transform_keys(&:to_s)
      end
      if input.key?(:end_standing)
        data['end_standing'] = Array(input[:end_standing]).map(&:to_i) & planner.standings.map(&:issue_id)
      end
      data['done'] = Array(input[:done]).map(&:to_s) & TeamPlanningPeriod::SECTIONS if input.key?(:done)
      data.reject { |_, value| value.blank? }.presence&.to_json
    end

    def carry(item, target, position)
      return position if target.items.exists?(issue_id: item.issue_id)

      TeamPlanningItem.create!(period: target, issue_id: item.issue_id, position: position, kind: item.kind,
                               until_on: item.until_on, planned_hours: item.planned_hours, origin: 'carried',
                               carry_ack: item.carry_ack)
      position + 1
    end

    # Stichpunkt in den nächsten Zeitraum mitnehmen; der alte bleibt als
    # "mitgenommen" im abgeschlossenen Zeitraum stehen
    def carry_point(point, target)
      point.update!(result: 'carried')
      TeamPlanningPoint.create!(period: target, project_id: point.project_id, text: point.text,
                                position: target.points.maximum(:position).to_i + 1, carries: point.carries + 1)
    end

    def close_issue(issue)
      status = issue.new_statuses_allowed_to(planner.viewer).find(&:is_closed?)
      raise Planner::Error, I18n.t(:error_team_planning_cannot_close, issue: "##{issue.id}") unless status

      issue.init_journal(planner.viewer)
      issue.status = status
      raise Planner::Error, issue.errors.full_messages.to_sentence unless issue.save
    end
  end
end
