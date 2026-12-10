extends RefCounted
## Exercise the live rack button through locale notifications, not rebuilt mocks.

const Fixture := preload("res://tests/grower_leaderboard_test.gd")
const MainFixture := preload("res://tests/compact_game_surfaces_test.gd")
const ModalFixture := preload("res://tests/compact_modal_layout_test.gd")
const SaveFiles := preload("res://tests/teahouse_integration_test.gd")


static func _frames(tree: SceneTree, count := 6) -> void:
	for frame in count: await tree.process_frame


static func _snapshot(session: GameSession) -> Dictionary:
	# to_dict stamps the live marker; observation must not cause a fake save change.
	var marker := session.saved_at_unix
	var result := session.to_dict().duplicate(true)
	result.erase("saved_at_unix")
	session.saved_at_unix = marker
	return result


static func _text_fits(button: Button, shown: String) -> bool:
	var font := button.get_theme_font("font")
	var font_size := button.get_theme_font_size("font_size")
	if font_size < 9 or font_size > 12: return false
	var text_size := font.get_multiline_string_size(shown, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
	for state in ["normal", "hover", "pressed", "disabled"]:
		var style := button.get_theme_stylebox(state)
		var available := button.size - style.get_minimum_size()
		if text_size.y > available.y + .01: return false
		for line in shown.split("\n"):
			if font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > available.x + .01: return false
	return true


static func _model(actions: bool, check: Callable) -> GameSession:
	var session := Fixture._session()
	if actions:
		session.coins = 1000
		var planted := true
		for index in 3: planted = session.plant_greenhouse_crop(index, "sweet_pepper" if index == 1 else "cherry_tomato") and planted
		var watered := session.perform_greenhouse_bed_action(1)
		session.greenhouse.advance(28800.0)
		var summary := session.get_greenhouse_attention_summary()
		check.call(planted and watered and summary.get("needs_water") == 2 and summary.get("ready") == 1 and summary.get("action_count") == 3, "Stojan lokalizace: skutečné záhony připraví dvě zálivky a jednu sklizeň")
	else:
		check.call(session.get_greenhouse_attention_summary().get("action_count") == 0, "Stojan lokalizace: prázdné záhony vytvoří původní jednořádkové tlačítko")
	return session


static func _case(tree: SceneTree, game: Control, viewport: SubViewport, dims: Vector2i, actions: bool, check: Callable) -> void:
	var session := _model(actions, check)
	GameLocale.set_language("cs", false)
	viewport.size = dims
	game._activate_session(session)
	game._apply_safe_area_rect(Rect2(Vector2.ZERO, Vector2(dims)), Vector2(dims), Vector2(dims))
	MainFixture._reset(game)
	game._refresh_ui()
	await _frames(tree)
	var button: Button = game.rack_greenhouse_button
	var original_rect := MainFixture._rect(button)
	var before := _snapshot(session)
	var marker := session.saved_at_unix
	var files := SaveFiles._files()
	var action_count := 3 if actions else 0
	var original_caption := "←  SKLENÍK\n3 AKCE" if actions else "←  SKLENÍK"
	for language in ["cs", "en", "cs"]:
		# Only change the public locale. Main's translation notification must refit it.
		GameLocale.set_language(language, false)
		await _frames(tree)
		var label := "Stojan %s %s / %d akcí" % [dims, language, action_count]
		var shown := button.atr(button.text)
		var expected := original_caption if language == "cs" else ("←  GREENHOUSE\n3 ACTIONS" if actions else "←  GREENHOUSE")
		var live_rect := MainFixture._rect(button)
		check.call(game.rack_greenhouse_button == button and button.is_visible_in_tree() and button.size.is_equal_approx(Vector2(124, 64)) and live_rect.is_equal_approx(original_rect) and Rect2(Vector2.ZERO, Vector2(dims)).grow(.5).encloses(live_rect), label + ": živé přepnutí zachová stejný Button, rozměry 124×64 i celou dotykovou plochu")
		check.call(button.text == original_caption and shown == expected and button.get_meta("greenhouse_action_count") == action_count and shown.split("\n").size() == (2 if actions else 1), label + ": celý skutečně zobrazovaný text včetně počtu akcí je správně přeložený a nezkrácený")
		var fits := _text_fits(button, shown)
		if not fits: print("RACK_LOCALE_TEXT_FIT=" + JSON.stringify({"canvas": dims, "language": language, "text": shown, "size": button.size, "font_size": button.get_theme_font_size("font_size"), "style_minimum": button.get_theme_stylebox("normal").get_minimum_size()}))
		check.call(fits and not "…" in shown and not "..." in shown, label + ": celý fontový text se vejde do stylových okrajů každého stavu bez ellipsis či ořezu")
		if language == "cs": check.call(button.get_theme_font_size("font_size") == 12, label + ": původní český font zůstává 12 px i po návratu z angličtiny")
		check.call(_snapshot(session) == before and session.saved_at_unix == marker and SaveFiles._files() == files, label + ": samotné přepnutí jazyka nemění session, nastavení ani uložené bajty")
		if language == "en":
			await ModalFixture._click(tree, viewport, button)
			await _frames(tree)
			check.call(game.garden_location_id == "greenhouse_exterior" and game.greenhouse_entrance_panel.is_visible_in_tree() and not game.greenhouse_panel.visible, label + ": skutečný klik na anglické tlačítko otevře původní exteriér skleníku")
			game._open_rack_location()
			await _frames(tree)
			check.call(button.is_visible_in_tree() and _snapshot(session) == before and session.saved_at_unix == marker and SaveFiles._files() == files, label + ": návrat na stojan zachová tentýž prvek, celý model i save")


static func run(tree: SceneTree, check: Callable) -> void:
	var language := GameLocale.language
	var files := SaveFiles._files()
	var preference: Variant = FileAccess.get_file_as_bytes(GameLocale.PREFERENCE_PATH) if FileAccess.file_exists(GameLocale.PREFERENCE_PATH) else null
	var globals := {"blocked": SaveManager.writes_blocked, "status": SaveManager.last_load_status, "message": SaveManager.last_load_message, "saved": SaveManager.last_successful_save_unix, "error": SaveManager.last_save_error_message, "offline": SaveManager.last_load_offline_seconds_applied}
	SaveManager.writes_blocked = false
	check.call(SaveManager.save_session(Fixture._session()), "Stojan lokalizace: skutečný Main dostane izolovanou platnou hru")
	var viewport := SubViewport.new()
	viewport.size = Vector2i(432, 768)
	viewport.handle_input_locally = true
	tree.root.add_child(viewport)
	var game = load("res://main.tscn").instantiate()
	viewport.add_child(game)
	await _frames(tree, 8)
	game.set_process(false)
	game.is_garden_handover_active = false
	game.return_to_herbarium_after_handover = false
	game.garden_handover_presenter.reset()
	game._apply_normal_guide_mode()
	for dims: Vector2i in [Vector2i(432, 768), Vector2i(432, 960), Vector2i(360, 640)]:
		for actions in [false, true]: await _case(tree, game, viewport, dims, actions, check)
	viewport.queue_free()
	await _frames(tree)
	GameLocale.set_language(language, false)
	var preference_after: Variant = FileAccess.get_file_as_bytes(GameLocale.PREFERENCE_PATH) if FileAccess.file_exists(GameLocale.PREFERENCE_PATH) else null
	check.call(preference_after == preference, "Stojan lokalizace: nepersistentní přepínání zachová jazykový soubor uživatele")
	SaveFiles._restore_files(files)
	SaveManager.writes_blocked = globals.blocked
	SaveManager.last_load_status = globals.status
	SaveManager.last_load_message = globals.message
	SaveManager.last_successful_save_unix = globals.saved
	SaveManager.last_save_error_message = globals.error
	SaveManager.last_load_offline_seconds_applied = globals.offline
