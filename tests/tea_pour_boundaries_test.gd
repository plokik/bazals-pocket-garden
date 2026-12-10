extends RefCounted
const Board := preload("res://scripts/teahouse/tea_board_model.gd")

static func run(check: Callable) -> void:
	for sample in [[0.0,"empty",0],[0.539999,"light",-1],[0.54,"good",50],[0.540001,"good",50],[0.639999,"good",50],[0.64,"perfect",100],[0.72,"perfect",100],[0.80,"perfect",100],[0.800001,"good",50],[0.899999,"good",50],[0.90,"good",50],[0.900001,"overflow",0],[1.0,"overflow",0]]:
		var board := Board.new()
		board.reset(0,1907)
		board.collected = board.goals.duplicate()
		board.phase = "pouring"
		var result := board.finish_pour(float(sample[0]))
		check.call(result.accepted and result.quality == sample[1],"Nalévání: %s má očekávanou kvalitu %s" % [sample[0],sample[1]])
		check.call(int(sample[2]) < 0 or int(result.bonus) == int(sample[2]),"Nalévání: hranice %s zachová správný počet bodů" % sample[0])
		var score: int = board.score
		check.call(not board.finish_pour(float(sample[0])).accepted and board.score == score,"Nalévání: opakované potvrzení %s nepřidá body" % sample[0])
	for fill in [NAN,INF,-INF]:
		var board := Board.new()
		board.reset(0,1907)
		board.collected = board.goals.duplicate()
		board.phase = "pouring"
		check.call(not board.finish_pour(fill).accepted and board.phase == "pouring" and board.score == 0,"Nalévání: nekonečná nebo nečíselná hodnota se odmítne beze změny stavu")
