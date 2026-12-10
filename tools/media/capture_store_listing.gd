extends "res://tools/media/record_trailer_20261019.gd"
## Store evidence from production views, never the player's profile.
## APPDATA must contain store-review-20261029. No crop, rescale or added overlays.
const STORE_SIZE := Vector2i(1080, 1920)
const STORE_LOGICAL_SIZE := Vector2i(432, 768)
const PROFILE_GUARD := "store-review-20261029"
var store_language := "cs"
var store_shots: Array[Dictionary] = []
var store_started := 0
var capture_view: SubViewport


func _init() -> void:
	var app_data := OS.get_environment("APPDATA").replace("\\", "/").to_lower()
	var user_data := OS.get_user_data_dir().replace("\\", "/").to_lower()
	output_directory = _read_output_directory()
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--language="): store_language = argument.trim_prefix("--language=")
	if not app_data.contains(PROFILE_GUARD) or not user_data.contains(PROFILE_GUARD):
		push_error("STORE_CAPTURE_REFUSES_PLAYER_PROFILE")
		quit(2)
		return
	if not store_language in ["cs", "en"] or not output_directory.is_absolute_path():
		push_error("STORE_CAPTURE_REQUIRES_LANGUAGE_AND_ABSOLUTE_OUTPUT")
		quit(2)
		return
	if DirAccess.make_dir_recursive_absolute(output_directory) != OK:
		quit(2)
		return
	store_started = Time.get_ticks_msec()
	call_deferred("_capture")


func _process(delta: float) -> bool:
	clock += delta
	if store_started > 0 and Time.get_ticks_msec() - store_started > 150000:
		push_error("STORE_CAPTURE_TIMEOUT")
		quit(3)
	return false


func _capture() -> void:
	root.size = STORE_LOGICAL_SIZE
	root.content_scale_size = STORE_LOGICAL_SIZE
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	# Render at the requested pixel resolution independently of desktop window limits.
	capture_view = SubViewport.new()
	capture_view.size = STORE_SIZE
	capture_view.size_2d_override = STORE_LOGICAL_SIZE
	capture_view.size_2d_override_stretch = true
	capture_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(capture_view)
	seed(29102026)
	assert(GameLocale.set_language(store_language, true) == OK)
	_prepare_save()
	game = load("res://main.tscn").instantiate()
	capture_view.add_child(game)
	await _wait(0.8)
	game._apply_safe_area_rect(Rect2(Vector2.ZERO, Vector2(STORE_SIZE)), Vector2(STORE_SIZE), Vector2(STORE_LOGICAL_SIZE))
	game._close_return_summary()
	game._set_guide_modal_open(false, false)
	game.session.guided_tutorial_enabled = false
	game.session.journey_step = GameSession.JourneyStep.COMPLETE
	game.audio_haptics.apply_settings(false, false, false, 0.4, 0.8)
	game.level_progression_tree_view.set_debug_level_preview_enabled(false)
	game._open_rack_location()
	await _store_shot("01-garden")
	game._open_plant_detail(1)
	await _store_shot("02-care")
	game._open_greenhouse()
	game._enter_greenhouse()
	await _wait(1.5)
	assert(game.garden_location_id == "greenhouse")
	await _store_shot("03-greenhouse")
	game._open_teahouse()
	assert(game.teahouse_hub.active and game.teahouse_hub.page == "map")
	await _store_shot("04-map")
	await _store_press(game.teahouse_hub.buttons.level_1)
	assert(game.teahouse_hub.overlay == "level")
	await _store_press(game.teahouse_hub.buttons.start)
	assert(game.teahouse_open)
	var view: Control = game.teahouse_modal.view
	assert(view.model.phase == "matching")
	await _store_shot("05-matching")
	for turn in range(30):
		if view.model.phase != "matching": break
		var chain: Array[int] = view.find_needed_chain()
		assert(chain.size() == 3)
		_store_mouse(_store_cell(view, chain[0]), true)
		await _wait(0.08)
		for index in range(1, chain.size()):
			await _store_drag(_store_cell(view, chain[index - 1]), _store_cell(view, chain[index]))
		_store_mouse(_store_cell(view, chain[-1]), false)
		while view.busy: await process_frame
		await _wait(0.35)
	assert(view.model.phase == "pouring")
	await _store_shot("06-pouring")
	var pour_point: Vector2 = view.pour_button.get_global_rect().get_center()
	_store_mouse(pour_point, true)
	while view.fill < 0.71: await process_frame
	_store_mouse(pour_point, false)
	while view.model.phase != "result": await process_frame
	await _wait(1.0)
	await _store_press(view.next_button)
	assert(game.teahouse_hub.overlay == "result")
	assert(game.session.teahouse_progress.reward_claimed[0])
	await _store_press(game.teahouse_hub.buttons["return"])
	await _store_press(game.teahouse_hub.buttons.workshop)
	assert(game.player_room_view.is_visible_in_tree())
	# Select a real idle pose for the already present cat; no new art or scale.
	var cat = game.garden_cat_companion
	cat.rng.seed = 42
	cat.offstage = false
	cat.rest_in_bed = false
	cat.cat_position = cat._home_position()
	cat._enter_pose("sleep", 12.0)
	await _store_shot("07-workshop")
	await _store_press(game.teahouse_hub.buttons.back)
	game._open_rack_location()
	game._start_garden_handover(true)
	assert(game.is_garden_handover_active and game.dialog_open)
	await _store_shot("08-professor")
	assert(store_shots.size() == 8)
	var report := {"language": store_language, "pixel_size": [STORE_SIZE.x, STORE_SIZE.y], "logical_size": [STORE_LOGICAL_SIZE.x, STORE_LOGICAL_SIZE.y], "profile": OS.get_user_data_dir(), "profile_kind": "isolated prepared demonstration, not a fresh-player progression record", "source": "current main.tscn and production controllers", "device": "Godot desktop compatibility renderer; not Android capture", "image_processing": "RGB8 encoding only, no crop, resize, compositing or extra text", "minigame_completed_through_input": true, "screenshots": store_shots}
	FileAccess.open(output_directory.path_join("capture.json"), FileAccess.WRITE).store_string(JSON.stringify(report, "\t"))
	print("STORE_CAPTURE_PASSED=8 LANGUAGE=" + store_language)
	game.queue_free()
	await process_frame
	await process_frame
	quit(0)


func _store_shot(id: String) -> void:
	await _wait(1.1)
	await RenderingServer.frame_post_draw
	var captured_image := capture_view.get_texture().get_image()
	assert(captured_image.get_size() == STORE_SIZE)
	captured_image.convert(Image.FORMAT_RGB8)
	assert(captured_image.save_png(output_directory.path_join(id + ".png")) == OK)
	var control_geometry: Array[Dictionary] = []
	_store_geometry(game, control_geometry)
	store_shots.append({"id": id, "language": GameLocale.language, "coins": game.session.coins, "logical_rect": str(game.get_rect()), "controls": control_geometry})
	print("STORE_SCREEN=" + store_language + "/" + id)


func _store_geometry(node: Node, rows: Array[Dictionary]) -> void:
	if node is Control and not node.is_visible_in_tree(): return
	if node is Button:
		var rect: Rect2 = node.get_global_rect()
		rows.append({"path": str(node.get_path()), "text": GameLocale.text(node.text), "rect": [rect.position.x, rect.position.y, rect.size.x, rect.size.y]})
	for child in node.get_children(): _store_geometry(child, rows)


func _store_press(button: Button) -> void:
	assert(button.is_visible_in_tree() and not button.disabled)
	var point := button.get_global_rect().get_center()
	_store_mouse(point, true)
	await _wait(0.1)
	_store_mouse(point, false)
	await _wait(0.5)


func _store_mouse(point: Vector2, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.position = point
	event.global_position = point
	event.button_index = MOUSE_BUTTON_LEFT
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	event.pressed = pressed
	capture_view.push_input(event, true)


func _store_drag(from: Vector2, to: Vector2) -> void:
	for step in range(1, 9):
		var event := InputEventMouseMotion.new()
		event.position = from.lerp(to, step / 8.0)
		event.global_position = event.position
		event.button_mask = MOUSE_BUTTON_MASK_LEFT
		capture_view.push_input(event, true)
		await _wait(0.025)


func _store_cell(view: Control, index: int) -> Vector2:
	return view.get_global_transform_with_canvas() * (view.origin + view._center(index) * view.zoom)
