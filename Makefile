# One-command entry points for the design prototype.
run:        ## Launch the menu bar app (variant D). Use VARIANT=E or VARIANT=F to start elsewhere.
	swift run Hard75 --variant $(or $(VARIANT),A)

snapshots:  ## Render all variants to snapshots/variant-*.png
	swift run Hard75 --snapshot snapshots

.PHONY: run snapshots
