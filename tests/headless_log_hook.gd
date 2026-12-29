extends GutHookScript

# GUT's command line builds its GUI with or without a display, and the GUI's
# printer lays every log line into a RichTextLabel: 9 to 17 KB a passed assert
# (measured on 50,000 of them), which over a tier's hundreds of thousands of
# asserts is more memory than a CI runner has.


func run() -> void:
	if GutUtils.is_headless():
		gut.logger.disable_printer("gui", true)
