run:        ## Launch the menu bar app
	swift run Hard75

snapshots:  ## Render the popover to snapshots/*.png
	swift run Hard75 --snapshot snapshots

.PHONY: run snapshots
