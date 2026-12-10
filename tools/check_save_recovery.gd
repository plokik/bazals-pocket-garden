extends SceneTree
var checks := 0
var failures := 0
func _initialize() -> void: call_deferred("_run")
func _check(ok: bool, caption: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(caption)
func _run() -> void:
	await preload("res://tests/save_recovery_confirmation_test.gd").run(self,_check)
	print("SAVE_RECOVERY_CHECKS=%d FAILURES=%d" % [checks,failures])
	preload("res://tests/tea_pour_boundaries_test.gd").run(_check)
	print("STABILIZATION_FOCUSED_CHECKS=%d FAILURES=%d" % [checks,failures])
	quit(0 if failures == 0 else 1)
