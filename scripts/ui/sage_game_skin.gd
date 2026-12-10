extends RefCounted
## Shared UI paint matching the approved settings and Professor dialog.
## Environmental illustrations and gameplay sprites are never recoloured.
const ComicUI := preload("res://scripts/ui/comic_ui.gd")
const INK := Color("#263b32")
const PAPER := Color("#eff6d8")
const SAGE := Color("#b5cf8b")
const RIM := Color("#aec77f")
const MUTED := Color("#697960")
const SHADOW := Color("#10251c", 0.26)
static var boxes: Dictionary = {}

static func box(kind: String, padding := 6.0, tint := Color.WHITE) -> StyleBoxFlat:
	# Controls may adapt content margins; never expose the shared drawing template.
	return _drawing_box(kind,padding,tint).duplicate() as StyleBoxFlat

static func _drawing_box(kind: String, padding := 6.0, tint := Color.WHITE) -> StyleBoxFlat:
	var key := str([kind,padding,tint])
	if boxes.has(key): return boxes[key]
	var action := kind in ["sage", "banner", "token", "token_idle", "token_locked"]
	var fill := SAGE if kind in ["sage", "token"] else PAPER
	if kind == "wood": fill = Color("#71885b")
	if kind == "token_locked": fill = Color("#d4dfbb")
	var border := INK if action or kind == "wood" else RIM
	var radius := 12 if action else 18
	if kind.begins_with("token"): radius = 40
	var result := ComicUI.style_box(fill * tint, border, 3, radius, SHADOW, 3, padding)
	result.shadow_offset = Vector2(0,2)
	if kind == "frame":
		result.bg_color = Color.TRANSPARENT
		result.border_color = INK
		result.set_corner_radius_all(9)
		result.shadow_size = 0
	boxes[key] = result
	return result

static func token(canvas: CanvasItem, rect: Rect2, active := false, locked := false, tint := Color.WHITE) -> void:
	var kind := "token_locked" if locked else ("token" if active else "token_idle")
	canvas.draw_style_box(_drawing_box(kind,0,tint),rect)
	# A quiet inner highlight gives the same soft raised rim as the main UI.
	var shine := ComicUI.transparent_border(Color("#ffffff",0.42 if not locked else 0.20),1,40)
	canvas.draw_style_box(shine,rect.grow(-4))

static func back_icon(canvas: CanvasItem, rect: Rect2) -> void:
	var c := rect.get_center()
	var x := rect.size.x * .32
	var y := rect.size.y * .27
	canvas.draw_polyline(PackedVector2Array([c+Vector2(x,0),c-Vector2(x,0),c+Vector2(-x+y,-y),c-Vector2(x,0),c+Vector2(-x+y,y)]),INK,3.5,true)

static func close_icon(canvas: CanvasItem, rect: Rect2) -> void:
	canvas.draw_style_box(ComicUI.style_box(ComicUI.ORANGE,INK,3,10,SHADOW,2,0),rect)
	var c := rect.get_center()
	var d := Vector2.ONE * rect.size.x * .16
	canvas.draw_line(c-d,c+d,INK,4,true)
	canvas.draw_line(c+Vector2(-d.x,d.y),c+Vector2(d.x,-d.y),INK,4,true)

static func lock_icon(canvas: CanvasItem, rect: Rect2) -> void:
	var body := Rect2(rect.position+rect.size*Vector2(.20,.40),rect.size*Vector2(.60,.52))
	canvas.draw_style_box(ComicUI.style_box(PAPER,INK,1,2,Color.TRANSPARENT,0,0),body)
	canvas.draw_arc(rect.position+rect.size*Vector2(.50,.41),rect.size.x*.20,PI,TAU,16,INK,1.5,true)

static func star(canvas: CanvasItem, center: Vector2, radius: float, earned := true) -> void:
	if radius < 0.1: return
	var points := PackedVector2Array()
	for index in range(10):
		var angle := -PI*.5+index*PI/5
		points.append(center+Vector2(cos(angle),sin(angle))*radius*(1.0 if index%2==0 else .48))
	canvas.draw_colored_polygon(points,Color("#ffd562") if earned else Color("#c5d2ad"))
	points.append(points[0])
	canvas.draw_polyline(points,INK,maxf(1.0,radius*.12),true)
