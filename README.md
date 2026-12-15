![org-supertask](/logo.jpeg "org-supertask Logo")


----

# Table of Contents

1.  [Installation (Doom Emacs)](#org8cd248a)
2.  [Your files](#org7e4500d)
    1.  [One or more files](#orga028379)
    2.  [Where new entries go](#orgd2d29a9)
    3.  [The structure of the files](#org7e18ba3)
    4.  [Changing the files from Emacs](#org553f842)
    5.  [Without any configuration](#org55cdd81)
3.  [Keywords](#orge664063)
4.  [The screen](#orga5c73d2)
    1.  [Panes and bars](#org9e06524)
    2.  [Moving between the panes](#org4aa51e3)
    3.  [Views](#org5419569)
    4.  [Themes and settings](#org91b4fd7)
    5.  [Command palette and help](#org335f4eb)
5.  [How Org maps to the dashboard](#org999f17b)
6.  [Keys](#org46b80a3)
    1.  [Move and view](#orgdaf8bc0)
    2.  [Create](#org536f531)
    3.  [Edit](#org16857b0)
    4.  [Dates and clock](#org524de46)
    5.  [Delete, archive, undo](#org7381983)
    6.  [Multi-selection (bulk)](#orge2a59c1)
    7.  [Copy and filter](#org424c5ed)
7.  [Quick add: todo.txt syntax](#org3df55c4)
8.  [The form](#org83e9630)
9.  [Filter syntax](#org9c465b2)
10. [Options](#orgb286af3)
11. [Other commands](#org4288df4)
12. [Tests](#org45aadc5)
13. [Screenshots](#org45aadc7)

org-supertask is a keyboard driven task manager over plain `.org` files, with
the look of the [tuxedo](https://github.com/webstonehq/tuxedo) todo.txt manager: a FILTERS pane, the list of tasks,
meetings and projects, a DETAIL pane for the selected entry, a title bar and a
status bar, in color themes, with a command palette, a help screen and a
multi-selection mode.  It reads and writes one or more Org files of your
choice.

Everything stays regular Org.  Tasks are headings with your TODO keywords,
priorities are `[#A]` cookies, dates are `SCHEDULED` / `DEADLINE` planning lines,
clocks go to the `LOGBOOK` drawer and notes are the entry body.  All changes go
through Org&rsquo;s own commands (`org-todo`, `org-schedule`, `org-clock-in`,
`org-refile`, `org-archive-subtree`&hellip;), so logging, repeaters, `org-agenda`,
capture and clock tables keep working on the same files.

    FILTERS                   [✓] tasks + meetings  •  10 entries · 1 today  •  view:projects  sort:auto
                              INBOX  1  ──────────────────────────────────────────────────
    PROJECTS                  1   TODO       (C) Renew the domain due:2026-12-11            state     INPROGRESS
      +Back-end     3  +Back-end  1/4  ─────────────────────────────────────  priority  (A) HIGH
      +Main app         2  2 ▸ INPROGRESS (A) Audit log filter @backend sched:2026-12-0… project   +Back-end
      +MEETINGS            2  3   BUG            Double CORS header @backend                tags      @backend
      +Inbox               1  4   FEATURE    (B) Export as CSV                              sched     <2026-12-06 Sun> 2d ago
                              +Main app  0/2  ─────────────────────────────────────────  due       <2026-12-11 Fri> Fri
    TAGS                      5   TODO           Native app V2 sched:2026-12-14             clocked   2:20
      @backend             2  6   IDEA           Animated weather icons @ideia              file      tasks
      @ideia               1  MEETINGS  2  ───────────────────────────────────────────────  path      Tasks 2026 › Back-end
                              7   MEETING        Sprint planning at:2026-12-09@10:00-11:00            Back-end
    STATES                    8   MEETING        Dev daily at:2026-12-08@09:30-09:45 rec:+…
      TODO                 2                                                                NOTES
      MEETING              2                                                                Search the audit logs by user and
      PROJ                 2                                                                by date range.
      IDEA                 1                                                                Export the result as CSV.
      +4 more
                                                                                            ORG
    FILES                                                                                   *** INPROGRESS [#A] Audit log
      tasks                6                                                                filter :backend:
      meetings             2                                                                DEADLINE: <2026-12-11 Fri>
                                                                                            SCHEDULED: <2026-12-06 Sun>
    NORMAL   j/k · a add · x done · / filter · : cmd · ? help · u undo · q quit          8 open · 2026-12-08 · supertask 2.0.0

`▸` marks the selected line, `●` the entry being clocked, `¶` an entry with
notes, `[2:20]` the clocked time (`[0:45/2:00]` with an effort), `1/4` the
done/total entries of a project.  Dates are colored: red when overdue or due
today, yellow when due soon or scheduled in the past, dim otherwise.


<a id="org8cd248a"></a>

# Installation (Doom Emacs)

No `doom sync` is needed.  Add this to `~/.config/doom/config.el`, then restart
Emacs (or evaluate the form):

    (use-package! org-supertask
      :load-path "~/<LOCATION_OF_THE_PACKAGE>/org-supertask"
      :commands (org-supertask org-supertask-quick-add org-supertask-new-task
                 org-supertask-new-meeting org-supertask-new-project
                 org-supertask-clock-out org-supertask-clock-report
                 org-supertask-add-file org-supertask-remove-file
                 org-supertask-export-todotxt)
      :init
      ;; Your files: see "Your files" below.  %Y is the current year, so
      ;; in January new entries go to "* Tasks 2027", created for you.
      (setq org-supertask-files
            '(("~/<MY_ORG_FILES>/my_tasks.org"
               :name "tasks"
               :inbox ("Tasks %Y" "Inbox")       ; tasks without a project
               :projects ("Tasks %Y"))           ; new projects
              ("~/<MY_ORG_FILES>/my_meetings.org"
               :name "meetings"
               :meetings ("Meetings %Y" "MEETINGS"))))
      (map! :leader
            :desc "SuperTask" "o s" #'org-supertask
            (:prefix ("j" . "supertask")
             :desc "Dashboard"     "j" #'org-supertask
             :desc "Quick add"     "a" #'org-supertask-quick-add
             :desc "New task"      "t" #'org-supertask-new-task
             :desc "New meeting"   "m" #'org-supertask-new-meeting
             :desc "New project"   "p" #'org-supertask-new-project
             :desc "Clock out"     "o" #'org-supertask-clock-out
             :desc "Clock report"  "r" #'org-supertask-clock-report
             :desc "Add a file"    "f" #'org-supertask-add-file)))

Open the dashboard with `SPC o s` (or `SPC j j`, `M-x org-supertask`), press `?`
for the keys and `:` for the command palette.  The quick add and the new
task/meeting/project commands also work from any buffer.

Requirements: Emacs 29.1+, Org 9.6+ (Doom ships Org 9.8), `transient` (built
in).  Evil is optional; without it the same single keys work in Emacs state.


<a id="org7e4500d"></a>

# Your files


<a id="orga028379"></a>

## One or more files

`org-supertask-files` lists the files to manage.  Each entry is a file, a
directory (every `.org` file directly inside it) or a wildcard pattern:

    (setq org-supertask-files '("~/org/work.org"
                                "~/org/home.org"
                                "~/org/projects/"          ; every .org file in it
                                "~/org/clients-*.org"))    ; a pattern

All the files are shown together: the title bar names them (`tasks + meetings`),
the FILTERS pane counts the open entries of each file, and the filter
`file:NAME` (or a click on a file in the FILTERS pane) shows one file only.
The symbol `agenda` instead of a list means your `org-agenda-files`.


<a id="orgd2d29a9"></a>

## Where new entries go

An entry can be a list `(FILE . PROPERTIES)` instead of a plain file name:

<table border="2" cellspacing="0" cellpadding="6" rules="groups" frame="hsides">


<colgroup>
<col  class="org-left" />

<col  class="org-left" />
</colgroup>
<thead>
<tr>
<th scope="col" class="org-left">Property</th>
<th scope="col" class="org-left">Meaning</th>
</tr>
</thead>
<tbody>
<tr>
<td class="org-left"><code>:name "tasks"</code></td>
<td class="org-left">the name of the file in the title bar, the FILTERS pane and DETAIL</td>
</tr>

<tr>
<td class="org-left"><code>:inbox HEADING</code></td>
<td class="org-left">new tasks without a project go under HEADING of this file</td>
</tr>

<tr>
<td class="org-left"><code>:meetings HEADING</code></td>
<td class="org-left">new meetings without a project go under HEADING of this file</td>
</tr>

<tr>
<td class="org-left"><code>:projects HEADING</code></td>
<td class="org-left">new projects are created under HEADING of this file</td>
</tr>
</tbody>
</table>

`HEADING` is a title (`"Inbox"`), an outline path (`("Tasks %Y" "Inbox")`) or
`t` for the top level of the file.  In a title, `%Y` is the current year (`%m`
the month).  Missing headings are created when first needed: with the
configuration above, the first task added without a `+project` creates
`** Inbox` under `* Tasks 2026` in `my_tasks.org`, and the first entry of 2027
creates `* Tasks 2027` (with its clock table and `** Project List`) and
`* Meetings 2027` / `** MEETINGS`.  The sections of past years are still read:
their meetings stay meetings, their inbox stays the inbox.

Entries added with a `+project` (or from a project line) always go to that
project, whatever file it is in.  A role no file gives falls back to the first
file and to `org-supertask-inbox-heading` (`"Tasks %Y" › "Inbox"`),
`org-supertask-meetings-heading` (`"Meetings %Y" › "MEETINGS"`) and
`org-supertask-projects-heading` (`"Tasks %Y"`).


<a id="org7e18ba3"></a>

## The structure of the files

org-supertask writes the files the way `my_tasks.org` and `my_meetings.org`
are written:

    * Tasks 2026
    
    #+BEGIN: clocktable :scope subtree :maxlevel 4
    #+END:
    
    ** Project List
    
    + [[Back-end]]
    + [[Main app]]
    
    ** PROJ Back-end
    
    *** TODO [#A] Audit log filter :backend:
    DEADLINE: <2026-12-18 sex> SCHEDULED: <2026-12-04 sex>
    
    Search the audit logs by user and by date range.
    
    
    ** PROJ Main app
    
    ** Inbox
    
    *** TODO Call the bank

    * Meetings 2026
    ** MEETINGS
    
    *** MEETING Sprint review
    DEADLINE: <2026-12-10 qui 16:00> SCHEDULED: <2026-12-10 qui 15:00>
    - Attendees: Neo, Morpheus
    
    **** Notes
    
    Agenda of the review.

-   **Projects** are `PROJ` headings of the projects section.  A new project goes
    after the last project, and `** Project List` gets a `+ [[Project]]` link;
    renaming, moving, deleting or archiving a project updates its link
    (`org-supertask-project-list-heading`).
-   **Tasks** go under their project, or under `** Inbox` without one.
-   **Meetings** go under `** MEETINGS` (or in a project, with a `+project`).  The
    end time is the `DEADLINE` (`org-supertask-meeting-end-style`), the
    attendees a `- Attendees:` line (`org-supertask-attendees-style`), the notes
    a `**** Notes` sub-heading (`org-supertask-meeting-notes-heading`).  A
    heading right below `** MEETINGS` is a meeting even without a keyword, as
    `*** Maestro Meeting`; a heading tagged `:meeting:` anywhere, too.
-   **Blank lines** follow each file: an entry is separated from the next one by
    as many blank lines as its neighbours (two in `my_tasks.org`), and its notes
    start after a blank line when the notes of the file do
    (`org-supertask-blank-before-notes`).  The blank lines already in the file
    are never removed.  An entry moved with `m` gets the blank lines of its new
    place too (one after the project heading, two between entries in
    `my_tasks.org`), and an entry moved away from the end of a file leaves no
    blank line behind.
-   A **new file** starts with these sections and no other line: no `#+TITLE` or
    `#+STARTUP`.  A `#+TODO` line is only added when Org&rsquo;s own keywords differ
    from org-supertask&rsquo;s, so that the file keeps its keywords outside the
    dashboard.


<a id="org553f842"></a>

## Changing the files from Emacs

-   `M-x org-supertask-add-file` adds a file (created when missing), a directory
    or a pattern, with an optional name.
-   `M-x org-supertask-remove-file` stops managing a file; the file is untouched.
-   Both change the list for the session and offer to copy the new `setq` to
    paste in `config.el`.  Nothing is saved with Customize: Doom loads
    `custom.el` after `config.el`, so a saved value would silently override your
    `config.el`.
-   `M-x org-supertask-copy-files-config` copies the current list as an Elisp
    `setq` to paste in `config.el` (`agenda` stays `agenda`; add and remove ask
    before replacing it with a fixed list).

A file of `org-supertask-files` that does not exist is reported once and left
out; the dashboard never creates it on its own, so a mistyped name cannot add
a stray file.  Filing an entry into it (when it holds the `:inbox`,
`:meetings` or `:projects` role) asks first.

These commands are also in the command palette (`:`, type `file`).


<a id="org55cdd81"></a>

## Without any configuration

With `org-supertask-files` left to `nil`, everything goes to `supertask.org` in
your `org-directory` (`~/Documentos/MyOrg/supertask.org`), created on first use
with the same structure:

    * Tasks 2026
    
    #+BEGIN: clocktable :scope subtree :maxlevel 4
    #+END:
    
    ** Project List
    
    ** Inbox
    
    * Meetings 2026
    
    ** MEETINGS


<a id="orge664063"></a>

# Keywords

The keywords are, by default:

    ("TODO(t)" "MEETING(m)" "PROJ(p)" "IDEA(a)" "CHECK(h)" "INPROGRESS(i)"
     "FEATURE(f)" "ONHOLD(o)" "BUG(b)" "|" "DONE(d)" "CANCELED(c)" "FIXED(x)")

Keywords before `|` are open, those after it done; the letter is the key of the
state (`t` in the dashboard, `C-c C-t` in Org).  org-supertask applies this
sequence to every managed file, whatever `org-todo-keywords` says, so the
dashboard and Org always agree; the global `org-todo-keywords` is not changed,
and a file with a `#+TODO` line of its own keeps it.

To use other keywords, set `org-supertask-todo-keywords`, for instance:

    (setq org-supertask-todo-keywords
          '("TODO(t)" "NEXT(n)" "WAIT(w)" "MEETING(m)" "PROJ(p)" "BUG(b)"
            "|" "DONE(d)" "CANCELED(c)" "FIXED(x)"))

Some options name keywords: `org-supertask-project-keywords` (`PROJ`),
`org-supertask-meeting-keywords` (`MEETING`), `org-supertask-task-keyword`
(`TODO`), `org-supertask-done-keyword` (`DONE`), `org-supertask-cancel-keyword`
(`CANCELED`) and `org-supertask-done-keyword-alist` (`BUG` → `FIXED`).  The
dashboard warns when one of them is missing from your sequence.


<a id="orga5c73d2"></a>

# The screen


<a id="org9e06524"></a>

## Panes and bars

-   The **title bar** shows the files, the number of entries shown, the late and
    today counts, the view, the sort order and the filter.
-   The **FILTERS** pane (left) lists the projects, the tags, the states and, with
    several files, the files, each with its number of open entries.  Every open
    project is listed, even without open tasks, so that it can be opened; two
    projects of the same name are one line.  `▸` marks what is selected; select
    an entry (`RET` with the focus, or a click) to show only that, select it
    again to show everything.  While something is selected, `✕ Clear selection`
    is the first line.  `[` hides or shows the pane.
-   The **list** shows one line per entry, numbered, in groups with a rule.  A
    project line (`+Back-end 1/4`) is the `PROJ` entry itself: `x`, `e`,
    `i`&hellip; act on the project.
-   The **DETAIL** pane (right) shows every field of the selected entry, its notes
    and its Org heading and planning line.  `]` hides or shows the pane.
-   The **status bar** shows the mode (`NORMAL`, `VISUAL`, `FILTER`, `FILTERS`,
    `DETAIL`, `COMMAND`, `HELP`, `SETTINGS`, `DONE`), the keys of that mode, the
    running clock, the open count and the date.

The side panes hide themselves when the window is too narrow.  The mouse works:
click to select, double-click to open in Org, wheel to scroll.


<a id="org4aa51e3"></a>

## Moving between the panes

`C-w h` and `C-w l` move the keyboard focus between the three panes, as they
move between windows in Vim: FILTERS ← list → DETAIL.  The focused pane is
marked `▌` in the title bar and names the mode in the status bar; the selected
line of the list stays visible, dimmer.  On the leftmost or rightmost pane,
`C-w h` and `C-w l` go on to the window on that side, so the other windows stay
reachable; the other `C-w` keys (`C-w j`, `C-w v`&hellip;) are Evil&rsquo;s as usual.
`C-w C-h` / `C-w C-l` and `C-w ←` / `C-w →` do the same.

With the focus in the **FILTERS** pane:

<table border="2" cellspacing="0" cellpadding="6" rules="groups" frame="hsides">


<colgroup>
<col  class="org-left" />

<col  class="org-left" />
</colgroup>
<thead>
<tr>
<th scope="col" class="org-left">Key</th>
<th scope="col" class="org-left">Action</th>
</tr>
</thead>
<tbody>
<tr>
<td class="org-left"><code>j</code> / <code>k</code>, <code>gg</code> / <code>G</code>, <code>C-d</code> / <code>C-u</code></td>
<td class="org-left">move the cursor (<code>▌</code>); the pane scrolls to every entry</td>
</tr>

<tr>
<td class="org-left"><code>RET</code></td>
<td class="org-left">show only this project (or tag, state, file); again: show everything</td>
</tr>

<tr>
<td class="org-left"><code>RET</code> on <code>✕ Clear selection</code>, or <code>c</code></td>
<td class="org-left">clear the selection: show every entry again</td>
</tr>

<tr>
<td class="org-left"><code>ESC</code> / <code>q</code>, <code>C-w l</code></td>
<td class="org-left">back to the list</td>
</tr>
</tbody>
</table>

Selecting another project replaces the selected one.  `Clear selection` removes
the projects, tags, states and files selected; words typed with `/` stay (`F`
removes everything).  `fx` clears the selection from any pane.  A project
selected by its name shows that project only: `+Web` does not show `Website`;
a partial name typed with `/`, such as `+web`, still shows both.

With the focus in the **DETAIL** pane, `j` / `k`, `gg` / `G` and `C-d` / `C-u`
scroll it, and the notes are shown in full (up to 200 lines); `ESC` / `q` or
`C-w h` go back to the list.  The other keys act on the selected entry in
every pane (`x`, `e`, `i`&hellip;).


<a id="org5419569"></a>

## Views

<table border="2" cellspacing="0" cellpadding="6" rules="groups" frame="hsides">


<colgroup>
<col  class="org-left" />

<col  class="org-left" />

<col  class="org-left" />
</colgroup>
<thead>
<tr>
<th scope="col" class="org-left">View</th>
<th scope="col" class="org-left">Groups</th>
<th scope="col" class="org-left"><code>gt</code> cycles them</th>
</tr>
</thead>
<tbody>
<tr>
<td class="org-left">Projects</td>
<td class="org-left">projects and sections in file order, with nesting (default)</td>
<td class="org-left">&nbsp;</td>
</tr>

<tr>
<td class="org-left">Agenda</td>
<td class="org-left">Overdue, Today, Tomorrow, Next 7 days, Later, No date</td>
<td class="org-left">&nbsp;</td>
</tr>

<tr>
<td class="org-left">States</td>
<td class="org-left">one group per keyword, in your keyword order</td>
<td class="org-left">&nbsp;</td>
</tr>

<tr>
<td class="org-left">Priority</td>
<td class="org-left">Priority A · HIGH, B · MEDIUM, C · LOW, No priority</td>
<td class="org-left">&nbsp;</td>
</tr>

<tr>
<td class="org-left">Meetings</td>
<td class="org-left">Today, Upcoming, Past (not closed), Not scheduled</td>
<td class="org-left">&nbsp;</td>
</tr>

<tr>
<td class="org-left">List</td>
<td class="org-left">everything in one flat todo.txt list: priority, then date</td>
<td class="org-left">&nbsp;</td>
</tr>

<tr>
<td class="org-left">Done</td>
<td class="org-left">the done entries by month of closing, the latest first (archive)</td>
<td class="org-left">&nbsp;</td>
</tr>
</tbody>
</table>

&ldquo;Overdue&rdquo; means a passed deadline, or a passed schedule when there is no
deadline.  &ldquo;Today&rdquo; also holds the entries scheduled earlier whose deadline is
still ahead, as in Org&rsquo;s agenda; the &ldquo;today&rdquo; count of the title bar and the
`is:today` filter follow the same rule.  `S` cycles the order inside the groups: `auto` (the view&rsquo;s own
order), `priority`, `date`, `state`, `title`.


<a id="org91b4fd7"></a>

## Themes and settings

`T` cycles the themes: `muted-slate` (default), `nord`, `dawn` (light),
`matrix` and `emacs` (the colors of your current Emacs theme).  `,` opens the
settings screen: theme, density, line numbers, panes, priority style ((A),
HIGH or both), date style (`2026-12-24` or `tomorrow`), sort, done entries,
auto-save.  Settings last for the session; the last row copies them as Elisp
for your config, or opens Customize.

Keywords use the colors of the theme (`org-supertask-keyword-colors`); set
`org-supertask-use-org-faces` to `t` to use your `org-todo-keyword-faces` and
`org-priority-faces` instead.  `org-supertask-themes` defines the themes:
add your own palette there.


<a id="org335f4eb"></a>

## Command palette and help

`:` opens the command palette: type a few letters of any command (`arch`,
`sched`, `theme`&hellip;), move with the arrows or `C-n` / `C-p`, `RET` runs it.
`?` shows every key; `j` / `k` scroll it, any other key closes it.  The
transient menu of earlier versions is on `g?`.


<a id="org999f17b"></a>

# How Org maps to the dashboard

<table border="2" cellspacing="0" cellpadding="6" rules="groups" frame="hsides">


<colgroup>
<col  class="org-left" />

<col  class="org-left" />
</colgroup>
<thead>
<tr>
<th scope="col" class="org-left">Org</th>
<th scope="col" class="org-left">org-supertask</th>
</tr>
</thead>
<tbody>
<tr>
<td class="org-left">heading with a TODO keyword</td>
<td class="org-left">an entry (one line)</td>
</tr>

<tr>
<td class="org-left">heading tagged <code>:meeting:</code>, keyword or not</td>
<td class="org-left">a meeting entry</td>
</tr>

<tr>
<td class="org-left"><code>PROJ</code> heading</td>
<td class="org-left">a project: a group, its children are its tasks</td>
</tr>

<tr>
<td class="org-left"><code>MEETING</code> heading</td>
<td class="org-left">a meeting</td>
</tr>

<tr>
<td class="org-left">nearest <code>PROJ</code> ancestor, else nearest heading without keyword</td>
<td class="org-left">the group (<code>+project</code> in todo.txt terms)</td>
</tr>

<tr>
<td class="org-left"><code>[#A]</code> <code>[#B]</code> <code>[#C]</code> / no cookie</td>
<td class="org-left">(A) HIGH / (B) MEDIUM / (C) LOW / none</td>
</tr>

<tr>
<td class="org-left"><code>SCHEDULED</code> (date, time, range, repeater)</td>
<td class="org-left"><code>sched:</code> (<code>at:</code> for meetings)</td>
</tr>

<tr>
<td class="org-left"><code>DEADLINE</code></td>
<td class="org-left"><code>due:</code></td>
</tr>

<tr>
<td class="org-left"><code>DONE</code>, <code>CANCELED</code>, <code>FIXED</code></td>
<td class="org-left">done (hidden unless <code>zh</code>; all in the Done view)</td>
</tr>

<tr>
<td class="org-left"><code>LOGBOOK</code> clocks, <code>Effort</code> property</td>
<td class="org-left"><code>[clocked/effort]</code></td>
</tr>

<tr>
<td class="org-left">body text</td>
<td class="org-left">notes (<code>¶</code>)</td>
</tr>

<tr>
<td class="org-left"><code>- Attendees:</code> line (or <code>ATTENDEES</code>), <code>LOCATION</code></td>
<td class="org-left">meeting people and place</td>
</tr>

<tr>
<td class="org-left"><code>**** Notes</code> below a meeting</td>
<td class="org-left">the notes of the meeting</td>
</tr>

<tr>
<td class="org-left">heading right below <code>** MEETINGS</code></td>
<td class="org-left">a meeting, even without keyword</td>
</tr>
</tbody>
</table>

Other headings without a keyword are never listed as entries; nested tasks are
indented under their parent.  Headings with the same title (such as two
`Test Project`) stay separate.


<a id="org46b80a3"></a>

# Keys

Every key below works in Evil normal state.  `SPC` stays Doom&rsquo;s leader.
which-key describes the prefixes `n`, `c`, `d`, `C`, `f`, `y`, `z` and `g`.


<a id="orgdaf8bc0"></a>

## Move and view

<table border="2" cellspacing="0" cellpadding="6" rules="groups" frame="hsides">


<colgroup>
<col  class="org-left" />

<col  class="org-left" />
</colgroup>
<thead>
<tr>
<th scope="col" class="org-left">Key</th>
<th scope="col" class="org-left">Action</th>
</tr>
</thead>
<tbody>
<tr>
<td class="org-left"><code>j</code> / <code>k</code>, arrows</td>
<td class="org-left">next / previous line (counts work: <code>5j</code>)</td>
</tr>

<tr>
<td class="org-left"><code>gg</code> / <code>G</code></td>
<td class="org-left">first / last line</td>
</tr>

<tr>
<td class="org-left"><code>C-d</code> / <code>C-u</code></td>
<td class="org-left">half a page down / up (<code>C-u</code> with Evil; <code>C-f</code> / <code>C-b</code>, <code>PgDn</code> / <code>PgUp</code>: a page)</td>
</tr>

<tr>
<td class="org-left"><code>zz</code> <code>zt</code> <code>zb</code></td>
<td class="org-left">scroll to show the selected line in the middle / top / bottom</td>
</tr>

<tr>
<td class="org-left"><code>gj</code> / <code>gk</code>, <code>}</code> / <code>{</code></td>
<td class="org-left">next / previous group</td>
</tr>

<tr>
<td class="org-left"><code>RET</code> / <code>go</code></td>
<td class="org-left">open the entry in its Org file / in another window</td>
</tr>

<tr>
<td class="org-left"><code>TAB</code>, <code>za</code> <code>zo</code> <code>zc</code></td>
<td class="org-left">fold / unfold the group</td>
</tr>

<tr>
<td class="org-left"><code>zR</code> <code>zM</code> <code>S-TAB</code></td>
<td class="org-left">open all / close all / toggle all groups</td>
</tr>

<tr>
<td class="org-left"><code>zh</code></td>
<td class="org-left">show / hide done entries</td>
</tr>

<tr>
<td class="org-left"><code>gt</code> <code>gT</code>, <code>&gt;</code> <code>&lt;</code></td>
<td class="org-left">next / previous view</td>
</tr>

<tr>
<td class="org-left"><code>S</code></td>
<td class="org-left">cycle the sort order</td>
</tr>

<tr>
<td class="org-left"><code>T</code></td>
<td class="org-left">cycle the theme</td>
</tr>

<tr>
<td class="org-left"><code>[</code> / <code>]</code></td>
<td class="org-left">hide / show the FILTERS pane / the DETAIL pane</td>
</tr>

<tr>
<td class="org-left"><code>C-w h</code> / <code>C-w l</code></td>
<td class="org-left">focus the pane on the left / right (see &ldquo;Moving between the panes&rdquo;)</td>
</tr>

<tr>
<td class="org-left"><code>zl</code> / <code>zD</code></td>
<td class="org-left">line numbers / density (compact or comfortable)</td>
</tr>

<tr>
<td class="org-left"><code>gr</code></td>
<td class="org-left">rescan the files (also automatic after saves)</td>
</tr>

<tr>
<td class="org-left"><code>?</code> / <code>:</code> / <code>,</code></td>
<td class="org-left">help / command palette / settings</td>
</tr>

<tr>
<td class="org-left"><code>g?</code></td>
<td class="org-left">the transient menu of every command</td>
</tr>

<tr>
<td class="org-left"><code>q</code></td>
<td class="org-left">quit</td>
</tr>
</tbody>
</table>


<a id="org536f531"></a>

## Create

<table border="2" cellspacing="0" cellpadding="6" rules="groups" frame="hsides">


<colgroup>
<col  class="org-left" />

<col  class="org-left" />
</colgroup>
<thead>
<tr>
<th scope="col" class="org-left">Key</th>
<th scope="col" class="org-left">Action</th>
</tr>
</thead>
<tbody>
<tr>
<td class="org-left"><code>a</code></td>
<td class="org-left">quick add a todo.txt-like line (see below) into the group at point</td>
</tr>

<tr>
<td class="org-left"><code>o</code></td>
<td class="org-left">add right below the entry at point (or at the top of the group)</td>
</tr>

<tr>
<td class="org-left"><code>A</code> (<code>nt</code>)</td>
<td class="org-left">new task with the form</td>
</tr>

<tr>
<td class="org-left"><code>M</code> (<code>nm</code>)</td>
<td class="org-left">schedule a meeting: title, date and time, then the form</td>
</tr>

<tr>
<td class="org-left"><code>P</code> (<code>np</code>)</td>
<td class="org-left">new project (next to the project at point)</td>
</tr>

<tr>
<td class="org-left"><code>ns</code></td>
<td class="org-left">new subtask under the entry at point</td>
</tr>
</tbody>
</table>

The group at point is a context: in a project the entry goes to that project, in
the `Meetings` view a quick add creates a meeting, in the `States` view it gets the
state of the group, in the `Priority` view its priority, in the agenda `Today`
group it is scheduled today.


<a id="org16857b0"></a>

## Edit

<table border="2" cellspacing="0" cellpadding="6" rules="groups" frame="hsides">


<colgroup>
<col  class="org-left" />

<col  class="org-left" />
</colgroup>
<thead>
<tr>
<th scope="col" class="org-left">Key</th>
<th scope="col" class="org-left">Action</th>
</tr>
</thead>
<tbody>
<tr>
<td class="org-left"><code>e</code></td>
<td class="org-left">edit every field in the form</td>
</tr>

<tr>
<td class="org-left"><code>i</code> (<code>cD</code>)</td>
<td class="org-left">write / edit the notes (description) in an Org buffer</td>
</tr>

<tr>
<td class="org-left"><code>R</code> (<code>cc</code>)</td>
<td class="org-left">rename</td>
</tr>

<tr>
<td class="org-left"><code>E</code></td>
<td class="org-left">edit the whole entry as Org text (indirect buffer, all Org commands)</td>
</tr>

<tr>
<td class="org-left"><code>x</code></td>
<td class="org-left">done / reopen (<code>BUG</code> becomes <code>FIXED</code>, a repeating entry moves on)</td>
</tr>

<tr>
<td class="org-left"><code>X</code></td>
<td class="org-left">cancel / reopen</td>
</tr>

<tr>
<td class="org-left"><code>t</code> (<code>cS</code>)</td>
<td class="org-left">set the state with Org&rsquo;s fast selection (your <code>t m p a h i f o b d c x</code> keys)</td>
</tr>

<tr>
<td class="org-left"><code>p</code> (<code>cp</code>)</td>
<td class="org-left">priority: <code>a</code> HIGH, <code>b</code> MEDIUM, <code>c</code> LOW, <code>SPC</code> none</td>
</tr>

<tr>
<td class="org-left"><code>+</code> <code>-</code> (<code>K</code> <code>J</code>)</td>
<td class="org-left">priority up / down: none → LOW → MEDIUM → HIGH</td>
</tr>

<tr>
<td class="org-left"><code>@</code> (<code>ct</code>)</td>
<td class="org-left">tags (comma separated, completion from all your tags)</td>
</tr>

<tr>
<td class="org-left"><code>ce</code> <code>cl</code> <code>ca</code></td>
<td class="org-left">effort, location, attendees</td>
</tr>

<tr>
<td class="org-left"><code>m</code> (<code>cm</code>)</td>
<td class="org-left">move to another project or section (or a new project)</td>
</tr>

<tr>
<td class="org-left"><code>M-j</code> <code>M-k</code></td>
<td class="org-left">move down / up among its siblings in the file</td>
</tr>
</tbody>
</table>

Reopening (`x` or `X` again) restores the state the entry had before.  When
that state cannot be guessed (a `PROJ`, `FEATURE` or `IDEA` marked `DONE`), it
is kept in a `REOPEN_STATE` property while the entry is closed.  An entry
without keyword, such as a heading tagged `:meeting:`, reopens without keyword.


<a id="org524de46"></a>

## Dates and clock

<table border="2" cellspacing="0" cellpadding="6" rules="groups" frame="hsides">


<colgroup>
<col  class="org-left" />

<col  class="org-left" />
</colgroup>
<thead>
<tr>
<th scope="col" class="org-left">Key</th>
<th scope="col" class="org-left">Action</th>
</tr>
</thead>
<tbody>
<tr>
<td class="org-left"><code>s</code></td>
<td class="org-left">schedule: Org&rsquo;s date prompt and calendar, e.g. <code>fri 10:00</code>, <code>+2d 14:00-15:00</code>, <code>dec 24 9:30</code>, <code>10:00+1:30</code></td>
</tr>

<tr>
<td class="org-left"><code>D</code></td>
<td class="org-left">deadline (same prompt)</td>
</tr>

<tr>
<td class="org-left"><code>ds</code> <code>dD</code> (or <code>SPC u s</code> <code>SPC u D</code>)</td>
<td class="org-left">remove the schedule / deadline</td>
</tr>

<tr>
<td class="org-left"><code>H</code> <code>L</code></td>
<td class="org-left">move the date one day earlier / later (<code>3L</code> three days)</td>
</tr>

<tr>
<td class="org-left"><code>cr</code></td>
<td class="org-left">repeat: <code>+1w</code>, <code>.+1d</code>, <code>++1m</code>&hellip; (empty stops it)</td>
</tr>

<tr>
<td class="org-left"><code>I</code> (<code>Ci</code>)</td>
<td class="org-left">clock in</td>
</tr>

<tr>
<td class="org-left"><code>O</code> (<code>Co</code>)</td>
<td class="org-left">clock out</td>
</tr>

<tr>
<td class="org-left"><code>Cc</code> <code>Cg</code></td>
<td class="org-left">cancel the running clock / go to the clocked entry</td>
</tr>

<tr>
<td class="org-left"><code>Cl</code></td>
<td class="org-left">log time worked earlier: start date and time, then <code>11:30</code> or a duration (<code>45m</code>, <code>1h30</code>)</td>
</tr>

<tr>
<td class="org-left"><code>Cr</code></td>
<td class="org-left">clock report: today, this week, this month, all time (Org clock tables)</td>
</tr>
</tbody>
</table>


<a id="org7381983"></a>

## Delete, archive, undo

<table border="2" cellspacing="0" cellpadding="6" rules="groups" frame="hsides">


<colgroup>
<col  class="org-left" />

<col  class="org-left" />
</colgroup>
<thead>
<tr>
<th scope="col" class="org-left">Key</th>
<th scope="col" class="org-left">Action</th>
</tr>
</thead>
<tbody>
<tr>
<td class="org-left"><code>dd</code></td>
<td class="org-left">delete (asks first; the text goes to the kill ring)</td>
</tr>

<tr>
<td class="org-left">&nbsp;</td>
<td class="org-left">on a project: delete with its entries, move its entries elsewhere, or archive it</td>
</tr>

<tr>
<td class="org-left"><code>da</code></td>
<td class="org-left">archive (<code>org-archive-subtree</code>, to <code>file.org_archive</code> by default)</td>
</tr>

<tr>
<td class="org-left"><code>dA</code></td>
<td class="org-left">archive the done entries of the current view (filter applied, folded groups left out); the prompt counts the open entries inside them</td>
</tr>

<tr>
<td class="org-left"><code>dp</code></td>
<td class="org-left">remove the priority</td>
</tr>

<tr>
<td class="org-left"><code>u</code></td>
<td class="org-left">undo the last change (30 levels, across files)</td>
</tr>
</tbody>
</table>

`u` refuses when a file was changed outside org-supertask since that change;
Org&rsquo;s own undo still works in the file.  Undoing an archive also removes the
archived copy.  Clocking is not undoable (clock out or `Cc` instead).


<a id="orge2a59c1"></a>

## Multi-selection (bulk)

`v` starts a selection at the selected line (`VISUAL` in the status bar); move
with `j` / `k` / `G`&hellip; and press `x` `X` `t` `p` `+` `-` `K` `J` `s` `D` `H`
`L` `@` (adds tags) `m` or `d` (delete): the command applies to every selected
entry.  `v`, `ESC` or `q` ends the selection.  Project lines inside the
selection are ignored, so a selection that crosses into a project never acts on
the project itself; bulk delete refuses projects (delete them one at a time
with `dd`).


<a id="org424c5ed"></a>

## Copy and filter

<table border="2" cellspacing="0" cellpadding="6" rules="groups" frame="hsides">


<colgroup>
<col  class="org-left" />

<col  class="org-left" />
</colgroup>
<thead>
<tr>
<th scope="col" class="org-left">Key</th>
<th scope="col" class="org-left">Action</th>
</tr>
</thead>
<tbody>
<tr>
<td class="org-left"><code>yy</code> <code>yb</code> <code>yt</code> <code>yl</code></td>
<td class="org-left">copy the title / the notes / as a todo.txt line / store an Org link</td>
</tr>

<tr>
<td class="org-left"><code>/</code> (<code>ff</code>)</td>
<td class="org-left">filter, updated while you type (syntax below)</td>
</tr>

<tr>
<td class="org-left"><code>fp</code> <code>ft</code> <code>fs</code> <code>fP</code></td>
<td class="org-left">filter by project / tag / state / priority</td>
</tr>

<tr>
<td class="org-left"><code>F</code> (<code>fc</code>)</td>
<td class="org-left">clear the filter</td>
</tr>

<tr>
<td class="org-left"><code>fx</code></td>
<td class="org-left">clear the selection of the FILTERS pane, keep typed words</td>
</tr>
</tbody>
</table>


<a id="org3df55c4"></a>

# Quick add: todo.txt syntax

`a` (and the title prompt of `A`, `M`, `P`) reads one line:

    [STATE] [(A)] Title [+project] [@tag] [key:value...] [-- description]

<table border="2" cellspacing="0" cellpadding="6" rules="groups" frame="hsides">


<colgroup>
<col  class="org-left" />

<col  class="org-left" />
</colgroup>
<thead>
<tr>
<th scope="col" class="org-left">Token</th>
<th scope="col" class="org-left">Meaning</th>
</tr>
</thead>
<tbody>
<tr>
<td class="org-left"><code>BUG</code>, <code>MEETING</code>, <code>IDEA</code>&hellip;</td>
<td class="org-left">state, as first word, in capitals</td>
</tr>

<tr>
<td class="org-left"><code>(A)</code> <code>[#B]</code> <code>#c</code> <code>pri:a</code></td>
<td class="org-left">priority</td>
</tr>

<tr>
<td class="org-left"><code>+Back-end</code></td>
<td class="org-left">project (or section such as <code>+Inbox</code>); loose match, a new name creates the project</td>
</tr>

<tr>
<td class="org-left"><code>@backend</code> or <code>:backend:urgent:</code></td>
<td class="org-left">tags</td>
</tr>

<tr>
<td class="org-left"><code>sched:fri@10:00</code> <code>s:</code> <code>t:</code></td>
<td class="org-left">scheduled; anything Org&rsquo;s date prompt reads, time joined with <code>@</code>, <code>T</code> or <code>_</code></td>
</tr>

<tr>
<td class="org-left"><code>due:+3d</code> <code>d:</code> <code>deadline:</code></td>
<td class="org-left">deadline</td>
</tr>

<tr>
<td class="org-left"><code>effort:1h30</code> <code>e:</code></td>
<td class="org-left">effort (<code>0:30</code>, <code>45m</code>, <code>2h</code>; a bare number is minutes, as in Org)</td>
</tr>

<tr>
<td class="org-left"><code>rec:+1w</code> <code>every:</code> <code>r:</code></td>
<td class="org-left">repeater (<code>+1w</code>, <code>.+1d</code>, <code>++1m</code>, <code>weekly</code>)</td>
</tr>

<tr>
<td class="org-left"><code>loc:"Room 2"</code> <code>with:"Ana, Rui"</code></td>
<td class="org-left">location and attendees (quote values with spaces)</td>
</tr>

<tr>
<td class="org-left"><code>-- some text</code></td>
<td class="org-left">notes</td>
</tr>
</tbody>
</table>

Dates: `today`, `tomorrow`, `fri`, `+2d`, `2026-12-24`, `dec 24`, with a time
`@10:00`, a range `@14:00-15:00` or a duration `@10:00+1:30`.  `TAB` completes
`+projects` and `@tags`.  Examples:

    (A) Fix the login redirect +Back-end @backend due:fri -- Safari only
    MEETING Sprint review +Main-app sched:tomorrow@14:00-15:00 loc:"Room 2"
    Call the bank due:today@16:00
    IDEA Animated icons +Main-app

A new meeting without an end time lasts `org-supertask-meeting-duration` (60
minutes).


<a id="org83e9630"></a>

# The form

`A`, `M`, `P` and `e` open a form showing every field:

    New task
    
     i  Title        Fix the login redirect
     t  State        BUG
     p  Priority     HIGH (A)
     m  Project      +Back-end  ‹tasks›
     s  Scheduled    <2026-12-09 Wed 10:00>  tomorrow 10:00
     d  Deadline     —
     r  Repeat       —
     e  Effort       1:30
     T  Tags         :backend:
     D  Description  2 line(s), press D to edit
                    │ Steps: log in twice.
                    │ Only on Safari.
    
     [ Save ]    C-c C-c · ZZ · RET here
     [ Cancel ]  C-c C-k · ZQ · q

Move with `j` / `k` and press `RET` (or the field key) to edit a field, `x` to
clear it.  Meetings also show `l` Location and `a` Attendees.  Save with
`C-c C-c` or `ZZ`, cancel with `C-c C-k`, `ZQ` or `q`.  The description opens an
Org buffer: write, then `C-c C-c` or `ZZ` (`C-c C-k` / `ZQ` cancels).  A line
starting with stars, such as `* item`, is saved with one space before it (an
Org list item), so it can never become a heading.

Each date keeps its own repeater: editing only Scheduled leaves the Deadline
untouched.  Changing the Repeat field gives the new repeater to both dates.


<a id="org9c465b2"></a>

# Filter syntax

Words match titles, projects and tags; tokens combine with AND; `-token`
negates.

<table border="2" cellspacing="0" cellpadding="6" rules="groups" frame="hsides">


<colgroup>
<col  class="org-left" />

<col  class="org-left" />
</colgroup>
<thead>
<tr>
<th scope="col" class="org-left">Token</th>
<th scope="col" class="org-left">Matches</th>
</tr>
</thead>
<tbody>
<tr>
<td class="org-left"><code>login</code></td>
<td class="org-left">text in the title, project or tags</td>
</tr>

<tr>
<td class="org-left"><code>+back-end</code></td>
<td class="org-left">project</td>
</tr>

<tr>
<td class="org-left"><code>@back</code> or <code>:back</code></td>
<td class="org-left">tag (prefix, inherited tags included)</td>
</tr>

<tr>
<td class="org-left"><code>(A)</code> <code>#a</code> <code>pri:a</code> <code>pri:none</code></td>
<td class="org-left">priority</td>
</tr>

<tr>
<td class="org-left"><code>BUG</code> or <code>is:bug</code></td>
<td class="org-left">state</td>
</tr>

<tr>
<td class="org-left"><code>file:tasks</code></td>
<td class="org-left">file: a file&rsquo;s <code>:name</code> selects that file; other text matches names by prefix</td>
</tr>

<tr>
<td class="org-left"><code>is:open</code> <code>is:done</code> <code>is:overdue</code> <code>is:today</code></td>
<td class="org-left">status</td>
</tr>

<tr>
<td class="org-left"><code>is:meeting</code> <code>is:project</code> <code>is:task</code></td>
<td class="org-left">type</td>
</tr>

<tr>
<td class="org-left"><code>is:clocking</code> <code>is:clocked</code> <code>is:repeat</code> <code>is:desc</code> <code>is:nodate</code></td>
<td class="org-left">other</td>
</tr>

<tr>
<td class="org-left"><code>due:today</code> <code>due:week</code> <code>due:overdue</code> <code>due:none</code> <code>due:+3d</code> <code>due:2026-12-24</code></td>
<td class="org-left">deadline</td>
</tr>

<tr>
<td class="org-left"><code>sched:...</code></td>
<td class="org-left">the same for the schedule</td>
</tr>
</tbody>
</table>

`is:done` or a done keyword shows done entries even when they are hidden.
`is:done` matches every done state; `DONE` matches that keyword only.  A click
in the FILTERS pane, `fp`, `ft`, `fs` and `fP` replace the filter of the same
kind (project, tag, state, priority, file) and keep the others.


<a id="orgb286af3"></a>

# Options

All options are in `M-x customize-group RET org-supertask`.

<table border="2" cellspacing="0" cellpadding="6" rules="groups" frame="hsides">


<colgroup>
<col  class="org-left" />

<col  class="org-left" />

<col  class="org-left" />
</colgroup>
<thead>
<tr>
<th scope="col" class="org-left">Option</th>
<th scope="col" class="org-left">Default</th>
<th scope="col" class="org-left">Purpose</th>
</tr>
</thead>
<tbody>
<tr>
<td class="org-left"><code>org-supertask-files</code></td>
<td class="org-left"><code>supertask.org</code> in <code>org-directory</code></td>
<td class="org-left">files, directories, patterns, roles</td>
</tr>

<tr>
<td class="org-left"><code>org-supertask-default-file</code></td>
<td class="org-left">the <code>:inbox</code> file, else the first</td>
<td class="org-left">new projects and inbox tasks</td>
</tr>

<tr>
<td class="org-left"><code>org-supertask-meetings-file</code></td>
<td class="org-left">the <code>:meetings</code> file, else default</td>
<td class="org-left">new meetings</td>
</tr>

<tr>
<td class="org-left"><code>org-supertask-inbox-heading</code></td>
<td class="org-left"><code>("Tasks %Y" "Inbox")</code></td>
<td class="org-left">heading when no file has <code>:inbox</code></td>
</tr>

<tr>
<td class="org-left"><code>org-supertask-meetings-heading</code></td>
<td class="org-left"><code>("Meetings %Y" "MEETINGS")</code></td>
<td class="org-left">heading when no file has <code>:meetings</code></td>
</tr>

<tr>
<td class="org-left"><code>org-supertask-projects-heading</code></td>
<td class="org-left"><code>"Tasks %Y"</code></td>
<td class="org-left">heading when no file has <code>:projects</code></td>
</tr>

<tr>
<td class="org-left"><code>org-supertask-project-list-heading</code></td>
<td class="org-left"><code>"Project List"</code></td>
<td class="org-left">list of links kept in sync with the projects</td>
</tr>

<tr>
<td class="org-left"><code>org-supertask-section-clocktable</code></td>
<td class="org-left"><code>t</code></td>
<td class="org-left">clock table in a new projects section</td>
</tr>

<tr>
<td class="org-left"><code>org-supertask-todo-keywords</code></td>
<td class="org-left">the sequence above</td>
<td class="org-left">keywords of every managed file</td>
</tr>

<tr>
<td class="org-left"><code>org-supertask-project-keywords</code></td>
<td class="org-left"><code>("PROJ")</code></td>
<td class="org-left">project keywords</td>
</tr>

<tr>
<td class="org-left"><code>org-supertask-meeting-keywords</code></td>
<td class="org-left"><code>("MEETING")</code></td>
<td class="org-left">meeting keywords</td>
</tr>

<tr>
<td class="org-left"><code>org-supertask-meeting-tag</code></td>
<td class="org-left"><code>"meeting"</code></td>
<td class="org-left">tag making any heading a meeting</td>
</tr>

<tr>
<td class="org-left"><code>org-supertask-done-keyword-alist</code></td>
<td class="org-left"><code>(("BUG" . "FIXED"))</code></td>
<td class="org-left">done keyword per state</td>
</tr>

<tr>
<td class="org-left"><code>org-supertask-priority-labels</code></td>
<td class="org-left">HIGH, MEDIUM, LOW</td>
<td class="org-left">priority names</td>
</tr>

<tr>
<td class="org-left"><code>org-supertask-repeat-keeps-state</code></td>
<td class="org-left"><code>t</code></td>
<td class="org-left">a repeating MEETING stays a MEETING</td>
</tr>

<tr>
<td class="org-left"><code>org-supertask-clock-in-state</code></td>
<td class="org-left"><code>nil</code></td>
<td class="org-left">e.g. <code>"INPROGRESS"</code> on clock in</td>
</tr>

<tr>
<td class="org-left"><code>org-supertask-clock-in-from-states</code></td>
<td class="org-left"><code>("TODO" "CHECK" "ONHOLD")</code></td>
<td class="org-left">states switched on clock in</td>
</tr>

<tr>
<td class="org-left"><code>org-supertask-meeting-duration</code></td>
<td class="org-left"><code>60</code></td>
<td class="org-left">default meeting length (minutes)</td>
</tr>

<tr>
<td class="org-left"><code>org-supertask-meeting-end-style</code></td>
<td class="org-left"><code>deadline</code></td>
<td class="org-left">end as <code>DEADLINE</code>, or <code>range</code> (<code>10:00-11:00</code>)</td>
</tr>

<tr>
<td class="org-left"><code>org-supertask-attendees-style</code></td>
<td class="org-left"><code>body</code></td>
<td class="org-left"><code>- Attendees:</code> line, or <code>property</code></td>
</tr>

<tr>
<td class="org-left"><code>org-supertask-meeting-notes-heading</code></td>
<td class="org-left"><code>"Notes"</code></td>
<td class="org-left"><code>**** Notes</code> of meetings, <code>nil</code> for the body</td>
</tr>

<tr>
<td class="org-left"><code>org-supertask-blank-before-notes</code></td>
<td class="org-left"><code>auto</code></td>
<td class="org-left">blank line before new notes: as the file, <code>t</code>, <code>nil</code></td>
</tr>

<tr>
<td class="org-left"><code>org-supertask-default-view</code></td>
<td class="org-left"><code>projects</code></td>
<td class="org-left">first view</td>
</tr>

<tr>
<td class="org-left"><code>org-supertask-default-sort</code></td>
<td class="org-left"><code>auto</code></td>
<td class="org-left">order inside the groups</td>
</tr>

<tr>
<td class="org-left"><code>org-supertask-show-done</code></td>
<td class="org-left"><code>nil</code></td>
<td class="org-left">show done entries at start</td>
</tr>

<tr>
<td class="org-left"><code>org-supertask-theme</code></td>
<td class="org-left"><code>muted-slate</code></td>
<td class="org-left">color theme (<code>T</code> cycles)</td>
</tr>

<tr>
<td class="org-left"><code>org-supertask-themes</code></td>
<td class="org-left">4 palettes</td>
<td class="org-left">the themes; add your own</td>
</tr>

<tr>
<td class="org-left"><code>org-supertask-keyword-colors</code></td>
<td class="org-left">a color per keyword</td>
<td class="org-left">keyword colors in the theme</td>
</tr>

<tr>
<td class="org-left"><code>org-supertask-use-org-faces</code></td>
<td class="org-left"><code>nil</code></td>
<td class="org-left">use <code>org-todo-keyword-faces</code> instead</td>
</tr>

<tr>
<td class="org-left"><code>org-supertask-show-sidebar</code></td>
<td class="org-left"><code>t</code></td>
<td class="org-left">FILTERS pane</td>
</tr>

<tr>
<td class="org-left"><code>org-supertask-show-detail</code></td>
<td class="org-left"><code>t</code></td>
<td class="org-left">DETAIL pane</td>
</tr>

<tr>
<td class="org-left"><code>org-supertask-sidebar-width</code></td>
<td class="org-left"><code>26</code></td>
<td class="org-left">FILTERS width</td>
</tr>

<tr>
<td class="org-left"><code>org-supertask-detail-width</code></td>
<td class="org-left"><code>36</code></td>
<td class="org-left">DETAIL width</td>
</tr>

<tr>
<td class="org-left"><code>org-supertask-line-numbers</code></td>
<td class="org-left"><code>t</code></td>
<td class="org-left">numbered entries</td>
</tr>

<tr>
<td class="org-left"><code>org-supertask-density</code></td>
<td class="org-left"><code>compact</code></td>
<td class="org-left">or <code>comfortable</code> (blank line between groups)</td>
</tr>

<tr>
<td class="org-left"><code>org-supertask-priority-style</code></td>
<td class="org-left"><code>letter</code></td>
<td class="org-left"><code>(A)</code>, <code>label</code> (HIGH) or <code>both</code></td>
</tr>

<tr>
<td class="org-left"><code>org-supertask-date-style</code></td>
<td class="org-left"><code>iso</code></td>
<td class="org-left"><code>2026-12-24</code> or <code>relative</code> (<code>tomorrow</code>)</td>
</tr>

<tr>
<td class="org-left"><code>org-supertask-preview-lines</code></td>
<td class="org-left"><code>12</code></td>
<td class="org-left">notes lines in DETAIL</td>
</tr>

<tr>
<td class="org-left"><code>org-supertask-auto-save</code></td>
<td class="org-left"><code>t</code></td>
<td class="org-left">save after each change</td>
</tr>

<tr>
<td class="org-left"><code>org-supertask-insert-at-top</code></td>
<td class="org-left"><code>nil</code></td>
<td class="org-left">new entries first instead of last</td>
</tr>

<tr>
<td class="org-left"><code>org-supertask-undo-limit</code></td>
<td class="org-left"><code>30</code></td>
<td class="org-left">undo levels</td>
</tr>
</tbody>
</table>

For instance, to use the Nord theme and switch tasks to `INPROGRESS` when you
clock in:

    (after! org-supertask
      (setq org-supertask-theme 'nord
            org-supertask-clock-in-state "INPROGRESS"))


<a id="org4288df4"></a>

# Other commands

-   `M-x org-supertask-export-todotxt` writes every entry to a todo.txt file.  It
    never overwrites an Org file, and asks before overwriting any other file.
-   `M-x org-supertask-clock-report` works from anywhere.


<a id="org45aadc5"></a>

# Tests

    make test      # ERT suite, with Doom's Org and Evil
    make compile   # byte-compile, should print no warning

The `Makefile` uses `~/.config/emacs/.local/straight/build-30.2`; set
`STRAIGHT`&hellip; to another build directory, or run `make test-builtin` for
Emacs&rsquo; own Org without Evil.  When `my_tasks.org` and `my_meetings.org` are next
to the package, one test runs on copies of them: they are only read.

<a id="org45aadc7"></a>

# Screenshots


![Screenshot](/screenshots/Screenshot_2026-12-09.png "org-supertask Screenshot")

---

![Screenshot](/screenshots/Screenshot_2026-12-09_02.png "org-supertask Screenshot")

---

![Screenshot](/screenshots/Screenshot_2026-12-09_03.png "org-supertask Screenshot")

---

![Screenshot](/screenshots/Screenshot_2026-12-09_04.png "org-supertask Screenshot")

---

![Screenshot](/screenshots/Screenshot_2026-12-09_05.png "org-supertask Screenshot")

---

![Screenshot](/screenshots/Screenshot_2026-12-09_06.png "org-supertask Screenshot")
