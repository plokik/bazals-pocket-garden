extends "res://tools/media/capture_teahouse_campaign.gd"
## Actual production views and mouse input, restricted to a disposable review profile.
## -- --output-dir=<absolute path> --language=en|cs [--compact]
## APPDATA and user:// must both contain sage-teahouse-20261028 before any save write.

const PROFILE_MARKER := "sage-teahouse-20261028"
const BoldFont := preload("res://assets/fonts/Poppins-ExtraBold.ttf")
const BodyFont := preload("res://assets/fonts/Poppins-SemiBold.ttf")
const LevelDefinitions := preload("res://scripts/teahouse/tea_levels.gd")
var language := "cs"
var dimensions := Vector2i(432, 960)
var started_msec := 0
var failed := false
var output_ready := false
var failure := ""
var checks: Array[Dictionary] = []
var text_audit: Dictionary = {}
var input_actions: Array[Dictionary] = []
var active_capture := "startup"
var audit_root: Control
var draw_source: Control
var coins_before := 0


func _process(delta: float) -> bool:
	clock += delta
	if started_msec > 0 and not failed and Time.get_ticks_msec() - started_msec > 180000:
		_fail("Capture exceeded the 180 second watchdog at " + active_capture, 9)
	return false


func _run() -> void:
	started_msec = Time.get_ticks_msec()
	var args := OS.get_cmdline_user_args()
	for index in range(args.size()):
		var argument := args[index]
		if argument == "--compact": dimensions = Vector2i(360, 800)
		elif argument.begins_with("--language="): language = argument.trim_prefix("--language=")
		elif argument.begins_with("--output-dir="): output = argument.trim_prefix("--output-dir=")
		elif argument == "--output-dir" and index + 1 < args.size(): output = args[index + 1]
		elif argument == "--language" and index + 1 < args.size(): language = args[index + 1]
	var app_data := OS.get_environment("APPDATA").replace("\\", "/").to_lower()
	var user_data := OS.get_user_data_dir().replace("\\", "/").to_lower()
	if not _expect(app_data.contains(PROFILE_MARKER) and user_data.contains(PROFILE_MARKER), "isolated_APPDATA_and_user_data", 2): return
	if not _expect(language in ["en", "cs"], "supported_language", 2): return
	if not _expect(not output.is_empty() and output.is_absolute_path(), "absolute_output_directory", 2): return
	if not _expect(DirAccess.make_dir_recursive_absolute(output) == OK, "create_output_directory", 2): return
	output_ready = true
	root.size = dimensions
	root.content_scale_size = dimensions
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	if not _expect(GameLocale.set_language(language, true) == OK, "save_isolated_language", 2): return
	var catalog: Dictionary = preload("res://scripts/plant_catalog_repository.gd").new().load_catalog()
	var demo := GameSession.new(catalog)
	demo.intro_completed = true
	demo.journey_completed = true
	demo.journey_reward_claimed = true
	demo.journey_step = GameSession.JourneyStep.COMPLETE
	demo.guided_tutorial_enabled = false
	demo.xp = 400
	demo.sfx_enabled = false
	demo.music_enabled = false
	if not _expect(SaveManager.save_session(demo), "save_disposable_demo", 2): return
	game = load("res://main.tscn").instantiate()
	root.add_child(game)
	await _wait(0.8)
	game._apply_safe_area_rect(Rect2(Vector2.ZERO, Vector2(dimensions)), Vector2(dimensions), Vector2(dimensions))
	game._close_return_summary()
	game._set_guide_modal_open(false, false)
	game.audio_haptics.apply_settings(false, false, false, 0.4, 0.8)
	if not _expect(GameLocale.language == language, "requested_language_active"): return
	coins_before = game.session.coins
	game._open_teahouse()
	if not await _until(func(): return game.teahouse_hub.active and game.teahouse_hub.page == "map", "map_open"): return
	if not await _shot("01-map", game.teahouse_hub, game.teahouse_hub): return
	if not await _press_hub("workshop"): return
	if not _expect(game.teahouse_hub.page == "workshop" and game.player_room_view.is_visible_in_tree(), "actual_workshop_open"): return
	if not await _shot("02-workshop", game.teahouse_hub, game.teahouse_hub): return
	if not await _press_hub("map"): return
	if not await _press_hub("level_1"): return
	if not _expect(game.teahouse_hub.overlay == "level" and game.teahouse_hub.selected == 1, "level_one_brief_open"): return
	if not await _shot("03-level-brief", game.teahouse_hub, game.teahouse_hub): return
	if not await _press_hub("start"): return
	if not await _until(func(): return game.teahouse_open and is_instance_valid(game.teahouse_modal.view), "minigame_open"): return
	var view: Control = game.teahouse_modal.view
	if not _expect(view.model.phase == "matching" and view.displayed_phase == "matching", "matching_phase"): return
	if not await _shot("04-matching", view, view): return
	for turn in range(30):
		if view.model.phase != "matching": break
		var chain: Array[int] = view.find_needed_chain()
		if not _expect(chain.size() == 3, "solver_chain_%d" % turn): return
		input_actions.append({"action": "drag_chain", "indices": chain.duplicate(), "time": clock})
		_mouse(_point(view, chain[0]), true)
		await _wait(0.1)
		await _drag(_point(view, chain[0]), _point(view, chain[1]))
		await _drag(_point(view, chain[1]), _point(view, chain[2]))
		await _wait(0.1)
		_mouse(_point(view, chain[2]), false)
		if not await _until(func(): return not view.busy, "chain_animation_%d" % turn, 8.0): return
		await _wait(0.35)
	if not _expect(view.model.phase == "pouring" and view.displayed_phase == "pouring", "recipe_completed_with_real_input"): return
	if not await _shot("05-pouring", view, view): return
	if not _expect(view.pour_button.is_visible_in_tree() and not view.pour_button.disabled, "pour_button_ready"): return
	var pour_point: Vector2 = view.pour_button.get_global_rect().get_center()
	input_actions.append({"action": "hold_pour", "time": clock})
	_mouse(pour_point, true)
	if not await _until(func(): return view.fill >= 0.71, "pour_reaches_target", 8.0):
		_mouse(pour_point, false)
		return
	_mouse(pour_point, false)
	if not await _until(func(): return view.model.phase == "result" and view.displayed_phase == "result", "minigame_result_open"): return
	if not _expect(game.session.teahouse_progress.best_stars[0] == 0 and not view.completion_requested, "result_captured_before_confirmation"): return
	if not await _shot("06-minigame-result", view, view): return
	if not await _press(view.next_button, "confirm_minigame_result"): return
	if not await _until(func(): return not game.teahouse_open and game.teahouse_hub.overlay == "result", "hub_reward_open"): return
	if not _expect(game.session.teahouse_progress.best_stars[0] > 0 and game.session.teahouse_progress.reward_claimed[0], "first_level_progress_and_reward_committed"): return
	if not _expect(game.session.coins == coins_before + LevelDefinitions.FIRST_CLEAR_COINS, "first_level_coins_granted_once"): return
	if not await _shot("07-hub-reward", game.teahouse_hub, game.teahouse_hub): return
	if not await _press_hub("return"): return
	if not await _press_hub("back"): return
	game._open_grower_leaderboard()
	if not await _until(func(): return game.grower_leaderboard_panel.is_visible_in_tree(), "leaderboard_open"): return
	if not _expect(game.grower_leaderboard_panel.status == "unavailable", "leaderboard_uses_actual_local_state"): return
	if not await _shot("08-leaderboard", game.grower_leaderboard_panel, game.grower_leaderboard_panel): return
	game._close_grower_leaderboard()
	game._close_level_progression()
	game._open_settings_modal()
	if not _expect(game.settings_modal_open and game.settings_modal.is_visible_in_tree(), "settings_reference_open"): return
	if not await _shot("09-reference-settings", game.settings_modal): return
	game._close_settings_modal()
	game._start_garden_handover(true)
	if not _expect(game.is_garden_handover_active and game.dialog_open and game.guide_modal.is_visible_in_tree(), "professor_reference_open"): return
	if not await _shot("10-reference-professor", game.guide_modal): return
	var saved: Variant = JSON.parse_string(FileAccess.get_file_as_string(SaveManager.SAVE_PATH))
	if not _expect(saved is Dictionary and saved.get("teahouse_progress", {}).get("best_stars", [0])[0] > 0, "level_progress_present_on_disk"): return
	if not _expect(checkpoints.size() == 10, "all_ten_screens_captured"): return
	_finish()


func _until(predicate: Callable, label: String, timeout := 5.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(timeout * 1000)
	while not bool(predicate.call()):
		if failed: return false
		if Time.get_ticks_msec() >= deadline: return _expect(false, label + "_timeout", 3)
		await process_frame
	return _expect(true, label)


func _expect(condition: bool, label: String, code := 3) -> bool:
	checks.append({"check": label, "passed": condition, "time": clock})
	if not condition: _fail(label, code)
	return condition


func _fail(reason: String, code := 3) -> void:
	if failed: return
	failed = true
	failure = reason
	if output_ready: _write_reports(false)
	push_error("SAGE_TEAHOUSE_CAPTURE_FAILED: " + reason)
	quit(code)


func _press_hub(key: String) -> bool:
	if not _expect(game.teahouse_hub.buttons.has(key), "hub_button_exists_" + key): return false
	return await _press(game.teahouse_hub.buttons[key], "hub_" + key)


func _press(button: Button, label: String) -> bool:
	if not _expect(is_instance_valid(button) and button.is_visible_in_tree() and not button.disabled, label + "_available"): return false
	if not _expect(_visible_rect(button).has_point(button.get_global_rect().get_center()), label + "_inside_visible_viewport"): return false
	input_actions.append({"action": "click", "target": label, "time": clock})
	await _tap(button)
	return not failed


func _shot(id: String, target: Control, painted: Control = null) -> bool:
	active_capture = id
	audit_root = target
	draw_source = painted
	await _wait(1.2)
	if not _expect(target.is_visible_in_tree(), id + "_visible"): return false
	await RenderingServer.frame_post_draw
	var png_error := root.get_texture().get_image().save_png(output.path_join(id + ".png"))
	if not _expect(png_error == OK, id + "_png_written"): return false
	var state := {"name": id, "time": clock, "language": GameLocale.language, "size": [dimensions.x, dimensions.y], "progress": game.session.teahouse_progress.to_dict(), "coins": game.session.coins, "hub_page": game.teahouse_hub.page, "hub_overlay": game.teahouse_hub.overlay}
	if is_instance_valid(game.teahouse_modal.view):
		state["minigame_phase"] = game.teahouse_modal.view.model.phase
		state["displayed_phase"] = game.teahouse_modal.view.displayed_phase
		state["pour_result"] = game.teahouse_modal.view.pour_result.duplicate(true)
	checkpoints.append(state)
	text_audit[id] = _audit_screen()
	_write_reports(false)
	print("SAGE_TEAHOUSE_SCREEN=" + id)
	return not failed


func _visible_rect(control: Control) -> Rect2:
	var rect := control.get_global_rect().intersection(Rect2(Vector2.ZERO, Vector2(dimensions)))
	var ancestor := control.get_parent()
	while ancestor != null:
		if ancestor is Control and ancestor.clip_contents: rect = rect.intersection(ancestor.get_global_rect())
		ancestor = ancestor.get_parent()
	return rect


func _rect_data(rect: Rect2) -> Array:
	return [rect.position.x, rect.position.y, rect.size.x, rect.size.y]


func _audit_screen() -> Dictionary:
	var rows: Array[Dictionary] = []
	var controls: Array[Dictionary] = []
	_collect_controls(audit_root, rows, controls)
	if active_capture == "02-workshop": _collect_controls(game.player_room_view, rows, controls)
	var painted_available := false
	if is_instance_valid(draw_source):
		for property in draw_source.get_property_list():
			if property.name not in ["review_drawn_text", "view_text"]: continue
			painted_available = true
			var drawn: Array = draw_source.get(property.name)
			for index in range(drawn.size()):
				var entry: Dictionary = drawn[index]
				var rect: Rect2 = entry.get("rect", Rect2())
				var source := str(entry.get("text", ""))
				var display := str(entry.get("shown", GameLocale.text(source)))
				var fit_known := entry.has("fits")
				var fits := bool(entry.get("fits", true))
				if entry.has("font_size"):
					var font: Font = BodyFont if entry.get("font", "bold") == "body" else BoldFont
					fits = font.get_string_size(display, HORIZONTAL_ALIGNMENT_LEFT, -1, int(entry.font_size)).x <= rect.size.x + 1
					fit_known = true
				rows.append({"node": str(draw_source.get_path()) + ":drawn:" + str(index), "kind": "custom_drawn", "source": source, "display": display, "authored_rect": _rect_data(rect), "fits": fits if fit_known else null, "note": "Drawing telemetry includes dimmed background content beneath overlays."})
	var text_overflow: Array[Dictionary] = []
	for row in rows:
		if row.get("fits") == false: text_overflow.append(row)
	var clipped_buttons: Array[Dictionary] = []
	for control in controls:
		if not control.fully_visible: clipped_buttons.append(control)
	var overlaps: Array[Dictionary] = []
	for a in range(controls.size()):
		for b in range(a + 1, controls.size()):
			var first: Dictionary = controls[a]
			var second: Dictionary = controls[b]
			var first_rect := Rect2(Vector2(first.rect[0], first.rect[1]), Vector2(first.rect[2], first.rect[3]))
			var second_rect := Rect2(Vector2(second.rect[0], second.rect[1]), Vector2(second.rect[2], second.rect[3]))
			var overlap := first_rect.intersection(second_rect)
			if overlap.size.x > 1 and overlap.size.y > 1:
				overlaps.append({"first": first.node, "second": second.node, "intersection": _rect_data(overlap)})
	return {"text": rows, "text_overflow": text_overflow, "visible_buttons": controls, "button_overlap_candidates": overlaps, "clipped_button_candidates": clipped_buttons, "custom_draw_telemetry_available": painted_available, "scope": "Font bounds for native text and exposed drawing telemetry; intersections of visible button hit areas. Clipped buttons may be intentional in scroll containers. Custom illustrations and occlusion still require visual review."}


func _collect_controls(node: Node, rows: Array[Dictionary], controls: Array[Dictionary]) -> void:
	if node is Control and not node.is_visible_in_tree(): return
	# A zero-size nonclipping parent still renders its positioned descendants.
	if node is Control and node.clip_contents and not _visible_rect(node).has_area(): return
	if node is Button and not node.disabled and _visible_rect(node).has_area():
		var button_scale: Vector2 = node.get_global_transform_with_canvas().get_scale()
		var button_minimum: Vector2 = node.get_combined_minimum_size() * button_scale
		var font: Font = node.get_theme_font("font")
		var font_size: int = node.get_theme_font_size("font_size")
		var font_bounds := font.get_string_size(GameLocale.text(node.text), HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
		var styles := {}
		for state in ["normal", "hover", "pressed", "disabled", "focus"]:
			var style: StyleBox = node.get_theme_stylebox(state)
			var minimum := style.get_minimum_size()
			styles[state] = {"class": style.get_class(), "minimum": [minimum.x, minimum.y], "margins": [style.get_margin(SIDE_LEFT), style.get_margin(SIDE_TOP), style.get_margin(SIDE_RIGHT), style.get_margin(SIDE_BOTTOM)]}
		var actual_minimum: Vector2 = node.get_minimum_size()
		var custom_minimum: Vector2 = node.custom_minimum_size
		var visible_rect := _visible_rect(node)
		var actual_rect: Rect2 = node.get_global_rect()
		var fully_visible := visible_rect.position.distance_to(actual_rect.position) <= 1 and visible_rect.size.distance_to(actual_rect.size) <= 1
		controls.append({"node": str(node.get_path()), "rect": _rect_data(visible_rect), "unclipped_rect": _rect_data(actual_rect), "fully_visible": fully_visible, "caption": GameLocale.text(node.text), "font_size": font_size, "font_resource": font.resource_path, "font_bounds": [font_bounds.x, font_bounds.y], "screen_font_size": font_size * button_scale.y, "size": [node.size.x, node.size.y], "minimum_size": [actual_minimum.x, actual_minimum.y], "custom_minimum_size": [custom_minimum.x, custom_minimum.y], "screen_minimum_size": [button_minimum.x, button_minimum.y], "style_minimum_sizes": styles})
	if (node is Label or node is Button or node is RichTextLabel) and _visible_rect(node).has_area():
		var source := str(node.text)
		if not source.is_empty():
			var display := GameLocale.text(source)
			var measured := Vector2.ZERO
			var available: Vector2 = node.size
			if node is RichTextLabel:
				measured = Vector2(node.get_content_width(), node.get_content_height())
			else:
				var font: Font = node.get_theme_font("font")
				var font_size: int = node.get_theme_font_size("font_size")
				if node is Button:
					available -= node.get_theme_stylebox("normal").get_minimum_size()
					if node.icon != null: available.x -= node.icon.get_width() + node.get_theme_constant("h_separation")
					measured = font.get_multiline_string_size(display, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
				else:
					var wrap_width := available.x if node.autowrap_mode != TextServer.AUTOWRAP_OFF else -1.0
					measured = font.get_multiline_string_size(display, HORIZONTAL_ALIGNMENT_LEFT, wrap_width, font_size)
			rows.append({"node": str(node.get_path()), "kind": node.get_class(), "source": source, "display": display, "rect": _rect_data(node.get_global_rect()), "visible_rect": _rect_data(_visible_rect(node)), "measured": [measured.x, measured.y], "available": [available.x, available.y], "fits": measured.x <= available.x + 1 and measured.y <= available.y + 1})
	for child in node.get_children(): _collect_controls(child, rows, controls)


func _write_reports(passed: bool) -> bool:
	var report := {"passed": passed, "failure": failure, "production_input": true, "isolated_demo_profile": true, "user_data_dir": OS.get_user_data_dir(), "language": language, "size": [dimensions.x, dimensions.y], "duration": clock, "checks": checks, "input_actions": input_actions, "checkpoints": checkpoints, "visual_approval": "PENDING"}
	var capture_file := FileAccess.open(output.path_join("verification.json"), FileAccess.WRITE)
	var audit_file := FileAccess.open(output.path_join("text-audit.json"), FileAccess.WRITE)
	if capture_file == null or audit_file == null: return false
	capture_file.store_string(JSON.stringify(report, "\t"))
	audit_file.store_string(JSON.stringify(text_audit, "\t"))
	return true


func _finish() -> void:
	if not _write_reports(true):
		_fail("write_final_reports", 5)
		return
	print("SAGE_TEAHOUSE_CAPTURE_PASSED SCREENS=%d LANGUAGE=%s SIZE=%s SECONDS=%.2f" % [checkpoints.size(), language, dimensions, clock])
	quit(0)
