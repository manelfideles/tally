run:          ## Run from source (debug)
	swift run Tally

app:          ## Build build/Tally.app (release, with icon)
	./scripts/bundle.sh

install: app  ## Copy Tally.app to ~/Applications
	mkdir -p ~/Applications && rm -rf ~/Applications/Tally.app && cp -R build/Tally.app ~/Applications/
	@echo "installed ~/Applications/Tally.app"

selftest:     ## Check save/load, photo compression, habit edits, start over
	swift run Tally --selftest

screenshots:  ## Render README screenshots to docs/screenshots/
	swift run Tally --screenshots docs/screenshots

.PHONY: run app install selftest screenshots
