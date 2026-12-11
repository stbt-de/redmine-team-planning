# frozen_string_literal: true

# Wochenwechsel: abschließen und planen auf einer Seite.
#
#   Zeitraum   important       "Das ist diese Woche wichtig", ein Punkt je Zeile
#                              (ersetzt den einzeiligen Fokus; der wird übernommen)
#              deep_dive       "Wo müssen wir detaillierter reingehen?"
#              outlook         "Was steht in den nächsten 4 Wochen an?"
#              standing_notes  je Dauerthema: was wurde gemacht (JSON, issue_id => Text)
#              close_draft     Zwischenstand des Abschlusses (JSON): Entscheidungen
#                              je offenem Eintrag, erledigte Abschnitte
#   Stichpunkte: freie Punkte ohne Ticket, je Zeitraum und Hauptprojekt
class AddWeekChangeToTeamPlanning < ActiveRecord::Migration[6.1]
  def up
    add_column :team_planning_periods, :important, :text
    add_column :team_planning_periods, :deep_dive, :text
    add_column :team_planning_periods, :outlook, :text
    add_column :team_planning_periods, :standing_notes, :text
    add_column :team_planning_periods, :close_draft, :text
    execute "UPDATE team_planning_periods SET important = focus WHERE focus IS NOT NULL AND focus <> ''"

    create_table :team_planning_points do |t|
      t.integer :period_id, null: false
      t.integer :project_id, null: false # Hauptprojekt
      t.string :text, null: false, limit: 500
      t.integer :position, null: false, default: 0
      t.boolean :done, null: false, default: false
      # Wie oft schon in den nächsten Zeitraum mitgenommen
      t.integer :carries, null: false, default: 0
      t.string :result       # done, carried, ticket (nach dem Abschluss bzw. der Umwandlung)
      t.integer :issue_id    # Ticket, das aus dem Stichpunkt wurde
      t.timestamps
    end
    add_index :team_planning_points, :period_id
  end

  def down
    drop_table :team_planning_points
    %i[important deep_dive outlook standing_notes close_draft].each { |column| remove_column :team_planning_periods, column }
  end
end
