extends RefCounted
## Real Controls and Main navigation. All game files and globals are restored.

const SettingsView := preload("res://scripts/ui/player_settings_modal_view.gd")
const AboutView := preload("res://scripts/ui/about_licenses_view.gd")
const ModalFixture := preload("res://tests/compact_modal_layout_test.gd")
const GameFixture := preload("res://tests/grower_leaderboard_test.gd")
const MainFixture := preload("res://tests/compact_game_surfaces_test.gd")
const SaveFiles := preload("res://tests/teahouse_integration_test.gd")


static func run(tree: SceneTree, check: Callable) -> void:
	var previous_language := GameLocale.language
	var files := SaveFiles._files()
	var preference: Variant = FileAccess.get_file_as_bytes(GameLocale.PREFERENCE_PATH) if FileAccess.file_exists(GameLocale.PREFERENCE_PATH) else null
	for dims: Vector2i in [Vector2i(360, 640), Vector2i(432, 960)]:
		var geometry := {}
		for language in ["cs", "en"]:
			GameLocale.set_language(language, false)
			await _settings_flow(tree, check, dims, geometry, language == "cs" and dims.x == 360)
	await _main_flow(tree, check)
	GameLocale.set_language(previous_language, false)
	var preference_after: Variant = FileAccess.get_file_as_bytes(GameLocale.PREFERENCE_PATH) if FileAccess.file_exists(GameLocale.PREFERENCE_PATH) else null
	check.call(SaveFiles._files() == files and preference_after == preference, "Licence: celý průchod zachová uložené bajty hry i jazykovou předvolbu")


static func _frames(tree: SceneTree, count := 8) -> void:
	for frame in count: await tree.process_frame


static func _rect(control: Control) -> Rect2:
	return control.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, control.size)


static func _entry(view: Control, id: String) -> Button:
	for button: Button in view.entry_buttons:
		if button.get_meta("license_entry", "") == id: return button
	return null


static func _settings_values(view) -> Array:
	return [view.settings_music_button.button_pressed, view.settings_sfx_button.button_pressed,
		view.settings_haptics_button.button_pressed, view.settings_motion_button.button_pressed,
		view.settings_music_slider.value, view.settings_sfx_slider.value, GameLocale.language]


static func _geometry(view: Control, bounds: Rect2, geometry: Dictionary, key: String, check: Callable, controls: Array = []) -> void:
	var back_rect := _rect(view.back)
	var content: Control = view.document if view.document.visible else view.list_scroll
	check.call(view.back.is_visible_in_tree() and not view.back.disabled and back_rect.size.y >= 48 and bounds.grow(.5).encloses(back_rect), key + ": celé pevné Zpět zůstává dostupné")
	check.call(_rect(content).end.y <= back_rect.position.y - 10 and content.size.y >= 64, key + ": obsah má vlastní posuvnou plochu nad pevným Zpět")
	var rects: Array[Rect2] = [back_rect]
	if view.list_scroll.visible:
		for button: Button in view.entry_buttons: rects.append(_rect(button))
	for button: Button in controls:
		check.call(button.size.y >= 48 and ModalFixture._visible_area(button).grow(.5).encloses(_rect(button)), key + ": dotykový cíl je celý dosažitelný")
	if GameLocale.language == "cs":
		geometry[key] = rects
	else:
		var same: bool = geometry.has(key) and geometry[key].size() == rects.size()
		if same:
			for index in rects.size():
				if not rects[index].is_equal_approx(geometry[key][index]): same = false
		check.call(same, key + ": čeština a angličtina mají shodnou geometrii tlačítek")


static func _expected_text(item: Dictionary) -> String:
	var result := str(item.get("body", ""))
	var path := str(item.get("text_path", ""))
	if not path.is_empty() and FileAccess.file_exists(path): result += "\n\n" + FileAccess.get_file_as_string(path)
	return result


static func _catalog(view: Control, check: Callable) -> void:
	var raw: Variant = JSON.parse_string(FileAccess.get_file_as_string(AboutView.CATALOG))
	check.call(raw is Dictionary and raw.get("schema_version") == 1, "Licence: přibalený skutečný katalog má podporované schéma")
	if not raw is Dictionary: return
	var documented: Array[Dictionary] = []
	for item: Dictionary in raw.get("sections", []):
		if item.get("status", "") == "documented": documented.append(item)
	check.call(not documented.is_empty() and view.sections == documented, "Licence: runtime zpřístupní všechny skutečné dokumentované položky katalogu")
	var ids := {}
	for item: Dictionary in documented:
		var id := str(item.get("id", ""))
		var path := str(item.get("text_path", ""))
		check.call(not id.is_empty() and not ids.has(id) and AboutView.CATEGORY_TITLES.has(str(item.get("category", ""))), "Licence %s: jednoznačná položka má dostupnou kategorii" % id)
		ids[id] = true
		check.call(not path.is_empty() and FileAccess.file_exists(path) and not FileAccess.get_file_as_string(path).strip_edges().is_empty(), "Licence %s: úplný právní text existuje lokálně" % id)
		view.show_notice(id)
		var expected := _expected_text(item)
		# RichTextLabel normalizes CRLF for display; its source must retain every byte.
		check.call(view.page == "document" and view.section_id == id and view.document.text == expected and view.document.get_parsed_text() == expected.replace("\r\n", "\n"), "Licence %s: skutečný dokument obsahuje celý původní text bez zkrácení či markup transformace" % id)
	view.show_home()


static func _settings_flow(tree: SceneTree, check: Callable, dims: Vector2i, geometry: Dictionary, verify_catalog: bool) -> void:
	var state := ModalFixture._fixture(tree, {"size": dims, "insets": Vector2.ZERO})
	var record := func(action: String) -> void: state.calls.append(action)
	var factory := func(title: String, callback: Callable) -> Button: return ModalFixture._button_factory(state, title, callback)
	var settings := SettingsView.new(factory,
		func(_value: bool) -> void: record.call("music"), func(_value: bool) -> void: record.call("sfx"),
		func(_value: bool) -> void: record.call("haptics"), func(_value: bool) -> void: record.call("motion"),
		func(_value: float) -> void: record.call("music_volume"), func(_value: float) -> void: record.call("sfx_volume"),
		record.bind("backup"), record.bind("close"))
	state.host.add_child(settings.root)
	settings.root.show()
	settings.settings_music_button.set_pressed_no_signal(true)
	settings.settings_sfx_button.set_pressed_no_signal(false)
	settings.settings_haptics_button.set_pressed_no_signal(true)
	settings.settings_motion_button.set_pressed_no_signal(true)
	settings.settings_music_slider.set_value_no_signal(35)
	settings.settings_sfx_slider.set_value_no_signal(75)
	await _frames(tree)
	var before := _settings_values(settings)
	var files := SaveFiles._files()
	var launcher := ModalFixture._find_button(settings.root, "O HŘE A LICENCE")
	settings._content_scroll.ensure_control_visible(launcher)
	await _frames(tree)
	check.call(launcher != null and ModalFixture._visible_area(launcher).grow(.5).encloses(_rect(launcher)), "Licence %s %s: launcher je celý dosažitelný v nastavení" % [dims, GameLocale.language])
	await ModalFixture._click(tree, state.viewport, launcher)
	await _frames(tree)
	var view: Control = settings.about_view
	check.call(is_instance_valid(view) and view.is_visible_in_tree() and not settings._card.visible and view.page == "home", "Licence: skutečné tlačítko v nastavení otevře rozcestník uvnitř modálního dialogu")
	if not is_instance_valid(view):
		state.viewport.queue_free()
		await _frames(tree)
		return
	if verify_catalog:
		_catalog(view, check)
		await _frames(tree)
	var category_button := _entry(view, "category_android")
	check.call(category_button != null, "Licence: reálné knihovny Androidu jsou dostupné z rozcestníku")
	if category_button == null:
		state.viewport.queue_free()
		await _frames(tree)
		return
	_geometry(view, state.bounds, geometry, "home", check, [category_button])
	await ModalFixture._click(tree, state.viewport, category_button)
	await _frames(tree)
	check.call(view.page == "category" and view.category == "android" and view.search.visible, "Licence: skutečný výběr kategorie otevře seznam knihoven")
	var last: Button = view.entry_buttons.back()
	view.list_scroll.ensure_control_visible(last)
	await _frames(tree)
	check.call(view.list_scroll.scroll_vertical > 0, "Licence: dlouhý skutečný seznam dovolí dosáhnout poslední knihovny posunem")
	_geometry(view, state.bounds, geometry, "category", check, [last])
	var last_id := str(last.get_meta("license_entry"))
	await ModalFixture._click(tree, state.viewport, last)
	await _frames(tree)
	check.call(view.page == "document" and view.section_id == last_id and view.document.visible, "Licence: skutečné poslední tlačítko otevře odpovídající úplný dokument")
	_geometry(view, state.bounds, geometry, "document", check)
	var back_before := _rect(view.back)
	var bar: VScrollBar = view.document.get_v_scroll_bar()
	check.call(bar.max_value > bar.page + 1, "Licence: úplný skutečný právní text přesahuje okno a má aktivní scroll")
	await GameFixture._wheel(tree, state.viewport, _rect(view.document).get_center())
	check.call(bar.value > 0 and _rect(view.back).is_equal_approx(back_before), "Licence: skutečné kolečko posune právní text a Zpět zůstane pevné")
	bar.value = bar.max_value
	await _frames(tree)
	check.call(bar.value + bar.page >= bar.max_value - 1, "Licence: lze dosáhnout úplného konce lokálního právního textu")
	await ModalFixture._click(tree, state.viewport, view.back)
	await _frames(tree)
	check.call(view.page == "category" and view.category == "android" and view.list_scroll.scroll_vertical > 0, "Licence: Zpět z dokumentu obnoví kategorii i její posun")
	await ModalFixture._click(tree, state.viewport, view.back)
	await _frames(tree)
	check.call(view.page == "home", "Licence: druhé skutečné Zpět vrátí rozcestník")
	await ModalFixture._click(tree, state.viewport, view.back)
	await _frames(tree)
	check.call(not view.visible and settings._card.is_visible_in_tree() and not settings.handle_back(), "Licence: třetí Zpět obnoví původní nastavení a přestane zachytávat další návrat")
	check.call(state.calls.is_empty() and before == _settings_values(settings) and files == SaveFiles._files(), "Licence: otevření, posun a návraty nezavolají žádný callback nastavení ani nezmění hodnoty či save")
	await ModalFixture._click(tree, state.viewport, launcher)
	await _frames(tree)
	check.call(settings.about_view == view and view.page == "home" and view.visible, "Licence: opakované otevření použije stejný dialog na rozcestníku")
	await _plaintext(tree, check, state, view)
	settings.root.hide()
	settings.root.show()
	await _frames(tree)
	check.call(not view.visible and settings._card.visible and state.calls.is_empty() and before == _settings_values(settings), "Licence: skrytí a znovuotevření nastavení zruší vnořenou stránku bez vedlejší akce")
	state.viewport.queue_free()
	await _frames(tree)


static func _plaintext(tree: SceneTree, check: Callable, state: Dictionary, view: Control) -> void:
	var literal := "[b]ZPĚT[/b]\n[url=https://example.invalid]literal[/url]\n[img]res://example.png[/img]\nO HŘE A LICENCE"
	view.sections.append({"id": "test-literal-notice", "title": "ZPĚT", "category": "fonts", "status": "documented", "body": literal, "text_path": ""})
	await ModalFixture._click(tree, state.viewport, _entry(view, "category_fonts"))
	await _frames(tree)
	await ModalFixture._click(tree, state.viewport, _entry(view, "test-literal-notice"))
	await _frames(tree)
	check.call(view.page == "document" and view.document.text == literal and view.document.get_parsed_text() == literal and not view.document.bbcode_enabled, "Licence: lokální text zachová doslovné BBCode značky i URL místo jejich zpracování")
	check.call(view.document.auto_translate_mode == Node.AUTO_TRANSLATE_MODE_DISABLED and view.document.atr("ZPĚT") == "ZPĚT", "Licence: původní text nepodléhá českému ani anglickému překladači")
	check.call(view.title.text == "ZPĚT" and view.title.atr("ZPĚT") == "ZPĚT", "Licence: název dokumentu zůstává v původním znění")
	if GameLocale.language == "en": check.call(GameLocale.text("ZPĚT") != "ZPĚT", "Licence: ochrana původního textu platí při skutečně aktivním anglickém překladu")


static func _main_flow(tree: SceneTree, check: Callable) -> void:
	var files := SaveFiles._files()
	var globals := {"blocked": SaveManager.writes_blocked, "status": SaveManager.last_load_status, "message": SaveManager.last_load_message, "saved": SaveManager.last_successful_save_unix, "error": SaveManager.last_save_error_message, "offline": SaveManager.last_load_offline_seconds_applied}
	SaveManager.writes_blocked = false
	var session := GameFixture._session()
	check.call(SaveManager.save_session(session), "Licence Main: připravená izolovaná platná hra")
	var viewport := SubViewport.new()
	viewport.size = Vector2i(360, 640)
	viewport.handle_input_locally = true
	tree.root.add_child(viewport)
	var game = load("res://main.tscn").instantiate()
	viewport.add_child(game)
	await _frames(tree)
	game.set_process(false)
	game.is_garden_handover_active = false
	game.return_to_herbarium_after_handover = false
	game.garden_handover_presenter.reset()
	game._apply_normal_guide_mode()
	MainFixture._reset(game)
	game._activate_session(session)
	game._set_settings_modal_open(true)
	await _frames(tree)
	var before := MainFixture._capture(session)
	var controller = game.settings_modal.get_meta("settings_layout_controller")
	var launcher := ModalFixture._find_button(game.settings_modal, "O HŘE A LICENCE")
	controller._content_scroll.ensure_control_visible(launcher)
	await _frames(tree)
	await ModalFixture._click(tree, viewport, launcher)
	await _frames(tree)
	var view: Control = controller.about_view
	check.call(is_instance_valid(view) and view.visible and game.settings_modal_open, "Licence Main: skutečný launcher otevře licenci při zachování nastavení a modální ochrany")
	if is_instance_valid(view):
		await ModalFixture._click(tree, viewport, _entry(view, "category_engine"))
		await _frames(tree)
		await ModalFixture._click(tree, viewport, _entry(view, "godot-engine"))
		await _frames(tree)
		check.call(view.page == "document" and view.section_id == "godot-engine", "Licence Main: skutečné kategorie a dokument fungují uvnitř hry")
		for expected in ["category", "home", "settings", "closed"]:
			game._close_settings_modal()
			await _frames(tree)
			var matches: bool = view.page == expected and view.visible and game.settings_modal_open
			if expected == "settings": matches = not view.visible and controller._card.visible and game.settings_modal_open
			if expected == "closed": matches = not game.settings_modal_open and not game.settings_modal.visible
			check.call(matches, "Licence Main: systémový návrat postupuje po jedné úrovni na %s" % expected)
		check.call(MainFixture._same(session, before), "Licence Main: průchod a systémové návraty nemění profil, nastavení, peníze, postup ani uložené bajty")
	viewport.queue_free()
	await _frames(tree)
	SaveFiles._restore_files(files)
	SaveManager.writes_blocked = globals.blocked
	SaveManager.last_load_status = globals.status
	SaveManager.last_load_message = globals.message
	SaveManager.last_successful_save_unix = globals.saved
	SaveManager.last_save_error_message = globals.error
	SaveManager.last_load_offline_seconds_applied = globals.offline
