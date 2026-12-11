# frozen_string_literal: true

# Teamrunde an einem Tag: Notizen für Themen, die zu keiner Person gehören,
# und (falls eingeschaltet) die Ziele des Teams für die Woche
class TeamPlanningRound < ApplicationRecord
  validates :held_on, presence: true, uniqueness: true

  def self.for(date)
    find_or_initialize_by(held_on: date)
  end

  # Ziele des Teams: ein Ziel je Zeile
  def goal_list
    goals.to_s.lines.map(&:strip).reject(&:blank?)
  end

  def goal_list=(list)
    self.goals = Array(list).map { |goal| goal.to_s.strip }.reject(&:blank?).join("\n").presence
  end
end
