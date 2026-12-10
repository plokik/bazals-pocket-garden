extends RefCounted
## One background resource load, joined by the owning startup screen.
## A synchronous ResourceLoader call inside one worker avoids the stranded
## LoadTokens seen with load_threaded_request in our Godot 4.7 startup graph.
## The worker never reads or changes the active scene tree.

var scene: PackedScene
var finished := false
var _worker: Thread

func start(path: String) -> Error:
	if _worker != null:
		return ERR_BUSY
	scene = null
	finished = false
	if not ResourceLoader.exists(path,"PackedScene"):
		finished = true
		return ERR_FILE_NOT_FOUND
	_worker = Thread.new()
	var error := _worker.start(_load_scene.bind(path))
	if error != OK:
		_worker = null
		finished = true
	return error

func poll() -> void:
	if _worker == null or _worker.is_alive():
		return
	scene = _worker.wait_to_finish() as PackedScene
	_worker = null
	finished = true

func close() -> void:
	# The owner keeps the main loop running until poll reports completion,
	# including close requests. A resource worker can require main-thread
	# callbacks, so the startup screen must not block its loop to cancel it.
	# Collect any finished-but-unpolled result before releasing the Thread.
	if _worker != null:
		_worker.wait_to_finish()
	_worker = null
	scene = null
	finished = true

static func _load_scene(path: String) -> Resource:
	return ResourceLoader.load(path,"PackedScene")
