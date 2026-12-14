# frozen_string_literal: true

module RedmineTeamPlanning
  # Anschluss an das Plugin Work Hours (redmine_work_hours), wenn es
  # installiert ist: gebuchte Zeit eines Zeitraums gegen die Arbeitszeit der
  # Person, für den Abschnitt „Zeiten der Woche“ im Wochenwechsel. Ohne Work
  # Hours oder ohne hinterlegte Arbeitszeit gibt es den Abschnitt nicht.
  module WorkHours
    module_function

    def installed?
      Redmine::Plugin.installed?(:redmine_work_hours)
    end

    # Zeiten der Person im Zeitraum aus Sicht des Betrachters; nil, wenn es
    # nichts zu vergleichen gibt
    def summary(viewer, user, period)
      return nil unless installed? && RedmineWorkHours::Schedule.new(user).configured?

      RedmineWorkHours::Summary.new(viewer, user: user, from: period.starts_on, to: period.ends_on)
    end
  end
end
