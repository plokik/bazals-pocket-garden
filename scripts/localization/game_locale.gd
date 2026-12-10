class_name GameLocale
extends RefCounted
## Device preference, independent of game progress, backups and new games.
const PREFERENCE_PATH := "user://language.cfg"
const CATALOG_PATHS := ["res://data/localization/en_core.json", "res://data/localization/en_ui.json", "res://data/localization/en_content.json", "res://data/localization/en_extra.json", "res://data/localization/en_articles.json"]
const EnglishTranslation := preload("res://scripts/localization/english_translation.gd")
static var language := "cs"
static var translation: Translation
static var initialized := false

static func initialize(detect_device := false) -> void:
	if translation == null:
		var catalog := {}
		for path in CATALOG_PATHS:
			if FileAccess.file_exists(path):
				var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
				if parsed is Dictionary:
					catalog.merge(parsed, true)
		translation = EnglishTranslation.new()
		translation.load_catalog(catalog)
		TranslationServer.add_translation(translation)
	if initialized and not detect_device:
		return
	initialized = true
	var config := ConfigFile.new()
	var preferred := "cs"
	if config.load(PREFERENCE_PATH) == OK:
		preferred = str(config.get_value("display", "language", "cs"))
	elif detect_device and not FileAccess.file_exists("user://how_to_grow_save.json") and not FileAccess.file_exists("user://how_to_grow_save.backup.json"):
		preferred = "cs" if OS.get_locale_language() in ["cs", "sk"] else "en"
	set_language(preferred, detect_device)

static func set_language(value: String, persist := true) -> Error:
	if translation == null:
		initialize()
	language = "en" if value == "en" else "cs"
	TranslationServer.set_locale(language)
	if persist:
		var config := ConfigFile.new()
		config.set_value("display", "language", language)
		return config.save(PREFERENCE_PATH)
	return OK

static func text(source: String) -> String:
	if language != "en":
		return source
	if translation == null:
		initialize()
	return translation.resolve(source)
