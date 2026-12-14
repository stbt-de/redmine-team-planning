# Team Planning – plan in periods, review, and meet as a team in Redmine

Team Planning replaces the weekly planning spreadsheet or wiki page with a board in
Redmine. Everyone plans their own period (one week by default, up to four), closes it
with a short review, and the team meeting shows all plans side by side – by person or by
project. Issues stay Redmine issues: status, assignee and comments change through Redmine,
with Redmine's permissions and workflows.

- **Two pages** – *My week* shows one period in detail (what matters, then per
  project ongoing topics, issues and points) and is where you edit during the week;
  from there a button opens the board across several weeks. *Team* shows everyone's
  running period with a link to their week, optional team goals and the meeting
  notes – switch the page off in the plugin settings if everyone plans on their own.
- **My week** – change the list of what matters right there, add an existing issue
  of a project (search by number or subject) or create a new one, add a project
  that is not part of the week yet, and keep review and notes as you go. Everything
  is saved without closing the period.
- **Board** – backlog, the current period, the next three periods and *Later* as
  columns. Drag issues between them, reorder within a column, or use the *⋯* menu
  (also on touch devices). Hours can be planned per issue with one click, optionally.
- **By project** – inside a period the plan is grouped by main project (the top-level
  project), always in the same order: ongoing topics, issues, points. An issue lands
  with its main project by itself, whatever subproject it is in.
- **Points** – free notes without an issue, per period and main project: a question, an
  idea, a reminder. The last field is always free, so Tab creates the next point.
  Tick a point off, or turn it into an issue in a side panel – assigned to yourself
  (it replaces the point in the period), to someone in the project (it stays as a
  reference) or to nobody (pool). Open points move on to the next period.
- **Limit (optional)** – each period can have a limit of issues per person; above it
  the column is marked as overfull, but nothing is blocked. Switch it off in the plugin
  settings if you do not plan by number of issues.
- **Pool** – the backlog switches between *Mine* and *Pool*: unassigned open issues
  changed in the last months. Dragging one into a period assigns it.
- **Ongoing topics** – recurring work (social media, maintenance) sits in its own slim
  area at the top of every period, runs every week and does not count against the limit.
  Drag an issue in to make it an ongoing topic, drag it out to make it a normal task.
- **Long-running issues** – mark an issue as long-running, optionally with a target
  week; it moves on without asking. Issues carried over three times ask once what to do.
- **Absence** – days of absence per period, shown as a note on the period; with the
  limit switched on they lower it proportionally.
- **Ticking off with completion actions** – ticking an issue off means *my part is done*.
  Configurable actions decide what happens to the issue, e.g. *Invoice*: status
  *For Billing*, assigned to whoever has the role *Billing* in the project, with a comment
  "Done in week 48, 3.5 h logged". Actions the workflow does not allow are disabled with
  the reason. *Undo* restores status and assignee.
- **Time of the week when closing** – with
  [Work Hours](https://github.com/stbt-de/redmine-work-hours) installed and working hours
  set, the week change starts with the logged time of the period: how many percent are
  still missing, each day logged against planned, stacked by main project in the project
  colours. Holiday and sick leave logged on the person's absence issues count as done. A
  hint only – closing works with missing time too.
- **Week change** – closing the running period and planning the next one on a single
  page, in five sections with a bar that stays in view: *Review* (what was done per
  project, went well / less well / what we change), *Open items* (open issues, points
  and ongoing topics per project; everything moves on to the next period by default –
  change only the exceptions: backlog, close, done, end an ongoing topic, and note what
  was done on it), *Important* (a short list of what matters in the new
  period; points from the last one can be taken over with a click), *Plan* (the board with
  the backlog and the new period) and *Outlook* (the next four weeks, personal notes).
  Everything is saved as a draft while you type; the period is only closed with the button
  at the end, and every section can be marked as done. Reviews and notes use Redmine's
  text formatting (Markdown or Textile, `#123` links), notes with the usual editor toolbar.
- **Earlier periods** – step back through closed periods right on the board (‹ ›), or open
  a period's page: summary, every issue and point with its result and hours, what mattered, the review
  (went well, less well, what we change), personal notes and the notes of the team meetings
  held in that period – all editable afterwards by the owner or a project lead. *Earlier periods* lists them all with the first lines of each review.
- **Closings** – who has closed their period: for each week, everyone with *closed on …*
  (linking to the period's review), *not closed yet*, *behind since KW 46* or *runs until
  KW 49* for longer periods. Those who still have to close come first. Opens on the week
  before the next team meeting; ‹ › steps through other weeks.
- **Team** – all plans by person or by project, optional team goals for the week, who is prepared,
  the last review, what matters, load and what to talk about; meeting notes for topics that
  belong to nobody; an email reminder the day before to everyone not prepared yet.
- **My page block "Planning"** – the running period per project: what matters, ongoing
  topics, issues with a tick box and quick time logging (+0.5, +1, +2 or a number and
  Enter; comment, activity and day on demand) and points. Find an issue across all
  projects and plan it, or add one at a project. Step back to the previous period to
  log time late.

*Planning*, *Team meeting* and *Closings* are tabs at the top of every page (the latter two
for everyone who plans themselves).

Everything you change shows a message with *Undo*. Others' plans are read-only unless your
role may edit them (e.g. project lead); the owner gets an email about the change.

![Planning with Team Planning: drag, plan hours, tick off, log time, team meeting](docs/screenshots/demo.gif)

*30 seconds: drag an issue into the week, move one on, plan hours, tick off with
“Invoice”, log an hour on My page, open the team meeting.*
[Video as MP4](docs/screenshots/demo.mp4)

## Screenshots

**Board** – backlog, last period (folded), the current period with ongoing topics, and the
next periods.

![Board](docs/screenshots/board.png)

| Ticking off with completion actions | Pool of unassigned issues |
| --- | --- |
| ![Completion actions](docs/screenshots/done-actions.png) | ![Pool](docs/screenshots/pool.png) |

**My page block “Planning”** – tick off and log time without opening the board.

![My page block](docs/screenshots/my-page-block.png)

**Week change** – review, open items, what matters, the plan and the outlook on one page.

![Closing a period](docs/screenshots/close.png)

**Earlier period** – summary, issues with results, what mattered, meeting notes and review.

![Closed period](docs/screenshots/period.png)

**Team meeting** – by person and by project.

| By person | By project |
| --- | --- |
| ![Team meeting by person](docs/screenshots/team.png) | ![Team meeting by project](docs/screenshots/team-by-project.png) |

| On the phone | |
| --- | --- |
| <img src="docs/screenshots/mobile-board.png" width="260" alt="Board on mobile"> | <img src="docs/screenshots/mobile-my-page.png" width="260" alt="My page block on mobile"> |

## Working with agents (MCP)

With [redmine_mcp_plugin](https://github.com/joaoperfig/redmine_mcp_plugin) installed
(Redmine 6.1 or later, a version of December 2026 or later with `Registry.register`),
Team Planning adds its tools to that plugin's MCP endpoint – no second MCP server and no
second key. They work on the plan of the signed-in user:

| Tool | What it does |
|---|---|
| `plan_week` | one period: what matters, per project ongoing topics, issues and points |
| `plan_set_important` | replace the list of what matters |
| `plan_add_point` | add a point to a project |
| `plan_update_point` | tick a point off, reopen it, change or remove it |
| `plan_issue` | put an existing issue into a period (assigns an unassigned one) |

The tools need the permission *own planning* in the user's role. The MCP plugin only
knows Redmine's own permissions as OAuth scopes, so the tools ask for the closest ones:
`view_issues` for `plan_week`, `add_issues` for the writing tools (tick `add_issues`
under the MCP plugin's sign-in scopes). The writing tools only appear when the MCP plugin
is not in read-only mode. Tested with the version pinned in `dev/run-tests.sh`
(`WITH_MCP=1 dev/run-tests.sh`).

## Installation

The folder in `plugins/` must be named `redmine_team_planning`.

```sh
cd /path/to/redmine/plugins
unzip redmine-team-planning-v*.zip          # creates redmine_team_planning/
cd ..
bundle exec rake redmine:plugins:migrate NAME=redmine_team_planning RAILS_ENV=production
```

Restart Redmine. Requires Redmine 6.0 or newer; tested with 7.0, 6.1 and 6.0.

**Updating:** replace the plugin folder, run the same `redmine:plugins:migrate` command
(it does nothing when there is no new migration) and restart Redmine.

## Setting it up step by step

A clean setup takes about 20 minutes. Do it in this order – later steps rely on
earlier ones.

### 1. Permissions

*Administration → Roles and permissions*, section *Project*:

| Permission | Meaning | Typically for |
| --- | --- | --- |
| Team Planning: own planning | plan your own periods (shows *Planning* in the top menu) | everyone who plans |
| Team Planning: view others' planning | see the board of colleagues, read-only | everyone in the team meeting |
| Team Planning: edit others' planning | change colleagues' plans | project leads |

Planning is cross-project: a permission counts as soon as you have it in any project. You
only ever see issues you may see in Redmine; others appear as "1 issue without permission".
Everyone who should appear in the team meeting needs *own planning* in at least one project.

### 2. Statuses and roles for what happens after “done”

Ticking an issue off means *my part is done* – what happens next is up to you. Decide
this first, because the completion actions refer to statuses and roles:

- **A status for issues to invoice** (e.g. *For Billing*), if you do not have one:
  *Administration → Issue statuses → New status*, not closed.
- **A role for whoever invoices** (e.g. *Billing*): *Administration → Roles and
  permissions → New role*, with *Issues can be assigned to this role* (on by default),
  *View issues*, *Edit issues* and *Add notes*. Add the
  person with this role to the projects (or to the parent project with
  inheritance). The action then assigns the issue to whoever has the role in the issue's
  project.
- **Workflow**: *Administration → Workflow* – the roles that tick off must be allowed to
  move issues into the target statuses (from all statuses an issue can be in while
  planned). Actions the workflow does not allow are shown disabled with the reason, so
  missing transitions show up immediately.

### 3. Completion actions and the plugin settings

*Administration → Plugins → Team Planning → Configure*:

- **Completion actions** – one row each: label, new status, assignee (*keep*, *issue
  author* or a project role), whether to add a comment, and optionally the projects the
  action applies to. The first matching action is preselected (Enter). A typical set:

  | Label | Status | Assignee | Comment |
  | --- | --- | --- | --- |
  | Invoice | For Billing | role *Billing* | yes |
  | Done, no extra invoice | Closed | keep | no |
  | Resolved, for acceptance | Resolved | issue author | yes |

  Without any action, ticking off only marks the issue in the plan and leaves it unchanged.
- **Comment template** – placeholders `{zeitraum}` (period), `{stunden}` (hours logged),
  `{person}`, `{datum}`.
- **Count as done** – statuses that tick an issue off automatically (e.g. when someone
  closes it in Redmine), and that are left out of backlog and pool. *Automatic*: all
  closed statuses plus *Resolved*, *For Billing*, *Gelöst* and *Zur Abrechnung* – names
  are compared without emoji, punctuation and case, so "✅ Resolved" counts too. *Choose*:
  tick the statuses yourself.
- **Pool** – how many months back unassigned issues are offered.
- **Tracker for new tasks** – used by *Add task* on the board (default: *To-Do* if the
  project has it, else its first tracker).
- **Team meeting** – weekday of the meeting, the email reminder (time and recipients) and
  the email to a person when someone else changes their plan.

### 4. Email reminder before the team meeting

Redmine must be able to send email (*Administration → Settings → Email notifications*).
Then run the reminder task hourly by cron; it sends once per meeting when the configured
time is reached:

```sh
# crontab of the Redmine user
0 * * * * cd /path/to/redmine && bundle exec rake redmine:team_planning:send_reminders RAILS_ENV=production
```

### 5. My page

Each person adds the block *Planning* on *My page → Add*. It shows the issues of the
current period with a tick box and quick time logging.

### 6. Taking over a "planning week" list field (optional)

If you planned with a list custom field ("KW 01" … "KW 53", "Backlog"), take the values
over once. Weeks become periods of the assigned person, past weeks land in the current
period as carried over, "Backlog" stays in the backlog. The field itself is not changed,
so you can compare before you remove it.

```sh
bundle exec rake redmine:team_planning:import_planning_week FIELD="Planning Week" YEAR=2026 RAILS_ENV=production
```

Back up the database before, as with every bulk change.

### 7. First week with the team

- Everyone opens *Planning*, sets the period length and limit (*Settings* on the board;
  one week and six issues is a good start), drags recurring work into *Ongoing topics*
  and plans the first period.
- Before the team meeting everyone closes their own period (*Close KW 48* on the board) –
  that is what marks them as prepared. The *Closings* tab shows who has done it so far.
- In the meeting, open the *Team meeting* tab: go through the people, or switch to
  *By project*; notes that belong to nobody go into the meeting notes.

## Development

```sh
dev/run-tests.sh                      # plugin tests against Redmine 7.0 (Docker)
REDMINE_VERSION=6.1 dev/run-tests.sh  # 6.1, 6.0
WITH_MCP=1 dev/run-tests.sh           # together with redmine_mcp_plugin (MCP tools)
WITH_WORK_HOURS=1 dev/run-tests.sh    # together with Work Hours from the neighbouring folder
npm install && dev/check-ui.sh        # browser run against the local instance;
                                      # backs up and restores its database
```

## License

MIT
