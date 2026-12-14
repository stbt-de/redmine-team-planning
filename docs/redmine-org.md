# Redmine plugin directory – Team Planning

Fields for the entry on https://www.redmine.org/plugins (*Register a new plugin*).
Text fields use Redmine's Textile formatting.

## Plugin Name

Team Planning

## Identifier

redmine_team_planning

## Description

Plan in periods, review, and meet as a team – a board in Redmine instead of a planning spreadsheet, wiki page or "planning week" field. Everyone plans their own period (one to four weeks), closes it with a short review, and the team meeting shows all plans side by side. Issues stay Redmine issues, with Redmine's permissions and workflows.

* *My week and Team* – one period in detail to work with during the week (what matters, per project ongoing topics, issues and points; add existing or new issues, add a project, keep review and notes – saved without closing), a button to the board across several weeks, and the team page with everyone's running period and optional team goals (can be switched off).
* *Board* – backlog (or the pool of unassigned issues), the current period, the next three and *Later*; drag issues between them. The number of issues per period is the key figure, with a limit that warns but never blocks; hours are optional.
* *Ongoing topics and long-running issues* – recurring work runs along every week without counting against the limit; long-running issues move on without asking. Absence lowers the limit.
* *Ticking off with completion actions* – e.g. _Invoice_: status _For Billing_, assigned to whoever has the role _Billing_ in the project, with a comment "Done in week 48, 3.5 h logged". Respects the workflow; undo restores status and assignee.
* *Week change* – close the running period and plan the next one on one page: review, open items (everything moves on by default), what matters in the new period, the plan and an outlook; saved as a draft while you type.
* *Time of the week* – with "Work Hours":https://github.com/stbt-de/redmine-work-hours installed, closing a week shows the logged time against the working hours: percent missing, per day, by main project.
* *By project, with points* – a period is grouped by main project (top-level project) with ongoing topics, issues and free points without an issue; a point can be turned into an issue and assigned.
* *Closings* – who has closed their period this week, who is behind, whose longer period runs on.
* *Team* – all plans by person or by project, meeting notes, an email reminder for everyone not prepared yet.
* *My page block "Planning"* – the running period per project: tick off, log time (+0.5, +1, +2 or any number), add points, find or create issues.
* *MCP tools* – with redmine_mcp_plugin installed, agents can read the week, set what matters, add and tick off points and plan issues (@plan_week@, @plan_set_important@, @plan_add_point@, @plan_update_point@, @plan_issue@).
* Permissions for own planning, viewing and editing others' plans; one rake task takes over a "planning week" list field.

Works with any theme; styled for the "Klar theme":https://github.com/stbt-de/redmine-klar-theme. English and German.

## Homepage

https://github.com/stbt-de/redmine-team-planning

## Code repository

https://github.com/stbt-de/redmine-team-planning

## Thumbnail

`docs/thumbnail.png` (100 × 100 px; source: `docs/thumbnail.svg`)

## Installation notes

The folder in @plugins/@ must be named <code>redmine_team_planning</code>.

<pre>
cd /path/to/redmine/plugins
git clone https://github.com/stbt-de/redmine-team-planning.git redmine_team_planning
cd ..
bundle exec rake redmine:plugins:migrate NAME=redmine_team_planning RAILS_ENV=production
</pre>

Or unpack the release zip from "GitHub releases":https://github.com/stbt-de/redmine-team-planning/releases into @plugins/@ and run the migration.

Restart Redmine. Then grant the permissions (_Administration → Roles and permissions_, section _Project_) and set up the completion actions (_Administration → Plugins → Team Planning → Configure_). The README has a step-by-step setup guide, including the hourly cron job for the meeting reminder.

## Plugin version

0.3.0

## Redmine compatibility

Tick: **7.0.x**, **6.1.x**, **6.0.x** (tested; see README → *Installation*).
Not 7.1.x until it has been tested.

## Updating this entry

On a new release: on redmine.org open the plugin → *Add a version*, enter the version
and the compatible Redmine versions. Change name, description or installation notes
here first, then copy them over.
