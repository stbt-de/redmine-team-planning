# frozen_string_literal: true

# Ziele des Teams je Woche (Seite "Team", in den Einstellungen abschaltbar)
class AddGoalsToTeamPlanningRounds < ActiveRecord::Migration[6.1]
  def change
    add_column :team_planning_rounds, :goals, :text
  end
end
