# TAG labels the output. FROM_TAG and TO_TAG select the comparison.
TAG ?=

.PHONY: release-notes
release-notes: ## creates release-notes/release-notes-{version}.md
	$(NO_ECHO)cmb release-notes $(if $(MODEL),--model "$(MODEL)") \
	  $(if $(DRYRUN),--dry-run) $(if $(MAX_TOKENS),--max-tokens "$(MAX_TOKENS)") \
	  $(if $(FROM_TAG),--from-tag "$(FROM_TAG)") $(if $(TO_TAG),--to-tag "$(TO_TAG)") \
	  $(if $(TAG),"$(TAG)")

.PHONY: change-log
change-log: ## creates a ChangeLog-M.m.r.tmp
	$(NO_ECHO)cmb change-log $(if $(MODEL),--model "$(MODEL)") \
	  $(if $(DRYRUN),--dry-run) $(if $(MAX_TOKENS),--max-tokens "$(MAX_TOKENS)") \
	  $(if $(FROM_TAG),--from-tag "$(FROM_TAG)") $(if $(TO_TAG),--to-tag "$(TO_TAG)") \
	  $(if $(TAG),"$(TAG)")

post-update::
	rm -f .includes/release-notes.mk .includes/change-log.mk
