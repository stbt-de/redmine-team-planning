# frozen_string_literal: true

# Ein Planungszeitraum einer Person (Beginn Montag, Länge in Wochen)
class TeamPlanningPeriod < ApplicationRecord
  belongs_to :user
  has_many :items, -> { order(:position, :id) }, class_name: 'TeamPlanningItem', foreign_key: :period_id,
                                                  inverse_of: :period, dependent: :destroy
  has_many :points, -> { order(:position, :id) }, class_name: 'TeamPlanningPoint', foreign_key: :period_id,
                                                   inverse_of: :period, dependent: :destroy

  # Abschnitte des Wochenwechsels, die sich als erledigt markieren lassen
  SECTIONS = %w[review open important plan outlook].freeze

  validates :starts_on, presence: true, uniqueness: { scope: :user_id }
  validates :weeks, numericality: { only_integer: true, greater_than: 0, less_than: 5 }
  validates :absence_days, numericality: { only_integer: true, greater_than_or_equal_to: 0 }

  scope :open, -> { where(closed_at: nil) }
  scope :closed, -> { where.not(closed_at: nil) }

  def ends_on
    starts_on + (7 * weeks) - 1
  end

  # Arbeitstage Montag bis Freitag
  def workdays
    5 * weeks
  end

  def last_workday
    starts_on + (7 * (weeks - 1)) + 4
  end

  def include?(date)
    date >= starts_on && date <= ends_on
  end

  def closed?
    closed_at.present?
  end

  # "Das ist diese Woche wichtig": ein Punkt je Zeile (früher ein Satz im Feld focus)
  def important_points
    (important.presence || focus).to_s.lines.map(&:strip).reject(&:blank?)
  end

  def important_points=(list)
    self.important = Array(list).map { |point| point.to_s.strip }.reject(&:blank?).join("\n").presence
  end

  # Zwischenstand des Abschlusses:
  #   { 'decisions' => { '12' => 'backlog' }, 'points' => { '3' => 'done' },
  #     'end_standing' => [34], 'done' => ['review'] }
  def close_draft_data
    parse_json(close_draft)
  end

  def sections_done
    Array(close_draft_data['done']) & SECTIONS
  end

  # Was wurde am Dauerthema gemacht? { issue_id => Text }
  def standing_notes_data
    parse_json(standing_notes).transform_keys(&:to_i)
  end

  def standing_note(issue_id)
    standing_notes_data[issue_id.to_i]
  end

  def standing_notes_data=(notes)
    kept = notes.to_h.transform_values { |text| text.to_s.strip }.reject { |_, text| text.blank? }
    self.standing_notes = kept.empty? ? nil : kept.transform_keys(&:to_s).to_json
  end

  def week_numbers
    (0...weeks).map { |n| (starts_on + (7 * n)).cweek }
  end

  # "KW 48" oder "KW 48–49"
  def label
    numbers = week_numbers
    numbers.size == 1 ? "KW #{numbers.first}" : "KW #{numbers.first}–#{numbers.last}"
  end

  def range_label
    "#{starts_on.strftime('%-d.%-m.')}–#{last_workday.strftime('%-d.%-m.')}"
  end

  private

  def parse_json(text)
    data = JSON.parse(text.presence || '{}')
    data.is_a?(Hash) ? data : {}
  rescue JSON::ParserError
    {}
  end
end
