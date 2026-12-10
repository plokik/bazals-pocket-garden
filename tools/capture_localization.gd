extends "res://tools/media/record_trailer_20261019.gd"
## Actual rendered game screens in an isolated, advanced QA save.
var captured: Array[String] = []
var text_audit: Dictionary = {}

func _capture() -> void:
	if not OS.get_user_data_dir().replace("\\", "/").contains("localization-20261028"):
		push_error("LOCALIZATION_CAPTURE_REFUSES_PLAYER_PROFILE")
		quit(2)
		return
	GameLocale.set_language("en", false)
	var dimensions := Vector2i(432, 960)
	for argument in OS.get_cmdline_user_args():
		if argument == "--compact": dimensions = Vector2i(360, 800)
	root.size = dimensions
	root.content_scale_size = dimensions
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	_prepare_save()
	game = load("res://main.tscn").instantiate()
	root.add_child(game)
	await _wait(0.8)
	game._apply_safe_area_rect(Rect2(Vector2.ZERO, Vector2(dimensions)), Vector2(dimensions), Vector2(dimensions))
	game._close_return_summary()
	game._set_guide_modal_open(false, false)
	game.session.guided_tutorial_enabled = false
	game.session.music_enabled = false
	game.session.journey_step = GameSession.JourneyStep.COMPLETE
	game.audio_haptics.apply_settings(false, false, false, 0.4, 0.8)
	game._open_rack_location()
	await shot("01-plants")
	game._start_garden_handover(true)
	await shot("02-professor")
	game._skip_garden_handover()
	game._set_guide_modal_open(false, false)
	game._open_settings_modal()
	await shot("03-settings")
	# Real UI controls exercise switching both ways without reloading the game.
	var english: Button = game.settings_modal.find_child("English", true, false)
	var czech: Button = game.settings_modal.find_child("Czech", true, false)
	czech.pressed.emit()
	await shot("04-settings-czech")
	english.pressed.emit()
	game._close_settings_modal()
	game._open_plant_detail(1)
	await shot("05-care")
	game._open_seed_selector()
	await shot("06-seeds")
	game._set_seed_selector_open(false)
	game._open_greenhouse()
	await shot("07-greenhouse-outside")
	game._enter_greenhouse()
	await _wait(1.5)
	assert(game.garden_location_id == "greenhouse", "greenhouse interior must actually be open")
	await shot("08-greenhouse")
	game._change_screen(1)
	await shot("09-storage")
	game._change_screen(2)
	game._set_shop_category("all")
	await shot("10-shop")
	game._set_shop_category("equipment")
	await shot("11-equipment")
	game._change_screen(3)
	await shot("12-readings")
	game._open_rack_location()
	game._set_herbarium_open(true)
	await shot("13-herbarium")
	game._set_herbarium_open(false)
	game._open_level_progression()
	await shot("14-progression")
	game._close_level_progression()
	game._open_grower_leaderboard()
	await shot("14b-rankings")
	game._close_grower_leaderboard()
	game._close_level_progression()
	game._open_care_center()
	await shot("15-care-center")
	game._set_care_center_open(false)
	_prepare_phase93_professor_story_active_state(game)
	await shot("16-story")
	game._close_professor_story()
	game._open_daily_challenge()
	await shot("17-daily")
	game._set_daily_challenge_open(false)
	game._change_screen(0)
	game._open_player_room()
	await shot("18-workshop")
	game.workshop_modal.open()
	assert(game.workshop_open, "workshop must actually be open")
	await shot("19-crafting")
	game.workshop_modal.close()
	game.fortune_wheel_modal.open()
	assert(game.fortune_wheel_open, "wheel must actually be open")
	await shot("20-wheel")
	game.fortune_wheel_modal.close()
	game._open_teahouse()
	await shot("21-map")
	game.teahouse_hub.buttons.level_1.pressed.emit()
	GameLocale.set_language("cs", false)
	await _wait(0.1)
	GameLocale.set_language("en", false)
	await _wait(0.1)
	assert(game.teahouse_hub.overlay == "level", "switching language preserves the open level")
	await shot("22-level")
	game.teahouse_hub.buttons.start.pressed.emit()
	assert(game.teahouse_open, "minigame must actually be open")
	await shot("23-minigame")
	FileAccess.open(output_directory.path_join("text-audit.json"), FileAccess.WRITE).store_string(JSON.stringify(text_audit, "\t"))
	print("LOCALIZATION_CAPTURE_PASSED=%d SIZE=%s" % [captured.size(), dimensions])
	quit(0)

func shot(id: String) -> void:
	await _wait(0.85)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(output_directory.path_join(id + ".png"))
	captured.append(id)
	var rows: Array = []
	_collect_text(game, rows)
	if game.teahouse_hub.active:
		for row: Dictionary in game.teahouse_hub.review_drawn_text:
			rows.append({"node":"teahouse drawing", "source":row.text, "display":GameLocale.text(str(row.text)), "fits":row.fits})
	text_audit[id] = rows
	print("LOCALIZATION_SCREEN=" + id)

func _collect_text(node: Node, rows: Array) -> void:
	if node is Control and not node.is_visible_in_tree(): return
	if node is Label or node is Button or node is RichTextLabel:
		var source := str(node.text)
		if not source.is_empty():
			rows.append({"node":str(node.get_path()), "source":source, "display":GameLocale.text(source), "rect":str(node.get_global_rect())})
	for child in node.get_children(): _collect_text(child, rows)
