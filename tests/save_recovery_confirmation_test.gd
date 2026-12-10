extends RefCounted
## Production recovery UI + autosave path, with byte-for-byte disk protection.
const Files := preload("res://tests/teahouse_integration_test.gd")
const Presenter := preload("res://scripts/ui/save_recovery_presenter.gd")

static func _frames(tree: SceneTree, count := 5) -> void:
	for frame in count: await tree.process_frame

static func _write(path: String, value: String) -> void:
	var file := FileAccess.open(path,FileAccess.WRITE)
	file.store_string(value)
	file.close()

static func _tap(tree: SceneTree, viewport: SubViewport, button: Button) -> void:
	var point: Vector2 = button.get_global_transform_with_canvas()*(button.size*.5)
	Files._touch(viewport,point,true)
	await _frames(tree,1)
	Files._touch(viewport,point,false)
	await _frames(tree)

static func run(tree: SceneTree, check: Callable) -> void:
	var files := Files._files()
	var previous_language := GameLocale.language
	var state := [SaveManager.writes_blocked,SaveManager.last_load_status,SaveManager.last_load_message,SaveManager.last_save_error_message,SaveManager.last_successful_save_unix,SaveManager.last_load_offline_seconds_applied]
	for language in ["cs","en"]:
		GameLocale.set_language(language,false)
		for status in [SaveManager.STATUS_CORRUPT,SaveManager.STATUS_UNSUPPORTED]:
			for path in files:
				if FileAccess.file_exists(path): DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
			_write(SaveManager.SAVE_PATH,"{broken-primary" if status == SaveManager.STATUS_CORRUPT else JSON.stringify({"schema":GameSession.SAVE_SCHEMA+1}))
			_write(SaveManager.BACKUP_PATH,"{protected-backup")
			_write(SaveManager.RECOVERY_PATH,"retained recovery copy")
			var protected_files := Files._files()
			var viewport := SubViewport.new()
			viewport.size = Vector2i(432,960)
			viewport.handle_input_locally = true
			tree.root.add_child(viewport)
			var game = load("res://main.tscn").instantiate()
			viewport.add_child(game)
			await _frames(tree,10)
			game.set_process(false)
			var original_session: GameSession = game.session
			var label := "Recovery %s %s" % [language,status]
			check.call(SaveManager.writes_blocked and SaveManager.last_load_status == status and game.save_recovery_open,label+": skutečný start chrání poškozenou nebo novější uloženou hru")
			check.call(not game.save_recovery_confirm_armed and game.save_recovery_confirm_button.text == Presenter.INITIAL_BUTTON_TEXT,label+": dialog začíná prvním potvrzením")
			await _tap(tree,viewport,game.save_recovery_confirm_button)
			check.call(game.save_recovery_confirm_armed and game.save_recovery_confirm_button.text == Presenter.CONFIRM_BUTTON_TEXT,label+": skutečný první dotyk vyžádá druhé potvrzení")
			for tick in range(3):
				game._process(15.1)
				await _frames(tree)
				check.call(game.save_recovery_confirm_armed and game.save_recovery_label.text == Presenter.CONFIRM_NOTICE and game.save_recovery_confirm_button.text == Presenter.CONFIRM_BUTTON_TEXT,label+": autosave %d zachová druhý krok i text varování" % (tick+1))
				check.call(Files._files() == protected_files and game.session == original_session and SaveManager.writes_blocked,label+": automatický pokus %d nemění žádné uložené bajty ani relaci" % (tick+1))
			game._save_current_session(false)
			game._apply_resume_elapsed(5.0)
			check.call(game.save_recovery_confirm_armed and game.save_recovery_open and Files._files() == protected_files,label+": tichý zápis a návrat z pozadí zachovají rozhodnutí i data")
			game._close_save_recovery()
			game._open_save_recovery()
			check.call(not game.save_recovery_confirm_armed and game.save_recovery_confirm_button.text == Presenter.INITIAL_BUTTON_TEXT,label+": zavření a nové otevření vyžaduje obě potvrzení znovu")
			await _tap(tree,viewport,game.save_recovery_confirm_button)
			game._process(15.1)
			await _frames(tree)
			check.call(Files._files() == protected_files,label+": před konečným souhlasem zůstávají všechny soubory nedotčené")
			await _tap(tree,viewport,game.save_recovery_confirm_button)
			var saved: Variant = JSON.parse_string(FileAccess.get_file_as_string(SaveManager.SAVE_PATH))
			check.call(not SaveManager.writes_blocked and not game.save_recovery_open and game.session != original_session,label+": teprve druhý skutečný dotyk vytvoří novou relaci")
			check.call(saved is Dictionary and int(saved.get("schema",0)) == GameSession.SAVE_SCHEMA and int(saved.get("xp",-1)) == 0,label+": nová hra je čitelná a uložená ve správném schématu")
			check.call(game.is_garden_handover_active and not game.session.intro_completed,label+": nová hra otevře skutečný začátek tutorialu")
			viewport.queue_free()
			await _frames(tree)
	# Windows can reproduce a real filesystem denial without mocking SaveManager.
	# The same blocked-write decision is shared by every platform.
	if OS.has_feature("windows"):
		_write(SaveManager.SAVE_PATH,"{read-only-protected-primary")
		_write(SaveManager.BACKUP_PATH,"{read-only-case-backup")
		var catalog := preload("res://scripts/plant_catalog_repository.gd").new().load_catalog()
		SaveManager.load_session(catalog)
		var protected_primary := FileAccess.get_file_as_bytes(SaveManager.SAVE_PATH)
		var readonly_error := FileAccess.set_read_only_attribute(SaveManager.SAVE_PATH,true)
		check.call(readonly_error == OK,"Recovery: test vytvoří skutečný soubor chráněný proti odstranění")
		var discarded := SaveManager.discard_unreadable_save_for_new_game()
		check.call(not discarded,"Recovery: skutečné odmítnutí odstranění se nehlásí jako úspěch")
		check.call(SaveManager.writes_blocked and SaveManager.last_load_status == SaveManager.STATUS_CORRUPT,"Recovery: neúspěšné odstranění ponechá ochranu zápisu a původní stav")
		check.call(FileAccess.get_file_as_bytes(SaveManager.SAVE_PATH) == protected_primary,"Recovery: neodstranitelný soubor zůstane bajtově nedotčený")
		check.call(FileAccess.set_read_only_attribute(SaveManager.SAVE_PATH,false) == OK,"Recovery: test obnoví zapisovatelnost svého izolovaného souboru")
	Files._restore_files(files)
	GameLocale.set_language(previous_language,false)
	SaveManager.writes_blocked = state[0]
	SaveManager.last_load_status = state[1]
	SaveManager.last_load_message = state[2]
	SaveManager.last_save_error_message = state[3]
	SaveManager.last_successful_save_unix = state[4]
	SaveManager.last_load_offline_seconds_applied = state[5]
