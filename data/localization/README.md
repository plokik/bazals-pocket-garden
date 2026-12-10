# Czech and English

The game uses Czech authored text as message IDs. English catalogs only change
presentation; plant IDs, rewards, order records, simulation state and saves stay
canonical. Unknown strings fall back to their original text. Add new player copy
to the appropriate `en_*.json` catalog, preserving printf tokens, BBCode and URLs.

`GameLocale` registers a Godot Translation for native Labels, Buttons and rich
text. Custom paint and font measurement call `GameLocale.text()` at the same
boundary. The resolver supports already formatted legacy messages, known saved
order/reward captions, case variants and joined lines. Bounded phrase batches
avoid PCRE size limits; cached results are limited to 4096 strings.

Language is a device display preference in `user://language.cfg`, independent
of the game save, backups and New Game. Existing installs remain Czech until
the player chooses English. Fresh installs use Czech for Czech/Slovak devices
and English otherwise. Settings offers both named choices; the loading screen
also has a bilingual switch. A restart is not required. Czech is the engine
fallback locale, so switching back cannot retain English through Godot's
default English fallback.

Android reminders receive localized text and store the chosen language for
notification-channel names and reboot fallbacks. The game's music and sound
effects remain unchanged; this feature adds text localization, not voice acting.

Run `tools/run_tests.ps1` for the existing full regression plus the English/Czech
catalog, formatted-message, persistence and save-integrity tests. Run the
project validation skill for unchanged Czech visual references. The English
screen driver is `tools/capture_localization.gd`; it refuses the player's real
profile and accepts `--compact` for 360×800 alongside 432×960.
