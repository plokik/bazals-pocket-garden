extends SceneTree
## Read-only observer and real-input driver for a genuinely empty desktop profile.
## No fixture, direct action callback, progress mutation, injected reward or time warp.

const PROFILE_MARKER := "fresh-start-review-20261028"
var game
var output := ""
var wanted_language := "cs"
var mode := "fresh"
var stop_after_intro := false
var started_ms := 0
var checkpoints: Array[Dictionary] = []
var actions: Array[Dictionary] = []
var notes: Array[String] = []
var finished := false

func _initialize() -> void:
	call_deferred("_run")

func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout

func _until(predicate: Callable, seconds := 12.0) -> bool:
	var deadline := Time.get_ticks_msec()+int(seconds*1000)
	while Time.get_ticks_msec() < deadline:
		if bool(predicate.call()): return true
		await process_frame
	return false

func _run() -> void:
	started_ms = Time.get_ticks_msec()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--output-dir="): output = ProjectSettings.globalize_path(arg.trim_prefix("--output-dir="))
		if arg.begins_with("--language="): wanted_language = arg.trim_prefix("--language=")
		if arg.begins_with("--mode="): mode = arg.trim_prefix("--mode=")
		if arg == "--stop-after-intro": stop_after_intro = true
	var isolated := OS.get_user_data_dir().replace("\\","/").contains(PROFILE_MARKER) and OS.get_environment("APPDATA").contains(PROFILE_MARKER)
	var allowed_output := ProjectSettings.globalize_path("res://.godot/"+PROFILE_MARKER).replace("\\","/")
	if not isolated or output.is_empty() or not output.replace("\\","/").begins_with(allowed_output):
		push_error("FRESH_START_REQUIRES_ISOLATED_PROFILE_AND_OUTPUT")
		quit(2)
		return
	DirAccess.make_dir_recursive_absolute(output)
	if mode == "fresh":
		for path in [SaveManager.SAVE_PATH,SaveManager.BACKUP_PATH,SaveManager.TEMP_PATH,SaveManager.RECOVERY_PATH,SaveManager.BEFORE_NEW_GAME_PATH,GameLocale.PREFERENCE_PATH]:
			if FileAccess.file_exists(path):
				await _fail("Fresh mode refuses an existing player/preference file: "+path)
				return
	elif mode not in ["resume","resume-cycle","finish-guide"]:
		await _fail("Unknown mode")
		return
	root.size = Vector2i(432,960)
	root.content_scale_size = Vector2i(432,960)
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	var startup_path: String = ProjectSettings.get_setting("application/run/main_scene")
	if change_scene_to_file(startup_path) != OK:
		await _fail("Production startup could not be opened")
		return
	if not await _until(func(): return is_instance_valid(current_scene) and current_scene.get("language_button") != null,5.0):
		await _fail("Production startup language control was not available")
		return
	await _capture("00-production-startup")
	if GameLocale.language != wanted_language:
		if not await _click(current_scene.language_button,"startup_language_toggle"): return
	if GameLocale.language != wanted_language:
		await _fail("Requested language was not reached through startup input")
		return
	if not await _until(func(): return is_instance_valid(current_scene) and current_scene.scene_file_path == "res://main.tscn",45.0):
		await _fail("Production startup did not reach the main game")
		return
	game = current_scene
	await _until(func(): return not root.has_node("StartupCloudDissolve"),5.0)
	await _wait(.7)
	if mode == "finish-guide":
		await _capture("guide-finish-00-loaded")
		if game.return_summary_open:
			if not await _click(_find_button(game.return_summary_modal,"ZKONTROLOVAT ZAHRADU"),"read_return_before_final_hotovo"): return
			await _wait(.5)
		if not game.session.journey_completed or not game.guided_tutorial.is_visible_in_tree():
			await _fail("Expected the earned final guide card on the preserved profile")
			return
		if not await _click(game.guided_tutorial.continue_button,"actual_final_hotovo"): return
		if not await _until(func(): return not game.guided_tutorial.is_visible_in_tree(),4.0):
			await _fail("Final guide did not disappear after real HOTOVO input")
			return
		await _capture("guide-finish-01-dismissed")
		if game.teahouse_hub.active:
			if not await _click(game.teahouse_hub.buttons.back,"normal_back_after_completed_guide"): return
		if not await _click(game.nav_buttons[1],"normal_storage_after_completed_guide"): return
		await _capture("guide-finish-02-normal-storage")
		if game.active_screen != 1:
			await _fail("Normal storage navigation did not work after final guide")
			return
		await _finish("PASSED","Real HOTOVO dismissed the earned guide card; normal navigation works.")
		return
	if mode == "resume-cycle":
		await _resume_cycle()
		return
	if mode == "resume":
		await _capture("resume-production-loaded")
		await _finish("PASSED","Resume observation only; no progress setters used.")
		return
	if not game.is_garden_handover_active or SaveManager.last_load_status != SaveManager.STATUS_NEW:
		await _fail("Empty-profile production start did not enter the new-player intro")
		return
	for page in range(1,4):
		await _capture("01-intro-page-%d" % page)
		if not await _click(game.guide_modal_confirm_button,"intro_confirm_%d" % page): return
		await _wait(.6)
	await _capture("02-first-quest-after-intro")
	if game.is_garden_handover_active or not game.session.intro_completed:
		await _fail("The third real intro confirmation did not complete the handover")
		return
	if not game.guided_tutorial.is_visible_in_tree():
		notes.append("Guided coach is hidden immediately after the natural intro. Inspect its recorded target visibility; the driver has source knowledge, unlike a first-time human player.")
	if stop_after_intro:
		await _finish("PASSED","Intro-only observation; first planting intentionally not attempted.")
		return
	# Follow visible UI navigation, never call _open_rack_location or a game action.
	if game.teahouse_hub.active:
		if not await _click(game.teahouse_hub.buttons.back,"visible_hub_back_to_rack"): return
	if not game.plant_detail_panel.visible:
		var pot_point: Vector2 = game.room_overview.get_global_transform_with_canvas()*game.room_overview.slot_rects[0].get_center()
		await _point_click(pot_point,"first_visible_pot")
		await _wait(.6)
	if not game.plant_detail_panel.visible:
		await _fail("Real pot input did not open plant care")
		return
	await _capture("03-first-pot")
	if not await _click(game.seed_button,"open_seed_picker"): return
	if not game.seed_selector_open:
		await _fail("Seed-picker input did not open the picker")
		return
	await _capture("04-seed-choice")
	if not await _click(game.seed_selector_basil_button,"choose_basil_seed"): return
	await _wait(3.0)
	await _capture("05-seed-planted")
	if game.session.get_journey_step_id() != "water_plant":
		await _fail("Planting through the real picker did not reach the water quest")
		return
	if not await _click(game.water_button,"water_once"): return
	await _wait(2.0)
	await _capture("06-first-watering")
	if game.session.get_journey_step_id() != "visit_measurements":
		await _fail("One real watering did not reach the measurement quest")
		return
	if not await _click(game.nav_buttons[3],"visit_measurements"): return
	await _wait(1.0)
	await _capture("07-measurements")
	if game.session.get_journey_step_id() != "grow_to_mature":
		await _fail("Measurement navigation did not reach the growth-wait quest")
		return
	if not await _click(game.nav_buttons[0],"return_to_plants"): return
	await _wait(.6)
	await _capture("08-growing-coach")
	if game.guided_tutorial.continue_button.is_visible_in_tree():
		if not await _click(game.guided_tutorial.continue_button,"normal_let_it_grow_action"): return
	if not await _click(game.nav_buttons[2],"inspect_shop_while_growing"): return
	await _wait(1.0)
	await _capture("09-shop-while-growing")
	if not await _click(game.nav_buttons[0],"return_for_teahouse"): return
	if game.plant_detail_panel.visible:
		if not await _click(game.plant_detail_selector.get_child(0),"care_back_to_rack"): return
	if not await _click(game.rack_player_room_button,"enter_teahouse"): return
	await _wait(1.0)
	await _capture("10-teahouse-map-while-growing")
	if not await _click(game.teahouse_hub.buttons.play,"first_level_brief"): return
	await _capture("11-first-level-brief")
	if not await _click(game.teahouse_hub.buttons.start,"start_first_level"): return
	await _wait(1.0)
	if not is_instance_valid(game.teahouse_modal.view):
		await _fail("The first minigame could not be entered from an unmodified fresh profile")
		return
	var view = game.teahouse_modal.view
	await _capture("12-first-minigame")
	if not await _click(view.hint_button,"request_visible_hint"): return
	await _capture("13-visible-hint")
	var chain: Array = view.hint_chain.duplicate()
	if chain.size() >= 3:
		var moves_before: int = view.model.moves_left
		var from: Vector2 = view.get_global_transform_with_canvas()*(view.origin+view._center(int(chain[0]))*view.zoom)
		_mouse(from,true)
		await _wait(.15)
		for index in range(1,chain.size()):
			var point: Vector2 = view.get_global_transform_with_canvas()*(view.origin+view._center(int(chain[index]))*view.zoom)
			await _drag(from,point)
			from = point
		_mouse(from,false)
		await _until(func(): return not view.busy,8.0)
		actions.append({"id":"hinted_real_drag","chain":chain,"moves_before":moves_before,"moves_after":view.model.moves_left,"score_after":view.model.score})
		if view.model.moves_left != moves_before-1:
			await _fail("The visible hinted chain did not consume one real move")
			return
	else:
		await _fail("The real hint action offered no chain")
		return
	await _capture("14-one-real-match")
	if not await _click(view.close_button,"leave_partial_minigame"): return
	notes.append("One genuine hinted match was played. The level was not completed and no minigame reward is claimed.")
	if not await _click(game.teahouse_hub.buttons.workshop,"inspect_workshop"): return
	await _wait(1.0)
	await _capture("15-workshop-while-growing")
	if not await _click(game.fortune_wheel_modal.launcher,"open_daily_wheel"): return
	await _capture("16-free-daily-spin-offer")
	if not await _click(game.fortune_wheel_modal.action,"one_normal_free_spin"): return
	await _until(func(): return not game.fortune_wheel_modal.busy,12.0)
	await _capture("17-actual-wheel-reward")
	if not await _click(game.fortune_wheel_modal.close_button,"close_wheel"): return
	if game.teahouse_hub.buttons.has("back"):
		if not await _click(game.teahouse_hub.buttons.back,"return_to_first_plant"): return
	await _wait(20.0)
	await _capture("18-real-growth-after-wait")
	notes.append("Growth and drying were never advanced artificially. The guided basil target is production data (720 seconds); this short review stops at the genuine growth wait.")
	await _finish("PASSED","Fresh production startup and real-input first steps; bounded waiting, not a completed growing cycle.")

func _resume_cycle() -> void:
	await _capture("cycle-00-production-resume")
	if not game.session.intro_completed:
		await _fail("Resume-cycle requires a profile whose intro was completed by real input")
		return
	if game.return_summary_open:
		var confirm := _find_button(game.return_summary_modal,"ZKONTROLOVAT ZAHRADU")
		if not await _click(confirm,"read_normal_offline_summary"): return
	if game.session.get_journey_step_id() == "grow_to_mature" and int(game.session.teahouse_progress.to_dict().best_stars[0]) == 0:
		if not await _complete_one_real_tea_order(): return
	if game.teahouse_hub.active:
		if not await _click(game.teahouse_hub.buttons.back,"cycle_hub_back"): return
	if game.active_screen != 0:
		if not await _click(game.nav_buttons[0],"cycle_return_to_garden"): return
	await _capture("cycle-01-real-growth-state")
	if game.session.get_journey_step_id() == "grow_to_mature":
		if not await _real_wait_for_step("harvest",900.0,"growing"):
			notes.append("Real growth did not finish inside the bounded900second observation. No clock, save timestamp or growth value was changed.")
			await _finish("WAITING","First growing cycle remains incomplete after the honest observation limit.")
			return
	if game.session.get_journey_step_id() in ["harvest","start_drying","wait_for_drying","package","sell"]:
		if not await _click(game.nav_buttons[1],"cycle_open_storage"): return
		await _wait(1.0)
	if game.session.get_journey_step_id() == "harvest":
		await _capture("cycle-02-ready-for-real-harvest")
		if not await _click(game.storage_action_button,"cycle_real_harvest"): return
		await _wait(1.2)
		await _capture("cycle-03-real-harvest")
	if game.session.get_journey_step_id() == "start_drying":
		if not await _click(game.storage_action_button,"cycle_start_real_drying"): return
		await _wait(1.0)
		await _capture("cycle-04-real-drying-started")
	if game.session.get_journey_step_id() == "wait_for_drying":
		if game.guided_tutorial.continue_button.is_visible_in_tree():
			if not await _click(game.guided_tutorial.continue_button,"normal_let_it_dry_action"): return
		if not await _real_wait_for_step("package",240.0,"drying"):
			await _finish("WAITING","Drying remains incomplete after the honest observation limit.")
			return
	if game.session.get_journey_step_id() == "package":
		# The simulation reaches its step before the periodic storage presenter refresh.
		# Observe the real control; never bypass it with a callback or model action.
		if not await _until(func(): return game.storage_action_button.is_visible_in_tree() and not game.storage_action_button.disabled,4.0):
			await _fail("Packaging did not become available on the actual storage control")
			return
		await _capture("cycle-05-naturally-dry")
		if not await _click(game.storage_action_button,"cycle_real_packaging"): return
		await _wait(1.0)
		await _capture("cycle-06-real-package")
	if game.session.get_journey_step_id() == "sell":
		if not await _click(game.storage_action_button,"cycle_real_sale"): return
		await _wait(2.0)
		await _capture("cycle-07-first-real-cycle-reward")
	if not game.session.journey_completed:
		await _fail("Real cycle inputs stopped before the expected complete state")
		return
	notes.append("The first cycle completed through production startup, naturally elapsed wall/offline time, and actual harvest/dry/package/sale inputs. No inventory, currency, XP, journey, growth, drying or timestamp values were injected.")
	await _finish("PASSED","The complete first growing cycle finished honestly; inspect captured before/after rewards and actual save.")

func _complete_one_real_tea_order() -> bool:
	if not game.teahouse_hub.active:
		if game.active_screen != 0:
			if not await _click(game.nav_buttons[0],"tea_return_to_plants"): return false
		if game.plant_detail_panel.visible:
			if not await _click(game.plant_detail_selector.get_child(0),"tea_back_to_rack"): return false
		if not await _click(game.rack_player_room_button,"tea_enter_hub"): return false
	if game.teahouse_hub.page != "map":
		if not await _click(game.teahouse_hub.buttons.map,"tea_choose_map"): return false
	if not await _click(game.teahouse_hub.buttons.play,"tea_level_brief"): return false
	await _capture("tea-01-real-first-level-brief")
	if not await _click(game.teahouse_hub.buttons.start,"tea_start_real_order"): return false
	await _wait(1.0)
	if not is_instance_valid(game.teahouse_modal.view):
		await _fail("No real teahouse attempt was created")
		return false
	var view = game.teahouse_modal.view
	await _capture("tea-02-real-board")
	for turn in range(20):
		if view.model.phase != "matching": break
		if not await _click(view.hint_button,"tea_visible_hint_%d" % turn): return false
		var chain: Array = view.hint_chain.duplicate()
		if chain.size() < 3:
			await _fail("A real hint did not produce a playable chain")
			return false
		var moves_before: int = view.model.moves_left
		var from: Vector2 = view.get_global_transform_with_canvas()*(view.origin+view._center(int(chain[0]))*view.zoom)
		_mouse(from,true)
		await _wait(.15)
		for index in range(1,chain.size()):
			var to: Vector2 = view.get_global_transform_with_canvas()*(view.origin+view._center(int(chain[index]))*view.zoom)
			await _drag(from,to)
			from = to
		_mouse(from,false)
		await _until(func(): return not view.busy,8.0)
		actions.append({"id":"tea_real_hinted_drag_%d" % turn,"time_seconds":_elapsed(),"chain":chain,"moves_before":moves_before,"moves_after":view.model.moves_left,"score_after":view.model.score})
		if view.model.moves_left != moves_before-1:
			await _fail("A real teahouse gesture was not accepted")
			return false
		await _wait(.5)
		await _capture("tea-03-real-match-%02d" % turn)
	if view.model.phase != "pouring":
		await _fail("The first real order did not reach pouring within its normal move allowance")
		return false
	await _wait(1.0)
	await _capture("tea-04-real-pouring")
	var pour: Vector2 = view.pour_button.get_global_rect().get_center()
	_mouse(pour,true)
	var filled := await _until(func(): return view.fill >= .71,8.0)
	var release_fill: float = view.fill
	_mouse(pour,false)
	actions.append({"id":"tea_real_hold_and_release_pour","time_seconds":_elapsed(),"release_fill":release_fill})
	if not filled:
		await _fail("Holding the real pour control did not fill the cup")
		return false
	await _wait(3.0)
	await _capture("tea-05-real-pour-result")
	if not await _click(view.next_button,"tea_confirm_actual_result"): return false
	await _wait(1.0)
	await _capture("tea-06-real-level-completion")
	if int(game.session.teahouse_progress.to_dict().best_stars[0]) <= 0:
		await _fail("The completed real teahouse attempt was not recorded")
		return false
	if not await _click(game.teahouse_hub.buttons["return"],"tea_return_to_map"): return false
	if not await _click(game.teahouse_hub.buttons.level_1,"tea_inspect_earned_reward"): return false
	if game.teahouse_hub.buttons.has("claim"):
		if not await _click(game.teahouse_hub.buttons.claim,"tea_claim_real_earned_reward"): return false
	await _capture("tea-07-actual-earned-reward")
	if not await _click(game.teahouse_hub.buttons.close,"tea_close_level_brief"): return false
	notes.append("A real first teahouse order was completed during growth using visible hints, genuine drag input and a held/released pour control; any level reward was claimed through the offered UI.")
	return true

func _real_wait_for_step(step: String, limit_seconds: float, label: String) -> bool:
	var deadline := Time.get_ticks_msec()+int(limit_seconds*1000)
	var next_proof := Time.get_ticks_msec()+30000
	var number := 0
	while Time.get_ticks_msec() < deadline:
		if game.session.get_journey_step_id() == step: return true
		await _wait(1.0)
		if Time.get_ticks_msec() >= next_proof:
			number += 1
			await _capture("real-wait-%s-%02d" % [label,number])
			print("REAL_WAIT_STEP=",game.session.get_journey_step_id()," ETA=",game.session.plant.get_estimated_seconds_to_mature()," DRYING=",game.session.plant.drying_progress)
			next_proof = Time.get_ticks_msec()+30000
	return game.session.get_journey_step_id() == step

func _find_button(scope: Node, caption: String) -> Button:
	for child in scope.find_children("*","Button",true,false):
		if child is Button and child.is_visible_in_tree() and child.text == caption: return child
	return null

func _click(button: Button, id: String) -> bool:
	if not is_instance_valid(button) or not button.is_visible_in_tree() or button.disabled:
		await _fail("Unavailable real button: "+id)
		return false
	var scroll: ScrollContainer
	var ancestor := button.get_parent()
	while ancestor != null:
		if ancestor is ScrollContainer:
			scroll = ancestor
			break
		ancestor = ancestor.get_parent()
	for attempt in range(18):
		var point := button.get_global_rect().get_center()
		if scroll == null or scroll.get_global_rect().grow(-4).has_point(point): break
		var direction := MOUSE_BUTTON_WHEEL_DOWN if point.y > scroll.get_global_rect().get_center().y else MOUSE_BUTTON_WHEEL_UP
		var event := InputEventMouseButton.new()
		event.position = scroll.get_global_rect().get_center()
		event.global_position = event.position
		event.button_index = direction
		event.pressed = true
		root.push_input(event,true)
		event = event.duplicate() as InputEventMouseButton
		event.pressed = false
		root.push_input(event,true)
		await _wait(.08)
	var point := button.get_global_rect().get_center()
	if not Rect2(Vector2.ZERO,Vector2(root.size)).has_point(point) or (scroll != null and not scroll.get_global_rect().has_point(point)):
		await _fail("Real control is outside its visible viewport: "+id)
		return false
	actions.append({"id":id,"time_seconds":_elapsed(),"caption":GameLocale.text(button.text),"button_rect":str(button.get_global_rect()),"state_before":_state()})
	await _point_click(point,id)
	return true

func _point_click(point: Vector2, id: String) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = point
	motion.global_position = point
	root.push_input(motion,true)
	_mouse(point,true)
	await _wait(.12)
	_mouse(point,false)
	await _wait(.65)
	print("FRESH_START_INPUT=",id)

func _mouse(point: Vector2, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.position = point
	event.global_position = point
	event.button_index = MOUSE_BUTTON_LEFT
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	event.pressed = pressed
	root.push_input(event,true)

func _drag(from: Vector2, to: Vector2) -> void:
	for step in range(1,9):
		var event := InputEventMouseMotion.new()
		event.position = from.lerp(to,float(step)/8.0)
		event.global_position = event.position
		event.button_mask = MOUSE_BUTTON_MASK_LEFT
		root.push_input(event,true)
		await _wait(.035)

func _state() -> Dictionary:
	if not is_instance_valid(game): return {"scene":current_scene.scene_file_path if current_scene != null else "none","language":GameLocale.language}
	var coach = game.guided_tutorial
	var target = coach.state.get("target") if coach != null else null
	return {"language":GameLocale.language,"coins":game.session.coins,"xp":game.session.xp,"seed_inventory":game.session.get_seed_inventory_snapshot(),"intro_completed":game.session.intro_completed,"journey":game.session.get_journey_step_id(),"journey_completed":game.session.journey_completed,"tutorial_started":game.session.guided_tutorial_started,"tutorial_enabled":game.session.guided_tutorial_enabled,"tutorial_snoozed_step":game.session.guided_tutorial_snoozed_step,"active_screen":game.active_screen,"location":game.garden_location_id,"guide_dialog_open":game.dialog_open,"handover_active":game.is_garden_handover_active,"coach_visible":coach.is_visible_in_tree() if coach != null else false,"coach_state":coach.state_id if coach != null else "","coach_resolved_state":str(coach.state.get("id","")) if coach != null else "","coach_target_path":str(target.get_path()) if is_instance_valid(target) else "","coach_target_exists":is_instance_valid(target),"coach_target_visible":target.is_visible_in_tree() if is_instance_valid(target) else false,"coach_title":GameLocale.text(coach.title_label.text) if coach != null else "","coach_body":GameLocale.text(coach.body_label.text) if coach != null else "","stage":int(game.session.plant.stage),"selected_plant_index":game.session.selected_plant_index,"occupied_rack_count":game.session.get_occupied_count(),"harvest_count":game.session.harvest_count,"drying_progress":game.session.plant.drying_progress,"growth_percent":game.session.plant.growth_percent,"moisture":game.session.plant.moisture,"health":game.session.plant.health,"estimated_seconds_to_mature":game.session.plant.get_estimated_seconds_to_mature(),"world_elapsed_seconds":game.session.world_elapsed_seconds,"save_load_status":SaveManager.last_load_status,"save_writes_blocked":SaveManager.writes_blocked,"save_error":SaveManager.last_save_error_message,"teahouse_progress":game.session.teahouse_progress.to_dict(),"wheel":game.session.fortune_wheel.to_dict()}

func _capture(name: String) -> void:
	await RenderingServer.frame_post_draw
	var screenshot := output.path_join(name+".png")
	var error := root.get_texture().get_image().save_png(screenshot)
	var record := {"name":name,"time_seconds":_elapsed(),"screenshot":screenshot,"saved":error==OK,"state":_state(),"save_files":_save_files()}
	if is_instance_valid(game) and game.is_garden_handover_active:
		record["intro"] = {"page":game.garden_handover_presenter.get_state(),"visible_text":GameLocale.text(game.guide_modal_label.text),"text_rect":str(game.guide_modal_label.get_global_rect()),"confirm_rect":str(game.guide_modal_confirm_button.get_global_rect()),"line_count":game.guide_modal_label.get_line_count(),"visible_line_count":game.guide_modal_label.get_visible_line_count()}
	if is_instance_valid(game) and game.teahouse_open and is_instance_valid(game.teahouse_modal.view):
		var view = game.teahouse_modal.view
		record["minigame"] = {"phase":view.model.phase,"moves_left":view.model.moves_left,"score":view.model.score,"goals":view.model.goals,"collected":view.model.collected}
	checkpoints.append(record)
	_write_report("RUNNING","")
	print("FRESH_START_CAPTURE=",name," state=",record.state.get("journey","startup"))

func _save_files() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for path in [SaveManager.SAVE_PATH,SaveManager.BACKUP_PATH,GameLocale.PREFERENCE_PATH]:
		if FileAccess.file_exists(path):
			var bytes := FileAccess.get_file_as_bytes(path)
			result.append({"path":path,"bytes":bytes.size(),"sha256":FileAccess.get_sha256(path)})
	return result

func _elapsed() -> float:
	return float(Time.get_ticks_msec()-started_ms)/1000.0

func _write_report(status: String, message: String) -> void:
	var report := {"status":status,"message":message,"mode":mode,"requested_language":wanted_language,"seconds":_elapsed(),"profile":OS.get_user_data_dir(),"production_startup":ProjectSettings.get_setting("application/run/main_scene"),"input_policy":"Only root.push_input mouse/touch-equivalent button and drag events; no direct callbacks, session setters, fixtures, granted rewards, paused clock or time acceleration.","interpretation_limit":"An automated source-aware route proves actions are reachable. It does not prove a first-time human understands the instructions or finds the route unaided.","checkpoints":checkpoints,"actions":actions,"notes":notes}
	FileAccess.open(output.path_join("report.json"),FileAccess.WRITE).store_string(JSON.stringify(report,"\t"))

func _fail(message: String) -> void:
	if finished: return
	if not output.is_empty(): await _capture("failure")
	await _finish("FAILED",message)

func _finish(status: String, message: String) -> void:
	finished = true
	_write_report(status,message)
	if FileAccess.file_exists(SaveManager.SAVE_PATH):
		FileAccess.open(output.path_join("actual-save-at-exit.json"),FileAccess.WRITE).store_string(FileAccess.get_file_as_string(SaveManager.SAVE_PATH))
	print("FRESH_START_REVIEW=",status," SECONDS=",_elapsed()," MESSAGE=",message)
	if is_instance_valid(current_scene):
		current_scene.queue_free()
	game = null
	for frame in range(4): await process_frame
	quit(0 if status in ["PASSED","WAITING"] else 2)
