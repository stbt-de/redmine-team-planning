# frozen_string_literal: true

# Seiten: Meine Woche, Planung (Board), Wochenwechsel, Team. Die Person wählt ?user_id=.
# Änderungen auf dem Board antworten mit JSON (Hinweis und Rückgängig);
# das Format bleibt bewusst offen, sonst hielte Redmine die Anfrage für
# einen API-Aufruf und ignorierte die Sitzung.
# Meine Woche: der laufende Zeitraum, ?period=YYYY-MM-DD ein kommender
get 'team_planning', to: 'team_planning#week', as: 'team_planning'
patch 'team_planning/week', to: 'team_planning#update_week', as: 'team_planning_week'
# Planung: Board über die Zeiträume hinweg
get 'team_planning/board', to: 'team_planning#board', as: 'team_planning_board'
get 'team_planning/close', to: 'team_planning#close', as: 'team_planning_close'
post 'team_planning/close', to: 'team_planning#close_period'
post 'team_planning/close/draft', to: 'team_planning#save_close_draft', as: 'team_planning_close_draft'
get 'team_planning/team', to: 'team_planning#team', as: 'team_planning_team'
get 'team_planning/closings', to: 'team_planning#closings', as: 'team_planning_closings'
get 'team_planning/periods', to: 'team_planning#periods', as: 'team_planning_periods'
get 'team_planning/periods/:starts_on', to: 'team_planning#period', as: 'team_planning_period',
                                        constraints: { starts_on: /\d{4}-\d{2}-\d{2}/ }
patch 'team_planning/periods/:starts_on', to: 'team_planning#update_period',
                                          constraints: { starts_on: /\d{4}-\d{2}-\d{2}/ }
patch 'team_planning/round', to: 'team_planning#update_round', as: 'team_planning_round'
patch 'team_planning/settings', to: 'team_planning#settings', as: 'team_planning_settings'

scope 'team_planning' do
  # Stichpunkte: freie Punkte ohne Ticket, je Zeitraum und Hauptprojekt
  post 'points', to: 'team_planning_points#create', as: 'team_planning_points'
  scope 'points/:id', constraints: { id: /\d+/ } do
    patch '', to: 'team_planning_points#update', as: 'team_planning_point'
    delete '', to: 'team_planning_points#destroy'
    get 'ticket', to: 'team_planning_points#ticket_options', as: 'team_planning_point_ticket'
    post 'ticket', to: 'team_planning_points#convert'
  end
  post 'issues', to: 'team_planning_items#create', as: 'team_planning_issues'
  # Tickets eines Hauptprojekts, die sich einplanen lassen ("+ Ticket hinzufügen")
  get 'issues/search', to: 'team_planning_items#search', as: 'team_planning_issue_search'
  patch 'periods/:starts_on/absence', to: 'team_planning_items#absence', as: 'team_planning_absence',
                                      constraints: { starts_on: /\d{4}-\d{2}-\d{2}/ }
  scope 'issues/:issue_id', constraints: { issue_id: /\d+/ } do
    post 'move', to: 'team_planning_items#move', as: 'team_planning_move'
    patch '', to: 'team_planning_items#update', as: 'team_planning_item'
    get 'done_options', to: 'team_planning_items#done_options', as: 'team_planning_done_options'
    post 'complete', to: 'team_planning_items#complete', as: 'team_planning_complete'
    post 'reopen', to: 'team_planning_items#reopen', as: 'team_planning_reopen'
    post 'unassign', to: 'team_planning_items#unassign', as: 'team_planning_unassign'
    post 'end_standing', to: 'team_planning_items#end_standing', as: 'team_planning_end_standing'
    post 'time', to: 'team_planning_items#log_time', as: 'team_planning_log_time'
    delete 'time/:id', to: 'team_planning_items#destroy_time', as: 'team_planning_time_entry', constraints: { id: /\d+/ }
  end
end
