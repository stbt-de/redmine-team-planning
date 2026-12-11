# frozen_string_literal: true

# Stichpunkt: ein freier Punkt ohne Ticket in einem Zeitraum, einem Hauptprojekt
# (Hauptprojekt) zugeordnet. Wird abgehakt, in den nächsten Zeitraum
# mitgenommen oder zu einem Ticket gemacht.
class TeamPlanningPoint < ApplicationRecord
  RESULTS = %w[done carried ticket].freeze

  belongs_to :period, class_name: 'TeamPlanningPeriod', inverse_of: :points
  belongs_to :project
  belongs_to :issue, optional: true

  validates :text, presence: true, length: { maximum: 500 }
  validates :result, inclusion: { in: RESULTS }, allow_nil: true

  # Noch im Plan: weder mitgenommen noch zum Ticket geworden
  scope :active, -> { where(result: nil) }
end
