;;; org-supertask-test.el --- Tests for org-supertask -*- lexical-binding: t; -*-

;; Run with:
;;   emacs -Q --batch -L <org> -L <evil> -L <goto-chg> -L . \
;;     -l test/org-supertask-test.el -f ert-run-tests-batch-and-exit

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'org-supertask)

(defconst org-supertask-test-keywords
  '((sequence "TODO(t)" "MEETING(m)" "PROJ(p)" "IDEA(a)" "CHECK(h)" "INPROGRESS(i)"
              "FEATURE(f)" "ONHOLD(o)" "BUG(b)" "|" "DONE(d)" "CANCELED(c)" "FIXED(x)")))

(defvar org-supertask-test-dir nil)

(defun org-supertask-test-day (offset &optional hm)
  "Return the active timestamp of today plus OFFSET days, at HM."
  (let ((time (time-add (current-time) (* offset 86400))))
    (if hm
        (format "<%s %s>" (format-time-string "%Y-%m-%d %a" time) hm)
      (format-time-string "<%Y-%m-%d %a>" time))))

(defun org-supertask-test-ymd (offset)
  "Return today plus OFFSET days as YYYY-MM-DD."
  (format-time-string "%Y-%m-%d" (time-add (current-time) (* offset 86400))))

(defmacro org-supertask-test-with-files (files &rest body)
  "Write FILES, an alist (NAME . CONTENT), manage them and run BODY."
  (declare (indent 1) (debug t))
  `(let* ((org-supertask-test-dir (file-name-as-directory (make-temp-file "org-supertask-test" t)))
          (org-supertask-files (mapcar (lambda (f) (expand-file-name (car f) org-supertask-test-dir))
                                       ,files))
          (org-supertask-default-file nil)
          (org-supertask-meetings-file nil)
          (org-supertask-inbox-heading "Inbox")
          (org-supertask-meetings-heading "Meetings")
          (org-supertask-projects-heading nil)
          (org-supertask-meeting-duration 60)
          (org-supertask-meeting-end-style 'range)
          (org-supertask-clock-in-state nil)
          (org-supertask--undo-stack nil)
          (org-todo-keywords org-supertask-test-keywords)
          (org-log-done 'time)
          (org-log-into-drawer t)
          (org-log-repeat 'time)
          (org-clock-out-remove-zero-time-clocks nil)
          (org-clock-into-drawer t)
          (org-adapt-indentation nil)
          (org-tags-column 0)
          (org-enforce-todo-dependencies nil)
          (org-archive-location "%s_archive::")
          (org-archive-save-context-info nil)
          (org-supertask--test-size '(140 . 40))
          (org-supertask--current-theme nil)
          (org-supertask-theme 'muted-slate)
          (org-supertask-use-org-faces nil)
          (org-supertask-priority-style 'letter)
          (org-supertask-date-style 'iso)
          (org-supertask-default-sort 'auto)
          (org-supertask-density 'compact)
          (org-supertask-show-sidebar t)
          (org-supertask-show-detail t)
          (org-supertask-line-numbers t)
          (org-supertask-auto-save t))
     (dolist (f ,files)
       (with-temp-file (expand-file-name (car f) org-supertask-test-dir) (insert (cdr f))))
     (unwind-protect
         (progn ,@body)
       (when (org-clocking-p) (ignore-errors (org-clock-out)))
       (dolist (buf (buffer-list))
         (when (or (string-prefix-p "*org-supertask" (buffer-name buf))
                   (and (buffer-file-name buf)
                        (string-prefix-p org-supertask-test-dir (buffer-file-name buf))))
           (with-current-buffer buf (set-buffer-modified-p nil))
           (kill-buffer buf)))
       (delete-directory org-supertask-test-dir t))))

(defun org-supertask-test-text (name)
  "Return the text of the managed file NAME."
  (with-current-buffer (org-supertask--file-buffer (expand-file-name name org-supertask-test-dir))
    (save-restriction (widen) (buffer-substring-no-properties (point-min) (point-max)))))

(defun org-supertask-test-disk (name)
  "Return the text of the file NAME as saved on disk."
  (with-temp-buffer
    (insert-file-contents (expand-file-name name org-supertask-test-dir))
    (buffer-string)))

(defun org-supertask-test-dashboard ()
  "Open the dashboard and return its buffer."
  (save-window-excursion (org-supertask))
  (get-buffer org-supertask-buffer-name))

(defun org-supertask-test-row-title (row)
  "Return the title shown by ROW: its entry, or its group label."
  (pcase (org-supertask-row-kind row)
    ('item (org-supertask-item-title (org-supertask-row-item row)))
    ('group (org-supertask-group-label (org-supertask-row-group row)))))

(defun org-supertask-test-goto (title)
  "Select the first dashboard line whose entry or group contains TITLE."
  (let ((i (cl-position-if (lambda (row)
                             (let ((text (org-supertask-test-row-title row)))
                               (and text (string-search title text))))
                           org-supertask--rows)))
    (unless i
      (error "No line with %S among %S" title
             (delq nil (mapcar #'org-supertask-test-row-title org-supertask--rows))))
    (setq org-supertask--cursor i)
    (org-supertask--draw)))

(defun org-supertask-test-select (from to)
  "Select the lines from the one showing FROM to the one showing TO."
  (org-supertask-test-goto from)
  (org-supertask-toggle-select)
  (org-supertask-test-goto to))

(defun org-supertask-test-shown (&optional pane)
  "Return the text of the dashboard, or of its PANE: `side', `list' or `detail'."
  (let* ((geo org-supertask--geo)
         (from (pcase pane ('list (plist-get geo :sw))
                 ('detail (+ (plist-get geo :sw) (plist-get geo :lw)))
                 (_ 0)))
         (to (pcase pane ('side (plist-get geo :sw))
               ('list (+ (plist-get geo :sw) (plist-get geo :lw)))
               (_ nil))))
    (mapconcat (lambda (line)
                 (if pane
                     (let ((w (string-width line)))
                       (truncate-string-to-width line (min w (or to w)) (min w from)))
                   line))
               (split-string (buffer-substring-no-properties (point-min) (point-max)) "\n")
               "\n")))

(defun org-supertask-test-item (db title)
  "Return the item of DB titled TITLE."
  (or (cl-find title (org-supertask-db-items db) :key #'org-supertask-item-title :test #'equal)
      (error "No item %S" title)))

(defmacro org-supertask-test-answers (answers &rest body)
  "Run BODY answering minibuffer prompts with ANSWERS, in order."
  (declare (indent 1) (debug t))
  `(let ((answers ,answers))
     (cl-letf (((symbol-function 'read-from-minibuffer)
                (lambda (&rest _) (or (pop answers) (error "No answer left"))))
               ((symbol-function 'read-string)
                (lambda (&rest _) (or (pop answers) (error "No answer left"))))
               ((symbol-function 'completing-read)
                (lambda (_prompt coll &rest _)
                  (let ((a (or (pop answers) (error "No answer left"))))
                    (if (functionp a) (funcall a coll) a))))
               ((symbol-function 'y-or-n-p) (lambda (&rest _) t))
               ((symbol-function 'yes-or-no-p) (lambda (&rest _) t)))
       ,@body)))

(defconst org-supertask-test-sample
  (concat "#+TODO: TODO(t) MEETING(m) PROJ(p) IDEA(a) CHECK(h) INPROGRESS(i) FEATURE(f) ONHOLD(o) BUG(b) | DONE(d) CANCELED(c) FIXED(x)\n"
          "* Inbox\n"
          "** TODO Buy coffee\n"
          "* Meetings\n"
          "** MEETING Weekly sync\n"
          "SCHEDULED: <2026-12-09 Wed 10:00-11:00 +1w>\n"
          "** DONE Kickoff\n"
          "CLOSED: [2026-12-01 Tue 12:00]\n"
          "* PROJ Website :web:\n"
          "** TODO [#A] Fix login :backend:\n"
          "DEADLINE: <2026-12-10 Thu>\n"
          ":PROPERTIES:\n"
          ":Effort:   1:00\n"
          ":END:\n"
          ":LOGBOOK:\n"
          "CLOCK: [2026-12-07 Mon 09:00]--[2026-12-07 Mon 10:30] =>  1:30\n"
          ":END:\n"
          "Users are sent back to the login page.\n"
          "Happens on Safari.\n"
          "*** BUG Cookie not set\n"
          "** FEATURE Dark mode\n"
          "** DONE Old task\n"
          "* Notes\n"
          "Just text.\n"))


;;;; Parsing

(ert-deftest org-supertask-test-parse-ts ()
  (should (equal (org-supertask--parse-ts "<2026-12-09 Wed 14:30-15:30 .+1d -2d>")
                 '(:date (2026 12 9) :start "14:30" :end "15:30" :repeat ".+1d" :warn "-2d")))
  (should (equal (org-supertask--parse-ts "<2026-12-09 qua>")
                 '(:date (2026 12 9) :start nil :end nil :repeat nil :warn nil)))
  (should (equal (plist-get (org-supertask--parse-ts "<2026-12-09 Wed 9:05 ++1m>") :repeat) "++1m"))
  (should (equal (plist-get (org-supertask--parse-ts "[2026-12-01 Tue 12:00]") :start) "12:00"))
  (should-not (org-supertask--parse-ts "nonsense"))
  (should-not (org-supertask--parse-ts nil)))

(ert-deftest org-supertask-test-date-strings ()
  (let ((date '(:date (2026 12 9) :start "14:30" :end "15:30" :repeat "+1w" :warn nil)))
    (should (equal (org-supertask--date-string date) "2026-12-09 14:30-15:30"))
    (should (string-match-p "\\`<2026-12-09 [^ ]+ 14:30-15:30 \\+1w>\\'" (org-supertask--date-org date))))
  (should (equal (org-supertask--date-string '(:date (2026 1 2))) "2026-01-02")))

(ert-deftest org-supertask-test-normalize ()
  (should (equal (org-supertask--normalize-effort "1h30") "1:30"))
  (should (equal (org-supertask--normalize-effort "45m") "0:45"))
  (should (equal (org-supertask--normalize-effort "1.5h") "1:30"))
  (should (equal (org-supertask--normalize-effort "0:30") "0:30"))
  (should (equal (org-supertask--normalize-effort "") nil))
  (should-error (org-supertask--normalize-effort "soon") :type 'user-error)
  (should (equal (org-supertask--normalize-repeat "1w") "+1w"))
  (should (equal (org-supertask--normalize-repeat ".+1d") ".+1d"))
  (should (equal (org-supertask--normalize-repeat "weekly") "+1w"))
  (should (equal (org-supertask--normalize-repeat " ") nil))
  (should-error (org-supertask--normalize-repeat "often") :type 'user-error))

(ert-deftest org-supertask-test-parse-line ()
  (org-supertask-test-with-files `(("a.org" . ,org-supertask-test-sample))
    (let ((v (org-supertask--parse-line
              "BUG (A) Fix the login +Website @backend :urgent: sched:2026-12-10@10:00-11:00 due:2026-12-12 effort:1h30 rec:1w loc:\"Room 2\" -- Steps: log in twice.")))
      (should (equal (plist-get v :state) "BUG"))
      (should (equal (plist-get v :priority) ?A))
      (should (equal (plist-get v :title) "Fix the login"))
      (should (equal (plist-get v :project) "Website"))
      (should (equal (plist-get v :tags) '("backend" "urgent")))
      (should (equal (plist-get v :scheduled)
                     '(:date (2026 12 10) :start "10:00" :end "11:00")))
      (should (equal (plist-get (plist-get v :deadline) :date) '(2026 12 12)))
      (should-not (plist-get (plist-get v :deadline) :start))
      (should (equal (plist-get v :effort) "1:30"))
      (should (equal (plist-get v :repeat) "+1w"))
      (should (equal (plist-get v :location) "Room 2"))
      (should (equal (plist-get v :description) "Steps: log in twice.")))
    ;; Keywords must be written in capitals; other words are the title.
    (let ((v (org-supertask--parse-line "Bug in the parser http://x.org/a:b 10:00")))
      (should-not (plist-get v :state))
      (should (equal (plist-get v :title) "Bug in the parser http://x.org/a:b 10:00")))
    (let ((v (org-supertask--parse-line "Call Ana due:tomorrow [#c]")))
      (should (equal (plist-get v :priority) ?C))
      (should (equal (org-supertask--date-days (plist-get v :deadline)) (1+ (org-today)))))))


;;;; Scanning

(ert-deftest org-supertask-test-scan ()
  (org-supertask-test-with-files `(("a.org" . ,org-supertask-test-sample))
    (let* ((db (org-supertask--scan))
           (login (org-supertask-test-item db "Fix login"))
           (cookie (org-supertask-test-item db "Cookie not set"))
           (sync (org-supertask-test-item db "Weekly sync"))
           (kickoff (org-supertask-test-item db "Kickoff"))
           (website (org-supertask-test-item db "Website")))
      (unwind-protect
          (progn
            (should (= (length (org-supertask-db-items db)) 8))
            (should (eq (org-supertask-item-type website) 'project))
            (should (eq (org-supertask-item-type sync) 'meeting))
            (should (eq (org-supertask-item-type kickoff) 'meeting))
            (should (org-supertask-item-done kickoff))
            (should (eq (org-supertask-item-type login) 'task))
            (should (equal (org-supertask-item-priority login) ?A))
            (should (equal (org-supertask-item-local-tags login) '("backend")))
            (should (member "web" (org-supertask-item-tags login)))
            (should (= (org-supertask-item-clock login) 90))
            (should (equal (org-supertask-item-effort login) "1:00"))
            (should (org-supertask-item-desc login))
            (should-not (org-supertask-item-desc cookie))
            (should (equal (org-supertask-item-repeat sync) "+1w"))
            (should (equal (plist-get (org-supertask-item-sched sync) :end) "11:00"))
            ;; Containers.
            (should (eq (org-supertask-box-kind (org-supertask-item-box login)) 'project))
            (should (eq (org-supertask-box-item (org-supertask-item-box login)) website))
            (should (eq (org-supertask-item-box cookie) (org-supertask-item-box login)))
            (should (= (org-supertask-item-depth cookie) 1))
            (should (eq (org-supertask-box-special (org-supertask-item-box sync)) 'meetings))
            (should (equal (org-supertask-box-title (org-supertask-item-box
                                                     (org-supertask-test-item db "Buy coffee")))
                           "Inbox"))
            (let ((box (org-supertask-item-box login)))
              (should (= (org-supertask-box-count box) 4))
              (should (= (org-supertask-box-done box) 1)))
            (should (member "FIXED" (org-supertask-db-done-keywords db)))
            (should (equal (car (org-supertask-db-keywords db)) "TODO")))
        (org-supertask--free-db db)))))


;;;; Writing entries

(ert-deftest org-supertask-test-description ()
  (org-supertask-test-with-files `(("a.org" . ,org-supertask-test-sample))
    (let* ((db (org-supertask--scan))
           (login (org-supertask-test-item db "Fix login"))
           (dark (org-supertask-test-item db "Dark mode"))
           (old (org-supertask-test-item db "Old task")))
      (unwind-protect
          (progn
            (should (equal (org-supertask--with-item login (org-supertask--get-notes))
                           "Users are sent back to the login page.\nHappens on Safari."))
            (org-supertask--with-item login (org-supertask--set-notes "New text.\n\n"))
            (should (string-match-p ":END:\nNew text.\n\\*\\*\\* BUG Cookie not set"
                                    (org-supertask-test-text "a.org")))
            ;; The notes of this file start right after the metadata.
            (org-supertask--with-item dark (org-supertask--set-notes "Line 1\nLine 2"))
            (should (string-match-p "\\*\\* FEATURE Dark mode\nLine 1\nLine 2\n\\*\\* DONE Old task"
                                    (org-supertask-test-text "a.org")))
            (org-supertask--with-item dark (org-supertask--set-notes ""))
            (should (string-match-p "\\*\\* FEATURE Dark mode\n\\*\\* DONE Old task"
                                    (org-supertask-test-text "a.org")))
            (should (equal (org-supertask--with-item old (org-supertask--get-notes)) "")))
        (org-supertask--free-db db))))
  ;; An entry at the end of a buffer without a final newline; without
  ;; notes to follow, notes start after a blank line.
  (with-temp-buffer
    (org-mode)
    (insert "* TODO Last\nSCHEDULED: <2026-12-09 Wed>")
    (goto-char (point-min))
    (org-supertask--set-notes "Body")
    (should (equal (buffer-string) "* TODO Last\nSCHEDULED: <2026-12-09 Wed>\n\nBody\n"))
    (org-supertask--set-notes "Other")
    (should (equal (buffer-string) "* TODO Last\nSCHEDULED: <2026-12-09 Wed>\n\nOther\n")))
  ;; A blank line before the next heading is kept.
  (with-temp-buffer
    (org-mode)
    (insert "* TODO A\nOld\n\n* TODO B\n")
    (goto-char (point-min))
    (org-supertask--set-notes "New")
    (should (equal (buffer-string) "* TODO A\nNew\n\n* TODO B\n")))
  ;; The layout of my_tasks.org: a blank line after the dates, two
  ;; before the next entry.  Every blank line stays where it is.
  (with-temp-buffer
    (org-mode)
    (insert "* TODO A\nDEADLINE: <2026-12-18 Fri>\n\nOld text\n\n\n* TODO B\nSCHEDULED: <2026-12-09 Wed>\n\n\n* TODO C\n")
    (goto-char (point-min))
    (org-supertask--set-notes "New\ntext")
    (should (equal (buffer-string) "* TODO A\nDEADLINE: <2026-12-18 Fri>\n\nNew\ntext\n\n\n* TODO B\nSCHEDULED: <2026-12-09 Wed>\n\n\n* TODO C\n"))
    (re-search-forward "^\\* TODO B")
    (org-supertask--set-notes "Notes of B")
    (should (equal (buffer-string) "* TODO A\nDEADLINE: <2026-12-18 Fri>\n\nNew\ntext\n\n\n* TODO B\nSCHEDULED: <2026-12-09 Wed>\n\nNotes of B\n\n\n* TODO C\n"))
    (org-supertask--set-notes "")
    (should (equal (buffer-string) "* TODO A\nDEADLINE: <2026-12-18 Fri>\n\nNew\ntext\n\n\n* TODO B\nSCHEDULED: <2026-12-09 Wed>\n\n\n* TODO C\n"))))

(ert-deftest org-supertask-test-set-date ()
  (with-temp-buffer
    (let ((org-todo-keywords org-supertask-test-keywords))
      (org-mode)
      (insert "* TODO A\nBody\n")
      (goto-char (point-min))
      (org-supertask--set-date 'scheduled '(:date (2026 12 9) :start "14:30" :end "15:30" :repeat "+1w"))
      (org-supertask--set-date 'deadline '(:date (2026 12 11) :warn "-2d"))
      (should (string-match-p
               "\\`\\* TODO A\nDEADLINE: <2026-12-11 [^ ]+ -2d> SCHEDULED: <2026-12-09 [^ ]+ 14:30-15:30 \\+1w>\nBody\n\\'"
               (buffer-string)))
      (org-supertask--apply-repeat ".+1d")
      (should (string-match-p "DEADLINE: <2026-12-11 [^ ]+ -2d \\.\\+1d> SCHEDULED: <2026-12-09 [^ ]+ 14:30-15:30 \\.\\+1d>" (buffer-string)))
      (org-supertask--apply-repeat nil)
      (should-not (string-match-p "\\+1" (buffer-string)))
      (should (string-match-p "-2d>" (buffer-string)))
      (org-supertask--set-date 'scheduled nil)
      (org-supertask--set-date 'deadline nil)
      (should (equal (buffer-string) "* TODO A\nBody\n")))))

(ert-deftest org-supertask-test-create ()
  (org-supertask-test-with-files '(("a.org" . "* PROJ Website\n** TODO Existing\n"))
    ;; A task without project creates the Inbox heading.
    (org-supertask--create (list :title "Buy milk" :priority ?B :tags '("home")
                                 :effort "0:15" :description "Two bottles."))
    (should (string-match-p "\\* Inbox\n\\*\\* TODO \\[#B\\] Buy milk :home:\n:PROPERTIES:\n:Effort: +0:15\n:END:\n\nTwo bottles.\n"
                            (org-supertask-test-text "a.org")))
    ;; A meeting gets the default duration.
    (org-supertask--create (list :state "MEETING" :title "Sync"
                                 :scheduled '(:date (2026 12 9) :start "14:00")
                                 :location "Room 2" :attendees "Ana, Rui"))
    (let ((text (org-supertask-test-text "a.org")))
      (should (string-match-p "\\* Meetings\n\\*\\* MEETING Sync\nSCHEDULED: <2026-12-09 [^ ]+ 14:00-15:00>\n:PROPERTIES:\n:LOCATION: +Room 2\n:END:\n- Attendees: Ana, Rui\n" text)))
    ;; The deadline style writes the end as a DEADLINE.
    (let ((org-supertask-meeting-end-style 'deadline))
      (org-supertask--create (list :state "MEETING" :title "Review"
                                   :scheduled '(:date (2026 12 10) :start "09:00" :end "09:30"))))
    (should (string-match-p "\\*\\* MEETING Review\nDEADLINE: <2026-12-10 [^ ]+ 09:30> SCHEDULED: <2026-12-10 [^ ]+ 09:00>"
                            (org-supertask-test-text "a.org")))
    ;; A task in a new project creates the project after the last one.
    (org-supertask--create (list :title "Write docs" :target '(new . "Docs")))
    (should (string-match-p "\\*\\* TODO Existing\n\\* PROJ Docs\n\\*\\* TODO Write docs\n\\* Inbox\n"
                            (org-supertask-test-text "a.org")))
    ;; A sibling right after an entry.
    (let* ((db (org-supertask--scan))
           (existing (org-supertask-test-item db "Existing")))
      (org-supertask--create (list :title "Next one") (org-supertask-item-marker existing))
      (org-supertask--free-db db))
    (should (string-match-p "\\*\\* TODO Existing\n\\*\\* TODO Next one\n\\* PROJ Docs" (org-supertask-test-text "a.org")))
    ;; A repeat without a date schedules today.
    (org-supertask--create (list :title "Water plants" :repeat "+3d"))
    (should (string-match-p (concat "Water plants\nSCHEDULED: <" (org-supertask-test-ymd 0) " [^ ]+ \\+3d>")
                            (org-supertask-test-text "a.org")))))

(ert-deftest org-supertask-test-find-or-create-path ()
  (org-supertask-test-with-files '(("a.org" . "* Tasks 2026\n** Projects\n* Other\n** Inbox\n"))
    (let ((org-supertask-inbox-heading '("Tasks 2026" "Inbox")))
      (org-supertask--create (list :title "One"))
      (org-supertask--create (list :title "Two")))
    (should (equal (org-supertask-test-text "a.org")
                   "* Tasks 2026\n** Projects\n** Inbox\n*** TODO One\n*** TODO Two\n* Other\n** Inbox\n"))))


;;;; Dashboard commands

(ert-deftest org-supertask-test-dashboard-views ()
  (org-supertask-test-with-files `(("a.org" . ,org-supertask-test-sample))
    (with-current-buffer (org-supertask-test-dashboard)
      ;; Three panes: FILTERS, the list and DETAIL; 40 lines.
      (should (= (count-lines (point-min) (point-max)) 40))
      (should (cl-every (lambda (l) (= (string-width l) 140))
                        (split-string (buffer-string) "\n")))
      (let ((list (org-supertask-test-shown 'list))
            (side (org-supertask-test-shown 'side)))
        (should (string-match-p "^ INBOX  1  ─" list))
        (should (string-match-p "^ \\+Website  1/4  ─" list))
        (should (string-match-p "^ 3   TODO    (A) Fix login @backend due:2026-12-10 \\[1:30/1:00\\] ¶" list))
        (should (string-match-p "^ 4     BUG +Cookie not set" list))
        (should-not (string-match-p "Old task" list))
        (should-not (string-match-p "Kickoff" list))
        (should (string-match-p "^ PROJECTS" side))
        (should (string-match-p "^   \\+Website +3 *$" side))
        (should (string-match-p "^ TAGS" side))
        (should (string-match-p "^   @web +3 *$" side))
        (should (string-match-p "^ STATES" side))
        (should (string-match-p "^   DONE +2 *$" side)))
      ;; The first entry is selected and shown in the DETAIL pane.
      (should (equal (org-supertask-item-title (org-supertask--item-at-point)) "Buy coffee"))
      (should (string-match-p "^ state     TODO" (org-supertask-test-shown 'detail)))
      ;; Bars.
      (should (string-match-p "FILTERS .*\\[✓\\] a.org  •  6 entries.*view:projects  sort:auto.*DETAIL"
                              (substring-no-properties header-line-format)))
      (should (string-match-p "^  NORMAL   j/k · a add .* 5 open · "
                              (substring-no-properties mode-line-format)))
      ;; Every view renders.
      (dolist (view org-supertask--views)
        (org-supertask-set-view view)
        (should (= (count-lines (point-min) (point-max)) 40)))
      (org-supertask-set-view 'states)
      (should (string-match-p "^ FEATURE  1  ─" (org-supertask-test-shown 'list)))
      (org-supertask-set-view 'priority)
      (should (string-match-p "^ PRIORITY A · HIGH  1  ─" (org-supertask-test-shown 'list)))
      (org-supertask-set-view 'meetings)
      (should (string-match-p "Weekly sync \\+Meetings at:2026-12-09@10:00-11:00 rec:\\+1w" (org-supertask-test-shown 'list)))
      (should-not (string-match-p "Buy coffee" (org-supertask-test-shown 'list)))
      (org-supertask-set-view 'list)
      (should (string-match-p "Fix login \\+Website @backend" (org-supertask-test-shown 'list)))
      (org-supertask-set-view 'done)
      (should (string-match-p "^ DECEMBER 2026  1  ─" (org-supertask-test-shown 'list)))
      (should (string-match-p "Kickoff \\+Meetings closed:2026-12-01" (org-supertask-test-shown 'list)))
      (should (string-match-p "^  DONE " (substring-no-properties mode-line-format)))
      ;; Done entries.
      (org-supertask-set-view 'projects)
      (org-supertask-toggle-show-done)
      (should (string-match-p "Old task" (org-supertask-test-shown 'list)))
      (should (string-match-p "Kickoff" (org-supertask-test-shown 'list)))
      (org-supertask-toggle-show-done)
      ;; Navigation: entries, project headers and folded groups are stops.
      (org-supertask-first-line)
      (should (equal (org-supertask-item-title (org-supertask--item-at-point)) "Buy coffee"))
      (org-supertask-next-line)
      (should (equal (org-supertask-item-title (org-supertask--item-at-point)) "Weekly sync"))
      (org-supertask-next-line)
      (should (eq (org-supertask--line-kind) 'group))
      (should (equal (org-supertask-item-title (org-supertask--item-at-point)) "Website"))
      (org-supertask-next-line 2)
      (should (equal (org-supertask-item-title (org-supertask--item-at-point)) "Cookie not set"))
      (org-supertask-previous-line 3)
      (should (equal (org-supertask-item-title (org-supertask--item-at-point)) "Weekly sync"))
      (org-supertask-last-line)
      (should (equal (org-supertask-item-title (org-supertask--item-at-point)) "Dark mode"))
      (org-supertask-previous-group)
      (should (equal (org-supertask-item-title (org-supertask--item-at-point)) "Weekly sync"))
      (org-supertask-next-group)
      (should (equal (org-supertask-item-title (org-supertask--item-at-point)) "Website"))
      ;; The selected line is marked and the point stays on it.
      (should (string-match-p "▸" (buffer-substring-no-properties (pos-bol) (pos-eol))))
      ;; Folding.
      (org-supertask-test-goto "Fix login")
      (org-supertask-toggle-group)
      (should-not (string-match-p "Fix login" (org-supertask-test-shown 'list)))
      (should (string-match-p "\\+Website  1/4  folded" (org-supertask-test-shown 'list)))
      (should (eq (org-supertask--line-kind) 'group))
      (org-supertask-toggle-group)
      (should (string-match-p "Fix login" (org-supertask-test-shown 'list)))
      ;; Details.
      (org-supertask-test-goto "Fix login")
      (let ((detail (org-supertask-test-shown 'detail)))
        (should (string-match-p "^ priority  (A) HIGH" detail))
        (should (string-match-p "^ project   \\+Website" detail))
        (should (string-match-p "^ tags      @web @backend" detail))
        (should (string-match-p "^ due       <2026-12-10 [^ ]+>" detail))
        (should (string-match-p "^ effort    1:00" detail))
        (should (string-match-p "^ clocked   1:30" detail))
        (should (string-match-p "^ NOTES" detail))
        (should (string-match-p "^ Users are sent back to the login" detail))
        (should (string-match-p "^ ORG" detail))
        (should (string-match-p "^ \\*\\* TODO \\[#A\\] Fix login :backend:" detail))))))

(ert-deftest org-supertask-test-ui-display-commands ()
  "Theme, sort, panes, line numbers, density and the welcome screen."
  (org-supertask-test-with-files `(("a.org" . ,org-supertask-test-sample))
    (with-current-buffer (org-supertask-test-dashboard)
      (let ((bg-of (lambda () (let ((face (get-text-property (point-min) 'face)))
                                (plist-get (car (last (if (consp (car face)) face (list face))))
                                           :background)))))
        (should (equal (funcall bg-of) "#1f232b"))
        (org-supertask-cycle-theme)
        (should (eq (org-supertask--theme-name) 'nord))
        (should (equal (funcall bg-of) "#3b4252"))
        (should (equal (cadr (assq 'default face-remapping-alist))
                       '(:background "#2e3440" :foreground "#d8dee9"))))
      (org-supertask-cycle-sort)
      (should (eq org-supertask--sort 'priority))
      (should (string-match-p "sort:priority" (substring-no-properties header-line-format)))
      (org-supertask-toggle-sidebar)
      (should (= (plist-get org-supertask--geo :sw) 0))
      (should-not (string-match-p "PROJECTS" (buffer-string)))
      (org-supertask-toggle-detail)
      (should (= (plist-get org-supertask--geo :lw) 140))
      (should-not (string-match-p " NOTES" (buffer-string)))
      (org-supertask-toggle-line-numbers)
      (should (string-match-p "^ ▸ TODO" (buffer-string)))
      (org-supertask-toggle-density)
      (should (eq org-supertask--density 'comfortable))
      (should (cl-find 'blank org-supertask--rows :key #'org-supertask-row-kind))))
  ;; No entry at all: the welcome box.
  (org-supertask-test-with-files '(("a.org" . "* Inbox\n"))
    (with-current-buffer (org-supertask-test-dashboard)
      (should (string-match-p "┌ supertask ─" (buffer-string)))
      (should (string-match-p "no entries yet — let's get started" (buffer-string)))
      (should (string-match-p "a   add a task" (buffer-string))))))

(ert-deftest org-supertask-test-ui-overlays ()
  "The help screen, the command palette and the settings screen."
  (org-supertask-test-with-files `(("a.org" . ,org-supertask-test-sample))
    (with-current-buffer (org-supertask-test-dashboard)
      ;; Help: drawn over the panes, closed by ?.
      (let ((seen nil))
        (cl-letf (((symbol-function 'read-key)
                   (let ((keys (list ?j ??)))
                     (lambda (&rest _)
                       (push (buffer-string) seen)
                       (pop keys)))))
          (org-supertask-help))
        (should (string-match-p "┌ supertask · help ─" (car (last seen))))
        (should (string-match-p "NAVIGATION" (car (last seen))))
        (should (string-match-p "QUICK ADD FORMAT" (car (last seen))))
        (should-not org-supertask--overlay)
        (should-not (string-match-p "supertask · help" (buffer-string))))
      ;; Palette: type, then RET runs the best match.
      (should (equal (car (car (org-supertask--palette-matches "arch")))
                     "archive"))
      (should (equal (mapcar #'car (take 2 (org-supertask--palette-matches "shdon")))
                     '("show or hide done entries")))
      (should (equal (car (car (org-supertask--palette-matches "sched"))) "schedule"))
      (let ((shown nil))
        (cl-letf (((symbol-function 'read-key)
                   (let ((keys (append (string-to-list "next view") (list ?\r))))
                     (lambda (&rest _)
                       (setq shown (buffer-string))
                       (pop keys)))))
          (org-supertask-command-palette))
        (should (string-match-p "┌ supertask · command ─" shown))
        (should (string-match-p "> next view█" shown))
        (should (eq org-supertask--view 'agenda)))
      ;; ESC cancels.
      (cl-letf (((symbol-function 'read-key) (let ((keys (list ?x ?\e))) (lambda (&rest _) (pop keys)))))
        (org-supertask-command-palette))
      (should (eq org-supertask--view 'agenda))
      ;; Settings: change the theme and the line numbers.
      (cl-letf (((symbol-function 'read-key)
                 (let ((keys (list ?\r ?j ?j ?\r ?q))) (lambda (&rest _) (pop keys)))))
        (org-supertask-settings))
      (should (eq (org-supertask--theme-name) 'nord))
      (should-not org-supertask--line-numbers)
      (should-not org-supertask--overlay))))

(ert-deftest org-supertask-test-ui-no-line-highlight ()
  "Line highlights would cross the three panes: they are off in the dashboard."
  (require 'hl-line)
  (org-supertask-test-with-files '(("a.org" . "* Inbox\n** TODO One\n"))
    (let ((was (default-value 'global-hl-line-mode)))
      (unwind-protect
          (progn
            (global-hl-line-mode 1)
            (with-current-buffer (org-supertask-test-dashboard)
              (should-not hl-line-mode)
              (should-not global-hl-line-mode)
              (global-hl-line-highlight)
              (should-not (overlays-in (point-min) (point-max)))
              (should-not cursor-type))
            (should (default-value 'global-hl-line-mode)))
        (unless was (global-hl-line-mode -1))))))

(ert-deftest org-supertask-test-ui-sidebar-filter ()
  "Clicking a FILTERS entry filters by it; again removes the filter."
  (org-supertask-test-with-files `(("a.org" . ,org-supertask-test-sample))
    (with-current-buffer (org-supertask-test-dashboard)
      (org-supertask--filter-toggle-token "+Website")
      (should (equal org-supertask--filter "+Website"))
      (should-not (string-match-p "Buy coffee" (org-supertask-test-shown 'list)))
      (should (string-match-p "^ ▸ \\+Website" (org-supertask-test-shown 'side)))
      (org-supertask--filter-toggle-token "+Inbox")
      (should (equal org-supertask--filter "+Inbox"))
      (org-supertask--filter-toggle-token "BUG")
      (should (equal org-supertask--filter "+Inbox BUG"))
      (org-supertask--filter-toggle-token "FEATURE")
      (should (equal org-supertask--filter "+Inbox FEATURE"))
      (org-supertask--filter-toggle-token "FEATURE")
      (org-supertask--filter-toggle-token "+Inbox")
      (should-not org-supertask--filter))))

(ert-deftest org-supertask-test-filter ()
  (org-supertask-test-with-files `(("a.org" . ,org-supertask-test-sample))
    (let ((db (org-supertask--scan)))
      (unwind-protect
          (cl-flet ((titles (filter)
                      (mapcar #'org-supertask-item-title
                              (cl-remove-if-not (org-supertask--filter-predicate filter db)
                                                (org-supertask-db-items db)))))
            (should (equal (titles "+web") '("Fix login" "Cookie not set" "Dark mode" "Old task")))
            (should (equal (titles "@back") '("Fix login" "Cookie not set")))
            (should (equal (titles "(A)") '("Fix login")))
            (should (equal (titles "pri:a") '("Fix login")))
            (should (equal (titles "BUG") '("Cookie not set")))
            (should (equal (titles "is:feature") '("Dark mode")))
            (should (equal (titles "is:meeting") '("Weekly sync" "Kickoff")))
            (should (equal (titles "is:project") '("Website")))
            (should (equal (titles "coffee") '("Buy coffee")))
            (should (equal (titles "+web -login -cookie is:open") '("Dark mode")))
            (should (equal (titles "is:repeat") '("Weekly sync")))
            (should (equal (titles "is:desc") '("Fix login")))
            (should (equal (titles "due:2026-12-10") '("Fix login")))
            (should (equal (titles "due:none is:task is:open") '("Buy coffee" "Cookie not set" "Dark mode")))
            (should (org-supertask--filter-wants-done "is:done" db))
            (should (org-supertask--filter-wants-done "FIXED" db))
            (should-not (org-supertask--filter-wants-done "+web" db)))
        (org-supertask--free-db db)))
    (with-current-buffer (org-supertask-test-dashboard)
      (setq org-supertask--filter "+web")
      (org-supertask--render)
      (should-not (string-match-p "Buy coffee" (org-supertask-test-shown 'list)))
      (should (string-match-p "Dark mode" (org-supertask-test-shown 'list)))
      (should (string-match-p "filter:\\+web" (substring-no-properties header-line-format)))
      ;; The live filter updates the list while typing.
      (let ((seen nil))
        (cl-letf (((symbol-function 'read-from-minibuffer)
                   (lambda (&rest _)
                     (with-current-buffer org-supertask-buffer-name
                       (push (org-supertask--mode-name) seen))
                     "coffee")))
          (org-supertask-filter))
        (should (equal seen '("FILTER"))))
      (should (equal org-supertask--filter "coffee"))
      (should (string-match-p "Buy coffee" (org-supertask-test-shown 'list)))
      (should-not (string-match-p "Dark mode" (org-supertask-test-shown 'list)))
      (should (equal (org-supertask--mode-name) "NORMAL"))
      (org-supertask-filter-clear)
      (should (string-match-p "Buy coffee" (org-supertask-test-shown 'list))))))

(ert-deftest org-supertask-test-toggle-done ()
  (org-supertask-test-with-files `(("a.org" . ,org-supertask-test-sample))
    (with-current-buffer (org-supertask-test-dashboard)
      (org-supertask-test-goto "Buy coffee")
      (org-supertask-toggle-done)
      (should (string-match-p "\\*\\* DONE Buy coffee\nCLOSED: \\[" (org-supertask-test-disk "a.org")))
      (org-supertask-test-goto "Cookie not set")
      (org-supertask-toggle-done)
      (should (string-match-p "\\*\\*\\* FIXED Cookie not set" (org-supertask-test-text "a.org")))
      (org-supertask-toggle-show-done)
      (org-supertask-test-goto "Cookie not set")
      (org-supertask-toggle-done)
      (should (string-match-p "\\*\\*\\* BUG Cookie not set\n\\*\\*" (org-supertask-test-text "a.org")))
      ;; A repeating meeting stays a meeting and moves to its next date.
      (org-supertask-test-goto "Weekly sync")
      (org-supertask-toggle-done)
      (let ((text (org-supertask-test-text "a.org")))
        (should (string-match-p "\\*\\* MEETING Weekly sync\n" text))
        (should-not (string-match-p "SCHEDULED: <2026-12-09 Wed 10:00-11:00 \\+1w>" text))
        (should (string-match-p "SCHEDULED: <2026-12-16 [^ ]+ 10:00-11:00 \\+1w>" text)))
      ;; Cancel.
      (org-supertask-test-goto "Dark mode")
      (org-supertask-cancel)
      (should (string-match-p "\\*\\* CANCELED Dark mode" (org-supertask-test-text "a.org"))))))

(ert-deftest org-supertask-test-priority-and-state ()
  (org-supertask-test-with-files `(("a.org" . ,org-supertask-test-sample))
    (with-current-buffer (org-supertask-test-dashboard)
      (org-supertask-test-goto "Buy coffee")
      (org-supertask-priority-up)
      (should (string-match-p "TODO \\[#C\\] Buy coffee" (org-supertask-test-text "a.org")))
      (org-supertask-priority-up)
      (org-supertask-priority-up)
      (org-supertask-priority-up)
      (should (string-match-p "TODO \\[#A\\] Buy coffee" (org-supertask-test-text "a.org")))
      (org-supertask-priority-down)
      (should (string-match-p "TODO \\[#B\\] Buy coffee" (org-supertask-test-text "a.org")))
      (cl-letf (((symbol-function 'read-char-choice) (lambda (&rest _) ?\s)))
        (org-supertask-set-priority))
      (should (string-match-p "\\*\\* TODO Buy coffee" (org-supertask-test-text "a.org")))
      (cl-letf (((symbol-function 'read-char-choice) (lambda (&rest _) ?c)))
        (org-supertask-set-priority))
      (should (string-match-p "TODO \\[#C\\] Buy coffee" (org-supertask-test-text "a.org")))
      (org-supertask-remove-priority)
      (should (string-match-p "\\*\\* TODO Buy coffee" (org-supertask-test-text "a.org")))
      ;; State, through the fast selection.
      (cl-letf (((symbol-function 'org-fast-todo-selection) (lambda (&rest _) "IDEA")))
        (org-supertask-set-state))
      (should (string-match-p "\\*\\* IDEA Buy coffee" (org-supertask-test-text "a.org"))))))

(ert-deftest org-supertask-test-region ()
  (org-supertask-test-with-files `(("a.org" . ,org-supertask-test-sample))
    (with-current-buffer (org-supertask-test-dashboard)
      (org-supertask-test-select "Fix login" "Dark mode")
      (should (string-match-p "^  VISUAL   3 lines" (substring-no-properties mode-line-format)))
      (should org-supertask-select-mode)
      (org-supertask-toggle-done)
      (should-not org-supertask-select-mode)
      (should-not org-supertask--anchor)
      (let ((text (org-supertask-test-text "a.org")))
        (should (string-match-p "\\*\\* DONE \\[#A\\] Fix login" text))
        (should (string-match-p "\\*\\*\\* FIXED Cookie not set" text))
        (should (string-match-p "\\*\\* DONE Dark mode" text))
        (should (string-match-p "\\*\\* TODO Buy coffee" text))))))

(ert-deftest org-supertask-test-rename-tags-effort ()
  (org-supertask-test-with-files `(("a.org" . ,org-supertask-test-sample))
    (with-current-buffer (org-supertask-test-dashboard)
      (org-supertask-test-goto "Buy coffee")
      (org-supertask-test-answers '("Buy good coffee")
        (org-supertask-rename))
      (should (string-match-p "\\*\\* TODO Buy good coffee\n" (org-supertask-test-text "a.org")))
      (cl-letf (((symbol-function 'completing-read-multiple) (lambda (&rest _) '("home" "errand"))))
        (org-supertask-test-goto "Buy good coffee")
        (org-supertask-set-tags))
      (should (string-match-p "Buy good coffee :home:errand:" (org-supertask-test-text "a.org")))
      (org-supertask-test-goto "Buy good coffee")
      (org-supertask-test-answers '("45m")
        (org-supertask-set-effort))
      (should (string-match-p ":Effort: +0:45" (org-supertask-test-text "a.org")))
      (org-supertask-test-goto "Buy good coffee")
      (org-supertask-test-answers '("https://meet.example/x")
        (org-supertask-set-location))
      (should (string-match-p ":LOCATION: +https://meet.example/x" (org-supertask-test-text "a.org"))))))

(ert-deftest org-supertask-test-dates-commands ()
  (org-supertask-test-with-files `(("a.org" . ,org-supertask-test-sample))
    (with-current-buffer (org-supertask-test-dashboard)
      ;; Org's prompt is used for a single entry.
      (org-supertask-test-goto "Buy coffee")
      (cl-letf (((symbol-function 'org-read-date)
                 (lambda (&rest _)
                   (when (boundp 'org-time-was-given) (setq org-time-was-given t))
                   (encode-time (list 0 30 9 24 12 2026 nil -1 nil)))))
        (org-supertask-schedule))
      (should (string-match-p "Buy coffee\nSCHEDULED: <2026-12-24 [^ ]+ 09:30>" (org-supertask-test-text "a.org")))
      (org-supertask-test-goto "Buy coffee")
      (org-supertask-shift-later 2)
      (should (string-match-p "SCHEDULED: <2026-12-26 [^ ]+ 09:30>" (org-supertask-test-text "a.org")))
      (org-supertask-test-goto "Buy coffee")
      (org-supertask-shift-earlier)
      (should (string-match-p "SCHEDULED: <2026-12-25 [^ ]+ 09:30>" (org-supertask-test-text "a.org")))
      (org-supertask-test-goto "Buy coffee")
      (org-supertask-test-answers '("+1w")
        (org-supertask-set-repeat))
      (should (string-match-p "SCHEDULED: <2026-12-25 [^ ]+ 09:30 \\+1w>" (org-supertask-test-text "a.org")))
      (org-supertask-test-goto "Buy coffee")
      (org-supertask-remove-schedule)
      (should (string-match-p "\\*\\* TODO Buy coffee\n\\* Meetings" (org-supertask-test-text "a.org")))
      ;; Several entries share one date.
      (org-supertask-test-select "Dark mode" "Fix login")
      (cl-letf (((symbol-function 'org-supertask--read-date)
                 (lambda (&rest _) '(:date (2026 12 31) :start "17:00"))))
        (org-supertask-deadline))
      (let ((text (org-supertask-test-text "a.org")))
        (should (string-match-p "Fix login :backend:\nDEADLINE: <2026-12-31 [^ ]+ 17:00>" text))
        (should (string-match-p "Dark mode\nDEADLINE: <2026-12-31 [^ ]+ 17:00>" text))))))

(ert-deftest org-supertask-test-delete-and-undo ()
  (org-supertask-test-with-files `(("a.org" . ,org-supertask-test-sample))
    (with-current-buffer (org-supertask-test-dashboard)
      (let ((original (org-supertask-test-text "a.org")))
        (org-supertask-test-goto "Dark mode")
        (org-supertask-test-answers nil (org-supertask-delete))
        (should-not (string-match-p "Dark mode" (org-supertask-test-text "a.org")))
        (should-not (string-match-p "Dark mode" (org-supertask-test-disk "a.org")))
        (org-supertask-test-goto "Buy coffee")
        (org-supertask-priority-up)
        (org-supertask-undo)
        (should-not (string-match-p "\\[#C\\] Buy coffee" (org-supertask-test-text "a.org")))
        (org-supertask-undo)
        (should (equal (org-supertask-test-text "a.org") original))
        (should (equal (org-supertask-test-disk "a.org") original))
        (should (string-match-p "Dark mode" (org-supertask-test-shown 'list)))
        (should-error (org-supertask-undo) :type 'user-error)
        ;; Undo refuses after an outside change.
        (org-supertask-test-goto "Buy coffee")
        (org-supertask-priority-up)
        (with-current-buffer (org-supertask--file-buffer (car org-supertask-files))
          (goto-char (point-max))
          (insert "* Outside\n"))
        (should-error (org-supertask-undo) :type 'user-error)))))

(ert-deftest org-supertask-test-move ()
  (org-supertask-test-with-files `(("a.org" . ,org-supertask-test-sample)
                                   ("b.org" . "* PROJ Other\n** TODO Elsewhere\n"))
    (with-current-buffer (org-supertask-test-dashboard)
      (org-supertask-test-goto "Buy coffee")
      (org-supertask-test-answers (list (lambda (coll) (cl-find-if (lambda (c) (string-prefix-p "+Website" c)) coll)))
        (org-supertask-move))
      (should (string-match-p "\\*\\* DONE Old task\n\\*\\* TODO Buy coffee\n\\* Notes" (org-supertask-test-text "a.org")))
      (should (equal (org-supertask-item-title (org-supertask--item-at-point)) "Buy coffee"))
      ;; To another file.
      (org-supertask-test-goto "Dark mode")
      (org-supertask-test-answers (list (lambda (coll) (cl-find-if (lambda (c) (string-prefix-p "+Other" c)) coll)))
        (org-supertask-move))
      (should-not (string-match-p "Dark mode" (org-supertask-test-text "a.org")))
      (should (equal (org-supertask-test-disk "b.org") "* PROJ Other\n** TODO Elsewhere\n** FEATURE Dark mode\n"))
      ;; Reorder.
      (org-supertask-test-goto "Dark mode")
      (org-supertask-move-up)
      (should (equal (org-supertask-test-text "b.org") "* PROJ Other\n** FEATURE Dark mode\n** TODO Elsewhere\n")))))

(ert-deftest org-supertask-test-delete-project ()
  (org-supertask-test-with-files '(("a.org" . "* Inbox\n* PROJ Old\nNotes.\n** TODO One\n** TODO Two\n* PROJ Empty\n"))
    (with-current-buffer (org-supertask-test-dashboard)
      (org-supertask-test-goto "Old")
      (cl-letf (((symbol-function 'read-multiple-choice) (lambda (&rest _) '(?m "move entries"))))
        (org-supertask-test-answers (list (lambda (coll) (cl-find-if (lambda (c) (string-prefix-p "Inbox" c)) coll)))
          (org-supertask-delete)))
      (should (equal (org-supertask-test-text "a.org") "* Inbox\n** TODO One\n** TODO Two\n* PROJ Empty\n"))
      (org-supertask-test-goto "Empty")
      (org-supertask-test-answers nil (org-supertask-delete))
      (should (equal (org-supertask-test-text "a.org") "* Inbox\n** TODO One\n** TODO Two\n")))))

(ert-deftest org-supertask-test-quick-add ()
  (org-supertask-test-with-files `(("a.org" . ,org-supertask-test-sample))
    (with-current-buffer (org-supertask-test-dashboard)
      ;; In a project group, the entry goes to the project.
      (org-supertask-test-goto "Dark mode")
      (org-supertask-test-answers '("(B) Write tests @qa due:2026-12-20 -- Cover the login.")
        (org-supertask-quick-add))
      (let ((text (org-supertask-test-text "a.org")))
        (should (string-match-p "\\*\\* DONE Old task\n\\*\\* TODO \\[#B\\] Write tests :qa:\nDEADLINE: <2026-12-20 [^ ]+>\nCover the login.\n\\* Notes" text)))
      (should (equal (org-supertask-item-title (org-supertask--item-at-point)) "Write tests"))
      ;; +project wins over the group at point.
      (org-supertask-test-goto "Buy coffee")
      (org-supertask-test-answers '("MEETING Standup +Website sched:2026-12-11@09:00")
        (org-supertask-quick-add))
      (should (string-match-p "\\*\\* MEETING Standup\nSCHEDULED: <2026-12-11 [^ ]+ 09:00-10:00>\n\\* Notes"
                              (org-supertask-test-text "a.org")))
      ;; A new project.
      (org-supertask-test-answers '("Plan trip +Holidays")
        (org-supertask-quick-add))
      (should (string-match-p "\\*\\* MEETING Standup\n.*\n\\* PROJ Holidays\n\\*\\* TODO Plan trip\n\\* Notes"
                              (org-supertask-test-text "a.org")))
      ;; Add below an entry.
      (org-supertask-test-goto "Buy coffee")
      (org-supertask-test-answers '("Buy tea")
        (org-supertask-add-below))
      (should (string-match-p "\\*\\* TODO Buy coffee\n\\*\\* TODO Buy tea\n\\* Meetings" (org-supertask-test-text "a.org")))
      ;; In the meetings view, a quick add creates a meeting.
      (org-supertask-set-view 'meetings)
      (org-supertask-test-goto "Weekly sync")
      (org-supertask-test-answers '("One on one")
        (org-supertask-quick-add))
      (should (string-match-p "\\* Meetings\n\\(?:.*\n\\)*\\*\\* MEETING One on one\n\\* PROJ Website"
                              (org-supertask-test-text "a.org"))))))

(ert-deftest org-supertask-test-form-create ()
  (org-supertask-test-with-files `(("a.org" . ,org-supertask-test-sample))
    (with-current-buffer (org-supertask-test-dashboard)
      (org-supertask-test-goto "Dark mode")
      (let ((form-buf (org-supertask-test-answers '("Ship it")
                        (save-window-excursion (org-supertask-new-task)))))
        (should (buffer-live-p form-buf))
        (with-current-buffer form-buf
          (should (string-match-p "Title +Ship it" (buffer-string)))
          (should (string-match-p "Project +\\+Website" (buffer-string)))
          (should-not (string-match-p "Location" (buffer-string)))
          (org-supertask--form-set 'priority ?A)
          (org-supertask--form-set 'scheduled '(:date (2026 12 15) :start "10:00"))
          (org-supertask--form-set 'repeat "+1m")
          (org-supertask--form-set 'description "Release notes.")
          (org-supertask--form-set 'state "FEATURE")
          (org-supertask--form-save-1 org-supertask--form)))
      (should (string-match-p "\\*\\* FEATURE \\[#A\\] Ship it\nSCHEDULED: <2026-12-15 [^ ]+ 10:00 \\+1m>\nRelease notes.\n\\* Notes"
                              (org-supertask-test-text "a.org")))
      ;; A meeting asks for its date when the title has none.
      (let ((form-buf (cl-letf (((symbol-function 'org-supertask--read-date)
                                 (lambda (&rest _) '(:date (2026 12 18) :start "15:00"))))
                        (org-supertask-test-answers '("Retro")
                          (save-window-excursion (org-supertask-new-meeting))))))
        (with-current-buffer form-buf
          (should (string-match-p "Location" (buffer-string)))
          (org-supertask--form-set 'attendees "Team")
          (org-supertask--form-save-1 org-supertask--form)))
      (should (string-match-p "\\*\\* MEETING Retro\nSCHEDULED: <2026-12-18 [^ ]+ 15:00-16:00>\n- Attendees: Team\n"
                              (org-supertask-test-text "a.org")))
      ;; A project created from a project line goes next to it.
      (org-supertask-test-goto "Fix login")
      (let ((form-buf (org-supertask-test-answers '("Mobile app")
                        (save-window-excursion (org-supertask-new-project)))))
        (with-current-buffer form-buf
          (should (string-match-p "Parent" (buffer-string)))
          (org-supertask--form-save-1 org-supertask--form)))
      ;; After the last project of the file, before the other sections.
      (should (string-match-p "\\*\\* MEETING Retro\n.*\n.*\n\\* PROJ Mobile app\n\\* Notes\n"
                              (org-supertask-test-text "a.org"))))))

(ert-deftest org-supertask-test-form-edit ()
  (org-supertask-test-with-files `(("a.org" . ,org-supertask-test-sample)
                                   ("b.org" . "* PROJ Other\n"))
    (with-current-buffer (org-supertask-test-dashboard)
      (org-supertask-test-goto "Fix login")
      (let ((form-buf (save-window-excursion (org-supertask-edit))))
        (with-current-buffer form-buf
          (let ((values (plist-get org-supertask--form :values)))
            (should (equal (plist-get values :title) "Fix login"))
            (should (equal (plist-get values :description)
                           "Users are sent back to the login page.\nHappens on Safari."))
            (should (equal (plist-get values :effort) "1:00")))
          (org-supertask--form-set 'title "Fix the login")
          (org-supertask--form-set 'priority ?B)
          (org-supertask--form-set 'deadline nil)
          (org-supertask--form-set 'scheduled '(:date (2026 12 14)))
          (org-supertask--form-set 'description "Only on Safari.")
          (org-supertask--form-set 'effort "2:00")
          (org-supertask--form-set 'state "INPROGRESS")
          (org-supertask--form-set 'target
                                   (cl-find "Other" (org-supertask-db-boxes (plist-get org-supertask--form :db))
                                            :key #'org-supertask-box-title :test #'equal))
          (org-supertask--form-save-1 org-supertask--form)))
      (let ((a (org-supertask-test-text "a.org"))
            (b (org-supertask-test-text "b.org")))
        (should-not (string-match-p "login" a))
        ;; Without layout in b.org, the default: a blank line after the
        ;; parent heading, as for a new entry.
        (should (string-match-p "\\`\\* PROJ Other\n\n\\*\\* INPROGRESS \\[#B\\] Fix the login :backend:\nSCHEDULED: <2026-12-14 [^ ]+>\n:PROPERTIES:\n:Effort: +2:00\n:END:\n:LOGBOOK:\nCLOCK: .*\n:END:\nOnly on Safari.\n\\*\\*\\* BUG Cookie not set\n\\'" b))))))

(ert-deftest org-supertask-test-edit-description-command ()
  (org-supertask-test-with-files `(("a.org" . ,org-supertask-test-sample))
    (with-current-buffer (org-supertask-test-dashboard)
      (org-supertask-test-goto "Dark mode")
      (let ((editor (save-window-excursion (org-supertask-edit-description))))
        (with-current-buffer editor
          (should org-supertask-edit-mode)
          (insert "Use the system theme.\nAlso the editor.")
          (org-supertask-edit-commit))
        (should-not (buffer-live-p editor)))
      (should (string-match-p "\\*\\* FEATURE Dark mode\nUse the system theme.\nAlso the editor.\n\\*\\* DONE"
                              (org-supertask-test-disk "a.org")))
      (should (string-match-p "Dark mode ¶" (org-supertask-test-shown 'list)))
      (should (string-match-p "^ Use the system theme." (org-supertask-test-shown 'detail)))
      (org-supertask-undo)
      (should (string-match-p "\\*\\* FEATURE Dark mode\n\\*\\* DONE" (org-supertask-test-text "a.org"))))))

(ert-deftest org-supertask-test-edit-raw ()
  (org-supertask-test-with-files `(("a.org" . ,org-supertask-test-sample))
    (with-current-buffer (org-supertask-test-dashboard)
      (org-supertask-test-goto "Dark mode")
      (save-window-excursion (org-supertask-edit-raw))
      (let ((editor (cl-find-if (lambda (b) (string-prefix-p "*org-supertask: edit" (buffer-name b)))
                                (buffer-list))))
        (with-current-buffer editor
          (should (equal (buffer-string) "** FEATURE Dark mode"))
          (goto-char (point-max))
          (insert "\nRaw text.")
          (org-supertask-edit-commit)))
      (should (string-match-p "Dark mode\nRaw text.\n" (org-supertask-test-disk "a.org")))
      ;; Cancel restores the entry.
      (org-supertask-test-goto "Dark mode")
      (save-window-excursion (org-supertask-edit-raw))
      (let ((editor (cl-find-if (lambda (b) (string-prefix-p "*org-supertask: edit" (buffer-name b)))
                                (buffer-list))))
        (with-current-buffer editor
          (goto-char (point-max))
          (insert "\nDiscarded.")
          (cl-letf (((symbol-function 'y-or-n-p) (lambda (&rest _) t)))
            (org-supertask-edit-abort))))
      (should-not (string-match-p "Discarded" (org-supertask-test-text "a.org")))
      (should (string-match-p "Dark mode\nRaw text.\n" (org-supertask-test-text "a.org"))))))

(ert-deftest org-supertask-test-clock ()
  (org-supertask-test-with-files `(("a.org" . ,org-supertask-test-sample))
    (with-current-buffer (org-supertask-test-dashboard)
      (org-supertask-test-goto "Dark mode")
      (let ((org-supertask-clock-in-state "INPROGRESS")
            (org-supertask-clock-in-from-states '("FEATURE")))
        (org-supertask-clock-in))
      (should (org-clocking-p))
      (should (string-match-p "\\*\\* INPROGRESS Dark mode\n:LOGBOOK:\nCLOCK: \\[[^]]+\\]\n:END:"
                              (org-supertask-test-text "a.org")))
      (should (string-match-p "▸ INPROGRESS +Dark mode \\[0:00\\]" (org-supertask-test-shown 'list)))
      (org-supertask-test-goto "Buy coffee")
      (should (string-match-p "● INPROGRESS +Dark mode" (org-supertask-test-shown 'list)))
      (org-supertask-test-goto "Dark mode")
      (should (string-match-p "● running" (org-supertask-test-shown 'detail)))
      (should (string-match-p "● Dark mode" (substring-no-properties mode-line-format)))
      (org-supertask-clock-out)
      (should-not (org-clocking-p))
      (should (string-match-p "CLOCK: \\[[^]]+\\]--\\[[^]]+\\] =>  0:00" (org-supertask-test-text "a.org")))
      ;; Time worked earlier.
      (org-supertask-test-goto "Buy coffee")
      (cl-letf (((symbol-function 'org-supertask--read-date)
                 (lambda (&rest _) '(:date (2026 12 7) :start "09:00"))))
        (org-supertask-test-answers '("1h30")
          (org-supertask-clock-log)))
      (should (string-match-p "Buy coffee\n:LOGBOOK:\nCLOCK: \\[2026-12-07 [^ ]+ 09:00\\]--\\[2026-12-07 [^ ]+ 10:30\\] =>  1:30\n:END:"
                              (org-supertask-test-text "a.org")))
      (should (string-match-p "Buy coffee.*\\[1:30\\]" (org-supertask-test-shown 'list)))
      ;; The clock report builds.
      (save-window-excursion (org-supertask-clock-report))
      (with-current-buffer "*org-supertask: clock report*"
        (should (string-match-p "Buy coffee" (buffer-string)))))))

(ert-deftest org-supertask-test-archive ()
  (org-supertask-test-with-files `(("a.org" . ,org-supertask-test-sample))
    (with-current-buffer (org-supertask-test-dashboard)
      (org-supertask-toggle-show-done)
      (org-supertask-test-goto "Old task")
      (org-supertask-archive)
      (should-not (string-match-p "Old task" (org-supertask-test-text "a.org")))
      (should (string-match-p "Old task" (with-temp-buffer
                                           (insert-file-contents (concat (car org-supertask-files) "_archive"))
                                           (buffer-string))))
      (org-supertask-test-answers nil (org-supertask-archive-done))
      (should-not (string-match-p "Kickoff" (org-supertask-test-text "a.org"))))))

(ert-deftest org-supertask-test-new-file-template ()
  "A new supertask.org is laid out as the example files."
  (dolist (globals (list '((sequence "TODO" "DONE")) (org-supertask--keyword-spec)))
    (let* ((dir (file-name-as-directory (make-temp-file "org-supertask-new" t)))
           (file (expand-file-name "supertask.org" dir))
           (org-directory dir)
           (org-todo-keywords globals)
           (org-default (not (equal globals (org-supertask--keyword-spec))))
           (org-supertask-files nil)
           (org-supertask-default-file nil)
           (org-supertask-meetings-file nil)
           (org-supertask--undo-stack nil)
           (org-supertask--test-size '(140 . 40))
           (org-supertask-meeting-end-style 'deadline)
           (year (format-time-string "%Y"))
           (head (if org-default
                     (concat "#+TODO: " (mapconcat #'identity org-supertask-todo-keywords " ") "\n\n")
                   "")))
      (unwind-protect
          (with-current-buffer (org-supertask-test-dashboard)
            (should (equal (with-temp-buffer (insert-file-contents file) (buffer-string))
                           (concat head
                                   "* Tasks " year "\n\n"
                                   "#+BEGIN: clocktable :scope subtree :maxlevel 4\n#+END:\n\n"
                                   "** Project List\n\n"
                                   "** Inbox\n\n"
                                   "* Meetings " year "\n\n"
                                   "** MEETINGS\n")))
            (should (string-match-p "┌ supertask ─" (buffer-string)))
            (should (string-match-p "files: supertask.org" (buffer-string)))
            ;; In the meetings section, a line is a meeting.
            (org-supertask-test-goto "MEETINGS")
            (org-supertask-quick-add "Demo sched:2026-12-09@16:00 with:Ana -- Agenda")
            ;; A project goes after the project list, which links to it.
            (org-supertask-quick-add "PROJ Website")
            (org-supertask-test-goto "Inbox")
            (org-supertask-quick-add "Buy milk")
            (should (string-match-p
                     (concat "\\`" (regexp-quote head)
                             "\\* Tasks " year "\n\n"
                             "#\\+BEGIN: clocktable :scope subtree :maxlevel 4\n#\\+END:\n\n"
                             "\\*\\* Project List\n\n\\+ \\[\\[Website\\]\\]\n\n"
                             "\\*\\* PROJ Website\n\n"
                             "\\*\\* Inbox\n\n\\*\\*\\* TODO Buy milk\n\n"
                             "\\* Meetings " year "\n\n"
                             "\\*\\* MEETINGS\n\n"
                             "\\*\\*\\* MEETING Demo\n"
                             "DEADLINE: <2026-12-09 [^ >]+ 17:00> SCHEDULED: <2026-12-09 [^ >]+ 16:00>\n"
                             "- Attendees: Ana\n\n"
                             "\\*\\*\\*\\* Notes\n\nAgenda\n\\'")
                     (with-current-buffer (find-buffer-visiting file) (buffer-string)))))
        (dolist (buf (buffer-list))
          (when (or (string-prefix-p "*org-supertask" (buffer-name buf))
                    (and (buffer-file-name buf) (string-prefix-p dir (buffer-file-name buf))))
            (with-current-buffer buf (set-buffer-modified-p nil))
            (kill-buffer buf)))
        (delete-directory dir t)))))

(ert-deftest org-supertask-test-todotxt ()
  (org-supertask-test-with-files `(("a.org" . ,org-supertask-test-sample))
    (let ((db (org-supertask--scan)))
      (unwind-protect
          (progn
            (should (equal (org-supertask--todotxt-line (org-supertask-test-item db "Fix login"))
                           "(A) Fix login +Website @web @backend due:2026-12-10"))
            (should (equal (org-supertask--todotxt-line (org-supertask-test-item db "Kickoff"))
                           "x 2026-12-01 Kickoff +Meetings"))
            (should (equal (org-supertask--todotxt-line (org-supertask-test-item db "Cookie not set"))
                           "Cookie not set +Website @web @backend state:BUG")))
        (org-supertask--free-db db)))
    (let ((out (expand-file-name "todo.txt" org-supertask-test-dir)))
      (org-supertask-export-todotxt out)
      (should (string-match-p "^Buy coffee \\+Inbox$"
                              (with-temp-buffer (insert-file-contents out) (buffer-string)))))))


;;;; Regressions (code review findings)

(defconst org-supertask-test-root
  (file-name-directory (directory-file-name (file-name-directory (or load-file-name buffer-file-name))))
  "Directory of the package.")

(defvar org-supertask-test-pwned nil
  "Set by the payload of the file name injection test.")

(defun org-supertask-test-editor ()
  "Return the buffer of the raw entry editor."
  (cl-find-if (lambda (b) (string-prefix-p "*org-supertask: edit" (buffer-name b))) (buffer-list)))

(ert-deftest org-supertask-test-r01-raw-cancel-after-widen ()
  "Cancelling E after widening restores the entry only."
  (org-supertask-test-with-files '(("a.org" . "* Inbox\n** TODO One\n** TODO Two\nBody two\n* PROJ Big\n** TODO Three\n"))
    (with-current-buffer (org-supertask-test-dashboard)
      (org-supertask-test-goto "Two")
      (save-window-excursion (org-supertask-edit-raw))
      (with-current-buffer (org-supertask-test-editor)
        (widen)
        (goto-char (point-max))
        (insert "x")
        (org-supertask-test-answers nil (org-supertask-edit-abort))))
    ;; The edit made outside the entry stays, the rest is intact.
    (should (equal (org-supertask-test-text "a.org")
                   "* Inbox\n** TODO One\n** TODO Two\nBody two\n* PROJ Big\n** TODO Three\nx"))
    ;; Narrowing to a child then cancelling an edit of it: no duplicate.
    (with-current-buffer (org-supertask-test-dashboard)
      (org-supertask-test-goto "Big")
      (save-window-excursion (org-supertask-edit-raw))
      (with-current-buffer (org-supertask-test-editor)
        (goto-char (point-min))
        (search-forward "Three")
        (org-narrow-to-subtree)
        (goto-char (point-max))
        (insert " changed")
        (org-supertask-test-answers nil (org-supertask-edit-abort))))
    (should (equal (with-temp-buffer (insert (org-supertask-test-text "a.org"))
                                     (how-many "TODO Three" (point-min) (point-max)))
                   1))
    (should-not (string-match-p "changed" (org-supertask-test-text "a.org")))))

(ert-deftest org-supertask-test-r02-clock-report-file-names ()
  "Crafted file names neither become managed files nor run code."
  (org-supertask-test-with-files '(("real.org" . "* TODO A\n"))
    (let ((dir org-supertask-test-dir))
      (with-temp-file (expand-file-name "\n#+END:.org" dir) (insert ""))
      (with-temp-file (expand-file-name "\n#+begin: clocktable :scope (lambda () (setq org-supertask-test-pwned t) nil)).org" dir)
        (insert ""))
      (let ((org-supertask-files (list dir))
            (org-supertask-test-pwned nil))
        (should (equal (org-supertask--expand-files) (list (expand-file-name "real.org" dir))))
        (save-window-excursion (org-supertask-clock-report))
        (should-not org-supertask-test-pwned)
        (with-current-buffer "*org-supertask: clock report*"
          (should (string-match-p "\\* All time\n" (buffer-string)))
          (should-not (string-match-p "#\\+BEGIN" (buffer-string))))))))

(ert-deftest org-supertask-test-r03-raw-editor-keeps-modified-flag ()
  "Opening and cancelling E keeps the unsaved state of the file."
  (org-supertask-test-with-files '(("a.org" . "* Inbox\n** TODO One\n"))
    (with-current-buffer (org-supertask-test-dashboard)
      (let ((base (org-supertask--file-buffer (car org-supertask-files))))
        (with-current-buffer base (goto-char (point-max)) (insert "Unsaved note\n"))
        (should (buffer-modified-p base))
        (org-supertask-test-goto "One")
        (save-window-excursion (org-supertask-edit-raw))
        (should (buffer-modified-p base))
        (with-current-buffer (org-supertask-test-editor) (org-supertask-edit-abort))
        (should (buffer-modified-p base))
        (should-not (string-match-p "Unsaved" (org-supertask-test-disk "a.org")))))))

(ert-deftest org-supertask-test-r04-raw-editor-undo-scope ()
  "Undoing an E edit leaves the changes made meanwhile alone."
  (org-supertask-test-with-files '(("a.org" . "* Inbox\n** TODO One\n** TODO Two\n"))
    (with-current-buffer (org-supertask-test-dashboard)
      (org-supertask-test-goto "One")
      (save-window-excursion (org-supertask-edit-raw))
      (let ((editor (org-supertask-test-editor)))
        (org-supertask-test-goto "Two")
        (org-supertask-toggle-done)
        (with-current-buffer editor
          (goto-char (point-max))
          (insert "\nnote")
          (org-supertask-edit-commit)))
      (should (string-match-p "TODO One\nnote" (org-supertask-test-text "a.org")))
      (org-supertask-undo)
      (let ((text (org-supertask-test-text "a.org")))
        (should-not (string-match-p "note" text))
        (should (string-match-p "\\*\\* DONE Two" text))))))

(ert-deftest org-supertask-test-r05-description-heading-lines ()
  "Lines starting with stars stay in the description."
  (org-supertask-test-with-files '(("a.org" . "* Tasks\n** PROJ A\n*** TODO first\n*** TODO second\n** PROJ B\n*** TODO b1\n"))
    (with-current-buffer (org-supertask-test-dashboard)
      (org-supertask-test-goto "first")
      (let ((editor (save-window-excursion (org-supertask-edit-description))))
        (with-current-buffer editor
          (insert "Notes:\n* item one\n** item two\n**bold** stays")
          (org-supertask-edit-commit))))
    (should (string-match-p "\\*\\*\\* TODO first\n\nNotes:\n \\* item one\n \\*\\* item two\n\\*\\*bold\\*\\* stays\n\\*\\*\\* TODO second"
                            (org-supertask-test-disk "a.org")))
    (let ((db (org-supertask--scan)))
      (unwind-protect
          (should (equal (org-supertask-box-title
                          (org-supertask-item-box (org-supertask-test-item db "second")))
                         "A"))
        (org-supertask--free-db db)))))

(ert-deftest org-supertask-test-r06-form-keeps-each-repeater ()
  "Editing one date keeps the other date and the habit range."
  (org-supertask-test-with-files '(("a.org" . "* Inbox\n** TODO Habit\nDEADLINE: <2026-12-31 Thu> SCHEDULED: <2026-12-09 Wed .+1d/3d>\n:PROPERTIES:\n:STYLE: habit\n:END:\n"))
    (with-current-buffer (org-supertask-test-dashboard)
      (org-supertask-test-goto "Habit")
      (with-current-buffer (save-window-excursion (org-supertask-edit))
        (should (equal (plist-get (plist-get (plist-get org-supertask--form :values) :scheduled) :repeat)
                       ".+1d/3d"))
        (org-supertask--form-set 'scheduled
                                 (org-supertask--with-repeat '(:date (2026 12 10)) ".+1d/3d"))
        (org-supertask--form-save-1 org-supertask--form)))
    (should (string-match-p "DEADLINE: <2026-12-31 Thu> SCHEDULED: <2026-12-10 [^ >]+ \\.\\+1d/3d>"
                            (org-supertask-test-text "a.org")))
    ;; Editing Repeat gives it to both dates.
    (with-current-buffer (org-supertask-test-dashboard)
      (org-supertask-test-goto "Habit")
      (with-current-buffer (save-window-excursion (org-supertask-edit))
        (org-supertask--form-set 'repeat "+1w")
        (org-supertask--form-save-1 org-supertask--form)))
    (should (string-match-p "DEADLINE: <2026-12-31 [^ >]+ \\+1w> SCHEDULED: <2026-12-10 [^ >]+ \\+1w>"
                            (org-supertask-test-text "a.org")))))

(ert-deftest org-supertask-test-r06b-new-date-takes-the-repeat ()
  "A date added in the form takes the Repeat of the entry."
  (org-supertask-test-with-files '(("a.org" . "* Inbox\n** TODO Weekly\nDEADLINE: <2026-12-11 Fri +1w>\n"))
    (with-current-buffer (org-supertask-test-dashboard)
      (org-supertask-test-goto "Weekly")
      (with-current-buffer (save-window-excursion (org-supertask-edit))
        (cl-letf (((symbol-function 'org-read-date)
                   (lambda (&rest _) (encode-time (list 0 0 0 9 12 2026 nil -1 nil)))))
          (org-supertask-form-scheduled))
        (org-supertask--form-save-1 org-supertask--form)))
    (let ((text (org-supertask-test-text "a.org")))
      (should (string-match-p "DEADLINE: <2026-12-11 Fri \\+1w>" text))
      (should (string-match-p "SCHEDULED: <2026-12-09 [^ >]+ \\+1w>" text)))))

(ert-deftest org-supertask-test-r07-bulk-ignores-project-headers ()
  "A selection crossing a project header acts on the entries only."
  (org-supertask-test-with-files '(("a.org" . "* Inbox\n** TODO One\n* PROJ Website\n** TODO Visible\n** DONE Hidden done\n** TODO Also inside\n"))
    (with-current-buffer (org-supertask-test-dashboard)
      (org-supertask-test-select "One" "Visible")
      (org-supertask-test-answers nil (org-supertask-delete))
      (should (equal (org-supertask-test-text "a.org")
                     "* Inbox\n* PROJ Website\n** DONE Hidden done\n** TODO Also inside\n"))
      ;; Project lines as entries (States view): bulk delete refuses.
      (org-supertask-set-view 'states)
      (org-supertask-first-line)
      (org-supertask-toggle-select)
      (org-supertask-last-line)
      (should-error (org-supertask-test-answers nil (org-supertask-delete)) :type 'user-error)
      (should (string-match-p "PROJ Website" (org-supertask-test-text "a.org"))))))

(ert-deftest org-supertask-test-r08-project-with-subprojects ()
  "Deleting a project that only holds sub-projects offers the choices."
  (org-supertask-test-with-files '(("a.org" . "* PROJ Parent\n** PROJ Child A\n*** TODO a1\n*** TODO a2\n** PROJ Child B\n*** TODO b1\n"))
    (with-current-buffer (org-supertask-test-dashboard)
      (org-supertask-test-goto "Parent")
      (let (prompt)
        (cl-letf (((symbol-function 'read-multiple-choice)
                   (lambda (p &rest _) (setq prompt p) '(?q "cancel")))
                  ((symbol-function 'y-or-n-p) (lambda (&rest _) (error "Plain y/n asked"))))
          (org-supertask-delete))
        (should (string-match-p "has 5 entries" prompt)))
      (should (string-match-p "PROJ Child B" (org-supertask-test-text "a.org"))))))

(ert-deftest org-supertask-test-r09-archive-undo ()
  "Undoing an archive removes the archived copy."
  (org-supertask-test-with-files '(("a.org" . "* Inbox\n** DONE Old\n** TODO Keep\n"))
    (with-current-buffer (org-supertask-test-dashboard)
      (org-supertask-toggle-show-done)
      (org-supertask-test-goto "Old")
      (org-supertask-archive)
      (let ((archive (concat (car org-supertask-files) "_archive")))
        (should (string-match-p "Old" (with-temp-buffer (insert-file-contents archive) (buffer-string))))
        (org-supertask-undo)
        (should (string-match-p "DONE Old" (org-supertask-test-text "a.org")))
        (should-not (string-match-p "Old" (with-temp-buffer (insert-file-contents archive)
                                                            (buffer-string))))))))

(ert-deftest org-supertask-test-r10-meeting-form-reschedule ()
  "Rescheduling a new meeting in the form moves its end too."
  (org-supertask-test-with-files '(("a.org" . "* Meetings\n"))
    (let ((org-supertask-meeting-end-style 'deadline))
      (with-current-buffer (org-supertask-test-dashboard)
        (let ((form (cl-letf (((symbol-function 'org-supertask--read-date)
                               (lambda (&rest _) '(:date (2026 12 9) :start "10:00"))))
                      (org-supertask-test-answers '("Sync")
                        (save-window-excursion (org-supertask-new-meeting))))))
          (with-current-buffer form
            (cl-letf (((symbol-function 'org-supertask--read-date)
                       (lambda (&rest _) '(:date (2026 12 18) :start "14:00" :end "15:30"))))
              (org-supertask-form-scheduled))
            (org-supertask--form-save-1 org-supertask--form))))
      (should (string-match-p "MEETING Sync\nDEADLINE: <2026-12-18 [^ >]+ 15:30> SCHEDULED: <2026-12-18 [^ >]+ 14:00>"
                              (org-supertask-test-text "a.org"))))))

(ert-deftest org-supertask-test-r11-move-to-new-project-once ()
  "Moving several entries to a new project creates it once."
  (org-supertask-test-with-files '(("a.org" . "* Inbox\n** TODO One\n** TODO Two\n"))
    (with-current-buffer (org-supertask-test-dashboard)
      (org-supertask-test-select "One" "Two")
      (org-supertask-test-answers '("Brand new") (org-supertask-move)))
    (should (equal (org-supertask-test-text "a.org")
                   "* Inbox\n* PROJ Brand new\n** TODO One\n** TODO Two\n"))))

(ert-deftest org-supertask-test-r12-reopen-previous-state ()
  "x then x gives the entry its previous state back."
  (org-supertask-test-with-files '(("a.org" . "* PROJ Website\n** DONE a\n* Inbox\n** FEATURE Dark mode\n** TODO Plain\n* Meetings\n** TODO Book room\n"))
    (with-current-buffer (org-supertask-test-dashboard)
      (dolist (title '("Website" "Dark mode" "Plain" "Book room"))
        (org-supertask-test-goto title)
        (org-supertask-toggle-done))
      (let ((text (org-supertask-test-text "a.org")))
        (should (string-match-p "DONE Website\nCLOSED: .*\n:PROPERTIES:\n:REOPEN_STATE: PROJ\n:END:" text))
        (should (string-match-p "DONE Dark mode\nCLOSED: .*\n:PROPERTIES:\n:REOPEN_STATE: FEATURE" text))
        (should (string-match-p "DONE Plain\nCLOSED: [^\n]*\n\\*" text))
        (should (string-match-p "DONE Book room\nCLOSED: .*\n:PROPERTIES:\n:REOPEN_STATE: TODO" text)))
      (org-supertask-toggle-show-done)
      (dolist (title '("Website" "Dark mode" "Plain" "Book room"))
        (org-supertask-test-goto title)
        (org-supertask-toggle-done))
      (let ((text (org-supertask-test-text "a.org")))
        (should (string-match-p "^\\* PROJ Website$" text))
        (should (string-match-p "^\\*\\* FEATURE Dark mode$" text))
        (should (string-match-p "^\\*\\* TODO Plain$" text))
        (should (string-match-p "^\\*\\* TODO Book room$" text))
        (should-not (string-match-p "REOPEN_STATE" text))))))

(ert-deftest org-supertask-test-r13-add-below-honors-project ()
  "o files a line naming a +project into that project."
  (org-supertask-test-with-files '(("a.org" . "* Inbox\n** TODO Here\n* PROJ Website\n"))
    (with-current-buffer (org-supertask-test-dashboard)
      (org-supertask-test-goto "Here")
      (org-supertask-test-answers '("Buy milk +Website") (org-supertask-add-below))
      (org-supertask-test-goto "Here")
      (org-supertask-test-answers '("Buy tea") (org-supertask-add-below)))
    (should (equal (org-supertask-test-text "a.org")
                   "* Inbox\n** TODO Here\n** TODO Buy tea\n* PROJ Website\n** TODO Buy milk\n"))))

(ert-deftest org-supertask-test-r14-clock-report-keymap ()
  "The clock report does not touch `org-mode-map'."
  (org-supertask-test-with-files '(("a.org" . "* TODO A\n"))
    (let ((before (lookup-key org-mode-map "q")))
      (save-window-excursion (org-supertask-clock-report))
      (should (equal (lookup-key org-mode-map "q") before))
      (with-current-buffer "*org-supertask: clock report*"
        (should (eq (lookup-key (current-local-map) "q") #'quit-window))))))

(ert-deftest org-supertask-test-r15-dispatch-opens ()
  "The command menu builds without key conflicts."
  (unwind-protect
      (should (progn (transient-setup 'org-supertask-dispatch) t))
    (ignore-errors (transient-quit-all))))

(ert-deftest org-supertask-test-r16-no-idle-loop-in-prompts ()
  "A refresh due during a prompt waits for the prompt to end."
  (let ((org-supertask--refresh-timer nil)
        (minibuffer-exit-hook nil))
    (cl-letf (((symbol-function 'active-minibuffer-window) (lambda () t))
              ((symbol-function 'org-supertask--dashboard) (lambda () (current-buffer))))
      (org-supertask--refresh-if-stale)
      (should-not org-supertask--refresh-timer)
      (should (memq #'org-supertask--refresh-after-minibuffer minibuffer-exit-hook))
      (run-hooks 'minibuffer-exit-hook)
      (should-not (memq #'org-supertask--refresh-after-minibuffer minibuffer-exit-hook))
      (should (timerp org-supertask--refresh-timer))
      (cancel-timer org-supertask--refresh-timer))))

(ert-deftest org-supertask-test-r17-statistics-cookies ()
  "Bulk changes go through parents whose cookies Org updated."
  (org-supertask-test-with-files '(("a.org" . "* Inbox\n** TODO Parent [0/1]\nSCHEDULED: <2026-12-20 Sun>\n*** TODO Child\nSCHEDULED: <2026-12-10 Thu>\n"))
    (with-current-buffer (org-supertask-test-dashboard)
      (org-supertask-set-view 'agenda)
      (org-supertask-test-select "Child" "Parent")
      (org-supertask-toggle-done))
    (let ((text (org-supertask-test-text "a.org")))
      (should (string-match-p "DONE Parent \\[1/1\\]" text))
      (should (string-match-p "DONE Child" text)))))

(ert-deftest org-supertask-test-r18-durations-in-minutes ()
  "Bare numbers are minutes for efforts and logged time, as in Org."
  (should (equal (org-supertask--normalize-effort "30") "0:30"))
  (should (equal (org-supertask--normalize-effort "90") "1:30"))
  (should (equal (org-supertask--normalize-effort "2d") "2d"))
  (should (= (org-supertask--parse-duration "30") 30))
  (should (= (org-supertask--parse-duration "1h30") 90))
  (should (= (org-supertask--parse-duration "1:30") 90))
  (should-not (org-supertask--parse-duration " "))
  (org-supertask-test-with-files '(("a.org" . "* Inbox\n** TODO Work\n"))
    (with-current-buffer (org-supertask-test-dashboard)
      (org-supertask-test-goto "Work")
      (cl-letf (((symbol-function 'org-supertask--read-date)
                 (lambda (&rest _) '(:date (2026 12 7) :start "09:00"))))
        (org-supertask-test-answers '("90") (org-supertask-clock-log))))
    (should (string-match-p "\\[2026-12-07 [^ ]+ 09:00\\]--\\[2026-12-07 [^ ]+ 10:30\\] =>  1:30"
                            (org-supertask-test-text "a.org")))))

(ert-deftest org-supertask-test-r19-one-line-values ()
  "Pasted newlines never reach a heading or a property drawer."
  (org-supertask-test-with-files '(("a.org" . "* Inbox\n** TODO One\n:PROPERTIES:\n:ID: x1\n:END:\n"))
    (with-current-buffer (org-supertask-test-dashboard)
      (org-supertask-test-goto "One")
      (org-supertask-test-answers '("Room 2\nFloor 3") (org-supertask-set-location))
      (org-supertask-test-goto "One")
      (org-supertask-test-answers '("One\nmore") (org-supertask-rename)))
    (let ((text (org-supertask-test-text "a.org")))
      (should (string-match-p "\\*\\* TODO One more\n" text))
      (should (string-match-p ":LOCATION: +Room 2 Floor 3\n" text)))
    (with-current-buffer (org-supertask--file-buffer (car org-supertask-files))
      (goto-char (point-min))
      (search-forward "One more")
      (should (equal (org-entry-get nil "ID") "x1"))
      (should (equal (org-entry-get nil "LOCATION") "Room 2 Floor 3")))))

(ert-deftest org-supertask-test-r20-focus-after-move ()
  "After a move the cursor is on the moved entry."
  (org-supertask-test-with-files
      `(("a.org" . ,(concat "* Inbox\n** TODO Mover\n" (make-string 300 ?x)
                            "\n** TODO Stay\n* PROJ Target\n** TODO Existing\n* PROJ Later\n** TODO L1\n")))
    (with-current-buffer (org-supertask-test-dashboard)
      (org-supertask-test-goto "Mover")
      (org-supertask-test-answers
          (list (lambda (c) (cl-find-if (lambda (x) (string-prefix-p "+Target" x)) c)))
        (org-supertask-move))
      (should (equal (org-supertask-item-title (org-supertask--item-at-point)) "Mover")))))

(ert-deftest org-supertask-test-r21-no-undo-history-in-ui ()
  "The dashboard and the forms record no undo history."
  (org-supertask-test-with-files '(("a.org" . "* Inbox\n** TODO One\n"))
    (with-current-buffer (org-supertask-test-dashboard)
      (dotimes (_ 3) (org-supertask--render))
      (should (eq buffer-undo-list t))
      (org-supertask-test-goto "One")
      (with-current-buffer (save-window-excursion (org-supertask-edit))
        (should (eq buffer-undo-list t))))))

(ert-deftest org-supertask-test-r22-top-level-labels ()
  "Top-level destinations have distinct, readable labels."
  (let ((org-supertask-inbox-heading nil)
        (org-supertask-meetings-heading nil)
        (org-supertask-files '("/tmp/org-supertask-label-test.org")))
    (let ((inbox (org-supertask--target-label 'inbox 'task))
          (meetings (org-supertask--target-label 'meetings 'meeting)))
      (should (string-match-p "top level of org-supertask-label-test.org" inbox))
      (should (org-string-nw-p meetings))
      (should-not (equal inbox meetings)))))

(ert-deftest org-supertask-test-r23-readme-removal-keys ()
  "The README documents removal keys that work in Doom."
  (let ((readme (with-temp-buffer
                  (insert-file-contents (expand-file-name "README.org" org-supertask-test-root))
                  (buffer-string))))
    (should-not (string-match-p "C-u s" readme))
    (should (string-match-p "=ds= =dD=" readme)))
  (should (eq (lookup-key org-supertask-mode-map "ds") #'org-supertask-remove-schedule))
  (should (eq (lookup-key org-supertask-mode-map "dD") #'org-supertask-remove-deadline)))


;;;; Configuration of the files

(ert-deftest org-supertask-test-files-config ()
  "Several files, roles, labels, patterns, adding and removing files."
  (org-supertask-test-with-files '(("a.org" . "* Inbox\n** TODO A\n")
                                   ("b.org" . "* PROJ B\n** TODO B1\n"))
    (let* ((a (expand-file-name "a.org" org-supertask-test-dir))
           (b (expand-file-name "b.org" org-supertask-test-dir))
           (org-supertask-files (list (list a :name "Alpha" :inbox t))))
      (should (equal (org-supertask--role 'inbox) (cons a nil)))
      (should (equal (org-supertask--role 'meetings) (cons a '("Meetings"))))
      (should (equal (org-supertask--file-label a) "Alpha"))
      (should (equal (org-supertask--file-label b) "b.org"))
      (with-current-buffer (org-supertask-test-dashboard)
        (should (equal (org-supertask--expand-files) (list a)))
        (should-not (string-match-p "^ FILES" (org-supertask-test-shown 'side)))
        (org-supertask-add-file b "Beta")
        (should (equal (org-supertask--expand-files) (list a b)))
        (should (string-match-p "\\[✓\\] Alpha \\+ Beta" (substring-no-properties header-line-format)))
        (let ((side (org-supertask-test-shown 'side)))
          (should (string-match-p "^ FILES" side))
          (should (string-match-p "^   Alpha +1 *$" side))
          (should (string-match-p "^   Beta +1 *$" side)))
        (should (string-match-p "B1" (org-supertask-test-shown 'list)))
        (should-error (org-supertask-add-file b) :type 'user-error)
        (should-error (org-supertask-add-file (expand-file-name "notes.txt" org-supertask-test-dir))
                      :type 'user-error)
        ;; Filter by file, from the FILTERS pane.
        (org-supertask--filter-toggle-token "file:Beta")
        (should (equal org-supertask--filter "file:Beta"))
        (should (string-match-p "^ ▸ Beta" (org-supertask-test-shown 'side)))
        (should-not (cl-find "A" org-supertask--rows
                             :key (lambda (r) (and (org-supertask-row-item r)
                                                   (org-supertask-item-title (org-supertask-row-item r))))
                             :test #'equal))
        (org-supertask--filter-toggle-token "file:Beta")
        (should-not org-supertask--filter)
        ;; The configuration as Elisp.
        (org-supertask-copy-files-config)
        (let ((form (current-kill 0)))
          (should (string-match-p "\\`(setq org-supertask-files" form))
          (should (string-match-p ":name \"Alpha\" :inbox t" form))
          (should (string-match-p ":name \"Beta\"" form))
          (should (equal (eval (read form) t) org-supertask-files)))
        (org-supertask-remove-file b)
        (should (equal (org-supertask--expand-files) (list a)))
        (should-error (org-supertask-remove-file a) :type 'user-error)
        ;; :inbox t files new tasks at the top level of the file.
        (org-supertask-set-view 'list)
        (org-supertask-quick-add "New one")
        (should (equal (org-supertask-test-text "a.org") "* Inbox\n** TODO A\n* TODO New one\n"))))
    ;; Directories and wildcard patterns.
    (let ((org-supertask-files (list (expand-file-name "*.org" org-supertask-test-dir))))
      (should (= (length (org-supertask--expand-files)) 2)))
    (let ((org-supertask-files (list (concat org-supertask-test-dir "b*.org"))))
      (should (equal (mapcar #'file-name-nondirectory (org-supertask--expand-files)) '("b.org"))))
    (let ((org-supertask-files (list org-supertask-test-dir)))
      (should (= (length (org-supertask--expand-files)) 2)))))

(ert-deftest org-supertask-test-tagged-meetings-and-duplicates ()
  "Headings with the same title stay apart; :meeting: headings are entries."
  (org-supertask-test-with-files '(("a.org" . "* PROJ Test\n* PROJ Test\n** TODO Same\n** TODO Same\n* Meetings\n** Nuno :meeting:\nNotes\n"))
    (let ((db (org-supertask--scan)))
      (unwind-protect
          (let ((items (org-supertask-db-items db))
                (boxes (org-supertask-db-boxes db)))
            (should (= (length items) 5))
            (should (= (length (delete-dups (mapcar #'org-supertask-item-key items))) 5))
            (should (= (length (delete-dups (mapcar #'org-supertask-box-key boxes))) (length boxes)))
            (let ((nuno (org-supertask-test-item db "Nuno")))
              (should (eq (org-supertask-item-type nuno) 'meeting))
              (should-not (org-supertask-item-todo nuno))
              (should (org-supertask-item-desc nuno))))
        (org-supertask--free-db db)))
    (with-current-buffer (org-supertask-test-dashboard)
      (org-supertask-test-goto "Same")
      (org-supertask-next-line)
      (should (equal (org-supertask-item-title (org-supertask--item-at-point)) "Same"))
      (org-supertask-toggle-done)
      (should (string-match-p "\\*\\* TODO Same\n\\*\\* DONE Same" (org-supertask-test-text "a.org")))
      (org-supertask-test-goto "Nuno")
      (should (string-match-p "^ state     —" (org-supertask-test-shown 'detail)))
      (should (string-match-p "^ Notes" (org-supertask-test-shown 'detail))))))

(defconst org-supertask-test-real-files '("my_tasks.org" "my_meetings.org")
  "Org files of the author, next to the package, used as fixtures.")

(defun org-supertask-test-file-string (file)
  "Return the bytes of FILE."
  (with-temp-buffer
    (set-buffer-multibyte nil)
    (insert-file-contents-literally file)
    (buffer-string)))

(ert-deftest org-supertask-test-real-files ()
  "The author's own files, copied: scan, views, screens and writes."
  (let ((sources (mapcar (lambda (f) (expand-file-name f org-supertask-test-root))
                         org-supertask-test-real-files)))
    (skip-unless (cl-every #'file-exists-p sources))
    (let ((before (mapcar #'org-supertask-test-file-string sources)))
      (org-supertask-test-with-files '(("my_tasks.org" . "") ("my_meetings.org" . ""))
        (cl-mapc (lambda (src name) (copy-file src (expand-file-name name org-supertask-test-dir) t))
                 sources org-supertask-test-real-files)
        (let* ((tasks (expand-file-name "my_tasks.org" org-supertask-test-dir))
               (meetings (expand-file-name "my_meetings.org" org-supertask-test-dir))
               (originals (mapcar #'org-supertask-test-file-string (list tasks meetings)))
               (org-supertask-files `((,tasks :name "tasks" :inbox ("Tasks 2026" "Inbox")
                                              :projects ("Tasks 2026"))
                                      (,meetings :name "meetings" :meetings ("Meetings 2026" "MEETINGS"))))
               (org-supertask-meeting-end-style 'deadline)
               (expected 0))
          ;; Every heading with a keyword, or tagged :meeting:, is an entry.
          (dolist (f (list tasks meetings))
            (with-temp-buffer
              (insert-file-contents f)
              (goto-char (point-min))
              (while (re-search-forward
                      (concat "^\\*+ \\(?:\\(?:TODO\\|MEETING\\|PROJ\\|IDEA\\|CHECK\\|INPROGRESS\\|FEATURE"
                              "\\|ONHOLD\\|BUG\\|DONE\\|CANCELED\\|FIXED\\)\\(?: \\|$\\)"
                              "\\|.*:meeting:[[:alnum:]_@#%:]*[ \t]*$\\)")
                      nil t)
                (cl-incf expected))
              ;; Headings right below \"** MEETINGS\" are meetings even
              ;; without keyword or tag, as \"*** Maestro Meeting\".
              (when (equal f meetings)
                (goto-char (point-min))
                (while (re-search-forward "^\\*\\*\\* \\(.*\\)$" nil t)
                  (unless (string-match-p
                           (concat "\\`\\(?:TODO\\|MEETING\\|PROJ\\|IDEA\\|CHECK\\|INPROGRESS\\|FEATURE"
                                   "\\|ONHOLD\\|BUG\\|DONE\\|CANCELED\\|FIXED\\)\\(?: \\|$\\)\\|:meeting:")
                           (match-string 1))
                    (cl-incf expected))))))
          (with-current-buffer (org-supertask-test-dashboard)
            (let ((items (org-supertask-db-items org-supertask--db)))
              (should (= (length items) expected))
              (should (= (length (delete-dups (mapcar #'org-supertask-item-key items))) expected)))
            (should (cl-notany #'buffer-modified-p (org-supertask--live-buffers)))
            (should (cl-find 'meetings (org-supertask-db-boxes org-supertask--db)
                             :key #'org-supertask-box-special))
            (should (string-match-p "\\[✓\\] tasks \\+ meetings" (substring-no-properties header-line-format)))
            ;; Every view and every screen draws, at two sizes.
            (dolist (size '((150 . 38) (80 . 20)))
              (let ((org-supertask--test-size size))
                (dolist (view org-supertask--views)
                  (org-supertask-set-view view)
                  (org-supertask-last-line)
                  (should (= (count-lines (point-min) (point-max)) (cdr size)))
                  (should (cl-every (lambda (l) (= (string-width l) (car size)))
                                    (split-string (buffer-string) "\n"))))
                (dolist (overlay (list '(help 0)
                                       (list 'palette "o" 0 (org-supertask--palette-matches "o"))
                                       '(settings 0)))
                  (setq org-supertask--overlay overlay)
                  (org-supertask--draw)
                  (should (= (count-lines (point-min) (point-max)) (cdr size))))
                (setq org-supertask--overlay nil)))
            ;; Writes go to the configured headings, with the layout of
            ;; the files: a blank line after the dates, the blank lines
            ;; between entries kept.
            (org-supertask-set-view 'list)
            (org-supertask-quick-add "(A) Plan V4 +Way2AI @model due:2027-02-01 -- First draft.")
            (should (string-match-p
                     (concat "- \\[X\\] Create a process to delete the current key values on the Redis[^\n]*\n"
                             "\n\\*\\*\\* TODO \\[#A\\] Plan V4 :model:\nDEADLINE: <2027-02-01 [^ >]+>\n"
                             "\nFirst draft.\n\n\\*\\* PROJ Rentals Project\n")
                     (org-supertask-test-text "my_tasks.org")))
            (org-supertask-quick-add "MEETING Sync with Nuno sched:2026-12-10@15:00 with:\"Nuno, Helio\" -- OralB")
            (should (string-match-p
                     (concat "- \\[ \\] Any questions or subject\n"
                             "\n\\*\\*\\* MEETING Sync with Nuno\n"
                             "DEADLINE: <2026-12-10 [^ >]+ 16:00> SCHEDULED: <2026-12-10 [^ >]+ 15:00>\n"
                             "- Attendees: Nuno, Helio\n\n\\*\\*\\*\\* Notes\n\nOralB\n\\'")
                     (org-supertask-test-text "my_meetings.org")))
            (org-supertask-quick-add "Call the bank")
            (should (string-match-p "\n\n\\*\\* Inbox\n\n\\*\\*\\* TODO Call the bank\n\\'"
                                    (org-supertask-test-text "my_tasks.org")))
            ;; A new project goes after the last project, and in the list.
            (org-supertask-quick-add "PROJ Brand New")
            (let ((text (org-supertask-test-text "my_tasks.org")))
              (should (string-match-p "\\+ \\[\\[My Ideias\\]\\]\n\\+ \\[\\[Brand New\\]\\]\n" text))
              (should (string-match-p "\\*\\* PROJ Test-Project\n\n\\*\\* PROJ Brand New\n\n\\*\\* Inbox\n" text)))
            ;; Renaming a project renames its link.
            (org-supertask-set-view 'projects)
            (org-supertask-test-goto "Brand New")
            (org-supertask-test-answers '("Brand New Project") (org-supertask-rename))
            (should (string-match-p "\\+ \\[\\[Brand New Project\\]\\]\n" (org-supertask-test-text "my_tasks.org")))
            ;; Headings right below MEETINGS are meetings, with their notes
            ;; and attendees.
            (let ((maestro (org-supertask-test-item org-supertask--db "Maestro Meeting")))
              (should (eq (org-supertask-item-type maestro) 'meeting))
              (should (equal (org-supertask-item-attendees maestro) "Miguel, Leandro"))
              (should (string-match-p "\\`- \\[ \\] Dashboard discussion"
                                      (org-supertask--with-item maestro (org-supertask--get-notes t)))))
            ;; Undo brings back the exact files.
            (dotimes (_ 5) (org-supertask-undo))
            (should (equal (mapcar #'org-supertask-test-file-string (list tasks meetings)) originals)))))
      ;; The fixtures themselves were never written.
      (should (equal (mapcar #'org-supertask-test-file-string sources) before)))))


;;;; Regressions (review of version 2)

(defun org-supertask-test-titles ()
  "Return the titles of the entry rows of the dashboard."
  (delq nil (mapcar (lambda (r) (and (org-supertask-row-item r)
                                     (org-supertask-item-title (org-supertask-row-item r))))
                    org-supertask--rows)))

(defun org-supertask-test-file (name)
  "Return the absolute name of NAME in the test directory."
  (expand-file-name name org-supertask-test-dir))

(ert-deftest org-supertask-test-v01-archive-done-scope ()
  "dA archives the done entries of the current view only, and says
how many open entries go with them."
  (org-supertask-test-with-files '(("a.org" . "* Inbox\n** DONE Old task\n** DONE Shipped\n*** TODO Still open\n* Meetings\n** DONE Kickoff\n"))
    (with-current-buffer (org-supertask-test-dashboard)
      (org-supertask-set-view 'meetings)
      (let (prompt)
        (cl-letf (((symbol-function 'y-or-n-p) (lambda (p &rest _) (setq prompt p) t)))
          (org-supertask-archive-done))
        (should (equal prompt "Archive 1 done entry of the Meetings view? ")))
      (should (string-match-p "DONE Old task" (org-supertask-test-text "a.org")))
      (should (string-match-p "DONE Shipped" (org-supertask-test-text "a.org")))
      (should-not (string-match-p "Kickoff" (org-supertask-test-text "a.org")))
      (org-supertask-undo)
      ;; A folded group is left out.
      (org-supertask-set-view 'projects)
      (org-supertask-toggle-show-done)
      (org-supertask-test-goto "Kickoff")
      (org-supertask-close-group)
      (let (prompt)
        (cl-letf (((symbol-function 'y-or-n-p) (lambda (p &rest _) (setq prompt p) nil)))
          (org-supertask-archive-done))
        (should (equal prompt "Archive 2 done entries of the Projects view, with 1 open entry inside them? ")))
      (should (string-match-p "Kickoff" (org-supertask-test-text "a.org"))))))

(ert-deftest org-supertask-test-v02-move-parent-and-child ()
  "Moving a parent together with its child moves both, and the rest."
  (org-supertask-test-with-files '(("a.org" . "* Inbox\n** TODO Parent\n*** TODO Child\n** TODO After\n* PROJ Target\n"))
    (with-current-buffer (org-supertask-test-dashboard)
      (org-supertask-test-select "Parent" "After")
      (org-supertask-test-answers
          (list (lambda (c) (cl-find-if (lambda (x) (string-prefix-p "+Target" x)) c)))
        (org-supertask-move)))
    (should (equal (org-supertask-test-text "a.org")
                   "* Inbox\n* PROJ Target\n** TODO Parent\n*** TODO Child\n** TODO After\n"))))

(ert-deftest org-supertask-test-v03-config-never-customized ()
  "Adding or removing a file never saves with Customize; it offers the Elisp."
  (org-supertask-test-with-files '(("a.org" . "* Inbox\n** TODO A\n") ("b.org" . "* TODO B\n"))
    (let ((org-supertask-files (list (org-supertask-test-file "a.org")))
          (kill-ring nil))
      (cl-letf (((symbol-function 'customize-save-variable)
                 (lambda (&rest _) (error "Customize must not be used")))
                ((symbol-function 'read-file-name) (lambda (&rest _) (org-supertask-test-file "b.org")))
                ((symbol-function 'read-string) (lambda (&rest _) ""))
                ((symbol-function 'y-or-n-p) (lambda (&rest _) t)))
        (with-current-buffer (org-supertask-test-dashboard)
          (call-interactively #'org-supertask-add-file)
          (should (string-match-p "\\`(setq org-supertask-files" (current-kill 0)))
          (should (string-match-p "b\\.org" (current-kill 0)))
          (cl-letf (((symbol-function 'completing-read) (lambda (&rest _) (org-supertask-test-file "b.org"))))
            (call-interactively #'org-supertask-remove-file))
          (should-not (string-match-p "b\\.org" (current-kill 0)))))))
  ;; `agenda' stays `agenda'.
  (let ((org-supertask-files 'agenda)
        (org-agenda-files (list (make-temp-file "org-supertask-agenda" nil ".org")))
        (kill-ring nil))
    (unwind-protect
        (progn
          (org-supertask-copy-files-config)
          (should (equal (current-kill 0) "(setq org-supertask-files 'agenda)"))
          (cl-letf (((symbol-function 'y-or-n-p) (lambda (&rest _) nil)))
            (should-error (org-supertask-add-file (car org-agenda-files)) :type 'user-error))
          (should (eq org-supertask-files 'agenda)))
      (delete-file (car org-agenda-files)))))

(ert-deftest org-supertask-test-v04-missing-files ()
  "A missing configured file is never created by a scan; filing an
entry there asks first; add-file creates the file it adds."
  (org-supertask-test-with-files '(("a.org" . "* Inbox\n** TODO A\n"))
    (let* ((typo (org-supertask-test-file "sub/typo.org"))
           (org-supertask-files (list (org-supertask-test-file "a.org")
                                      (list typo :inbox '("Inbox"))))
           (org-supertask--warned-missing nil))
      (cl-letf (((symbol-function 'display-warning) #'ignore))
        (with-current-buffer (org-supertask-test-dashboard)
          (should-not (file-exists-p typo))
          (should-not (file-exists-p (file-name-directory typo)))
          (should (member typo org-supertask--warned-missing))
          (should (equal (org-supertask-test-titles) '("A")))
          (cl-letf (((symbol-function 'y-or-n-p) (lambda (&rest _) nil)))
            (org-supertask-set-view 'list)
            (should-error (org-supertask-quick-add "Lost task") :type 'user-error))
          (should-not (file-exists-p typo))
          (cl-letf (((symbol-function 'y-or-n-p) (lambda (&rest _) t)))
            (org-supertask-quick-add "Kept task"))
          (should (file-exists-p typo))
          (should (string-match-p "\\* Inbox\n\n\\*\\* TODO Kept task\n"
                                  (org-supertask-test-text "sub/typo.org")))
          ;; add-file creates the file it is asked to add.
          (let ((new (org-supertask-test-file "new.org")))
            (org-supertask-add-file new)
            (should (file-exists-p new))))))))

(ert-deftest org-supertask-test-v05-export-never-overwrites-org ()
  "The todo.txt export refuses Org files and asks before overwriting."
  (org-supertask-test-with-files '(("a.org" . "* Inbox\n** TODO A\n") ("notes.org" . "* Mine\n"))
    (let ((managed (org-supertask-test-file "a.org"))
          (other-org (org-supertask-test-file "notes.org"))
          (out (org-supertask-test-file "todo.txt"))
          (org-supertask-files (list (org-supertask-test-file "a.org"))))
      (should-error (org-supertask-export-todotxt managed) :type 'user-error)
      (should-error (org-supertask-export-todotxt other-org) :type 'user-error)
      (should (equal (org-supertask-test-disk "a.org") "* Inbox\n** TODO A\n"))
      (should (equal (org-supertask-test-disk "notes.org") "* Mine\n"))
      (with-temp-file out (insert "keep me\n"))
      (cl-letf (((symbol-function 'y-or-n-p) (lambda (&rest _) nil)))
        (should-error (org-supertask-export-todotxt out) :type 'user-error))
      (should (equal (org-supertask-test-disk "todo.txt") "keep me\n"))
      (cl-letf (((symbol-function 'y-or-n-p) (lambda (&rest _) t)))
        (org-supertask-export-todotxt out))
      (should (equal (org-supertask-test-disk "todo.txt") "A +Inbox\n")))))

(ert-deftest org-supertask-test-v06-reopen-without-keyword ()
  "An entry without keyword reopens without keyword."
  (org-supertask-test-with-files '(("a.org" . "* Meetings\n** Nuno :meeting:\n"))
    (with-current-buffer (org-supertask-test-dashboard)
      (org-supertask-test-goto "Nuno")
      (org-supertask-toggle-done)
      (should (string-match-p "\\*\\* DONE Nuno :meeting:\nCLOSED: .*\n:PROPERTIES:\n:REOPEN_STATE: none\n"
                              (org-supertask-test-text "a.org")))
      (org-supertask-toggle-show-done)
      (org-supertask-test-goto "Nuno")
      (org-supertask-toggle-done)
      (should (equal (org-supertask-test-text "a.org") "* Meetings\n** Nuno :meeting:\n"))
      (org-supertask-test-goto "Nuno")
      (org-supertask-cancel)
      (org-supertask-test-goto "Nuno")
      (org-supertask-cancel)
      (should (equal (org-supertask-test-text "a.org") "* Meetings\n** Nuno :meeting:\n")))))

(ert-deftest org-supertask-test-v07-focus-after-rename ()
  "After a rename or an E edit, the edited entry stays selected."
  (org-supertask-test-with-files '(("a.org" . "* Inbox\n** TODO Same\n** TODO Same\n"))
    (with-current-buffer (org-supertask-test-dashboard)
      (org-supertask-test-goto "Same")
      (org-supertask-test-answers '("Renamed") (org-supertask-rename))
      (should (equal (org-supertask-item-title (org-supertask--item-at-point)) "Renamed"))
      (org-supertask-undo)
      (org-supertask-test-goto "Same")
      (save-window-excursion (org-supertask-edit-raw))
      (with-current-buffer (org-supertask-test-editor)
        (goto-char (point-min))
        (search-forward "Same")
        (replace-match "Edited")
        (org-supertask-edit-commit))
      (should (equal (org-supertask-item-title (org-supertask--item-at-point)) "Edited")))))

(ert-deftest org-supertask-test-v08-percent-in-filter ()
  "A % in a project name does not break a click in the FILTERS pane."
  (org-supertask-test-with-files '(("a.org" . "* PROJ Cut costs 20%\n** TODO Renegotiate\n"))
    (with-current-buffer (org-supertask-test-dashboard)
      (org-supertask--filter-toggle-token "+Cut-costs-20%")
      (should (equal org-supertask--filter "+Cut-costs-20%"))
      (should (equal (org-supertask-test-titles) '("Renegotiate")))
      (org-supertask--filter-toggle-token "+Cut-costs-20%")
      (should-not org-supertask--filter))))

(ert-deftest org-supertask-test-v09-v10-state-tokens ()
  "State clicks and fs replace states only; fs uses the bare keyword."
  (org-supertask-test-with-files '(("a.org" . "* Inbox\n** TODO A :web:\n** BUG B :back:\n** FEATURE C\n** DONE D\n** CANCELED E\n** FIXED F\n"))
    (with-current-buffer (org-supertask-test-dashboard)
      (setq org-supertask--filter "is:overdue")
      (org-supertask--filter-toggle-token "BUG")
      (should (equal org-supertask--filter "is:overdue BUG"))
      (setq org-supertask--filter nil)
      (org-supertask--filter-toggle-token "BUG")
      (cl-letf (((symbol-function 'completing-read) (lambda (&rest _) "FEATURE")))
        (org-supertask-filter-state))
      (should (equal org-supertask--filter "FEATURE"))
      (should (equal (org-supertask-test-titles) '("C")))
      (cl-letf (((symbol-function 'completing-read) (lambda (&rest _) "DONE")))
        (org-supertask-filter-state))
      (should (equal org-supertask--filter "DONE"))
      (should (equal (org-supertask-test-titles) '("D")))
      (should (string-match-p "^ ▸ DONE" (org-supertask-test-shown 'side)))
      ;; is:done is a filter of its own: not a state, never replaced.
      (setq org-supertask--filter "is:done")
      (org-supertask--filter-toggle-token "BUG")
      (should (equal org-supertask--filter "is:done BUG"))
      (should-not (string-match-p "^ ▸ DONE" (org-supertask-test-shown 'side)))
      ;; ft and fP replace the other spellings of their kind.
      (setq org-supertask--filter ":back #a")
      (cl-letf (((symbol-function 'completing-read) (lambda (&rest _) "web")))
        (org-supertask-filter-tag))
      (should (equal org-supertask--filter "#a @web"))
      (cl-letf (((symbol-function 'read-char-choice) (lambda (&rest _) ?b)))
        (org-supertask-filter-priority))
      (should (equal org-supertask--filter "@web pri:b")))))

(ert-deftest org-supertask-test-v11-file-filter-exact ()
  "Clicking a file shows that file only; typed prefixes still match."
  (org-supertask-test-with-files '(("tasks.org" . "* TODO In tasks\n") ("tasks-2025.org" . "* TODO In 2025\n"))
    (let ((org-supertask-files (list (list (org-supertask-test-file "tasks.org") :name "tasks")
                                     (org-supertask-test-file "tasks-2025.org"))))
      (with-current-buffer (org-supertask-test-dashboard)
        (org-supertask--filter-toggle-token "file:tasks")
        (should (equal (org-supertask-test-titles) '("In tasks")))
        (setq org-supertask--filter "file:tasks-")
        (org-supertask--render)
        (should (equal (org-supertask-test-titles) '("In 2025")))))))

(ert-deftest org-supertask-test-v12-double-click ()
  "A double click on the FILTERS pane keeps the filter and the dashboard."
  (org-supertask-test-with-files '(("a.org" . "* PROJ Web\n** TODO One\n* Inbox\n** TODO Two\n"))
    (save-window-excursion
      (switch-to-buffer (org-supertask))
      (let* ((pos (text-property-not-all (point-min) (point-max) 'org-supertask-token nil))
             (posn (list (selected-window) pos '(0 . 0) 0)))
        (org-supertask-mouse-select (list 'mouse-1 posn))
        (org-supertask-mouse-open (list 'double-mouse-1 posn 2))
        (should (eq (window-buffer (selected-window)) (get-buffer org-supertask-buffer-name)))
        (should (equal org-supertask--filter "+Web")))
      ;; On an entry, a double click opens it.
      (let* ((row (cl-position-if (lambda (r) (and (org-supertask-row-item r)
                                                   (equal (org-supertask-item-title (org-supertask-row-item r))
                                                          "One")))
                                  org-supertask--rows))
             (pos (text-property-any (point-min) (point-max) 'org-supertask-row row)))
        (org-supertask-mouse-open (list 'double-mouse-1 (list (selected-window) pos '(0 . 0) 0) 2))
        (with-current-buffer (window-buffer (selected-window))
          (should (equal (buffer-file-name) (org-supertask-test-file "a.org")))
          (goto-char (window-point (selected-window)))
          (should (looking-at-p "\\*\\* TODO One")))))))

(ert-deftest org-supertask-test-v14-detail-reads-what-it-shows ()
  "The DETAIL pane reads and wraps only what it shows of large notes."
  (org-supertask-test-with-files `(("a.org" . ,(concat "* Inbox\n** TODO Big\n" (make-string 100000 ?x) "\n")))
    (let ((longest 0))
      (cl-letf* ((wrap (symbol-function 'org-supertask--wrap))
                 ((symbol-function 'org-supertask--wrap)
                  (lambda (text width)
                    (setq longest (max longest (length text)))
                    (funcall wrap text width))))
        (with-current-buffer (org-supertask-test-dashboard)
          (org-supertask-test-goto "Big")
          (should (< longest 2000))
          (should (string-match-p "^ … more, press i to read" (org-supertask-test-shown 'detail)))
          (should (string-match-p "^ xxxxxxxxxxxxxxxx" (org-supertask-test-shown 'detail))))))))

(ert-deftest org-supertask-test-v15-done-view-without-parsing ()
  "The Done view sorts by closing time without parsing timestamps."
  (org-supertask-test-with-files
      `(("a.org" . ,(concat "* Inbox\n"
                            (mapconcat (lambda (i) (format "** DONE Task %d\nCLOSED: [2026-%02d-%02d Tue 10:00]\n"
                                                           i (1+ (% i 12)) (1+ (% i 28))))
                                       (number-sequence 1 60) ""))))
    (with-current-buffer (org-supertask-test-dashboard)
      (let ((parses 0))
        (cl-letf* ((parse (symbol-function 'org-supertask--parse-ts))
                   ((symbol-function 'org-supertask--parse-ts)
                    (lambda (s) (cl-incf parses) (funcall parse s))))
          (org-supertask-set-view 'done)
          (should (= parses 0)))
        (should (string-match-p "^ DECEMBER 2026" (org-supertask-test-shown 'list)))
        ;; The latest closing date of the fixture: Task 23, December 24.
        (should (equal (car (org-supertask-test-titles)) "Task 23"))))))

(ert-deftest org-supertask-test-v16-one-archive-save ()
  "Archiving several entries saves the archive file once."
  (org-supertask-test-with-files '(("a.org" . "* Inbox\n** DONE D1\n** DONE D2\n** DONE D3\n** DONE D4\n"))
    (with-current-buffer (org-supertask-test-dashboard)
      (let ((saves 0)
            (archive (concat (org-supertask-test-file "a.org") "_archive")))
        (cl-letf* ((save (symbol-function 'save-buffer))
                   ((symbol-function 'save-buffer)
                    (lambda (&rest args)
                      (when (equal buffer-file-name archive) (cl-incf saves))
                      (apply save args)))
                   ((symbol-function 'y-or-n-p) (lambda (&rest _) t)))
          (org-supertask-archive-done))
        (should (= saves 1))
        (should (string-match-p "D4" (with-temp-buffer (insert-file-contents archive) (buffer-string))))))))

(ert-deftest org-supertask-test-v17-one-today ()
  "The agenda Today group, the today count and is:today agree."
  (org-supertask-test-with-files '(("a.org" . "* Inbox\n** TODO Carried\nDEADLINE: <2030-01-01 Tue> SCHEDULED: <2020-01-01 Wed>\n"))
    (with-current-buffer (org-supertask-test-dashboard)
      (org-supertask-set-view 'agenda)
      (should (equal (mapcar #'org-supertask-group-label org-supertask--groups-cache) '("Today")))
      (should (= (plist-get org-supertask--stats :today) 1))
      (should (string-match-p "1 today" (substring-no-properties header-line-format)))
      (setq org-supertask--filter "is:today")
      (org-supertask--render)
      (should (equal (org-supertask-test-titles) '("Carried"))))))

(ert-deftest org-supertask-test-v18-v19-key-documentation ()
  "The documentation names the keys that do what it says."
  (should (string-match-p "zl toggles it"
                          (documentation-property 'org-supertask-line-numbers 'variable-documentation)))
  (should (eq (lookup-key org-supertask-mode-map "zl") #'org-supertask-toggle-line-numbers))
  (should (string-match-p "C-u: Evil" (mapconcat (lambda (l) (if (stringp l) l ""))
                                                 (org-supertask--help-content 116) "\n"))))


;;;; Keywords and the layout of the files

(ert-deftest org-supertask-test-keywords-default ()
  "The keywords default to the sequence of the request."
  (should (equal (default-value 'org-supertask-todo-keywords)
                 '("TODO(t)" "MEETING(m)" "PROJ(p)" "IDEA(a)" "CHECK(h)" "INPROGRESS(i)"
                   "FEATURE(f)" "ONHOLD(o)" "BUG(b)" "|" "DONE(d)" "CANCELED(c)" "FIXED(x)")))
  ;; Customizable, as a list of strings.
  (should (custom-variable-p 'org-supertask-todo-keywords))
  (should (equal (get 'org-supertask-todo-keywords 'custom-type) '(repeat string))))

(ert-deftest org-supertask-test-keywords-applied ()
  "The managed files use `org-supertask-todo-keywords', whatever
`org-todo-keywords' says, and Org agrees with the dashboard."
  (org-supertask-test-with-files '(("a.org" . "* Meetings\n** MEETING Sync\n** FIXED Old bug\n** BUG Crash\n")
                                   ("own.org" . "#+TODO: NEXT | OVER\n* NEXT Mine\n"))
    (let ((org-todo-keywords '((sequence "TODO" "|" "DONE")))
          (org-supertask-files (list (org-supertask-test-file "a.org") (org-supertask-test-file "own.org"))))
      (with-current-buffer (org-supertask-test-dashboard)
        (should (equal (mapcar #'org-supertask-item-todo (org-supertask-db-items org-supertask--db))
                       '("MEETING" "FIXED" "BUG" "NEXT")))
        (should (org-supertask-item-done (org-supertask-test-item org-supertask--db "Old bug")))
        (with-current-buffer (find-buffer-visiting (org-supertask-test-file "a.org"))
          (should (member "INPROGRESS" org-todo-keywords-1))
          (should (equal org-done-keywords '("DONE" "CANCELED" "FIXED")))
          (should (eq (cdr (assoc "INPROGRESS" org-todo-key-alist)) ?i)))
        ;; A file with its own #+TODO line keeps it.
        (with-current-buffer (find-buffer-visiting (org-supertask-test-file "own.org"))
          (should (equal org-todo-keywords-1 '("NEXT" "OVER"))))
        ;; The global value is left alone.
        (should (equal (default-value 'org-todo-keywords) '((sequence "TODO" "|" "DONE"))))
        ;; State keys follow the sequence: i is INPROGRESS.
        (org-supertask-test-goto "Crash")
        (cl-letf (((symbol-function 'org-fast-todo-selection) (lambda (&rest _) "INPROGRESS")))
          (org-supertask-set-state))
        (should (string-match-p "\\*\\* INPROGRESS Crash" (org-supertask-test-text "a.org")))
        (org-supertask-test-goto "Crash")
        (org-supertask-toggle-done)
        (should (string-match-p "\\*\\* DONE Crash" (org-supertask-test-text "a.org")))))
    ;; A managed file opened in Org directly gets them too.
    (let ((org-todo-keywords '((sequence "TODO" "|" "DONE")))
          (org-supertask-files (list (org-supertask-test-file "a.org"))))
      (kill-buffer (find-buffer-visiting (org-supertask-test-file "a.org")))
      (with-current-buffer (find-file-noselect (org-supertask-test-file "a.org"))
        (should (member "MEETING" org-todo-keywords-1))
        (goto-char (point-min))
        (re-search-forward "MEETING Sync")
        (should (equal (org-get-todo-state) "MEETING"))))))

(ert-deftest org-supertask-test-keywords-customized ()
  "A customized sequence is used, and options naming missing keywords
are reported."
  (org-supertask-test-with-files '(("a.org" . "* Inbox\n** NEXT Write\n** WAIT Reply\n"))
    (let ((org-todo-keywords '((sequence "TODO" "|" "DONE")))
          (org-supertask-todo-keywords '("TODO(t)" "NEXT(n)" "WAIT(w)" "MEETING(m)" "PROJ(p)" "BUG(b)"
                                         "|" "DONE(d)" "CANCELED(c)" "FIXED(x)"))
          (org-supertask--keywords-checked 'unset)
          (warnings nil))
      (cl-letf (((symbol-function 'display-warning) (lambda (_type msg &rest _) (push msg warnings))))
        (with-current-buffer (org-supertask-test-dashboard)
          (should (equal (mapcar #'org-supertask-item-todo (org-supertask-db-items org-supertask--db))
                         '("NEXT" "WAIT")))
          (should-not warnings)
          (let ((org-supertask-cancel-keyword "DROPPED")
                (org-supertask--keywords-checked 'unset))
            (org-supertask-refresh)
            (should (string-match-p "DROPPED is used by org-supertask options but missing"
                                    (car warnings)))))))))

(ert-deftest org-supertask-test-year-sections ()
  "%Y gives every year its section; past years stay meetings and inbox."
  (org-supertask-test-with-files
      '(("tasks.org" . "* Tasks 2026\n\n** Project List\n\n+ [[Old]]\n\n** PROJ Old\n\n*** TODO Task\n\n** Inbox\n\n*** TODO Old inbox\n")
        ("meetings.org" . "* Meetings 2026\n** MEETINGS\n\n*** Past meeting\n- Attendees: Ana\n"))
    (let* ((org-supertask-files `((,(org-supertask-test-file "tasks.org") :name "tasks"
                                   :inbox ("Tasks %Y" "Inbox") :projects ("Tasks %Y"))
                                  (,(org-supertask-test-file "meetings.org") :name "meetings"
                                   :meetings ("Meetings %Y" "MEETINGS"))))
           (org-supertask-meeting-end-style 'deadline)
           (time (encode-time (list 0 0 12 5 1 2027 nil -1 nil))))
      (cl-letf* ((format-time (symbol-function 'format-time-string))
                 ((symbol-function 'format-time-string)
                  (lambda (fmt &optional tm zone)
                    (funcall format-time fmt (or tm time) zone))))
        (with-current-buffer (org-supertask-test-dashboard)
          ;; 2026 sections are still recognised in 2027.
          (should (eq (org-supertask-item-type (org-supertask-test-item org-supertask--db "Past meeting"))
                      'meeting))
          (should (cl-find 'inbox (org-supertask-db-boxes org-supertask--db) :key #'org-supertask-box-special))
          (org-supertask-set-view 'list)
          (org-supertask-quick-add "Plan 2027")
          (org-supertask-quick-add "MEETING Kickoff 2027 sched:2027-01-06@10:00")
          (org-supertask-quick-add "PROJ New year project")))
      (should (string-match-p
               (concat "\\*\\*\\* TODO Old inbox\n\n"
                       "\\* Tasks 2027\n\n"
                       "#\\+BEGIN: clocktable :scope subtree :maxlevel 4\n#\\+END:\n\n"
                       "\\*\\* Project List\n\n\\+ \\[\\[New year project\\]\\]\n\n"
                       "\\*\\* PROJ New year project\n\n"
                       "\\*\\* Inbox\n\n\\*\\*\\* TODO Plan 2027\n\\'")
               (org-supertask-test-text "tasks.org")))
      (should (string-match-p
               (concat "- Attendees: Ana\n\n"
                       "\\* Meetings 2027\n\n\\*\\* MEETINGS\n\n"
                       "\\*\\*\\* MEETING Kickoff 2027\n"
                       "DEADLINE: <2027-01-06 [^ >]+ 11:00> SCHEDULED: <2027-01-06 [^ >]+ 10:00>\n\\'")
               (org-supertask-test-text "meetings.org"))))))

(ert-deftest org-supertask-test-project-list ()
  "The project list follows new, renamed, moved, deleted and archived
projects."
  (org-supertask-test-with-files
      '(("a.org" . "* Tasks 2026\n\n** Project List\n\n+ [[Alpha]]\n+ [[Beta]]\n\n** PROJ Alpha\n\n*** TODO A1\n\n** PROJ Beta\n\n** Inbox\n"))
    (let ((org-supertask-files `((,(org-supertask-test-file "a.org")
                                  :inbox ("Tasks 2026" "Inbox") :projects ("Tasks 2026")))))
      (with-current-buffer (org-supertask-test-dashboard)
        (org-supertask-quick-add "PROJ Gamma")
        (should (equal (org-supertask-test-text "a.org")
                       "* Tasks 2026\n\n** Project List\n\n+ [[Alpha]]\n+ [[Beta]]\n+ [[Gamma]]\n\n** PROJ Alpha\n\n*** TODO A1\n\n** PROJ Beta\n\n** PROJ Gamma\n\n** Inbox\n"))
        (org-supertask-test-goto "Gamma")
        (org-supertask-test-answers '("Gamma Project") (org-supertask-rename))
        (should (string-match-p "\\+ \\[\\[Gamma Project\\]\\]\n" (org-supertask-test-text "a.org")))
        (org-supertask-test-goto "Gamma Project")
        (org-supertask-test-answers nil (org-supertask-delete))
        (should-not (string-match-p "Gamma" (org-supertask-test-text "a.org")))
        (org-supertask-test-goto "Beta")
        (org-supertask-archive)
        (should (equal (org-supertask-test-text "a.org")
                       "* Tasks 2026\n\n** Project List\n\n+ [[Alpha]]\n\n** PROJ Alpha\n\n*** TODO A1\n\n** Inbox\n"))
        ;; Undo puts back the project and its link.
        (org-supertask-undo)
        (should (string-match-p "\\+ \\[\\[Beta\\]\\]\n" (org-supertask-test-text "a.org")))
        (should (string-match-p "\\*\\* PROJ Beta\n" (org-supertask-test-text "a.org")))))))

(ert-deftest org-supertask-test-meetings-section ()
  "Meetings without keyword below MEETINGS; attendees line and notes
sub-heading, written where the meeting has them."
  (org-supertask-test-with-files
      '(("m.org" . "* Meetings 2026\n** MEETINGS\n\n*** Maestro Meeting\nDEADLINE: <2026-12-09 Wed 15:30> SCHEDULED: <2026-12-09 Wed 14:30>\n- Attendees: Miguel, Leandro\n\n**** Notes\n\n- [ ] Dashboard\n\n*** DONE Old one\nCLOSED: [2026-11-10 Tue 12:00]\nNotes in the body.\n"))
    (let ((org-supertask-files `((,(org-supertask-test-file "m.org")
                                  :meetings ("Meetings %Y" "MEETINGS")))))
      (with-current-buffer (org-supertask-test-dashboard)
        (let ((maestro (org-supertask-test-item org-supertask--db "Maestro Meeting")))
          (should (eq (org-supertask-item-type maestro) 'meeting))
          (should-not (org-supertask-item-todo maestro))
          (should (equal (org-supertask-item-attendees maestro) "Miguel, Leandro"))
          (should (org-supertask-item-desc maestro)))
        (should (string-match-p "^ with      Miguel, Leandro" (progn (org-supertask-test-goto "Maestro")
                                                                     (org-supertask-test-shown 'detail))))
        (should (string-match-p "^ - \\[ \\] Dashboard" (org-supertask-test-shown 'detail)))
        ;; Attendees: changed on their line.
        (org-supertask-test-answers '("Miguel, Leandro, Rui") (org-supertask-set-attendees))
        (should (string-match-p "- Attendees: Miguel, Leandro, Rui\n\n\\*\\*\\*\\* Notes" (org-supertask-test-text "m.org")))
        ;; Notes: in the notes sub-heading.
        (org-supertask-test-goto "Maestro")
        (let ((editor (save-window-excursion (org-supertask-edit-description))))
          (with-current-buffer editor
            (should (equal (buffer-string) "- [ ] Dashboard"))
            (goto-char (point-max))
            (insert "\n- [ ] Model TTS")
            (org-supertask-edit-commit)))
        (should (string-match-p "\\*\\*\\*\\* Notes\n\n- \\[ \\] Dashboard\n- \\[ \\] Model TTS\n\n\\*\\*\\* DONE Old one"
                                (org-supertask-test-text "m.org")))
        ;; A meeting with notes in its body keeps them there.
        (org-supertask-toggle-show-done)
        (org-supertask-test-goto "Old one")
        (let ((editor (save-window-excursion (org-supertask-edit-description))))
          (with-current-buffer editor
            (should (equal (buffer-string) "Notes in the body."))
            (erase-buffer)
            (insert "Changed.")
            (org-supertask-edit-commit)))
        (should (string-match-p "CLOSED: \\[2026-11-10 Tue 12:00\\]\nChanged.\n\\'" (org-supertask-test-text "m.org")))))))

(ert-deftest org-supertask-test-layout-follows-file ()
  "New entries take the blank lines of the file they are added to."
  ;; A compact file stays compact.
  (org-supertask-test-with-files '(("a.org" . "* Inbox\n** TODO One\nNotes\n** TODO Two\n"))
    (org-supertask--create (list :title "Three" :description "More notes"))
    (should (equal (org-supertask-test-text "a.org")
                   "* Inbox\n** TODO One\nNotes\n** TODO Two\n** TODO Three\nMore notes\n")))
  ;; A spaced file stays spaced: two blank lines between entries.
  (org-supertask-test-with-files '(("a.org" . "* Inbox\n\n** TODO One\n\nNotes\n\n\n** TODO Two\n\n\n* Other\n"))
    (org-supertask--create (list :title "Three" :description "More notes"))
    (should (equal (org-supertask-test-text "a.org")
                   "* Inbox\n\n** TODO One\n\nNotes\n\n\n** TODO Two\n\n\n** TODO Three\n\nMore notes\n\n\n* Other\n"))))


;;;; Panes: focus, FILTERS selection, DETAIL scrolling

(defconst org-supertask-test-panes-sample
  (concat "* Tasks 2026\n** Project List\n+ [[Website]]\n+ [[Web]]\n"
          "** PROJ Website\n*** TODO Site one\n*** TODO Site two\n"
          "** PROJ Web\n*** TODO Web one :login:\n"
          "** PROJ Empty\n"
          "** PROJ Shipped\n*** DONE Old\n"
          "* Inbox\n** TODO Loose\n")
  "Projects of different sizes, one name inside another, an empty one.")

(defun org-supertask-test-bg-at (line col)
  "Return the background color drawn at LINE and COL of the dashboard."
  (save-excursion
    (goto-char (point-min))
    (forward-line line)
    (move-to-column col)
    (let ((face (get-text-property (point) 'face)))
      (cl-some (lambda (f) (and (consp f) (plist-get f :background)))
               (if (keywordp (car-safe face)) (list face) face)))))

(ert-deftest org-supertask-test-panes-focus ()
  "C-w h and C-w l move the focus between the panes, then to windows."
  (org-supertask-test-with-files `(("a.org" . ,org-supertask-test-sample))
    (with-current-buffer (org-supertask-test-dashboard)
      (let ((left nil)
            (cursor-line (- org-supertask--cursor org-supertask--top))
            (sw (plist-get org-supertask--geo :sw)))
        (cl-letf (((symbol-function 'org-supertask--leave-window) (lambda (dir) (push dir left))))
          (should (eq org-supertask--focus 'list))
          (should (equal (org-supertask-test-bg-at cursor-line (1+ sw)) "#3a4150"))
          (org-supertask-focus-left)
          (should (eq org-supertask--focus 'sidebar))
          (should org-supertask-sidebar-mode)
          (should (equal (org-supertask--mode-name) "FILTERS"))
          (should (string-match-p "▌FILTERS" (substring-no-properties header-line-format)))
          ;; The list keeps its selected line, dimmer.
          (should (equal (org-supertask-test-bg-at cursor-line (1+ sw)) "#2f3947"))
          ;; The point is on the FILTERS cursor.
          (should (= (line-number-at-pos) (1+ org-supertask--side-row)))
          (should (eq (get-text-property (point) 'org-supertask-token) org-supertask--side-token))
          ;; Leftmost pane: the window on the left.
          (org-supertask-focus-left)
          (should (equal left '(left)))
          (should (eq org-supertask--focus 'sidebar))
          (org-supertask-focus-right)
          (should (eq org-supertask--focus 'list))
          (should-not org-supertask-sidebar-mode)
          (org-supertask-focus-right)
          (should (eq org-supertask--focus 'detail))
          (should org-supertask-detail-mode)
          (should (equal (org-supertask--mode-name) "DETAIL"))
          (should (string-match-p "▌DETAIL" (substring-no-properties header-line-format)))
          (org-supertask-focus-right)
          (should (equal left '(right left)))
          (org-supertask-focus-left)
          (should (eq org-supertask--focus 'list))
          ;; A hidden pane is skipped.
          (org-supertask-toggle-sidebar)
          (org-supertask-focus-left)
          (should (equal left '(left right left)))
          (should (eq org-supertask--focus 'list))
          ;; Focusing the FILTERS pane shows it; hiding it gives the focus
          ;; back to the list.
          (org-supertask-focus-sidebar)
          (should org-supertask--sidebar-p)
          (should (eq org-supertask--focus 'sidebar))
          (org-supertask-toggle-sidebar)
          (should (eq org-supertask--focus 'list))
          (should-not org-supertask-sidebar-mode)
          ;; Starting a selection focuses the list.
          (org-supertask-focus-detail)
          (org-supertask-toggle-select)
          (should (eq org-supertask--focus 'list))
          (should-not org-supertask-detail-mode)
          (org-supertask-select-cancel))
        ;; Without a window on that side, nothing happens.
        (org-supertask-focus-right)
        (org-supertask-focus-right)
        (should (eq org-supertask--focus 'detail))))))

(ert-deftest org-supertask-test-panes-sidebar-select ()
  "In the FILTERS pane, RET shows only one project; Clear selection
shows everything again."
  (org-supertask-test-with-files `(("a.org" . ,org-supertask-test-panes-sample))
    (with-current-buffer (org-supertask-test-dashboard)
      ;; Open projects are listed, even without open entries.
      (let ((side (org-supertask-test-shown 'side)))
        (should (string-match-p "^   \\+Website +2 *$" side))
        (should (string-match-p "^   \\+Web +1 *$" side))
        (should (string-match-p "^   \\+Empty +0 *$" side))
        (should (string-match-p "^   \\+Shipped +0 *$" side))
        (should-not (string-match-p "Clear selection" side)))
      (org-supertask-focus-left)
      (should (equal org-supertask--side-token "+Website"))
      (org-supertask-sidebar-next)
      (should (equal org-supertask--side-token "+Web"))
      (should (string-match-p "^▌  \\+Web +1" (org-supertask-test-shown 'side)))
      ;; +Web shows Web only, not Website.
      (org-supertask-sidebar-select)
      (should (equal org-supertask--filter "+Web"))
      (should (equal (org-supertask-test-titles) '("Web one")))
      (should (eq org-supertask--focus 'sidebar))
      (let ((side (org-supertask-test-shown 'side)))
        (should (string-match-p "\\` *\n ✕ Clear selection *\n *\n PROJECTS" side))
        (should (string-match-p "^▌▸ \\+Web +1" side))
        (should-not (string-match-p "^.▸ \\+Website" side)))
      (should (string-match-p "c clear selection" (substring-no-properties mode-line-format)))
      ;; Another project replaces it.
      (org-supertask-sidebar-previous)
      (org-supertask-sidebar-select)
      (should (equal org-supertask--filter "+Website"))
      (should (equal (org-supertask-test-titles) '("Site one" "Site two")))
      ;; RET again on the selected project shows everything.
      (org-supertask-sidebar-select)
      (should-not org-supertask--filter)
      (should-not (string-match-p "Clear selection" (org-supertask-test-shown 'side)))
      ;; An empty project can be opened: its line shows.
      (org-supertask-sidebar-first)
      (org-supertask-sidebar-next 3)
      (should (equal org-supertask--side-token "+Empty"))
      (org-supertask-sidebar-select)
      (should (equal (org-supertask-test-titles) nil))
      (should (string-match-p "^.\\+Empty  0/0" (org-supertask-test-shown 'list)))
      ;; Clear selection, at the top: the cursor goes back to the project.
      (org-supertask-sidebar-first)
      (should (eq org-supertask--side-token 'clear))
      (should (string-match-p "^▌✕ Clear selection" (org-supertask-test-shown 'side)))
      (org-supertask-sidebar-select)
      (should-not org-supertask--filter)
      (should (equal org-supertask--side-token "+Empty"))
      ;; Typed words stay; only the selection goes.
      (setq org-supertask--filter "Site +Website @login")
      (org-supertask--render)
      (org-supertask-clear-selection)
      (should (equal org-supertask--filter "Site"))
      (should-error (org-supertask-clear-selection) :type 'user-error)
      ;; ESC and q give the focus back to the list.
      (org-supertask-focus-list)
      (should (eq org-supertask--focus 'list))
      (should-not org-supertask-sidebar-mode))))

(ert-deftest org-supertask-test-panes-sidebar-colors ()
  "The selected FILTERS lines and the cursor have backgrounds of their own."
  (org-supertask-test-with-files `(("a.org" . ,org-supertask-test-panes-sample))
    (with-current-buffer (org-supertask-test-dashboard)
      (org-supertask--filter-toggle-token "+Web")
      (let ((web-line (cl-position-if (lambda (l) (string-match-p "^ ▸ \\+Web " l))
                                      (split-string (org-supertask-test-shown 'side) "\n"))))
        (should web-line)
        (should (equal (org-supertask-test-bg-at web-line 5) "#2f3947"))
        (org-supertask-focus-left)
        (should (equal (org-supertask-test-bg-at org-supertask--side-row 5) "#3a4150"))))))

(ert-deftest org-supertask-test-panes-sidebar-scroll ()
  "With the focus, every FILTERS line can be reached, past the pane height."
  (org-supertask-test-with-files
      `(("a.org" . ,(concat "* Inbox\n"
                            (mapconcat (lambda (i) (format "** TODO Task %d :tag%02d:" i i))
                                       (number-sequence 1 30) "\n")
                            "\n")))
    (let ((org-supertask--test-size '(140 . 16)))
      (with-current-buffer (org-supertask-test-dashboard)
        (should (string-match-p "\\+[0-9]+ more" (org-supertask-test-shown 'side)))
        (org-supertask-focus-left)
        (org-supertask-sidebar-last)
        (let ((side (org-supertask-test-shown 'side)))
          (should-not (string-match-p "more" side))
          (should-not (string-match-p "PROJECTS" side))
          (should (string-match-p "^▌  TODO +30" side)))
        (should (< org-supertask--side-row 16))
        (should (= (count-lines (point-min) (point-max)) 16))
        (org-supertask-sidebar-first)
        (should (string-match-p "PROJECTS" (org-supertask-test-shown 'side)))
        (should (= org-supertask--side-top 0))))))

(ert-deftest org-supertask-test-panes-detail-scroll ()
  "With the focus, the DETAIL pane shows all the notes and scrolls."
  (org-supertask-test-with-files
      `(("a.org" . ,(concat "* Inbox\n** TODO Long\n"
                            (mapconcat (lambda (i) (format "Line %d" i)) (number-sequence 1 60) "\n")
                            "\n** TODO Short\n")))
    (let ((org-supertask--test-size '(140 . 20)))
      (with-current-buffer (org-supertask-test-dashboard)
        (org-supertask-test-goto "Long")
        (let ((detail (org-supertask-test-shown 'detail)))
          (should (string-match-p "^ …" detail))
          (should-not (string-match-p "↓ more" detail)))
        (org-supertask-focus-right)
        (let ((detail (org-supertask-test-shown 'detail)))
          (should (string-match-p "^ ↓ more (j)" detail))
          (should-not (string-match-p "↑ more" detail)))
        (org-supertask-detail-scroll-down 10)
        (should (= org-supertask--detail-scroll 10))
        (should (string-match-p "\\` ↑ more (k)" (org-supertask-test-shown 'detail)))
        (org-supertask-detail-bottom)
        (let ((detail (org-supertask-test-shown 'detail)))
          (should (string-match-p "^ Line 60 *$" detail))
          (should (string-match-p "^ \\*\\* TODO Long" detail))
          (should-not (string-match-p "↓ more" detail)))
        (org-supertask-detail-top)
        (should (= org-supertask--detail-scroll 0))
        ;; Another entry starts at its top.
        (org-supertask-detail-scroll-down 5)
        (org-supertask-focus-list)
        (org-supertask-next-line)
        (should (= org-supertask--detail-scroll 0))))))

(ert-deftest org-supertask-test-panes-mouse-clear ()
  "A click on Clear selection clears it; a click on the list focuses it."
  (org-supertask-test-with-files `(("a.org" . ,org-supertask-test-panes-sample))
    (save-window-excursion
      (switch-to-buffer (org-supertask))
      (org-supertask--filter-toggle-token "+Web")
      (org-supertask-focus-left)
      (let ((pos (text-property-any (point-min) (point-max) 'org-supertask-token 'clear)))
        (should pos)
        (org-supertask-mouse-select (list 'mouse-1 (list (selected-window) pos '(0 . 0) 0))))
      (should-not org-supertask--filter)
      (let ((pos (text-property-not-all (point-min) (point-max) 'org-supertask-row nil)))
        (org-supertask-mouse-select (list 'mouse-1 (list (selected-window) pos '(0 . 0) 0))))
      (should (eq org-supertask--focus 'list)))))

(ert-deftest org-supertask-test-move-keeps-layout ()
  "A moved entry gets the blank lines of its new place; its old place
and the end of the file keep theirs."
  (org-supertask-test-with-files
      '(("a.org" . "* Tasks 2026\n\n** PROJ Alpha\n\n*** TODO Mover\n\nNotes of the mover.\n\n\n*** TODO Stays\n\n\n** PROJ Beta\n\n*** TODO B1\n\n\n** PROJ Empty\n"))
    (with-current-buffer (org-supertask-test-dashboard)
      (let ((to (lambda (name) (list (lambda (c) (cl-find-if (lambda (x) (string-prefix-p name x)) c))))))
        ;; Into an empty project at the end of the file.
        (org-supertask-test-goto "Mover")
        (org-supertask-test-answers (funcall to "+Empty") (org-supertask-move))
        (should (equal (org-supertask-test-text "a.org")
                       (concat "* Tasks 2026\n\n** PROJ Alpha\n\n*** TODO Stays\n\n\n"
                               "** PROJ Beta\n\n*** TODO B1\n\n\n"
                               "** PROJ Empty\n\n*** TODO Mover\n\nNotes of the mover.\n")))
        ;; Into the middle of the file: two blank lines on each side.
        (org-supertask-test-goto "Mover")
        (org-supertask-test-answers (funcall to "+Beta") (org-supertask-move))
        (should (equal (org-supertask-test-text "a.org")
                       (concat "* Tasks 2026\n\n** PROJ Alpha\n\n*** TODO Stays\n\n\n"
                               "** PROJ Beta\n\n*** TODO B1\n\n\n*** TODO Mover\n\nNotes of the mover.\n\n\n"
                               "** PROJ Empty\n")))))))

(ert-deftest org-supertask-test-panes-documented ()
  "The keys of the panes are in the help screen, the palette and the maps."
  (let ((help (mapconcat (lambda (l) (if (stringp l) l "")) (org-supertask--help-content 116) "\n")))
    (should (string-match-p "C-w h / C-w l" help))
    (should (string-match-p "clear the selection" help)))
  (dolist (cmd '(org-supertask-focus-sidebar org-supertask-focus-list org-supertask-focus-detail
                 org-supertask-clear-selection))
    (should (cl-find cmd org-supertask--palette-commands :key #'cadr)))
  (should (eq (lookup-key org-supertask-mode-map (kbd "C-w h")) #'org-supertask-focus-left))
  (should (eq (lookup-key org-supertask-mode-map (kbd "C-w C-l")) #'org-supertask-focus-right))
  (should (eq (lookup-key org-supertask-mode-map (kbd "fx")) #'org-supertask-clear-selection))
  (should (eq (lookup-key org-supertask-sidebar-mode-map (kbd "RET")) #'org-supertask-sidebar-select))
  (should (eq (lookup-key org-supertask-sidebar-mode-map "c") #'org-supertask-clear-selection))
  (should (eq (lookup-key org-supertask-detail-mode-map "j") #'org-supertask-detail-scroll-down))
  (when (featurep 'evil)
    (let ((side (evil-get-minor-mode-keymap 'normal 'org-supertask-sidebar-mode)))
      (should (eq (lookup-key side "j") #'org-supertask-sidebar-next))
      (should (eq (lookup-key side (kbd "C-u")) #'org-supertask-sidebar-half-page-up))
      (should-not (lookup-key side (kbd "C-p"))))))


;;;; Keys

(ert-deftest org-supertask-test-evil-keystrokes ()
  "Drive the dashboard with real Evil keystrokes."
  (skip-unless (featurep 'evil))
  (org-supertask-test-with-files '(("a.org" . "* Inbox\n** TODO Write report\n* PROJ Website\n** BUG Login broken\n"))
    (let ((was-on (bound-and-true-p evil-mode))
          (answers nil))
      (unwind-protect
          (cl-letf (((symbol-function 'read-from-minibuffer) (lambda (&rest _) (pop answers)))
                    ((symbol-function 'read-string) (lambda (&rest _) (pop answers)))
                    ((symbol-function 'y-or-n-p) (lambda (&rest _) t))
                    ((symbol-function 'read-char-choice) (lambda (&rest _) ?a))
                    ((symbol-function 'read-multiple-choice) (lambda (&rest _) '(?q "cancel"))))
            (evil-mode 1)
            (save-window-excursion
              (switch-to-buffer (org-supertask))
              (should (eq evil-state 'normal))
              (should (null cursor-type))
              (execute-kbd-macro (kbd "G g g x"))
              (should (string-match-p "\\*\\* DONE Write report\nCLOSED:" (org-supertask-test-text "a.org")))
              (execute-kbd-macro (kbd "u"))
              (should (string-match-p "\\*\\* TODO Write report\n" (org-supertask-test-text "a.org")))
              (execute-kbd-macro (kbd "G p x"))
              (should (string-match-p "\\*\\* FIXED \\[#A\\] Login broken" (org-supertask-test-text "a.org")))
              (execute-kbd-macro (kbd "u u"))
              (should (string-match-p "\\*\\* BUG Login broken\n\\'" (org-supertask-test-text "a.org")))
              (setq answers '("(B) Deploy hotfix due:2026-12-09@18:00 -- Coordinate with ops"))
              (execute-kbd-macro (kbd "a"))
              (setq answers '("Deploy the hotfix"))
              (execute-kbd-macro (kbd "c c"))
              (should (string-match-p "\\*\\* TODO \\[#B\\] Deploy the hotfix\nDEADLINE: <2026-12-09 [^ ]+ 18:00>\n\nCoordinate with ops\n\\'"
                                      (org-supertask-test-text "a.org")))
              (execute-kbd-macro (kbd "d d"))
              (should-not (string-match-p "hotfix" (org-supertask-test-text "a.org")))
              (execute-kbd-macro (kbd "u"))
              (should (string-match-p "hotfix" (org-supertask-test-text "a.org")))
              (execute-kbd-macro (kbd "g t g t"))
              (should (eq org-supertask--view 'states))
              (execute-kbd-macro (kbd "g T g T"))
              (should (eq org-supertask--view 'projects))
              ;; Multi-selection: v, move, then one key for all the lines.
              (execute-kbd-macro (kbd "g g v"))
              (should org-supertask-select-mode)
              (execute-kbd-macro (kbd "<escape>"))
              (should-not org-supertask--anchor)
              (execute-kbd-macro (kbd "g g v j j x"))
              (let ((text (org-supertask-test-text "a.org")))
                (should (string-match-p "\\*\\* DONE Write report" text))
                (should (string-match-p "\\*\\* FIXED Login broken" text))
                (should (string-match-p "\\* PROJ Website" text)))
              (execute-kbd-macro (kbd "u"))
              (execute-kbd-macro (kbd "g g v j d"))
              (should-not (string-match-p "Write report" (org-supertask-test-text "a.org")))
              (execute-kbd-macro (kbd "u"))
              ;; Panes: C-w h and C-w l; the other C-w keys stay Evil's.
              (should (eq (key-binding (kbd "C-w h")) #'org-supertask-focus-left))
              (should (eq (key-binding (kbd "C-w j")) #'evil-window-down))
              (should (eq (key-binding (kbd "C-w v")) #'evil-window-vsplit))
              (execute-kbd-macro (kbd "C-w h"))
              (should (eq org-supertask--focus 'sidebar))
              (should (eq (key-binding "j") #'org-supertask-sidebar-next))
              ;; The first project has the most open entries.
              (execute-kbd-macro (kbd "RET"))
              (should (equal org-supertask--filter "+Website"))
              (should-not (member "Write report" (org-supertask-test-titles)))
              (execute-kbd-macro (kbd "g g RET"))
              (should-not org-supertask--filter)
              (execute-kbd-macro (kbd "j RET c"))
              (should-not org-supertask--filter)
              (execute-kbd-macro (kbd "C-w l C-w l"))
              (should (eq org-supertask--focus 'detail))
              (should (eq (key-binding "j") #'org-supertask-detail-scroll-down))
              (execute-kbd-macro (kbd "<escape>"))
              (should (eq org-supertask--focus 'list))
              (should (eq (key-binding "j") #'org-supertask-next-line))
              ;; Help, palette and display keys.
              (execute-kbd-macro (kbd "? ?"))
              (should-not org-supertask--overlay)
              (execute-kbd-macro (kbd ": c y c l e SPC t h e m e RET"))
              (should (eq (org-supertask--theme-name) 'nord))
              (execute-kbd-macro (kbd "T S [ ]"))
              (should (eq (org-supertask--theme-name) 'dawn))
              (should (eq org-supertask--sort 'priority))
              (should (= (plist-get org-supertask--geo :lw) 140))
              ;; The point never leaves the selected line.
              (execute-kbd-macro (kbd "g g"))
              (execute-kbd-macro (kbd "w w w"))
              (should (equal (org-supertask-item-title (org-supertask--item-at-point)) "Write report"))))
        (unless was-on (evil-mode -1))))))

(ert-deftest org-supertask-test-keymap ()
  (should (eq (lookup-key org-supertask-mode-map (kbd "dd")) #'org-supertask-delete))
  (should (eq (lookup-key org-supertask-mode-map (kbd "Ci")) #'org-supertask-clock-in))
  (should (eq (lookup-key org-supertask-mode-map (kbd "x")) #'org-supertask-toggle-done))
  (should (equal (car-safe (cdr (assq ?d (cdr org-supertask-mode-map)))) "delete/remove…"))
  (should (eq (lookup-key org-supertask-mode-map (kbd "?")) #'org-supertask-help))
  (should (eq (lookup-key org-supertask-mode-map (kbd ":")) #'org-supertask-command-palette))
  (should (eq (lookup-key org-supertask-mode-map (kbd ",")) #'org-supertask-settings))
  (should (eq (lookup-key org-supertask-mode-map (kbd "C-u")) nil))
  (should (eq (lookup-key org-supertask-select-mode-map "d") #'org-supertask-delete))
  ;; Every command of the palette exists.
  (dolist (cmd org-supertask--palette-commands)
    (should (commandp (nth 1 cmd))))
  (should (eq (lookup-key org-supertask-form-mode-map (kbd "C-c C-c")) #'org-supertask-form-save))
  (when (featurep 'evil)
    (let ((aux (evil-get-auxiliary-keymap org-supertask-mode-map 'normal)))
      (should (eq (lookup-key aux "dd") #'org-supertask-delete))
      (should (eq (lookup-key aux "j") #'org-supertask-next-line))
      (should (eq (lookup-key aux "I") #'org-supertask-clock-in)))
    (should (eq (lookup-key (evil-get-auxiliary-keymap org-supertask-mode-map 'normal) "v")
                #'org-supertask-toggle-select))
    (should (eq (lookup-key (evil-get-auxiliary-keymap org-supertask-mode-map 'normal) (kbd "C-u"))
                #'org-supertask-half-page-up))
    (should (eq (lookup-key (evil-get-auxiliary-keymap org-supertask-form-mode-map 'normal) "ZZ")
                #'org-supertask-form-save))
    (should (eq (evil-initial-state 'org-supertask-mode) 'normal))))

(provide 'org-supertask-test)
;;; org-supertask-test.el ends here
