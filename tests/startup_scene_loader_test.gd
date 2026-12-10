extends RefCounted
const Loader := preload("res://scripts/startup_scene_loader.gd")

static func run(tree: SceneTree, check: Callable) -> void:
	var path := "user://startup_loader_fixture.tscn"
	var previous: Variant = FileAccess.get_file_as_bytes(path) if FileAccess.file_exists(path) else null
	var node := Node.new()
	node.name = "LoadedFixture"
	var fixture := PackedScene.new()
	fixture.pack(node)
	node.free()
	check.call(ResourceSaver.save(fixture,path) == OK,"Startup loader: isolated fixture is saved")
	fixture = null
	var original := FileAccess.get_file_as_bytes(path)
	var loader := Loader.new()
	check.call(loader.start(path) == OK,"Startup loader: starts background scene loading")
	check.call(loader.start(path) == ERR_BUSY,"Startup loader: rejects overlapping requests without replacing the active worker")
	var deadline := Time.get_ticks_msec()+5000
	while not loader.finished and Time.get_ticks_msec() < deadline:
		loader.poll()
		await tree.process_frame
	check.call(loader.finished and loader.scene != null,"Startup loader: joins the worker before publishing its PackedScene")
	if loader.scene != null:
		var instance := loader.scene.instantiate()
		check.call(instance.name == "LoadedFixture" and not instance.is_inside_tree(),"Startup loader: loads the intended scene without adding it to the tree")
		instance.free()
	loader.close()
	loader.close()
	check.call(loader.finished and loader.scene == null,"Startup loader: repeated close is safe and releases the loaded scene")
	check.call(loader.start(path) == OK,"Startup loader: a closed loader can start a fresh request")
	while loader._worker.is_alive():
		await tree.process_frame
	loader.close()
	check.call(loader.finished and loader.scene == null,"Startup loader: close collects a completed but unpolled request and discards its result")
	check.call(loader.start("user://missing-startup-fixture.tscn") == ERR_FILE_NOT_FOUND and loader.finished and loader.scene == null,"Startup loader: missing scene fails without leaving a worker or stale result")
	loader.poll()
	loader.close()
	check.call(FileAccess.get_file_as_bytes(path) == original,"Startup loader: scene loading and cancellation never write the resource")
	if previous == null:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	else:
		FileAccess.open(path,FileAccess.WRITE).store_buffer(previous)
