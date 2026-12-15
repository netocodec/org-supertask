EMACS ?= emacs
STRAIGHT ?= $(HOME)/.config/emacs/.local/straight/build-30.2
LOAD = -L $(STRAIGHT)/org -L $(STRAIGHT)/evil -L $(STRAIGHT)/goto-chg -L .

.PHONY: test test-builtin compile clean

test:
	$(EMACS) -Q --batch $(LOAD) --eval "(require 'evil)" \
	  -l test/org-supertask-test.el -f ert-run-tests-batch-and-exit

test-builtin:
	$(EMACS) -Q --batch -L . -l test/org-supertask-test.el -f ert-run-tests-batch-and-exit

compile:
	$(EMACS) -Q --batch $(LOAD) -f batch-byte-compile org-supertask.el
	rm -f org-supertask.elc

clean:
	rm -f *.elc test/*.elc
