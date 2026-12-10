extends SceneTree
## Read-only deterministic model audit. No GameSession, saves or balance edits.
## Run: Godot --headless --path . --script res://tools/check_teahouse_balance.gd -- --samples=128
const Board := preload("res://scripts/teahouse/tea_board_model.gd")
const Levels := preload("res://scripts/teahouse/tea_levels.gd")
const TeaView := preload("res://scripts/teahouse/tea_game.gd")
const POLICIES := ["hint_triple", "goal_triple", "noisy_goal_triple", "blind_triple", "goal_long"]
const SEED_STEP := 104729
var samples := 128
var failures: Array[String] = []
var neighbors: Array = []
var hint_view


func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--samples="):
			samples = clampi(int(argument.get_slice("=", 1)), 1, 1000)
	call_deferred("_run")


func _run() -> void:
	var started := Time.get_ticks_msec()
	var original_definitions := Levels.LEVELS.duplicate(true)
	for index in range(Board.COLS * Board.ROWS):
		var adjacent: Array[int] = []
		for other in range(Board.COLS * Board.ROWS):
			if index != other and maxi(absi(index % Board.COLS - other % Board.COLS), absi(index / Board.COLS - other / Board.COLS)) == 1:
				adjacent.append(other)
		neighbors.append(adjacent)
	hint_view = TeaView.new()
	var rows: Array[Dictionary] = []
	var attempts := 0
	for suite in ["authored", "seed_sweep"]:
		for level_id in range(1, Levels.COUNT + 1):
			for policy_index in range(POLICIES.size()):
				var policy: String = POLICIES[policy_index]
				var count := 1 if suite == "authored" and policy == "hint_triple" else samples
				var outcomes: Array[Dictionary] = []
				for sample in range(count):
					var definition := Levels.get_level(level_id)
					if suite == "seed_sweep": definition.seed = int(definition.seed) + sample * SEED_STEP
					var policy_seed := 71029 + level_id * 1000003 + sample * 8191 + policy_index * 97
					var outcome := _attempt(definition, policy, policy_seed)
					outcomes.append(outcome)
					attempts += 1
					if sample == 0:
						_expect(outcome == _attempt(definition, policy, policy_seed), "Deterministic repeat differs: %s/%d/%s" % [suite, level_id, policy])
				var row := _summary(suite, level_id, policy, outcomes)
				rows.append(row)
				print("TEA_BALANCE_ROW=" + JSON.stringify(row))
	_expect(Levels.LEVELS == original_definitions, "Audit mutated shared level definitions")
	var pouring := _pour_probe()
	hint_view.free()
	var summary := {"godot": Engine.get_version_info().string, "samples": samples, "seed_step": SEED_STEP, "attempts": attempts, "repeat_checks": rows.size(), "elapsed_seconds": (Time.get_ticks_msec() - started) / 1000.0, "failures": failures, "pour_probe": pouring}
	print("TEA_BALANCE_SUMMARY=" + JSON.stringify(summary))
	print("TEAHOUSE_BALANCE_PASSED=%d FAILURES=%d" % [attempts, failures.size()])
	quit(0 if failures.is_empty() else 1)


func _expect(condition: bool, message: String) -> void:
	if not condition and failures.size() < 30: failures.append(message)


func _triples(board: Array[int]) -> Array:
	var result: Array = []
	var seen: Dictionary = {}
	for start in range(board.size()):
		for middle: int in neighbors[start]:
			if board[middle] != board[start]: continue
			for finish: int in neighbors[middle]:
				if finish == start or board[finish] != board[start]: continue
				var path: Array[int] = [start, middle, finish]
				var canonical := path.duplicate()
				canonical.sort()
				var key := str(canonical)
				if not seen.has(key):
					seen[key] = true
					result.append(path)
	return result


func _need(model: RefCounted, herb: int) -> int:
	return maxi(0, int(model.goals.get(herb, 0)) - int(model.collected.get(herb, 0)))


func _pick(model: RefCounted, policy: String, rng: RandomNumberGenerator, triples: Array) -> Array[int]:
	if policy == "hint_triple":
		hint_view.model = model
		return hint_view.find_needed_chain()
	var needed: Array = []
	for path: Array in triples:
		if _need(model, model.board[path[0]]) > 0: needed.append(path)
	var pool: Array = needed if not needed.is_empty() else triples
	if policy == "blind_triple" or (policy == "noisy_goal_triple" and rng.randf() < 0.25): pool = triples
	if policy != "goal_long": return pool[rng.randi_range(0, pool.size() - 1)]
	# Local bounded greedy paths only: 3 random extensions per starting cell,
	# capped at 12 cells. No future-board search and no RNG peeking.
	var best: Array[int] = []
	var best_value := -1
	for start in range(model.board.size()):
		for rollout in range(3):
			var path: Array[int] = [start]
			while path.size() < 12:
				var choices: Array[int] = []
				for next: int in neighbors[path[-1]]:
					if model.board[next] == model.board[start] and not path.has(next): choices.append(next)
				if choices.is_empty(): break
				path.append(choices[rng.randi_range(0, choices.size() - 1)])
			if path.size() < 3: continue
			var value := mini(_need(model, model.board[start]), path.size()) * 100 + path.size()
			if value > best_value:
				best = path
				best_value = value
	return best if not best.is_empty() else pool[0]


func _attempt(definition: Dictionary, policy: String, policy_seed: int) -> Dictionary:
	var model := Board.new()
	model.reset_level(definition)
	var rng := RandomNumberGenerator.new()
	rng.seed = policy_seed
	var turns := 0
	var wasted := 0
	var starved := 0
	var reshuffles := 0
	var trace: Array = [model.board.duplicate()]
	while model.phase == "matching" and turns < int(definition.moves):
		var triples := _triples(model.board)
		if triples.is_empty():
			_expect(false, "No legal triple: level %d seed %d policy %s" % [definition.id, definition.seed, policy])
			break
		var useful := false
		for path: Array in triples:
			if _need(model, model.board[path[0]]) > 0: useful = true; break
		if not useful: starved += 1
		var path := _pick(model, policy, rng, triples)
		if path.is_empty():
			_expect(false, "Policy found no path: %s" % policy)
			break
		if _need(model, model.board[path[0]]) == 0: wasted += 1
		var result := model.submit_chain(path)
		_expect(bool(result.accepted), "Production model rejected audit path: %s" % policy)
		if not result.accepted: break
		if result.reshuffled: reshuffles += 1
		trace.append(path.duplicate())
		turns += 1
		_expect(model.board.size() == 36 and model.moves_left == int(definition.moves) - turns, "Board shape or move accounting drift")
	var remaining_need := 0
	for herb in model.goals: remaining_need += _need(model, herb)
	_expect(model.phase in ["pouring", "retry"], "Attempt did not reach a terminal recipe state")
	_expect((model.phase == "pouring") == (remaining_need == 0), "Recipe completion disagrees with goals")
	return {"win": model.phase == "pouring", "turns": turns, "moves_left": model.moves_left, "wasted": wasted, "starved": starved, "reshuffles": reshuffles, "remaining_need": remaining_need, "longest_chain": model.longest_chain, "score": model.score, "trace_hash": hash(trace)}


func _percentile(values: Array, fraction: float) -> int:
	if values.is_empty(): return -1
	var sorted := values.duplicate()
	sorted.sort()
	return sorted[clampi(ceili(fraction * sorted.size()) - 1, 0, sorted.size() - 1)]


func _summary(suite: String, level_id: int, policy: String, outcomes: Array[Dictionary]) -> Dictionary:
	var turns: Array = []
	var spare: Array = []
	var wasted := 0
	var starved := 0
	var reshuffles := 0
	var chains := 0
	var max_deficit := 0
	for outcome in outcomes:
		if outcome.win:
			turns.append(outcome.turns)
			spare.append(outcome.moves_left)
		wasted += int(outcome.wasted)
		starved += int(outcome.starved)
		reshuffles += int(outcome.reshuffles)
		chains += int(outcome.longest_chain)
		max_deficit = maxi(max_deficit, int(outcome.remaining_need))
	return {"suite": suite, "level": level_id, "policy": policy, "n": outcomes.size(), "wins": turns.size(), "win_pct": snappedf(100.0 * turns.size() / outcomes.size(), 0.01), "win_turns_p50": _percentile(turns, 0.5), "win_turns_p90": _percentile(turns, 0.9), "win_spare_p10": _percentile(spare, 0.1), "mean_wasted": snappedf(float(wasted) / outcomes.size(), 0.01), "mean_starved": snappedf(float(starved) / outcomes.size(), 0.01), "reshuffles": reshuffles, "mean_longest_chain": snappedf(float(chains) / outcomes.size(), 0.01), "max_failed_deficit": max_deficit}


func _pour_probe() -> Array[Dictionary]:
	var results: Array[Dictionary] = []
	for fill in [0.08, 0.30, 0.54, 0.64, 0.72, 0.80, 0.90, 1.0]:
		var model := Board.new()
		model.reset_level(Levels.get_level(1))
		# Reach pouring with the real hint and real production submissions.
		hint_view.model = model
		while model.phase == "matching": model.submit_chain(hint_view.find_needed_chain())
		var outcome := model.finish_pour(fill)
		_expect(outcome.accepted and model.phase == "result", "Pour probe rejected a completed recipe")
		results.append({"fill": fill, "quality": outcome.quality, "bonus": outcome.bonus})
	return results
