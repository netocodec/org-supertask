;;; org-supertask.el --- A todo.txt-style task manager for Org mode -*- lexical-binding: t; -*-

;; Copyright (C) 2026 Bruno Neto

;; Author: Bruno Neto
;; Version: 2.0.0
;; Package-Requires: ((emacs "29.1") (org "9.6"))
;; Keywords: outlines, calendar, convenience
;; SPDX-License-Identifier: GPL-3.0-or-later

;; This file is not part of GNU Emacs.

;; This program is free software: you can redistribute it and/or modify
;; it under the terms of the GNU General Public License as published by
;; the Free Software Foundation, either version 3 of the License, or
;; (at your option) any later version.

;; This program is distributed in the hope that it will be useful,
;; but WITHOUT ANY WARRANTY; without even the implied warranty of
;; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
;; GNU General Public License for more details.

;; You should have received a copy of the GNU General Public License
;; along with this program.  If not, see <https://www.gnu.org/licenses/>.

;;; Commentary:

;; org-supertask is a keyboard driven task manager in the spirit of the
;; todo.txt tools, built on plain Org files.
;;
;; - A dashboard in three panes, like the tuxedo todo.txt manager: a
;;   FILTERS pane (files, projects, tags and states with counts), the
;;   list of entries, and a DETAIL pane for the selected entry, under a
;;   title bar and above a status bar, in color themes.
;; - The list shows the tasks, meetings and projects of one or more Org
;;   files, one line per entry, grouped by project, by date, by state,
;;   by priority, as a flat todo.txt-like list or as a log of done
;;   entries.  A command palette, a help screen and a multi-selection
;;   mode complete it.
;; - Tasks, meetings and projects are created, edited, moved and
;;   deleted with Evil keys (plain Emacs keys work as well).
;; - Priorities A, B and C are shown as HIGH, MEDIUM and LOW; SCHEDULED
;;   and DEADLINE take dates and times; entries are clocked in and out;
;;   every entry can carry a description.
;; - Everything is stored as regular Org: headings, TODO keywords,
;;   priority cookies, planning lines, property drawers and LOGBOOK
;;   clocks.  Org's own commands do the work, so logging, repeaters,
;;   habits, the agenda and capture keep working.
;;
;; Set the files with `org-supertask-files', start with M-x org-supertask
;; and press ? for the keys or : for the command palette.

;;; Code:

(require 'cl-lib)
(require 'subr-x)
(require 'calendar)
(require 'org)
(require 'org-element)
(require 'org-clock)
(require 'org-duration)
(require 'org-refile)
(require 'org-archive)
(require 'transient)
(require 'face-remap)

(declare-function evil-define-key* "evil-core")
(declare-function evil-set-initial-state "evil-core")
(declare-function evil-get-auxiliary-keymap "evil-core")
(declare-function evil-normalize-keymaps "evil-core")
(declare-function evil-local-set-key "evil-core")
(declare-function evil-insert-state "evil-states")
(declare-function evil-normal-state "evil-states")
(defvar evil-local-mode)
(defvar evil-normal-state-cursor)
(defvar evil-motion-state-cursor)
(defvar evil-visual-state-cursor)
(defvar evil-emacs-state-cursor)
(defvar evil-snipe-disabled-modes)
(defvar hl-line-mode)
(defvar global-hl-line-mode)
(defvar display-line-numbers-mode)
(declare-function global-hl-line-unhighlight "hl-line")
(declare-function evil-define-minor-mode-key "evil-core")
(defvar crm-separator)
(defvar org-time-was-given)
(defvar org-end-time-was-given)


;;;; Customization

(defgroup org-supertask nil
  "A todo.txt-style task manager for Org mode."
  :group 'org
  :prefix "org-supertask-")

(defcustom org-supertask-files nil
  "Org files managed by org-supertask.
A list of entries, each one of:

- a file name, such as \"~/org/tasks.org\";
- a directory: every .org file directly inside it is used;
- a wildcard pattern, such as \"~/org/work-*.org\";
- a list (FILE . PROPERTIES) where PROPERTIES is a property list:
    :name NAME          label of the file in the dashboard
    :inbox HEADING      new tasks without a project are filed here
    :meetings HEADING   new meetings are filed here
    :projects HEADING   new projects are created here
  HEADING is a heading title, an outline path such as
  (\"Tasks %Y\" \"Inbox\"), or t for the top level of FILE.  %Y
  stands for the current year.  Missing headings are created when
  first needed.

For instance:

  ((\"~/org/my_tasks.org\" :inbox (\"Tasks %Y\" \"Inbox\")
                           :projects (\"Tasks %Y\"))
   (\"~/org/my_meetings.org\" :meetings (\"Meetings %Y\" \"MEETINGS\")))

nil means a single file named \"supertask.org\" in `org-directory',
created on first use.  The symbol `agenda' means the files of
`org-agenda-files'.  A role no entry gives falls back to
`org-supertask-default-file', `org-supertask-meetings-file' and the
`org-supertask-inbox-heading', `org-supertask-meetings-heading' and
`org-supertask-projects-heading' options."
  :type '(choice
          (const :tag "supertask.org in `org-directory'" nil)
          (const :tag "The Org agenda files" agenda)
          (repeat :tag "Files, directories or patterns"
                  (choice (file :tag "File, directory or pattern")
                          (cons :tag "File with a role"
                                (file :tag "File")
                                (plist :tag "Properties"
                                       :options
                                       ((:name string)
                                        (:inbox (choice (const :tag "Top level" t)
                                                        string (repeat string)))
                                        (:meetings (choice (const :tag "Top level" t)
                                                           string (repeat string)))
                                        (:projects (choice (const :tag "Top level" t)
                                                           string (repeat string))))))))))

(defcustom org-supertask-default-file nil
  "File receiving new projects and the tasks that have no project.
nil means the first file of `org-supertask-files'."
  :type '(choice (const :tag "First managed file" nil) file))

(defcustom org-supertask-meetings-file nil
  "File receiving new meetings that have no project.
nil means `org-supertask-default-file'."
  :type '(choice (const :tag "Same as the default file" nil) file))

(defcustom org-supertask-inbox-heading '("Tasks %Y" "Inbox")
  "Heading receiving new tasks that have no project.
A heading title, or a list of titles forming an outline path such
as (\"Tasks %Y\" \"Inbox\").  In a title, %Y stands for the current
year (and %m for the month), so new entries go to the section of
the year, created when the year starts.  Missing headings are
created in `org-supertask-default-file'.  nil files them at the top
level.  The :inbox property of `org-supertask-files' overrides it."
  :type '(choice (const :tag "Top level" nil) string (repeat string)))

(defcustom org-supertask-meetings-heading '("Meetings %Y" "MEETINGS")
  "Heading receiving new meetings that have no project.
Same format as `org-supertask-inbox-heading', in
`org-supertask-meetings-file'.  Headings right below it are meetings,
even without a keyword."
  :type '(choice (const :tag "Top level" nil) string (repeat string)))

(defcustom org-supertask-projects-heading "Tasks %Y"
  "Heading under which new projects are created.
A title or an outline path, as `org-supertask-inbox-heading'; nil
creates projects at the top level of the default file.  When the
cursor is on a project, new projects are created next to it."
  :type '(choice (const :tag "Top level" nil) string (repeat string)))

(defcustom org-supertask-project-list-heading "Project List"
  "Title of the heading that lists the projects, or nil.
When a heading with this title sits next to the projects, as the
\"** Project List\" of a \"* Tasks 2026\" section, org-supertask keeps
its list of links up to date: \"+ [[Project]]\" is added for a new
project and changed or removed when the project is renamed, moved,
deleted or archived.  A projects section created by org-supertask
gets an empty one."
  :type '(choice (const :tag "No project list" nil) string))

(defcustom org-supertask-todo-keywords
  '("TODO(t)" "MEETING(m)" "PROJ(p)" "IDEA(a)" "CHECK(h)" "INPROGRESS(i)"
    "FEATURE(f)" "ONHOLD(o)" "BUG(b)" "|" "DONE(d)" "CANCELED(c)" "FIXED(x)")
  "TODO keywords of the managed files, as in an Org #+TODO line.
Keywords before \"|\" are open states, those after it done states;
the letter in parentheses is the key of the state in Org's fast
selection (t in the dashboard, `org-todo' in Org).

org-supertask applies this sequence to every managed file, whatever
`org-todo-keywords' says, so the dashboard and Org always agree.  A
file with a #+TODO line of its own keeps its keywords.  When you
change the sequence, check the keywords named by
`org-supertask-project-keywords', `org-supertask-meeting-keywords',
`org-supertask-task-keyword', `org-supertask-done-keyword',
`org-supertask-cancel-keyword' and `org-supertask-done-keyword-alist':
the dashboard warns when one of them is missing."
  :type '(repeat string))

(defcustom org-supertask-project-keywords '("PROJ")
  "TODO keywords marking a heading as a project."
  :type '(repeat string))

(defcustom org-supertask-meeting-keywords '("MEETING")
  "TODO keywords marking a heading as a meeting."
  :type '(repeat string))

(defcustom org-supertask-meeting-tag "meeting"
  "Tag marking a heading as a meeting whatever its keyword, or nil."
  :type '(choice (const :tag "None" nil) string))

(defcustom org-supertask-task-keyword "TODO"
  "Keyword of new tasks, and of reopened ones."
  :type 'string)

(defcustom org-supertask-done-keyword "DONE"
  "Keyword used to complete an entry."
  :type 'string)

(defcustom org-supertask-done-keyword-alist '(("BUG" . "FIXED"))
  "Done keyword to use per keyword, e.g. a BUG becomes FIXED.
Reopening uses the reverse mapping: a FIXED entry becomes a BUG."
  :type '(alist :key-type string :value-type string))

(defcustom org-supertask-cancel-keyword "CANCELED"
  "Keyword used to cancel an entry."
  :type 'string)

(defcustom org-supertask-priority-labels
  '((?A . "HIGH") (?B . "MEDIUM") (?C . "LOW"))
  "Label shown for each priority."
  :type '(alist :key-type character :value-type string))

(defcustom org-supertask-repeat-keeps-state t
  "Non-nil means a repeating entry keeps its state when completed.
A repeating MEETING stays a MEETING instead of going back to the
first keyword of the sequence.  A REPEAT_TO_STATE property wins."
  :type 'boolean)

(defcustom org-supertask-clock-in-state nil
  "State given to an entry when clocking in, e.g. \"INPROGRESS\".
Only entries whose state is in `org-supertask-clock-in-from-states'
switch.  nil leaves the state alone."
  :type '(choice (const :tag "Keep the state" nil) string))

(defcustom org-supertask-clock-in-from-states '("TODO" "CHECK" "ONHOLD")
  "States switched to `org-supertask-clock-in-state' on clock in."
  :type '(repeat string))

(defcustom org-supertask-meeting-duration 60
  "Length in minutes given to a new meeting that has no end time.
nil leaves the end time out."
  :type '(choice (const :tag "No default end" nil) natnum))

(defcustom org-supertask-meeting-end-style 'deadline
  "How the end time of a new meeting is written.
`deadline' writes DEADLINE: <2026-12-09 Wed 15:30> SCHEDULED:
<2026-12-09 Wed 14:30>, the end as the deadline.  `range' writes
SCHEDULED: <2026-12-09 Wed 14:30-15:30>."
  :type '(choice (const :tag "End time as DEADLINE" deadline)
                 (const :tag "Time range in SCHEDULED" range)))

(defcustom org-supertask-attendees-style 'body
  "Where the attendees of a new meeting are written.
`body' writes a \"- Attendees: Ana, Rui\" line below the dates,
`property' an ATTENDEES property.  Attendees already written in one
place stay there."
  :type '(choice (const :tag "\"- Attendees:\" line" body)
                 (const :tag "ATTENDEES property" property)))

(defcustom org-supertask-meeting-notes-heading "Notes"
  "Title of the sub-heading holding the notes of a meeting, or nil.
The notes of a new meeting go to a \"**** Notes\" heading below it.
A meeting whose notes are already in its body keeps them there.
nil writes the notes of meetings in their body, as for tasks."
  :type '(choice (const :tag "In the body" nil) string))

(defcustom org-supertask-blank-before-notes 'auto
  "Whether a blank line separates the dates of an entry from its notes.
`auto' follows the file: a blank line when most notes of the file
have one, as in \"DEADLINE: <...>\" then a blank line then the text
\(and a blank line when the file has no notes yet).  t always puts
one, nil never.  It applies to notes written in an entry that had
none; existing notes keep their layout.  The blank lines between
entries always follow the entries around them."
  :type '(choice (const :tag "Follow the file" auto)
                 (const :tag "Always" t)
                 (const :tag "Never" nil)))

(defcustom org-supertask-section-clocktable t
  "Non-nil means a new section of projects gets a clock table.
When org-supertask creates the heading holding the projects, such as
\"* Tasks 2027\" at the start of a year, it adds below it an empty
\"#+BEGIN: clocktable :scope subtree :maxlevel 4\" block, as the
\"* Tasks 2026\" section has (C-c C-c on it fills it in)."
  :type 'boolean)

(defcustom org-supertask-default-view 'projects
  "View shown when the dashboard opens."
  :type '(choice (const projects) (const agenda) (const states)
                 (const priority) (const meetings) (const list) (const done)))

(defcustom org-supertask-show-done nil
  "Non-nil means done entries are shown when the dashboard opens."
  :type 'boolean)

(defcustom org-supertask-auto-save t
  "Non-nil means files are saved after every change."
  :type 'boolean)

(defcustom org-supertask-undo-limit 30
  "Number of changes `org-supertask-undo' can revert."
  :type 'natnum)

(defcustom org-supertask-insert-at-top nil
  "Non-nil means new entries become the first child of their parent."
  :type 'boolean)

(defcustom org-supertask-effort-choices
  '("0:15" "0:30" "0:45" "1:00" "1:30" "2:00" "3:00" "4:00" "6:00" "8:00")
  "Efforts offered by the effort prompt."
  :type '(repeat string))

(defcustom org-supertask-repeat-choices
  '("+1d" "+1w" "+2w" "+1m" "+1y" ".+1d" ".+1w" "++1w" "++1m")
  "Repeaters offered by the repeat prompt."
  :type '(repeat string))

(defcustom org-supertask-preview-lines 12
  "Description lines shown in the NOTES part of the DETAIL pane."
  :type 'natnum)

(defcustom org-supertask-buffer-name "*org-supertask*"
  "Name of the dashboard buffer."
  :type 'string)

(defcustom org-supertask-theme 'muted-slate
  "Color theme of the dashboard.
A name from `org-supertask-themes', or `emacs' to use the faces of
the current Emacs theme.  T cycles the themes."
  :type '(choice (const :tag "Muted Slate" muted-slate)
                 (const :tag "Nord" nord)
                 (const :tag "Dawn (light)" dawn)
                 (const :tag "Matrix" matrix)
                 (const :tag "Current Emacs theme" emacs)
                 (symbol :tag "Other theme of `org-supertask-themes'")))

(defcustom org-supertask-themes
  '((muted-slate
     :bg "#1a1d23" :panel "#1f232b" :border "#2a2f38" :fg "#c8ccd4" :dim "#6b7280"
     :accent "#8aa9c9" :cursor "#3a4150" :selection "#2f3947" :statusbar "#252a33"
     :status-fg "#a8b0bc" :mode-fg "#1a1d23" :mode-bg "#8aa9c9"
     :pri-a "#e07a7a" :pri-b "#d4b06a" :pri-c "#7aa67a" :pri-other "#9a8fc4"
     :project "#7fb3a8" :context "#c89a6e" :due "#d4b06a" :overdue "#e07a7a"
     :today "#e07a7a" :done "#5a6270" :matched "#d4b06a")
    (nord
     :bg "#2e3440" :panel "#3b4252" :border "#434c5e" :fg "#d8dee9" :dim "#6c7686"
     :accent "#88c0d0" :cursor "#434c5e" :selection "#434c5e" :statusbar "#3b4252"
     :status-fg "#d8dee9" :mode-fg "#2e3440" :mode-bg "#88c0d0"
     :pri-a "#bf616a" :pri-b "#ebcb8b" :pri-c "#a3be8c" :pri-other "#b48ead"
     :project "#a3be8c" :context "#d08770" :due "#ebcb8b" :overdue "#bf616a"
     :today "#bf616a" :done "#4c566a" :matched "#ebcb8b")
    (dawn
     :bg "#faf6f0" :panel "#f3ede2" :border "#e0d6c4" :fg "#3d3528" :dim "#8a7e6a"
     :accent "#a35d3a" :cursor "#e8dec8" :selection "#ede0c8" :statusbar "#ede2cc"
     :status-fg "#5a4f3d" :mode-fg "#faf6f0" :mode-bg "#a35d3a"
     :pri-a "#b8483a" :pri-b "#a3722a" :pri-c "#5a7a3a" :pri-other "#7a4a8a"
     :project "#3a7a6a" :context "#a35d3a" :due "#a3722a" :overdue "#b8483a"
     :today "#b8483a" :done "#a89a82" :matched "#a3722a")
    (matrix
     :bg "#0a120a" :panel "#0f1a0f" :border "#1a2a1a" :fg "#7fcc7f" :dim "#3f6a3f"
     :accent "#9fff9f" :cursor "#1a2e1a" :selection "#1f3a1f" :statusbar "#0f1a0f"
     :status-fg "#7fcc7f" :mode-fg "#0a120a" :mode-bg "#9fff9f"
     :pri-a "#ff8c8c" :pri-b "#ffd66e" :pri-c "#9fff9f" :pri-other "#cf9fff"
     :project "#9fff9f" :context "#ffb56e" :due "#ffd66e" :overdue "#ff8c8c"
     :today "#ff8c8c" :done "#3f6a3f" :matched "#ffd66e"))
  "Color themes of the dashboard: (NAME . PALETTE).
PALETTE is a property list of colors: :bg (list), :panel (side panes
and title bar), :border (rules and frames), :fg (text), :dim
\(secondary text), :accent, :cursor (selected line), :selection
\(lines of a multi-selection), :statusbar, :status-fg, :mode-fg and
:mode-bg (mode badge), :pri-a, :pri-b, :pri-c and :pri-other
\(priorities), :project, :context (tags), :due, :overdue, :today,
:done and :matched (matches in the command palette)."
  :type '(alist :key-type symbol :value-type plist))

(defcustom org-supertask-show-sidebar t
  "Non-nil means the FILTERS pane is shown on the left.
It hides itself when the window is too narrow.  [ toggles it."
  :type 'boolean)

(defcustom org-supertask-show-detail t
  "Non-nil means the DETAIL pane is shown on the right.
It hides itself when the window is too narrow.  ] toggles it."
  :type 'boolean)

(defcustom org-supertask-sidebar-width 26
  "Width of the FILTERS pane, in columns."
  :type 'natnum)

(defcustom org-supertask-detail-width 36
  "Width of the DETAIL pane, in columns."
  :type 'natnum)

(defcustom org-supertask-line-numbers t
  "Non-nil means the entries are numbered.  zl toggles it."
  :type 'boolean)

(defcustom org-supertask-density 'compact
  "Spacing of the list.
`compact', or `comfortable' with a blank line between groups."
  :type '(choice (const compact) (const comfortable)))

(defcustom org-supertask-default-sort 'auto
  "Order of the entries inside each group.
`auto' keeps the order of the view (the Org order, or the dates).
S cycles the orders."
  :type '(choice (const auto) (const priority) (const date) (const state) (const title)))

(defcustom org-supertask-priority-style 'letter
  "How priorities are written in the list.
`letter' writes (A) as todo.txt does, `label' writes HIGH, and
`both' writes (A) HIGH.  The DETAIL pane always shows both."
  :type '(choice (const :tag "(A)" letter) (const :tag "HIGH" label)
                 (const :tag "(A) HIGH" both)))

(defcustom org-supertask-use-org-faces nil
  "Non-nil means keywords and priorities keep their Org colors.
The colors come from `org-todo-keyword-faces' and
`org-priority-faces'; nil uses the colors of the theme, see
`org-supertask-keyword-colors'."
  :type 'boolean)

(defcustom org-supertask-keyword-colors
  '(("TODO" . :fg) ("MEETING" . :context) ("PROJ" . :project) ("IDEA" . :pri-other)
    ("CHECK" . :due) ("INPROGRESS" . :accent) ("FEATURE" . :pri-c) ("ONHOLD" . :dim)
    ("BUG" . :pri-a) ("DONE" . :done) ("CANCELED" . :done) ("FIXED" . :done))
  "Color of each keyword in the dashboard.
Each value is a color of the theme, such as :accent or :pri-a (see
`org-supertask-themes'), or a color name such as \"#88c0d0\".
Keywords not listed use :accent, or :done when they are done."
  :type '(alist :key-type string :value-type (choice symbol string)))

(defcustom org-supertask-date-style 'iso
  "How dates are written in the list.
`iso' writes due:2026-12-24@10:00 as todo.txt does, `relative'
writes due:tomorrow@10:00.  The DETAIL pane shows both."
  :type '(choice (const :tag "2026-12-24" iso) (const :tag "tomorrow, fri, dec 24" relative)))

(defcustom org-supertask-scroll-margin 2
  "Lines kept between the selected line and the edges of the list."
  :type 'natnum)


;;;; Faces

(defface org-supertask-header '((t :inherit bold))
  "Title of the forms.")

(defface org-supertask-dim '((t :inherit shadow))
  "Secondary information in forms and prompts.")

(defface org-supertask-tag '((t :inherit org-tag))
  "Tags in forms.")

(defface org-supertask-overdue '((t :inherit org-warning))
  "Missing required fields in forms.")

(defface org-supertask-detail '((t :inherit font-lock-doc-face))
  "Description lines in forms.")

(defface org-supertask-key '((t :inherit help-key-binding))
  "Keys shown in hints and forms.")

(defface org-supertask-field '((t :inherit font-lock-keyword-face))
  "Field labels of forms.")

(defface org-supertask-button '((t :inherit (bold link)))
  "Buttons of forms.")

(defface org-supertask-priority-a '((t :inherit error :weight bold))
  "Priority A, when `org-priority-faces' has no face for it.")

(defface org-supertask-priority-b '((t :inherit warning :weight bold))
  "Priority B, when `org-priority-faces' has no face for it.")

(defface org-supertask-priority-c '((t :inherit success))
  "Priority C, when `org-priority-faces' has no face for it.")


;;;; Data structures

(cl-defstruct (org-supertask-db (:constructor org-supertask-db--create)
                                (:copier nil))
  "The result of a scan of the managed files."
  files items boxes markers keywords done-keywords
  (item-count 0)
  (keys (make-hash-table :test 'equal)))

(cl-defstruct (org-supertask-box (:constructor org-supertask-box--create)
                                 (:copier nil))
  "A heading that contains entries: a project, a section or a file."
  key kind title raw-title marker file level olp item special order
  (count 0) (done 0))

(cl-defstruct (org-supertask-item (:constructor org-supertask-item--create)
                                  (:copier org-supertask--copy-item))
  "An Org heading with a TODO keyword.
CDATE is the CLOSED timestamp parsed once at scan time, CTIME the
same as a number of seconds, for sorting."
  key marker file level todo done priority raw-title title tags local-tags
  type box depth olp scheduled deadline closed cdate ctime sched dead repeat effort
  location attendees clock clocking desc index)

(cl-defstruct (org-supertask-group (:constructor org-supertask-group--create)
                                   (:copier nil))
  "A group of entries shown in the dashboard.
FACE is an Org face for the label, COLOR a palette key used when
FACE is nil or Org faces are off."
  key kind label face color box item items defaults)

(cl-defstruct (org-supertask-row (:constructor org-supertask-row--create)
                                 (:copier nil))
  "A line of the list pane: KIND is `group', `item' or `blank'."
  kind group item key number)


;;;; Internal state

(defvar org-supertask--undo-stack nil
  "Undo entries, newest first: (LABEL (BUFFER TEXT TICK-BEFORE TICK-AFTER)...).")

(defvar org-supertask--timer nil
  "Timer refreshing the clock in the header line.")

(defvar org-supertask--refresh-timer nil
  "Idle timer of a pending dashboard refresh.")

(defvar org-supertask--capf-db nil
  "Database used by the minibuffer completion.")

(defvar org-supertask-add-history nil
  "History of `org-supertask-quick-add'.")

(defvar org-supertask-filter-history nil
  "History of `org-supertask-filter'.")

(defvar-local org-supertask--db nil
  "Database shown by the dashboard.")

(defvar-local org-supertask--view nil
  "Current view of the dashboard.")

(defvar-local org-supertask--filter nil
  "Current filter of the dashboard.")

(defvar-local org-supertask--show-done nil
  "Non-nil when the dashboard shows done entries.")

(defvar-local org-supertask--collapsed nil
  "Keys of the collapsed groups.")

(defvar-local org-supertask--geo nil
  "Layout used by the last drawing, see `org-supertask--geometry'.")

(defvar-local org-supertask--stats nil
  "Counters shown in the title and status bars.")

(defvar-local org-supertask--rows []
  "Lines of the list pane, a vector of `org-supertask-row'.")

(defvar-local org-supertask--groups-cache nil
  "Groups of the last rebuild of the rows.")

(defvar-local org-supertask--metrics nil
  "Column widths of the list: (NUMBER-WIDTH . STATE-WIDTH).")

(defvar-local org-supertask--cursor 0
  "Index in `org-supertask--rows' of the selected line.")

(defvar-local org-supertask--top 0
  "Index of the first row shown in the list pane.")

(defvar-local org-supertask--anchor nil
  "Row where the multi-selection started, or nil.")

(defvar-local org-supertask--overlay nil
  "Screen drawn over the panes, or nil.
\(help SCROLL), (palette QUERY SELECTED MATCHES) or (settings SELECTED).")

(defvar-local org-supertask--filtering nil
  "Non-nil while the live filter prompt is active.")

(defvar-local org-supertask--sidebar-data nil
  "Sections of the FILTERS pane: (TITLE COLOR ENTRIES).")

(defvar-local org-supertask--sort nil
  "Order of the entries inside the groups.")

(defvar-local org-supertask--sidebar-p nil
  "Non-nil when the FILTERS pane is wanted.")

(defvar-local org-supertask--detail-p nil
  "Non-nil when the DETAIL pane is wanted.")

(defvar-local org-supertask--line-numbers nil
  "Non-nil when the entries are numbered.")

(defvar-local org-supertask--density nil
  "Spacing of the list.")

(defvar-local org-supertask--focus 'list
  "Pane with the keyboard focus: `sidebar' (FILTERS), `list' or `detail'.")

(defvar-local org-supertask--side-token nil
  "Filter token of the FILTERS line under the keyboard cursor.
The symbol `clear' stands for the Clear selection line.")

(defvar-local org-supertask--side-top 0
  "First line of the FILTERS pane shown while it has the focus.")

(defvar-local org-supertask--side-row 0
  "Screen line of the FILTERS cursor, for the point.")

(defvar-local org-supertask--detail-scroll 0
  "Lines of the DETAIL pane scrolled away while it has the focus.")

(defvar-local org-supertask--detail-key nil
  "Key of the line whose details are shown; another one resets the scrolling.")

(defvar-local org-supertask--remaps nil
  "Face remapping cookies of the theme in the dashboard.")

(defvar-local org-supertask--remapped-theme nil
  "Theme of the face remappings in place.")

(defvar org-supertask--current-theme nil
  "Theme chosen with T for this session; nil means `org-supertask-theme'.")

(defvar org-supertask--palette nil
  "Palette of the theme being drawn, bound while drawing.")

(defconst org-supertask-version "2.0.0"
  "Version of org-supertask.")

(defconst org-supertask--fallback-width 140
  "Width of the dashboard when it is not shown in a window.")

(defconst org-supertask--min-list-width 50
  "Columns kept for the list when the side panes are shown.")

(defvar-local org-supertask--scan-ticks nil
  "Modification ticks of the files at the last scan.")

(defvar-local org-supertask--scan-clock nil
  "Clock state at the last scan.")

(defvar-local org-supertask--pending-render nil
  "Non-nil when a deferred rendering is scheduled.")

(defconst org-supertask--views '(projects agenda states priority meetings list done)
  "Views of the dashboard, in cycling order.")

(defconst org-supertask--sorts '(auto priority date state title)
  "Orders of the entries inside the groups, in cycling order.")


;;;; Small utilities

(defun org-supertask--path (heading)
  "Return HEADING, a title or a list of titles, as a list."
  (cond ((null heading) nil)
        ((stringp heading) (list heading))
        (t heading)))

(defun org-supertask--norm (s)
  "Normalize S for loose matching."
  (downcase (replace-regexp-in-string "[-_ \t]+" "" (or s ""))))

(defun org-supertask--display-title (raw)
  "Return RAW heading text as displayed (links shown as their description)."
  (string-trim (org-link-display-format (or raw ""))))

(defun org-supertask--key (file olp title)
  "Return a stable key for heading TITLE below OLP in FILE."
  (concat (abbreviate-file-name file) "::"
          (mapconcat #'identity (append olp (list title)) "\x1f")))

(defun org-supertask--norm-hm (s)
  "Return the time of day at the start of S as \"HH:MM\", or nil."
  (when (and s (string-match "\\`[ \t]*\\([0-9]\\{1,2\\}\\):\\([0-9]\\{2\\}\\)" s))
    (format "%02d:%02d" (string-to-number (match-string 1 s))
            (string-to-number (match-string 2 s)))))

(defun org-supertask--hm-minutes (hm)
  "Return the number of minutes of \"HH:MM\" HM."
  (+ (* 60 (string-to-number (substring hm 0 2)))
     (string-to-number (substring hm 3 5))))

(defun org-supertask--add-minutes (hm minutes)
  "Return \"HH:MM\" HM plus MINUTES, capped at the end of the day."
  (let ((m (min (+ (org-supertask--hm-minutes hm) minutes) (+ (* 23 60) 59))))
    (format "%02d:%02d" (/ m 60) (% m 60))))

(defun org-supertask--clean-tag (tag)
  "Return TAG usable as an Org tag."
  (replace-regexp-in-string "[^[:alnum:]_@#%]" "_" (string-trim tag "[:@ \t]+" "[: \t]+")))

(defun org-supertask--keyword-type (keyword)
  "Return the entry type implied by KEYWORD: `project', `meeting' or `task'."
  (cond ((member keyword org-supertask-project-keywords) 'project)
        ((member keyword org-supertask-meeting-keywords) 'meeting)
        (t 'task)))

(defun org-supertask--type-name (type)
  "Return a readable name for entry TYPE."
  (pcase type ('project "project") ('meeting "meeting") (_ "task")))

(defun org-supertask--default-state (type)
  "Return the keyword of a new entry of TYPE."
  (pcase type
    ('project (car org-supertask-project-keywords))
    ('meeting (car org-supertask-meeting-keywords))
    (_ org-supertask-task-keyword)))

(defun org-supertask--done-keyword-for (keyword)
  "Return the done keyword used to complete an entry in state KEYWORD."
  (or (cdr (assoc keyword org-supertask-done-keyword-alist))
      org-supertask-done-keyword))

(defun org-supertask--todo-face (keyword done)
  "Return the face of KEYWORD, a done keyword when DONE is non-nil."
  (or (and keyword
           (org-face-from-face-or-color
            'todo (if done 'org-done 'org-todo)
            (cdr (assoc keyword org-todo-keyword-faces))))
      (if done 'org-done 'org-todo)))

(defun org-supertask--priority-face (priority)
  "Return the face of PRIORITY, a character."
  (if (assq priority org-priority-faces)
      (org-get-priority-face priority)
    (pcase priority
      (?A 'org-supertask-priority-a)
      (?B 'org-supertask-priority-b)
      (?C 'org-supertask-priority-c)
      (_ 'org-priority))))

(defun org-supertask--priority-label (priority)
  "Return the label of PRIORITY, a character."
  (or (cdr (assq priority org-supertask-priority-labels))
      (format "(%c)" priority)))

(defun org-supertask--priority-width ()
  "Return the width of the priority column."
  (apply #'max 4 (mapcar (lambda (c) (string-width (cdr c)))
                         org-supertask-priority-labels)))

(defun org-supertask--priorities ()
  "Return the priority characters, highest first."
  (if (and (characterp org-priority-highest) (characterp org-priority-lowest)
           (<= org-priority-highest org-priority-lowest)
           (>= org-priority-highest ?A))
      (number-sequence org-priority-highest org-priority-lowest)
    (mapcar #'car org-supertask-priority-labels)))

(defun org-supertask--priority-rank (priority)
  "Return a sort rank for PRIORITY (lower is more important)."
  (if priority (- priority ?A) 1000))

(defun org-supertask--one-line (s)
  "Return S trimmed, each sequence of blanks and newlines made one space.
Headings and property values must stay on one line: a pasted newline
would break the heading or the property drawer."
  (and s (string-trim (replace-regexp-in-string "[ \t\n\r\f\v]+" " " s))))

(defun org-supertask--title-key (raw)
  "Return heading text RAW without its statistics cookies, for comparisons.
Org rewrites cookies such as [1/3] or [50%] when a child changes."
  (org-supertask--one-line
   (replace-regexp-in-string "\\[[0-9]*\\(?:%\\|/[0-9]*\\)\\]" "" (or raw ""))))

(defun org-supertask--set-prop (property value)
  "Set PROPERTY of the entry at point to VALUE, or delete it when VALUE is empty."
  (if (org-string-nw-p value)
      (org-entry-put nil property (org-supertask--one-line value))
    (org-entry-delete nil property)))

(defun org-supertask--simple-duration (s)
  "Return the minutes of the duration S, or nil when S has another form.
Accept H:MM, 1h30, 1.5h, 45m and bare numbers, which are minutes as
in Org."
  (let ((s (downcase (string-trim (or s "")))))
    (cond
     ((string-match "\\`\\([0-9]+\\):\\([0-5][0-9]\\)\\'" s)
      (+ (* 60 (string-to-number (match-string 1 s))) (string-to-number (match-string 2 s))))
     ((string-match "\\`\\([0-9]+\\(?:\\.[0-9]+\\)?\\)h\\(?:\\([0-9]+\\)\\(?:m\\|min\\)?\\)?\\'" s)
      (+ (round (* 60 (string-to-number (match-string 1 s))))
         (if (match-string 2 s) (string-to-number (match-string 2 s)) 0)))
     ((string-match "\\`\\([0-9]+\\(?:\\.[0-9]+\\)?\\)\\(?:m\\|min\\|mins\\)?\\'" s)
      (round (string-to-number (match-string 1 s)))))))

(defun org-supertask--parse-duration (s)
  "Return the minutes of the duration S, or nil when S is empty.
S is a form `org-supertask--simple-duration' reads, or any Org
duration such as \"1d 2h\"."
  (cond ((not (org-string-nw-p s)) nil)
        ((org-supertask--simple-duration s))
        ((ignore-errors (org-duration-to-minutes (string-trim s))))
        (t (user-error "Invalid duration \"%s\" (try 0:30, 1h, 45m or 1h30)" s))))

(defun org-supertask--normalize-effort (s)
  "Return effort S as an Org duration, or nil when S is empty.
Org durations such as \"2d\" are kept as written."
  (let ((s (string-trim (or s ""))))
    (cond
     ((string-empty-p s) nil)
     ((org-supertask--simple-duration s)
      (org-duration-from-minutes (org-supertask--simple-duration s) 'h:mm))
     ((ignore-errors (org-duration-to-minutes s)) s)
     (t (user-error "Invalid effort \"%s\" (try 0:30, 1h, 45m or 1h30)" s)))))

(defun org-supertask--normalize-repeat (s)
  "Return repeater S as an Org repeater cookie, or nil when S is empty.
A habit range such as .+1d/3d is kept."
  (let ((s (downcase (string-trim (or s "")))))
    (cond
     ((string-empty-p s) nil)
     ((string-match "\\`\\(\\.\\+\\|\\+\\+\\|\\+\\)?\\([0-9]+\\)\\([hdwmy]\\)\\(/[0-9]+[hdwmy]\\)?\\'" s)
      (concat (or (match-string 1 s) "+") (match-string 2 s) (match-string 3 s)
              (or (match-string 4 s) "")))
     ((member s '("daily" "day")) "+1d")
     ((member s '("weekly" "week")) "+1w")
     ((member s '("monthly" "month")) "+1m")
     ((member s '("yearly" "year")) "+1y")
     (t (user-error "Invalid repeater \"%s\" (try +1d, .+1w or ++1m)" s)))))


;;;; Dates

(defun org-supertask--unit-char (unit)
  "Return the Org letter of timestamp UNIT."
  (pcase unit ('hour "h") ('day "d") ('week "w") ('month "m") ('year "y") (_ "d")))

(defun org-supertask--parse-ts (string)
  "Parse the Org timestamp STRING into a date plist, or return nil.
The plist has the keys :date (YEAR MONTH DAY), :start and :end
\(\"HH:MM\" or nil), :repeat and :warn (cookies or nil)."
  (when-let* ((s (org-string-nw-p string))
              (ts (ignore-errors (org-timestamp-from-string (string-trim s))))
              (y (org-element-property :year-start ts))
              (mo (org-element-property :month-start ts))
              (d (org-element-property :day-start ts)))
    (let* ((h (org-element-property :hour-start ts))
           (mi (org-element-property :minute-start ts))
           (he (org-element-property :hour-end ts))
           (me (org-element-property :minute-end ts))
           (same-day (and (eql y (org-element-property :year-end ts))
                          (eql mo (org-element-property :month-end ts))
                          (eql d (org-element-property :day-end ts))))
           (rtype (org-element-property :repeater-type ts))
           (wtype (org-element-property :warning-type ts)))
      (list :date (list y mo d)
            :start (and h mi (format "%02d:%02d" h mi))
            :end (and h mi he me same-day (or (/= he h) (/= me mi))
                      (format "%02d:%02d" he me))
            ;; Read as written, so a habit range such as .+1d/3d survives.
            :repeat (and rtype
                         (if (string-match "[ \t]\\(\\(?:\\.\\+\\|\\+\\+\\|\\+\\)[0-9]+[hdwmy]\\(?:/[0-9]+[hdwmy]\\)?\\)" s)
                             (match-string 1 s)
                           (concat (pcase rtype ('cumulate "+") ('catch-up "++") (_ ".+"))
                                   (number-to-string
                                    (or (org-element-property :repeater-value ts) 1))
                                   (org-supertask--unit-char
                                    (org-element-property :repeater-unit ts)))))
            :warn (and wtype
                       (concat (if (eq wtype 'first) "--" "-")
                               (number-to-string
                                (or (org-element-property :warning-value ts) 0))
                               (org-supertask--unit-char
                                (org-element-property :warning-unit ts))))))))

(defun org-supertask--date-days (date)
  "Return the absolute day number of DATE, or nil."
  (when date
    (pcase-let ((`(,y ,m ,d) (plist-get date :date)))
      (calendar-absolute-from-gregorian (list m d y)))))

(defun org-supertask--date-time (date)
  "Return DATE as a Lisp time value."
  (pcase-let ((`(,y ,mo ,d) (plist-get date :date))
              (start (plist-get date :start)))
    (encode-time (list 0
                       (if start (string-to-number (substring start 3 5)) 0)
                       (if start (string-to-number (substring start 0 2)) 0)
                       d mo y nil -1 nil))))

(defun org-supertask--date-from-time (time &optional with-time end)
  "Return a date plist for TIME.
WITH-TIME keeps the time of day, END is an end time string."
  (let ((dt (decode-time time)))
    (list :date (list (decoded-time-year dt) (decoded-time-month dt)
                      (decoded-time-day dt))
          :start (and with-time (format "%02d:%02d" (decoded-time-hour dt)
                                        (decoded-time-minute dt)))
          :end (and with-time (org-supertask--norm-hm end)))))

(defun org-supertask--today-date (&optional offset)
  "Return the date plist of today plus OFFSET days."
  (let ((date (calendar-gregorian-from-absolute (+ (org-today) (or offset 0)))))
    (list :date (list (nth 2 date) (nth 0 date) (nth 1 date)))))

(defun org-supertask--date-string (date)
  "Return DATE as a string `org-read-date' understands."
  (pcase-let ((`(,y ,m ,d) (plist-get date :date)))
    (concat (format "%04d-%02d-%02d" y m d)
            (when-let* ((s (plist-get date :start)))
              (concat " " s (when-let* ((e (plist-get date :end))) (concat "-" e)))))))

(defun org-supertask--date-org (date)
  "Return DATE formatted as an active Org timestamp."
  (let ((start (plist-get date :start)))
    (concat "<" (format-time-string (if start "%Y-%m-%d %a %H:%M" "%Y-%m-%d %a")
                                    (org-supertask--date-time date))
            (when (and start (plist-get date :end)) (concat "-" (plist-get date :end)))
            (when-let* ((r (plist-get date :repeat))) (concat " " r))
            (when-let* ((w (plist-get date :warn))) (concat " " w))
            ">")))

(defun org-supertask--with-repeat (date repeat)
  "Return a copy of DATE with the repeater REPEAT."
  (when date (plist-put (copy-sequence date) :repeat repeat)))

(defun org-supertask--relative-date (date)
  "Return a short description of DATE relative to today."
  (let* ((diff (- (org-supertask--date-days date) (org-today)))
         (time (org-supertask--date-time date))
         (start (plist-get date :start))
         (end (plist-get date :end)))
    (concat (cond ((= diff 0) "today")
                  ((= diff 1) "tomorrow")
                  ((= diff -1) "yesterday")
                  ((< 1 diff 7) (format-time-string "%a" time))
                  ((< -7 diff -1) (format "%dd ago" (- diff)))
                  ((= (decoded-time-year (decode-time time))
                      (decoded-time-year (decode-time)))
                   (format-time-string "%b %d" time))
                  (t (format-time-string "%Y-%m-%d" time)))
            (when start (concat " " start (when end (concat "-" end)))))))

(defun org-supertask--read-date (prompt &optional default)
  "Read a date and an optional time with Org's date prompt.
PROMPT is shown, DEFAULT is the current date plist.  Ranges such as
\"fri 14:00-15:00\" or \"10:00+1:30\" give an end time.  The repeater
and warning of DEFAULT are kept."
  (let ((org-time-was-given nil)
        (org-end-time-was-given nil))
    (let* ((start (plist-get default :start))
           (time (org-read-date nil t nil prompt
                                (and default (org-supertask--date-time default))
                                (and start (concat start (when-let* ((e (plist-get default :end)))
                                                           (concat "-" e))))))
           (date (org-supertask--date-from-time time org-time-was-given
                                                org-end-time-was-given)))
      (plist-put (plist-put date :repeat (plist-get default :repeat))
                 :warn (plist-get default :warn)))))

(defun org-supertask--parse-date-string (string)
  "Parse STRING from a todo.txt-like line into a date plist.
Accepts what Org's date prompt accepts, plus today, tomorrow and
yesterday, with the time joined by @, T or _ (fri@10:00)."
  (let* ((s (downcase (string-trim string)))
         (s (replace-regexp-in-string "\\([0-9]\\)t\\([0-9]\\)" "\\1 \\2" s))
         (s (replace-regexp-in-string "[@_]" " " s))
         (s (cond ((string-match "\\`today\\b" s) (replace-match "+0" t t s))
                  ((string-match "\\`\\(?:tomorrow\\|tmr\\)\\b" s) (replace-match "+1d" t t s))
                  ((string-match "\\`yesterday\\b" s) (replace-match "-1d" t t s))
                  (t s))))
    (let ((org-time-was-given nil)
          (org-end-time-was-given nil))
      (let ((time (condition-case nil
                      (org-read-date nil t s)
                    (error (user-error "Cannot read the date \"%s\"" string)))))
        (org-supertask--date-from-time time org-time-was-given org-end-time-was-given)))))


;;;; Files

(defun org-supertask--file-specs ()
  "Return the entries of `org-supertask-files' as (PATTERN . PROPERTIES)."
  (let ((files org-supertask-files))
    (cond ((null files) (list (list (expand-file-name "supertask.org" org-directory))))
          ((eq files 'agenda) (mapcar #'list (org-agenda-files t)))
          ((stringp files) (list (list files)))
          (t (delq nil (mapcar (lambda (entry)
                                 (cond ((stringp entry) (list entry))
                                       ((and (consp entry) (stringp (car entry))) entry)))
                               files))))))

(defun org-supertask--pattern-p (pattern)
  "Return non-nil when there are wildcard characters in PATTERN."
  (string-match-p "[*?[]" pattern))

(defun org-supertask--spec-files (pattern)
  "Return the Org files PATTERN names: a file, a directory or a wildcard."
  (let ((f (expand-file-name pattern)))
    (cond ((file-directory-p f) (directory-files f t "\\`[^.#].*\\.org\\'"))
          ((org-supertask--pattern-p f)
           (cl-remove-if-not (lambda (x) (and (string-match-p "\\.org\\'" x) (file-regular-p x)))
                             (file-expand-wildcards f t)))
          (t (list f)))))

(defun org-supertask--expand-files ()
  "Return the managed Org files, as absolute names."
  (let (files)
    (dolist (spec (org-supertask--file-specs))
      (dolist (f (org-supertask--spec-files (car spec)))
        (push f files)))
    ;; A name with a newline or another control character is never a
    ;; real task file, and it could inject text into generated Org.
    (delete-dups (cl-remove-if (lambda (f) (string-match-p "[[:cntrl:]]" f))
                               (nreverse files)))))

(defun org-supertask--file-props (file)
  "Return the properties given to FILE in `org-supertask-files'."
  (let ((file (expand-file-name file)))
    (cl-loop for spec in (org-supertask--file-specs)
             when (and (cdr spec) (equal (expand-file-name (car spec)) file))
             return (cdr spec))))

(defun org-supertask--file-label (file)
  "Return the name of FILE shown in the dashboard."
  (or (plist-get (org-supertask--file-props file) :name)
      (file-name-nondirectory file)))

(defun org-supertask--role-file (key)
  "Return the file whose entry in `org-supertask-files' has the property KEY."
  (cl-loop for spec in (org-supertask--file-specs)
           when (plist-member (cdr spec) key)
           return (expand-file-name (car spec))))

(defun org-supertask--default-file ()
  "Return the file receiving new projects and inbox tasks."
  (expand-file-name (or org-supertask-default-file
                        (org-supertask--role-file :inbox)
                        (car (org-supertask--expand-files)))))

(defun org-supertask--meetings-file ()
  "Return the file receiving new meetings."
  (expand-file-name (or org-supertask-meetings-file
                        (org-supertask--role-file :meetings)
                        (org-supertask--default-file))))

(defun org-supertask--role (role)
  "Return (FILE . PATH) where new entries of ROLE are filed.
ROLE is `inbox', `meetings' or `projects'.  PATH is an outline path,
nil for the top level of FILE."
  (let ((key (intern (format ":%s" role))))
    (or (cl-loop for spec in (org-supertask--file-specs)
                 when (plist-member (cdr spec) key)
                 return (let ((value (plist-get (cdr spec) key)))
                          (cons (expand-file-name (car spec))
                                (unless (eq value t) (org-supertask--path value)))))
        (pcase role
          ('inbox (cons (org-supertask--default-file)
                        (org-supertask--path org-supertask-inbox-heading)))
          ('meetings (cons (org-supertask--meetings-file)
                           (org-supertask--path org-supertask-meetings-heading)))
          (_ (cons (org-supertask--default-file)
                   (org-supertask--path org-supertask-projects-heading)))))))

(defun org-supertask--expand-title (title &optional time)
  "Return TITLE with %Y replaced by the year of TIME (default: now).
%m is replaced by the month (01 to 12) and %% by a percent sign."
  (replace-regexp-in-string
   "%[Ym%]"
   (lambda (spec)
     (pcase spec
       ("%Y" (format-time-string "%Y" time))
       ("%m" (format-time-string "%m" time))
       (_ "%")))
   title t t))

(defun org-supertask--expand-path (path &optional time)
  "Return the outline PATH with its titles expanded for TIME."
  (mapcar (lambda (title) (org-supertask--expand-title title time)) path))

(defun org-supertask--title-pattern (title)
  "Return a regexp matching TITLE for any year and month."
  (let ((re (regexp-quote title)))
    (setq re (replace-regexp-in-string "%%" "\0" re t t))
    (setq re (replace-regexp-in-string "%Y" "[0-9]\\{4\\}" re t t))
    (setq re (replace-regexp-in-string "%m" "[0-9]\\{2\\}" re t t))
    (concat "\\`" (replace-regexp-in-string "\0" "%" re t t) "\\'")))

(defun org-supertask--path-match-p (path pattern)
  "Return non-nil when the outline PATH matches the role path PATTERN.
%Y in PATTERN matches any year: the meetings of the past years stay
meetings once a new year starts."
  (and pattern
       (= (length path) (length pattern))
       (let ((case-fold-search nil))
         (cl-every (lambda (title pat) (string-match-p (org-supertask--title-pattern pat) title))
                   path pattern))))

(defun org-supertask--target-path (role)
  "Return (FILE . PATH) where new entries of ROLE go now, %Y filled in."
  (let ((target (org-supertask--role role)))
    (cons (car target) (org-supertask--expand-path (cdr target)))))

(defun org-supertask--keyword-spec ()
  "Return `org-supertask-todo-keywords' as a value of `org-todo-keywords'."
  (and org-supertask-todo-keywords
       (list (cons 'sequence (copy-sequence org-supertask-todo-keywords)))))

(defun org-supertask--keyword-names ()
  "Return the keywords of `org-supertask-todo-keywords', without keys."
  (mapcar (lambda (k) (replace-regexp-in-string "(.*)\\'" "" k))
          (remove "|" org-supertask-todo-keywords)))

(defun org-supertask--template (_file)
  "Return the first lines of a new managed file.
That is a #+TODO line when Org's global keywords differ from
`org-supertask-todo-keywords', so that the file keeps its keywords
outside the dashboard; nothing otherwise, as in the example files.
The sections are added afterwards, see `org-supertask--init-file-sections'."
  (if (equal (default-value 'org-todo-keywords) (org-supertask--keyword-spec))
      ""
    (format "#+TODO: %s\n" (mapconcat #'identity org-supertask-todo-keywords " "))))

(defvar-local org-supertask--keywords-applied 'unset
  "The keyword sequence last applied to this buffer.")

(defun org-supertask--own-todo-line-p ()
  "Return non-nil when there is a #+TODO line in the current buffer."
  (org-with-wide-buffer
   (goto-char (point-min))
   (let ((case-fold-search t))
     (re-search-forward "^[ \t]*#\\+\\(?:TYP_\\|SEQ_\\)?TODO:" nil t))))

(defun org-supertask--apply-keywords ()
  "Make the current Org buffer use `org-supertask-todo-keywords'.
Org computes the keywords of a buffer from its #+TODO lines or from
the global `org-todo-keywords'; a buffer without such a line gets the
sequence of org-supertask instead.  The global value is left alone."
  (let ((spec (org-supertask--keyword-spec)))
    (unless (equal org-supertask--keywords-applied spec)
      (setq org-supertask--keywords-applied spec)
      (when (and spec
                 (not (equal (default-value 'org-todo-keywords) spec))
                 (not (org-supertask--own-todo-line-p)))
        ;; `org-set-regexps-and-options' reads the default value.
        (kill-local-variable 'org-todo-keywords)
        (let ((org-todo-keywords spec))
          (org-set-regexps-and-options))
        (when (fboundp 'org-element-cache-reset) (org-element-cache-reset))
        (when (bound-and-true-p font-lock-mode)
          (ignore-errors (org-set-font-lock-defaults) (font-lock-refresh-defaults)))))))

(defvar org-supertask--keywords-checked 'unset
  "The keyword sequence whose options were last checked.")

(defun org-supertask--org-mode-hook ()
  "Give a managed file opened in Org the keywords of org-supertask.
Nothing is done when `org-todo-keywords' already holds them."
  (when (and buffer-file-name
             (org-supertask--keyword-spec)
             (not (equal (default-value 'org-todo-keywords) (org-supertask--keyword-spec)))
             (member (expand-file-name buffer-file-name) (org-supertask--expand-files)))
    (org-supertask--apply-keywords)))

(add-hook 'org-mode-hook #'org-supertask--org-mode-hook)

(defun org-supertask--check-keywords ()
  "Warn once when an option names a keyword missing from the sequence."
  (unless (equal org-supertask--keywords-checked org-supertask-todo-keywords)
    (setq org-supertask--keywords-checked org-supertask-todo-keywords)
    (let* ((known (org-supertask--keyword-names))
           (named (append org-supertask-project-keywords org-supertask-meeting-keywords
                          (list org-supertask-task-keyword org-supertask-done-keyword
                                org-supertask-cancel-keyword)
                          (mapcar #'car org-supertask-done-keyword-alist)
                          (mapcar #'cdr org-supertask-done-keyword-alist)))
           (missing (delete-dups (cl-remove-if (lambda (k) (or (null k) (member k known))) named))))
      (when (and known missing)
        (display-warning
         'org-supertask
         (format "%s %s used by org-supertask options but missing from \
`org-supertask-todo-keywords'"
                 (string-join missing ", ") (if (cdr missing) "are" "is")))))))

(defun org-supertask--default-supertask-file-p (file)
  "Return non-nil when FILE is the supertask.org used without configuration."
  (and (null org-supertask-files)
       (equal (expand-file-name file) (expand-file-name "supertask.org" org-directory))))

(defun org-supertask--file-available-p (file)
  "Return non-nil when FILE can be read.
It exists, is visited, or is the default supertask.org, which is
created on first use."
  (or (find-buffer-visiting file)
      (file-exists-p file)
      (org-supertask--default-supertask-file-p file)))

(defun org-supertask--available-files ()
  "Return the managed files that can be read.
See `org-supertask--file-available-p'."
  (cl-remove-if-not #'org-supertask--file-available-p (org-supertask--expand-files)))

(defvar org-supertask--warned-missing nil
  "Missing managed files already reported in this session.")

(defun org-supertask--warn-missing-files ()
  "Report once each managed file that does not exist."
  (dolist (file (cl-remove-if #'org-supertask--file-available-p (org-supertask--expand-files)))
    (unless (member file org-supertask--warned-missing)
      (push file org-supertask--warned-missing)
      (display-warning 'org-supertask
                       (format "%s does not exist; check `org-supertask-files' \
(it is created only when an entry is filed there, after confirmation)"
                               (abbreviate-file-name file))))))

(defun org-supertask--file-buffer (file &optional create)
  "Return a live Org buffer visiting FILE, using the keywords of org-supertask.
A missing FILE is created from `org-supertask--template' when CREATE
is t, after confirmation when CREATE is `ask', and when it is the
default supertask.org; otherwise signal a `user-error'.  Scans never
create files, so that a mistyped name cannot add one."
  (let* ((file (expand-file-name file))
         (created nil)
         (buf (or (find-buffer-visiting file)
                  (progn
                    (unless (file-exists-p file)
                      (unless (or (eq create t)
                                  (org-supertask--default-supertask-file-p file)
                                  (and (eq create 'ask)
                                       (y-or-n-p (format "%s does not exist; create it? "
                                                         (abbreviate-file-name file)))))
                        (user-error "%s does not exist (check `org-supertask-files')"
                                    (abbreviate-file-name file)))
                      (make-directory (file-name-directory file) t)
                      (let ((text (org-supertask--template file)))
                        (with-temp-file file (insert text)))
                      (setq created t)
                      (message "org-supertask: created %s" (abbreviate-file-name file)))
                    (find-file-noselect file)))))
    (with-current-buffer buf
      (unless (derived-mode-p 'org-mode) (org-mode))
      (org-supertask--apply-keywords))
    (when created
      ;; The sections of the roles of the file, as in the example files.
      (org-supertask--init-file-sections file)
      (with-current-buffer buf
        (when (and org-supertask-auto-save (buffer-modified-p))
          (let ((save-silently t) (inhibit-message t)) (save-buffer)))))
    buf))

(defun org-supertask--buffers ()
  "Return the buffers of the managed files that can be read."
  (mapcar #'org-supertask--file-buffer (org-supertask--available-files)))

(defun org-supertask--keyword-buffer ()
  "Return the buffer of a managed file, for its TODO keywords.
That is the default file when it can be read, else the first one."
  (let ((default (org-supertask--default-file)))
    (org-supertask--file-buffer
     (if (org-supertask--file-available-p default)
         default
       (or (car (org-supertask--available-files)) default))
     'ask)))

(defun org-supertask--live-buffers ()
  "Return the live buffers visiting managed files."
  (delq nil (mapcar #'find-buffer-visiting (org-supertask--expand-files))))

(defun org-supertask--save-buffers (buffers)
  "Save the modified BUFFERS that visit files.
Do nothing unless `org-supertask-auto-save' is on."
  (when org-supertask-auto-save
    (dolist (buf (delete-dups (copy-sequence buffers)))
      (when (and (buffer-live-p buf) (buffer-modified-p buf) (buffer-file-name buf))
        (with-current-buffer buf
          (let ((save-silently t)
                (inhibit-message t))
            (save-buffer)))))))

(defun org-supertask--save ()
  "Save the modified managed buffers when `org-supertask-auto-save' is on."
  (org-supertask--save-buffers (org-supertask--live-buffers)))


;;;; Scanning

(defun org-supertask--free-db (db)
  "Release the markers of DB."
  (when db
    (dolist (m (org-supertask-db-markers db)) (set-marker m nil))
    (setf (org-supertask-db-markers db) nil)))

(defun org-supertask--db-marker (db pos)
  "Return a marker at POS in the current buffer, owned by DB."
  (let ((m (copy-marker pos t)))
    (push m (org-supertask-db-markers db))
    m))

(defun org-supertask--scan (&optional files)
  "Scan FILES (default: the managed files that exist) and return a database."
  (let ((db (org-supertask-db--create :files (or files (org-supertask--available-files))))
        (index 0))
    (dolist (file (org-supertask-db-files db))
      (org-supertask--scan-buffer (org-supertask--file-buffer file) db index)
      (cl-incf index))
    (setf (org-supertask-db-items db) (nreverse (org-supertask-db-items db))
          (org-supertask-db-keywords db) (delete-dups (org-supertask-db-keywords db))
          (org-supertask-db-done-keywords db) (delete-dups (org-supertask-db-done-keywords db)))
    db))

(defun org-supertask--unique-key (db space key)
  "Return KEY made unique in the SPACE of keys of DB.
Headings with the same title under the same parents get #2, #3..."
  (let* ((id (cons space key))
         (n (1+ (gethash id (org-supertask-db-keys db) 0))))
    (puthash id n (org-supertask-db-keys db))
    (if (= n 1) key (format "%s\x1f#%d" key n))))

(defun org-supertask--make-box (db kind node file file-index &optional item special)
  "Create a box of KIND for the heading NODE of FILE, register it in DB."
  (let ((box (org-supertask-box--create
              :kind kind
              :key (cond ((eq kind 'file) (concat (abbreviate-file-name file) "::"))
                         (item (org-supertask-item-key item))
                         (t (org-supertask--unique-key
                             db 'box (org-supertask--key file (plist-get node :olp)
                                                         (plist-get node :raw)))))
              :title (if (eq kind 'file)
                         (org-supertask--file-label file)
                       (org-supertask--display-title (plist-get node :raw)))
              :raw-title (plist-get node :raw)
              :marker (and node (org-supertask--db-marker db (plist-get node :pos)))
              :file file
              :level (if node (plist-get node :level) 0)
              :olp (plist-get node :olp)
              :item item
              :special special
              :order (list file-index (if node (plist-get node :pos) 0)))))
    (push box (org-supertask-db-boxes db))
    box))

(defun org-supertask--scan-buffer (buffer db file-index)
  "Add the entries of BUFFER to DB; FILE-INDEX orders the files."
  (with-current-buffer buffer
    (org-with-wide-buffer
     (ignore-errors (org-clock-sum))
     (let* ((case-fold-search nil)
            (file (expand-file-name (buffer-file-name)))
            (done-kws org-done-keywords)
            (clock-pos (and (org-clocking-p)
                            (eq (marker-buffer org-clock-hd-marker) buffer)
                            (marker-position org-clock-hd-marker)))
            (inbox (let ((target (org-supertask--role 'inbox)))
                     (and (equal file (car target)) (cdr target))))
            (meetings (let ((target (org-supertask--role 'meetings)))
                        (and (equal file (car target)) (cdr target))))
            (meeting-tag (and org-supertask-meeting-tag
                              (concat ":" (regexp-quote org-supertask-meeting-tag) ":")))
            (file-box nil)
            (stack nil))
       (setf (org-supertask-db-keywords db)
             (append (org-supertask-db-keywords db) org-todo-keywords-1)
             (org-supertask-db-done-keywords db)
             (append (org-supertask-db-done-keywords db) done-kws))
       (goto-char (point-min))
       (while (re-search-forward org-outline-regexp-bol nil t)
         (goto-char (match-beginning 0))
         (let* ((beg (point))
                (comp (org-heading-components))
                (level (nth 0 comp))
                (todo (nth 2 comp))
                (raw (or (nth 4 comp) "")))
           (while (and stack (>= (plist-get (car stack) :level) level))
             (pop stack))
           (let* ((parent (car stack))
                  ;; A heading is an entry with a keyword, a meeting tag,
                  ;; or right below the meetings section ("*** Maestro
                  ;; Meeting" under "** MEETINGS"), even without keyword.
                  (entry (or todo
                             (and meeting-tag (nth 5 comp)
                                  (string-match-p meeting-tag (nth 5 comp)))
                             (and parent
                                  (eq (and (plist-get parent :box)
                                           (org-supertask-box-special (plist-get parent :box)))
                                      'meetings)
                                  (not (plist-get parent :entry))))))
           (let ((node (list :level level :todo todo :entry entry :raw raw :pos beg
                             :olp (nreverse (mapcar (lambda (n) (plist-get n :raw)) stack))
                             :box nil :project nil)))
             (if (not entry)
                 (let ((path (append (plist-get node :olp) (list raw))))
                   ;; %Y in a role path matches every year.
                   (cond ((org-supertask--path-match-p path inbox)
                          (plist-put node :box (org-supertask--make-box
                                                db 'section node file file-index nil 'inbox)))
                         ((org-supertask--path-match-p path meetings)
                          (plist-put node :box (org-supertask--make-box
                                                db 'section node file file-index nil 'meetings)))))
               (let* ((container (or (cl-find-if (lambda (n) (plist-get n :project)) stack)
                                     (cl-find-if (lambda (n) (null (plist-get n :entry))) stack)))
                      (box (if container
                               (or (plist-get container :box)
                                   (plist-get (plist-put container :box
                                                         (org-supertask--make-box
                                                          db 'section container file file-index))
                                              :box))
                             (or file-box
                                 (setq file-box (org-supertask--make-box
                                                 db 'file nil file file-index)))))
                      (floor (if container (plist-get container :level) 0))
                      (depth (cl-count-if (lambda (n) (and (plist-get n :entry)
                                                           (not (plist-get n :project))
                                                           (> (plist-get n :level) floor)))
                                          stack))
                      (item (org-supertask--make-item db comp raw node box depth
                                                      done-kws clock-pos file)))
                 (if (eq (org-supertask-item-type item) 'project)
                     (plist-put (plist-put node :project t) :box
                                (org-supertask--make-box db 'project node file file-index item))
                   (cl-incf (org-supertask-box-count box))
                   (when (org-supertask-item-done item)
                     (cl-incf (org-supertask-box-done box))))))
             (push node stack)))
           (goto-char beg)
           (end-of-line)))))))

(defun org-supertask--make-item (db comp raw node box depth done-kws clock-pos file)
  "Create the item of the heading at point and register it in DB.
COMP are the heading components, RAW its title, NODE its scan node,
BOX its container, DEPTH its nesting below the container, DONE-KWS
the done keywords, CLOCK-POS the running clock heading and FILE the
file name."
  (let* ((beg (plist-get node :pos))
         (todo (nth 2 comp))
         (done (and (member todo done-kws) t))
         (local-tags (org-get-tags nil t))
         (sched (org-entry-get nil "SCHEDULED"))
         (dead (org-entry-get nil "DEADLINE"))
         (sp (org-supertask--parse-ts sched))
         (dp (org-supertask--parse-ts dead))
         (closed (org-entry-get nil "CLOSED"))
         (cdate (org-supertask--parse-ts closed))
         (type (cond ((member todo org-supertask-project-keywords) 'project)
                     ((or (member todo org-supertask-meeting-keywords)
                          (and org-supertask-meeting-tag
                               (member org-supertask-meeting-tag local-tags))
                          ;; In the meetings section: done meetings, and
                          ;; meetings written without a keyword.
                          (and (or done (null todo))
                               (eq (org-supertask-box-special box) 'meetings)))
                      'meeting)
                     (t 'task)))
         (item (org-supertask-item--create
                :key (org-supertask--unique-key db 'item
                                                (org-supertask--key file (plist-get node :olp) raw))
                :marker (org-supertask--db-marker db beg)
                :file file
                :level (nth 0 comp)
                :todo todo
                :done done
                :priority (nth 3 comp)
                :raw-title raw
                :title (org-supertask--display-title raw)
                :tags (org-get-tags)
                :local-tags local-tags
                :type type
                :box box
                :depth depth
                :olp (plist-get node :olp)
                :scheduled sched
                :deadline dead
                :closed closed
                :cdate cdate
                :ctime (and cdate (float-time (org-supertask--date-time cdate)))
                :sched sp
                :dead dp
                :repeat (or (plist-get sp :repeat) (plist-get dp :repeat))
                :effort (org-entry-get nil org-effort-property)
                :location (org-entry-get nil "LOCATION")
                :attendees (org-supertask--get-attendees)
                :clock (or (get-text-property beg :org-clock-minutes) 0)
                :clocking (eql beg clock-pos)
                :desc (org-supertask--has-notes-p (eq type 'meeting))
                :index (cl-incf (org-supertask-db-item-count db)))))
    (push item (org-supertask-db-items db))
    item))

(defun org-supertask--sorted-boxes (db)
  "Return the boxes of DB in file order."
  (sort (copy-sequence (org-supertask-db-boxes db))
        (lambda (a b)
          (let ((oa (org-supertask-box-order a))
                (ob (org-supertask-box-order b)))
            (or (< (car oa) (car ob))
                (and (= (car oa) (car ob)) (< (cadr oa) (cadr ob))))))))

(defun org-supertask--find-item (db item)
  "Return the item of DB at the same place as ITEM."
  (let ((m (org-supertask-item-marker item)))
    (and (markerp m) (marker-buffer m)
         (cl-find-if (lambda (it)
                       (let ((im (org-supertask-item-marker it)))
                         (and (eq (marker-buffer im) (marker-buffer m)) (= im m))))
                     (org-supertask-db-items db)))))

(defun org-supertask--key-for-marker (db marker)
  "Return the key of the item of DB at MARKER."
  (cl-loop for item in (org-supertask-db-items db)
           for m = (org-supertask-item-marker item)
           when (and (eq (marker-buffer m) (marker-buffer marker)) (= m marker))
           return (org-supertask-item-key item)))

(defun org-supertask--all-tags (db)
  "Return every tag used in the files of DB."
  (let (tags)
    (dolist (file (org-supertask-db-files db))
      (with-current-buffer (org-supertask--file-buffer file)
        (dolist (tag (org-get-buffer-tags))
          (push (car tag) tags))))
    (dolist (tag (append org-tag-alist org-tag-persistent-alist))
      (when (stringp (car-safe tag)) (push (car tag) tags)))
    (sort (delete-dups tags) #'string<)))

(defun org-supertask--project-tokens (db)
  "Return the +project names of DB usable in todo.txt lines."
  (delete-dups
   (cl-loop for box in (org-supertask--sorted-boxes db)
            unless (eq (org-supertask-box-kind box) 'file)
            collect (replace-regexp-in-string "[ \t]+" "-" (org-supertask-box-title box)))))

(defun org-supertask--project-ref (item)
  "Return the +Project reference of ITEM, or nil."
  (let ((box (org-supertask-item-box item)))
    (unless (eq (org-supertask-box-kind box) 'file)
      (concat "+" (replace-regexp-in-string "[ \t]+" "-" (org-supertask-box-title box))))))

(defun org-supertask--group-label (item)
  "Return the name of the project or section of ITEM."
  (let ((box (org-supertask-item-box item)))
    (if (eq (org-supertask-box-kind box) 'file) "" (org-supertask-box-title box))))


;;;; Entries in Org buffers

(defun org-supertask--item-marker-checked (item)
  "Return the marker of ITEM after checking it still points at its heading."
  (let ((m (org-supertask-item-marker item)))
    (unless (and (markerp m) (buffer-live-p (marker-buffer m)))
      (user-error "This entry is gone, press gr to refresh"))
    (with-current-buffer (marker-buffer m)
      (org-with-wide-buffer
       (goto-char m)
       (unless (org-supertask--heading-is-p (org-supertask-item-raw-title item))
         (user-error "The Org file changed, press gr to refresh"))))
    m))

(defun org-supertask--heading-is-p (raw)
  "Return non-nil when point is on a heading whose text is RAW.
Statistics cookies are ignored: Org updates them on its own."
  (and (org-at-heading-p)
       (equal (org-supertask--title-key (nth 4 (org-heading-components)))
              (org-supertask--title-key raw))))

(defmacro org-supertask--with-item (item &rest body)
  "Run BODY with point on the heading of ITEM, in its buffer.
The buffer uses the keywords of `org-supertask-todo-keywords', even
when it was reverted since the last scan."
  (declare (indent 1) (debug t))
  `(org-with-point-at (org-supertask--item-marker-checked ,item)
     (org-supertask--apply-keywords)
     (org-back-to-heading t)
     ,@body))

(defconst org-supertask--attendees-re
  "^[ \t]*-[ \t]+Attendees:[ \t]*\\(.*?\\)[ \t]*$"
  "Regexp of the \"- Attendees: Ana, Rui\" line of a meeting.")

(defun org-supertask--ensure-final-newline ()
  "Add a newline at the end of the buffer when it lacks one."
  (org-with-wide-buffer
   (goto-char (point-max))
   (unless (or (bobp) (bolp)) (insert "\n"))))

(defun org-supertask--blank-line-p ()
  "Return non-nil when the current line is empty or blank."
  (looking-at-p "[ \t]*$"))

(defun org-supertask--back-over-blank-lines (pos bound)
  "Return the start of the line after the last non-blank line before POS.
POS and BOUND are line starts; the result is not before BOUND."
  (save-excursion
    (goto-char pos)
    (while (and (> (point) bound)
                (save-excursion (forward-line -1) (org-supertask--blank-line-p)))
      (forward-line -1))
    (point)))

(defun org-supertask--body-parts ()
  "Return (META-END BODY-START CONTENT-END NEXT) of the heading at point.
META-END ends the lines of metadata: planning, drawers, and a
\"- Attendees:\" line right after them.  BODY-START is the first
non-blank line after them, CONTENT-END the start of the line after
the last non-blank line of the body, NEXT the next heading or the
end of the buffer.  Without body, BODY-START and CONTENT-END are
NEXT.  The lines between META-END and BODY-START, and between
CONTENT-END and NEXT, are blank: the layout of the file."
  (save-excursion
    (org-back-to-heading t)
    (let* ((after-heading (save-excursion (forward-line 1) (point)))
           (next (save-excursion (outline-next-heading) (point)))
           (body-start (save-excursion (org-end-of-meta-data t)
                                       (min (if (bolp) (point) (line-beginning-position 2)) next)))
           (case-fold-search t))
      (save-excursion
        (goto-char body-start)
        (when (and (< body-start next) (looking-at org-supertask--attendees-re))
          (forward-line 1)
          (while (and (< (point) next) (org-supertask--blank-line-p))
            (forward-line 1))
          (setq body-start (min (point) next))))
      (let ((meta-end (org-supertask--back-over-blank-lines body-start after-heading)))
        (list meta-end body-start
              (if (< body-start next)
                  (org-supertask--back-over-blank-lines next body-start)
                body-start)
              next)))))

(defun org-supertask--safe-body (text)
  "Return TEXT with its heading-like lines turned into list items.
A line such as \"* item\" would become a heading and take every
following entry under it; indented, it is a plain list item."
  (replace-regexp-in-string "^\\(\\*+[ \t]\\)" " \\1" text t))

(defun org-supertask--blank-before-notes-p ()
  "Return non-nil when notes should follow a blank line in this buffer.
See `org-supertask-blank-before-notes'."
  (pcase org-supertask-blank-before-notes
    ('auto (let ((style (plist-get (org-supertask--file-style) :blank-notes)))
             (if (eq style 'unknown) t style)))
    (value value)))

(defun org-supertask--get-body ()
  "Return the body text of the heading at point, without its metadata."
  (pcase-let ((`(,_ ,beg ,end ,_) (org-supertask--body-parts)))
    (string-trim (buffer-substring-no-properties beg end) "\n+" "[ \t\n]+")))

(defun org-supertask--set-body (text)
  "Make TEXT the body of the heading at point.
The blank lines around the body are kept: those before the next
heading, and those after the metadata, as the other entries of the
file have them when the body is new."
  (let ((text (org-supertask--safe-body (string-trim (or text "") "\n+" "[ \t\n]+"))))
    (save-excursion
      (org-supertask--ensure-final-newline)
      (pcase-let ((`(,meta-end ,body-start ,content-end ,next) (org-supertask--body-parts)))
        (cond
         ((= body-start next)
          (unless (string-empty-p text)
            (let ((blank (org-supertask--blank-before-notes-p)))
              (goto-char meta-end)
              (insert (if blank "\n" "") text "\n"))))
         ((string-empty-p text)
          (delete-region meta-end content-end))
         (t
          (goto-char body-start)
          (delete-region body-start content-end)
          (insert text "\n")))))))

(defun org-supertask--notes-heading-pos ()
  "Return the start of the notes sub-heading of the entry at point, or nil.
It is a child without keyword titled `org-supertask-meeting-notes-heading'."
  (when org-supertask-meeting-notes-heading
    (save-excursion
      (org-back-to-heading t)
      (let (found)
        (when (org-goto-first-child)
          (while (progn
                   (when (and (null (org-get-todo-state))
                              (string-equal-ignore-case (org-get-heading t t t t)
                                                        org-supertask-meeting-notes-heading))
                     (setq found (point)))
                   (and (not found) (org-get-next-sibling)))))
        found))))

(defun org-supertask--get-notes (&optional meeting)
  "Return the notes of the entry at point.
For a MEETING, they are the body of its notes sub-heading when it has
one, as \"**** Notes\" below \"*** Maestro Meeting\"."
  (save-excursion
    (org-back-to-heading t)
    (when-let* ((pos (and meeting (org-supertask--notes-heading-pos))))
      (goto-char pos))
    (org-supertask--get-body)))

(defun org-supertask--set-notes (text &optional meeting)
  "Make TEXT the notes of the entry at point.
For a MEETING, notes go to its notes sub-heading: the existing one,
or a new one when the meeting has no notes yet (see
`org-supertask-meeting-notes-heading').  Notes already written in the
body of a meeting stay there."
  (save-excursion
    (org-back-to-heading t)
    (org-supertask--ensure-final-newline)
    (let ((pos (and meeting (org-supertask--notes-heading-pos))))
      (cond
       (pos (goto-char pos) (org-supertask--set-body text))
       ((or (not meeting) (null org-supertask-meeting-notes-heading)
            (org-string-nw-p (org-supertask--get-body)))
        (org-supertask--set-body text))
       ((org-string-nw-p text)
        (let ((marker (org-supertask--insert-heading (point-marker)
                                                     org-supertask-meeting-notes-heading nil t)))
          (org-with-point-at marker (org-supertask--set-body text))
          (set-marker marker nil)))))))

(defun org-supertask--has-notes-p (&optional meeting)
  "Return non-nil when the entry at point has notes.
MEETING is as for `org-supertask--get-notes'."
  (save-excursion
    (org-back-to-heading t)
    (when-let* ((pos (and meeting (org-supertask--notes-heading-pos))))
      (goto-char pos))
    (pcase-let ((`(,_ ,beg ,end ,_) (org-supertask--body-parts)))
      (< beg end))))

(defun org-supertask--notes-region (&optional meeting)
  "Return (BEG . END) of the notes of the entry at point.
MEETING is as for `org-supertask--get-notes'."
  (save-excursion
    (org-back-to-heading t)
    (when-let* ((pos (and meeting (org-supertask--notes-heading-pos))))
      (goto-char pos))
    (pcase-let ((`(,_ ,beg ,end ,_) (org-supertask--body-parts)))
      (cons beg end))))

(defun org-supertask--attendees-line ()
  "Return (BEG END VALUE-BEG VALUE-END) of the \"- Attendees:\" line, or nil."
  (save-excursion
    (org-back-to-heading t)
    (let ((next (save-excursion (outline-next-heading) (point)))
          (case-fold-search t))
      (org-end-of-meta-data t)
      (unless (bolp) (forward-line 1))
      (when (and (< (point) next) (looking-at org-supertask--attendees-re))
        (list (match-beginning 0) (min next (line-beginning-position 2))
              (match-beginning 1) (match-end 1))))))

(defun org-supertask--get-attendees ()
  "Return the attendees of the entry at point.
They are its ATTENDEES property, or its \"- Attendees:\" line."
  (or (org-entry-get nil "ATTENDEES")
      (when-let* ((line (org-supertask--attendees-line)))
        (org-string-nw-p (buffer-substring-no-properties (nth 2 line) (nth 3 line))))))

(defun org-supertask--set-attendees (value)
  "Make VALUE the attendees of the entry at point; empty to remove them.
They stay where they are written: the ATTENDEES property or the
\"- Attendees:\" line.  New ones follow `org-supertask-attendees-style'."
  (let ((value (org-string-nw-p (org-supertask--one-line value))))
    (save-excursion
      (org-back-to-heading t)
      (org-supertask--ensure-final-newline)
      (let ((line (org-supertask--attendees-line)))
        (cond
         ((org-entry-get nil "ATTENDEES") (org-supertask--set-prop "ATTENDEES" value))
         (line (if value
                   (progn (goto-char (nth 2 line))
                          (delete-region (nth 2 line) (nth 3 line))
                          (insert value))
                 (delete-region (nth 0 line) (nth 1 line))))
         ((null value))
         ((eq org-supertask-attendees-style 'property) (org-supertask--set-prop "ATTENDEES" value))
         (t (pcase-let ((`(,meta-end ,body-start ,_ ,next) (org-supertask--body-parts)))
              (let ((tight (and (< body-start next) (= body-start meta-end))))
                (goto-char meta-end)
                (insert "- Attendees: " value "\n" (if tight "\n" ""))))))))))

(defun org-supertask--set-date (what date)
  "Set WHAT (`scheduled' or `deadline') of the entry at point to DATE.
DATE is a date plist; nil removes the date."
  (save-excursion
    (org-back-to-heading t)
    (cond
     ((null date)
      (org-add-planning-info nil nil what))
     ;; An existing date is replaced in place: the rest of the planning
     ;; line, including the other date, stays exactly as it was.
     ((save-excursion
        (forward-line 1)
        (and (looking-at-p org-planning-line-re)
             (re-search-forward (if (eq what 'scheduled)
                                    org-scheduled-time-regexp
                                  org-deadline-time-regexp)
                                (line-end-position) t)
             (progn (replace-match (substring (org-supertask--date-org date) 1 -1) t t nil 1)
                    t))))
     (t
      (org-add-planning-info what (org-supertask--date-string date))
      (let ((cookies (string-join (delq nil (list (plist-get date :repeat)
                                                  (plist-get date :warn)))
                                  " ")))
        (unless (string-empty-p cookies)
          (org-back-to-heading t)
          (forward-line 1)
          (when (re-search-forward (if (eq what 'scheduled)
                                       org-scheduled-time-regexp
                                     org-deadline-time-regexp)
                                   (line-end-position) t)
            (goto-char (1- (match-end 0)))
            (insert " " cookies))))))))

(defun org-supertask--set-priority-here (priority)
  "Set the priority of the entry at point to PRIORITY, or remove it."
  (let ((current (nth 3 (org-heading-components))))
    (cond ((memq priority '(nil none))
           (when current (org-priority 'remove)))
          ((not (eql priority current))
           (org-priority priority)))))

(defconst org-supertask-reopen-property "REOPEN_STATE"
  "Property keeping the state of an entry closed with org-supertask.
It is written only when reopening could not guess that state, e.g.
for a PROJ, a FEATURE or an IDEA marked DONE.  The value \"none\"
means the entry had no keyword, such as a heading tagged :meeting:.")

(defun org-supertask--guess-reopen-state (done-keyword tags box)
  "Return the state guessed for reopening an entry closed as DONE-KEYWORD.
TAGS are its local tags and BOX its container."
  (or (car (rassoc done-keyword org-supertask-done-keyword-alist))
      (if (or (and org-supertask-meeting-tag (member org-supertask-meeting-tag tags))
              (and box (eq (org-supertask-box-special box) 'meetings)))
          (car org-supertask-meeting-keywords)
        org-supertask-task-keyword)))

(defun org-supertask--note-reopen-state (before item)
  "Remember the state of the entry at point, ITEM, for a later reopening.
BEFORE is its state before the change.  The property is only kept
while the entry is closed and its state cannot be guessed."
  (let ((now (org-get-todo-state))
        (prop org-supertask-reopen-property))
    (cond
     ((not (member now org-done-keywords))
      (when (org-entry-get nil prop) (org-entry-delete nil prop)))
     ;; An entry without keyword reopens without keyword.
     ((null before) (org-entry-put nil prop "none"))
     ;; From one done state to another (DONE to CANCELED): keep it.
     ((member before org-done-keywords))
     ((equal before (org-supertask--guess-reopen-state
                     now (org-get-tags nil t) (and item (org-supertask-item-box item))))
      (when (org-entry-get nil prop) (org-entry-delete nil prop)))
     (t (org-entry-put nil prop before)))))

(defun org-supertask--todo (state &optional item)
  "Switch the entry at point, ITEM, to STATE (nil: Org's selection).
A repeating entry keeps its state when `org-supertask-repeat-keeps-state'.
The state before closing is remembered for a later reopening."
  (let* ((current (org-get-todo-state))
         (org-todo-repeat-to-state
          (if (and org-supertask-repeat-keeps-state current
                   (not (member current org-done-keywords)))
              current
            org-todo-repeat-to-state)))
    (org-todo state)
    (org-supertask--note-reopen-state current item)))

(defun org-supertask--reopen-keyword (item)
  "Return the keyword given to the done ITEM when it is reopened.
That is the state it had before it was closed with org-supertask, or
else a guess: FIXED becomes BUG, a meeting MEETING, anything else TODO.
The symbol `none' means the entry had no keyword."
  (or (org-supertask--with-item item
        (let ((saved (org-entry-get nil org-supertask-reopen-property)))
          (cond ((equal saved "none") 'none)
                ((and saved (member saved org-not-done-keywords)) saved))))
      (org-supertask--guess-reopen-state (org-supertask-item-todo item)
                                         (org-supertask-item-local-tags item)
                                         (org-supertask-item-box item))))

(defun org-supertask--apply-repeat (repeat)
  "Give the dates of the entry at point the repeater REPEAT; nil to remove it."
  (save-excursion
    (org-back-to-heading t)
    (when (and repeat (not (org-entry-get nil "SCHEDULED"))
               (not (org-entry-get nil "DEADLINE")))
      (org-supertask--set-date 'scheduled (org-supertask--today-date)))
    (forward-line 1)
    (when (looking-at-p org-planning-line-re)
      (dolist (re (list org-scheduled-time-regexp org-deadline-time-regexp))
        (save-excursion
          (when (re-search-forward re (line-end-position) t)
            (let ((inner (replace-regexp-in-string
                          "[ \t]+\\(?:\\.\\+\\|\\+\\+\\|\\+\\)[0-9]+[hdwmy]\\(?:/[0-9]+[hdwmy]\\)?"
                          "" (match-string 1))))
              (replace-match (concat inner (when repeat (concat " " repeat)))
                             t t nil 1))))))))

(defun org-supertask--clock-out-if-inside ()
  "Clock out when the running clock is inside the subtree at point."
  (when (and (org-clocking-p)
             (eq (marker-buffer org-clock-marker) (current-buffer)))
    (let ((beg (save-excursion (org-back-to-heading t) (point)))
          (end (save-excursion (org-end-of-subtree t t) (point))))
      (when (and (>= org-clock-marker beg) (< org-clock-marker end))
        (org-clock-out)))))

(defun org-supertask--insert-clock (start end)
  "Insert a closed CLOCK line from START to END in the entry at point."
  (save-excursion
    (org-clock-find-position nil)
    (insert-before-markers-and-inherit "\n")
    (backward-char 1)
    (insert-and-inherit org-clock-string " ")
    (org-insert-timestamp start 'with-hm 'inactive)
    (insert-and-inherit "--")
    (org-insert-timestamp end 'with-hm 'inactive)
    (org-indent-line)
    (org-clock-update-time-maybe)))

(defun org-supertask--last-child-marker ()
  "Return a marker to the last child of the heading at point."
  (org-back-to-heading t)
  (let (last)
    (save-excursion
      (when (org-goto-first-child)
        (setq last (point))
        (while (org-get-next-sibling) (setq last (point)))))
    (and last (copy-marker last t))))

(defun org-supertask--last-top-level-marker ()
  "Return a marker to the last top-level heading of the buffer."
  (save-excursion
    (goto-char (point-max))
    (when (re-search-backward "^\\*[ \t]" nil t) (copy-marker (point) t))))


;;;; Layout of the files

(defun org-supertask--mode-of (numbers)
  "Return the most frequent of NUMBERS, the first one on ties, or nil."
  (when numbers
    (let (counts)
      (dolist (n numbers) (cl-incf (alist-get n counts 0)))
      (let ((top (apply #'max (mapcar #'cdr counts))))
        (cl-find-if (lambda (n) (= (alist-get n counts) top)) numbers)))))

(defun org-supertask--blank-lines-before (pos)
  "Return the number of blank lines right before the line at POS."
  (save-excursion
    (goto-char pos)
    (beginning-of-line)
    (let ((n 0))
      (while (and (zerop (forward-line -1)) (org-supertask--blank-line-p))
        (cl-incf n))
      n)))

(defvar-local org-supertask--style-cache nil
  "(TICK . STYLE) of the current buffer, see `org-supertask--file-style'.")

(defun org-supertask--compute-file-style ()
  "Return the blank-line style of the buffer.
See `org-supertask--file-style'."
  (org-with-wide-buffer
   (goto-char (point-min))
   (let ((case-fold-search nil)
         (prev-level nil) sibling-gaps first-gaps (blank 0) (tight 0))
     (while (re-search-forward org-outline-regexp-bol nil t)
       (let* ((pos (match-beginning 0))
              (level (save-excursion (goto-char pos) (org-current-level)))
              (gap (org-supertask--blank-lines-before pos)))
         (when prev-level
           (push gap (if (> level prev-level) first-gaps sibling-gaps)))
         (setq prev-level level)
         (goto-char pos)
         (pcase-let ((`(,meta-end ,body-start ,_ ,next) (org-supertask--body-parts)))
           (when (< body-start next)
             (if (> body-start meta-end) (cl-incf blank) (cl-incf tight))))
         (goto-char pos)
         (end-of-line)))
     (list :sibling-gap (org-supertask--mode-of sibling-gaps)
           :first-gap (org-supertask--mode-of first-gaps)
           :blank-notes (cond ((> blank tight) t) ((> tight blank) nil) (t 'unknown))))))

(defun org-supertask--file-style ()
  "Return the blank-line style of the current buffer, as a plist.
:sibling-gap  the blank lines most often found before a heading that
              follows another one of its level, or nil
:first-gap    the blank lines most often found between a heading and
              its first sub-heading, or nil
:blank-notes  t when most notes start after a blank line, nil when
              they start right after the metadata, `unknown' without
              notes
New entries follow this style, so that each file keeps its layout."
  (let ((tick (buffer-chars-modified-tick)))
    (unless (eql (car org-supertask--style-cache) tick)
      (setq org-supertask--style-cache (cons tick (org-supertask--compute-file-style))))
    (cdr org-supertask--style-cache)))

(defun org-supertask--children (parent)
  "Return the positions of the children headings of PARENT.
PARENT is the position of a heading, or nil for the top level of the
current buffer."
  (save-excursion
    (let (starts)
      (if parent
          (progn (goto-char parent)
                 (when (org-goto-first-child)
                   (push (point) starts)
                   (while (org-get-next-sibling) (push (point) starts))))
        (goto-char (point-min))
        (let ((case-fold-search nil))
          (while (re-search-forward "^\\* " nil t)
            (push (match-beginning 0) starts))))
      (nreverse starts))))

(defun org-supertask--sibling-gap (parent)
  "Return the blank lines to leave between two children of PARENT.
PARENT is a heading start, nil for the top level.  The gaps between
its children decide, else the style of the file, else one line."
  (let ((starts (org-supertask--children parent)))
    (or (and (cdr starts)
             (org-supertask--mode-of
              (nreverse (mapcar #'org-supertask--blank-lines-before (cdr starts)))))
        (plist-get (org-supertask--file-style) :sibling-gap)
        (plist-get (org-supertask--file-style) :first-gap)
        1)))

(defun org-supertask--first-gap ()
  "Return the blank lines to leave before the first child of a heading."
  (or (plist-get (org-supertask--file-style) :first-gap)
      (plist-get (org-supertask--file-style) :sibling-gap)
      1))


;;;; Targets and creation

(defun org-supertask--insert-heading (parent text &optional after top)
  "Insert a heading with TEXT (without stars) and return a marker to it.
PARENT is a marker to the parent heading, or (file . FILE) for the
top level.  With AFTER, a marker, the heading becomes the next
sibling of that heading instead.  TOP makes it the first child.
The heading gets the blank lines the file has around such headings."
  (let ((buf (cond (after (marker-buffer after))
                   ((markerp parent) (marker-buffer parent))
                   (t (org-supertask--file-buffer (cdr parent) 'ask)))))
    (with-current-buffer buf
      (org-with-wide-buffer
       (org-supertask--ensure-final-newline)
       (let* ((up (cond (after (save-excursion (goto-char after) (org-back-to-heading t)
                                               (and (org-up-heading-safe) (point))))
                        ((markerp parent) (save-excursion (goto-char parent)
                                                          (org-back-to-heading t) (point)))))
              (level (cond (after (save-excursion (goto-char after) (org-current-level)))
                           (up (save-excursion (goto-char up) (org-get-valid-level (org-current-level) 1)))
                           (t 1)))
              (line (concat (make-string level ?*) " " text "\n"))
              (first (and (not after) (or top org-supertask-insert-at-top)
                          (car (org-supertask--children up)))))
         (if first
             ;; Before the first child, which keeps its own spacing.
             (progn (goto-char first)
                    (insert line (make-string (org-supertask--sibling-gap up) ?\n))
                    (copy-marker first t))
           (let* ((holder (if after (save-excursion (goto-char after) (org-back-to-heading t) (point)) up))
                  (end (if holder
                           (save-excursion (goto-char holder) (org-end-of-subtree t t)
                                           (if (bolp) (point) (line-beginning-position 2)))
                         (point-max)))
                  (bound (if holder (save-excursion (goto-char holder) (line-beginning-position 2))
                           (point-min)))
                  (gap (if (or after (org-supertask--children up))
                           (org-supertask--sibling-gap up)
                         (if up (org-supertask--first-gap) (org-supertask--sibling-gap nil))))
                  (pos (org-supertask--back-over-blank-lines end bound)))
             ;; After the last line of the previous entry: the blank lines
             ;; that separated it from the next heading now follow ours.
             (goto-char pos)
             (when (bobp) (setq gap 0))
             (insert (make-string gap ?\n))
             (let ((start (point)))
               (insert line)
               (copy-marker start t)))))))))

(defun org-supertask--section-extras (file path)
  "Add to the new heading at PATH of FILE what the files have there.
Under the heading of the projects: a clock table and the project
list, as \"* Tasks 2026\" has."
  (let ((projects (org-supertask--target-path 'projects)))
    (when (and (equal (car projects) file) (cdr projects) (equal path (cdr projects)))
      (save-excursion
        (when org-supertask-section-clocktable
          (org-supertask--set-body "#+BEGIN: clocktable :scope subtree :maxlevel 4\n#+END:"))
        (when org-supertask-project-list-heading
          (set-marker (org-supertask--insert-heading (point-marker) org-supertask-project-list-heading)
                      nil))))))

(defun org-supertask--find-or-create (file path)
  "Return a marker to the heading at outline PATH in FILE.
Missing headings are created, with the spacing of the file; the
heading of the projects gets its clock table and project list.  An
empty PATH means the top level."
  (if (null path)
      (cons 'file file)
    (with-current-buffer (org-supertask--file-buffer file 'ask)
      (org-with-wide-buffer
       (let ((case-fold-search nil)
             (parent nil)
             (done nil))
         (dolist (title path)
           (setq done (append done (list title)))
           (let ((found (cl-find-if
                         (lambda (start)
                           (save-excursion
                             (goto-char start)
                             (equal (org-get-heading t t t t) title)))
                         (org-supertask--children parent))))
             (unless found
               (let ((marker (org-supertask--insert-heading
                              (if parent (copy-marker parent) (cons 'file file)) title)))
                 (setq found (marker-position marker))
                 (save-excursion
                   (goto-char found)
                   (org-supertask--section-extras (expand-file-name file) done))
                 (setq found (marker-position marker))
                 (set-marker marker nil)))
             (setq parent found)))
         (copy-marker parent t))))))

(defun org-supertask--init-file-sections (file)
  "Create in the new FILE the sections of its roles."
  (dolist (role '(projects inbox meetings))
    (let ((target (org-supertask--target-path role)))
      (when (and (equal (car target) file) (cdr target))
        (let ((marker (org-supertask--find-or-create file (cdr target))))
          (when (markerp marker) (set-marker marker nil)))))))

(defun org-supertask--last-project-child (parent)
  "Return a marker to the last project among the children of PARENT.
PARENT is a marker to a heading or (file . FILE).  Without project,
return its project list heading, or nil."
  (with-current-buffer (if (markerp parent) (marker-buffer parent)
                         (org-supertask--file-buffer (cdr parent) 'ask))
    (org-with-wide-buffer
     (let ((last nil))
       (dolist (start (org-supertask--children (and (markerp parent)
                                                    (save-excursion (goto-char parent)
                                                                    (org-back-to-heading t) (point)))))
         (save-excursion
           (goto-char start)
           (when (or (member (org-get-todo-state) org-supertask-project-keywords)
                     ;; Without projects yet: right after the project list.
                     (and (null last) org-supertask-project-list-heading
                          (null (org-get-todo-state))
                          (string-equal-ignore-case (org-get-heading t t t t)
                                                    org-supertask-project-list-heading)))
             (setq last start))))
       (and last (copy-marker last t))))))

(defun org-supertask--create-project-heading (parent text)
  "Insert the project heading TEXT under PARENT, after its last project.
Return a marker to it; the project list of PARENT gets a link to it."
  (let* ((after (org-supertask--last-project-child parent))
         (marker (org-supertask--insert-heading parent text after)))
    (when after (set-marker after nil))
    (org-with-point-at marker (org-supertask--project-list-add))
    marker))

(defun org-supertask--resolve-target (target type)
  "Return the parent of a new entry of TYPE filed at TARGET.
The result is a marker to a heading, or (file . FILE) for the top
level of FILE.  TARGET is a box, an item (the entry becomes its
child), a marker, (file . FILE), (new . NAME) to create a project,
or one of `inbox', `meetings', `projects' and nil (by TYPE)."
  (pcase target
    ((pred org-supertask-box-p)
     (if (eq (org-supertask-box-kind target) 'file)
         (cons 'file (org-supertask-box-file target))
       (or (org-supertask-box-marker target) (user-error "The target heading is gone"))))
    ((pred org-supertask-item-p) (org-supertask--item-marker-checked target))
    ((pred markerp) target)
    (`(file . ,_) target)
    (`(new . ,name)
     (org-supertask--create-project-heading
      (org-supertask--resolve-target 'projects 'project)
      (concat (car org-supertask-project-keywords) " " name)))
    ((or 'inbox 'meetings 'projects)
     (let ((target-path (org-supertask--target-path target)))
       (org-supertask--find-or-create (car target-path) (cdr target-path))))
    ('nil (org-supertask--resolve-target
           (pcase type ('meeting 'meetings) ('project 'projects) (_ 'inbox))
           type))
    (_ (error "Unknown target %S" target))))

(defun org-supertask--meeting-dates (sched dead)
  "Return (SCHED . DEAD) for a new meeting.
Apply `org-supertask-meeting-duration' and
`org-supertask-meeting-end-style'."
  (when (and sched (plist-get sched :start) (not (plist-get sched :end))
             org-supertask-meeting-duration (not dead))
    (setq sched (plist-put (copy-sequence sched) :end
                           (org-supertask--add-minutes (plist-get sched :start)
                                                       org-supertask-meeting-duration))))
  (when (and (eq org-supertask-meeting-end-style 'deadline)
             sched (plist-get sched :end) (not dead))
    (setq dead (list :date (plist-get sched :date) :start (plist-get sched :end))
          sched (plist-put (copy-sequence sched) :end nil)))
  (cons sched dead))

(defun org-supertask--create (values &optional after top)
  "Create an entry from VALUES, a plist, and return a marker to it.
The keys are :title :state :priority :target :scheduled :deadline
:repeat :effort :tags :location :attendees and :description.  AFTER
and TOP are passed to `org-supertask--insert-heading'.  A project is
placed after the last project of its parent, and listed in its
project list."
  (let* ((state (or (plist-get values :state)
                    (org-supertask--default-state (plist-get values :type))))
         (type (org-supertask--keyword-type state))
         (title (org-supertask--one-line (or (plist-get values :title) "")))
         (priority (plist-get values :priority))
         (repeat (plist-get values :repeat))
         (sched (plist-get values :scheduled))
         (dead (plist-get values :deadline))
         ;; A +project typed by the user wins over a position.
         (after (unless (plist-get values :project) after))
         (top (unless (plist-get values :project) top))
         (text (concat state " " (when priority (format "[#%c] " priority)) title)))
    (when (string-empty-p title) (user-error "A title is required"))
    (when (eq type 'meeting)
      (let ((dates (org-supertask--meeting-dates sched dead)))
        (setq sched (car dates) dead (cdr dates))))
    (when (and repeat (not sched) (not dead))
      (setq sched (org-supertask--today-date)))
    (let* ((parent (unless after
                     (org-supertask--resolve-target (plist-get values :target) type)))
           (marker (if (and (eq type 'project) (not after) (not top))
                       (org-supertask--create-project-heading parent text)
                     (org-supertask--insert-heading parent text after top))))
      (org-with-point-at marker
        (when (and (eq type 'project) (or after top))
          (org-supertask--project-list-add))
        (when-let* ((tags (plist-get values :tags))) (org-set-tags tags))
        (org-supertask--set-date 'scheduled (org-supertask--with-repeat sched repeat))
        (org-supertask--set-date 'deadline (org-supertask--with-repeat dead repeat))
        (org-supertask--set-prop org-effort-property (plist-get values :effort))
        (org-supertask--set-prop "LOCATION" (plist-get values :location))
        (org-supertask--set-attendees (plist-get values :attendees))
        (when (org-string-nw-p (plist-get values :description))
          (org-supertask--set-notes (plist-get values :description) (eq type 'meeting))))
      marker)))


;;;; The project list

(defun org-supertask--project-heading-p ()
  "Return non-nil when the heading at point is a project, open or closed."
  (or (member (org-get-todo-state) org-supertask-project-keywords)
      (member (org-entry-get nil org-supertask-reopen-property) org-supertask-project-keywords)))

(defun org-supertask--project-list-pos ()
  "Return the start of the project list next to the project at point, or nil.
It is a sibling heading titled `org-supertask-project-list-heading', as
the \"** Project List\" of \"* Tasks 2026\"."
  (when org-supertask-project-list-heading
    (save-excursion
      (org-back-to-heading t)
      (let ((parent (save-excursion (and (org-up-heading-safe) (point)))))
        (cl-find-if (lambda (start)
                      (save-excursion
                        (goto-char start)
                        (and (null (org-get-todo-state))
                             (string-equal-ignore-case (org-get-heading t t t t)
                                                       org-supertask-project-list-heading))))
                    (org-supertask--children parent))))))

(defun org-supertask--project-link-re (title)
  "Return a regexp matching a list item linking to the project TITLE.
Group 1 is the link."
  (concat "^[ \t]*[-+*][ \t]+\\(\\[\\["
          (regexp-quote (org-link-escape title))
          "\\]\\(?:\\[[^]\n]*\\]\\)?\\]\\)[ \t]*$"))

(defun org-supertask--project-list-add ()
  "Add a link to the project at point to its project list."
  (save-excursion
    (org-back-to-heading t)
    (let ((title (org-get-heading t t t t))
          (list (org-supertask--project-list-pos)))
      (when (and list (org-string-nw-p title))
        (goto-char list)
        (pcase-let ((`(,_ ,body-start ,content-end ,_) (org-supertask--body-parts)))
          (let ((case-fold-search nil)
                (link (org-link-make-string title))
                last bullet)
            (save-excursion
              (goto-char body-start)
              (while (re-search-forward "^\\([ \t]*[-+]\\|[ \t]+\\*\\)\\([ \t]+\\)" content-end t)
                (setq bullet (concat (match-string 1) (match-string 2)))
                ;; After the item and the lines that continue it.
                (forward-line 1)
                (while (and (< (point) content-end)
                            (looking-at-p "[ \t]+[^-+* \t\n]"))
                  (forward-line 1))
                (setq last (point))))
            (cond
             ((save-excursion (goto-char body-start)
                              (re-search-forward (org-supertask--project-link-re title) content-end t)))
             (last (goto-char last) (insert bullet link "\n"))
             (t (org-supertask--set-body (concat (org-supertask--get-body)
                                                 (if (org-string-nw-p (org-supertask--get-body)) "\n\n" "")
                                                 "+ " link))))))))))

(defun org-supertask--project-list-remove (&optional title)
  "Remove the link to the project at point, or to TITLE, from its project list.
Nothing is removed while another project of the same title remains."
  (save-excursion
    (org-back-to-heading t)
    (let* ((own (point))
           (title (or title (org-get-heading t t t t)))
           (list (org-supertask--project-list-pos))
           (twin (cl-find-if (lambda (start)
                               (and (/= start own)
                                    (save-excursion
                                      (goto-char start)
                                      (and (member (org-get-todo-state) org-supertask-project-keywords)
                                           (equal (org-get-heading t t t t) title)))))
                             (org-supertask--children (save-excursion
                                                        (and (org-up-heading-safe) (point)))))))
      (when (and list (not twin))
        (goto-char list)
        (pcase-let ((`(,_ ,body-start ,content-end ,_) (org-supertask--body-parts)))
          (goto-char body-start)
          (when (re-search-forward (org-supertask--project-link-re title) content-end t)
            (delete-region (line-beginning-position) (line-beginning-position 2))))))))

(defun org-supertask--project-list-rename (old new)
  "Change the link of the project at point from OLD to NEW in its project list."
  (save-excursion
    (org-back-to-heading t)
    (when-let* ((list (org-supertask--project-list-pos)))
      (goto-char list)
      (pcase-let ((`(,_ ,body-start ,content-end ,_) (org-supertask--body-parts)))
        (goto-char body-start)
        (when (re-search-forward (org-supertask--project-link-re old) content-end t)
          (let* ((beg (match-beginning 1))
                 (end (match-end 1))
                 (link (match-string-no-properties 1))
                 (desc (and (string-match "\\]\\[\\([^]]*\\)\\]\\]\\'" link)
                            (match-string 1 link))))
            (goto-char beg)
            (delete-region beg end)
            (insert (org-link-make-string new desc))))))))

(defun org-supertask--trailing-blank-lines ()
  "Return the number of blank lines at the end of the buffer."
  (save-excursion
    (goto-char (point-max))
    (skip-chars-backward " \t\n")
    (max 0 (1- (cl-count ?\n (buffer-substring-no-properties (point) (point-max)))))))

(defun org-supertask--set-trailing-blank-lines (n)
  "End the buffer with its last line and N blank lines."
  (save-excursion
    (goto-char (point-max))
    (skip-chars-backward " \t\n")
    (unless (bobp)
      (delete-region (point) (point-max))
      (insert "\n" (make-string n ?\n)))))

(defun org-supertask--move-layout (parent)
  "Return the blank lines of a subtree moved under PARENT, in this buffer.
That is (BEFORE AFTER END): BEFORE the blank lines before it, as
between the children of PARENT (or after a heading, for a first
child); AFTER those before the heading that follows PARENT, nil when
nothing follows; END the blank lines at the end of the buffer."
  (let* ((up (and (markerp parent)
                  (save-excursion (goto-char parent) (org-back-to-heading t) (point))))
         (before (cond ((org-supertask--children up) (org-supertask--sibling-gap up))
                       (up (org-supertask--first-gap))
                       (t (org-supertask--sibling-gap nil))))
         (end (if up
                  (save-excursion (goto-char up) (org-end-of-subtree t t)
                                  (if (bolp) (point) (line-beginning-position 2)))
                (point-max))))
    (list before
          (and (< end (point-max)) (org-supertask--blank-lines-before end))
          (org-supertask--trailing-blank-lines))))

(defun org-supertask--apply-move-layout (marker layout)
  "Give the subtree at MARKER the blank lines of LAYOUT.
LAYOUT comes from `org-supertask--move-layout'."
  (pcase-let ((`(,before ,after ,eof) layout))
    (save-excursion
      (org-supertask--ensure-final-newline)
      ;; After the subtree: as the parent was separated from what follows.
      (goto-char marker)
      (let ((end (save-excursion (org-end-of-subtree t t)
                                 (if (bolp) (point) (line-beginning-position 2)))))
        (if (>= end (point-max))
            (org-supertask--set-trailing-blank-lines eof)
          (let ((content-end (org-supertask--back-over-blank-lines
                              end (save-excursion (goto-char marker) (line-beginning-position 2)))))
            (delete-region content-end end)
            (goto-char content-end)
            (insert (make-string (or after before) ?\n)))))
      ;; Before it: as between the children of the parent.
      (goto-char marker)
      (let ((prev (org-supertask--back-over-blank-lines (point) (point-min))))
        (unless (= prev (point-min))
          (delete-region prev (point))
          (goto-char prev)
          (insert (make-string before ?\n)))))))

(defun org-supertask--refile-here (parent)
  "Move the subtree at point under PARENT and return a marker to it.
PARENT is a marker to a heading, or (file . FILE) for the top level.
The subtree gets the blank lines of its new place, as the entries
created there, and leaves its old place as the file had it."
  (let* ((org-reverse-note-order nil)
         (org-refile-keep nil)
         (buf (if (markerp parent) (marker-buffer parent)
                (org-supertask--file-buffer (cdr parent) 'ask)))
         (source (current-buffer))
         (source-eof (org-with-wide-buffer
                      ;; Only a subtree at the end of its file leaves blank
                      ;; lines at the end of it.
                      (and (save-excursion (org-end-of-subtree t t) (>= (point) (point-max)))
                           (org-supertask--trailing-blank-lines))))
         (layout (with-current-buffer buf
                   (org-with-wide-buffer (org-supertask--move-layout parent)))))
    (org-refile nil nil (list (org-get-heading t t t t) (buffer-file-name buf) nil
                              (and (markerp parent) (marker-position parent))))
    (when source-eof
      (with-current-buffer source
        (org-with-wide-buffer (org-supertask--set-trailing-blank-lines source-eof))))
    ;; The parent marker followed the refile; a position saved before
    ;; it is wrong when the subtree came from above the parent.
    (with-current-buffer buf
      (org-with-wide-buffer
       (let ((marker (if (markerp parent)
                         (progn (goto-char parent) (org-supertask--last-child-marker))
                       (org-supertask--last-top-level-marker))))
         (when marker (org-supertask--apply-move-layout marker layout))
         marker)))))

(defun org-supertask--apply-edits (item old new)
  "Apply to ITEM the differences between the value plists OLD and NEW.
Return a marker to the entry."
  (let ((changed (lambda (key) (not (equal (plist-get old key) (plist-get new key)))))
        (m (org-supertask--item-marker-checked item))
        (type (org-supertask--keyword-type (plist-get new :state))))
    (org-with-point-at m
      (org-back-to-heading t)
      (when (funcall changed :title)
        (let ((before (org-get-heading t t t t)))
          (org-edit-headline (org-supertask--one-line (plist-get new :title)))
          (when (org-supertask--project-heading-p)
            (org-supertask--project-list-rename before (org-get-heading t t t t)))))
      (when (funcall changed :priority)
        (org-supertask--set-priority-here (or (plist-get new :priority) 'none)))
      (when (funcall changed :tags)
        (org-set-tags (plist-get new :tags)))
      ;; Each date carries its own repeater, warning and habit range;
      ;; only the dates that changed are written.  Editing the Repeat
      ;; field already updated the dates of the form.
      (let ((sched (plist-get new :scheduled))
            (dead (plist-get new :deadline))
            (repeat (plist-get new :repeat)))
        (when (and (funcall changed :repeat) repeat (not sched) (not dead))
          (setq sched (org-supertask--with-repeat (org-supertask--today-date) repeat)))
        (unless (equal sched (plist-get old :scheduled))
          (org-supertask--set-date 'scheduled sched))
        (unless (equal dead (plist-get old :deadline))
          (org-supertask--set-date 'deadline dead)))
      (when (funcall changed :effort)
        (org-supertask--set-prop org-effort-property (plist-get new :effort)))
      (when (funcall changed :location)
        (org-supertask--set-prop "LOCATION" (plist-get new :location)))
      (when (funcall changed :attendees)
        (org-supertask--set-attendees (plist-get new :attendees)))
      (when (funcall changed :description)
        (org-supertask--set-notes (plist-get new :description)
                                  (eq (org-supertask-item-type item) 'meeting)))
      (when (funcall changed :state)
        (org-supertask--todo (plist-get new :state) item)))
    (if (funcall changed :target)
        (org-with-point-at m
          (org-back-to-heading t)
          (org-supertask--refile-here
           (org-supertask--resolve-target (plist-get new :target) type)))
      (copy-marker m t))))

(defun org-supertask--item-values (item)
  "Return the value plist of ITEM, as edited by the form."
  (list :title (org-supertask-item-raw-title item)
        :state (org-supertask-item-todo item)
        :priority (org-supertask-item-priority item)
        :target (org-supertask-item-box item)
        :scheduled (org-supertask-item-sched item)
        :deadline (org-supertask-item-dead item)
        :repeat (org-supertask-item-repeat item)
        :effort (org-supertask-item-effort item)
        :tags (org-supertask-item-local-tags item)
        :location (org-supertask-item-location item)
        :attendees (org-supertask-item-attendees item)
        :description (org-supertask--with-item item
                       (org-supertask--get-notes (eq (org-supertask-item-type item) 'meeting)))))

(defun org-supertask--values-with-repeat (values)
  "Return VALUES with its :repeat given to its :scheduled and :deadline dates."
  (let ((repeat (plist-get values :repeat))
        (values (copy-sequence values)))
    (dolist (key '(:scheduled :deadline) values)
      (when (plist-get values key)
        (setq values (plist-put values key (org-supertask--with-repeat
                                            (plist-get values key) repeat)))))))


;;;; Undo

(defun org-supertask--wide-text (&optional beg end)
  "Return the text from BEG to END of the current buffer, ignoring narrowing.
BEG and END default to the beginning and the end of the buffer."
  (save-restriction
    (widen)
    (buffer-substring-no-properties (or beg (point-min)) (or end (point-max)))))

(defun org-supertask--snapshot (&optional extra)
  "Return the contents of the managed buffers and EXTRA buffers, for undo."
  (mapcar (lambda (buf)
            (with-current-buffer buf
              (list buf (buffer-chars-modified-tick) (org-supertask--wide-text))))
          (delete-dups (append (org-supertask--buffers) extra))))

(defun org-supertask--push-undo-entry (entry)
  "Push ENTRY, a list (LABEL CHANGE...), on the undo stack."
  (push entry org-supertask--undo-stack)
  (when (> (length org-supertask--undo-stack) org-supertask-undo-limit)
    (setcdr (nthcdr (1- (max 1 org-supertask-undo-limit)) org-supertask--undo-stack)
            nil)))

(defun org-supertask--push-undo (label snapshot)
  "Record the buffers changed since SNAPSHOT as the undo entry LABEL."
  (let (changes)
    (pcase-dolist (`(,buf ,tick ,text) snapshot)
      (when (and (buffer-live-p buf) (/= tick (buffer-chars-modified-tick buf)))
        (push (list buf text tick (buffer-chars-modified-tick buf)) changes)))
    (when changes
      (org-supertask--push-undo-entry (cons label changes)))))

(defun org-supertask--push-undo-span (label beg end original tick-before)
  "Record the undo entry LABEL putting ORIGINAL back between BEG and END.
Only that span is restored: the rest of the buffer keeps its current
text.  TICK-BEFORE is the modification tick of the buffer before the
change, or -1 when older undo entries must not be chained to it."
  (let ((buf (or (buffer-base-buffer) (current-buffer)))
        (beg (marker-position beg))
        (end (marker-position end)))
    (with-current-buffer buf
      (org-supertask--push-undo-entry
       (list label (list buf
                         (concat (org-supertask--wide-text nil beg) original
                                 (org-supertask--wide-text end nil))
                         tick-before
                         (buffer-chars-modified-tick)))))))

(defun org-supertask--replace-text (beg end text)
  "Replace the text between BEG and END with TEXT, keeping unchanged parts."
  (let ((source (generate-new-buffer " *org-supertask-text*")))
    (unwind-protect
        (progn
          (with-current-buffer source (insert text))
          (save-restriction
            (widen)
            (narrow-to-region beg end)
            (replace-buffer-contents source 1.0)))
      (kill-buffer source))))

(defun org-supertask--replace-buffer-text (text)
  "Replace the whole current buffer with TEXT, keeping unchanged parts."
  (save-restriction
    (widen)
    (org-supertask--replace-text (point-min) (point-max) text)))

(defun org-supertask-undo ()
  "Undo the last change made with org-supertask."
  (interactive)
  (let ((entry (pop org-supertask--undo-stack)))
    (unless entry (user-error "Nothing to undo"))
    (when-let* ((stale (cl-find-if (lambda (c)
                                     (or (not (buffer-live-p (nth 0 c)))
                                         (/= (buffer-chars-modified-tick (nth 0 c))
                                             (nth 3 c))))
                                   (cdr entry))))
      (user-error "Cannot undo \"%s\": %s changed since (Org's own undo still works there)"
                  (car entry)
                  (if (buffer-live-p (nth 0 stale)) (buffer-name (nth 0 stale)) "a file")))
    (pcase-dolist (`(,buf ,text ,_before ,_after) (cdr entry))
      (with-current-buffer buf (org-supertask--replace-buffer-text text)))
    (org-supertask--save-buffers (mapcar #'car (cdr entry)))
    (pcase-dolist (`(,buf ,_text ,before ,_after) (cdr entry))
      (let ((now (buffer-chars-modified-tick buf)))
        (cl-loop for older in org-supertask--undo-stack
                 for change = (assq buf (cdr older))
                 when change
                 return (when (= (nth 3 change) before)
                          (setf (nth 3 change) now)))))
    (org-supertask--refresh)
    (message "Undone: %s" (car entry))))

(defun org-supertask--run-action (label fn &optional extra-buffers)
  "Call FN as one undoable change named LABEL, then save and refresh.
EXTRA-BUFFERS are buffers FN changes besides the managed ones, such
as archive files.  When FN returns a marker, the dashboard moves to
that entry."
  (let ((snapshot (org-supertask--snapshot extra-buffers))
        result)
    (unwind-protect
        (setq result (funcall fn))
      (org-supertask--save-buffers (append (org-supertask--live-buffers) extra-buffers))
      (org-supertask--push-undo label snapshot)
      (org-supertask--refresh (and (markerp result) result)))
    result))

(defmacro org-supertask--action (label &rest body)
  "Run BODY as the undoable change LABEL, then save and refresh."
  (declare (indent 1) (debug t))
  `(org-supertask--run-action ,label (lambda () ,@body)))


;;;; todo.txt syntax

(defconst org-supertask--line-keys
  '(("s" . scheduled) ("sched" . scheduled) ("scheduled" . scheduled)
    ("start" . scheduled) ("t" . scheduled) ("when" . scheduled)
    ("d" . deadline) ("due" . deadline) ("dl" . deadline) ("deadline" . deadline)
    ("e" . effort) ("est" . effort) ("effort" . effort)
    ("r" . repeat) ("rec" . repeat) ("repeat" . repeat) ("every" . repeat)
    ("loc" . location) ("location" . location) ("where" . location)
    ("with" . attendees) ("who" . attendees) ("attendees" . attendees)
    ("p" . priority) ("pri" . priority) ("priority" . priority)
    ("tag" . tags) ("tags" . tags)
    ("proj" . project) ("project" . project)
    ("is" . state) ("state" . state))
  "Keys understood in todo.txt-like lines, as in due:fri.")

(defun org-supertask--tokenize (string)
  "Split STRING into words, keeping key:\"quoted values\" together."
  (let ((pos 0) tokens)
    (while (string-match "[^ \t\"]*\"[^\"]*\"?[^ \t]*\\|[^ \t]+" string pos)
      (push (match-string 0 string) tokens)
      (setq pos (match-end 0)))
    (nreverse tokens)))

(defun org-supertask--known-keywords (&optional db)
  "Return the TODO keywords known by DB or by the default file."
  (or (and db (org-supertask-db-keywords db))
      (with-current-buffer (org-supertask--keyword-buffer)
        org-todo-keywords-1)))

(defun org-supertask--parse-line (line &optional db)
  "Parse the todo.txt-like LINE into a value plist.
Syntax: [STATE] [(A)] Title [+project] [@tag] [sched:DATE] [due:DATE]
[effort:1h] [rec:+1w] [loc:\"Room 2\"] [with:Ana] [-- description].
DB gives the known keywords."
  (let ((keywords (org-supertask--known-keywords db))
        (case-fold-search nil)
        (first t)
        values words tags)
    (when (string-match "\\(?:\\`\\|[ \t]\\)--[ \t]+\\(.*\\)\\'" line)
      (setq values (list :description (string-trim (match-string 1 line)))
            line (substring line 0 (match-beginning 0))))
    (dolist (tok (org-supertask--tokenize line))
      (cond
       ((and first (member tok keywords))
        (setq values (plist-put values :state tok)))
       ((string-match "\\`(\\([A-Za-z]\\))\\'" tok)
        (setq values (plist-put values :priority (upcase (string-to-char (match-string 1 tok))))))
       ((string-match "\\`\\[?#\\([A-Za-z]\\)\\]?\\'" tok)
        (setq values (plist-put values :priority (upcase (string-to-char (match-string 1 tok))))))
       ((string-match "\\`\\+\\(.+\\)\\'" tok)
        (setq values (plist-put values :project (match-string 1 tok))))
       ((string-match "\\`@\\(.+\\)\\'" tok)
        (push (match-string 1 tok) tags))
       ((string-match "\\`:\\(.+\\):\\'" tok)
        (setq tags (append (reverse (split-string (match-string 1 tok) ":" t)) tags)))
       ((and (string-match "\\`\\([A-Za-z]+\\):\\(.+\\)\\'" tok)
             (assoc (downcase (match-string 1 tok)) org-supertask--line-keys))
        (let ((key (cdr (assoc (downcase (match-string 1 tok)) org-supertask--line-keys)))
              (val (string-trim (match-string 2 tok) "\"" "\"")))
          (pcase key
            ('scheduled (setq values (plist-put values :scheduled (org-supertask--parse-date-string val))))
            ('deadline (setq values (plist-put values :deadline (org-supertask--parse-date-string val))))
            ('effort (setq values (plist-put values :effort (org-supertask--normalize-effort val))))
            ('repeat (setq values (plist-put values :repeat (org-supertask--normalize-repeat val))))
            ('location (setq values (plist-put values :location val)))
            ('attendees (setq values (plist-put values :attendees val)))
            ('priority (setq values (plist-put values :priority
                                               (and (string-match "\\`[A-Za-z]\\'" val)
                                                    (upcase (string-to-char val))))))
            ('tags (setq tags (append (reverse (split-string val "[,:]" t)) tags)))
            ('project (setq values (plist-put values :project val)))
            ('state (setq values (plist-put values :state
                                            (or (cl-find (upcase val) keywords :test #'equal)
                                                (user-error "Unknown state %s" val))))))))
       (t (push tok words)))
      (setq first nil))
    (setq values (plist-put values :title (string-join (nreverse words) " ")))
    (when tags
      (setq values (plist-put values :tags
                              (delete-dups (mapcar #'org-supertask--clean-tag (nreverse tags))))))
    values))

(defun org-supertask--resolve-project-name (name db)
  "Return the box of DB called NAME, a target symbol, or (new . NAME)."
  (let* ((q (org-supertask--norm name))
         (boxes (cl-remove-if (lambda (b) (eq (org-supertask-box-kind b) 'file))
                              (org-supertask--sorted-boxes db)))
         (norm (lambda (b) (org-supertask--norm (org-supertask-box-title b))))
         (exact (cl-remove-if-not (lambda (b) (equal (funcall norm b) q)) boxes))
         (prefix (cl-remove-if-not (lambda (b) (string-prefix-p q (funcall norm b))) boxes))
         (inner (cl-remove-if-not (lambda (b) (string-search q (funcall norm b))) boxes))
         (pretty (replace-regexp-in-string "[-_]+" " " name)))
    (cond
     (exact (or (cl-find 'project exact :key #'org-supertask-box-kind) (car exact)))
     ((and (cdr (org-supertask--target-path 'inbox))
           (equal q (org-supertask--norm (car (last (cdr (org-supertask--target-path 'inbox)))))))
      'inbox)
     ((and (cdr (org-supertask--target-path 'meetings))
           (equal q (org-supertask--norm (car (last (cdr (org-supertask--target-path 'meetings)))))))
      'meetings)
     ((= (length prefix) 1) (car prefix))
     ((and (null prefix) (= (length inner) 1)) (car inner))
     ((or prefix inner)
      (let* ((cands (mapcar (lambda (b) (cons (org-supertask--box-candidate b) b))
                            (or prefix inner)))
             (choice (completing-read (format "Several projects match +%s: " name)
                                      (mapcar #'car cands) nil t)))
        (cdr (assoc choice cands))))
     ((y-or-n-p (format "Create the project \"%s\"? " pretty)) (cons 'new pretty))
     (t (user-error "No project matches +%s" name)))))

(defun org-supertask--line-values (line db defaults)
  "Return the value plist of the todo.txt-like LINE.
DB resolves +project names, DEFAULTS fills the missing values."
  (let* ((values (org-supertask--parse-line line db))
         (project (plist-get values :project)))
    (when project
      (setq values (plist-put values :target (org-supertask--resolve-project-name project db))))
    (cl-loop for (key val) on defaults by #'cddr
             unless (plist-member values key)
             do (setq values (plist-put values key val)))
    (unless (plist-get values :state)
      (setq values (plist-put values :state
                              (org-supertask--default-state (plist-get values :type)))))
    ;; The group at point is only a hint for meetings and projects: they
    ;; keep to their sections, as in the files.
    (let ((target (plist-get values :target)))
      (when (and (not project) (org-supertask-box-p target))
        (pcase (org-supertask--keyword-type (plist-get values :state))
          ('project
           ;; Next to the project at point, else in the projects section.
           (setq values (plist-put values :target
                                   (and (eq (org-supertask-box-kind target) 'project)
                                        (org-supertask-box-item target)
                                        (org-supertask-item-box (org-supertask-box-item target))))))
          ('meeting
           ;; In a project, else in the meetings section.
           (unless (or (eq (org-supertask-box-kind target) 'project)
                       (eq (org-supertask-box-special target) 'meetings))
             (setq values (plist-put values :target nil)))))))
    values))

(defun org-supertask--todotxt-line (item)
  "Return ITEM written as a todo.txt line."
  (let* ((done (org-supertask-item-done item))
         (todo (org-supertask-item-todo item))
         (closed (org-supertask-item-cdate item))
         (day (lambda (date)
                (pcase-let ((`(,y ,m ,d) (plist-get date :date)))
                  (format "%04d-%02d-%02d" y m d)))))
    (string-join
     (delq nil
           (list (when done "x")
                 (when (and done closed) (funcall day closed))
                 (when (and (not done) (org-supertask-item-priority item))
                   (format "(%c)" (org-supertask-item-priority item)))
                 (org-supertask-item-title item)
                 (org-supertask--project-ref item)
                 (when (org-supertask-item-tags item)
                   (mapconcat (lambda (tag) (concat "@" tag)) (org-supertask-item-tags item) " "))
                 (when-let* ((d (org-supertask-item-dead item))) (concat "due:" (funcall day d)))
                 (when-let* ((s (org-supertask-item-sched item))) (concat "t:" (funcall day s)))
                 (when-let* ((r (org-supertask-item-repeat item))) (concat "rec:" r))
                 (when (and todo (not (member todo (list org-supertask-task-keyword
                                                         org-supertask-done-keyword))))
                   (concat "state:" todo))))
     " ")))


;;;; Filter

(defun org-supertask--filter-wants-done (filter db)
  "Return non-nil when FILTER asks for done entries of DB."
  (and (org-string-nw-p filter)
       (let ((case-fold-search nil))
         (cl-some (lambda (tok)
                    (or (string-match-p "\\`is:\\(?:done\\|all\\)\\'" (downcase tok))
                        (and (string-prefix-p "is:" tok)
                             (cl-find (upcase (substring tok 3)) (org-supertask-db-done-keywords db)
                                      :test #'equal))
                        (member tok (org-supertask-db-done-keywords db))))
                  (org-supertask--tokenize filter)))))

(defun org-supertask--date-pred (kind value)
  "Return a predicate testing the KIND date (`sched' or `due') against VALUE."
  (let ((getter (if (eq kind 'sched)
                    (lambda (it) (org-supertask--date-days (org-supertask-item-sched it)))
                  (lambda (it) (org-supertask--date-days (org-supertask-item-dead it)))))
        (v (downcase value)))
    (lambda (it)
      (let ((d (funcall getter it))
            (today (org-today)))
        (pcase v
          ("" (and d t))
          ((or "none" "no") (null d))
          ("today" (eql d today))
          ((or "tomorrow" "tmr") (eql d (1+ today)))
          ((or "overdue" "past") (and d (< d today)))
          ("future" (and d (> d today)))
          ("week" (and d (<= today d (+ today 7))))
          ("month" (and d (<= today d (+ today 31))))
          (_ (cond
              ((string-match "\\`\\+?\\([0-9]+\\)\\([dwmy]\\)?\\'" v)
               (let ((n (* (string-to-number (match-string 1 v))
                           (pcase (match-string 2 v) ("w" 7) ("m" 31) ("y" 365) (_ 1)))))
                 (and d (<= d (+ today n)))))
              ((string-match "\\`[0-9]\\{4\\}-[0-9]\\{2\\}-[0-9]\\{2\\}\\'" v)
               (and d (= d (org-time-string-to-absolute v))))
              (t t))))))))

(defconst org-supertask--is-names
  '("open" "done" "all" "overdue" "today" "meeting" "project" "task" "clock" "clocking"
    "clocked" "sched" "scheduled" "due" "deadline" "nodate" "desc" "description"
    "repeat" "repeating")
  "Names of the is: filters that are not keywords; see `org-supertask--is-pred'.")

(defun org-supertask--is-pred (what db)
  "Return a predicate for the filter token is:WHAT, with keywords from DB.
The names of `org-supertask--is-names' come first, then keywords."
  (pcase what
    ("open" (lambda (it) (not (org-supertask-item-done it))))
    ("done" #'org-supertask-item-done)
    ("all" #'always)
    ("overdue" #'org-supertask--overdue-p)
    ("today" (lambda (it) (or (org-supertask--today-p it) (org-supertask--overdue-p it))))
    ("meeting" (lambda (it) (eq (org-supertask-item-type it) 'meeting)))
    ("project" (lambda (it) (eq (org-supertask-item-type it) 'project)))
    ("task" (lambda (it) (eq (org-supertask-item-type it) 'task)))
    ((or "clock" "clocking") #'org-supertask-item-clocking)
    ("clocked" (lambda (it) (> (org-supertask-item-clock it) 0)))
    ((or "sched" "scheduled") #'org-supertask-item-sched)
    ((or "due" "deadline") #'org-supertask-item-dead)
    ("nodate" (lambda (it) (not (or (org-supertask-item-sched it) (org-supertask-item-dead it)))))
    ((or "desc" "description") #'org-supertask-item-desc)
    ((or "repeat" "repeating") #'org-supertask-item-repeat)
    (_ (let ((kw (cl-find (upcase what) (org-supertask-db-keywords db) :test #'equal)))
         (if kw
             (lambda (it) (equal (org-supertask-item-todo it) kw))
           #'always)))))

(defun org-supertask--project-name-p (query db)
  "Return non-nil when QUERY, normalized, names a project or section of DB."
  (and db (cl-some (lambda (box)
                     (and (not (eq (org-supertask-box-kind box) 'file))
                          (equal query (org-supertask--norm (org-supertask-box-title box)))))
                   (org-supertask-db-boxes db))))

(defun org-supertask--project-query-match-p (query name exact)
  "Return non-nil when NAME is a project the +project QUERY stands for.
QUERY is normalized.  With EXACT, QUERY is the name of a project: the
names must be equal, so that +Web does not show Website.  Otherwise
QUERY is a part of NAME, as a typed +web."
  (let ((name (org-supertask--norm name)))
    (if exact (equal query name) (string-search query name))))

(defun org-supertask--filter-token (token db)
  "Return the predicate of the filter TOKEN, using DB."
  (let* ((negate (and (> (length token) 1) (string-prefix-p "-" token)))
         (tok (if negate (substring token 1) token))
         (case-fold-search t)
         (pred
          (cond
           ((string-match "\\`\\+\\(.*\\)\\'" tok)
            (let* ((q (org-supertask--norm (match-string 1 tok)))
                   (exact (org-supertask--project-name-p q db)))
              (lambda (it)
                (or (org-supertask--project-query-match-p q (org-supertask--group-label it) exact)
                    ;; The name of a project shows the project itself,
                    ;; so that a project without open entries can be
                    ;; opened from the FILTERS pane.
                    (and exact (eq (org-supertask-item-type it) 'project)
                         (equal q (org-supertask--norm (org-supertask-item-title it))))))))
           ((string-match "\\`[@:]\\([^:]*\\):?\\'" tok)
            (let ((q (downcase (match-string 1 tok))))
              (lambda (it) (cl-some (lambda (tag) (string-prefix-p q (downcase tag)))
                                    (org-supertask-item-tags it)))))
           ((string-match "\\`\\(?:(\\([a-z]\\))\\|#\\([a-z]\\)\\|pri:\\([a-z]\\)\\)\\'" tok)
            (let ((p (upcase (string-to-char (or (match-string 1 tok) (match-string 2 tok)
                                                 (match-string 3 tok))))))
              (lambda (it) (eql (org-supertask-item-priority it) p))))
           ((string-match "\\`pri:\\(?:none\\|-\\)\\'" tok)
            (lambda (it) (null (org-supertask-item-priority it))))
           ((string-match "\\`file:\\(.+\\)\\'" tok)
            (let* ((q (downcase (string-trim (match-string 1 tok) "\"" "\"")))
                   ;; The name of a managed file selects that file only;
                   ;; anything else matches names by prefix.
                   (exact (cl-remove-if-not
                           (lambda (f) (equal q (downcase (org-supertask--file-label f))))
                           (org-supertask-db-files db)))
                   (labels (make-hash-table :test 'equal)))
              (if exact
                  (lambda (it) (member (org-supertask-item-file it) exact))
                (lambda (it)
                  (let* ((file (org-supertask-item-file it))
                         (label (or (gethash file labels)
                                    (puthash file (downcase (org-supertask--file-label file)) labels))))
                    (or (string-prefix-p q label)
                        (string-prefix-p q (downcase (file-name-nondirectory file)))))))))
           ((string-match "\\`is:\\(.+\\)\\'" tok)
            (org-supertask--is-pred (downcase (match-string 1 tok)) db))
           ((string-match "\\`\\(due\\|dl\\|d\\|deadline\\):\\(.*\\)\\'" tok)
            (org-supertask--date-pred 'due (match-string 2 tok)))
           ((string-match "\\`\\(sched\\|s\\|scheduled\\|t\\):\\(.*\\)\\'" tok)
            (org-supertask--date-pred 'sched (match-string 2 tok)))
           ((let ((case-fold-search nil)) (member tok (org-supertask-db-keywords db)))
            (lambda (it) (equal (org-supertask-item-todo it) tok)))
           (t (let ((q (downcase tok)))
                (lambda (it)
                  (or (string-search q (downcase (org-supertask-item-title it)))
                      (string-search q (downcase (org-supertask--group-label it)))
                      (cl-some (lambda (tag) (string-search q (downcase tag)))
                               (org-supertask-item-tags it)))))))))
    (if negate (lambda (it) (not (funcall pred it))) pred)))

(defun org-supertask--filter-predicate (filter db)
  "Return a predicate for FILTER, a string of tokens, using DB."
  (if (not (org-string-nw-p filter))
      #'always
    (let ((preds (mapcar (lambda (tok) (org-supertask--filter-token tok db))
                         (org-supertask--tokenize filter))))
      (lambda (it) (cl-every (lambda (p) (funcall p it)) preds)))))


;;;; Views

(defun org-supertask--view-name (view)
  "Return the name of VIEW."
  (pcase view
    ('projects "Projects") ('agenda "Agenda") ('states "States")
    ('priority "Priority") ('meetings "Meetings") ('list "List") ('done "Done")
    (_ (capitalize (symbol-name view)))))

(defun org-supertask--item-days (item)
  "Return the earliest date of ITEM as a day number, or nil."
  (let ((sd (org-supertask--date-days (org-supertask-item-sched item)))
        (dl (org-supertask--date-days (org-supertask-item-dead item))))
    (if (and sd dl) (min sd dl) (or sd dl))))

(defun org-supertask--item-minutes (item)
  "Return the time of day of the earliest date of ITEM, in minutes, or nil."
  (let* ((sd (org-supertask-item-sched item))
         (dl (org-supertask-item-dead item))
         (date (cond ((and sd dl) (if (<= (org-supertask--date-days sd)
                                          (org-supertask--date-days dl))
                                      sd dl))
                     (t (or sd dl))))
         (start (plist-get date :start)))
    (and start (org-supertask--hm-minutes start))))

(defun org-supertask--overdue-p (item)
  "Return non-nil when ITEM is late: its deadline, or its schedule, passed."
  (and (not (org-supertask-item-done item))
       (let ((today (org-today))
             (sd (org-supertask--date-days (org-supertask-item-sched item)))
             (dl (org-supertask--date-days (org-supertask-item-dead item))))
         (if dl (< dl today) (and sd (< sd today))))))

(defun org-supertask--date-bucket (item)
  "Return when ITEM is due, as the agenda groups it.
One of `done', `overdue', `today' (its earliest date is today, or a
past schedule with a deadline still ahead), `tomorrow', `week',
`later' and `nodate'.  The agenda, the counts of the title bar and
the is:today filter all use it."
  (cond ((org-supertask-item-done item) 'done)
        ((org-supertask--overdue-p item) 'overdue)
        (t (let ((d (org-supertask--item-days item))
                 (today (org-today)))
             (cond ((null d) 'nodate)
                   ((<= d today) 'today)
                   ((= d (1+ today)) 'tomorrow)
                   ((<= d (+ today 7)) 'week)
                   (t 'later))))))

(defun org-supertask--today-p (item)
  "Return non-nil when ITEM is for today, see `org-supertask--date-bucket'."
  (eq (org-supertask--date-bucket item) 'today))

(defun org-supertask--date< (a b)
  "Return non-nil when item A comes before item B by date."
  (let ((da (or (org-supertask--item-days a) most-positive-fixnum))
        (db (or (org-supertask--item-days b) most-positive-fixnum)))
    (if (/= da db) (< da db)
      (let ((ma (or (org-supertask--item-minutes a) 9999))
            (mb (or (org-supertask--item-minutes b) 9999)))
        (if (/= ma mb) (< ma mb)
          (let ((pa (org-supertask--priority-rank (org-supertask-item-priority a)))
                (pb (org-supertask--priority-rank (org-supertask-item-priority b))))
            (if (/= pa pb) (< pa pb)
              (< (org-supertask-item-index a) (org-supertask-item-index b)))))))))

(defun org-supertask--date> (a b)
  "Return non-nil when item A comes after item B by date."
  (org-supertask--date< b a))

(defun org-supertask--priority< (a b)
  "Return non-nil when item A comes before item B in todo.txt order."
  (let ((pa (org-supertask--priority-rank (org-supertask-item-priority a)))
        (pb (org-supertask--priority-rank (org-supertask-item-priority b))))
    (if (/= pa pb) (< pa pb) (org-supertask--date< a b))))

(defun org-supertask--closed> (a b)
  "Return non-nil when item A was closed after item B."
  (let ((ta (org-supertask-item-ctime a))
        (tb (org-supertask-item-ctime b)))
    (cond ((and ta tb (/= ta tb)) (> ta tb))
          ((and ta (not tb)) t)
          ((and tb (not ta)) nil)
          (t (< (org-supertask-item-index a) (org-supertask-item-index b))))))

(defun org-supertask--keyword-rank (keyword)
  "Return the position of KEYWORD among the keywords of the dashboard."
  (or (and keyword org-supertask--db
           (cl-position keyword (org-supertask-db-keywords org-supertask--db) :test #'equal))
      most-positive-fixnum))

(defun org-supertask--state< (a b)
  "Return non-nil when item A comes before item B by state."
  (let ((ra (org-supertask--keyword-rank (org-supertask-item-todo a)))
        (rb (org-supertask--keyword-rank (org-supertask-item-todo b))))
    (if (/= ra rb) (< ra rb) (org-supertask--priority< a b))))

(defun org-supertask--title< (a b)
  "Return non-nil when item A comes before item B by title."
  (let ((ta (downcase (org-supertask-item-title a)))
        (tb (downcase (org-supertask-item-title b))))
    (if (string= ta tb)
        (< (org-supertask-item-index a) (org-supertask-item-index b))
      (string< ta tb))))

(defun org-supertask--sort-items (items &optional default)
  "Return ITEMS in the order chosen with S.
With the `auto' order, sort them with DEFAULT, a predicate, or keep
them as they are."
  (let ((pred (pcase org-supertask--sort
                ('priority #'org-supertask--priority<)
                ('date #'org-supertask--date<)
                ('state #'org-supertask--state<)
                ('title #'org-supertask--title<)
                (_ default))))
    (if pred (sort (copy-sequence items) pred) items)))

(defun org-supertask--visible-items (db)
  "Return the items of DB passing the filter and the done setting.
The Done view shows the done entries only."
  (let ((pred (org-supertask--filter-predicate org-supertask--filter db))
        (done-view (eq org-supertask--view 'done))
        (show-done (or org-supertask--show-done
                       (org-supertask--filter-wants-done org-supertask--filter db))))
    (cl-remove-if-not (lambda (it)
                        (and (if done-view
                                 (org-supertask-item-done it)
                               (or show-done (not (org-supertask-item-done it))))
                             (funcall pred it)))
                      (org-supertask-db-items db))))

(defun org-supertask--groups-projects (db items)
  "Group ITEMS of DB by project and section."
  (let ((members (make-hash-table :test 'eq))
        (visible (make-hash-table :test 'eq))
        groups)
    (dolist (it items)
      (puthash it t visible)
      (unless (eq (org-supertask-item-type it) 'project)
        (push it (gethash (org-supertask-item-box it) members))))
    (dolist (box (org-supertask--sorted-boxes db))
      (let* ((its (org-supertask--sort-items (reverse (gethash box members))))
             (pitem (org-supertask-box-item box)))
        (when (or its
                  (and pitem (gethash pitem visible))
                  (and (org-supertask-box-special box)
                       (not (org-string-nw-p org-supertask--filter))))
          (push (org-supertask-group--create
                 :key (org-supertask-box-key box)
                 :kind (org-supertask-box-kind box)
                 :label (org-supertask-box-title box)
                 :color (if (eq (org-supertask-box-kind box) 'project) :project :accent)
                 :box box :item pitem :items its
                 ;; A line typed in the meetings section is a meeting.
                 :defaults (if (eq (org-supertask-box-special box) 'meetings)
                               (list :target box :type 'meeting)
                             (list :target box)))
                groups))))
    (nreverse groups)))

(defun org-supertask--groups-agenda (items)
  "Group ITEMS by date."
  (let ((table (make-hash-table :test 'eq)))
    (dolist (it items)
      (unless (and (eq (org-supertask-item-type it) 'project)
                   (null (org-supertask--item-days it)))
        (push it (gethash (org-supertask--date-bucket it) table))))
    (cl-loop for (bucket label color) in '((overdue "Overdue" :overdue) (today "Today" :today)
                                           (tomorrow "Tomorrow" :due) (week "Next 7 days" :accent)
                                           (later "Later" :accent) (nodate "No date" :dim)
                                           (done "Done" :done))
             for its = (gethash bucket table)
             when its
             collect (org-supertask-group--create
                      :key (format "agenda:%s" bucket) :kind 'virtual :label label :color color
                      :items (org-supertask--sort-items (nreverse its) #'org-supertask--date<)
                      :defaults (pcase bucket
                                  ('today (list :scheduled (org-supertask--today-date)))
                                  ('tomorrow (list :scheduled (org-supertask--today-date 1))))))))

(defun org-supertask--groups-states (db items)
  "Group ITEMS by TODO keyword, in the keyword order of DB."
  (let ((table (make-hash-table :test 'equal))
        (order (org-supertask-db-keywords db))
        groups)
    (dolist (it items) (push it (gethash (org-supertask-item-todo it) table)))
    (dolist (it items)
      (let ((kw (org-supertask-item-todo it)))
        (unless (member kw order) (setq order (append order (list kw))))))
    (dolist (kw order)
      (when-let* ((its (gethash kw table)))
        (let ((done (and kw (member kw (org-supertask-db-done-keywords db)) t)))
          (push (org-supertask-group--create
                 :key (concat "state:" (or kw "-")) :kind 'virtual
                 :label (or kw "No state")
                 :color (if kw (list 'keyword kw done) :dim)
                 :items (org-supertask--sort-items (nreverse its))
                 :defaults (and kw (list :state kw)))
                groups))))
    (nreverse groups)))

(defun org-supertask--groups-priority (items)
  "Group ITEMS by priority."
  (let (groups)
    (dolist (p (append (org-supertask--priorities) '(nil)))
      (when-let* ((its (cl-remove-if-not
                        (lambda (it) (and (not (eq (org-supertask-item-type it) 'project))
                                          (eql (org-supertask-item-priority it) p)))
                        items)))
        (push (org-supertask-group--create
               :key (format "priority:%s" p) :kind 'virtual
               :label (if p (format "Priority %c · %s" p (org-supertask--priority-label p))
                        "No priority")
               :color (if p (list 'priority p) :dim)
               :items (org-supertask--sort-items its #'org-supertask--date<)
               :defaults (list :priority p))
              groups)))
    (nreverse groups)))

(defun org-supertask--groups-meetings (items)
  "Group the meetings of ITEMS by date."
  (let ((today (org-today))
        (table (make-hash-table :test 'eq)))
    (dolist (it items)
      (when (eq (org-supertask-item-type it) 'meeting)
        (let* ((d (org-supertask--item-days it))
               (bucket (cond ((org-supertask-item-done it) 'done)
                             ((null d) 'nodate)
                             ((= d today) 'today)
                             ((> d today) 'upcoming)
                             (t 'past))))
          (push it (gethash bucket table)))))
    (cl-loop for (bucket label color) in '((today "Today" :today) (upcoming "Upcoming" :accent)
                                           (past "Past, not closed" :due)
                                           (nodate "Not scheduled" :dim) (done "Done" :done))
             for its = (gethash bucket table)
             when its
             collect (org-supertask-group--create
                      :key (format "meetings:%s" bucket) :kind 'virtual :label label :color color
                      :items (org-supertask--sort-items
                              (nreverse its) (if (memq bucket '(past done))
                                                 #'org-supertask--date>
                                               #'org-supertask--date<))
                      :defaults (list :type 'meeting)))))

(defun org-supertask--groups-list (items)
  "Return ITEMS as one flat group in todo.txt order."
  (when-let* ((its (org-supertask--sort-items
                    (cl-remove-if (lambda (it) (eq (org-supertask-item-type it) 'project)) items)
                    #'org-supertask--priority<)))
    (list (org-supertask-group--create
           :key "list" :kind 'flat :label "Everything" :color :accent :items its))))

(defun org-supertask--groups-done (items)
  "Group the done ITEMS by the month they were closed, the latest first."
  (let ((table (make-hash-table :test 'equal))
        keys)
    (dolist (it items)
      (let* ((closed (org-supertask-item-cdate it))
             (key (if closed
                      (pcase-let ((`(,y ,m ,_) (plist-get closed :date))) (format "%04d-%02d" y m))
                    "none")))
        (unless (gethash key table) (push key keys))
        (push it (gethash key table))))
    (mapcar (lambda (key)
              (org-supertask-group--create
               :key (concat "done:" key) :kind 'virtual
               :label (if (equal key "none")
                          "No closing date"
                        (format "%s %s"
                                (aref calendar-month-name-array
                                      (1- (string-to-number (substring key 5))))
                                (substring key 0 4)))
               :color (if (equal key "none") :dim :accent)
               :items (org-supertask--sort-items (nreverse (gethash key table))
                                                 #'org-supertask--closed>)))
            (sort keys (lambda (a b) (cond ((equal a "none") nil)
                                           ((equal b "none") t)
                                           (t (string> a b))))))))

(defun org-supertask--groups (db items)
  "Return the groups of the current view for ITEMS of DB."
  (pcase org-supertask--view
    ('agenda (org-supertask--groups-agenda items))
    ('states (org-supertask--groups-states db items))
    ('priority (org-supertask--groups-priority items))
    ('meetings (org-supertask--groups-meetings items))
    ('list (org-supertask--groups-list items))
    ('done (org-supertask--groups-done items))
    (_ (org-supertask--groups-projects db items))))


;;;; Rendering: themes and colors

(defconst org-supertask--base-palette
  '(:bg "#1a1d23" :panel "#1f232b" :border "#2a2f38" :fg "#c8ccd4" :dim "#6b7280"
    :accent "#8aa9c9" :cursor "#3a4150" :selection "#2f3947" :statusbar "#252a33"
    :status-fg "#a8b0bc" :mode-fg "#1a1d23" :mode-bg "#8aa9c9"
    :pri-a "#e07a7a" :pri-b "#d4b06a" :pri-c "#7aa67a" :pri-other "#9a8fc4"
    :project "#7fb3a8" :context "#c89a6e" :due "#d4b06a" :overdue "#e07a7a"
    :today "#e07a7a" :done "#5a6270" :matched "#d4b06a")
  "Colors used when a theme lacks one.")

(defun org-supertask--theme-name ()
  "Return the name of the theme in use."
  (or org-supertask--current-theme org-supertask-theme))

(defun org-supertask--theme-names ()
  "Return the names of the themes T cycles through."
  (append (mapcar #'car org-supertask-themes) '(emacs)))

(defun org-supertask--usable-color (color)
  "Return COLOR when it is a usable color name, else nil."
  (and (stringp color) (not (string-prefix-p "unspecified" color)) color))

(defun org-supertask--emacs-palette ()
  "Return a palette taken from the faces of the current Emacs theme."
  (let* ((fg (lambda (face) (and (facep face)
                                 (org-supertask--usable-color (face-foreground face nil t)))))
         (bg (lambda (face) (and (facep face)
                                 (org-supertask--usable-color (face-background face nil t)))))
         (palette
          (list :bg (funcall bg 'default)
                :panel (or (funcall bg 'solaire-default-face) (funcall bg 'mode-line-inactive)
                           (funcall bg 'fringe))
                :border (or (funcall fg 'vertical-border) (funcall fg 'shadow))
                :fg (funcall fg 'default)
                :dim (funcall fg 'shadow)
                :accent (funcall fg 'font-lock-keyword-face)
                :cursor (or (funcall bg 'hl-line) (funcall bg 'region))
                :selection (funcall bg 'region)
                :statusbar (funcall bg 'mode-line)
                :status-fg (funcall fg 'mode-line)
                :mode-fg (funcall bg 'default)
                :mode-bg (funcall fg 'font-lock-keyword-face)
                :pri-a (funcall fg 'error) :pri-b (funcall fg 'warning)
                :pri-c (funcall fg 'success) :pri-other (funcall fg 'font-lock-constant-face)
                :project (funcall fg 'font-lock-type-face)
                :context (or (funcall fg 'org-tag) (funcall fg 'font-lock-variable-name-face))
                :due (funcall fg 'warning) :overdue (funcall fg 'error) :today (funcall fg 'error)
                :done (funcall fg 'shadow) :matched (funcall fg 'warning))))
    (cl-loop for (key value) on palette by #'cddr
             nconc (list key (or value (plist-get org-supertask--base-palette key))))))

(defun org-supertask--theme-palette ()
  "Return the palette of the theme in use."
  (let ((name (org-supertask--theme-name)))
    (if (eq name 'emacs)
        (org-supertask--emacs-palette)
      (or (cdr (assq name org-supertask-themes))
          (cdr (car org-supertask-themes))
          org-supertask--base-palette))))

(defun org-supertask--c (key)
  "Return the color KEY of the palette being drawn."
  (or (plist-get org-supertask--palette key)
      (plist-get org-supertask--base-palette key)
      "#888888"))

(defun org-supertask--face-fg (face)
  "Return the foreground color of FACE, a face name or an anonymous face."
  (cond ((null face) nil)
        ((symbolp face)
         (and (facep face) (org-supertask--usable-color (face-foreground face nil t))))
        ((and (consp face) (keywordp (car face)))
         (or (plist-get face :foreground)
             (let ((inherit (plist-get face :inherit)))
               (cl-some #'org-supertask--face-fg (if (listp inherit) inherit (list inherit))))))
        ((consp face) (cl-some #'org-supertask--face-fg face))))

(defun org-supertask--keyword-color (keyword done)
  "Return the color of KEYWORD, a done keyword when DONE is non-nil."
  (or (and org-supertask-use-org-faces keyword (assoc keyword org-todo-keyword-faces)
           (org-supertask--face-fg (org-supertask--todo-face keyword done)))
      (let ((spec (cdr (assoc keyword org-supertask-keyword-colors))))
        (cond ((keywordp spec) (org-supertask--c spec))
              ((stringp spec) spec)))
      (cond (done (org-supertask--c :done))
            ((member keyword org-supertask-project-keywords) (org-supertask--c :project))
            ((member keyword org-supertask-meeting-keywords) (org-supertask--c :context))
            (t (org-supertask--c :accent)))))

(defun org-supertask--priority-color (priority)
  "Return the color of PRIORITY, a character."
  (or (and org-supertask-use-org-faces (assq priority org-priority-faces)
           (org-supertask--face-fg (org-get-priority-face priority)))
      (org-supertask--c (pcase priority (?A :pri-a) (?B :pri-b) (?C :pri-c) (_ :pri-other)))))

(defun org-supertask--color (spec)
  "Return the color SPEC stands for.
SPEC is a palette key, a color, (keyword KEYWORD DONE) or (priority P)."
  (pcase spec
    ((pred keywordp) (org-supertask--c spec))
    ((pred stringp) spec)
    (`(keyword ,kw ,done) (org-supertask--keyword-color kw done))
    (`(priority ,p) (org-supertask--priority-color p))
    (_ (org-supertask--c :fg))))

(defun org-supertask--t (text color &rest attributes)
  "Return TEXT in COLOR, a color spec, with more face ATTRIBUTES."
  (propertize text 'face `(:foreground ,(org-supertask--color color) ,@attributes)))

(defun org-supertask--fit (string width)
  "Return STRING cut or padded with spaces to exactly WIDTH columns."
  (if (<= width 0)
      ""
    (let ((w (string-width string)))
      (cond ((= w width) string)
            ((< w width) (concat string (make-string (- width w) ?\s)))
            (t (truncate-string-to-width string width nil ?\s "…"))))))

(defun org-supertask--paint (string background)
  "Return a copy of STRING drawn over the BACKGROUND color.
Parts of STRING with a background of their own keep it."
  (let ((s (copy-sequence string)))
    (add-face-text-property 0 (length s) (list :background background) t s)
    s))

(defun org-supertask--splice (line column piece)
  "Return LINE with PIECE drawn over it from COLUMN."
  (let ((width (string-width line))
        (end (+ column (string-width piece))))
    (concat (truncate-string-to-width line column nil ?\s)
            piece
            (if (< end width) (truncate-string-to-width line width end ?\s) ""))))

(defun org-supertask--wrap (text width)
  "Return TEXT, a string with properties, cut in lines of WIDTH columns.
Lines are broken at spaces when possible."
  (let ((width (max 1 width))
        lines)
    (dolist (para (split-string (or text "") "\n"))
      (if (string-empty-p (string-trim para))
          (push "" lines)
        (let ((line ""))
          (dolist (word (split-string para " +" t))
            (cond ((string-empty-p line) (setq line word))
                  ((<= (+ (string-width line) 1 (string-width word)) width)
                   (setq line (concat line " " word)))
                  (t (push line lines) (setq line word)))
            (while (> (string-width line) width)
              (let* ((head (truncate-string-to-width line width))
                     (n (max 1 (length head))))
                (push (substring line 0 n) lines)
                (setq line (substring line n)))))
          (push line lines))))
    (nreverse lines)))

(defun org-supertask--escape-% (string)
  "Return STRING with each % doubled, keeping its properties.
Header and mode lines read % as the start of a construct."
  (let ((start 0) parts i)
    (while (setq i (string-search "%" string start))
      (push (substring string start (1+ i)) parts)
      (push (substring string i (1+ i)) parts)
      (setq start (1+ i)))
    (push (substring string start) parts)
    (apply #'concat (nreverse parts))))


;;;; Rendering: layout and rows

(defvar org-supertask--test-size nil
  "When non-nil, (WIDTH . HEIGHT) used instead of the window size.")

(defun org-supertask--window ()
  "Return a window showing the dashboard, preferably the selected one."
  (let ((win (get-buffer-window (current-buffer))))
    (and (window-live-p win) win)))

(defun org-supertask--size (&optional window)
  "Return (WIDTH . HEIGHT) of the dashboard drawn in WINDOW."
  (let ((win (or window (org-supertask--window))))
    (cond (org-supertask--test-size org-supertask--test-size)
          (win (cons (max 40 (1- (window-max-chars-per-line win)))
                     (max 6 (window-body-height win))))
          (t (cons org-supertask--fallback-width 40)))))

(defun org-supertask--no-entries-p ()
  "Return non-nil when the managed files hold no entry at all."
  (and org-supertask--db (null (org-supertask-db-items org-supertask--db))))

(defun org-supertask--geometry ()
  "Return the layout of the dashboard.
A plist: :width and :height of the panes area, :sw, :lw and :dw the
widths of the FILTERS, list and DETAIL panes."
  (pcase-let* ((`(,width . ,height) (org-supertask--size))
               (empty (org-supertask--no-entries-p))
               (sw (if (and org-supertask--sidebar-p (not empty))
                       (min org-supertask-sidebar-width (/ width 3))
                     0))
               (dw (if (and org-supertask--detail-p (not empty))
                       (min org-supertask-detail-width (/ width 3))
                     0)))
    (when (< (- width sw dw) org-supertask--min-list-width) (setq dw 0))
    (when (< (- width sw dw) org-supertask--min-list-width) (setq sw 0))
    (list :width width :height height :sw sw :dw dw :lw (- width sw dw))))

(defun org-supertask--row (index)
  "Return the row at INDEX, or nil."
  (and (integerp index) (>= index 0) (< index (length org-supertask--rows))
       (aref org-supertask--rows index)))

(defun org-supertask--current-row ()
  "Return the selected row, or nil."
  (org-supertask--row org-supertask--cursor))

(defun org-supertask--find-row (key)
  "Return the index of the row whose key is KEY, or nil."
  (and key (cl-position key org-supertask--rows :key #'org-supertask-row-key :test #'equal)))

(defun org-supertask--group-collapsed-p (group)
  "Return non-nil when GROUP is folded."
  (member (org-supertask-group-key group) org-supertask--collapsed))

(defun org-supertask--row-stop-p (row)
  "Return non-nil when the cursor can stop on ROW.
Entries are stops; a group header is a stop when it is a project,
when the group is folded or when it is empty."
  (and row
       (pcase (org-supertask-row-kind row)
         ('item t)
         ('group (let ((g (org-supertask-row-group row)))
                   (or (org-supertask-group-item g)
                       (org-supertask--group-collapsed-p g)
                       (null (org-supertask-group-items g)))))
         (_ nil))))

(defun org-supertask--build-rows (groups)
  "Return the rows of the list for GROUPS, as a vector."
  (let ((rows nil) (n 0) (first t))
    (dolist (g groups)
      (unless (eq (org-supertask-group-kind g) 'flat)
        (when (and (not first) (eq org-supertask--density 'comfortable))
          (push (org-supertask-row--create :kind 'blank) rows))
        (push (org-supertask-row--create :kind 'group :group g
                                         :key (concat "group:" (org-supertask-group-key g)))
              rows))
      (setq first nil)
      (unless (org-supertask--group-collapsed-p g)
        (dolist (it (org-supertask-group-items g))
          (push (org-supertask-row--create :kind 'item :group g :item it
                                           :key (org-supertask-item-key it)
                                           :number (cl-incf n))
                rows))))
    (vconcat (nreverse rows))))

(defun org-supertask--compute-stats (db)
  "Return the counters of DB shown in the bars."
  (let ((open 0) (overdue 0) (today 0))
    (dolist (it (org-supertask-db-items db))
      (unless (or (org-supertask-item-done it) (eq (org-supertask-item-type it) 'project))
        (cl-incf open)
        (cond ((org-supertask--overdue-p it) (cl-incf overdue))
              ((org-supertask--today-p it) (cl-incf today)))))
    (list :open open :overdue overdue :today today)))

(defun org-supertask--compute-sidebar (db)
  "Return the sections of the FILTERS pane for DB.
Each section is (TITLE COLOR ENTRIES), each entry (LABEL COUNT TOKEN
COLOR) where TOKEN is the filter it stands for."
  (let ((box-count (make-hash-table :test 'eq))
        (tag-count (make-hash-table :test 'equal))
        (state-count (make-hash-table :test 'equal))
        (file-count (make-hash-table :test 'equal))
        sections)
    (dolist (it (org-supertask-db-items db))
      (when-let* ((kw (org-supertask-item-todo it)))
        (cl-incf (gethash kw state-count 0)))
      (unless (or (org-supertask-item-done it) (eq (org-supertask-item-type it) 'project))
        (cl-incf (gethash (org-supertask-item-box it) box-count 0))
        (dolist (tag (org-supertask-item-tags it)) (cl-incf (gethash tag tag-count 0)))
        (cl-incf (gethash (org-supertask-item-file it) file-count 0))))
    (let ((entries nil)
          (seen (make-hash-table :test 'equal)))
      (dolist (box (org-supertask--sorted-boxes db))
        (let* ((n (gethash box box-count 0))
               (kind (org-supertask-box-kind box))
               (project (org-supertask-box-item box)))
          ;; Open projects are listed even without open entries, so that
          ;; they can be selected; sections such as Inbox when they have
          ;; entries.
          (when (and (not (eq kind 'file))
                     (or (> n 0)
                         (and (eq kind 'project) project (not (org-supertask-item-done project)))))
            (let* ((title (org-supertask-box-title box))
                   (key (org-supertask--norm title))
                   (entry (gethash key seen)))
              (if entry
                  ;; Projects of the same name are one line: selecting
                  ;; the name shows them all.
                  (setf (nth 1 entry) (+ (nth 1 entry) n))
                (setq entry (list (concat "+" title) n
                                  (concat "+" (replace-regexp-in-string "[ \t]+" "-" title))
                                  :project))
                (puthash key entry seen)
                (push entry entries))))))
      (when entries
        (push (list "PROJECTS" :project (cl-stable-sort (nreverse entries) #'> :key #'cadr))
              sections)))
    (let (entries)
      (maphash (lambda (tag n) (push (list (concat "@" tag) n (concat "@" tag) :context) entries))
               tag-count)
      (when entries
        (push (list "TAGS" :context
                    (sort entries (lambda (a b) (if (= (cadr a) (cadr b))
                                                    (string< (car a) (car b))
                                                  (> (cadr a) (cadr b))))))
              sections)))
    (let (entries)
      (dolist (kw (org-supertask-db-keywords db))
        (let ((n (gethash kw state-count 0)))
          (when (> n 0)
            (push (list kw n kw (list 'keyword kw (and (member kw (org-supertask-db-done-keywords db)) t)))
                  entries))))
      (when entries (push (list "STATES" :accent (nreverse entries)) sections)))
    (when (cdr (org-supertask-db-files db))
      (push (list "FILES" :accent
                  (mapcar (lambda (file)
                            (let ((label (org-supertask--file-label file)))
                              (list label (gethash file file-count 0)
                                    (concat "file:" (if (string-match-p "[ \t]" label)
                                                        (format "\"%s\"" label)
                                                      label))
                                    :fg)))
                          (org-supertask-db-files db)))
            sections))
    (nreverse sections)))

(defun org-supertask--state-width (items)
  "Return the width of the state column for ITEMS."
  (apply #'max 0 (mapcar (lambda (it) (string-width (or (org-supertask-item-todo it) ""))) items)))

(defun org-supertask--rebuild ()
  "Compute the groups and rows of the list from the database."
  (let* ((db (or org-supertask--db (progn (org-supertask--rescan) org-supertask--db)))
         (items (org-supertask--visible-items db))
         (groups (org-supertask--groups db items)))
    (setq org-supertask--groups-cache groups
          org-supertask--stats (plist-put (org-supertask--compute-stats db) :shown (length items)))
    (org-supertask--rebuild-rows)))

(defun org-supertask--rebuild-rows ()
  "Compute the rows of the list from the groups."
  (setq org-supertask--rows (org-supertask--build-rows org-supertask--groups-cache))
  (let ((items (cl-loop for row across org-supertask--rows
                        when (eq (org-supertask-row-kind row) 'item)
                        collect (org-supertask-row-item row))))
    (setq org-supertask--metrics
          (cons (length (number-to-string (max 1 (length items))))
                (if (eq org-supertask--view 'states) 0 (org-supertask--state-width items)))))
  (when (and org-supertask--anchor (not (org-supertask--find-row org-supertask--anchor)))
    (org-supertask--select-off)))

(defun org-supertask--fix-cursor (&optional direction)
  "Put the cursor on a stop, looking in DIRECTION (1 or -1) first."
  (let ((n (length org-supertask--rows))
        (dir (or direction 1)))
    (setq org-supertask--cursor (max 0 (min org-supertask--cursor (1- n))))
    (unless (or (zerop n) (org-supertask--row-stop-p (org-supertask--current-row)))
      (let ((found nil))
        (dolist (d (list dir (- dir)))
          (unless found
            (let ((i (+ org-supertask--cursor d)))
              (while (and (not found) (>= i 0) (< i n))
                (when (org-supertask--row-stop-p (aref org-supertask--rows i))
                  (setq found i))
                (setq i (+ i d))))))
        (when found (setq org-supertask--cursor found))))))

(defun org-supertask--render (&optional focus key)
  "Rebuild the list and draw the dashboard.
FOCUS, a marker, or KEY, a row key, tells which line to select;
otherwise the selection stays on the same entry."
  (let* ((row (org-supertask--current-row))
         (old-key (and row (org-supertask-row-key row)))
         (old-index org-supertask--cursor)
         (fresh (zerop (length org-supertask--rows)))
         (db (or org-supertask--db (progn (org-supertask--rescan) org-supertask--db)))
         (focus-key (and (markerp focus) (marker-buffer focus)
                         (org-supertask--key-for-marker db focus))))
    (org-supertask--rebuild)
    ;; The entry to show must not stay in a folded group.
    (when focus-key
      (dolist (g org-supertask--groups-cache)
        (when (and (org-supertask--group-collapsed-p g)
                   (cl-find focus-key (org-supertask-group-items g)
                            :key #'org-supertask-item-key :test #'equal))
          (setq org-supertask--collapsed (delete (org-supertask-group-key g)
                                                 (copy-sequence org-supertask--collapsed)))
          (org-supertask--rebuild-rows))))
    (setq org-supertask--cursor
          (or (and focus-key (or (org-supertask--find-row focus-key)
                                 (org-supertask--find-row (concat "group:" focus-key))))
              (and key (org-supertask--find-row key))
              (and old-key (org-supertask--find-row old-key))
              ;; At first, select the first entry rather than a header.
              (and fresh (cl-position 'item org-supertask--rows :key #'org-supertask-row-kind))
              old-index
              0))
    (org-supertask--fix-cursor)
    (org-supertask--draw)))


;;;; Rendering: the panes

(defun org-supertask--date-token (date)
  "Return DATE written as in a todo.txt line."
  (if (eq org-supertask-date-style 'relative)
      (replace-regexp-in-string " " "@" (org-supertask--relative-date date))
    (pcase-let ((`(,y ,m ,d) (plist-get date :date)))
      (concat (format "%04d-%02d-%02d" y m d)
              (when-let* ((s (plist-get date :start)))
                (concat "@" s (when-let* ((e (plist-get date :end))) (concat "-" e))))))))

(defun org-supertask--date-color (date kind done)
  "Return the color of DATE, of KIND `scheduled' or `deadline'.
DONE non-nil means the entry is done."
  (let ((diff (- (org-supertask--date-days date) (org-today))))
    (cond (done :done)
          ((eq kind 'deadline)
           (cond ((< diff 0) :overdue) ((= diff 0) :today) ((<= diff 3) :due) (t :dim)))
          ((< diff 0) :due)
          ((= diff 0) :today)
          (t :dim))))

(defun org-supertask--priority-cell (priority done)
  "Return the priority column for PRIORITY; DONE dims it."
  (let* ((style org-supertask-priority-style)
         (lw (org-supertask--priority-width))
         (text (cond ((null priority)
                      (pcase style ('label (make-string lw ?\s))
                        ('both (make-string (+ 4 lw) ?\s)) (_ "   ")))
                     ((eq style 'label) (string-pad (org-supertask--priority-label priority) lw))
                     ((eq style 'both) (format "(%c) %s" priority
                                               (string-pad (org-supertask--priority-label priority) lw)))
                     (t (format "(%c)" priority)))))
    (concat (if priority
                (org-supertask--t text (if done :done (list 'priority priority)) :weight 'bold)
              text)
            " ")))

(defun org-supertask--item-tokens (item)
  "Return the colored tokens shown after the title of ITEM."
  (let* ((done (org-supertask-item-done item))
         (meeting (eq (org-supertask-item-type item) 'meeting))
         (clock (org-supertask-item-clock item))
         (effort (org-supertask-item-effort item))
         tokens)
    (when (and (not (eq org-supertask--view 'projects)) (org-supertask--project-ref item))
      (push (org-supertask--t (org-supertask--project-ref item) (if done :done :project)) tokens))
    (dolist (tag (org-supertask-item-local-tags item))
      (push (org-supertask--t (concat "@" tag) (if done :done :context)) tokens))
    (when-let* ((s (org-supertask-item-sched item)))
      (push (org-supertask--t (concat (if meeting "at:" "sched:") (org-supertask--date-token s))
                              (org-supertask--date-color s 'scheduled done))
            tokens))
    (when-let* ((d (org-supertask-item-dead item)))
      (push (org-supertask--t (concat "due:" (org-supertask--date-token d))
                              (org-supertask--date-color d 'deadline done))
            tokens))
    (when-let* ((c (and done (org-supertask-item-cdate item))))
      (push (org-supertask--t (concat "closed:" (org-supertask--date-token
                                                 (plist-put (copy-sequence c) :start nil)))
                              :done)
            tokens))
    (when-let* ((r (org-supertask-item-repeat item)))
      (push (org-supertask--t (concat "rec:" r) :dim) tokens))
    (when (or (> clock 0) effort (org-supertask-item-clocking item))
      (push (org-supertask--t (format "[%s%s]" (org-duration-from-minutes clock 'h:mm)
                                      (if effort (concat "/" effort) ""))
                              (if (org-supertask-item-clocking item) :today :dim))
            tokens))
    (when (org-supertask-item-desc item)
      (push (org-supertask--t "¶" :dim) tokens))
    (nreverse tokens)))

(defun org-supertask--item-row-text (row cursor selected)
  "Return the line of the item ROW; CURSOR and SELECTED mark its state."
  (let* ((it (org-supertask-row-item row))
         (done (org-supertask-item-done it))
         (nw (car org-supertask--metrics))
         (sw (cdr org-supertask--metrics))
         (todo (or (org-supertask-item-todo it) "")))
    (concat
     " "
     (if org-supertask--line-numbers
         (concat (org-supertask--t (string-pad (number-to-string (org-supertask-row-number row)) nw nil t)
                                   :dim)
                 " ")
       "")
     (cond (cursor (org-supertask--t "▸" (if (eq org-supertask--focus 'list) :accent :dim)))
           ((org-supertask-item-clocking it) (org-supertask--t "●" :today))
           (selected (org-supertask--t "•" :accent))
           (t " "))
     " "
     (if (and (eq org-supertask--view 'projects) (eq org-supertask--sort 'auto))
         (make-string (* 2 (org-supertask-item-depth it)) ?\s)
       "")
     (if (> sw 0)
         (concat (org-supertask--t (string-pad todo sw) (list 'keyword todo done) :weight 'bold) " ")
       "")
     (org-supertask--priority-cell (org-supertask-item-priority it) done)
     (org-supertask--t (org-supertask-item-title it) (if done :done :fg))
     (mapconcat (lambda (tok) (concat " " tok)) (org-supertask--item-tokens it) ""))))

(defun org-supertask--group-row-text (row cursor width)
  "Return the header line of the group ROW, WIDTH columns wide.
CURSOR non-nil means the line is selected."
  (let* ((g (org-supertask-row-group row))
         (kind (org-supertask-group-kind g))
         (item (org-supertask-group-item g))
         (box (org-supertask-group-box g))
         (todo (and item (org-supertask-item-todo item)))
         (left (concat
                (if cursor (org-supertask--t "▸" (if (eq org-supertask--focus 'list) :accent :dim)) " ")
                (if (eq kind 'project)
                    (org-supertask--t (concat "+" (org-supertask-group-label g))
                                      (org-supertask-group-color g) :weight 'bold)
                  (org-supertask--t (upcase (org-supertask-group-label g))
                                    (org-supertask-group-color g) :weight 'bold))
                "  "
                (org-supertask--t (if (and box (eq kind 'project))
                                      (format "%d/%d" (org-supertask-box-done box)
                                              (org-supertask-box-count box))
                                    (number-to-string (length (org-supertask-group-items g))))
                                  :dim)
                (when (org-supertask--group-collapsed-p g) (org-supertask--t "  folded" :dim))
                (when (and todo (not (member todo org-supertask-project-keywords)))
                  (concat "  " (org-supertask--t todo (list 'keyword todo (org-supertask-item-done item))
                                                 :weight 'bold)))
                (when-let* ((p (and item (org-supertask-item-priority item))))
                  (concat "  " (org-supertask--t (format "(%c)" p) (list 'priority p) :weight 'bold)))
                "  "))
         (rule (max 0 (- width (string-width left) 1))))
    (concat left (org-supertask--t (make-string rule ?─) :border))))

(defun org-supertask--selection-range ()
  "Return (FIRST . LAST), the rows of the multi-selection, or nil."
  (when-let* ((a (and org-supertask--anchor (org-supertask--find-row org-supertask--anchor))))
    (cons (min a org-supertask--cursor) (max a org-supertask--cursor))))

(defun org-supertask--scroll-to-cursor (height)
  "Move the viewport of HEIGHT rows to show the cursor."
  (let* ((n (length org-supertask--rows))
         (margin (min org-supertask-scroll-margin (/ (max 0 (1- height)) 2))))
    (when (< org-supertask--cursor (+ org-supertask--top margin))
      (setq org-supertask--top (- org-supertask--cursor margin)))
    (when (> org-supertask--cursor (- (+ org-supertask--top height) 1 margin))
      (setq org-supertask--top (+ (- org-supertask--cursor height) 1 margin)))
    (setq org-supertask--top (max 0 (min org-supertask--top (max 0 (- n height)))))))

(defun org-supertask--empty-list-lines ()
  "Return the lines shown in the list when no entry is visible."
  (let ((key (lambda (k desc) (concat "    " (org-supertask--t (string-pad k 4) :context)
                                      (org-supertask--t desc :fg)))))
    (append
     (list "")
     (cond
      ((org-string-nw-p org-supertask--filter)
       (list (org-supertask--t (format "  nothing matches \"%s\"" org-supertask--filter) :dim)
             ""
             (funcall key "/" "change the filter")
             (funcall key "F" "clear the filter")))
      ((eq org-supertask--view 'done)
       (list (org-supertask--t "  no completed entries yet" :dim)))
      (t
       (list (org-supertask--t (format "  nothing in the %s view"
                                       (downcase (org-supertask--view-name org-supertask--view)))
                               :dim)
             ""
             (funcall key "a" "add a task")
             (funcall key "gt" "next view")
             (funcall key "zh" "show done entries")))))))

(defun org-supertask--list-lines (width height)
  "Return HEIGHT lines of the list pane, WIDTH columns wide."
  (let* ((rows org-supertask--rows)
         (n (length rows))
         (range (org-supertask--selection-range))
         (bg (org-supertask--c :bg))
         (empty (and (zerop n) (org-supertask--empty-list-lines)))
         lines)
    (dotimes (r height)
      (let* ((i (+ org-supertask--top r))
             (row (and (< i n) (aref rows i)))
             (cursor (and row (= i org-supertask--cursor)))
             (selected (and range (<= (car range) i (cdr range))))
             (text (cond ((null row) (or (nth r empty) ""))
                         ((eq (org-supertask-row-kind row) 'item)
                          (org-supertask--item-row-text row cursor selected))
                         ((eq (org-supertask-row-kind row) 'group)
                          (org-supertask--group-row-text row cursor width))
                         (t "")))
             (line (org-supertask--paint
                    (org-supertask--fit text width)
                    ;; With the focus in another pane, the selected line
                    ;; stays visible, dimmer.
                    (cond (cursor (org-supertask--c (if (eq org-supertask--focus 'list) :cursor :selection)))
                          (selected (org-supertask--c :selection))
                          (t bg)))))
        (when (and row (memq (org-supertask-row-kind row) '(item group)))
          (add-text-properties 0 (length line)
                               (list 'org-supertask-row i
                                     'mouse-face (list :background (org-supertask--c :selection)))
                               line))
        (push line lines)))
    (nreverse lines)))

(defun org-supertask--token-active-p (token)
  "Return non-nil when what TOKEN stands for is part of the filter."
  (let ((case-fold-search t))
    (cl-some
     (lambda (tok)
       (cond ((and (string-prefix-p "+" token) (string-prefix-p "+" tok))
              (let ((q (org-supertask--norm (substring tok 1))))
                (org-supertask--project-query-match-p
                 q (substring token 1) (org-supertask--project-name-p q org-supertask--db))))
             ((and (string-prefix-p "@" token) (string-match "\\`[@:]\\([^:]+\\)" tok))
              (string-prefix-p (downcase (match-string 1 tok)) (downcase (substring token 1))))
             ((string-prefix-p "file:" token)
              (equal (downcase tok) (downcase token)))
             ;; A state: KEYWORD, or is:keyword when that is not a
             ;; filter of its own such as is:done.
             (t (or (equal tok token)
                    (and (eq (org-supertask--token-kind tok) 'state)
                         (equal (downcase tok) (concat "is:" (downcase token))))))))
     (org-supertask--tokenize (or org-supertask--filter "")))))

(defun org-supertask--pane-kind-p (token)
  "Return non-nil when TOKEN is of a kind listed in the FILTERS pane.
These are projects, tags, states and files."
  (memq (org-supertask--token-kind token) '(project tag state file)))

(defun org-supertask--selection-active-p ()
  "Return non-nil when something selected in the FILTERS pane filters the list."
  (cl-some #'org-supertask--pane-kind-p (org-supertask--tokenize (or org-supertask--filter ""))))

(defun org-supertask--side-tokens ()
  "Return the tokens of the lines of the FILTERS pane, in their order.
The symbol `clear' stands for the Clear selection line, first when
something is selected."
  (append (and (org-supertask--selection-active-p) '(clear))
          (cl-loop for (_title _color entries) in org-supertask--sidebar-data
                   append (mapcar (lambda (entry) (nth 2 entry)) entries))))

(defun org-supertask--side-fix-cursor ()
  "Put the cursor of the FILTERS pane on one of its lines; return the index.
A cursor on a line that is gone goes to the first selected line, or
to the first line after Clear selection."
  (let* ((tokens (org-supertask--side-tokens))
         (index (cl-position org-supertask--side-token tokens :test #'equal)))
    (unless index
      (setq index (or (cl-position-if (lambda (tok) (and (stringp tok) (org-supertask--token-active-p tok)))
                                      tokens)
                      (cl-position-if #'stringp tokens)
                      0)
            org-supertask--side-token (nth index tokens)))
    index))

(defun org-supertask--side-entry-line (label count token color width cursor)
  "Return the FILTERS line of the entry LABEL, with COUNT, WIDTH wide.
TOKEN is the filter it stands for and COLOR the color of LABEL.  The
selected entries are marked with ▸, the keyboard CURSOR with ▌."
  (let* ((active (org-supertask--token-active-p token))
         (num (number-to-string count))
         (name-w (max 1 (- width 3 (string-width num) 2)))
         (line (org-supertask--fit
                (concat (if cursor (org-supertask--t "▌" :accent) " ")
                        (if active (org-supertask--t "▸" :accent) " ")
                        " "
                        (org-supertask--fit (org-supertask--t label color :weight (if active 'bold 'normal))
                                            name-w)
                        " " (org-supertask--t num :dim))
                width)))
    (when (or cursor active)
      (setq line (org-supertask--paint line (org-supertask--c (if cursor :cursor :selection)))))
    (propertize line 'org-supertask-token token
                'mouse-face (list :background (org-supertask--c :selection)))))

(defun org-supertask--side-clear-line (width cursor)
  "Return the Clear selection line of the FILTERS pane, WIDTH wide.
CURSOR non-nil means the keyboard cursor is on it."
  (let ((line (org-supertask--fit
               (concat (if cursor (org-supertask--t "▌" :accent) " ")
                       (org-supertask--t "✕ Clear selection" :accent :weight 'bold))
               width)))
    (when cursor (setq line (org-supertask--paint line (org-supertask--c :cursor))))
    (propertize line 'org-supertask-token 'clear
                'mouse-face (list :background (org-supertask--c :selection)))))

(defun org-supertask--sidebar-lines (width height)
  "Return the lines of the FILTERS pane, WIDTH columns wide, HEIGHT at most.
While the pane has the focus, every entry can be reached: the lines
scroll with the cursor.  Otherwise the sections share the height."
  (if (eq org-supertask--focus 'sidebar)
      (org-supertask--sidebar-focused-lines width height)
    (org-supertask--sidebar-shared-lines width height)))

(defun org-supertask--sidebar-shared-lines (width height)
  "Return the FILTERS lines without focus, WIDTH wide, HEIGHT at most.
The sections share the lines; a section without room for all its
entries ends with \"+N more\"."
  (let* ((sections org-supertask--sidebar-data)
         (clear (org-supertask--selection-active-p))
         (needs (mapcar (lambda (s) (length (nth 2 s))) sections))
         (avail (max 0 (- height 1 (if clear 2 0) (* 2 (length sections)))))
         (alloc (make-vector (length sections) 0))
         (progress t)
         (lines (list "")))
    ;; The same place as with the focus, see below.
    (when clear
      (push (org-supertask--side-clear-line width nil) lines)
      (push "" lines))
    ;; Share the lines between the sections, one at a time.
    (while (and (> avail 0) progress)
      (setq progress nil)
      (dotimes (i (length sections))
        (when (and (> avail 0) (< (aref alloc i) (nth i needs)))
          (aset alloc i (1+ (aref alloc i)))
          (cl-decf avail)
          (setq progress t))))
    (cl-loop
     for (title color entries) in sections
     for i from 0
     for room = (aref alloc i)
     when (> room 0)
     do (progn
          (push (org-supertask--t (concat " " title) color :weight 'bold) lines)
          (let ((shown (if (> (length entries) room) (take (1- room) entries) entries)))
            (pcase-dolist (`(,label ,count ,token ,ecolor) shown)
              (push (org-supertask--side-entry-line label count token ecolor width nil) lines))
            (when (> (length entries) room)
              (push (org-supertask--t (format "   +%d more" (- (length entries) (length shown))) :dim)
                    lines)))
          (push "" lines)))
    (nreverse lines)))

(defun org-supertask--sidebar-focused-lines (width height)
  "Return the FILTERS lines with the focus, WIDTH wide, HEIGHT at most.
Every entry is listed and the lines scroll to show the cursor."
  (org-supertask--side-fix-cursor)
  (let ((cursor-line 0)
        (lines (list "")))
    (when (org-supertask--selection-active-p)
      (let ((cursor (eq org-supertask--side-token 'clear)))
        (when cursor (setq cursor-line (length lines)))
        (push (org-supertask--side-clear-line width cursor) lines)
        (push "" lines)))
    (pcase-dolist (`(,title ,color ,entries) org-supertask--sidebar-data)
      (push (org-supertask--t (concat " " title) color :weight 'bold) lines)
      (pcase-dolist (`(,label ,count ,token ,ecolor) entries)
        (let ((cursor (equal token org-supertask--side-token)))
          (when cursor (setq cursor-line (length lines)))
          (push (org-supertask--side-entry-line label count token ecolor width cursor) lines)))
      (push "" lines))
    (setq lines (nreverse lines))
    (let ((n (length lines))
          (margin (min 2 (/ (max 0 (1- height)) 2))))
      (when (< cursor-line (+ org-supertask--side-top margin))
        (setq org-supertask--side-top (- cursor-line margin)))
      (when (> cursor-line (- (+ org-supertask--side-top height) 1 margin))
        (setq org-supertask--side-top (+ (- cursor-line height) 1 margin)))
      (setq org-supertask--side-top (max 0 (min org-supertask--side-top (max 0 (- n height))))
            org-supertask--side-row (- cursor-line org-supertask--side-top))
      (take height (nthcdr org-supertask--side-top lines)))))

(defun org-supertask--field-lines (label value width)
  "Return the DETAIL lines of the field LABEL holding VALUE, WIDTH wide."
  (let* ((head (org-supertask--t (format " %-9s " label) :dim))
         (parts (org-supertask--wrap value (max 4 (- width 12)))))
    (cons (concat head (car parts))
          (mapcar (lambda (p) (concat (make-string 11 ?\s) p)) (cdr parts)))))

(defun org-supertask--date-detail (date kind done)
  "Return the DETAIL value of DATE, of KIND `scheduled' or `deadline'.
DONE non-nil means the entry is done."
  (concat (org-supertask--t (org-supertask--date-org date) :fg)
          "  "
          (org-supertask--t (org-supertask--relative-date (plist-put (copy-sequence date) :start nil))
                            (org-supertask--date-color date kind done))))

(defun org-supertask--entry-source (item limit)
  "Return (NOTES CUT HEADING PLANNING) of ITEM read in its file, or nil.
NOTES are the first LIMIT characters of the description, CUT is
non-nil when more text follows.  Reading only what the DETAIL pane
can show keeps each redraw fast, whatever the size of the notes."
  (condition-case nil
      (org-supertask--with-item item
        (pcase-let ((`(,beg . ,end) (org-supertask--notes-region
                                      (eq (org-supertask-item-type item) 'meeting))))
          (let ((stop (min end (+ beg limit))))
            (list (string-trim (buffer-substring-no-properties beg stop) "\n+" "[ \t\n]+")
                  (and (< stop end)
                       (save-excursion (goto-char stop) (re-search-forward "[^ \t\n]" end t))
                       t)
                  (buffer-substring-no-properties (line-beginning-position)
                                                  (min (line-end-position)
                                                       (+ (line-beginning-position) limit)))
                  (save-excursion
                    (forward-line 1)
                    (and (looking-at-p org-planning-line-re)
                         (string-trim (buffer-substring-no-properties
                                       (line-beginning-position) (line-end-position)))))))))
    (error nil)))

(defun org-supertask--item-detail (item width &optional full)
  "Return the DETAIL lines of ITEM, WIDTH columns wide.
With FULL, as when the DETAIL pane has the focus, show up to 200
lines of notes instead of `org-supertask-preview-lines'."
  (let* ((done (org-supertask-item-done item))
         (todo (org-supertask-item-todo item))
         (p (org-supertask-item-priority item))
         (preview (if full
                      (max 200 org-supertask-preview-lines)
                    (max 1 org-supertask-preview-lines)))
         (room (max 4 (- width 2)))
         ;; Enough characters for more lines than the pane shows.
         (source (org-supertask--entry-source item (* (+ preview 2) (1+ room))))
         (inherited (cl-set-difference (org-supertask-item-tags item)
                                       (org-supertask-item-local-tags item) :test #'equal))
         (field (lambda (label value) (org-supertask--field-lines label value width)))
         (lines (list "")))
    (dolist (part
             (list
              (funcall field "state" (if todo (org-supertask--t todo (list 'keyword todo done) :weight 'bold)
                                       (org-supertask--t "—" :dim)))
              (funcall field "priority"
                       (if p (org-supertask--t (format "(%c) %s" p (org-supertask--priority-label p))
                                               (list 'priority p) :weight 'bold)
                         (org-supertask--t "none" :dim)))
              (unless (eq (org-supertask-item-type item) 'task)
                (funcall field "kind" (org-supertask--t (org-supertask--type-name (org-supertask-item-type item))
                                                        (if (eq (org-supertask-item-type item) 'project)
                                                            :project :context))))
              (when-let* ((ref (org-supertask--project-ref item)))
                (funcall field (if (eq (org-supertask-item-type item) 'project) "parent" "project")
                         (org-supertask--t ref :project)))
              (when (org-supertask-item-tags item)
                (funcall field "tags"
                         (mapconcat (lambda (tag)
                                      (org-supertask--t (concat "@" tag)
                                                        (if (member tag inherited) :dim :context)))
                                    (org-supertask-item-tags item) " ")))
              (when-let* ((s (org-supertask-item-sched item)))
                (funcall field (if (eq (org-supertask-item-type item) 'meeting) "when" "sched")
                         (org-supertask--date-detail s 'scheduled done)))
              (when-let* ((d (org-supertask-item-dead item)))
                (funcall field "due" (org-supertask--date-detail d 'deadline done)))
              (when-let* ((r (org-supertask-item-repeat item)))
                (funcall field "repeat" (org-supertask--t r :fg)))
              (when-let* ((e (org-supertask-item-effort item)))
                (funcall field "effort" (org-supertask--t e :fg)))
              (when (or (> (org-supertask-item-clock item) 0) (org-supertask-item-clocking item))
                (funcall field "clocked"
                         (concat (org-supertask--t (org-duration-from-minutes
                                                    (org-supertask-item-clock item) 'h:mm)
                                                   :fg)
                                 (when (org-supertask-item-clocking item)
                                   (org-supertask--t "  ● running" :today)))))
              (when-let* ((c (org-supertask-item-cdate item)))
                (funcall field "closed" (org-supertask--t (org-supertask--date-org c) :done)))
              (when-let* ((l (org-supertask-item-location item)))
                (funcall field "location" (org-supertask--t l :fg)))
              (when-let* ((a (org-supertask-item-attendees item)))
                (funcall field "with" (org-supertask--t a :fg)))
              (funcall field "file" (org-supertask--t (org-supertask--file-label
                                                       (org-supertask-item-file item))
                                                      :fg))
              (when (org-supertask-item-olp item)
                (funcall field "path" (org-supertask--t (mapconcat #'org-supertask--display-title
                                                                   (org-supertask-item-olp item) " › ")
                                                        :dim)))))
      (dolist (l part) (push l lines)))
    (push "" lines)
    (push (org-supertask--t " NOTES" :dim :weight 'bold) lines)
    (let* ((notes (nth 0 source))
           (wrapped (and (org-string-nw-p notes)
                         (org-supertask--wrap (org-supertask--t notes :fg) room))))
      (if (not wrapped)
          (push (org-supertask--t " press i to write notes" :dim) lines)
        (dolist (l (take preview wrapped)) (push (concat " " l) lines))
        (cond ((nth 1 source)
               (push (org-supertask--t " … more, press i to read" :dim) lines))
              ((> (length wrapped) preview)
               (push (org-supertask--t (format " … %d more lines (i)" (- (length wrapped) preview))
                                       :dim)
                     lines)))))
    (when (nth 2 source)
      (push "" lines)
      (push (org-supertask--t " ORG" :dim :weight 'bold) lines)
      (dolist (l (org-supertask--wrap (org-supertask--t (nth 2 source) :fg) room))
        (push (concat " " l) lines))
      (when (nth 3 source)
        (dolist (l (org-supertask--wrap (org-supertask--t (nth 3 source) :dim) room))
          (push (concat " " l) lines))))
    (nreverse lines)))

(defun org-supertask--group-detail (group width)
  "Return the DETAIL lines of GROUP, WIDTH columns wide."
  (let* ((box (org-supertask-group-box group))
         (items (org-supertask-group-items group))
         (field (lambda (label value) (org-supertask--field-lines label value width)))
         (key (lambda (k desc) (concat " " (org-supertask--t (string-pad k 4) :context)
                                       (org-supertask--t desc :fg))))
         (lines (list "")))
    (dolist (part (list (funcall field "group" (org-supertask--t (org-supertask-group-label group)
                                                                 (org-supertask-group-color group)
                                                                 :weight 'bold))
                        (funcall field "entries" (org-supertask--t (number-to-string (length items)) :fg))
                        (when box
                          (funcall field "file" (org-supertask--t (org-supertask--file-label
                                                                   (org-supertask-box-file box))
                                                                  :fg)))
                        (when (and box (org-supertask-box-olp box))
                          (funcall field "path" (org-supertask--t (mapconcat #'org-supertask--display-title
                                                                             (org-supertask-box-olp box) " › ")
                                                                  :dim)))))
      (dolist (l part) (push l lines)))
    (push "" lines)
    (push (funcall key "a" "add an entry here") lines)
    (push (funcall key "TAB" "fold / unfold") lines)
    (nreverse lines)))

(defun org-supertask--detail-lines (width height)
  "Return the lines of the DETAIL pane, WIDTH columns wide, HEIGHT at most.
While the pane has the focus, the notes are read in full and the
lines scroll, see `org-supertask-detail-scroll-down'."
  (let* ((row (org-supertask--current-row))
         (item (org-supertask--item-at-point))
         (focused (eq org-supertask--focus 'detail))
         (key (and row (org-supertask-row-key row)))
         (lines (cond (item (org-supertask--item-detail item width focused))
                      ((and row (eq (org-supertask-row-kind row) 'group))
                       (org-supertask--group-detail (org-supertask-row-group row) width))
                      (t (list "" (org-supertask--t " (no entry)" :dim))))))
    ;; Another entry starts at its top.
    (unless (equal key org-supertask--detail-key)
      (setq org-supertask--detail-key key
            org-supertask--detail-scroll 0))
    (cond ((<= (length lines) height)
           (setq org-supertask--detail-scroll 0)
           lines)
          (focused (org-supertask--scroll-lines lines height))
          (t (append (take (1- height) lines) (list (org-supertask--t " …" :dim)))))))

(defun org-supertask--scroll-lines (lines height)
  "Return HEIGHT of LINES from `org-supertask--detail-scroll'.
An arrow line tells when lines are hidden above or below."
  (let* ((n (length lines))
         ;; At the end: an arrow above, none below.
         (scroll (setq org-supertask--detail-scroll
                       (max 0 (min org-supertask--detail-scroll (- n (1- height))))))
         (above (> scroll 0))
         (room (- height (if above 1 0)))
         (below (> (- n scroll) room))
         (room (- room (if below 1 0))))
    (append (and above (list (org-supertask--t " ↑ more (k)" :dim)))
            (take room (nthcdr scroll lines))
            (and below (list (org-supertask--t " ↓ more (j)" :dim))))))

(defun org-supertask--logo ()
  "Return the mark shown in the title bar."
  (concat (org-supertask--t "[" :accent :weight 'bold)
          (org-supertask--t "✓" :pri-a :weight 'bold)
          (org-supertask--t "]" :accent :weight 'bold)))

(defun org-supertask--frame (title inner width background)
  "Return the lines of a frame WIDTH columns wide around the INNER lines.
TITLE is shown in the top border; an INNER line `rule' is a
separator.  BACKGROUND is the color behind the frame."
  (let* ((in (max 1 (- width 2)))
         ;; Frames use the dim color: the border color of the panes is
         ;; too faint on the panel background for a modal box.
         (top (concat (org-supertask--t "┌ " :dim) title (org-supertask--t " " :dim)))
         (top (concat top (org-supertask--t (make-string (max 0 (- width (string-width top) 1)) ?─) :dim)
                      (org-supertask--t "┐" :dim)))
         (lines (list (org-supertask--paint (org-supertask--fit top width) background))))
    (dolist (l inner)
      (push (org-supertask--paint
             (if (eq l 'rule)
                 (concat (org-supertask--t "├" :dim) (org-supertask--t (make-string in ?─) :border)
                         (org-supertask--t "┤" :dim))
               (concat (org-supertask--t "│" :dim) (org-supertask--fit l in)
                       (org-supertask--t "│" :dim)))
             background)
            lines))
    (push (org-supertask--paint (org-supertask--t (concat "└" (make-string in ?─) "┘") :dim)
                                background)
          lines)
    (nreverse lines)))

(defun org-supertask--frame-title (name)
  "Return the title of a frame called NAME."
  (concat (org-supertask--t "supertask" :accent :weight 'bold)
          (if name (concat (org-supertask--t " · " :dim) (org-supertask--t name :dim)) "")))

(defun org-supertask--welcome-lines (width height)
  "Return the HEIGHT lines, WIDTH wide, shown when there is no entry."
  (let* ((bg (org-supertask--c :bg))
         (key (lambda (k desc) (concat "   " (org-supertask--t (string-pad k 4) :context)
                                       (org-supertask--t desc :fg))))
         (logo '("              ██" "            ██  " "  ██      ██    " "    ██  ██      " "      ██        "))
         (bw (min (- width 4) 58))
         (pad (max 0 (/ (- bw 2 (string-width (car logo))) 2)))
         (inner (append
                 (mapcar (lambda (l) (concat (make-string pad ?\s) (org-supertask--t l :accent))) logo)
                 (list ""
                       (org-supertask--t "  no entries yet — let's get started" :fg)
                       ""
                       (funcall key "a" "add a task (todo.txt line)")
                       (funcall key "A" "new task with the form")
                       (funcall key "M" "schedule a meeting")
                       (funcall key "P" "new project")
                       (funcall key "?" "show all keys")
                       (funcall key "," "settings")
                       (funcall key "q" "quit")
                       ""
                       (concat (org-supertask--t "   files: " :dim)
                               (org-supertask--t (mapconcat #'org-supertask--file-label
                                                            (org-supertask--expand-files) ", ")
                                                 :fg))
                       (concat (org-supertask--t "   format: " :dim)
                               (org-supertask--t "(A)" :pri-a) " " (org-supertask--t "Buy milk" :fg) " "
                               (org-supertask--t "+shop" :project) " " (org-supertask--t "@home" :context)
                               " " (org-supertask--t "due:fri" :due)))))
         (box (org-supertask--frame (org-supertask--frame-title nil) inner bw bg))
         (x (max 0 (/ (- width bw) 2)))
         (y (max 0 (/ (- height (length box)) 2)))
         (blank (org-supertask--paint (make-string width ?\s) bg))
         lines)
    (dotimes (r height)
      (let ((b (nth (- r y) box)))
        (push (if (and (>= r y) b) (org-supertask--splice blank x b) blank) lines)))
    (nreverse lines)))

(defun org-supertask--body-lines (geo)
  "Return the lines of the panes for the layout GEO."
  (let* ((height (plist-get geo :height))
         (sw (plist-get geo :sw))
         (lw (plist-get geo :lw))
         (dw (plist-get geo :dw))
         (panel (org-supertask--c :panel))
         (side (and (> sw 0) (vconcat (org-supertask--sidebar-lines sw height))))
         (detail (and (> dw 0) (vconcat (org-supertask--detail-lines dw height))))
         (main (vconcat (if (org-supertask--no-entries-p)
                            (org-supertask--welcome-lines lw height)
                          (org-supertask--list-lines lw height))))
         lines)
    (dotimes (r height)
      (push (concat (if side
                        (org-supertask--paint (org-supertask--fit (if (< r (length side)) (aref side r) "") sw)
                                              panel)
                      "")
                    (aref main r)
                    (if detail
                        (org-supertask--paint (org-supertask--fit (if (< r (length detail)) (aref detail r) "") dw)
                                              panel)
                      ""))
            lines))
    (nreverse lines)))


;;;; Rendering: title bar and status bar

(defun org-supertask--files-label ()
  "Return the names of the managed files for the title bar."
  (let ((files (if org-supertask--db (org-supertask-db-files org-supertask--db)
                 (org-supertask--expand-files))))
    (mapconcat #'org-supertask--file-label files " + ")))

(defun org-supertask--title-bar (geo)
  "Return the title bar for the layout GEO."
  (let* ((sw (plist-get geo :sw))
         (lw (plist-get geo :lw))
         (dw (plist-get geo :dw))
         (st org-supertask--stats)
         (sep (org-supertask--t "  •  " :dim))
         (overdue (or (plist-get st :overdue) 0))
         (today (or (plist-get st :today) 0))
         (main (concat " " (org-supertask--logo) " "
                       (org-supertask--t (org-supertask--files-label) :fg)
                       sep
                       (org-supertask--t (format "%d entries" (or (plist-get st :shown) 0)) :dim)
                       (when (> overdue 0)
                         (concat (org-supertask--t " · " :dim)
                                 (org-supertask--t (format "%d late" overdue) :overdue)))
                       (when (> today 0)
                         (concat (org-supertask--t " · " :dim)
                                 (org-supertask--t (format "%d today" today) :today)))
                       sep
                       (org-supertask--t (concat "view:" (downcase (org-supertask--view-name
                                                                    org-supertask--view)))
                                         :accent)
                       "  "
                       (org-supertask--t (format "sort:%s" org-supertask--sort) :accent)
                       (when org-supertask--show-done (org-supertask--t "  +done" :dim))
                       (when (org-string-nw-p org-supertask--filter)
                         (concat "   " (org-supertask--t (concat "filter:" org-supertask--filter)
                                                         :matched))))))
    (org-supertask--paint
     (concat (if (> sw 0) (org-supertask--fit (org-supertask--pane-label "FILTERS" 'sidebar) sw) "")
             ;; A title wider than the list runs over the DETAIL label.
             (if (or (zerop dw) (<= (string-width main) lw))
                 (concat (org-supertask--fit main lw)
                         (if (> dw 0) (org-supertask--fit (org-supertask--pane-label "DETAIL" 'detail) dw) ""))
               (org-supertask--fit main (+ lw dw))))
     (org-supertask--c :panel))))

(defun org-supertask--pane-label (label pane)
  "Return LABEL, the title of PANE, marked when PANE has the focus."
  (if (eq org-supertask--focus pane)
      (concat (org-supertask--t "▌" :accent) (org-supertask--t label :accent :weight 'bold))
    (org-supertask--t (concat " " label) :dim)))

(defun org-supertask--mode-name ()
  "Return the name of the mode shown in the status bar."
  (cond ((eq (car-safe org-supertask--overlay) 'help) "HELP")
        ((eq (car-safe org-supertask--overlay) 'palette) "COMMAND")
        ((eq (car-safe org-supertask--overlay) 'settings) "SETTINGS")
        (org-supertask--filtering "FILTER")
        ((org-supertask--selection-range) "VISUAL")
        ((eq org-supertask--focus 'sidebar) "FILTERS")
        ((eq org-supertask--focus 'detail) "DETAIL")
        ((eq org-supertask--view 'done) "DONE")
        (t "NORMAL")))

(defun org-supertask--mode-hints (mode)
  "Return the key hints of MODE for the status bar."
  (pcase mode
    ("HELP" "? close help · j/k scroll")
    ("COMMAND" "type to filter · RET run · ESC cancel")
    ("SETTINGS" "j/k move · RET/l next value · h previous · q close")
    ("FILTER" "type to filter · RET keep · C-g restore")
    ("FILTERS" (concat "j/k move · RET show only this"
                       (if (org-supertask--selection-active-p) " · c clear selection" "")
                       " · C-w l / ESC back to the list"))
    ("DETAIL" "j/k scroll · C-d/C-u page · i notes · e edit · C-w h / ESC back to the list")
    ("VISUAL"
     (let* ((range (org-supertask--selection-range))
            (n (if range (1+ (- (cdr range) (car range))) 0)))
       (format "%d lines · x done · t state · p prio · s sched · m move · d delete · ESC cancel" n)))
    (_ "j/k · a add · x done · / filter · : cmd · ? help · u undo · q quit")))

(defun org-supertask--status-bar (geo)
  "Return the status bar for the layout GEO."
  (let* ((width (plist-get geo :width))
         (mode (org-supertask--mode-name))
         (badge (propertize (format " %s " mode)
                            'face `(:foreground ,(org-supertask--c :mode-fg)
                                    :background ,(org-supertask--c :mode-bg)
                                    :weight bold)))
         (hints (org-supertask--t (concat "  " (org-supertask--mode-hints mode)) :status-fg))
         (clock (when (org-clocking-p)
                  (concat (org-supertask--t (format "● %s %s"
                                                    (truncate-string-to-width
                                                     (or org-clock-current-task "") 24 nil nil "…")
                                                    (org-duration-from-minutes
                                                     (org-clock-get-clocked-time) 'h:mm))
                                            :today)
                          (org-supertask--t " · " :dim))))
         (right (concat clock
                        (org-supertask--t (format "%d open · %s · supertask %s "
                                                  (or (plist-get org-supertask--stats :open) 0)
                                                  (format-time-string "%Y-%m-%d")
                                                  org-supertask-version)
                                          :dim)))
         (room (- width (string-width badge) (string-width right))))
    (org-supertask--paint
     (concat badge (org-supertask--fit hints (max 0 room)) right)
     (org-supertask--c :statusbar))))

(defun org-supertask--bar-string (string)
  "Return STRING ready for `header-line-format' or `mode-line-format'."
  (concat (propertize " " 'display '(space :align-to 0))
          (org-supertask--escape-% string)))

(defun org-supertask--update-bars (geo)
  "Draw the title bar and the status bar for the layout GEO."
  (setq header-line-format (org-supertask--bar-string (org-supertask--title-bar geo))
        mode-line-format (org-supertask--bar-string (org-supertask--status-bar geo)))
  (force-mode-line-update))

(defun org-supertask--remaps-first-p ()
  "Return non-nil when the theme remappings of the buffer are in effect."
  (let ((cookie (assq 'default org-supertask--remaps)))
    (or (null cookie)
        (eq (cadr (assq 'default face-remapping-alist)) (cdr cookie)))))

(defun org-supertask--apply-theme-faces (geo)
  "Give the faces of the buffer the colors of the theme, for the layout GEO."
  (let ((key (list (org-supertask--theme-name) (> (plist-get geo :sw) 0)
                   (> (plist-get geo :dw) 0))))
    (unless (and (equal org-supertask--remapped-theme key) (org-supertask--remaps-first-p))
      (mapc #'face-remap-remove-relative org-supertask--remaps)
      (setq org-supertask--remaps nil
            org-supertask--remapped-theme key)
      (unless (eq (org-supertask--theme-name) 'emacs)
        (let ((bars (list :box nil :underline nil :overline nil)))
          (dolist (spec `((default :background ,(org-supertask--c :bg)
                                   :foreground ,(org-supertask--c :fg))
                          (fringe :background ,(if (or (nth 1 key) (nth 2 key))
                                                   (org-supertask--c :panel)
                                                 (org-supertask--c :bg)))
                          (header-line :background ,(org-supertask--c :panel)
                                       :foreground ,(org-supertask--c :dim) ,@bars)
                          (mode-line :background ,(org-supertask--c :statusbar)
                                     :foreground ,(org-supertask--c :status-fg) ,@bars)
                          (mode-line-active :background ,(org-supertask--c :statusbar)
                                            :foreground ,(org-supertask--c :status-fg) ,@bars)
                          (mode-line-inactive :background ,(org-supertask--c :statusbar)
                                              :foreground ,(org-supertask--c :status-fg) ,@bars)))
            (when (facep (car spec))
              (push (face-remap-add-relative (car spec) (cdr spec)) org-supertask--remaps))))))))


;;;; Rendering: overlays (help, command palette, settings)

(defconst org-supertask--help-sections
  '(("NAVIGATION"
     ("j / ↓" "next line") ("k / ↑" "previous line") ("gg / G" "first / last line")
     ("C-d / C-u" "half page down / up (C-u: Evil)") ("gj / gk" "next / previous group")
     ("TAB" "fold / unfold the group") ("RET" "open in the Org file")
     ("go" "open in another window") ("v" "multi-select, then x t p s m d"))
    ("EDITING"
     ("a" "quick add (todo.txt line)") ("A / M / P" "new task / meeting / project")
     ("o" "add below the selected line") ("e" "edit every field") ("i" "notes (description)")
     ("R" "rename") ("x / X" "done / cancel (again: reopen)") ("t" "state")
     ("p  + -" "priority, up, down") ("s / D" "schedule / deadline")
     ("H / L" "date one day earlier / later") ("ct ce cr" "tags, effort, repeat")
     ("m" "move to another project") ("dd / da" "delete / archive") ("u" "undo")))
  "Left column of the help screen: (TITLE (KEYS DESCRIPTION)...).")

(defconst org-supertask--help-sections-2
  '(("VIEW"
     ("gt / gT" "next / previous view") ("/" "filter, live") ("fp ft fs fP" "filter by project, tag, state, priority")
     ("F" "clear the filter") ("S" "cycle the sort order") ("zh" "show / hide done entries")
     ("[ / ]" "toggle filters / detail pane") ("T" "cycle the theme")
     ("zl / zD" "line numbers / density") ("gr" "rescan the files"))
    ("PANES"
     ("C-w h / C-w l" "focus the pane on the left / right")
     ("j / k  RET" "filters: move, show only this")
     ("c / fx" "clear the selection") ("ESC / q" "back to the list"))
    ("CLOCK"
     ("I / O" "clock in / out") ("Cl" "log time worked") ("Cr" "clock report"))
    ("SYSTEM"
     (":" "command palette") ("?" "this help") ("," "settings") ("q" "quit")))
  "Right column of the help screen.")

(defconst org-supertask--help-format
  '(("(A)" "priority A, B or C" "due:fri@10:00" "deadline")
    ("+project" "project or section" "sched:+2d" "scheduled date")
    ("@tag" "tag" "rec:+1w" "repeater")
    ("BUG Title" "state, as first word" "-- some text" "notes"))
  "Bottom part of the help screen: the quick add syntax.")

(defun org-supertask--help-column (sections width)
  "Return the lines of the help SECTIONS in a column WIDTH wide."
  (let (lines)
    (dolist (section sections)
      (push (concat "  " (org-supertask--t (car section) :accent :weight 'bold)) lines)
      (pcase-dolist (`(,keys ,desc) (cdr section))
        (push (concat "    " (org-supertask--t (string-pad keys 14) :context)
                      (org-supertask--fit (org-supertask--t desc :fg) (max 1 (- width 18))))
              lines))
      (push "" lines))
    (nreverse (cdr lines))))

(defun org-supertask--help-content (width)
  "Return the lines of the help screen, WIDTH columns wide."
  (let* ((half (/ width 2))
         (left (org-supertask--help-column org-supertask--help-sections half))
         (right (org-supertask--help-column org-supertask--help-sections-2 (- width half)))
         (n (max (length left) (length right)))
         lines)
    (dotimes (i n)
      (push (concat (org-supertask--fit (or (nth i left) "") half) (or (nth i right) "")) lines))
    (push 'rule lines)
    (push (concat "  " (org-supertask--t "QUICK ADD FORMAT" :accent :weight 'bold)) lines)
    (pcase-dolist (`(,k1 ,d1 ,k2 ,d2) org-supertask--help-format)
      (push (concat (org-supertask--fit (concat "    " (org-supertask--t (string-pad k1 14) :context)
                                                (org-supertask--t d1 :fg))
                                        half)
                    "    " (org-supertask--t (string-pad k2 14) :context) (org-supertask--t d2 :fg))
            lines))
    (nreverse lines)))

(defconst org-supertask--palette-commands
  '(("add a task (todo.txt line)" org-supertask-quick-add "a")
    ("new task (form)" org-supertask-new-task "A")
    ("schedule a meeting" org-supertask-new-meeting "M")
    ("new project" org-supertask-new-project "P")
    ("add below the selected entry" org-supertask-add-below "o")
    ("new subtask" org-supertask-new-subtask "ns")
    ("edit every field" org-supertask-edit "e")
    ("edit as Org text" org-supertask-edit-raw "E")
    ("edit the notes (description)" org-supertask-edit-description "i")
    ("rename" org-supertask-rename "R")
    ("toggle done" org-supertask-toggle-done "x")
    ("cancel or reopen" org-supertask-cancel "X")
    ("set the state" org-supertask-set-state "t")
    ("set the priority" org-supertask-set-priority "p")
    ("raise the priority" org-supertask-priority-up "+")
    ("lower the priority" org-supertask-priority-down "-")
    ("remove the priority" org-supertask-remove-priority "dp")
    ("schedule" org-supertask-schedule "s")
    ("set the deadline" org-supertask-deadline "D")
    ("remove the schedule" org-supertask-remove-schedule "ds")
    ("remove the deadline" org-supertask-remove-deadline "dD")
    ("move the date one day later" org-supertask-shift-later "L")
    ("move the date one day earlier" org-supertask-shift-earlier "H")
    ("set the repeat" org-supertask-set-repeat "cr")
    ("set the tags" org-supertask-set-tags "ct")
    ("set the effort" org-supertask-set-effort "ce")
    ("set the location" org-supertask-set-location "cl")
    ("set the attendees" org-supertask-set-attendees "ca")
    ("move to another project" org-supertask-move "m")
    ("delete" org-supertask-delete "dd")
    ("archive" org-supertask-archive "da")
    ("archive completed entries" org-supertask-archive-done "dA")
    ("undo" org-supertask-undo "u")
    ("clock in" org-supertask-clock-in "I")
    ("clock out" org-supertask-clock-out "O")
    ("cancel the clock" org-supertask-clock-cancel "Cc")
    ("go to the clocked entry" org-supertask-clock-goto "Cg")
    ("log time worked" org-supertask-clock-log "Cl")
    ("clock report" org-supertask-clock-report "Cr")
    ("filter (live search)" org-supertask-filter "/")
    ("filter by project" org-supertask-filter-project "fp")
    ("filter by tag" org-supertask-filter-tag "ft")
    ("filter by state" org-supertask-filter-state "fs")
    ("filter by priority" org-supertask-filter-priority "fP")
    ("clear the filter" org-supertask-filter-clear "F")
    ("clear the selection (filters pane)" org-supertask-clear-selection "fx")
    ("focus the filters pane" org-supertask-focus-sidebar "C-w h")
    ("focus the list" org-supertask-focus-list "")
    ("focus the detail pane" org-supertask-focus-detail "C-w l")
    ("view: projects" org-supertask-view-projects "")
    ("view: agenda" org-supertask-view-agenda "")
    ("view: states" org-supertask-view-states "")
    ("view: priority" org-supertask-view-priority "")
    ("view: meetings" org-supertask-view-meetings "")
    ("view: todo.txt list" org-supertask-view-list "")
    ("view: done (archive)" org-supertask-view-done "")
    ("next view" org-supertask-next-view "gt")
    ("cycle the sort order" org-supertask-cycle-sort "S")
    ("show or hide done entries" org-supertask-toggle-show-done "zh")
    ("toggle the filters pane" org-supertask-toggle-sidebar "[")
    ("toggle the detail pane" org-supertask-toggle-detail "]")
    ("cycle the theme" org-supertask-cycle-theme "T")
    ("toggle line numbers" org-supertask-toggle-line-numbers "zl")
    ("toggle the density" org-supertask-toggle-density "zD")
    ("fold every group" org-supertask-collapse-all "zM")
    ("unfold every group" org-supertask-expand-all "zR")
    ("multi-select" org-supertask-toggle-select "v")
    ("open in the Org file" org-supertask-open "RET")
    ("copy the title" org-supertask-copy-title "yy")
    ("copy the notes" org-supertask-copy-notes "yb")
    ("copy as a todo.txt line" org-supertask-copy-todotxt "yt")
    ("store an Org link" org-supertask-store-link "yl")
    ("export to a todo.txt file" org-supertask-export-todotxt "")
    ("add a file" org-supertask-add-file "")
    ("remove a file" org-supertask-remove-file "")
    ("copy the files configuration" org-supertask-copy-files-config "")
    ("settings" org-supertask-settings ",")
    ("help" org-supertask-help "?")
    ("rescan the files" org-supertask-refresh "gr")
    ("quit" org-supertask-quit "q"))
  "Commands of the command palette: (LABEL COMMAND KEY).")

(defun org-supertask--fuzzy (query string)
  "Return (SCORE . POSITIONS) when QUERY matches STRING, else nil.
A substring scores more than letters found in order."
  (let ((q (downcase query))
        (s (downcase string)))
    (if (string-empty-p q)
        (cons 0 nil)
      (let ((sub (string-search q s)))
        (if sub
            (cons (- (if (zerop sub) 3000 2000) sub)
                  (number-sequence sub (+ sub (length q) -1)))
          (let ((i 0) (ok t) positions)
            (dolist (ch (string-to-list q))
              (let ((found (and ok (cl-position ch s :start i))))
                (if found
                    (progn (push found positions) (setq i (1+ found)))
                  (setq ok nil))))
            (and ok (cons (- 1000 (- (car positions) (car (last positions))))
                          (nreverse positions)))))))))

(defun org-supertask--palette-matches (query)
  "Return the palette commands matching QUERY, the best first.
Each element is (LABEL COMMAND KEY POSITIONS)."
  (let ((i 0) scored)
    (dolist (cmd org-supertask--palette-commands)
      (when-let* ((m (org-supertask--fuzzy query (car cmd))))
        (push (list (car m) (length (car cmd)) i (append cmd (list (cdr m)))) scored))
      (cl-incf i))
    ;; Best score first, then the shortest label, then the list order.
    (mapcar #'cadddr
            (sort scored (lambda (a b)
                           (cond ((/= (nth 0 a) (nth 0 b)) (> (nth 0 a) (nth 0 b)))
                                 ((/= (nth 1 a) (nth 1 b)) (< (nth 1 a) (nth 1 b)))
                                 (t (< (nth 2 a) (nth 2 b)))))))))

(defun org-supertask--palette-label (label positions)
  "Return LABEL with the letters at POSITIONS shown as matches."
  (let ((s (org-supertask--t label :fg)))
    (dolist (p positions)
      (when (< p (length s))
        (add-face-text-property p (1+ p) (list :foreground (org-supertask--c :mode-fg)
                                               :background (org-supertask--c :matched))
                                nil s)))
    s))

(defun org-supertask--palette-content (query selected matches width height)
  "Return the inner lines of the palette: QUERY, MATCHES and SELECTED one.
WIDTH and HEIGHT are the inner size of the frame."
  (let* ((list-h (max 1 (- height 4)))
         (top (max 0 (min (- selected (/ list-h 2)) (- (length matches) list-h))))
         (cur (org-supertask--c :cursor))
         lines)
    (push (concat " " (org-supertask--t ">" :accent :weight 'bold) " "
                  (org-supertask--t query :fg)
                  (org-supertask--t "█" :accent)
                  "  " (org-supertask--t (format "%d matches" (length matches)) :dim))
          lines)
    (push 'rule lines)
    (dotimes (r list-h)
      (let* ((i (+ top r))
             (m (nth i matches)))
        (push (if (not m)
                  ""
                (let* ((sel (= i selected))
                       (keyhint (nth 2 m))
                       (text (concat " " (if sel (org-supertask--t "▶" :accent) " ") " "
                                     (org-supertask--palette-label (nth 0 m) (nth 3 m))))
                       (line (concat (org-supertask--fit text (- width (string-width keyhint) 2))
                                     (org-supertask--t keyhint :dim) "  ")))
                  (if sel (org-supertask--paint line cur) line)))
              lines)))
    (push "" lines)
    (push (org-supertask--t "  ↑↓ / C-n C-p navigate · RET run · ESC cancel" :dim) lines)
    (nreverse lines)))

(defconst org-supertask--settings
  '((theme "theme") (density "density") (line-numbers "line numbers")
    (sidebar "filters pane") (detail "detail pane") (priority-style "priority style")
    (date-style "dates") (sort "sort") (show-done "show done entries")
    (auto-save "save after each change") (copy "copy these settings as Elisp")
    (customize "customize every option"))
  "Rows of the settings screen: (SETTING LABEL).")

(defun org-supertask--setting-value (setting)
  "Return the current value of SETTING, as a string."
  (let ((on-off (lambda (v) (if v "on" "off"))))
    (pcase setting
      ('theme (symbol-name (org-supertask--theme-name)))
      ('density (symbol-name org-supertask--density))
      ('line-numbers (funcall on-off org-supertask--line-numbers))
      ('sidebar (funcall on-off org-supertask--sidebar-p))
      ('detail (funcall on-off org-supertask--detail-p))
      ('priority-style (symbol-name org-supertask-priority-style))
      ('date-style (symbol-name org-supertask-date-style))
      ('sort (symbol-name org-supertask--sort))
      ('show-done (funcall on-off org-supertask--show-done))
      ('auto-save (funcall on-off org-supertask-auto-save))
      (_ ""))))

(defun org-supertask--cycle (value values step)
  "Return the element STEP places after VALUE in VALUES, cycling."
  (let ((i (or (cl-position value values) 0)))
    (nth (mod (+ i step) (length values)) values)))

(defun org-supertask--change-setting (setting step)
  "Change SETTING to its next value (previous when STEP is -1)."
  (pcase setting
    ('theme (setq org-supertask--current-theme
                  (org-supertask--cycle (org-supertask--theme-name) (org-supertask--theme-names) step)))
    ('density (let ((key (when-let* ((row (org-supertask--current-row)))
                           (org-supertask-row-key row))))
                (setq org-supertask--density
                      (if (eq org-supertask--density 'compact) 'comfortable 'compact))
                (org-supertask--rebuild-rows)
                (setq org-supertask--cursor (or (org-supertask--find-row key) org-supertask--cursor))))
    ('line-numbers (setq org-supertask--line-numbers (not org-supertask--line-numbers)))
    ('sidebar (setq org-supertask--sidebar-p (not org-supertask--sidebar-p)))
    ('detail (setq org-supertask--detail-p (not org-supertask--detail-p)))
    ('priority-style (setq org-supertask-priority-style
                           (org-supertask--cycle org-supertask-priority-style '(letter label both) step)))
    ('date-style (setq org-supertask-date-style
                       (if (eq org-supertask-date-style 'iso) 'relative 'iso)))
    ('sort (setq org-supertask--sort (org-supertask--cycle org-supertask--sort org-supertask--sorts step))
           (org-supertask--render))
    ('show-done (setq org-supertask--show-done (not org-supertask--show-done))
                (org-supertask--render))
    ('auto-save (setq org-supertask-auto-save (not org-supertask-auto-save)))
    ('copy (org-supertask-copy-settings))
    ('customize (throw 'org-supertask-settings 'customize))))

(defun org-supertask--settings-content (selected width)
  "Return the inner lines of the settings screen with SELECTED row, WIDTH wide."
  (let ((cur (org-supertask--c :cursor))
        (i 0)
        lines)
    (push "" lines)
    (pcase-dolist (`(,setting ,label) org-supertask--settings)
      (let* ((sel (= i selected))
             (value (org-supertask--setting-value setting))
             (line (concat " " (if sel (org-supertask--t "▶" :accent) " ") " "
                           (org-supertask--fit (org-supertask--t label :fg) 26)
                           (if (string-empty-p value) ""
                             (org-supertask--t (concat "‹ " value " ›") :context :weight 'bold)))))
        (push (if sel (org-supertask--paint (org-supertask--fit line width) cur) line) lines))
      (cl-incf i))
    (push "" lines)
    (push (org-supertask--t "  Settings last for this session; copy them to your config to keep them." :dim)
          lines)
    (nreverse lines)))

(defun org-supertask--draw-overlay (lines geo)
  "Return LINES with the help, palette or settings screen drawn over them.
GEO is the layout."
  (let* ((width (plist-get geo :width))
         (height (plist-get geo :height))
         (panel (org-supertask--c :panel))
         (overlay org-supertask--overlay))
    (if (not overlay)
        lines
      (let* ((bw (pcase (car overlay)
                   ('help (min (- width 2) 118))
                   ('palette (min (- width 4) 78))
                   (_ (min (- width 4) 72))))
             (inner-w (- bw 2))
             (content
              (pcase (car overlay)
                ('help
                 (let* ((all (org-supertask--help-content inner-w))
                        (room (max 1 (- height 2)))
                        (scroll (max 0 (min (nth 1 overlay) (- (length all) room)))))
                   (setf (nth 1 org-supertask--overlay) scroll)
                   (take room (nthcdr scroll all))))
                ('palette
                 (org-supertask--palette-content (nth 1 overlay) (nth 2 overlay) (nth 3 overlay)
                                                 inner-w (max 6 (- height 6))))
                (_ (org-supertask--settings-content (nth 1 overlay) inner-w))))
             (box (org-supertask--frame (org-supertask--frame-title
                                         (pcase (car overlay)
                                           ('help "help") ('palette "command") (_ "settings")))
                                        content bw panel))
             (x (max 0 (/ (- width bw) 2)))
             (y (if (eq (car overlay) 'help) 0 (max 0 (min 4 (- height (length box))))))
             (result (copy-sequence lines)))
        (cl-loop for b in box
                 for r from y below height
                 do (setf (nth r result) (org-supertask--splice (nth r result) x b)))
        result))))


;;;; Rendering: drawing

(defun org-supertask--place-point (geo)
  "Put the point on the selected line of the focused pane, for the layout GEO."
  (goto-char (point-min))
  (cond ((and (eq org-supertask--focus 'sidebar) (> (plist-get geo :sw) 0))
         (forward-line (max 0 org-supertask--side-row)))
        ((and (> (length org-supertask--rows) 0) (not (org-supertask--no-entries-p)))
         (forward-line (max 0 (- org-supertask--cursor org-supertask--top)))
         (move-to-column (plist-get geo :sw)))))

(defun org-supertask--draw ()
  "Draw the dashboard from the rows, without scanning the files."
  (let* ((org-supertask--palette (org-supertask--theme-palette))
         (geo (org-supertask--geometry))
         (inhibit-read-only t))
    (setq org-supertask--geo geo)
    ;; A hidden pane cannot keep the focus.
    (when (or (and (eq org-supertask--focus 'sidebar) (zerop (plist-get geo :sw)))
              (and (eq org-supertask--focus 'detail) (zerop (plist-get geo :dw))))
      (org-supertask--focus-modes 'list))
    (org-supertask--apply-theme-faces geo)
    (org-supertask--scroll-to-cursor (plist-get geo :height))
    (let ((lines (org-supertask--draw-overlay (org-supertask--body-lines geo) geo)))
      (erase-buffer)
      (insert (mapconcat #'identity lines "\n")))
    (org-supertask--place-point geo)
    (org-supertask--update-bars geo)
    (dolist (win (get-buffer-window-list (current-buffer) nil t))
      (set-window-start win (point-min) t)
      (set-window-hscroll win 0)
      (set-window-point win (point)))))

(defun org-supertask--clock-state ()
  "Return a value describing the running clock."
  (and (org-clocking-p)
       (list (marker-buffer org-clock-hd-marker) (marker-position org-clock-hd-marker))))

(defun org-supertask--rescan ()
  "Scan the files again for the dashboard."
  (org-supertask--free-db org-supertask--db)
  (org-supertask--warn-missing-files)
  (org-supertask--check-keywords)
  (setq org-supertask--db (org-supertask--scan)
        org-supertask--sidebar-data (org-supertask--compute-sidebar org-supertask--db)
        org-supertask--scan-ticks (mapcar (lambda (b) (cons b (buffer-chars-modified-tick b)))
                                          (org-supertask--live-buffers))
        org-supertask--scan-clock (org-supertask--clock-state)))

(defun org-supertask--stale-p ()
  "Return non-nil when the files changed since the last scan."
  (or (null org-supertask--db)
      (cl-some (lambda (c) (or (not (buffer-live-p (car c)))
                               (/= (buffer-chars-modified-tick (car c)) (cdr c))))
               org-supertask--scan-ticks)
      (not (equal org-supertask--scan-clock (org-supertask--clock-state)))))

(defun org-supertask--dashboard ()
  "Return the live dashboard buffer, or nil."
  (when-let* ((buf (get-buffer org-supertask-buffer-name)))
    (and (with-current-buffer buf (derived-mode-p 'org-supertask-mode)) buf)))

(defun org-supertask--refresh (&optional focus)
  "Scan the files and redraw the dashboard; FOCUS is a marker to show."
  (when-let* ((buf (org-supertask--dashboard)))
    (with-current-buffer buf
      (org-supertask--rescan)
      (org-supertask--render focus))))


;;;; Dashboard: navigation and display

(defun org-supertask--ensure-dashboard ()
  "Signal an error outside the dashboard."
  (unless (derived-mode-p 'org-supertask-mode)
    (user-error "Use this command in the org-supertask dashboard (M-x org-supertask)")))

(defun org-supertask--line-kind ()
  "Return the kind of the selected line: `item', `group' or nil."
  (when-let* ((row (org-supertask--current-row)))
    (org-supertask-row-kind row)))

(defun org-supertask--item-at-point ()
  "Return the entry of the selected line.
On the header of a project, it is the project."
  (when-let* ((row (org-supertask--current-row)))
    (pcase (org-supertask-row-kind row)
      ('item (org-supertask-row-item row))
      ('group (org-supertask-group-item (org-supertask-row-group row))))))

(defun org-supertask--group-at-point ()
  "Return the group of the selected line."
  (when-let* ((row (org-supertask--current-row)))
    (org-supertask-row-group row)))

(defun org-supertask--goto-row (index &optional direction)
  "Select the row INDEX, or the nearest stop in DIRECTION, and draw."
  (setq org-supertask--cursor index)
  (org-supertask--fix-cursor direction)
  (org-supertask--draw))

(defun org-supertask--step (n)
  "Move the cursor N stops down (up when N is negative)."
  (let ((dir (if (< n 0) -1 1))
        (i org-supertask--cursor)
        (count (abs n))
        (len (length org-supertask--rows)))
    (while (> count 0)
      (let ((j (+ i dir)))
        (while (and (>= j 0) (< j len)
                    (not (org-supertask--row-stop-p (aref org-supertask--rows j))))
          (setq j (+ j dir)))
        (if (and (>= j 0) (< j len)) (setq i j) (setq count 1)))
      (cl-decf count))
    (setq org-supertask--cursor i)
    (org-supertask--draw)))

(defun org-supertask-next-line (&optional n)
  "Select the next line; with N, move N lines."
  (interactive "p")
  (org-supertask--ensure-dashboard)
  (org-supertask--step (or n 1)))

(defun org-supertask-previous-line (&optional n)
  "Select the previous line; with N, move N lines."
  (interactive "p")
  (org-supertask--ensure-dashboard)
  (org-supertask--step (- (or n 1))))

(defun org-supertask-first-line ()
  "Select the first line."
  (interactive)
  (org-supertask--ensure-dashboard)
  (org-supertask--goto-row 0 1))

(defun org-supertask-last-line ()
  "Select the last line."
  (interactive)
  (org-supertask--ensure-dashboard)
  (org-supertask--goto-row (max 0 (1- (length org-supertask--rows))) -1))

(defun org-supertask--page (fraction)
  "Move the cursor by FRACTION of the list height."
  (let* ((height (plist-get (or org-supertask--geo (org-supertask--geometry)) :height))
         (n (max 1 (round (* (abs fraction) height))))
         (target (max 0 (min (1- (length org-supertask--rows))
                             (+ org-supertask--cursor (if (< fraction 0) (- n) n))))))
    (setq org-supertask--top (max 0 (+ org-supertask--top (if (< fraction 0) (- n) n))))
    (org-supertask--goto-row target (if (< fraction 0) -1 1))))

(defun org-supertask-half-page-down ()
  "Move half a page down."
  (interactive)
  (org-supertask--ensure-dashboard)
  (org-supertask--page 0.5))

(defun org-supertask-half-page-up ()
  "Move half a page up."
  (interactive)
  (org-supertask--ensure-dashboard)
  (org-supertask--page -0.5))

(defun org-supertask-page-down ()
  "Move a page down."
  (interactive)
  (org-supertask--ensure-dashboard)
  (org-supertask--page 1.0))

(defun org-supertask-page-up ()
  "Move a page up."
  (interactive)
  (org-supertask--ensure-dashboard)
  (org-supertask--page -1.0))

(defun org-supertask--recenter (where)
  "Scroll the list so that the cursor is at WHERE: `top', `center' or `bottom'."
  (let ((height (plist-get (or org-supertask--geo (org-supertask--geometry)) :height)))
    (setq org-supertask--top
          (max 0 (pcase where
                   ('top (- org-supertask--cursor org-supertask-scroll-margin))
                   ('bottom (- org-supertask--cursor (- height 1 org-supertask-scroll-margin)))
                   (_ (- org-supertask--cursor (/ height 2))))))
    (org-supertask--draw)))

(defun org-supertask-scroll-cursor-top ()
  "Scroll the list to show the selected line at the top."
  (interactive)
  (org-supertask--recenter 'top))

(defun org-supertask-scroll-cursor-center ()
  "Scroll the list to show the selected line in the middle."
  (interactive)
  (org-supertask--recenter 'center))

(defun org-supertask-scroll-cursor-bottom ()
  "Scroll the list to show the selected line at the bottom."
  (interactive)
  (org-supertask--recenter 'bottom))

(defun org-supertask--group-start (index)
  "Return the index of the header of the group of row INDEX."
  (let ((i index))
    (while (and (> i 0) (not (eq (org-supertask-row-kind (aref org-supertask--rows i)) 'group)))
      (cl-decf i))
    i))

(defun org-supertask--jump-group (dir)
  "Select the first line of the next group in DIR (1 or -1)."
  (let* ((len (length org-supertask--rows))
         (start (org-supertask--group-start org-supertask--cursor))
         (i (if (> dir 0) (1+ org-supertask--cursor) (1- start))))
    (while (and (>= i 0) (< i len) (not (eq (org-supertask-row-kind (aref org-supertask--rows i)) 'group)))
      (setq i (+ i dir)))
    (when (and (>= i 0) (< i len))
      (when (< dir 0) (setq i (org-supertask--group-start i)))
      (org-supertask--goto-row i 1))))

(defun org-supertask-next-group ()
  "Select the first line of the next group."
  (interactive)
  (org-supertask--ensure-dashboard)
  (org-supertask--jump-group 1))

(defun org-supertask-previous-group ()
  "Select the first line of the previous group."
  (interactive)
  (org-supertask--ensure-dashboard)
  (org-supertask--jump-group -1))

(defun org-supertask-open (&optional other-window)
  "Show the entry at point in its Org file.
With OTHER-WINDOW, use another window."
  (interactive)
  (org-supertask--ensure-dashboard)
  (let* ((item (org-supertask--item-at-point))
         (box (and (not item) (org-supertask--group-at-point)
                   (org-supertask-group-box (org-supertask--group-at-point))))
         (marker (cond (item (org-supertask--item-marker-checked item))
                       (box (org-supertask-box-marker box))))
         (buf (cond (marker (marker-buffer marker))
                    (box (org-supertask--file-buffer (org-supertask-box-file box))))))
    (unless buf (user-error "Nothing to open here"))
    (if other-window (switch-to-buffer-other-window buf) (pop-to-buffer-same-window buf))
    (when marker
      (when (or (< marker (point-min)) (> marker (point-max))) (widen))
      (goto-char marker)
      (org-fold-show-context 'agenda)
      (org-fold-show-entry)
      (recenter))))

(defun org-supertask-open-other-window ()
  "Show the entry at point in its Org file, in another window."
  (interactive)
  (org-supertask-open t))

(defun org-supertask-quit ()
  "Leave the dashboard."
  (interactive)
  (quit-window))

(defun org-supertask-refresh ()
  "Scan the files again and redraw the dashboard."
  (interactive)
  (org-supertask--ensure-dashboard)
  (org-supertask--rescan)
  (org-supertask--render)
  (message "org-supertask: %d entries" (length (org-supertask-db-items org-supertask--db))))

(defun org-supertask--revert (&rest _)
  "Revert function of the dashboard."
  (org-supertask--rescan)
  (org-supertask--render))

(defun org-supertask--set-collapsed (key collapse)
  "Collapse the group KEY when COLLAPSE is non-nil, else expand it."
  (setq org-supertask--collapsed
        (if collapse
            (cl-adjoin key org-supertask--collapsed :test #'equal)
          (delete key (copy-sequence org-supertask--collapsed))))
  (org-supertask--rebuild-rows)
  (setq org-supertask--cursor (or (org-supertask--find-row (concat "group:" key)) 0))
  (org-supertask--fix-cursor)
  (org-supertask--draw))

(defun org-supertask--current-group-key ()
  "Return the key of the group of the selected line, or signal an error."
  (let ((g (org-supertask--group-at-point)))
    (unless (and g (not (eq (org-supertask-group-kind g) 'flat)))
      (user-error "No group here"))
    (org-supertask-group-key g)))

(defun org-supertask-toggle-group ()
  "Fold or unfold the group of the selected line."
  (interactive)
  (org-supertask--ensure-dashboard)
  (let ((key (org-supertask--current-group-key)))
    (org-supertask--set-collapsed key (not (member key org-supertask--collapsed)))))

(defun org-supertask-toggle ()
  "Fold or unfold the group of the selected line."
  (interactive)
  (org-supertask-toggle-group))

(defun org-supertask-open-group ()
  "Unfold the group of the selected line."
  (interactive)
  (org-supertask--ensure-dashboard)
  (org-supertask--set-collapsed (org-supertask--current-group-key) nil))

(defun org-supertask-close-group ()
  "Fold the group of the selected line."
  (interactive)
  (org-supertask--ensure-dashboard)
  (org-supertask--set-collapsed (org-supertask--current-group-key) t))

(defun org-supertask-expand-all ()
  "Unfold every group."
  (interactive)
  (org-supertask--ensure-dashboard)
  (setq org-supertask--collapsed nil)
  (org-supertask--render))

(defun org-supertask-collapse-all ()
  "Fold every group."
  (interactive)
  (org-supertask--ensure-dashboard)
  (let ((key (when-let* ((g (org-supertask--group-at-point)))
               (concat "group:" (org-supertask-group-key g)))))
    (setq org-supertask--collapsed
          (cl-loop for g in org-supertask--groups-cache
                   unless (eq (org-supertask-group-kind g) 'flat)
                   collect (org-supertask-group-key g)))
    (org-supertask--render nil key)))

(defun org-supertask-cycle-all ()
  "Unfold every group when one is folded, else fold them all."
  (interactive)
  (if org-supertask--collapsed (org-supertask-expand-all) (org-supertask-collapse-all)))

(defun org-supertask-toggle-show-done ()
  "Show or hide the done entries."
  (interactive)
  (org-supertask--ensure-dashboard)
  (setq org-supertask--show-done (not org-supertask--show-done))
  (org-supertask--render)
  (message "Done entries %s" (if org-supertask--show-done "shown" "hidden")))

(defun org-supertask-set-view (view)
  "Show the dashboard in VIEW."
  (interactive (list (intern (completing-read "View: " (mapcar #'symbol-name org-supertask--views)
                                              nil t))))
  (org-supertask--ensure-dashboard)
  (setq org-supertask--view view
        org-supertask--top 0)
  (org-supertask--render)
  (message "%s view" (org-supertask--view-name view)))

(defun org-supertask-next-view (&optional n)
  "Show the next view; with N, move N views."
  (interactive "p")
  (org-supertask--ensure-dashboard)
  (org-supertask-set-view (org-supertask--cycle org-supertask--view org-supertask--views (or n 1))))

(defun org-supertask-previous-view (&optional n)
  "Show the previous view; with N, move N views."
  (interactive "p")
  (org-supertask-next-view (- (or n 1))))

(defun org-supertask-view-projects () "Show the projects view." (interactive) (org-supertask-set-view 'projects))
(defun org-supertask-view-agenda () "Show the agenda view." (interactive) (org-supertask-set-view 'agenda))
(defun org-supertask-view-states () "Show the states view." (interactive) (org-supertask-set-view 'states))
(defun org-supertask-view-priority () "Show the priority view." (interactive) (org-supertask-set-view 'priority))
(defun org-supertask-view-meetings () "Show the meetings view." (interactive) (org-supertask-set-view 'meetings))
(defun org-supertask-view-list () "Show the todo.txt-like list view." (interactive) (org-supertask-set-view 'list))
(defun org-supertask-view-done () "Show the done entries, the latest first." (interactive) (org-supertask-set-view 'done))

(defun org-supertask-cycle-sort ()
  "Change the order of the entries inside the groups."
  (interactive)
  (org-supertask--ensure-dashboard)
  (setq org-supertask--sort (org-supertask--cycle org-supertask--sort org-supertask--sorts 1))
  (org-supertask--render)
  (message "Sort: %s" org-supertask--sort))

(defun org-supertask-cycle-theme ()
  "Use the next color theme."
  (interactive)
  (org-supertask--ensure-dashboard)
  (setq org-supertask--current-theme
        (org-supertask--cycle (org-supertask--theme-name) (org-supertask--theme-names) 1))
  (org-supertask--draw)
  (message "Theme: %s" org-supertask--current-theme))

(defun org-supertask-toggle-sidebar ()
  "Show or hide the FILTERS pane."
  (interactive)
  (org-supertask--ensure-dashboard)
  (setq org-supertask--sidebar-p (not org-supertask--sidebar-p))
  (org-supertask--draw))

(defun org-supertask-toggle-detail ()
  "Show or hide the DETAIL pane."
  (interactive)
  (org-supertask--ensure-dashboard)
  (setq org-supertask--detail-p (not org-supertask--detail-p))
  (org-supertask--draw))

(defun org-supertask-toggle-line-numbers ()
  "Show or hide the numbers of the entries."
  (interactive)
  (org-supertask--ensure-dashboard)
  (setq org-supertask--line-numbers (not org-supertask--line-numbers))
  (org-supertask--draw))

(defun org-supertask-toggle-density ()
  "Switch between the compact and the comfortable spacing."
  (interactive)
  (org-supertask--ensure-dashboard)
  (org-supertask--change-setting 'density 1)
  (org-supertask--fix-cursor)
  (org-supertask--draw)
  (message "Density: %s" org-supertask--density))


;;;; Dashboard: multi-selection

(defvar org-supertask-select-mode-map (make-sparse-keymap)
  "Keymap active while lines are selected; see `org-supertask--select-bindings'.")

(define-minor-mode org-supertask-select-mode
  "Minor mode of the dashboard while lines are selected."
  :lighter nil
  :keymap org-supertask-select-mode-map)

(defun org-supertask--select-off ()
  "End the multi-selection."
  (setq org-supertask--anchor nil)
  (when org-supertask-select-mode (org-supertask-select-mode -1)))

(defun org-supertask-toggle-select ()
  "Start selecting lines from the selected one, or end the selection.
Move with j and k, then act on every selected entry with x, X, t,
p, +, -, s, D, H, L, @, m or d."
  (interactive)
  (org-supertask--ensure-dashboard)
  ;; Lines are selected in the list.
  (unless (eq org-supertask--focus 'list) (org-supertask--focus-modes 'list))
  (if org-supertask--anchor
      (org-supertask--select-off)
    (when-let* ((row (org-supertask--current-row)))
      (setq org-supertask--anchor (org-supertask-row-key row))
      (org-supertask-select-mode 1)))
  (org-supertask--draw))

(defun org-supertask-select-cancel ()
  "End the multi-selection."
  (interactive)
  (org-supertask--select-off)
  (org-supertask--draw))


;;;; Dashboard: panes

(defvar org-supertask-sidebar-mode-map (make-sparse-keymap)
  "Keymap active while the FILTERS pane has the focus.
See `org-supertask--sidebar-bindings'.")

(define-minor-mode org-supertask-sidebar-mode
  "Minor mode of the dashboard while the FILTERS pane has the focus.
j and k move, RET shows only what the line stands for, such as a
project (RET again shows everything), c clears the selection, ESC or
q gives the focus back to the list."
  :lighter nil
  :keymap org-supertask-sidebar-mode-map
  (when (fboundp 'evil-normalize-keymaps) (evil-normalize-keymaps)))

(defvar org-supertask-detail-mode-map (make-sparse-keymap)
  "Keymap active while the DETAIL pane has the focus.
See `org-supertask--detail-bindings'.")

(define-minor-mode org-supertask-detail-mode
  "Minor mode of the dashboard while the DETAIL pane has the focus.
j and k scroll the details, which show all the notes; ESC or q gives
the focus back to the list."
  :lighter nil
  :keymap org-supertask-detail-mode-map
  (when (fboundp 'evil-normalize-keymaps) (evil-normalize-keymaps)))

(defun org-supertask--focus-modes (pane)
  "Make PANE the focused pane, with its minor mode, without drawing."
  (setq org-supertask--focus pane)
  (unless (eq (and org-supertask-sidebar-mode t) (eq pane 'sidebar))
    (org-supertask-sidebar-mode (if (eq pane 'sidebar) 1 -1)))
  (unless (eq (and org-supertask-detail-mode t) (eq pane 'detail))
    (org-supertask-detail-mode (if (eq pane 'detail) 1 -1))))

(defun org-supertask--panes ()
  "Return the panes shown, from left to right."
  (let ((geo (org-supertask--geometry)))
    (delq nil (list (and (> (plist-get geo :sw) 0) 'sidebar)
                    'list
                    (and (> (plist-get geo :dw) 0) 'detail)))))

(defun org-supertask--set-focus (pane)
  "Give the focus to PANE, `sidebar', `list' or `detail', and draw."
  (unless (eq pane 'list) (org-supertask--select-off))
  (pcase pane
    ('sidebar (org-supertask--side-fix-cursor))
    ('detail (setq org-supertask--detail-scroll 0)))
  (org-supertask--focus-modes pane)
  (org-supertask--draw))

(defun org-supertask--leave-window (direction)
  "Select the window in DIRECTION, `left' or `right', when there is one.
That is what \\`C-w h' and \\`C-w l' do outside the dashboard."
  (let ((command (if (fboundp 'evil-window-left)
                     (if (eq direction 'left) 'evil-window-left 'evil-window-right)
                   (if (eq direction 'left) 'windmove-left 'windmove-right))))
    (condition-case nil
        (call-interactively command)
      (error
       (message "No pane or window on the %s%s" direction
                (cond ((and (eq direction 'left) (not org-supertask--sidebar-p))
                       " ([ shows the FILTERS pane)")
                      ((and (eq direction 'right) (not org-supertask--detail-p))
                       " (] shows the DETAIL pane)")
                      (t "")))))))

(defun org-supertask--focus-step (step)
  "Move the focus STEP panes to the right (left when STEP is -1).
Past the last pane, select the window on that side."
  (let* ((panes (org-supertask--panes))
         (i (or (cl-position org-supertask--focus panes) (cl-position 'list panes)))
         (j (+ i step)))
    (if (and (>= j 0) (< j (length panes)))
        (org-supertask--set-focus (nth j panes))
      (org-supertask--leave-window (if (< step 0) 'left 'right)))))

(defun org-supertask-focus-left ()
  "Give the focus to the pane on the left: DETAIL, list, FILTERS.
On the leftmost pane, select the window on the left, as \\`C-w h' does
elsewhere."
  (interactive)
  (org-supertask--ensure-dashboard)
  (org-supertask--focus-step -1))

(defun org-supertask-focus-right ()
  "Give the focus to the pane on the right: FILTERS, list, DETAIL.
On the rightmost pane, select the window on the right, as \\`C-w l'
does elsewhere."
  (interactive)
  (org-supertask--ensure-dashboard)
  (org-supertask--focus-step 1))

(defun org-supertask--focus-pane (pane show-variable label)
  "Give the focus to PANE, shown with SHOW-VARIABLE; LABEL names it."
  (org-supertask--ensure-dashboard)
  (unless (symbol-value show-variable)
    (set show-variable t))
  (if (memq pane (org-supertask--panes))
      (org-supertask--set-focus pane)
    (org-supertask--draw)
    (user-error "The window is too narrow for the %s pane" label)))

(defun org-supertask-focus-sidebar ()
  "Give the focus to the FILTERS pane, showing it when it is hidden."
  (interactive)
  (org-supertask--focus-pane 'sidebar 'org-supertask--sidebar-p "FILTERS"))

(defun org-supertask-focus-detail ()
  "Give the focus to the DETAIL pane, showing it when it is hidden."
  (interactive)
  (org-supertask--focus-pane 'detail 'org-supertask--detail-p "DETAIL"))

(defun org-supertask-focus-list ()
  "Give the focus back to the list."
  (interactive)
  (org-supertask--ensure-dashboard)
  (org-supertask--set-focus 'list))

(defun org-supertask-sidebar-next (&optional n)
  "Move the cursor of the FILTERS pane N lines down (default 1)."
  (interactive "p")
  (org-supertask--ensure-dashboard)
  (let* ((tokens (org-supertask--side-tokens))
         (i (org-supertask--side-fix-cursor)))
    (when tokens
      (setq org-supertask--side-token
            (nth (max 0 (min (1- (length tokens)) (+ i (or n 1)))) tokens)))
    (org-supertask--draw)))

(defun org-supertask-sidebar-previous (&optional n)
  "Move the cursor of the FILTERS pane N lines up (default 1)."
  (interactive "p")
  (org-supertask-sidebar-next (- (or n 1))))

(defun org-supertask-sidebar-first ()
  "Move the cursor of the FILTERS pane to its first line."
  (interactive)
  (org-supertask-sidebar-next most-negative-fixnum))

(defun org-supertask-sidebar-last ()
  "Move the cursor of the FILTERS pane to its last line."
  (interactive)
  (org-supertask-sidebar-next most-positive-fixnum))

(defun org-supertask--half-height ()
  "Return half the height of the panes."
  (max 1 (/ (plist-get (or org-supertask--geo (org-supertask--geometry)) :height) 2)))

(defun org-supertask-sidebar-half-page-down ()
  "Move the cursor of the FILTERS pane half a page down."
  (interactive)
  (org-supertask-sidebar-next (org-supertask--half-height)))

(defun org-supertask-sidebar-half-page-up ()
  "Move the cursor of the FILTERS pane half a page up."
  (interactive)
  (org-supertask-sidebar-next (- (org-supertask--half-height))))

(defun org-supertask-sidebar-select ()
  "Show only what the FILTERS line under the cursor stands for.
On a project, the list shows that project only; on the selected
project, the list shows everything again.  On Clear selection,
remove the selection, see `org-supertask-clear-selection'."
  (interactive)
  (org-supertask--ensure-dashboard)
  (org-supertask--side-fix-cursor)
  (pcase org-supertask--side-token
    ('nil (user-error "Nothing to select"))
    ('clear (org-supertask-clear-selection))
    (token (org-supertask--filter-toggle-token token))))

(defun org-supertask-clear-selection ()
  "Show every entry again: remove what is selected in the FILTERS pane.
The projects, tags, states and files are removed from the filter;
words typed with \\[org-supertask-filter] stay (\\[org-supertask-filter-clear] removes everything)."
  (interactive)
  (org-supertask--ensure-dashboard)
  (let* ((tokens (org-supertask--tokenize (or org-supertask--filter "")))
         (keep (cl-remove-if #'org-supertask--pane-kind-p tokens)))
    (when (equal keep tokens)
      (user-error "Nothing is selected in the FILTERS pane"))
    ;; The cursor goes back to what was selected.
    (when (memq org-supertask--side-token '(nil clear))
      (setq org-supertask--side-token
            (cl-find-if (lambda (tok) (and (stringp tok) (org-supertask--token-active-p tok)))
                        (org-supertask--side-tokens))))
    (org-supertask--set-filter-tokens keep)
    (message "Selection cleared%s" (if keep (concat "; filter: " (string-join keep " ")) ""))))

(defun org-supertask-detail-scroll-down (&optional n)
  "Scroll the DETAIL pane N lines down (default 1)."
  (interactive "p")
  (org-supertask--ensure-dashboard)
  (setq org-supertask--detail-scroll (max 0 (+ org-supertask--detail-scroll (or n 1))))
  (org-supertask--draw))

(defun org-supertask-detail-scroll-up (&optional n)
  "Scroll the DETAIL pane N lines up (default 1)."
  (interactive "p")
  (org-supertask-detail-scroll-down (- (or n 1))))

(defun org-supertask-detail-half-page-down ()
  "Scroll the DETAIL pane half a page down."
  (interactive)
  (org-supertask-detail-scroll-down (org-supertask--half-height)))

(defun org-supertask-detail-half-page-up ()
  "Scroll the DETAIL pane half a page up."
  (interactive)
  (org-supertask-detail-scroll-down (- (org-supertask--half-height))))

(defun org-supertask-detail-top ()
  "Show the top of the DETAIL pane."
  (interactive)
  (org-supertask-detail-scroll-down most-negative-fixnum))

(defun org-supertask-detail-bottom ()
  "Show the bottom of the DETAIL pane."
  (interactive)
  (org-supertask-detail-scroll-down most-positive-fixnum))


;;;; Dashboard: help, command palette and settings

(defun org-supertask--read-overlay-key ()
  "Read a key for a screen drawn over the dashboard."
  (let ((key (read-key)))
    (if (memq key '(escape ?\C-g ?\e)) 'cancel key)))

(defun org-supertask-help ()
  "Show the keys of the dashboard.  ? or q closes it."
  (interactive)
  (org-supertask--ensure-dashboard)
  (let ((scroll 0))
    (unwind-protect
        (catch 'done
          (while t
            (setq org-supertask--overlay (list 'help scroll))
            (org-supertask--draw)
            (setq scroll (nth 1 org-supertask--overlay))
            (let ((key (org-supertask--read-overlay-key)))
              (pcase key
                ((or ?j 'down ?\C-n) (cl-incf scroll))
                ((or ?k 'up ?\C-p) (setq scroll (max 0 (1- scroll))))
                ((or ?\C-d 'next ?\s) (cl-incf scroll 10))
                ((or ?\C-u 'prior) (setq scroll (max 0 (- scroll 10))))
                (_ (throw 'done nil))))))
      (setq org-supertask--overlay nil)
      (org-supertask--draw))))

(defun org-supertask-command-palette ()
  "Run a command chosen by typing a part of its name."
  (interactive)
  (org-supertask--ensure-dashboard)
  (let ((query "") (selected 0) (chosen nil))
    (unwind-protect
        (catch 'done
          (while t
            (let ((matches (org-supertask--palette-matches query)))
              (setq selected (max 0 (min selected (1- (length matches)))))
              (setq org-supertask--overlay (list 'palette query selected matches))
              (org-supertask--draw)
              (let ((key (org-supertask--read-overlay-key)))
                (cond ((eq key 'cancel) (throw 'done nil))
                      ((memq key '(?\r return ?\n))
                       (setq chosen (nth 1 (nth selected matches)))
                       (throw 'done nil))
                      ((memq key '(down ?\C-n tab ?\t)) (cl-incf selected))
                      ((memq key '(up ?\C-p backtab)) (setq selected (max 0 (1- selected))))
                      ((memq key '(?\d backspace))
                       (setq query (substring query 0 (max 0 (1- (length query))))
                             selected 0))
                      ((eq key ?\C-u) (setq query "" selected 0))
                      ((and (characterp key) (>= key ?\s))
                       (setq query (concat query (string key)) selected 0)))))))
      (setq org-supertask--overlay nil)
      (org-supertask--draw))
    (when chosen
      (setq this-command chosen)
      (call-interactively chosen))))

(defun org-supertask-settings ()
  "Change the display settings of the dashboard."
  (interactive)
  (org-supertask--ensure-dashboard)
  (let ((selected 0)
        (n (length org-supertask--settings))
        (result nil))
    (unwind-protect
        (setq result
              (catch 'org-supertask-settings
                (catch 'done
                  (while t
                    (setq org-supertask--overlay (list 'settings selected))
                    (org-supertask--draw)
                    (let ((key (org-supertask--read-overlay-key))
                          (setting (car (nth selected org-supertask--settings))))
                      (pcase key
                        ((or ?j 'down ?\C-n) (setq selected (mod (1+ selected) n)))
                        ((or ?k 'up ?\C-p) (setq selected (mod (1- selected) n)))
                        ((or ?\r 'return ?l 'right ?\s) (org-supertask--change-setting setting 1))
                        ((or ?h 'left) (org-supertask--change-setting setting -1))
                        (_ (throw 'done nil))))))))
      (setq org-supertask--overlay nil)
      (org-supertask--fix-cursor)
      (org-supertask--draw))
    (when (eq result 'customize)
      (customize-group 'org-supertask))))

(defun org-supertask-copy-settings ()
  "Copy the display settings in use as Elisp, for your configuration."
  (interactive)
  (let ((form (format "(setq org-supertask-theme '%s
      org-supertask-density '%s
      org-supertask-line-numbers %s
      org-supertask-show-sidebar %s
      org-supertask-show-detail %s
      org-supertask-priority-style '%s
      org-supertask-date-style '%s
      org-supertask-default-sort '%s
      org-supertask-show-done %s
      org-supertask-auto-save %s)"
                      (org-supertask--theme-name)
                      (or org-supertask--density org-supertask-density)
                      (if (if (derived-mode-p 'org-supertask-mode) org-supertask--line-numbers
                            org-supertask-line-numbers) "t" "nil")
                      (if (if (derived-mode-p 'org-supertask-mode) org-supertask--sidebar-p
                            org-supertask-show-sidebar) "t" "nil")
                      (if (if (derived-mode-p 'org-supertask-mode) org-supertask--detail-p
                            org-supertask-show-detail) "t" "nil")
                      org-supertask-priority-style
                      org-supertask-date-style
                      (or org-supertask--sort org-supertask-default-sort)
                      (if (if (derived-mode-p 'org-supertask-mode) org-supertask--show-done
                            org-supertask-show-done) "t" "nil")
                      (if org-supertask-auto-save "t" "nil"))))
    (kill-new form)
    (message "Copied the settings: paste them in your config.el")))


;;;; Dashboard: mouse

(defun org-supertask-mouse-select (event)
  "Select the line clicked with EVENT, or filter by the FILTERS entry clicked.
A click on a line of the list gives it the focus; a click on Clear
selection clears the selection of the FILTERS pane."
  (interactive "e")
  (let* ((posn (event-start event))
         (win (posn-window posn))
         (pos (posn-point posn)))
    (when (and (windowp win) pos)
      (with-current-buffer (window-buffer win)
        (when (derived-mode-p 'org-supertask-mode)
          (select-window win)
          (let ((row (get-text-property pos 'org-supertask-row))
                (token (get-text-property pos 'org-supertask-token)))
            (cond (row (unless (eq org-supertask--focus 'list) (org-supertask--focus-modes 'list))
                       (org-supertask--goto-row row 1))
                  ((eq token 'clear) (org-supertask-clear-selection))
                  (token (setq org-supertask--side-token token)
                         (org-supertask--filter-toggle-token token)))))))))

(defun org-supertask-mouse-open (event)
  "Open in its Org file the entry double-clicked with EVENT.
A double click elsewhere, such as on the FILTERS pane, does nothing
more than the first click did."
  (interactive "e")
  (let* ((posn (event-start event))
         (win (posn-window posn))
         (pos (posn-point posn)))
    (when (and (windowp win) pos)
      (with-current-buffer (window-buffer win)
        (when-let* (((derived-mode-p 'org-supertask-mode))
                    (row (get-text-property pos 'org-supertask-row)))
          (select-window win)
          (org-supertask--goto-row row 1)
          (org-supertask-open))))))

(defun org-supertask-scroll-down (&optional n)
  "Scroll the list N lines down (default 3)."
  (interactive "p")
  (org-supertask--ensure-dashboard)
  (let ((height (plist-get (or org-supertask--geo (org-supertask--geometry)) :height))
        (n (if (and n (/= n 1)) n 3)))
    (setq org-supertask--top (max 0 (min (+ org-supertask--top n)
                                         (max 0 (- (length org-supertask--rows) height)))))
    (when (< org-supertask--cursor org-supertask--top)
      (setq org-supertask--cursor org-supertask--top)
      (org-supertask--fix-cursor 1))
    (org-supertask--draw)))

(defun org-supertask-scroll-up (&optional n)
  "Scroll the list N lines up (default 3)."
  (interactive "p")
  (org-supertask--ensure-dashboard)
  (let ((height (plist-get (or org-supertask--geo (org-supertask--geometry)) :height))
        (n (if (and n (/= n 1)) n 3)))
    (setq org-supertask--top (max 0 (- org-supertask--top n)))
    (when (> org-supertask--cursor (+ org-supertask--top height -1))
      (setq org-supertask--cursor (+ org-supertask--top height -1))
      (org-supertask--fix-cursor -1))
    (org-supertask--draw)))

(defun org-supertask--post-command ()
  "Select the line the point moved to, or put the point back on the selection."
  (when (and (derived-mode-p 'org-supertask-mode)
             org-supertask--geo
             (not org-supertask--overlay)
             (eq (current-buffer) (window-buffer (selected-window))))
    (let ((row (get-text-property (point) 'org-supertask-row)))
      ;; Only with the focus in the list: in the other panes, a motion
      ;; that reaches the list must not change its selection.
      (if (and (eq org-supertask--focus 'list)
               (integerp row) (/= row org-supertask--cursor)
               (org-supertask--row-stop-p (org-supertask--row row)))
          (progn (setq org-supertask--cursor row)
                 (org-supertask--draw))
        (let ((pos (point)))
          (org-supertask--place-point org-supertask--geo)
          (unless (= pos (point))
            (set-window-point (selected-window) (point))))))))


;;;; Dashboard: filter

(defvar org-supertask-minibuffer-map
  (let ((map (make-sparse-keymap)))
    (set-keymap-parent map minibuffer-local-map)
    (define-key map (kbd "TAB") #'completion-at-point)
    map)
  "Keymap of the org-supertask prompts: TAB completes +projects and @tags.")

(defun org-supertask--capf ()
  "Complete +projects, @tags, is: and keywords in the minibuffer."
  (when-let* ((db org-supertask--capf-db))
    (let* ((end (point))
           (beg (save-excursion (skip-chars-backward "^ \t" (minibuffer-prompt-end)) (point)))
           (tok (buffer-substring-no-properties beg end)))
      (cond
       ((string-prefix-p "+" tok) (list (1+ beg) end (org-supertask--project-tokens db)))
       ((string-prefix-p "@" tok) (list (1+ beg) end (org-supertask--all-tags db)))
       ((string-prefix-p "is:" tok)
        (list (+ beg 3) end (append '("open" "done" "overdue" "today" "meeting" "project"
                                      "task" "clocking" "clocked" "nodate" "repeat" "desc")
                                    (mapcar #'downcase (org-supertask-db-keywords db)))))
       ((= beg (minibuffer-prompt-end)) (list beg end (org-supertask-db-keywords db)))))))

(defun org-supertask--read-line (prompt db &optional initial history)
  "Read a todo.txt-like line with PROMPT, completing names from DB.
INITIAL is the initial input and HISTORY the history variable."
  (let ((org-supertask--capf-db db))
    (minibuffer-with-setup-hook
        (lambda () (add-hook 'completion-at-point-functions #'org-supertask--capf nil t))
      (read-from-minibuffer prompt initial org-supertask-minibuffer-map nil
                            (or history 'org-supertask-add-history)))))

(defun org-supertask-filter ()
  "Filter the dashboard, updating the list while you type.
Words match titles, projects and tags.  +proj filters by project,
@tag by tag, (A) or pri:a by priority, BUG or is:bug by state,
is:open/done/overdue/today/meeting/project/clocking/repeat,
due:today/week/overdue/none/+3d/2026-12-24, sched:... likewise.
-token negates.  An empty filter shows everything."
  (interactive)
  (org-supertask--ensure-dashboard)
  (let ((dash (current-buffer))
        (old org-supertask--filter))
    (setq org-supertask--filtering t
          org-supertask--top 0)
    (org-supertask--draw)
    (unwind-protect
        (condition-case nil
            (let ((input
                   (minibuffer-with-setup-hook
                       (lambda ()
                         (add-hook 'post-command-hook
                                   (lambda ()
                                     (let ((s (org-string-nw-p (minibuffer-contents-no-properties))))
                                       (when (buffer-live-p dash)
                                         (with-current-buffer dash
                                           (unless (equal s org-supertask--filter)
                                             (setq org-supertask--filter s
                                                   org-supertask--top 0)
                                             (ignore-errors (org-supertask--render)))))))
                                   nil t))
                     (org-supertask--read-line "Filter: " org-supertask--db old
                                               'org-supertask-filter-history))))
              (setq org-supertask--filter (org-string-nw-p (string-trim input))))
          (quit (with-current-buffer dash
                  (setq org-supertask--filter old))))
      (when (buffer-live-p dash)
        (with-current-buffer dash
          (setq org-supertask--filtering nil)
          (org-supertask--render))))))

(defun org-supertask--token-kind (token)
  "Return the kind of the filter TOKEN.
That is `project', `tag', `file', `state' or `priority', or nil for
words, negated tokens and the other is: filters.  A state is a
keyword, written as KEYWORD or is:keyword; is:done or is:meeting are
not states but filters of their own."
  (let ((keywords (and org-supertask--db (org-supertask-db-keywords org-supertask--db)))
        (case-fold-search nil))
    (cond ((and (> (length token) 1) (string-prefix-p "-" token)) nil)
          ((string-prefix-p "+" token) 'project)
          ((string-match-p "\\`[@:]" token) 'tag)
          ((string-prefix-p "file:" token) 'file)
          ((let ((case-fold-search t))
             (string-match-p "\\`\\(?:([a-z])\\|#[a-z]\\|pri:\\(?:[a-z]\\|none\\|-\\)\\)\\'" token))
           'priority)
          ((member token keywords) 'state)
          ((and (string-match "\\`is:\\(.+\\)\\'" token)
                (not (member (downcase (match-string 1 token)) org-supertask--is-names))
                (cl-find (upcase (match-string 1 token)) keywords :test #'equal))
           'state))))

(defun org-supertask--set-filter-tokens (tokens)
  "Make TOKENS the filter and redraw the dashboard."
  (setq org-supertask--filter (org-string-nw-p (string-join tokens " "))
        org-supertask--top 0)
  (org-supertask--render))

(defun org-supertask--filter-set-token (token)
  "Add TOKEN to the filter, in place of the tokens of its kind."
  (let ((kind (org-supertask--token-kind token)))
    (org-supertask--set-filter-tokens
     (append (cl-remove-if (lambda (tok) (and kind (eq (org-supertask--token-kind tok) kind)))
                           (org-supertask--tokenize (or org-supertask--filter "")))
             (list token)))))

(defun org-supertask--filter-toggle-token (token)
  "Add TOKEN to the filter, replacing the tokens of its kind, or remove it.
TOKEN is a +project, an @tag, a file: or a keyword, as listed in the
FILTERS pane."
  (let ((tokens (org-supertask--tokenize (or org-supertask--filter ""))))
    (if (member token tokens)
        (org-supertask--set-filter-tokens (remove token tokens))
      (org-supertask--filter-set-token token))
    ;; The filter comes from file contents: never use it as a format.
    (message (if org-supertask--filter "Filter: %s" "Filter cleared") org-supertask--filter)))

(defun org-supertask-filter-project ()
  "Show the entries of one project."
  (interactive)
  (org-supertask--ensure-dashboard)
  (org-supertask--filter-set-token
   (concat "+" (completing-read "Project: " (org-supertask--project-tokens org-supertask--db) nil t))))

(defun org-supertask-filter-tag ()
  "Show the entries having a tag."
  (interactive)
  (org-supertask--ensure-dashboard)
  (org-supertask--filter-set-token
   (concat "@" (completing-read "Tag: " (org-supertask--all-tags org-supertask--db) nil t))))

(defun org-supertask-filter-state ()
  "Show the entries in one state."
  (interactive)
  (org-supertask--ensure-dashboard)
  ;; The bare keyword: is:done would also match CANCELED and FIXED.
  (org-supertask--filter-set-token
   (completing-read "State: " (org-supertask-db-keywords org-supertask--db) nil t)))

(defun org-supertask-filter-priority ()
  "Show the entries with one priority."
  (interactive)
  (org-supertask--ensure-dashboard)
  (let ((p (org-supertask--read-priority)))
    (org-supertask--filter-set-token
     (if (eq p 'none) "pri:none" (format "pri:%c" (downcase p))))))

(defun org-supertask-filter-clear ()
  "Remove the filter."
  (interactive)
  (org-supertask--ensure-dashboard)
  (setq org-supertask--filter nil)
  (org-supertask--render)
  (message "Filter cleared"))


;;;; Dashboard: acting on entries

(defun org-supertask--targets ()
  "Return the entries to act on: the selected lines, else the one at point.
The header of a project stands for the whole project: it is only
used when the selection holds no entry line.  The selection ends."
  (org-supertask--ensure-dashboard)
  (let ((range (org-supertask--selection-range)))
    (if (not range)
        (list (or (org-supertask--item-at-point) (user-error "No entry here")))
      (let (entries groups)
        (cl-loop for i from (car range) to (cdr range)
                 for row = (aref org-supertask--rows i)
                 do (pcase (org-supertask-row-kind row)
                      ('item (cl-pushnew (org-supertask-row-item row) entries :test #'eq))
                      ('group (when-let* ((it (org-supertask-group-item (org-supertask-row-group row))))
                                (cl-pushnew it groups :test #'eq)))))
        (org-supertask--select-off)
        (or (nreverse entries) (nreverse groups)
            (user-error "No entry in the selection"))))))

(defun org-supertask--item-or-error ()
  "Return the entry at point, or signal an error."
  (org-supertask--ensure-dashboard)
  (or (org-supertask--item-at-point) (user-error "No entry here")))

(defun org-supertask--label (items verb)
  "Return an undo label for VERB applied to ITEMS."
  (if (cdr items)
      (format "%s %d entries" verb (length items))
    (format "%s \"%s\"" verb (org-supertask-item-title (car items)))))

(defun org-supertask--map-items (items fn)
  "Call FN with point on each of ITEMS, the last ones of each file first."
  (dolist (it (sort (copy-sequence items)
                    (lambda (a b) (> (org-supertask-item-marker a) (org-supertask-item-marker b)))))
    (org-supertask--with-item it (funcall fn it))))

(defun org-supertask-toggle-done ()
  "Complete the entries at point, or reopen them when they are done.
A BUG becomes FIXED (see `org-supertask-done-keyword-alist')."
  (interactive)
  (let ((items (org-supertask--targets)))
    (org-supertask--action (org-supertask--label items "complete/reopen")
      (dolist (it items)
        (let ((state (if (org-supertask-item-done it)
                         (org-supertask--reopen-keyword it)
                       (org-supertask--done-keyword-for (org-supertask-item-todo it)))))
          (org-supertask--with-item it (org-supertask--todo state it))))
      nil)))

(defun org-supertask-cancel ()
  "Cancel the entries at point, or reopen them when they are canceled."
  (interactive)
  (let ((items (org-supertask--targets)))
    (org-supertask--action (org-supertask--label items "cancel")
      (dolist (it items)
        (let ((state (if (equal (org-supertask-item-todo it) org-supertask-cancel-keyword)
                         (org-supertask--reopen-keyword it)
                       org-supertask-cancel-keyword)))
          (org-supertask--with-item it (org-supertask--todo state it))))
      nil)))

(defun org-supertask--read-state (&optional current)
  "Read a TODO keyword with Org's fast selection; CURRENT is the current one."
  (with-current-buffer (org-supertask--keyword-buffer)
    (if (and org-todo-key-trigger org-use-fast-todo-selection)
        (or (org-fast-todo-selection current) (user-error "No state selected"))
      (completing-read "State: " org-todo-keywords-1 nil t nil nil current))))

(defun org-supertask-set-state ()
  "Set the state of the entries at point with Org's fast selection."
  (interactive)
  (let ((items (org-supertask--targets)))
    (if (cdr items)
        (let ((state (org-supertask--read-state)))
          (org-supertask--action (org-supertask--label items (concat "set " state))
            (dolist (it items) (org-supertask--with-item it (org-supertask--todo state it)))
            nil))
      (org-supertask--action (org-supertask--label items "set state of")
        (org-supertask--with-item (car items)
          (org-supertask--todo current-prefix-arg (car items)))
        nil))))

(defun org-supertask--read-priority ()
  "Read a priority; return a character or `none'."
  (let* ((prios (org-supertask--priorities))
         (prompt (concat "Priority: "
                         (mapconcat (lambda (p)
                                      (format "[%c] %s" (downcase p)
                                              (propertize (org-supertask--priority-label p)
                                                          'face (org-supertask--priority-face p))))
                                    prios "  ")
                         "  [SPC] none: "))
         (chars (append (mapcar #'downcase prios) prios '(?\s ?n ?N ?0 ?- ?\d)))
         (ch (read-char-choice prompt chars)))
    (if (memq (upcase ch) prios) (upcase ch) 'none)))

(defun org-supertask-set-priority ()
  "Set the priority of the entries at point: A HIGH, B MEDIUM, C LOW or none."
  (interactive)
  (let* ((items (org-supertask--targets))
         (p (org-supertask--read-priority)))
    (org-supertask--action (org-supertask--label items "set priority of")
      (dolist (it items) (org-supertask--with-item it (org-supertask--set-priority-here p)))
      nil)))

(defun org-supertask--shift-priority (items up)
  "Raise the priority of ITEMS when UP is non-nil, else lower it."
  (let ((prios (org-supertask--priorities)))
    (org-supertask--action (org-supertask--label items (if up "raise priority of" "lower priority of"))
      (dolist (it items)
        (org-supertask--with-item it
          (let* ((cur (nth 3 (org-heading-components)))
                 (i (and cur (cl-position cur prios)))
                 (new (if up
                          (cond ((null cur) (car (last prios)))
                                ((and i (> i 0)) (nth (1- i) prios))
                                (t cur))
                        (cond ((null cur) nil)
                              ((and i (< i (1- (length prios)))) (nth (1+ i) prios))
                              (t nil)))))
            (org-supertask--set-priority-here (or new 'none)))))
      nil)))

(defun org-supertask-priority-up ()
  "Raise the priority of the entries at point: none, LOW, MEDIUM, HIGH."
  (interactive)
  (org-supertask--shift-priority (org-supertask--targets) t))

(defun org-supertask-priority-down ()
  "Lower the priority of the entries at point: HIGH, MEDIUM, LOW, none."
  (interactive)
  (org-supertask--shift-priority (org-supertask--targets) nil))

(defun org-supertask-remove-priority ()
  "Remove the priority of the entries at point."
  (interactive)
  (let ((items (org-supertask--targets)))
    (org-supertask--action (org-supertask--label items "remove priority of")
      (dolist (it items) (org-supertask--with-item it (org-supertask--set-priority-here 'none)))
      nil)))

(defun org-supertask--plan (what arg)
  "Set the WHAT date (`scheduled' or `deadline') of the entries at point.
ARG is the prefix argument: \\[universal-argument] removes the date."
  (let* ((items (org-supertask--targets))
         (setter (if (eq what 'scheduled) #'org-schedule #'org-deadline))
         (name (if (eq what 'scheduled) "schedule" "set deadline of")))
    (if (or (cdr items) (null arg))
        (if (cdr items)
            (let ((date (unless arg
                          (org-supertask--read-date (format "%s %d entries: "
                                                            (capitalize name) (length items))))))
              (org-supertask--action (org-supertask--label items name)
                (dolist (it items)
                  (org-supertask--with-item it
                    (if arg (funcall setter '(4))
                      (funcall setter nil (org-supertask--date-string date)))))
                nil))
          (org-supertask--action (org-supertask--label items name)
            (org-supertask--with-item (car items) (funcall setter nil))
            nil))
      (org-supertask--action (org-supertask--label items "remove date of")
        (org-supertask--with-item (car items) (funcall setter '(4)))
        nil))))

(defun org-supertask-schedule (&optional arg)
  "Schedule the entries at point, with Org's date prompt and calendar.
Type a date and a time such as \"fri 10:00\", \"+2d 14:00-15:00\" or
\"dec 24 9:30\".  With ARG (\\[universal-argument]) remove the date."
  (interactive "P")
  (org-supertask--plan 'scheduled arg))

(defun org-supertask-deadline (&optional arg)
  "Set the deadline of the entries at point, with Org's date prompt.
With ARG (\\[universal-argument]) remove the deadline."
  (interactive "P")
  (org-supertask--plan 'deadline arg))

(defun org-supertask-remove-schedule ()
  "Remove the SCHEDULED date of the entries at point."
  (interactive)
  (org-supertask--plan 'scheduled '(4)))

(defun org-supertask-remove-deadline ()
  "Remove the DEADLINE of the entries at point."
  (interactive)
  (org-supertask--plan 'deadline '(4)))

(defun org-supertask--shift-date (n)
  "Move the date of the entry at point by N days.
The SCHEDULED date moves, or the DEADLINE when there is no schedule."
  (save-excursion
    (org-back-to-heading t)
    (forward-line 1)
    (let ((pos (and (looking-at-p org-planning-line-re)
                    (or (save-excursion (and (re-search-forward org-scheduled-time-regexp
                                                                (line-end-position) t)
                                             (match-beginning 1)))
                        (save-excursion (and (re-search-forward org-deadline-time-regexp
                                                                (line-end-position) t)
                                             (match-beginning 1)))))))
      (if (not pos)
          (message "No date to move on \"%s\"" (org-get-heading t t t t))
        (goto-char pos)
        (org-timestamp-change n 'day)))))

(defun org-supertask-shift-later (&optional n)
  "Move the date of the entries at point N days later (default 1)."
  (interactive "p")
  (let ((items (org-supertask--targets)))
    (org-supertask--action (org-supertask--label items "move date of")
      (dolist (it items) (org-supertask--with-item it (org-supertask--shift-date (or n 1))))
      nil)))

(defun org-supertask-shift-earlier (&optional n)
  "Move the date of the entries at point N days earlier (default 1)."
  (interactive "p")
  (org-supertask-shift-later (- (or n 1))))

(defun org-supertask-set-repeat ()
  "Make the entry at point repeat, e.g. +1w, .+1d or ++1m; empty stops it."
  (interactive)
  (let* ((items (org-supertask--targets))
         (cur (org-supertask-item-repeat (car items)))
         (repeat (org-supertask--normalize-repeat
                  (completing-read "Repeat (+1w every week, .+1d a day after done, empty: none): "
                                   org-supertask-repeat-choices nil nil cur))))
    (org-supertask--action (org-supertask--label items "set repeat of")
      (dolist (it items) (org-supertask--with-item it (org-supertask--apply-repeat repeat)))
      nil)))

(defun org-supertask--read-tags (current db &optional prompt)
  "Read tags, CURRENT being the initial ones, completing from DB.
PROMPT replaces the default prompt."
  (let ((crm-separator "[ \t]*[,:][ \t]*"))
    (delete-dups
     (delq nil (mapcar (lambda (tag) (org-string-nw-p (org-supertask--clean-tag tag)))
                       (completing-read-multiple (or prompt "Tags (comma separated): ")
                                                 (org-supertask--all-tags db) nil nil
                                                 (and current (string-join current ","))))))))

(defun org-supertask-set-tags ()
  "Set the tags of the entry at point; with a region, add tags."
  (interactive)
  (let* ((items (org-supertask--targets))
         (bulk (cdr items))
         (tags (org-supertask--read-tags (unless bulk (org-supertask-item-local-tags (car items)))
                                         org-supertask--db
                                         (when bulk (format "Add tags to %d entries: " (length items))))))
    (org-supertask--action (org-supertask--label items "tag")
      (dolist (it items)
        (org-supertask--with-item it
          (org-set-tags (if bulk (delete-dups (append (org-get-tags nil t) tags)) tags))))
      nil)))

(defun org-supertask--set-property-command (property prompt reader)
  "Set PROPERTY of the entries at point, read with READER using PROMPT."
  (let* ((items (org-supertask--targets))
         (value (funcall reader prompt (org-with-point-at (org-supertask--item-marker-checked (car items))
                                         (org-entry-get nil property)))))
    (org-supertask--action (org-supertask--label items (concat "set " (downcase property) " of"))
      (dolist (it items) (org-supertask--with-item it (org-supertask--set-prop property value)))
      nil)))

(defun org-supertask-set-effort ()
  "Set the effort estimate of the entries at point (0:30, 1h, 45m...)."
  (interactive)
  (org-supertask--set-property-command
   org-effort-property "Effort (empty for none): "
   (lambda (prompt cur)
     (org-supertask--normalize-effort
      (completing-read prompt org-supertask-effort-choices nil nil cur)))))

(defun org-supertask-set-location ()
  "Set the LOCATION (room or link) of the entries at point."
  (interactive)
  (org-supertask--set-property-command
   "LOCATION" "Location or link (empty for none): "
   (lambda (prompt cur) (read-string prompt cur))))

(defun org-supertask-set-attendees ()
  "Set the attendees of the entries at point.
They are written where they already are, else as set by
`org-supertask-attendees-style': a \"- Attendees:\" line by default."
  (interactive)
  (let* ((items (org-supertask--targets))
         (value (read-string "Attendees (empty for none): "
                             (org-supertask--with-item (car items) (org-supertask--get-attendees)))))
    (org-supertask--action (org-supertask--label items "set attendees of")
      (dolist (it items) (org-supertask--with-item it (org-supertask--set-attendees value)))
      nil)))

(defun org-supertask-rename ()
  "Change the title of the entry at point."
  (interactive)
  (let* ((item (org-supertask--item-or-error))
         (title (org-supertask--one-line (read-string "Title: " (org-supertask-item-raw-title item)))))
    (when (string-empty-p title) (user-error "The title cannot be empty"))
    (org-supertask--action (format "rename \"%s\"" (org-supertask-item-title item))
      ;; The new title gives the entry a new key: point the dashboard at
      ;; the heading itself, or it could select a same-titled entry.
      (org-supertask--with-item item
        (let ((before (org-get-heading t t t t)))
          (org-edit-headline title)
          (when (org-supertask--project-heading-p)
            (org-supertask--project-list-rename before (org-get-heading t t t t))))
        (copy-marker (point) t)))))

(defun org-supertask--box-candidate (box)
  "Return the completion candidate of BOX."
  (concat (pcase (org-supertask-box-kind box)
            ('project "+")
            ('file "top level of ")
            (_ ""))
          (org-supertask-box-title box)
          (propertize (format "  ‹%s›" (org-supertask--file-label (org-supertask-box-file box)))
                      'face 'org-supertask-dim)))

(defun org-supertask--target-label (target type)
  "Return a readable description of TARGET for an entry of TYPE."
  (pcase target
    ((pred org-supertask-box-p) (org-supertask--box-candidate target))
    ((pred org-supertask-item-p) (concat "under " (org-supertask-item-title target)))
    (`(new . ,name) (format "+%s (new project)" name))
    ((or 'inbox 'meetings 'projects)
     (let ((role (org-supertask--target-path target)))
       (if (cdr role)
           (concat (mapconcat #'identity (cdr role) " › ")
                   (propertize (format "  ‹%s›" (org-supertask--file-label (car role)))
                               'face 'org-supertask-dim))
         (format "top level of %s%s" (org-supertask--file-label (car role))
                 (if (eq target 'meetings) " (meetings)" "")))))
    ('nil (org-supertask--target-label (pcase type ('meeting 'meetings) ('project 'projects) (_ 'inbox))
                                       type))
    (_ (format "%s" target))))

(defun org-supertask--read-target (prompt db &optional allow-new type exclude)
  "Read with PROMPT the destination of an entry, among the boxes of DB.
ALLOW-NEW offers to create a project from an unknown name.  TYPE is
the type of the entry.  EXCLUDE lists boxes not offered.  Return a
box, `inbox', `meetings', `projects' or (new . NAME)."
  (let* ((boxes (cl-remove-if (lambda (b) (or (memq b exclude)
                                              (and (eq (org-supertask-box-kind b) 'file)
                                                   (not (eq type 'project)))))
                              (org-supertask--sorted-boxes db)))
         (cands nil)
         (add (lambda (label value)
                (let ((label label) (n 2))
                  (while (assoc label cands)
                    (setq label (format "%s <%d>" label n) n (1+ n)))
                  (push (cons label value) cands)))))
    (when (eq type 'project)
      (funcall add (org-supertask--target-label 'projects 'project) 'projects))
    (dolist (b boxes) (funcall add (org-supertask--box-candidate b) b))
    (unless (cl-find 'inbox boxes :key #'org-supertask-box-special)
      (funcall add (concat (org-supertask--target-label 'inbox 'task) "  (new)") 'inbox))
    (unless (cl-find 'meetings boxes :key #'org-supertask-box-special)
      (funcall add (concat (org-supertask--target-label 'meetings 'meeting) "  (new)") 'meetings))
    (setq cands (nreverse cands))
    (let ((choice (completing-read prompt (mapcar #'car cands) nil (not allow-new))))
      (cond ((assoc choice cands) (cdr (assoc choice cands)))
            ((and allow-new (org-string-nw-p choice))
             (if (y-or-n-p (format "Create the project \"%s\"? " (string-trim choice)))
                 (cons 'new (string-trim choice))
               (user-error "Cancelled")))
            (t (user-error "Nothing selected"))))))

(defun org-supertask--descendant-boxes (db item)
  "Return the boxes of DB inside the subtree of ITEM."
  (let* ((m (org-supertask-item-marker item))
         (end (org-with-point-at m (org-end-of-subtree t t) (point))))
    (cl-remove-if-not (lambda (b)
                        (let ((bm (org-supertask-box-marker b)))
                          (and bm (eq (marker-buffer bm) (marker-buffer m))
                               (>= bm m) (< bm end))))
                      (org-supertask-db-boxes db))))

(defun org-supertask-move ()
  "Move the entries at point to another project (or section)."
  (interactive)
  (let* ((db org-supertask--db)
         ;; Entries inside another selected entry move with it.
         (items (org-supertask--outermost db (org-supertask--targets)))
         (exclude (apply #'append (mapcar (lambda (it) (org-supertask--descendant-boxes db it)) items)))
         (target (org-supertask--read-target (format "Move %s to: "
                                                     (if (cdr items) (format "%d entries" (length items))
                                                       (format "\"%s\"" (org-supertask-item-title (car items)))))
                                             db t (org-supertask-item-type (car items)) exclude)))
    (org-supertask--action (org-supertask--label items "move")
      ;; The destination is resolved once: a new project is created
      ;; once, whatever the number of entries moved into it.
      (let ((parent (org-supertask--resolve-target target (org-supertask-item-type (car items))))
            last)
        (dolist (it items)
          (setq last (org-supertask--with-item it
                       ;; A moved project leaves its old project list for
                       ;; the one of its new place.
                       (let ((project (org-supertask--project-heading-p)))
                         (when project (org-supertask--project-list-remove))
                         (let ((marker (org-supertask--refile-here parent)))
                           (when (and project (markerp marker))
                             (org-with-point-at marker (org-supertask--project-list-add)))
                           marker)))))
        last))))

(defun org-supertask--move-subtree (item down)
  "Move ITEM below its next sibling when DOWN is non-nil, else above."
  (org-supertask--action (format "reorder \"%s\"" (org-supertask-item-title item))
    (org-supertask--with-item item
      (condition-case err
          (progn (if down (org-move-subtree-down) (org-move-subtree-up))
                 (copy-marker (point) t))
        (error (message "%s" (error-message-string err)) nil)))))

(defun org-supertask-move-down ()
  "Move the entry at point below its next sibling, in the Org file."
  (interactive)
  (org-supertask--move-subtree (org-supertask--item-or-error) t))

(defun org-supertask-move-up ()
  "Move the entry at point above its previous sibling, in the Org file."
  (interactive)
  (org-supertask--move-subtree (org-supertask--item-or-error) nil))

(defun org-supertask--subtree-items (db item)
  "Return the entries of DB inside the subtree of ITEM, ITEM excluded.
Entries of nested projects, nested projects and done entries count."
  (let* ((m (org-supertask-item-marker item))
         (end (org-with-point-at m (org-end-of-subtree t t) (point))))
    (cl-remove-if-not (lambda (it)
                        (let ((im (org-supertask-item-marker it)))
                          (and (eq (marker-buffer im) (marker-buffer m))
                               (> im m) (< im end))))
                      (org-supertask-db-items db))))

(defun org-supertask--subtree-entry-count (db item)
  "Return the number of entries of DB inside the subtree of ITEM."
  (length (org-supertask--subtree-items db item)))

(defun org-supertask--outermost (db items)
  "Return ITEMS without those inside the subtree of another of ITEMS.
DB is the database of ITEMS.  An entry inside a moved or archived
subtree goes with it, so acting on it as well would fail."
  (let ((inner (make-hash-table :test 'eq)))
    (dolist (it items)
      (dolist (sub (org-supertask--subtree-items db it))
        (puthash sub t inner)))
    (cl-remove-if (lambda (it) (gethash it inner)) items)))

(defun org-supertask--delete-project (item)
  "Delete the project ITEM, asking what to do with its entries."
  (let* ((db org-supertask--db)
         (n (org-supertask--subtree-entry-count db item))
         (title (org-supertask-item-title item))
         (choice (if (zerop n)
                     (if (y-or-n-p (format "Delete the project \"%s\"? " title)) ?d ?q)
                   (car (read-multiple-choice
                         (format "Project \"%s\" has %d entr%s" title n (if (= n 1) "y" "ies"))
                         '((?d "delete all" "Delete the project and all its entries")
                           (?m "move entries" "Move its entries elsewhere, then delete it")
                           (?a "archive" "Archive the whole project")
                           (?q "cancel" "Keep the project")))))))
    (pcase choice
      (?d (org-supertask--action (format "delete project \"%s\"" title)
            (org-supertask--with-item item
              (org-supertask--clock-out-if-inside)
              (org-supertask--project-list-remove)
              (org-cut-subtree))
            nil))
      (?m (let ((target (org-supertask--read-target "Move its entries to: " db t 'task
                                                    (org-supertask--descendant-boxes db item))))
            (org-supertask--action (format "delete project \"%s\"" title)
              (let ((parent (org-supertask--resolve-target target 'task))
                    children)
                (org-supertask--with-item item
                  (save-excursion
                    (when (org-goto-first-child)
                      (push (copy-marker (point) t) children)
                      (while (org-get-next-sibling) (push (copy-marker (point) t) children)))))
                (dolist (m (nreverse children))
                  (org-with-point-at m (org-supertask--refile-here parent))
                  (set-marker m nil))
                (org-supertask--with-item item
                  (org-supertask--clock-out-if-inside)
                  (org-supertask--project-list-remove)
                  (org-cut-subtree)))
              nil)))
      (?a (org-supertask--archive-items (list item) (format "archive project \"%s\"" title)))
      (_ (message "Cancelled")))))

(defun org-supertask-delete ()
  "Delete the entries at point, after confirmation.
On a project, choose between deleting its entries, moving them or
archiving the project.  The deleted text goes to the kill ring and
\\[org-supertask-undo] brings it back."
  (interactive)
  (let ((items (org-supertask--targets)))
    (when-let* ((project (and (cdr items)
                              (cl-find 'project items :key #'org-supertask-item-type))))
      (user-error "The selection includes the project \"%s\": delete projects one at a time"
                  (org-supertask-item-title project)))
    (if (and (null (cdr items)) (eq (org-supertask-item-type (car items)) 'project))
        (org-supertask--delete-project (car items))
      (when (y-or-n-p (let ((inner (cl-loop for it in items
                                            sum (org-supertask--subtree-entry-count
                                                 org-supertask--db it))))
                        (concat (if (cdr items)
                                    (format "Delete %d entries" (length items))
                                  (format "Delete %s \"%s\"" (org-supertask-item-todo (car items))
                                          (org-supertask-item-title (car items))))
                                (if (> inner 0) (format " and %d entr%s inside" inner
                                                        (if (= inner 1) "y" "ies"))
                                  "")
                                "? ")))
        (org-supertask--action (org-supertask--label items "delete")
          (org-supertask--map-items items (lambda (_)
                                            (org-supertask--clock-out-if-inside)
                                            (when (org-supertask--project-heading-p)
                                              (org-supertask--project-list-remove))
                                            (org-cut-subtree)))
          nil)))))

(defun org-supertask--archive-buffers (items)
  "Return the buffers of the archive files of ITEMS, visiting them."
  (when (fboundp 'org-archive--compute-location)
    (delete-dups
     (delq nil
           (mapcar (lambda (it)
                     (ignore-errors
                       (org-supertask--with-item it
                         (let ((file (car (org-archive--compute-location
                                           (or (org-entry-get nil "ARCHIVE" 'inherit)
                                               org-archive-location)))))
                           (when (org-string-nw-p file)
                             (find-file-noselect (expand-file-name file)))))))
                   items)))))

(defun org-supertask--archive-items (items label)
  "Archive ITEMS as the undoable change LABEL.
The archive files are part of the change, so undo removes the
archived copies too."
  (org-supertask--run-action
   label
   (lambda ()
     ;; With auto-save, the archive files are saved once at the end
     ;; instead of once per archived entry.
     (let ((org-archive-subtree-save-file-p (if org-supertask-auto-save
                                                nil
                                              org-archive-subtree-save-file-p)))
       (org-supertask--map-items items (lambda (_)
                                         (when (org-supertask--project-heading-p)
                                           (org-supertask--project-list-remove))
                                         (org-archive-subtree))))
     nil)
   (org-supertask--archive-buffers items)))

(defun org-supertask-archive ()
  "Archive the entries at point, as `org-archive-subtree' does."
  (interactive)
  (let ((items (org-supertask--targets)))
    (org-supertask--archive-items items (org-supertask--label items "archive"))))

(defun org-supertask--view-done-items ()
  "Return the done entries of the current view and filter.
They are the entries the view shows when done entries are shown:
another view, the filter or a folded group leaves them out."
  (let* ((db org-supertask--db)
         (groups (let ((org-supertask--show-done t))
                   (org-supertask--groups db (org-supertask--visible-items db))))
         items)
    (dolist (g groups)
      (unless (org-supertask--group-collapsed-p g)
        (dolist (it (cons (org-supertask-group-item g) (org-supertask-group-items g)))
          (when (and it (org-supertask-item-done it))
            (cl-pushnew it items :test #'eq)))))
    (nreverse items)))

(defun org-supertask-archive-done ()
  "Archive the done entries of the current view, after confirmation.
They are the done entries the view lists when done entries are shown
\(see \\[org-supertask-toggle-show-done]), within the filter and outside
folded groups.  The confirmation tells how many open entries inside
them are archived with them."
  (interactive)
  (org-supertask--ensure-dashboard)
  (let* ((items (org-supertask--view-done-items))
         (open (cl-loop for it in items
                        sum (cl-count-if-not #'org-supertask-item-done
                                             (org-supertask--subtree-items org-supertask--db it)))))
    (unless items (user-error "No done entry in this view"))
    (when (y-or-n-p (format "Archive %d done entr%s of the %s view%s? "
                            (length items) (if (cdr items) "ies" "y")
                            (org-supertask--view-name org-supertask--view)
                            (if (> open 0)
                                (format ", with %d open entr%s inside them"
                                        open (if (= open 1) "y" "ies"))
                              "")))
      (org-supertask--archive-items items (format "archive %d done entries" (length items))))))

(defun org-supertask-copy-title ()
  "Copy the title of the entry at point."
  (interactive)
  (let ((title (org-supertask-item-title (org-supertask--item-or-error))))
    (kill-new title)
    (message "Copied: %s" title)))

(defun org-supertask-copy-notes ()
  "Copy the notes (description) of the entry at point."
  (interactive)
  (let* ((item (org-supertask--item-or-error))
         (notes (org-supertask--with-item item
                  (org-supertask--get-notes (eq (org-supertask-item-type item) 'meeting)))))
    (if (string-empty-p notes)
        (message "\"%s\" has no notes" (org-supertask-item-title item))
      (kill-new notes)
      (message "Copied the notes of \"%s\"" (org-supertask-item-title item)))))

(defun org-supertask-copy-todotxt ()
  "Copy the entry at point as a todo.txt line."
  (interactive)
  (let ((line (org-supertask--todotxt-line (org-supertask--item-or-error))))
    (kill-new line)
    (message "Copied: %s" line)))

(defun org-supertask-store-link ()
  "Store an Org link to the entry at point, for `org-insert-link'."
  (interactive)
  (let ((item (org-supertask--item-or-error)))
    (org-supertask--with-item item (org-store-link nil t))
    (message "Stored a link to \"%s\"" (org-supertask-item-title item))))


;;;; Creating entries

(defun org-supertask--context ()
  "Return the creation defaults given by the dashboard line at point."
  (when (derived-mode-p 'org-supertask-mode)
    (when-let* ((group (org-supertask--group-at-point)))
      (copy-sequence (org-supertask-group-defaults group)))))

(defun org-supertask--defaults-for (type context)
  "Return the default values of a new entry of TYPE in CONTEXT."
  (let* ((target (plist-get context :target))
         (project (and (org-supertask-box-p target)
                       (eq (org-supertask-box-kind target) 'project)
                       target)))
    (pcase type
      ('meeting (list :state (car org-supertask-meeting-keywords)
                      :target project
                      :priority (plist-get context :priority)))
      ('project (list :state (car org-supertask-project-keywords)
                      :target (and project (org-supertask-box-item project)
                                   (org-supertask-item-box (org-supertask-box-item project)))))
      (_ (list :state (or (plist-get context :state) org-supertask-task-keyword)
               :priority (plist-get context :priority)
               :target target
               :scheduled (plist-get context :scheduled))))))

(defun org-supertask--add-prompt (defaults)
  "Return the prompt of the quick add, describing DEFAULTS."
  (let ((target (plist-get defaults :target)))
    (format "Add%s  [(A) title +project @tag s:fri@10:00 due:+3d -- notes]: "
            (cond ((org-supertask-box-p target)
                   (concat " to " (if (eq (org-supertask-box-kind target) 'project) "+" "")
                           (org-supertask-box-title target)))
                  ((org-supertask-item-p target)
                   (concat " under " (org-supertask-item-title target)))
                  ((eq (plist-get defaults :type) 'meeting) " a meeting")
                  ((plist-get defaults :state) (concat " " (plist-get defaults :state)))
                  (t "")))))

(defmacro org-supertask--with-db (var &rest body)
  "Bind VAR to a database during BODY.
In the dashboard it is the dashboard's one, otherwise a new scan
released afterwards."
  (declare (indent 1) (debug t))
  (let ((own (make-symbol "own")))
    `(let* ((,own (not (and (derived-mode-p 'org-supertask-mode) org-supertask--db)))
            (,var (if ,own (org-supertask--scan) org-supertask--db)))
       (unwind-protect (progn ,@body)
         (when ,own (org-supertask--free-db ,var))))))

(defun org-supertask--quick-add (defaults &optional after top line)
  "Read a todo.txt-like line and create the entry.
DEFAULTS are the default values, AFTER and TOP place the entry,
LINE is used instead of prompting."
  (org-supertask--with-db db
    (let* ((line (or line (org-supertask--read-line (org-supertask--add-prompt defaults) db)))
           (values (org-supertask--line-values line db defaults)))
      (when (string-empty-p (plist-get values :title)) (user-error "A title is required"))
      (org-supertask--action (format "add \"%s\"" (plist-get values :title))
        (org-supertask--create values after top)))))

;;;###autoload
(defun org-supertask-quick-add (&optional line)
  "Add an entry from a todo.txt-like LINE (prompted).
Syntax: [STATE] [(A)] Title [+project] [@tag] [sched:DATE] [due:DATE]
\[effort:1h] [rec:+1w] [loc:\"Room 2\"] [with:\"Ana, Rui\"] [-- description].
DATE is anything Org's date prompt accepts, the time joined with @:
fri@10:00, +2d@14:00-15:00, 2026-12-24T09:30, tomorrow.
In the dashboard the entry goes to the group at point.
TAB completes +projects and @tags."
  (interactive)
  (org-supertask--quick-add (org-supertask--context) nil nil line))

(defun org-supertask-add-below ()
  "Add an entry right below the one at point, or at the top of the group."
  (interactive)
  (org-supertask--ensure-dashboard)
  (let ((item (org-supertask--item-at-point))
        (group (org-supertask--group-at-point)))
    (cond
     ((and item (not (eq (org-supertask--line-kind) 'group)))
      (org-supertask--quick-add (list :state (if (eq (org-supertask-item-type item) 'meeting)
                                                 (car org-supertask-meeting-keywords)
                                               org-supertask-task-keyword))
                                (org-supertask-item-marker item)))
     ((and group (org-supertask-group-box group))
      (org-supertask--quick-add (org-supertask-group-defaults group) nil t))
     (t (org-supertask-quick-add)))))

(defun org-supertask--new (type &optional extra)
  "Open the form for a new entry of TYPE; EXTRA are more default values."
  (let ((context (org-supertask--context)))
    (org-supertask--with-db db
      (let* ((defaults (append extra (org-supertask--defaults-for type context)))
             (line (string-trim
                    (org-supertask--read-line
                     (format "New %s, title (todo.txt syntax works): " (org-supertask--type-name type))
                     db)))
             (values (if (string-empty-p line) (user-error "Cancelled")
                       (org-supertask--line-values line db defaults))))
        (when (string-empty-p (plist-get values :title)) (user-error "A title is required"))
        (when (and (eq type 'meeting) (not (plist-get values :scheduled)))
          (setq values (plist-put values :scheduled
                                  (org-supertask--read-date
                                   "Meeting date & time (fri 14:00, +1d 10:00-11:00): "))))
        (when (and (eq type 'meeting) (plist-get values :scheduled))
          (let ((dates (org-supertask--meeting-dates (plist-get values :scheduled)
                                                     (plist-get values :deadline))))
            ;; Remember whether DEADLINE is the computed end of the
            ;; meeting, so that it follows a new start in the form.
            (setq values (plist-put values :auto-end
                                    (and (cdr dates) (not (plist-get values :deadline)) t)))
            (setq values (plist-put (plist-put values :scheduled (car dates)) :deadline (cdr dates)))))
        (org-supertask--form-open 'create values)))))

;;;###autoload
(defun org-supertask-new-task ()
  "Create a task with the form: title, state, priority, dates, description..."
  (interactive)
  (org-supertask--new 'task))

;;;###autoload
(defun org-supertask-new-meeting ()
  "Schedule a meeting: title, date and time, then the form."
  (interactive)
  (org-supertask--new 'meeting))

;;;###autoload
(defun org-supertask-new-project ()
  "Create a project (a PROJ heading) with the form."
  (interactive)
  (org-supertask--new 'project))

(defun org-supertask-new-subtask ()
  "Create a task below the entry at point, with the form."
  (interactive)
  (let ((item (org-supertask--item-or-error)))
    (org-supertask--new 'task (list :target item))))


;;;; Editing buffers (description and raw entry)

(defvar-local org-supertask--edit-commit-fn nil
  "Function called by `org-supertask-edit-commit'.")

(defvar-local org-supertask--edit-abort-fn nil
  "Function called by `org-supertask-edit-abort'.")

(defvar-local org-supertask--edit-changed-fn nil
  "Function telling whether the editing buffer holds unsaved edits.
nil means `buffer-modified-p' is used.")

(defvar org-supertask-edit-mode-map
  (let ((map (make-sparse-keymap)))
    (define-key map (kbd "C-c C-c") #'org-supertask-edit-commit)
    (define-key map (kbd "C-c C-k") #'org-supertask-edit-abort)
    map)
  "Keymap of the org-supertask editing buffers.")

(define-minor-mode org-supertask-edit-mode
  "Minor mode of the buffers editing a description or an entry.
\\<org-supertask-edit-mode-map>\\[org-supertask-edit-commit] (or ZZ) saves, \
\\[org-supertask-edit-abort] (or ZQ) cancels."
  :lighter " SuperTask-Edit"
  (when (fboundp 'evil-normalize-keymaps) (evil-normalize-keymaps)))

(defun org-supertask--popup (buffer &optional height)
  "Show BUFFER in a window below the selected one and select it.
HEIGHT is the window height, a line count or a fraction."
  (let ((win (display-buffer buffer `((display-buffer-reuse-window
                                       display-buffer-below-selected
                                       display-buffer-at-bottom)
                                      (window-height . ,(or height 0.4))
                                      (inhibit-same-window . t)))))
    (when win (select-window win))
    win))

(defun org-supertask--close-popup (buffer)
  "Close the window of BUFFER and kill BUFFER."
  (let ((win (get-buffer-window buffer)))
    (if (window-live-p win)
        (quit-window t win)
      (kill-buffer buffer))))

(defun org-supertask-edit-commit ()
  "Save the edited text and close the editing buffer."
  (interactive)
  (let ((buf (current-buffer)))
    (when org-supertask--edit-commit-fn (funcall org-supertask--edit-commit-fn))
    (when (buffer-live-p buf) (org-supertask--close-popup buf))))

(defun org-supertask-edit-abort ()
  "Close the editing buffer without saving."
  (interactive)
  (when (or (not (if org-supertask--edit-changed-fn
                     (funcall org-supertask--edit-changed-fn)
                   (buffer-modified-p)))
            (y-or-n-p "Discard your changes? "))
    (let ((buf (current-buffer)))
      (when org-supertask--edit-abort-fn (funcall org-supertask--edit-abort-fn))
      (when (buffer-live-p buf) (org-supertask--close-popup buf)))))

(defun org-supertask--edit-text (title text on-commit)
  "Edit TEXT in an Org buffer named after TITLE; call ON-COMMIT with the result."
  (let ((buf (generate-new-buffer (format "*org-supertask: %s*" title))))
    (with-current-buffer buf
      (org-mode)
      (insert (or text ""))
      (set-buffer-modified-p nil)
      (setq-local org-supertask--edit-commit-fn
                  (lambda ()
                    (funcall on-commit (string-trim (buffer-substring-no-properties
                                                     (point-min) (point-max))
                                                    "\n+" "[ \t\n]+"))))
      (setq-local header-line-format
                  (substitute-command-keys
                   (format " %s   \\<org-supertask-edit-mode-map>\\[org-supertask-edit-commit] or ZZ save · \\[org-supertask-edit-abort] or ZQ cancel"
                           (string-replace "%" "%%" title))))
      (org-supertask-edit-mode 1))
    (org-supertask--popup buf 0.35)
    (with-current-buffer buf
      (goto-char (if (org-string-nw-p text) (point-min) (point-max)))
      (when (bound-and-true-p evil-local-mode)
        (if (org-string-nw-p text) (evil-normal-state) (evil-insert-state))))
    buf))

(defun org-supertask-edit-description ()
  "Write or edit the description of the entry at point, in an Org buffer."
  (interactive)
  (let* ((item (org-supertask--item-or-error))
         (marker (copy-marker (org-supertask--item-marker-checked item) t))
         (raw (org-supertask-item-raw-title item))
         (meeting (eq (org-supertask-item-type item) 'meeting))
         (text (org-with-point-at marker (org-supertask--get-notes meeting))))
    (org-supertask--edit-text
     (format "description of %s" (org-supertask-item-title item))
     text
     (lambda (new)
       (unwind-protect
           (org-supertask--action (format "describe \"%s\"" (org-supertask-item-title item))
             (org-with-point-at marker
               (unless (org-supertask--heading-is-p raw)
                 (user-error "The entry changed meanwhile, the description was not saved"))
               (org-supertask--set-notes new meeting))
             nil)
         (set-marker marker nil))))))

(defun org-supertask-edit-raw ()
  "Edit the whole entry at point as Org text, in an indirect buffer.
Every Org command works there.  Save with \\<org-supertask-edit-mode-map>\\[org-supertask-edit-commit] or ZZ, cancel with
\\[org-supertask-edit-abort] or ZQ."
  (interactive)
  (let* ((item (org-supertask--item-or-error))
         (marker (org-supertask--item-marker-checked item))
         (base (marker-buffer marker))
         (label (format "edit \"%s\"" (org-supertask-item-title item)))
         (buf (make-indirect-buffer base (generate-new-buffer-name
                                          (format "*org-supertask: edit %s*"
                                                  (org-supertask-item-title item)))
                                    t)))
    (with-current-buffer buf
      (goto-char marker)
      (org-narrow-to-subtree)
      (org-fold-show-all)
      ;; The entry is tracked with markers, not with the narrowing: the
      ;; user may widen (following a link does), and cancelling must
      ;; still restore this entry only.  The modified flag is shared
      ;; with the file's buffer, so it is left alone.
      (let* ((beg (copy-marker (point-min)))
             (end (copy-marker (point-max) t))
             (tick (buffer-chars-modified-tick))
             (original (org-supertask--wide-text beg end))
             (outside (lambda () (cons (org-supertask--wide-text nil beg)
                                       (org-supertask--wide-text end nil))))
             (outside-at-open (funcall outside))
             (edited (lambda () (not (equal (org-supertask--wide-text beg end) original)))))
        (setq-local org-supertask--edit-changed-fn edited)
        (setq-local org-supertask--edit-commit-fn
                    (lambda ()
                      (org-supertask--save)
                      (when (funcall edited)
                        ;; Undo restores this entry only.  Older undo
                        ;; entries stay usable only when nothing else
                        ;; in the file changed while editing.
                        (org-supertask--push-undo-span
                         label beg end original
                         (if (equal (funcall outside) outside-at-open) tick -1)))
                      ;; Select the edited entry, whatever its new title.
                      (org-supertask--refresh (set-marker (make-marker) (marker-position beg) base))))
        (setq-local org-supertask--edit-abort-fn
                    (lambda ()
                      (when (funcall edited)
                        (org-supertask--replace-text beg end original)
                        (org-supertask--save)))))
      (setq-local header-line-format
                  (substitute-command-keys
                   " Edit the Org entry   \\<org-supertask-edit-mode-map>\\[org-supertask-edit-commit] or ZZ save · \\[org-supertask-edit-abort] or ZQ cancel"))
      (org-supertask-edit-mode 1))
    (org-supertask--popup buf 0.5)))


;;;; The form

(defun org-supertask--move (dir pred)
  "Move to the next line in direction DIR satisfying PRED, if any."
  (let ((start (point)) found)
    (beginning-of-line)
    (while (and (not found)
                (if (> dir 0)
                    (and (zerop (forward-line 1)) (not (eobp)))
                  (zerop (forward-line -1))))
      (when (funcall pred) (setq found t)))
    (unless found (goto-char start))
    found))

(defconst org-supertask--form-fields
  '((title "Title" "i") (state "State" "t") (priority "Priority" "p")
    (target "Project" "m") (scheduled "Scheduled" "s") (deadline "Deadline" "d")
    (repeat "Repeat" "r") (effort "Effort" "e") (tags "Tags" "T")
    (location "Location" "l") (attendees "Attendees" "a") (description "Description" "D"))
  "Fields of the form: (FIELD LABEL KEY).")

(defvar-local org-supertask--form nil
  "Plist describing the form of the current buffer.")

(defun org-supertask--field-key (field)
  "Return the value plist key of FIELD."
  (intern (concat ":" (symbol-name field))))

(defun org-supertask--form-visible-fields (values)
  "Return the form fields shown for VALUES."
  (let ((meeting (eq (org-supertask--keyword-type (plist-get values :state)) 'meeting)))
    (cl-remove-if (lambda (f)
                    (and (memq (car f) '(location attendees))
                         (not meeting)
                         (not (org-string-nw-p (plist-get values (org-supertask--field-key (car f)))))))
                  org-supertask--form-fields)))

(defun org-supertask--form-value (field values type)
  "Return the text showing FIELD of VALUES, for an entry of TYPE."
  (let ((val (plist-get values (org-supertask--field-key field)))
        (none (propertize "—" 'face 'org-supertask-dim)))
    (pcase field
      ('title (if (org-string-nw-p val) (propertize val 'face 'bold)
                (propertize "(required, press i)" 'face 'org-supertask-overdue)))
      ('state (if val (propertize val 'face (org-supertask--todo-face
                                             val (member val org-done-keywords)))
                (propertize "none (press t)" 'face 'org-supertask-dim)))
      ('priority (if val
                     (propertize (format "%s (%c)" (org-supertask--priority-label val) val)
                                 'face (org-supertask--priority-face val))
                   (propertize "none" 'face 'org-supertask-dim)))
      ('target (org-supertask--target-label val type))
      ((or 'scheduled 'deadline)
       (if val
           (concat (org-supertask--date-org val)
                   (propertize (concat "  " (org-supertask--relative-date val))
                               'face 'org-supertask-dim))
         none))
      ('tags (if val (propertize (concat ":" (string-join val ":") ":") 'face 'org-supertask-tag)
               none))
      ('description (if (org-string-nw-p val)
                        (propertize (format "%d line(s), press D to edit"
                                            (length (split-string val "\n")))
                                    'face 'org-supertask-dim)
                      (propertize "none, press D to write one" 'face 'org-supertask-dim)))
      (_ (if (org-string-nw-p val) val none)))))

(defun org-supertask--form-render ()
  "Draw the form of the current buffer."
  (let* ((inhibit-read-only t)
         (form org-supertask--form)
         (values (plist-get form :values))
         (type (org-supertask--keyword-type (plist-get values :state)))
         (field (get-text-property (pos-bol) 'org-supertask-field))
         (action (get-text-property (pos-bol) 'org-supertask-action)))
    (erase-buffer)
    (insert (propertize (format " %s %s " (if (eq (plist-get form :mode) 'edit) "Edit" "New")
                                (org-supertask--type-name type))
                        'face 'org-supertask-header)
            "\n\n")
    (pcase-dolist (`(,name ,label ,key) (org-supertask--form-visible-fields values))
      (insert (propertize
               (concat "  " (propertize (string-pad key 2) 'face 'org-supertask-key) " "
                       (propertize (string-pad (if (and (eq name 'target) (eq type 'project))
                                                   "Parent" label)
                                               12)
                                   'face 'org-supertask-field)
                       (org-supertask--form-value name values type))
               'org-supertask-field name)
              "\n")
      (when (eq name 'description)
        (let ((desc (plist-get values :description)))
          (when (org-string-nw-p desc)
            (dolist (l (take 8 (split-string desc "\n")))
              (insert (propertize (concat "                 │ " l)
                                  'org-supertask-field 'description 'face 'org-supertask-detail)
                      "\n"))))))
    (insert "\n"
            (propertize (concat "  " (propertize "[ Save ]" 'face 'org-supertask-button)
                                (propertize "    C-c C-c · ZZ · RET here" 'face 'org-supertask-dim))
                        'org-supertask-action 'save)
            "\n"
            (propertize (concat "  " (propertize "[ Cancel ]" 'face 'org-supertask-button)
                                (propertize "  C-c C-k · ZQ · q" 'face 'org-supertask-dim))
                        'org-supertask-action 'cancel)
            "\n")
    (goto-char (point-min))
    (let ((pos (or (and field (text-property-any (point-min) (point-max) 'org-supertask-field field))
                   (and action (text-property-any (point-min) (point-max) 'org-supertask-action action))
                   (text-property-not-all (point-min) (point-max) 'org-supertask-field nil))))
      (when pos (goto-char pos)))
    (when-let* ((win (get-buffer-window (current-buffer))))
      (fit-window-to-buffer win (max 10 (/ (frame-height) 2)) 8))))

(defun org-supertask--form-cleanup ()
  "Release the database of the form."
  (when org-supertask--form
    (org-supertask--free-db (plist-get org-supertask--form :db))))

(defun org-supertask--remap-target (target db)
  "Return TARGET, a box or an item of another database, as found in DB."
  (cond ((org-supertask-box-p target)
         (or (cl-find (org-supertask-box-key target) (org-supertask-db-boxes db)
                      :key #'org-supertask-box-key :test #'equal)
             target))
        ((org-supertask-item-p target)
         (or (org-supertask--find-item db target) target))
        (t target)))

(defun org-supertask--form-open (mode values &optional item)
  "Open the form in MODE (`create' or `edit') with VALUES.
For `edit', ITEM is the entry and VALUES are read from it."
  (let* ((db (org-supertask--scan))
         (fresh (and item (org-supertask--find-item db item))))
    (when (and item (not fresh))
      (org-supertask--free-db db)
      (user-error "The entry is gone, press gr to refresh"))
    (let* ((values (if fresh
                       (org-supertask--item-values fresh)
                     (org-supertask--values-with-repeat
                      (plist-put (copy-sequence values) :target
                                 (org-supertask--remap-target (plist-get values :target) db)))))
           (buf (generate-new-buffer
                 (format "*org-supertask: %s*"
                         (if fresh (concat "edit " (org-supertask-item-title fresh))
                           (concat "new " (org-supertask--type-name
                                           (org-supertask--keyword-type (plist-get values :state)))))))))
      (with-current-buffer buf
        (org-supertask-form-mode)
        (setq org-supertask--form (list :mode mode :db db :item fresh
                                        :values values :orig (copy-tree values))))
      (org-supertask--popup buf)
      (with-current-buffer buf (org-supertask--form-render))
      buf)))

(defun org-supertask--form-put (key value)
  "Set KEY of the values of the form to VALUE, without redrawing it."
  (setq org-supertask--form
        (plist-put org-supertask--form :values
                   (plist-put (plist-get org-supertask--form :values) key value))))

(defun org-supertask--form-set (field value)
  "Set FIELD of the form to VALUE and redraw it.
A new Repeat applies to both dates; a deadline set by hand is no
longer the computed end of a meeting."
  (org-supertask--form-put (org-supertask--field-key field) value)
  (pcase field
    ('deadline (org-supertask--form-put :auto-end nil))
    ('repeat (setq org-supertask--form
                   (plist-put org-supertask--form :values
                              (org-supertask--values-with-repeat
                               (plist-get org-supertask--form :values))))))
  (org-supertask--form-render))

(defun org-supertask--new-date-default (values)
  "Return the default of a date added in a form holding VALUES.
It is today, with the Repeat of the form when there is one."
  (when-let* ((repeat (plist-get values :repeat)))
    (org-supertask--with-repeat (org-supertask--today-date) repeat)))

(defun org-supertask--form-read (field)
  "Read a new value for FIELD of the form."
  (let* ((form org-supertask--form)
         (values (plist-get form :values))
         (cur (plist-get values (org-supertask--field-key field)))
         (db (plist-get form :db))
         (type (org-supertask--keyword-type (plist-get values :state))))
    (pcase field
      ('title (let ((s (org-supertask--one-line (read-string "Title: " cur))))
                (if (string-empty-p s) cur s)))
      ('state (org-supertask--read-state cur))
      ('priority (let ((p (org-supertask--read-priority))) (unless (eq p 'none) p)))
      ('target (org-supertask--read-target (if (eq type 'project) "Create the project in: "
                                             "Project: ")
                                           db t type
                                           (and (plist-get form :item)
                                                (org-supertask--descendant-boxes
                                                 db (plist-get form :item)))))
      ('scheduled (let ((date (org-supertask--read-date
                               (if (eq type 'meeting) "Meeting date & time: " "Scheduled: ")
                               (or cur (org-supertask--new-date-default values)))))
                    (if (and (eq type 'meeting) (not (eq (plist-get form :mode) 'edit)))
                        ;; A new meeting: a computed end follows the new
                        ;; start; a deadline given by the user is kept.
                        (let* ((auto (plist-get values :auto-end))
                               (dates (org-supertask--meeting-dates
                                       date (unless auto (plist-get values :deadline)))))
                          (when auto (org-supertask--form-put :deadline (cdr dates)))
                          (car dates))
                      date)))
      ('deadline (org-supertask--read-date "Deadline: "
                                           (or cur (org-supertask--new-date-default values))))
      ('repeat (org-supertask--normalize-repeat
                (completing-read "Repeat (+1w every week, .+1d a day after done, empty: none): "
                                 org-supertask-repeat-choices nil nil cur)))
      ('effort (org-supertask--normalize-effort
                (completing-read "Effort (empty for none): " org-supertask-effort-choices
                                 nil nil cur)))
      ('tags (org-supertask--read-tags cur db))
      ('location (org-string-nw-p (org-supertask--one-line (read-string "Location or link: " cur))))
      ('attendees (org-string-nw-p (org-supertask--one-line (read-string "Attendees: " cur)))))))

(defun org-supertask--form-edit-field (field)
  "Edit FIELD of the form."
  (unless (derived-mode-p 'org-supertask-form-mode) (user-error "Not in a form"))
  (if (eq field 'description)
      (let ((form-buf (current-buffer)))
        (org-supertask--edit-text
         "description" (plist-get (plist-get org-supertask--form :values) :description)
         (lambda (text)
           (when (buffer-live-p form-buf)
             (with-current-buffer form-buf
               (org-supertask--form-set 'description (org-string-nw-p text)))))))
    (org-supertask--form-set field (org-supertask--form-read field))))

(defmacro org-supertask--define-form-commands (&rest fields)
  "Define a command editing each of FIELDS of the form."
  `(progn
     ,@(mapcar (lambda (f)
                 `(defun ,(intern (format "org-supertask-form-%s" f)) ()
                    ,(format "Edit the %s of the entry in the form." f)
                    (interactive)
                    (org-supertask--form-edit-field ',f)))
               fields)))

(org-supertask--define-form-commands title state priority target scheduled deadline
                                     repeat effort tags location attendees description)

(defun org-supertask-form-edit ()
  "Edit the field at point, or press the button at point."
  (interactive)
  (let ((field (get-text-property (pos-bol) 'org-supertask-field))
        (action (get-text-property (pos-bol) 'org-supertask-action)))
    (cond ((eq action 'save) (org-supertask-form-save))
          ((eq action 'cancel) (org-supertask-form-cancel))
          (field (org-supertask--form-edit-field field))
          (t (user-error "Nothing to edit here")))))

(defun org-supertask-form-clear ()
  "Clear the field at point."
  (interactive)
  (let ((field (get-text-property (pos-bol) 'org-supertask-field)))
    (cond ((null field) (user-error "No field here"))
          ((memq field '(title state)) (user-error "The %s is required" field))
          (t (org-supertask--form-set field nil)))))

(defun org-supertask-form-next ()
  "Move to the next field."
  (interactive)
  (org-supertask--move 1 (lambda () (or (get-text-property (pos-bol) 'org-supertask-action)
                                         (and (get-text-property (pos-bol) 'org-supertask-field)
                                              (not (equal (get-text-property (pos-bol) 'org-supertask-field)
                                                          (save-excursion (forward-line -1)
                                                                          (get-text-property (pos-bol) 'org-supertask-field)))))))))

(defun org-supertask-form-previous ()
  "Move to the previous field."
  (interactive)
  (org-supertask--move -1 (lambda () (or (get-text-property (pos-bol) 'org-supertask-action)
                                          (and (get-text-property (pos-bol) 'org-supertask-field)
                                               (not (equal (get-text-property (pos-bol) 'org-supertask-field)
                                                           (save-excursion (forward-line -1)
                                                                           (get-text-property (pos-bol) 'org-supertask-field)))))))))

(defun org-supertask--form-save-1 (form)
  "Create or update the entry described by FORM; return a marker to it."
  (let ((values (plist-get form :values)))
    (unless (org-string-nw-p (plist-get values :title)) (user-error "A title is required (press i)"))
    (unless (or (plist-get values :state)
                ;; An entry without keyword, such as a heading tagged
                ;; :meeting:, may stay without one.
                (and (eq (plist-get form :mode) 'edit) (null (plist-get (plist-get form :orig) :state))))
      (user-error "A state is required (press t)"))
    (if (eq (plist-get form :mode) 'edit)
        (org-supertask--action (format "edit \"%s\"" (plist-get values :title))
          (org-supertask--apply-edits (plist-get form :item) (plist-get form :orig) values))
      (org-supertask--action (format "add \"%s\"" (plist-get values :title))
        (org-supertask--create values)))))

(defun org-supertask-form-save ()
  "Save the entry of the form and close it."
  (interactive)
  (let ((buf (current-buffer))
        (marker (org-supertask--form-save-1 org-supertask--form)))
    (org-supertask--close-popup buf)
    (when (markerp marker)
      (message "Saved \"%s\"" (org-with-point-at marker (org-get-heading t t t t)))
      (set-marker marker nil))))

(defun org-supertask-form-cancel ()
  "Close the form without saving."
  (interactive)
  (when (or (equal (plist-get org-supertask--form :values) (plist-get org-supertask--form :orig))
            (y-or-n-p "Discard this form? "))
    (org-supertask--close-popup (current-buffer))))

(defun org-supertask-edit ()
  "Edit every field of the entry at point in a form."
  (interactive)
  (org-supertask--form-open 'edit nil (org-supertask--item-or-error)))


;;;; Clock

(defun org-supertask--clock-in-switch (state)
  "Return the state to switch to when clocking in an entry in STATE."
  (when (and org-supertask-clock-in-state
             (member state org-supertask-clock-in-from-states))
    org-supertask-clock-in-state))

(defun org-supertask--after-clock ()
  "Save and refresh after a clock change."
  (org-supertask--save)
  (org-supertask--refresh))

(defun org-supertask-clock-in ()
  "Start the clock on the entry at point."
  (interactive)
  (let ((item (org-supertask--item-or-error)))
    (org-supertask--with-item item
      (let ((org-clock-in-switch-to-state (if org-supertask-clock-in-state
                                              #'org-supertask--clock-in-switch
                                            org-clock-in-switch-to-state)))
        (org-clock-in)))
    (org-supertask--after-clock)))

;;;###autoload
(defun org-supertask-clock-out ()
  "Stop the running clock."
  (interactive)
  (unless (org-clocking-p) (user-error "No clock is running"))
  (org-clock-out)
  (org-supertask--after-clock))

(defun org-supertask-clock-cancel ()
  "Cancel the running clock, removing its CLOCK line."
  (interactive)
  (unless (org-clocking-p) (user-error "No clock is running"))
  (org-clock-cancel)
  (org-supertask--after-clock))

(defun org-supertask-clock-goto ()
  "Go to the entry being clocked."
  (interactive)
  (unless (org-clocking-p) (user-error "No clock is running"))
  (let ((index (and (derived-mode-p 'org-supertask-mode)
                    (cl-position-if (lambda (row)
                                      (let ((it (pcase (org-supertask-row-kind row)
                                                  ('item (org-supertask-row-item row))
                                                  ('group (org-supertask-group-item
                                                           (org-supertask-row-group row))))))
                                        (and it (org-supertask-item-clocking it))))
                                    org-supertask--rows))))
    (if index (org-supertask--goto-row index) (org-clock-goto))))

(defun org-supertask--read-clock-end (start)
  "Read the end of a clock that began at START, a date plist."
  (let* ((s (string-trim (read-string "Until (HH:MM, or a duration: 45m, 1h30, 2h): ")))
         (t0 (org-supertask--date-time start)))
    (if (string-match "\\`\\([0-9]\\{1,2\\}\\):\\([0-9]\\{2\\}\\)\\'" s)
        (let ((t1 (org-supertask--date-time (plist-put (copy-sequence start) :start
                                                       (org-supertask--norm-hm s)))))
          (if (time-less-p t1 t0) (time-add t1 (* 24 3600)) t1))
      (let ((minutes (org-supertask--parse-duration (string-remove-prefix "+" s))))
        (unless minutes (user-error "Give an end time or a duration"))
        (time-add t0 (round (* 60 minutes)))))))

(defun org-supertask-clock-log ()
  "Record time worked earlier on the entry at point (a closed CLOCK line)."
  (interactive)
  (let* ((item (org-supertask--item-or-error))
         (start (org-supertask--read-date "Worked from (date and time, e.g. today 9:00): "))
         (_ (unless (plist-get start :start)
              (user-error "Give a start time, e.g. \"today 9:00\"")))
         (t0 (org-supertask--date-time start))
         (t1 (org-supertask--read-clock-end start)))
    (unless (time-less-p t0 t1) (user-error "The end must come after the start"))
    (org-supertask--action (format "log time on \"%s\"" (org-supertask-item-title item))
      (org-supertask--with-item item (org-supertask--insert-clock t0 t1))
      nil)
    (message "Logged %s on \"%s\""
             (org-duration-from-minutes (/ (float-time (time-subtract t1 t0)) 60) 'h:mm)
             (org-supertask-item-title item))))

;;;###autoload
(defun org-supertask-clock-report ()
  "Show the time clocked today, this week, this month and overall."
  (interactive)
  (let ((files (org-supertask--expand-files))
        (buf (get-buffer-create "*org-supertask: clock report*")))
    (with-current-buffer buf
      (let ((inhibit-read-only t))
        (erase-buffer)
        (org-mode)
        (insert "#+TITLE: Clock report\n\n")
        ;; The tables are written directly: parameters never go through
        ;; Org text, so file names cannot inject anything.
        (pcase-dolist (`(,label ,block) '(("Today" today) ("This week" thisweek)
                                          ("This month" thismonth) ("All time" nil)))
          (goto-char (point-max))
          (insert "* " label "\n")
          (org-dblock-write:clocktable
           (append (list :scope files :maxlevel 4 :fileskip0 t :stepskip0 t :link t)
                   (when block (list :block block))))
          (goto-char (point-max))
          (unless (bolp) (insert "\n"))
          (insert "\n"))
        (set-buffer-modified-p nil)
        (goto-char (point-min))
        (read-only-mode 1)
        ;; A keymap of its own: `local-set-key' would change the
        ;; `org-mode-map' shared by every Org buffer.
        (use-local-map (let ((map (make-sparse-keymap)))
                         (set-keymap-parent map org-mode-map)
                         (define-key map "q" #'quit-window)
                         map))
        (when (fboundp 'evil-local-set-key)
          (evil-local-set-key 'normal "q" #'quit-window))))
    (pop-to-buffer buf)))


;;;; Export

;;;###autoload
(defun org-supertask-export-todotxt (file)
  "Write every entry to FILE in the todo.txt format.
A managed file or an existing Org file is never overwritten; another
existing file is overwritten after confirmation."
  (interactive (list (read-file-name "Export to todo.txt file: " nil nil nil "todo.txt")))
  (let ((path (expand-file-name file)))
    (when (or (member path (org-supertask--expand-files))
              (and (file-exists-p path) (string-match-p "\\.org\\(?:_archive\\)?\\'" path)))
      (user-error "Refusing to overwrite the Org file %s" (abbreviate-file-name path)))
    (when (file-directory-p path)
      (user-error "%s is a directory" (abbreviate-file-name path)))
    (when (and (file-exists-p path)
               (not (y-or-n-p (format "%s exists; overwrite it? " (abbreviate-file-name path)))))
      (user-error "Export cancelled")))
  (org-supertask--with-db db
    (let ((n 0))
      (with-temp-file file
        (dolist (it (org-supertask-db-items db))
          (unless (eq (org-supertask-item-type it) 'project)
            (insert (org-supertask--todotxt-line it) "\n")
            (cl-incf n))))
      (message "Exported %d entries to %s" n (abbreviate-file-name file)))))


;;;; Configuration of the files

(defun org-supertask--files-entries ()
  "Return `org-supertask-files' as an explicit list of entries."
  (cond ((null org-supertask-files)
         (let ((default (expand-file-name "supertask.org" org-directory)))
           (and (file-exists-p default) (list (abbreviate-file-name default)))))
        ((eq org-supertask-files 'agenda)
         (mapcar #'abbreviate-file-name (org-agenda-files t)))
        ((stringp org-supertask-files) (list org-supertask-files))
        (t (copy-tree org-supertask-files))))

(defun org-supertask--entry-file (entry)
  "Return the file, directory or pattern of the `org-supertask-files' ENTRY."
  (if (consp entry) (car entry) entry))

;;; The configuration lives in your init file: these commands change
;;; it for the session and copy the Elisp to paste there.  They never
;;; save it with Customize, as Doom loads custom.el after config.el and
;;; the saved value would silently override your config.el.

(defun org-supertask--files-changed ()
  "Rescan after a change of `org-supertask-files'."
  (when-let* ((buf (org-supertask--dashboard)))
    (with-current-buffer buf
      (setq org-supertask--filter nil)
      (org-supertask--rescan)
      (org-supertask--render))))

(defun org-supertask--ensure-explicit-files ()
  "Ask before turning `org-supertask-files' from `agenda' into a fixed list."
  (when (and (eq org-supertask-files 'agenda)
             (not (y-or-n-p "`org-supertask-files' follows your agenda files; \
replace it with a fixed list of files? ")))
    (user-error "Unchanged: `org-supertask-files' still follows `org-agenda-files'")))

(defun org-supertask--offer-to-copy-files ()
  "Offer to copy the new `org-supertask-files' for the init file."
  (if (y-or-n-p "Changed for this session.  Copy the new list as Elisp for your config.el? ")
      (org-supertask-copy-files-config)
    (message "Changed for this session; M-x org-supertask-copy-files-config copies the Elisp")))

;;;###autoload
(defun org-supertask-add-file (file &optional name offer)
  "Manage FILE with org-supertask, shown as NAME in the dashboard.
FILE is an Org file, which is created when missing, a directory or a
wildcard pattern.  The change lasts for the session; with OFFER (as
interactively), offer to copy the new configuration for your init
file."
  (interactive
   (list (read-file-name "Add an Org file, directory or pattern: " (or org-directory default-directory))
         (let ((n (string-trim (read-string "Name in the dashboard (empty: the file name): "))))
           (and (not (string-empty-p n)) n))
         t))
  (let* ((path (abbreviate-file-name (expand-file-name file)))
         (single (not (or (file-directory-p path) (org-supertask--pattern-p path)))))
    (when (and single (not (string-match-p "\\.org\\'" path)))
      (user-error "Not an Org file: %s" path))
    (org-supertask--ensure-explicit-files)
    (let ((entries (org-supertask--files-entries)))
      (when (cl-find (expand-file-name path) entries
                     :key (lambda (e) (expand-file-name (org-supertask--entry-file e)))
                     :test #'equal)
        (user-error "%s is already managed" path))
      (setq org-supertask-files (append entries (list (if name (list path :name name) path)))))
    ;; The user asked for this file: create it now if it is missing.
    (when single (org-supertask--file-buffer (expand-file-name path) t))
    (org-supertask--files-changed)
    (message "Added %s" path)
    (when offer (org-supertask--offer-to-copy-files))))

;;;###autoload
(defun org-supertask-remove-file (file &optional offer)
  "Stop managing FILE; the file itself is left untouched.
The change lasts for the session; with OFFER (as interactively),
offer to copy the new configuration for your init file."
  (interactive
   (let ((entries (org-supertask--files-entries)))
     (unless entries (user-error "No file is configured"))
     (list (completing-read "Stop managing: "
                            (mapcar #'org-supertask--entry-file entries) nil t)
           t)))
  (org-supertask--ensure-explicit-files)
  (let* ((entries (org-supertask--files-entries))
         (entry (cl-find (expand-file-name file) entries
                         :key (lambda (e) (expand-file-name (org-supertask--entry-file e)))
                         :test #'equal)))
    (unless entry
      (user-error "%s is not in `org-supertask-files' (it may come from a directory or a pattern)"
                  file))
    (setq org-supertask-files (or (remove entry entries)
                                  (user-error "Keep at least one file")))
    (org-supertask--files-changed)
    (message "Removed %s" file)
    (when offer (org-supertask--offer-to-copy-files))))

;;;###autoload
(defun org-supertask-copy-files-config ()
  "Copy the files configuration as Elisp, to paste in your config.el."
  (interactive)
  (let ((form (if (eq org-supertask-files 'agenda)
                  "(setq org-supertask-files 'agenda)"
                (concat "(setq org-supertask-files\n      '"
                        (string-trim (let ((print-quoted t)) (pp-to-string (org-supertask--files-entries))))
                        ")"))))
    (kill-new form)
    (message "Copied the files configuration: paste it in your config.el")))


;;;; Command menu

(transient-define-prefix org-supertask-dispatch ()
  "Every org-supertask command."
  [["Create"
    ("a" "quick add (todo.txt line)" org-supertask-quick-add)
    ("A" "new task (form)" org-supertask-new-task)
    ("M" "new meeting" org-supertask-new-meeting)
    ("P" "new project" org-supertask-new-project)
    ("o" "add below / at top" org-supertask-add-below)
    ("ns" "new subtask" org-supertask-new-subtask)]
   ["Edit"
    ("e" "edit every field" org-supertask-edit)
    ("E" "edit as Org text" org-supertask-edit-raw)
    ("R" "rename" org-supertask-rename)
    ("i" "notes" org-supertask-edit-description)
    ("ct" "tags" org-supertask-set-tags)
    ("ce" "effort" org-supertask-set-effort)
    ("cl" "location" org-supertask-set-location)
    ("ca" "attendees" org-supertask-set-attendees)
    ("m" "move to project" org-supertask-move)]
   ["State & priority"
    ("x" "done / reopen" org-supertask-toggle-done)
    ("X" "cancel" org-supertask-cancel)
    ("t" "set state" org-supertask-set-state)
    ("p" "set priority" org-supertask-set-priority)
    ("+" "priority up" org-supertask-priority-up)
    ("-" "priority down" org-supertask-priority-down)]]
  [["Dates"
    ("s" "schedule" org-supertask-schedule)
    ("D" "deadline" org-supertask-deadline)
    ("H" "one day earlier" org-supertask-shift-earlier)
    ("L" "one day later" org-supertask-shift-later)
    ("cr" "repeat" org-supertask-set-repeat)
    ("ds" "remove schedule" org-supertask-remove-schedule)
    ("dD" "remove deadline" org-supertask-remove-deadline)]
   ["Clock"
    ("I" "clock in" org-supertask-clock-in)
    ("O" "clock out" org-supertask-clock-out)
    ("Cc" "cancel the clock" org-supertask-clock-cancel)
    ("Cg" "go to the clock" org-supertask-clock-goto)
    ("Cl" "log time worked" org-supertask-clock-log)
    ("Cr" "clock report" org-supertask-clock-report)]
   ["Delete & undo"
    ("dd" "delete" org-supertask-delete)
    ("da" "archive" org-supertask-archive)
    ("dA" "archive done entries" org-supertask-archive-done)
    ("dp" "remove priority" org-supertask-remove-priority)
    ("u" "undo" org-supertask-undo)]]
  [["View"
    ("vp" "projects" org-supertask-view-projects)
    ("va" "agenda" org-supertask-view-agenda)
    ("vs" "states" org-supertask-view-states)
    ("vP" "priority" org-supertask-view-priority)
    ("vm" "meetings" org-supertask-view-meetings)
    ("vl" "todo.txt list" org-supertask-view-list)
    ("vd" "done (archive)" org-supertask-view-done)
    ("zh" "show/hide done" org-supertask-toggle-show-done)
    ("S" "cycle the sort" org-supertask-cycle-sort)]
   ["Filter"
    ("/" "filter" org-supertask-filter)
    ("fp" "by project" org-supertask-filter-project)
    ("ft" "by tag" org-supertask-filter-tag)
    ("fs" "by state" org-supertask-filter-state)
    ("fP" "by priority" org-supertask-filter-priority)
    ("fx" "clear the selection" org-supertask-clear-selection)
    ("F" "clear the filter" org-supertask-filter-clear)]
   ["Display"
    ("T" "cycle the theme" org-supertask-cycle-theme)
    ("[" "filters pane" org-supertask-toggle-sidebar)
    ("]" "detail pane" org-supertask-toggle-detail)
    ("wh" "focus filters" org-supertask-focus-sidebar)
    ("wl" "focus detail" org-supertask-focus-detail)
    ("zl" "line numbers" org-supertask-toggle-line-numbers)
    ("zD" "density" org-supertask-toggle-density)
    ("," "settings" org-supertask-settings)
    (":" "command palette" org-supertask-command-palette)
    ("h" "help" org-supertask-help)]
   ["Files & other"
    ("!a" "add a file" org-supertask-add-file)
    ("!r" "remove a file" org-supertask-remove-file)
    ("!c" "copy the files config" org-supertask-copy-files-config)
    ("!e" "export todo.txt" org-supertask-export-todotxt)
    ("RET" "open in Org" org-supertask-open)
    ("gr" "refresh" org-supertask-refresh)
    ("yy" "copy title" org-supertask-copy-title)
    ("yb" "copy notes" org-supertask-copy-notes)
    ("yt" "copy as todo.txt" org-supertask-copy-todotxt)
    ("yl" "store Org link" org-supertask-store-link)
    ("q" "quit" org-supertask-quit)]])


;;;; Keymaps

(defconst org-supertask--bindings
  '(("j" . org-supertask-next-line)
    ("k" . org-supertask-previous-line)
    ("<down>" . org-supertask-next-line)
    ("<up>" . org-supertask-previous-line)
    ("C-n" . org-supertask-next-line)
    ("gg" . org-supertask-first-line)
    ("G" . org-supertask-last-line)
    ("<home>" . org-supertask-first-line)
    ("<end>" . org-supertask-last-line)
    ("M-<" . org-supertask-first-line)
    ("M->" . org-supertask-last-line)
    ("C-d" . org-supertask-half-page-down)
    ("<next>" . org-supertask-page-down)
    ("<prior>" . org-supertask-page-up)
    ("zz" . org-supertask-scroll-cursor-center)
    ("zt" . org-supertask-scroll-cursor-top)
    ("zb" . org-supertask-scroll-cursor-bottom)
    ("gj" . org-supertask-next-group)
    ("gk" . org-supertask-previous-group)
    ("}" . org-supertask-next-group)
    ("{" . org-supertask-previous-group)
    ("RET" . org-supertask-open)
    ("<return>" . org-supertask-open)
    ("go" . org-supertask-open-other-window)
    ("TAB" . org-supertask-toggle)
    ("<tab>" . org-supertask-toggle)
    ("<backtab>" . org-supertask-cycle-all)
    ("za" . org-supertask-toggle-group)
    ("zo" . org-supertask-open-group)
    ("zc" . org-supertask-close-group)
    ("zR" . org-supertask-expand-all)
    ("zM" . org-supertask-collapse-all)
    ("zh" . org-supertask-toggle-show-done)
    ("zl" . org-supertask-toggle-line-numbers)
    ("zD" . org-supertask-toggle-density)
    ("gt" . org-supertask-next-view)
    ("gT" . org-supertask-previous-view)
    (">" . org-supertask-next-view)
    ("<" . org-supertask-previous-view)
    ("S" . org-supertask-cycle-sort)
    ("T" . org-supertask-cycle-theme)
    ("[" . org-supertask-toggle-sidebar)
    ("]" . org-supertask-toggle-detail)
    ("C-w h" . org-supertask-focus-left)
    ("C-w l" . org-supertask-focus-right)
    ("C-w C-h" . org-supertask-focus-left)
    ("C-w C-l" . org-supertask-focus-right)
    ("C-w <left>" . org-supertask-focus-left)
    ("C-w <right>" . org-supertask-focus-right)
    ("/" . org-supertask-filter)
    ("F" . org-supertask-filter-clear)
    ("ff" . org-supertask-filter)
    ("fp" . org-supertask-filter-project)
    ("ft" . org-supertask-filter-tag)
    ("fs" . org-supertask-filter-state)
    ("fP" . org-supertask-filter-priority)
    ("fc" . org-supertask-filter-clear)
    ("fx" . org-supertask-clear-selection)
    ("gr" . org-supertask-refresh)
    ("g?" . org-supertask-dispatch)
    ("?" . org-supertask-help)
    (":" . org-supertask-command-palette)
    ("," . org-supertask-settings)
    ("q" . org-supertask-quit)
    ("v" . org-supertask-toggle-select)
    ("V" . org-supertask-toggle-select)
    ("a" . org-supertask-quick-add)
    ("A" . org-supertask-new-task)
    ("o" . org-supertask-add-below)
    ("M" . org-supertask-new-meeting)
    ("P" . org-supertask-new-project)
    ("nt" . org-supertask-new-task)
    ("nm" . org-supertask-new-meeting)
    ("np" . org-supertask-new-project)
    ("ns" . org-supertask-new-subtask)
    ("na" . org-supertask-quick-add)
    ("e" . org-supertask-edit)
    ("E" . org-supertask-edit-raw)
    ("R" . org-supertask-rename)
    ("cc" . org-supertask-rename)
    ("i" . org-supertask-edit-description)
    ("cD" . org-supertask-edit-description)
    ("x" . org-supertask-toggle-done)
    ("X" . org-supertask-cancel)
    ("t" . org-supertask-set-state)
    ("cS" . org-supertask-set-state)
    ("p" . org-supertask-set-priority)
    ("cp" . org-supertask-set-priority)
    ("+" . org-supertask-priority-up)
    ("-" . org-supertask-priority-down)
    ("K" . org-supertask-priority-up)
    ("J" . org-supertask-priority-down)
    ("s" . org-supertask-schedule)
    ("cs" . org-supertask-schedule)
    ("D" . org-supertask-deadline)
    ("cd" . org-supertask-deadline)
    ("H" . org-supertask-shift-earlier)
    ("L" . org-supertask-shift-later)
    ("cr" . org-supertask-set-repeat)
    ("@" . org-supertask-set-tags)
    ("ct" . org-supertask-set-tags)
    ("ce" . org-supertask-set-effort)
    ("cl" . org-supertask-set-location)
    ("ca" . org-supertask-set-attendees)
    ("m" . org-supertask-move)
    ("cm" . org-supertask-move)
    ("M-j" . org-supertask-move-down)
    ("M-k" . org-supertask-move-up)
    ("I" . org-supertask-clock-in)
    ("O" . org-supertask-clock-out)
    ("Ci" . org-supertask-clock-in)
    ("Co" . org-supertask-clock-out)
    ("Cc" . org-supertask-clock-cancel)
    ("Cg" . org-supertask-clock-goto)
    ("Cl" . org-supertask-clock-log)
    ("Cr" . org-supertask-clock-report)
    ("dd" . org-supertask-delete)
    ("ds" . org-supertask-remove-schedule)
    ("dD" . org-supertask-remove-deadline)
    ("dp" . org-supertask-remove-priority)
    ("da" . org-supertask-archive)
    ("dA" . org-supertask-archive-done)
    ("u" . org-supertask-undo)
    ("yy" . org-supertask-copy-title)
    ("yb" . org-supertask-copy-notes)
    ("yt" . org-supertask-copy-todotxt)
    ("yl" . org-supertask-store-link)
    ("<down-mouse-1>" . ignore)
    ("<mouse-1>" . org-supertask-mouse-select)
    ("<double-mouse-1>" . org-supertask-mouse-open)
    ("<wheel-down>" . org-supertask-scroll-down)
    ("<wheel-up>" . org-supertask-scroll-up)
    ("<mouse-5>" . org-supertask-scroll-down)
    ("<mouse-4>" . org-supertask-scroll-up))
  "Keys of the dashboard, for Emacs and Evil (normal and motion states).")

(defconst org-supertask--emacs-bindings
  '(("C-p" . org-supertask-previous-line)
    ("SPC" . org-supertask-page-down)
    ("S-SPC" . org-supertask-page-up)
    ("DEL" . org-supertask-page-up))
  "Keys of the dashboard without Evil.")

(defconst org-supertask--evil-bindings
  '(("C-u" . org-supertask-half-page-up)
    ("C-f" . org-supertask-page-down)
    ("C-b" . org-supertask-page-up)
    ("C-p" . org-supertask-command-palette))
  "Keys of the dashboard in Evil's normal and motion states only.")

(defconst org-supertask--select-bindings
  '(("x" . org-supertask-toggle-done)
    ("X" . org-supertask-cancel)
    ("t" . org-supertask-set-state)
    ("p" . org-supertask-set-priority)
    ("+" . org-supertask-priority-up)
    ("-" . org-supertask-priority-down)
    ("K" . org-supertask-priority-up)
    ("J" . org-supertask-priority-down)
    ("s" . org-supertask-schedule)
    ("D" . org-supertask-deadline)
    ("H" . org-supertask-shift-earlier)
    ("L" . org-supertask-shift-later)
    ("@" . org-supertask-set-tags)
    ("m" . org-supertask-move)
    ("d" . org-supertask-delete)
    ("v" . org-supertask-select-cancel)
    ("V" . org-supertask-select-cancel)
    ("q" . org-supertask-select-cancel)
    ("C-g" . org-supertask-select-cancel)
    ("<escape>" . org-supertask-select-cancel))
  "Keys acting on every selected line during a multi-selection.")

(defconst org-supertask--sidebar-bindings
  '(("j" . org-supertask-sidebar-next)
    ("k" . org-supertask-sidebar-previous)
    ("<down>" . org-supertask-sidebar-next)
    ("<up>" . org-supertask-sidebar-previous)
    ("gg" . org-supertask-sidebar-first)
    ("G" . org-supertask-sidebar-last)
    ("<home>" . org-supertask-sidebar-first)
    ("<end>" . org-supertask-sidebar-last)
    ("C-d" . org-supertask-sidebar-half-page-down)
    ("RET" . org-supertask-sidebar-select)
    ("<return>" . org-supertask-sidebar-select)
    ("c" . org-supertask-clear-selection)
    ("q" . org-supertask-focus-list)
    ("C-g" . org-supertask-focus-list)
    ("<escape>" . org-supertask-focus-list))
  "Keys of the FILTERS pane while it has the focus, for Emacs and Evil.")

(defconst org-supertask--detail-bindings
  '(("j" . org-supertask-detail-scroll-down)
    ("k" . org-supertask-detail-scroll-up)
    ("<down>" . org-supertask-detail-scroll-down)
    ("<up>" . org-supertask-detail-scroll-up)
    ("gg" . org-supertask-detail-top)
    ("G" . org-supertask-detail-bottom)
    ("<home>" . org-supertask-detail-top)
    ("<end>" . org-supertask-detail-bottom)
    ("C-d" . org-supertask-detail-half-page-down)
    ("q" . org-supertask-focus-list)
    ("C-g" . org-supertask-focus-list)
    ("<escape>" . org-supertask-focus-list))
  "Keys of the DETAIL pane while it has the focus, for Emacs and Evil.")

(defconst org-supertask--pane-emacs-bindings
  '((sidebar ("C-n" . org-supertask-sidebar-next) ("C-p" . org-supertask-sidebar-previous))
    (detail ("C-n" . org-supertask-detail-scroll-down) ("C-p" . org-supertask-detail-scroll-up)))
  "Keys of the focused panes without Evil.
With Evil, the key of `org-supertask-command-palette' is kept.")

(defconst org-supertask--pane-evil-bindings
  '((sidebar ("C-u" . org-supertask-sidebar-half-page-up))
    (detail ("C-u" . org-supertask-detail-half-page-up)))
  "Keys of the focused panes in Evil's normal and motion states only.
Without Evil, `universal-argument' keeps its key.")

(defconst org-supertask--prefix-descriptions
  '(("n" . "new…") ("c" . "change…") ("d" . "delete/remove…") ("C" . "clock…")
    ("f" . "filter…") ("y" . "copy…") ("z" . "fold/display…") ("g" . "go/views…"))
  "Descriptions of the dashboard prefix keys, shown by which-key.")

(defconst org-supertask--form-bindings
  '(("j" . org-supertask-form-next)
    ("k" . org-supertask-form-previous)
    ("<down>" . org-supertask-form-next)
    ("<up>" . org-supertask-form-previous)
    ("TAB" . org-supertask-form-next)
    ("<tab>" . org-supertask-form-next)
    ("<backtab>" . org-supertask-form-previous)
    ("RET" . org-supertask-form-edit)
    ("<return>" . org-supertask-form-edit)
    ("c" . org-supertask-form-edit)
    ("x" . org-supertask-form-clear)
    ("i" . org-supertask-form-title)
    ("t" . org-supertask-form-state)
    ("p" . org-supertask-form-priority)
    ("m" . org-supertask-form-target)
    ("s" . org-supertask-form-scheduled)
    ("d" . org-supertask-form-deadline)
    ("r" . org-supertask-form-repeat)
    ("e" . org-supertask-form-effort)
    ("T" . org-supertask-form-tags)
    ("l" . org-supertask-form-location)
    ("a" . org-supertask-form-attendees)
    ("D" . org-supertask-form-description)
    ("C-c C-c" . org-supertask-form-save)
    ("ZZ" . org-supertask-form-save)
    ("C-c C-k" . org-supertask-form-cancel)
    ("ZQ" . org-supertask-form-cancel)
    ("q" . org-supertask-form-cancel))
  "Keys of the forms.")

(defun org-supertask--describe-prefixes (map)
  "Give the prefix keys of MAP a description for which-key."
  (pcase-dolist (`(,key . ,desc) org-supertask--prefix-descriptions)
    (let ((def (lookup-key map (kbd key))))
      (when (keymapp def)
        (define-key map (kbd key) (cons desc def))))))

(defun org-supertask--make-map (bindings &optional parent)
  "Return a keymap with BINDINGS, inheriting from PARENT."
  (let ((map (make-sparse-keymap)))
    (when parent (set-keymap-parent map parent))
    (pcase-dolist (`(,key . ,cmd) bindings)
      (define-key map (kbd key) cmd))
    map))

(defvar org-supertask-mode-map
  (let ((map (org-supertask--make-map (append org-supertask--bindings
                                              org-supertask--emacs-bindings))))
    (org-supertask--describe-prefixes map)
    map)
  "Keymap of the org-supertask dashboard.")

(pcase-dolist (`(,key . ,cmd) org-supertask--select-bindings)
  (define-key org-supertask-select-mode-map (kbd key) cmd))

(pcase-dolist (`(,key . ,cmd) (append org-supertask--sidebar-bindings
                                      (alist-get 'sidebar org-supertask--pane-emacs-bindings)))
  (define-key org-supertask-sidebar-mode-map (kbd key) cmd))

(pcase-dolist (`(,key . ,cmd) (append org-supertask--detail-bindings
                                      (alist-get 'detail org-supertask--pane-emacs-bindings)))
  (define-key org-supertask-detail-mode-map (kbd key) cmd))

(defvar org-supertask-form-mode-map
  (org-supertask--make-map org-supertask--form-bindings)
  "Keymap of the org-supertask forms.")

(define-derived-mode org-supertask-form-mode special-mode "SuperTask-Form"
  "Major mode of the org-supertask entry forms.
Move with j and k, edit the field at point with RET or with its key,
save with \\<org-supertask-form-mode-map>\\[org-supertask-form-save] or ZZ, \
cancel with \\[org-supertask-form-cancel], ZQ or q."
  :group 'org-supertask
  (buffer-disable-undo)
  (setq-local truncate-lines t)
  (setq-local header-line-format
              (substitute-command-keys
               " \\<org-supertask-form-mode-map>j/k move · RET or the field key edits · x clears · \\[org-supertask-form-save] or ZZ save · \\[org-supertask-form-cancel], ZQ or q cancel"))
  (add-hook 'kill-buffer-hook #'org-supertask--form-cleanup nil t))

(defun org-supertask--setup-evil ()
  "Install the Evil keys of the dashboard and the forms."
  (when (fboundp 'evil-define-key*)
    (evil-set-initial-state 'org-supertask-mode 'normal)
    (evil-set-initial-state 'org-supertask-form-mode 'normal)
    (pcase-dolist (`(,key . ,cmd) (append org-supertask--bindings org-supertask--evil-bindings))
      (evil-define-key* '(normal motion) org-supertask-mode-map (kbd key) cmd))
    (when (fboundp 'evil-define-minor-mode-key)
      (pcase-dolist (`(,key . ,cmd) org-supertask--select-bindings)
        (evil-define-minor-mode-key '(normal motion) 'org-supertask-select-mode (kbd key) cmd))
      (pcase-dolist (`(,key . ,cmd) (append org-supertask--sidebar-bindings
                                            (alist-get 'sidebar org-supertask--pane-evil-bindings)))
        (evil-define-minor-mode-key '(normal motion) 'org-supertask-sidebar-mode (kbd key) cmd))
      (pcase-dolist (`(,key . ,cmd) (append org-supertask--detail-bindings
                                            (alist-get 'detail org-supertask--pane-evil-bindings)))
        (evil-define-minor-mode-key '(normal motion) 'org-supertask-detail-mode (kbd key) cmd)))
    (dolist (state '(normal motion))
      (when-let* ((aux (evil-get-auxiliary-keymap org-supertask-mode-map state)))
        (org-supertask--describe-prefixes aux)))
    (pcase-dolist (`(,key . ,cmd) org-supertask--form-bindings)
      (evil-define-key* '(normal motion) org-supertask-form-mode-map (kbd key) cmd))
    (evil-define-key* 'normal org-supertask-edit-mode-map
      (kbd "ZZ") #'org-supertask-edit-commit
      (kbd "ZQ") #'org-supertask-edit-abort)))

(with-eval-after-load 'evil (org-supertask--setup-evil))

(with-eval-after-load 'evil-snipe
  (dolist (mode '(org-supertask-mode org-supertask-form-mode))
    (add-to-list 'evil-snipe-disabled-modes mode)))


;;;; Dashboard mode and entry point

(defun org-supertask--defer-render (buffer &optional rescan)
  "Redraw BUFFER soon, scanning again when RESCAN is non-nil."
  (when (and (buffer-live-p buffer)
             (not (buffer-local-value 'org-supertask--pending-render buffer)))
    (with-current-buffer buffer (setq org-supertask--pending-render t))
    (run-at-time 0 nil
                 (lambda ()
                   (when (buffer-live-p buffer)
                     (with-current-buffer buffer
                       (setq org-supertask--pending-render nil)
                       (when rescan (org-supertask--rescan))
                       (org-supertask--render)))))))

(defun org-supertask--on-resize (window)
  "Redraw the dashboard shown in WINDOW when its size changed."
  (when (window-live-p window)
    (let ((buf (window-buffer window)))
      (with-current-buffer buf
        (when (and (derived-mode-p 'org-supertask-mode) org-supertask--geo)
          (let ((size (org-supertask--size window)))
            (unless (and (= (car size) (plist-get org-supertask--geo :width))
                         (= (cdr size) (plist-get org-supertask--geo :height)))
              (org-supertask--defer-render buf))))))))

(defun org-supertask--on-select (window)
  "Refresh the dashboard shown in WINDOW when it is selected and stale."
  (when (and (window-live-p window) (eq window (selected-window)))
    (let ((buf (window-buffer window)))
      (with-current-buffer buf
        (when (and (derived-mode-p 'org-supertask-mode) (org-supertask--stale-p))
          (org-supertask--defer-render buf t))))))

(defun org-supertask--refresh-if-stale ()
  "Refresh the dashboard when the files changed.
While a prompt is active, try again later: the command reading it
may be holding entries of the current scan."
  (setq org-supertask--refresh-timer nil)
  (if (active-minibuffer-window)
      ;; Retry once the prompt is left.  Re-arming an idle timer from
      ;; an idle timer would fire it again at once, in a busy loop.
      (add-hook 'minibuffer-exit-hook #'org-supertask--refresh-after-minibuffer)
    (when-let* ((buf (org-supertask--dashboard)))
      (with-current-buffer buf
        (when (org-supertask--stale-p)
          (org-supertask--rescan)
          (org-supertask--render))))))

(defun org-supertask--refresh-after-minibuffer ()
  "Schedule the refresh postponed while a prompt was active."
  (remove-hook 'minibuffer-exit-hook #'org-supertask--refresh-after-minibuffer)
  (org-supertask--schedule-refresh))

(defun org-supertask--schedule-refresh (&rest _)
  "Refresh the dashboard once Emacs is idle."
  (when (org-supertask--dashboard)
    (when (timerp org-supertask--refresh-timer) (cancel-timer org-supertask--refresh-timer))
    (setq org-supertask--refresh-timer
          (run-with-idle-timer 0.3 nil #'org-supertask--refresh-if-stale))))

(defun org-supertask--after-save ()
  "Refresh the dashboard after a managed file is saved."
  (when (and buffer-file-name (derived-mode-p 'org-mode) (org-supertask--dashboard)
             (member (expand-file-name buffer-file-name) (org-supertask--expand-files)))
    (org-supertask--schedule-refresh)))

(defun org-supertask--tick ()
  "Update the clock shown in the status bar of the dashboard."
  (if-let* ((buf (org-supertask--dashboard)))
      (when (and (org-clocking-p) (get-buffer-window buf t))
        (with-current-buffer buf
          (when org-supertask--geo
            (let ((org-supertask--palette (org-supertask--theme-palette)))
              (org-supertask--update-bars org-supertask--geo)))))
    (when (timerp org-supertask--timer) (cancel-timer org-supertask--timer))
    (setq org-supertask--timer nil)))

(defun org-supertask--install-hooks ()
  "Install the hooks keeping the dashboard up to date."
  (add-hook 'after-save-hook #'org-supertask--after-save)
  (add-hook 'org-after-todo-state-change-hook #'org-supertask--schedule-refresh)
  (add-hook 'org-clock-in-hook #'org-supertask--schedule-refresh)
  (add-hook 'org-clock-out-hook #'org-supertask--schedule-refresh)
  (add-hook 'org-clock-cancel-hook #'org-supertask--schedule-refresh)
  (add-hook 'org-after-note-stored-hook #'org-supertask--schedule-refresh)
  (unless (timerp org-supertask--timer)
    (setq org-supertask--timer (run-at-time 30 30 #'org-supertask--tick))))

(defun org-supertask--after-mode ()
  "Turn off what global modes turned on in the dashboard.
The selection is drawn by the dashboard itself: a line highlight or
line numbers would cross the three panes."
  (when (bound-and-true-p hl-line-mode) (hl-line-mode -1))
  ;; The built-in `global-hl-line-mode' tests its variable in each buffer.
  (when (bound-and-true-p global-hl-line-mode)
    (when (fboundp 'global-hl-line-unhighlight) (global-hl-line-unhighlight))
    (setq-local global-hl-line-mode nil))
  (when (bound-and-true-p display-line-numbers-mode) (display-line-numbers-mode -1)))

(define-derived-mode org-supertask-mode special-mode "SuperTask"
  "Major mode of the org-supertask dashboard.
Press ? for the keys, : for the command palette, , for the settings.
\`C-w h' and \`C-w l' give the focus to the FILTERS pane, the list and
the DETAIL pane; in the FILTERS pane, RET shows only one project and
Clear selection shows everything again.

\\{org-supertask-mode-map}"
  :group 'org-supertask
  :after-hook (org-supertask--after-mode)
  ;; Every redraw replaces the whole text: undo history is useless here
  ;; and would keep old renders alive (u is `org-supertask-undo').
  (buffer-disable-undo)
  (setq-local truncate-lines t)
  (setq-local revert-buffer-function #'org-supertask--revert)
  (setq-local header-line-format "")
  (setq-local mode-line-format "")
  ;; The selected line is drawn by the dashboard: no cursor, no scrolling.
  (setq-local cursor-type nil)
  (setq-local cursor-in-non-selected-windows nil)
  (setq-local evil-normal-state-cursor (list nil))
  (setq-local evil-motion-state-cursor (list nil))
  (setq-local evil-visual-state-cursor (list nil))
  (setq-local evil-emacs-state-cursor (list nil))
  (setq-local scroll-margin 0)
  (setq-local auto-hscroll-mode nil)
  (setq-local show-trailing-whitespace nil)
  (setq-local org-supertask--view org-supertask-default-view)
  (setq-local org-supertask--show-done org-supertask-show-done)
  (setq-local org-supertask--sort org-supertask-default-sort)
  (setq-local org-supertask--sidebar-p org-supertask-show-sidebar)
  (setq-local org-supertask--detail-p org-supertask-show-detail)
  (setq-local org-supertask--line-numbers org-supertask-line-numbers)
  (setq-local org-supertask--density org-supertask-density)
  (add-hook 'post-command-hook #'org-supertask--post-command nil t)
  (add-hook 'window-size-change-functions #'org-supertask--on-resize nil t)
  (add-hook 'window-buffer-change-functions #'org-supertask--on-resize nil t)
  (add-hook 'window-selection-change-functions #'org-supertask--on-select nil t)
  (add-hook 'kill-buffer-hook (lambda () (org-supertask--free-db org-supertask--db)) nil t))

;;;###autoload
(defun org-supertask ()
  "Open the org-supertask dashboard."
  (interactive)
  (let ((buf (get-buffer-create org-supertask-buffer-name)))
    (with-current-buffer buf
      (unless (derived-mode-p 'org-supertask-mode) (org-supertask-mode)))
    (if-let* ((win (get-buffer-window buf)))
        (select-window win)
      (pop-to-buffer-same-window buf))
    (org-supertask--install-hooks)
    (with-current-buffer buf
      (org-supertask--after-mode)
      (org-supertask--rescan)
      (org-supertask--render))
    buf))

(provide 'org-supertask)
;;; org-supertask.el ends here
