extends Node
## QA-only autoload, placed before LocaleBootstrap in the isolated mirror.
## Synthetic input stays within this app's Viewport; no OS control is used.

const OUTPUT := "user://device_audit"
const REPORT := OUTPUT + "/report.json"
const ARCHIVE := OUTPUT + "/bazal-device-audit.zip"
const EXPORT_RECEIPTS := OUTPUT + "/export-receipts.jsonl"
const MARKER := OUTPUT + "/run-started.txt"
const LIMIT_SECONDS := 185.0
const PERFORMANCE_OUTPUT := "user://performance_audit"
const PERFORMANCE_ARCHIVE_NAME := "bazal-performance-audit.zip"
const PERFORMANCE_LIMIT_SECONDS := 300.0
const PERFORMANCE_WARMUP_SECONDS := 1.0
const PERFORMANCE_STEADY_SECONDS := 15.0
const RENDER_OUTPUT := "user://render_audit"
const RENDER_ARCHIVE_NAME := "bazal-render-audit.zip"
const TOUCH_ID := 0
const EXISTING_FILES := [
	"user://how_to_grow_save.json", "user://how_to_grow_save.backup.json",
	"user://how_to_grow_save.tmp.json", "user://how_to_grow_save.unreadable.json",
	"user://how_to_grow_save.before_import.json", "user://how_to_grow_save.before_new_game.json",
	"user://language.cfg", MARKER, REPORT,
]

var game: Node
var started_ms := 0
var phase := "preflight"
var outcome := "RUNNING"
var message := ""
var permitted := false
var refusing := false
var finished := false
var finalizing := false
var export_open := false
var errors: Array[String] = []
var checks: Array[Dictionary] = []
var actions: Array[Dictionary] = []
var screenshots: Array[Dictionary] = []
var frame_samples: Dictionary = {}
var last_frame_us := 0
var previous_report: Dictionary = {}
var overlay: CanvasLayer
var progress_panel: PanelContainer
var progress_label: Label
var export_status: Label
var save_button: Button
var files_to_archive: Array[String] = []
var viewport_before := ""
var pause_observed := false
var completed_draws := 0
var archive_ready := false
var previous_touch_emulation := false
var touch_emulation_changed := false
var performance_mode := false
var output_directory := OUTPUT
var report_file := REPORT
var archive_file := ARCHIVE
var marker_file_path := MARKER
var receipt_file := EXPORT_RECEIPTS
var started_us := 0
var phase_category := "navigation"
var segment_index := -1
var segments: Array[Dictionary] = []
var raw_frames: Array[Array] = []
var steady_windows: Array[Dictionary] = []
var milestones: Array[Dictionary] = []
var report_write_attempts := 0
var image_readbacks := 0
var png_write_attempts := 0
var input_event_count := 0
var overlay_text_updates := 0
var active_steady_window: Dictionary = {}
var render_mode := false
var render_viewport := RID()
var render_measurement_enabled := false
var render_capabilities: Dictionary = {}
var render_samples: Array[Array] = []
var engine_monitor_samples: Array[Dictionary] = []
var next_monitor_sample_us := 0
var previous_monitor_values: Array = []
var monitor_values_changed_at_us := 0
var render_original_scale_mode := -1
var render_resolution_owned := false
var render_resolution_variant := 0
var render_notice := ""
var resolution_comparisons: Array[Dictionary] = []
var active_resolution_comparison: Dictionary = {}

func _enter_tree() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	started_ms = Time.get_ticks_msec()
	started_us = Time.get_ticks_usec()
	render_mode = OS.has_feature("device_render") if OS.get_name() == "Android" else OS.get_environment("BAZAL_QA_MODE") == "render"
	performance_mode = render_mode or (OS.has_feature("device_performance") if OS.get_name() == "Android" else OS.get_environment("BAZAL_QA_MODE") == "performance")
	if performance_mode:
		output_directory = PERFORMANCE_OUTPUT
		report_file = PERFORMANCE_OUTPUT + "/report.json"
		archive_file = PERFORMANCE_OUTPUT + "/" + PERFORMANCE_ARCHIVE_NAME
		marker_file_path = PERFORMANCE_OUTPUT + "/run-started.txt"
		receipt_file = PERFORMANCE_OUTPUT + "/export-receipts.jsonl"
	if render_mode:
		output_directory = RENDER_OUTPUT
		report_file = RENDER_OUTPUT + "/report.json"
		archive_file = RENDER_OUTPUT + "/" + RENDER_ARCHIVE_NAME
		marker_file_path = RENDER_OUTPUT + "/run-started.txt"
		receipt_file = RENDER_OUTPUT + "/export-receipts.jsonl"
	var profile := OS.get_user_data_dir().replace("\\", "/")
	var expected_name := "Bazal QA Performance" if performance_mode else "Bazal QA"
	if render_mode: expected_name = "Bazal QA Render"
	permitted = str(ProjectSettings.get_setting("application/config/name", "")) == expected_name
	permitted = permitted and str(ProjectSettings.get_setting("application/run/main_scene", "")) == "res://startup.tscn"
	if OS.get_name() == "Android":
		if render_mode:
			permitted = permitted and OS.has_feature("device_render") and profile.contains("/com.howtogrow.devicerender/")
		else:
			permitted = permitted and OS.has_feature("device_performance" if performance_mode else "device_selftest")
			permitted = permitted and profile.contains("/com.howtogrow.deviceperformance/" if performance_mode else "/com.howtogrow.deviceaudit/")
	else:
		permitted = permitted and OS.get_environment("BAZAL_QA_MODE") in ["", "performance", "render"]
		permitted = permitted and OS.get_environment("APPDATA").to_lower().contains("device-selftest")
		permitted = permitted and profile.to_lower().contains("device-selftest")
	if not permitted:
		refusing = true
		outcome = "REFUSED"
		message = "QA izolace nebyla ověřena. Hra ani test se nespustí."
	else:
		var existing_paths: Array = EXISTING_FILES.duplicate()
		existing_paths.append_array([marker_file_path, report_file, PERFORMANCE_OUTPUT + "/run-started.txt", PERFORMANCE_OUTPUT + "/report.json", RENDER_OUTPUT + "/run-started.txt", RENDER_OUTPUT + "/report.json"])
		for path in existing_paths:
			if FileAccess.file_exists(path):
				refusing = true
				outcome = "REFUSED_EXISTING_PROFILE"
				message = "QA profil již obsahuje data. Test byl odmítnut; nic se nemaže ani nepřepisuje."
				break
		if refusing and FileAccess.file_exists(report_file):
			var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(report_file))
			if parsed is Dictionary: previous_report = parsed
		if refusing and FileAccess.file_exists(archive_file):
			var reader := ZIPReader.new()
			archive_ready = reader.open(archive_file) == OK
			if archive_ready: reader.close()
	if refusing:
		# Startup._ready persists language.cfg even while the tree is paused.
		# Only a refused QA startup is made inert, before its _ready callback.
		get_tree().root.child_entered_tree.connect(_guard_refused_startup)
		get_tree().paused = true

func _guard_refused_startup(node: Node) -> void:
	if node.scene_file_path == "res://startup.tscn" or node.name == "StartupLoadingScreen":
		node.set_script(null)
		node.process_mode = Node.PROCESS_MODE_DISABLED

func _ready() -> void:
	_build_overlay()
	if refusing:
		finished = true
		_show_summary()
		print("DEVICE_AUDIT_REFUSED=", outcome)
		return
	if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(output_directory)) != OK:
		_finish("FAILED", "Nelze vytvořit vlastní složku QA reportu.")
		return
	var marker_file := FileAccess.open(marker_file_path, FileAccess.WRITE)
	if marker_file == null:
		_finish("FAILED", "Nelze zapsat značku QA běhu.")
		return
	marker_file.store_string(Time.get_datetime_string_from_system(true))
	marker_file.close()
	previous_touch_emulation = Input.emulate_mouse_from_touch
	Input.emulate_mouse_from_touch = true
	touch_emulation_changed = true
	if not performance_mode: RenderingServer.frame_post_draw.connect(_on_frame_drawn)
	viewport_before = str(get_tree().root.get_visible_rect())
	if render_mode: _setup_render_profiling()
	call_deferred("_run")

func _process(_delta: float) -> void:
	if finished or refusing: return
	var now := Time.get_ticks_usec()
	if last_frame_us != 0:
		if not frame_samples.has(phase): frame_samples[phase] = []
		(frame_samples[phase] as Array).append(float(now - last_frame_us) / 1000.0)
		if performance_mode:
			raw_frames.append([last_frame_us - started_us, now - started_us, now - last_frame_us, segment_index])
			if render_mode: _sample_render_profiling(raw_frames.size() - 1)
	last_frame_us = now
	if is_instance_valid(progress_label) and (not performance_mode or (phase_category != "steady" and overlay.visible)):
		progress_label.text = "BAZAL QA · %s · %.0f s\nSyntetické vstupy uvnitř aplikace" % [phase, _elapsed()]
		if render_mode and not render_notice.is_empty(): progress_label.text = render_notice
		overlay_text_updates += 1
	var limit := PERFORMANCE_LIMIT_SECONDS if performance_mode else LIMIT_SECONDS
	if _elapsed() > limit and not finalizing:
		_abort("Globální limit %d sekund byl překročen." % int(limit))

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED and permitted and not finished and not export_open:
		pause_observed = true
		call_deferred("_abort", "Aplikace byla během testu pozastavena; automatický běh se zastavil.")

func _exit_tree() -> void:
	_stop_render_profiling()

func _setup_render_profiling() -> void:
	render_viewport = get_tree().root.get_viewport_rid()
	render_original_scale_mode = get_tree().root.content_scale_mode
	var method := RenderingServer.get_current_rendering_method()
	var driver := RenderingServer.get_current_rendering_driver_name()
	render_capabilities = {"rendering_method": method, "rendering_driver": driver, "display_server": DisplayServer.get_name(), "viewport_rid_valid": render_viewport.is_valid(), "timing_enable_api": RenderingServer.has_method("viewport_set_measure_render_time"), "cpu_timing_api": RenderingServer.has_method("viewport_get_measured_render_time_cpu"), "gpu_timing_api": RenderingServer.has_method("viewport_get_measured_render_time_gpu"), "frame_setup_api": RenderingServer.has_method("get_frame_setup_time_cpu"), "canvas_info_api": RenderingServer.has_method("viewport_get_render_info"), "monitor_modification_api": Performance.has_method("get_monitor_modification_time"), "prior_timing_flag_readable": false, "prior_timing_flag": null, "cleanup": "not_enabled", "initial_resolution": _resolution_state()}
	render_capabilities["gpu_backend_support"] = _gpu_backend_support(OS.get_name(), method, driver, DisplayServer.get_name(), bool(render_capabilities.gpu_timing_api))
	if bool(render_capabilities.timing_enable_api) and render_viewport.is_valid():
		RenderingServer.viewport_set_measure_render_time(render_viewport, true)
		render_measurement_enabled = true
		render_capabilities.cleanup = "pending_owned_disable"

func _gpu_backend_support(platform: String, method: String, driver: String, display: String, api_present: bool) -> String:
	if not api_present: return "method_unavailable"
	if display == "headless": return "unsupported_dummy_renderer"
	if platform == "Android" and method == "gl_compatibility" and driver == "opengl3":
		return "unsupported_native_android_gles_4_7"
	return "support_unconfirmed_until_positive_sample"

func _stop_render_profiling() -> void:
	_restore_render_resolution()
	if not render_measurement_enabled: return
	if is_inside_tree(): render_capabilities["final_resolution"] = _resolution_state()
	if render_viewport.is_valid(): RenderingServer.viewport_set_measure_render_time(render_viewport, false)
	render_measurement_enabled = false
	render_capabilities.cleanup = "disabled_owned_root_viewport_timing_no_public_prior_flag_getter"

func _finite_metric(value: float) -> Variant:
	return value if is_finite(value) and value >= 0.0 else null

func _sample_render_profiling(frame_index: int) -> void:
	var query_start := Time.get_ticks_usec()
	var cpu: Variant = null
	var gpu: Variant = null
	var setup: Variant = null
	var calls: Variant = null
	var objects: Variant = null
	var primitives: Variant = null
	if render_measurement_enabled and bool(render_capabilities.get("cpu_timing_api", false)):
		cpu = _finite_metric(RenderingServer.viewport_get_measured_render_time_cpu(render_viewport))
	if render_measurement_enabled and str(render_capabilities.get("gpu_backend_support", "")).begins_with("support_unconfirmed"):
		gpu = _finite_metric(RenderingServer.viewport_get_measured_render_time_gpu(render_viewport))
	if bool(render_capabilities.get("frame_setup_api", false)):
		setup = _finite_metric(RenderingServer.get_frame_setup_time_cpu())
	if render_viewport.is_valid() and bool(render_capabilities.get("canvas_info_api", false)):
		calls = RenderingServer.viewport_get_render_info(render_viewport, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_CANVAS, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME)
		objects = RenderingServer.viewport_get_render_info(render_viewport, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_CANVAS, RenderingServer.VIEWPORT_RENDER_INFO_OBJECTS_IN_FRAME)
		primitives = RenderingServer.viewport_get_render_info(render_viewport, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_CANVAS, RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME)
	render_samples.append([frame_index, query_start - started_us, Time.get_ticks_usec() - started_us, segment_index, Engine.get_process_frames(), Engine.get_frames_drawn(), render_resolution_variant, cpu, gpu, setup, calls, objects, primitives])
	var monitor_now := Time.get_ticks_usec()
	if monitor_now >= next_monitor_sample_us:
		_sample_engine_monitors(frame_index, monitor_now)
		next_monitor_sample_us = Time.get_ticks_usec() + 1000000

func _sample_engine_monitors(frame_index: int, now: int) -> void:
	var values: Array = [_finite_metric(float(Performance.get_monitor(Performance.TIME_PROCESS)) * 1000.0), _finite_metric(float(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)) * 1000.0)]
	var same := not previous_monitor_values.is_empty() and values == previous_monitor_values
	if not same: monitor_values_changed_at_us = now
	var modification: Variant = Performance.get_monitor_modification_time() if bool(render_capabilities.get("monitor_modification_api", false)) else null
	engine_monitor_samples.append({"observed_at_us": now - started_us, "poll_completed_us": Time.get_ticks_usec() - started_us, "raw_frame_index": frame_index, "segment_id": segment_index, "periodic_process_max_ms": values[0], "periodic_physics_process_max_ms": values[1], "builtin_sample_timestamp": null, "freshness": "unverifiable_cached_publication", "same_values_as_previous": same, "same_values_observed_for_us": now - monitor_values_changed_at_us, "custom_monitor_registry_modification_value": modification})
	previous_monitor_values = values

func _render_metric_observation(column: int, api_present: bool, backend_state := "") -> Dictionary:
	var positive := 0
	var zero := 0
	var missing := 0
	for row in render_samples:
		if row[column] == null: missing += 1
		elif float(row[column]) > 0.0: positive += 1
		else: zero += 1
	var status := "not_sampled"
	if not api_present: status = "method_unavailable"
	elif backend_state.begins_with("unsupported"): status = backend_state
	elif positive > 0: status = "positive_values_observed"
	elif zero > 0: status = "zero_only_unconfirmed_not_zero_workload"
	elif missing > 0: status = "unavailable_or_invalid"
	return {"state": status, "positive_samples": positive, "zero_samples": zero, "missing_samples": missing, "zero_is_proof_of_no_workload": false}

func _render_report() -> Dictionary:
	return {"outcome": "INFO", "capabilities": render_capabilities, "columns": ["raw_frame_index", "query_start_us", "query_end_us", "observed_segment_id", "engine_process_frame", "engine_frames_drawn", "resolution_variant_0_native_1_viewport", "root_viewport_render_cpu_ms_buffered", "root_viewport_render_gpu_ms_buffered", "global_frame_setup_cpu_ms", "canvas_draw_calls", "canvas_objects", "canvas_primitives"], "samples": render_samples, "metric_observations": {"viewport_cpu": _render_metric_observation(7, bool(render_capabilities.get("cpu_timing_api", false))), "viewport_gpu": _render_metric_observation(8, bool(render_capabilities.get("gpu_timing_api", false)), str(render_capabilities.get("gpu_backend_support", ""))), "frame_setup_cpu_global": _render_metric_observation(9, bool(render_capabilities.get("frame_setup_api", false))), "canvas_draw_calls": _render_metric_observation(10, bool(render_capabilities.get("canvas_info_api", false))), "canvas_objects": _render_metric_observation(11, bool(render_capabilities.get("canvas_info_api", false))), "canvas_primitives": _render_metric_observation(12, bool(render_capabilities.get("canvas_info_api", false)))}, "engine_monitor_samples": engine_monitor_samples, "monitor_max_poll_hz": 1, "resolution_comparisons": resolution_comparisons, "attribution_limits": ["Rows map observation time/context to a raw frame interval; they do not identify an exact source rendering frame.", "Godot 4.7 GLES viewport timings are buffered (approximately frame minus two), and publication can lag. Canvas counts and global setup time can describe a newer frame. They must not be added as exact same-frame CPU time.", "Native Android GLES 4.7 has no GPU timestamp capture in this engine path; GPU is null with explicit backend-unsupported status.", "Built-in process/physics values are approximately once-per-second cached maxima, not exact frame CPU timing. Process span may include rendering and synchronization.", "Built-in monitor sample timestamps are unavailable. get_monitor_modification_time dates custom-monitor registry changes only. Repeated values may be stale or genuinely stable; freshness cannot be established.", "Timing instrumentation and queries add overhead; this is diagnostic evidence, not performance acceptance or proof of a root cause.", "A response to changed raster resolution is a diagnostic signal, not a GPU timer or CPU/GPU proof."]}

func _resolution_state() -> Dictionary:
	var window := get_tree().root
	var logical := window.get_visible_rect()
	var reported := window.get_texture().get_size()
	var expected := Vector2i.ZERO
	# Godot 4.7 ViewportTexture.get_size may apply stretch twice in CanvasItems.
	# These expected raster dimensions are source-derived, never image readback.
	if window.content_scale_aspect == Window.CONTENT_SCALE_ASPECT_EXPAND and is_equal_approx(window.content_scale_factor, 1.0):
		if window.content_scale_mode == Window.CONTENT_SCALE_MODE_CANVAS_ITEMS: expected = window.size
		elif window.content_scale_mode == Window.CONTENT_SCALE_MODE_VIEWPORT: expected = Vector2i(logical.size.floor())
	return {"window_size": [window.size.x, window.size.y], "content_scale_mode": int(window.content_scale_mode), "content_scale_size": [window.content_scale_size.x, window.content_scale_size.y], "content_scale_factor": window.content_scale_factor, "content_scale_aspect": int(window.content_scale_aspect), "root_visible_rect": str(logical), "game_global_rect": str((game as Control).get_global_rect()) if game is Control else "unavailable", "game_size": str((game as Control).size) if game is Control else "unavailable", "safe_area_insets": str(game.get("safe_area_insets")) if is_instance_valid(game) else "unavailable", "screen_geometry": _screen_geometry(), "texture_reported_size": [reported.x, reported.y], "expected_raster_size_source_derived": [expected.x, expected.y], "raster_size_caveat": "ViewportTexture.get_size is not an exact pixel-work measurement in Godot 4.7 CanvasItems; expected dimensions use Window mode logic for EXPAND/factor1. No image was read."}

func _control_geometry(node: Node) -> Dictionary:
	if not node is Control: return {"available": false}
	var control := node as Control
	return {"available": true, "name": str(control.name), "visible": control.is_visible_in_tree(), "global_rect": str(control.get_global_rect()), "size": str(control.size)}

func _screen_geometry() -> Dictionary:
	if not is_instance_valid(game): return {"available": false}
	var result := {"available": true, "active_screen": game.active_screen, "navigation_background": _control_geometry(game.navigation_background), "visible_scrolls": []}
	if int(game.active_screen) >= 0 and int(game.active_screen) < game.screens.size():
		result["active_panel"] = _control_geometry(game.screens[int(game.active_screen)])
	if not game.nav_buttons.is_empty(): result["navigation_row"] = _control_geometry(game.nav_buttons[0].get_parent())
	for property_name in ["measurement_scroll", "storage_scroll", "shop_scroll", "shop_catalog_scroll", "shop_sell_scroll"]:
		var scroll: Variant = game.get(property_name)
		if scroll is ScrollContainer and scroll.is_visible_in_tree():
			var geometry := _control_geometry(scroll)
			geometry["property"] = property_name
			geometry["scroll_horizontal"] = scroll.scroll_horizontal
			geometry["scroll_vertical"] = scroll.scroll_vertical
			(result.visible_scrolls as Array).append(geometry)
	return result

func _same_logical_geometry(before: Dictionary, after: Dictionary) -> bool:
	for key in ["window_size", "content_scale_size", "content_scale_factor", "content_scale_aspect", "root_visible_rect", "game_global_rect", "game_size", "safe_area_insets", "screen_geometry"]:
		if before.get(key) != after.get(key): return false
	return true

func _restore_render_resolution() -> void:
	if not render_resolution_owned: return
	if is_inside_tree() and render_original_scale_mode >= 0:
		get_tree().root.content_scale_mode = render_original_scale_mode
	render_resolution_owned = false
	render_resolution_variant = 0
	render_notice = ""

func _wait_render_warmup(start_drawn: int) -> bool:
	if not await _wait(PERFORMANCE_WARMUP_SECONDS): return false
	return await _until(func(): return Engine.get_frames_drawn() >= start_drawn + 3, 5.0)

func _resolution_comparison_skip(record: Dictionary, reason: String) -> void:
	record["outcome"] = "SKIPPED"
	record["reason"] = reason
	resolution_comparisons.append(record)

func _observe_resolution_comparison(id: String) -> bool:
	if finished: return false
	var baseline := _resolution_state()
	var record := {"screen": id, "native_segment_id": steady_windows[-1].segment_id, "baseline": baseline}
	var window := get_tree().root
	if window.content_scale_mode != Window.CONTENT_SCALE_MODE_CANVAS_ITEMS or window.content_scale_aspect != Window.CONTENT_SCALE_ASPECT_EXPAND or not is_equal_approx(window.content_scale_factor, 1.0) or window.content_scale_size.x <= 0 or window.content_scale_size.y <= 0:
		_resolution_comparison_skip(record, "Mode-only comparison requires original CanvasItems, EXPAND, factor1 and a positive logical content size. No settings were changed.")
		return true
	active_resolution_comparison = record
	_set_phase("resolution_notice/" + id)
	render_notice = "BAZAL QA RENDER\nKrátký test dočasně nižší ostrosti."
	if not await _wait(1.0): return false
	render_notice = ""
	overlay.visible = false
	_set_phase("resolution_switch/" + id, "warmup")
	window.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	render_resolution_owned = true
	render_resolution_variant = 1
	var warmed := await _wait_render_warmup(Engine.get_frames_drawn())
	if finished: return false
	var reduced := _resolution_state()
	record["reduced"] = reduced
	var before_size: Array = baseline.expected_raster_size_source_derived
	var reduced_size: Array = reduced.expected_raster_size_source_derived
	var smaller := int(reduced_size[0]) > 0 and int(reduced_size[1]) > 0 and int(reduced_size[0]) * int(reduced_size[1]) < int(before_size[0]) * int(before_size[1])
	var same_geometry := _same_logical_geometry(baseline, reduced)
	var can_compare := warmed and same_geometry and smaller and window.content_scale_mode == Window.CONTENT_SCALE_MODE_VIEWPORT
	if can_compare:
		record["logical_geometry_unchanged"] = true
		record["outcome"] = "COMPLETED" if await _observe_performance(id + "/viewport_resolution") else "ABORTED"
		if not steady_windows.is_empty(): record["diagnostic_segment_id"] = steady_windows[-1].segment_id
	else:
		record["outcome"] = "SKIPPED"
		record["reason"] = "Warmup/render-mode unavailable." if not warmed else ("Logical geometry changed; original mode restored." if not same_geometry else "No decrease in source-derived raster dimensions; original mode restored.")
	_restore_render_resolution()
	if finished:
		# On abort, _finish already restored the owned mode before writing its report.
		return false
	overlay.visible = false
	_set_phase("resolution_restore/" + id, "warmup")
	var restored_warmup := await _wait_render_warmup(Engine.get_frames_drawn())
	if finished: return false
	var restored := _resolution_state()
	record["restored"] = restored
	record["original_mode_restored"] = window.content_scale_mode == render_original_scale_mode
	record["restored_geometry_unchanged"] = _same_logical_geometry(baseline, restored)
	resolution_comparisons.append(record)
	active_resolution_comparison = {}
	overlay.visible = true
	_set_phase("after_resolution/" + id)
	if not restored_warmup or not bool(record.original_mode_restored) or not bool(record.restored_geometry_unchanged):
		_abort("Po rozlišovacím testu se nepodařilo ověřit původní režim a logické rozměry.")
		return false
	return true

func _run() -> void:
	_set_phase("startup")
	if not await _until(func(): return is_instance_valid(get_tree().current_scene) and get_tree().current_scene.get("language_button") != null, 8.0):
		_abort("Původní startovací obrazovka nebyla dostupná.")
		return
	if not await _capture("00-startup"): return
	if not await _until(func(): return is_instance_valid(get_tree().current_scene) and get_tree().current_scene.scene_file_path == "res://main.tscn", 50.0):
		_abort("Původní startup nedokončil načtení hry.")
		return
	game = get_tree().current_scene
	if not await _until(func(): return not get_tree().root.has_node("StartupCloudDissolve"), 8.0):
		_abort("Přechod ze startupu nedoběhl.")
		return
	if not await _wait(0.7): return
	if not _check("fresh_start", game.is_garden_handover_active and SaveManager.last_load_status == SaveManager.STATUS_NEW, "Původní hra otevřela intro nového profilu."): return
	_set_phase("intro")
	for page in range(1, 4):
		if not await _capture("01-intro-%d" % page): return
		if not await _tap(game.guide_modal_confirm_button, "intro_confirm_%d" % page): return
		if not await _wait(0.6): return
	if not _check("three_intro_confirms", not game.is_garden_handover_active and game.session.intro_completed, "Tři potvrzení dokončila úvod."): return
	if game.teahouse_hub.active:
		if not await _tap(game.teahouse_hub.buttons.back, "hub_back_to_rack"): return
	_set_phase("first_pot")
	if not game.plant_detail_panel.visible:
		var point: Vector2 = game.room_overview.get_global_transform_with_canvas() * game.room_overview.slot_rects[0].get_center()
		if not await _tap_point(point, "first_visible_pot"): return
	if not _check("first_pot", game.plant_detail_panel.visible, "Viditelný první květináč otevřel péči."): return
	if not await _capture("02-first-pot"): return
	if not await _tap(game.seed_button, "open_seed_picker"): return
	if not _check("seed_picker", game.seed_selector_open, "Otevřen běžný výběr semen."): return
	if not await _capture("03-seed-picker"): return
	if not await _tap(game.seed_selector_basil_button, "choose_basil"): return
	if not await _wait(3.0): return
	if not _check("basil_planted", game.session.get_journey_step_id() == "water_plant", "Zasazení bazalky přešlo na zalévání."): return
	if not await _capture("04-basil-planted"): return
	_set_phase("first_watering")
	if not await _tap(game.water_button, "water_once"): return
	if not await _wait(2.0): return
	if not _check("water_once", game.session.get_journey_step_id() == "visit_measurements", "Jedno zalití přešlo na měření."): return
	if not await _capture("05-first-watering"): return
	if not await _tap(game.nav_buttons[3], "open_measurements"): return
	if not await _wait(1.0): return
	if not _check("measurements", game.active_screen == 3 and game.session.get_journey_step_id() == "grow_to_mature", "Měření otevřelo přirozené čekání na růst."): return
	if not await _observe("measurements", "06-measurements", 7.0): return
	if not await _tap(game.nav_buttons[0], "return_to_plants"): return
	if game.guided_tutorial.continue_button.is_visible_in_tree():
		if not await _tap(game.guided_tutorial.continue_button, "normal_let_it_grow"): return
	if not await _observe("growing", "07-growing", 7.0): return
	if not await _tap(game.nav_buttons[1], "open_storage"): return
	if not _check("storage", game.active_screen == 1, "Běžná navigace otevřela sklad."): return
	if not await _observe("storage", "08-storage", 7.0): return
	if not await _tap(game.nav_buttons[2], "open_shop"): return
	if not _check("shop", game.active_screen == 2, "Běžná navigace otevřela obchod."): return
	if not await _observe("shop", "09-shop", 7.0): return
	if not await _tap(game.nav_buttons[0], "return_for_teahouse"): return
	if game.plant_detail_panel.visible:
		if not await _tap(game.plant_detail_selector.get_child(0), "care_back_to_rack"): return
	if not await _tap(game.rack_player_room_button, "enter_teahouse"): return
	if not await _observe("teahouse_hub", "10-teahouse-map", 7.0): return
	if not await _tap(game.teahouse_hub.buttons.play, "level_brief"): return
	if not await _capture("11-level-brief"): return
	if not await _tap(game.teahouse_hub.buttons.start, "start_level"): return
	if not await _wait(1.0): return
	if not _check("teahouse_entry", is_instance_valid(game.teahouse_modal.view), "Původní čajovna vytvořila první minihru."): return
	var view: Control = game.teahouse_modal.view
	if not await _observe("teahouse_board", "12-teahouse-board", 7.0): return
	if not await _tap(view.hint_button, "visible_hint"): return
	if not await _capture("13-hint"): return
	var chain: Array = view.hint_chain.duplicate()
	if not _check("hint_chain", chain.size() >= 3, "Nápověda nabídla řetěz alespoň tří bylin."): return
	_set_phase("teahouse_drag")
	var moves_before: int = view.model.moves_left
	var score_before: int = view.model.score
	var from: Vector2 = view.get_global_transform_with_canvas() * (view.origin + view._center(int(chain[0])) * view.zoom)
	_push_touch(from, true)
	if not await _wait(0.15):
		_push_touch(from, false)
		return
	for index in range(1, chain.size()):
		var target: Vector2 = view.get_global_transform_with_canvas() * (view.origin + view._center(int(chain[index])) * view.zoom)
		if not await _drag(from, target):
			_push_touch(target, false)
			return
		from = target
	_push_touch(from, false)
	if not await _until(func(): return not view.busy, 10.0):
		_abort("Vyhodnocení syntetického tahu se nedokončilo.")
		return
	actions.append({"id": "hinted_synthetic_drag", "chain": chain, "moves_before": moves_before, "moves_after": view.model.moves_left, "score_before": score_before, "score_after": view.model.score, "seconds": _elapsed()})
	if not _check("matching_drag", view.model.moves_left == moves_before - 1 and view.model.score > score_before, "Jeden syntetický tah spotřeboval tah a zvýšil skóre."): return
	if not await _observe("teahouse_after_match", "14-one-match", 7.0): return
	if not await _tap(view.close_button, "leave_partial_level"): return
	if not await _tap(game.teahouse_hub.buttons.workshop, "open_workshop"): return
	if not await _observe("workshop", "15-workshop", 7.0): return
	if not await _tap(game.teahouse_hub.buttons.back, "back_to_garden"): return
	if not await _observe("garden_final", "16-garden", 7.0): return
	if not _check("viewport_preserved", str(get_tree().root.get_visible_rect()) == viewport_before, "Harness nezměnil rozměr viewportu."): return
	_finish("PASSED", "Dokončen krátký automatický průchod původní hrou. Fyzické ovládání ani dokončení pěstebního cyklu se netestovaly.")

func _set_phase(value: String, category := "navigation") -> void:
	if finished: return
	if performance_mode:
		_close_segment()
		phase_category = category
		segment_index = segments.size()
		segments.append({"id": segment_index, "phase": value, "category": category, "start_us": Time.get_ticks_usec() - started_us, "end_us": -1})
	phase = value
	last_frame_us = 0
	_write_report()
	if not performance_mode or category == "navigation": print("DEVICE_AUDIT_PHASE=", phase)

func _close_segment() -> void:
	if performance_mode and segment_index >= 0 and int(segments[segment_index].end_us) < 0:
		segments[segment_index].end_us = Time.get_ticks_usec() - started_us

func _elapsed() -> float:
	return float(Time.get_ticks_msec() - started_ms) / 1000.0

func _wait(seconds: float) -> bool:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while not finished and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	return not finished

func _until(predicate: Callable, seconds: float) -> bool:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while not finished and Time.get_ticks_msec() < deadline:
		if bool(predicate.call()): return true
		await get_tree().process_frame
	return false

func _check(id: String, ok: bool, detail: String) -> bool:
	if finished: return false
	checks.append({"id": id, "outcome": "PASSED" if ok else "FAILED", "detail": detail, "phase": phase, "seconds": _elapsed(), "state": _state()})
	if not ok: _abort("Nesplněná kontrola: " + id + " — " + detail)
	return ok

func _tap(button: Button, id: String) -> bool:
	if finished: return false
	if not is_instance_valid(button) or not button.is_visible_in_tree() or button.disabled:
		_abort("Ovládací prvek není dostupný: " + id)
		return false
	var point := button.get_global_rect().get_center()
	var ancestor := button.get_parent()
	while ancestor != null:
		if ancestor is ScrollContainer and not ancestor.get_global_rect().has_point(point):
			_abort("Ovládací prvek je mimo viditelný obsah: " + id)
			return false
		ancestor = ancestor.get_parent()
	actions.append({"id": id, "caption": GameLocale.text(button.text), "rect": str(button.get_global_rect()), "input": "synthetic_screen_touch_via_viewport", "seconds": _elapsed()})
	return await _tap_point(point, id)

func _tap_point(point: Vector2, id: String) -> bool:
	if finished: return false
	if performance_mode: _set_phase("navigate/" + id)
	if not get_tree().root.get_visible_rect().has_point(point):
		_abort("Syntetický vstup mimo viewport byl odmítnut: " + id)
		return false
	actions.append({"id": id + "_pointer", "position": str(point), "input": "synthetic_screen_touch_via_viewport", "seconds": _elapsed()})
	_push_touch(point, true)
	if not await _wait(0.12):
		_push_touch(point, false)
		return false
	_push_touch(point, false)
	return await _wait(0.65)

func _push_touch(point: Vector2, pressed: bool) -> void:
	if not permitted or refusing or (finished and pressed): return
	if performance_mode and phase_category == "steady":
		_abort("Syntetický vstup během klidného měření byl odmítnut.")
		return
	var event := InputEventScreenTouch.new()
	event.index = TOUCH_ID
	event.position = point
	event.pressed = pressed
	input_event_count += 1
	get_tree().root.push_input(event, true)

func _drag(from: Vector2, target: Vector2) -> bool:
	for step in range(1, 9):
		if finished: return false
		if performance_mode and phase_category == "steady":
			_abort("Syntetický tah během klidného měření byl odmítnut.")
			return false
		var event := InputEventScreenDrag.new()
		event.index = TOUCH_ID
		event.position = from.lerp(target, float(step) / 8.0)
		event.relative = (target - from) / 8.0
		input_event_count += 1
		get_tree().root.push_input(event, true)
		if not await _wait(0.035): return false
	return true

func _observe(id: String, capture_name: String, seconds: float) -> bool:
	if finished: return false
	if performance_mode:
		if not await _observe_performance(id): return false
		if render_mode and id in ["measurements", "storage", "shop"]:
			return await _observe_resolution_comparison(id)
		return true
	_set_phase(id)
	if not await _wait(seconds): return false
	return await _capture(capture_name)

func _observe_performance(id: String) -> bool:
	overlay.visible = false
	_set_phase("warmup/" + id, "warmup")
	var warmup_drawn := Engine.get_frames_drawn()
	var warm: bool
	if render_mode: warm = await _wait_render_warmup(warmup_drawn)
	else: warm = await _wait(PERFORMANCE_WARMUP_SECONDS)
	if not warm:
		overlay.visible = true
		if render_mode and not finished: _abort("Renderovací snímky se v limitu zahřátí neposunuly.")
		return false
	_set_phase("steady/" + id, "steady")
	active_steady_window = {"screen": id, "segment_id": segment_index, "first_raw_frame": raw_frames.size(), "writes_before": report_write_attempts, "readbacks_before": image_readbacks, "png_before": png_write_attempts, "inputs_before": input_event_count, "text_before": overlay_text_updates}
	if render_mode:
		active_steady_window["render_warmup_drawn_frames"] = Engine.get_frames_drawn() - warmup_drawn
		active_steady_window["resolution_variant"] = render_resolution_variant
	var completed := await _wait(PERFORMANCE_STEADY_SECONDS)
	var record := _finish_steady_window(completed)
	overlay.visible = true
	if not completed: return false
	_set_phase("after/" + id)
	return _check("clean_window_" + id, bool(record.overlay_hidden) and int(record.raw_frame_count) > 0 and int(record.report_writes) == 0 and int(record.image_readbacks) == 0 and int(record.png_writes) == 0 and int(record.input_events) == 0 and int(record.overlay_text_updates) == 0, "Patnáctisekundový úsek bez QA snímání, zápisů, vstupů a overlaye.")

func _finish_steady_window(completed: bool) -> Dictionary:
	if active_steady_window.is_empty(): return {}
	_close_segment()
	var measured_segment := int(active_steady_window.segment_id)
	var record := {"screen": active_steady_window.screen, "segment_id": measured_segment, "requested_seconds": PERFORMANCE_STEADY_SECONDS, "warmup_seconds": PERFORMANCE_WARMUP_SECONDS, "start_us": segments[measured_segment].start_us, "end_us": segments[measured_segment].end_us, "first_raw_frame": active_steady_window.first_raw_frame, "raw_frame_count": raw_frames.size() - int(active_steady_window.first_raw_frame), "completed": completed, "overlay_hidden": not overlay.visible, "report_writes": report_write_attempts - int(active_steady_window.writes_before), "image_readbacks": image_readbacks - int(active_steady_window.readbacks_before), "png_writes": png_write_attempts - int(active_steady_window.png_before), "input_events": input_event_count - int(active_steady_window.inputs_before), "overlay_text_updates": overlay_text_updates - int(active_steady_window.text_before)}
	if render_mode:
		record["render_warmup_drawn_frames"] = active_steady_window.get("render_warmup_drawn_frames", 0)
		record["resolution_variant"] = active_steady_window.get("resolution_variant", 0)
	steady_windows.append(record)
	active_steady_window.clear()
	return record

func _capture(capture_name: String) -> bool:
	if finished: return false
	if performance_mode:
		milestones.append({"id": capture_name, "at_us": Time.get_ticks_usec() - started_us, "state": _state()})
		return true
	var draws_before := completed_draws
	overlay.visible = false
	var drawn := await _until(func(): return completed_draws > draws_before, 4.0)
	if not drawn:
		overlay.visible = true
		if not finished: _abort("Renderer nedokončil snímek v limitu: " + capture_name)
		return false
	image_readbacks += 1
	var picture := get_tree().root.get_texture().get_image()
	overlay.visible = true
	if picture == null or picture.is_empty():
		_abort("Renderer neposkytl snímek: " + capture_name)
		return false
	var relative := capture_name + ".png"
	png_write_attempts += 1
	var result := picture.save_png(output_directory.path_join(relative))
	screenshots.append({"file": relative, "outcome": "SAVED" if result == OK else "FAILED", "error_code": result, "phase": phase, "seconds": _elapsed(), "state": _state()})
	if result != OK:
		_abort("Uložení snímku se nezdařilo: " + capture_name)
		return false
	files_to_archive.append(relative)
	_write_report()
	return true

func _on_frame_drawn() -> void:
	completed_draws += 1

func _state() -> Dictionary:
	var current := get_tree().current_scene
	var state := {"scene": current.scene_file_path if is_instance_valid(current) else "none", "language": GameLocale.language}
	if not is_instance_valid(game) or game.get("session") == null: return state
	state.merge({"journey": game.session.get_journey_step_id(), "intro_completed": game.session.intro_completed, "active_screen": game.active_screen, "location": game.garden_location_id, "growth_percent": game.session.plant.growth_percent, "moisture": game.session.plant.moisture, "coins": game.session.coins, "save_load_status": SaveManager.last_load_status, "save_writes_blocked": SaveManager.writes_blocked, "save_error": SaveManager.last_save_error_message})
	return state

func _metrics() -> Dictionary:
	var result := {}
	for key in frame_samples:
		var values: Array = frame_samples[key]
		if values.is_empty(): continue
		var sorted := values.duplicate()
		sorted.sort()
		var total := 0.0
		for value in values: total += float(value)
		result[key] = {"outcome": "INFO", "samples": values.size(), "interval_ms_mean": total / values.size(), "interval_ms_p50": sorted[clampi(ceili(values.size() * 0.50) - 1, 0, values.size() - 1)], "interval_ms_p95": sorted[clampi(ceili(values.size() * 0.95) - 1, 0, values.size() - 1)], "interval_ms_p99": sorted[clampi(ceili(values.size() * 0.99) - 1, 0, values.size() - 1)], "interval_ms_max": sorted[-1]}
	return result

func _report() -> Dictionary:
	var result := _base_report()
	if performance_mode:
		result.schema = 2
		result["mode"] = "performance"
		result["milestones"] = milestones
		result.performance.description = "Main-loop frame intervals, not GPU timings or an FPS acceptance test. Steady windows exclude synthetic input, QA overlay updates, harness image readback, PNG capture and report writes. Original game activity remains enabled."
		result.performance["clock"] = "Monotonic microseconds relative to autoload entry. Each frame belongs entirely to one segment; the first interval after each segment switch is omitted."
		result.performance["raw_frame_columns"] = ["start_us", "end_us", "interval_us", "segment_id"]
		result.performance["raw_frames"] = raw_frames
		result.performance["segments"] = segments
		result.performance["steady_windows"] = steady_windows
		result.performance["instrumentation"] = {"harness_image_readbacks": image_readbacks, "harness_png_writes": png_write_attempts, "report_write_attempts": report_write_attempts, "raw_sampling": "Two in-memory array appends per measured frame; no steady-window UI updates or file writes.", "original_game_io": "Unmodified game may save progress or perform its own I/O. Original startup cloud transition retains its built-in image readback outside the steady windows."}
		result.not_run["fps_target_acceptance"] = {"outcome": "NOT_RUN", "reason": "Measured frame intervals are INFO; no 60 FPS or other acceptance target is asserted."}
		result.not_run["crash_free_claim"] = {"outcome": "NOT_RUN", "reason": "Completed route is not an audit of Android OS/crash logs."}
		result.limits.append("No harness screenshots or report writes occur during the performance route; the final report and ZIP are created after sampling ends.")
	if render_mode:
		result.schema = 3
		result.mode = "render"
		result["render_telemetry"] = _render_report()
		result.performance.instrumentation.raw_sampling = "In-memory frame interval and render telemetry arrays. RenderingServer queries every sampled frame; cached engine monitors at most once per second. Profiling adds overhead."
		result.limits.append("Temporary mode-only viewport-resolution comparisons preserve checked logical geometry and restore the original mode. A raster-resolution response is diagnostic evidence, not a direct GPU measurement or proof of cause.")
	return result

func _base_report() -> Dictionary:
	var manual := {}
	for id in ["physical_speaker", "heat_and_battery", "real_touch", "real_suspend_resume", "ad_rewards", "production_save_preservation", "first_growing_cycle_completion", "visual_acceptance", "cs_en_full_tour", "save_reload_roundtrip"]:
		manual[id] = {"outcome": "NOT_RUN", "reason": "Outside this bounded isolated synthetic QA route."}
	return {"schema": 1, "phase": phase, "outcome": outcome, "message": message, "elapsed_seconds": _elapsed(), "finished_at_utc": Time.get_datetime_string_from_system(true) if finished else "", "platform": OS.get_name(), "model": OS.get_model_name(), "engine": Engine.get_version_info(), "application_name": ProjectSettings.get_setting("application/config/name"), "application_version": ProjectSettings.get_setting("application/config/version"), "profile": OS.get_user_data_dir(), "production_startup": ProjectSettings.get_setting("application/run/main_scene"), "input_route": "Synthetic InputEventScreenTouch/InputEventScreenDrag sent only to this application's root Viewport.push_input(event, true). No operating-system input.", "isolation": {"guard_passed": permitted, "existing_profile_refused": refusing, "no_profile_reset": true, "pause_observed": pause_observed}, "checks": checks, "actions": actions, "screenshots": screenshots, "errors": errors, "performance": {"outcome": "INFO", "description": "Main-loop frame intervals include QA overlay and capture overhead. No invented pass thresholds. This is not GPU timing or a physical comfort assessment.", "scenes": _metrics()}, "not_run": manual, "limits": ["An automated source-aware route does not prove that a person understands or can discover the UI.", "Synthetic in-app events do not prove physical touchscreen operation.", "Original production package and its save data are not read, installed over, imported or tested.", "No network, external control, OS settings, storage permissions or security bypass is requested by this harness.", "Only one hinted match is played; no minigame reward is claimed.", "No fixtures, session progress setters, time acceleration or destructive resets are used.", "After completion the QA scene tree is paused to preserve the observed end state."], "final_state": _state()}

func _write_report() -> bool:
	if not permitted or refusing: return false
	if performance_mode and not finished: return true
	report_write_attempts += 1
	var file := FileAccess.open(report_file, FileAccess.WRITE)
	if file == null:
		if not errors.has("Report write failed"): errors.append("Report write failed")
		return false
	file.store_string(JSON.stringify(_report(), "\t"))
	file.flush()
	var error := file.get_error()
	file.close()
	if error != OK:
		if not errors.has("Report write failed"): errors.append("Report write failed")
		return false
	return true

func _abort(detail: String) -> void:
	if finished or finalizing: return
	errors.append(detail)
	_finish("FAILED", detail)

func _finish(result: String, detail: String) -> void:
	if finished or finalizing: return
	finalizing = true
	if performance_mode:
		_finish_steady_window(false)
		_close_segment()
		overlay.visible = true
	finished = true
	_stop_render_profiling()
	if render_mode and not active_resolution_comparison.is_empty():
		active_resolution_comparison["outcome"] = "ABORTED"
		active_resolution_comparison["reason"] = "Run stopped during the resolution diagnostic; owned mode restored before final report."
		active_resolution_comparison["original_mode_restored"] = get_tree().root.content_scale_mode == render_original_scale_mode
		active_resolution_comparison["restored_without_post_abort_render_validation"] = true
		resolution_comparisons.append(active_resolution_comparison)
		active_resolution_comparison = {}
	outcome = result
	message = detail
	if result == "PASSED" and not errors.is_empty():
		outcome = "FAILED"
		message = "Trasa skončila, ale zápis důkazů obsahuje chyby."
	if touch_emulation_changed:
		Input.emulate_mouse_from_touch = previous_touch_emulation
		touch_emulation_changed = false
	get_tree().paused = true
	var report_saved := _write_report()
	var archive_error: Error = _make_archive() if report_saved else ERR_FILE_CANT_WRITE
	archive_ready = archive_error == OK
	if archive_error != OK:
		errors.append("ZIP creation error: " + str(archive_error))
		outcome = "FAILED"
		message += " ZIP reportu se nepodařilo dokončit."
		_write_report()
	_show_summary()
	print("DEVICE_AUDIT_FINISHED=", outcome, " SECONDS=", _elapsed(), " REPORT=", ProjectSettings.globalize_path(report_file))

func _make_archive() -> Error:
	if not permitted or refusing: return ERR_UNAUTHORIZED
	var packer := ZIPPacker.new()
	var error := packer.open(archive_file)
	if error != OK: return error
	var members: Array[String] = ["report.json"]
	members.append_array(files_to_archive)
	for member in members:
		var bytes := FileAccess.get_file_as_bytes(output_directory.path_join(member))
		if bytes.is_empty():
			packer.close()
			return ERR_FILE_CANT_READ
		error = packer.start_file(member)
		if error != OK:
			packer.close()
			return error
		error = packer.write_file(bytes)
		if error == OK: error = packer.close_file()
		if error != OK:
			packer.close()
			return error
	return packer.close()

func _build_overlay() -> void:
	overlay = CanvasLayer.new()
	overlay.layer = 250
	add_child(overlay)
	progress_panel = PanelContainer.new()
	progress_panel.position = Vector2(8, 6)
	progress_panel.custom_minimum_size = Vector2(300, 42)
	progress_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	progress_panel.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.035, 0.06, 0.1, 0.90)
	style.content_margin_left = 9
	style.content_margin_right = 9
	style.content_margin_top = 5
	style.content_margin_bottom = 5
	progress_panel.add_theme_stylebox_override("panel", style)
	overlay.add_child(progress_panel)
	progress_label = Label.new()
	progress_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	progress_label.add_theme_font_size_override("font_size", 12)
	progress_label.add_theme_color_override("font_color", Color.WHITE)
	progress_panel.add_child(progress_label)
	progress_label.text = "BAZAL QA · kontrola izolace"

func _show_summary() -> void:
	progress_panel.hide()
	var shade := ColorRect.new()
	shade.color = Color(0.025, 0.05, 0.08, 0.96)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	shade.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	overlay.add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var column := VBoxContainer.new()
	shade.add_child(column)
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	column.offset_left = 24
	column.offset_top = 70
	column.offset_right = -24
	column.offset_bottom = -30
	column.add_theme_constant_override("separation", 16)
	var title := Label.new()
	title.text = ("BAZAL QA RENDER\n" if render_mode else ("BAZAL QA PERFORMANCE\n" if performance_mode else "BAZAL QA\n")) + outcome
	title.add_theme_font_size_override("font_size", 25)
	title.add_theme_color_override("font_color", Color("#a9e6c1") if outcome == "PASSED" else Color("#ffcf8c"))
	column.add_child(title)
	var body := Label.new()
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_theme_font_size_override("font_size", 16)
	body.text = message + "\n\nKontroly: %d · Snímky: %d\nDoba: %.0f s\n\nSyntetické vstupy uvnitř aplikace.\nNOT RUN: fyzický dotyk, reproduktor, teplota, skutečné uspání, reklamní odměny a původní herní uložená data." % [checks.size(), screenshots.size(), _elapsed()]
	if performance_mode:
		body.text = "Automatická trasa: %s\nKlidné úseky: %d · Doba: %.0f s\nBez QA snímání během měření.\n\n%s\n\nVýkon je INFO. Report nepotvrzuje 60 FPS ani nepřítomnost pádů systému. Fyzický dotyk, zvuk, teplota, uspání a produkční uložená data se netestovaly." % [outcome, steady_windows.size(), _elapsed(), message]
	if not previous_report.is_empty():
		body.text += "\n\nPředchozí report: %s · %.0f s" % [str(previous_report.get("outcome", "UNKNOWN")), float(previous_report.get("elapsed_seconds", 0.0))]
	column.add_child(body)
	save_button = Button.new()
	save_button.text = "ULOŽIT QA REPORT (ZIP)"
	save_button.custom_minimum_size.y = 62
	save_button.disabled = not permitted or not archive_ready
	save_button.pressed.connect(_choose_export)
	column.add_child(save_button)
	export_status = Label.new()
	export_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	export_status.add_theme_font_size_override("font_size", 13)
	export_status.text = "Export obsahuje jen vlastní QA report a snímky. Místo zvolíš v systémovém dialogu."
	if performance_mode: export_status.text = "Export obsahuje vlastní report s časy jednotlivých snímků, bez PNG. Místo zvolíš v systémovém dialogu."
	column.add_child(export_status)

func _choose_export() -> void:
	if not permitted or export_open or not archive_ready: return
	if not DisplayServer.has_feature(DisplayServer.FEATURE_NATIVE_DIALOG_FILE):
		export_status.text = "Systémový výběr souboru není dostupný. ZIP zůstává ve vlastní složce QA."
		return
	export_open = true
	save_button.disabled = true
	if is_instance_valid(game): game.external_file_picker_open = true
	var error := DisplayServer.file_dialog_show("Uložit QA report Bazal", "", archive_file.get_file(), false, DisplayServer.FILE_DIALOG_MODE_SAVE_FILE, PackedStringArray(["*.zip;QA report ZIP;application/zip"]), _export_selected)
	if error != OK:
		export_open = false
		save_button.disabled = false
		if is_instance_valid(game): game.external_file_picker_open = false
		export_status.text = "Systémový dialog se nepodařilo otevřít: " + str(error)

func _export_selected(accepted: bool, paths: PackedStringArray, _filter: int) -> void:
	export_open = false
	save_button.disabled = false
	if is_instance_valid(game): game.external_file_picker_open = false
	if not accepted or paths.is_empty():
		export_status.text = "Export byl zrušen. Interní QA report zůstal zachován."
		return
	if not permitted or not archive_ready:
		export_status.text = "Export není povolen nebo vlastní QA ZIP není připraven."
		return
	var destination := paths[0]
	# Godot opens the selected Android content URI through its document provider.
	if not destination.begins_with("content://"):
		var normalized := destination.replace("\\", "/").to_lower().simplify_path()
		var own_profile := OS.get_user_data_dir().replace("\\", "/").to_lower().simplify_path()
		if normalized.begins_with(own_profile + "/") or normalized.begins_with("user://") or normalized.begins_with("res://") or normalized.contains("/godot/app_userdata/") or normalized.contains("/com.howtogrow.game/") or normalized.get_extension() != "zip":
			export_status.text = "Export do interního profilu není povolen. Vyber jiné umístění."
			return
	var bytes := FileAccess.get_file_as_bytes(archive_file)
	if bytes.is_empty():
		export_status.text = "QA ZIP se nepodařilo přečíst."
		return
	var result := _write_verified_export(destination, bytes)
	var receipt_saved := _record_export_receipt(result, destination.begins_with("content://"))
	if bool(result.ok):
		export_status.text = "QA ZIP byl uložen a znovu ověřen: %d B, SHA-256 souhlasí." % int(result.expected_bytes)
	else:
		export_status.text = "Export nelze potvrdit (%s). Interní QA report zůstal zachován. Vyber jiné umístění a zkus export znovu." % str(result.stage)
	if not receipt_saved:
		export_status.text += " Interní diagnostický záznam se nepodařilo uložit."

func _write_verified_export(destination: String, bytes: PackedByteArray) -> Dictionary:
	var result := {"ok": false, "stage": "source", "expected_bytes": bytes.size(), "written_bytes": 0, "read_bytes": 0, "store_buffer_ok": false, "write_error": OK, "read_error": OK, "expected_sha256": _bytes_sha256(bytes), "actual_sha256": ""}
	if bytes.is_empty() or str(result.expected_sha256).is_empty(): return result
	var output := FileAccess.open(destination, FileAccess.WRITE)
	if output == null:
		result.stage = "open_write"
		result.write_error = FileAccess.get_open_error()
		return result
	result.store_buffer_ok = output.store_buffer(bytes)
	output.flush()
	result.write_error = output.get_error()
	result.written_bytes = output.get_length()
	output.close()
	if not bool(result.store_buffer_ok) or int(result.write_error) != OK or int(result.written_bytes) != bytes.size():
		result.stage = "write_verify"
		return result
	result.merge(_verify_export_readback(destination, bytes.size(), str(result.expected_sha256)), true)
	return result

func _verify_export_readback(destination: String, expected_bytes: int, expected_sha256: String) -> Dictionary:
	var result := {"ok": false, "stage": "open_read", "read_bytes": 0, "read_error": OK, "actual_sha256": ""}
	var source := FileAccess.open(destination, FileAccess.READ)
	if source == null:
		result.read_error = FileAccess.get_open_error()
		return result
	if source.get_length() != expected_bytes:
		result.stage = "read_length"
		result.read_bytes = source.get_length()
		source.close()
		return result
	var digest := HashingContext.new()
	if digest.start(HashingContext.HASH_SHA256) != OK:
		result.stage = "read_hash"
		source.close()
		return result
	# Stream the verification so the phone need not hold two complete ZIPs.
	while int(result.read_bytes) < expected_bytes:
		var chunk := source.get_buffer(mini(65536, expected_bytes - int(result.read_bytes)))
		result.read_error = source.get_error()
		if chunk.is_empty() or int(result.read_error) != OK:
			result.stage = "read_incomplete"
			source.close()
			return result
		result.read_bytes = int(result.read_bytes) + chunk.size()
		if digest.update(chunk) != OK:
			result.stage = "read_hash"
			source.close()
			return result
	source.close()
	result.actual_sha256 = digest.finish().hex_encode()
	result.ok = int(result.read_bytes) == expected_bytes and str(result.actual_sha256) == expected_sha256
	result.stage = "verified" if bool(result.ok) else "read_hash"
	return result

func _bytes_sha256(bytes: PackedByteArray) -> String:
	if bytes.is_empty(): return ""
	var digest := HashingContext.new()
	if digest.start(HashingContext.HASH_SHA256) != OK or digest.update(bytes) != OK: return ""
	return digest.finish().hex_encode()

func _record_export_receipt(result: Dictionary, android_document: bool) -> bool:
	if not permitted: return false
	# Deliberately omit the selected path/URI and leave report.json and ZIP intact.
	var receipt := {"utc": Time.get_datetime_string_from_system(true), "destination_kind": "android_document" if android_document else "selected_file"}
	for key in ["ok", "stage", "expected_bytes", "written_bytes", "read_bytes", "store_buffer_ok", "write_error", "read_error", "expected_sha256", "actual_sha256"]:
		receipt[key] = result.get(key)
	var mode := FileAccess.READ_WRITE if FileAccess.file_exists(receipt_file) else FileAccess.WRITE
	var file := FileAccess.open(receipt_file, mode)
	if file == null: return false
	file.seek_end()
	var stored := file.store_buffer((JSON.stringify(receipt) + "\n").to_utf8_buffer())
	file.flush()
	var error := file.get_error()
	file.close()
	return stored and error == OK
