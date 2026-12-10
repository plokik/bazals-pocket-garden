extends SceneTree
var checks := 0
var failures := 0

func _init() -> void:
	call_deferred("_run")

func verify(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error("LOCALIZATION: " + message)

func _sample(value: String, tokens: RegEx) -> String:
	var result := ""
	var cursor := 0
	for token: RegExMatch in tokens.search_all(value):
		result += value.substr(cursor, token.get_start() - cursor)
		var kind := token.get_string()
		result += "%" if kind == "%%" else ("Example" if kind.ends_with("s") else "42")
		cursor = token.get_end()
	return result + value.substr(cursor)

func _run() -> void:
	var profile_path := OS.get_user_data_dir().replace("\\", "/")
	verify(profile_path.contains("localization-") or profile_path.contains("test-appdata/"), "isolated QA profile required")
	if failures > 0:
		quit(1)
		return
	GameLocale.initialize()
	GameLocale.set_language("en", false)
	var tokens := RegEx.new()
	tokens.compile("%[-+0-9.*]*[sdif]|%%")
	var catalog := {}
	for path in GameLocale.CATALOG_PATHS:
		verify(FileAccess.file_exists(path), "catalog exists: " + path)
		if not FileAccess.file_exists(path): continue
		var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
		catalog.merge(data, true)
	for source: String in catalog:
		var expected := str(catalog[source])
		verify(GameLocale.text(source) == expected, "exact: " + source)
		if not tokens.search_all(source).is_empty():
			var sample := _sample(source, tokens)
			verify(GameLocale.text(sample) == _sample(expected, tokens), "formatted: " + sample + " -> " + GameLocale.text(sample) + " != " + _sample(expected, tokens))
	verify(GameLocale.text("Bazalka pravá") == "Sweet basil", "plant name")
	verify(GameLocale.text("BAZALKA PRAVÁ") == "SWEET BASIL", "uppercase plant name")
	verify(GameLocale.text("ÚROVEŇ 18") == "LEVEL 18", "numeric template")
	verify(GameLocale.text("MAPA\nDÍLNA") == "MAP\nWORKSHOP", "joined captions")
	verify(GameLocale.text("Zalít\n120 ml") == "Water\n120 ml", "painted watering caption")
	verify(GameLocale.text("Hnojit\n8×") == "Fertilize\n8×", "painted fertilizer caption")
	verify(GameLocale.text("6× Máta") == "6× Mint", "minigame goal name")
	var growing_line := "Roste · 93% · zbývá 26 min"
	var order_line := "ZAK. · RAJČE 0/2 · +14 M + 6 XP"
	var translated_lines := GameLocale.text(growing_line) + "\n" + GameLocale.text(order_line)
	verify(GameLocale.text(growing_line) == "Growing · 93% · 26 min left", "remaining time stays on its status line")
	verify(GameLocale.text(growing_line + "\n" + order_line) == translated_lines, "single-line template cannot move suffix past the order line")
	verify(GameLocale.text(growing_line + "\r\n" + order_line) == translated_lines, "Windows newlines preserve the same status boundaries")
	var article_translation := GameLocale.EnglishTranslation.new()
	article_translation.load_catalog({"Titulek %s\nObsah: %s\nKonec": "Title %s\nContent: %s\nEnd"})
	verify(article_translation.resolve("Titulek Test\nObsah: První\nDruhý\nKonec") == "Title Test\nContent: První\nDruhý\nEnd", "authored multiline templates preserve multiline content")
	verify(not GameLocale.text("Sada Květináčů je teď na úrovni 2.").contains("Květináčů"), "capitalized equipment")
	verify(not GameLocale.text("Poslední odměna: 3 mince").contains("Poslední"), "prefix ending with space")
	verify(GameLocale.text("ODMĚNA · 55 MINCÍ · 1× MÁTA") == "REWARD · 55 COINS · 1× MINT", "abbreviation cannot consume a plant name")
	verify(GameLocale.text("Artemis42") == "Artemis42", "unknown player name unchanged")
	verify(str(TranslationServer.translate("ROSTLINY")) == "PLANTS", "native Control translation service")
	verify(GameLocale.set_language("en") == OK, "save English preference")
	GameLocale.set_language("cs", false)
	verify(GameLocale.text("ÚROVEŇ 18") == "ÚROVEŇ 18", "Czech restored exactly")
	verify(str(TranslationServer.translate("ROSTLINY")) == "ROSTLINY", "native Czech has no English fallback")
	GameLocale.initialized = false
	GameLocale.initialize()
	verify(GameLocale.language == "en", "preference reload")
	GameLocale.set_language("invalid", false)
	verify(GameLocale.language == "cs", "unsupported locale falls back to Czech")
	var before := FileAccess.get_file_as_string("res://data/plants/basil.json")
	GameLocale.set_language("en", false)
	GameLocale.text("Bazalka pravá")
	verify(FileAccess.get_file_as_string("res://data/plants/basil.json") == before, "canonical plant profile unchanged")
	var session := GameSession.new(JSON.parse_string(before))
	session.coins = 123
	session.xp = 234
	GameLocale.set_language("cs", false)
	var saved_czech := session.to_dict()
	GameLocale.set_language("en", false)
	var saved_english := session.to_dict()
	saved_czech.erase("saved_at_unix")
	saved_english.erase("saved_at_unix")
	verify(saved_czech == saved_english, "switching language preserves the complete save payload")
	GameLocale.set_language("cs")
	print("LOCALIZATION_TESTS_%s=%d FAILURES=%d" % ["PASSED" if failures == 0 else "FAILED", checks, failures])
	quit(0 if failures == 0 else 1)
