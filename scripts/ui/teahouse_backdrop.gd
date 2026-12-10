extends Control
## One full-bleed painting below the safe-area UI, with no input or save ownership.
const MapPainting := preload("res://assets/ui/teahouse/hub/garden-map-v1.png")
const WorkshopPainting := preload("res://assets/ui/workshop/bazal_workshop_full_bleed_v1.png")

var page := "map"
var theme_tint := Color.TRANSPARENT

func _ready() -> void:
	name = "TeahousePaintedBackdrop"
	mouse_filter = MOUSE_FILTER_IGNORE
	z_index = 38
	set_meta("component", "full_bleed_teahouse_background_v1")
	resized.connect(queue_redraw)

func set_scene(next_page: String, tint := Color.TRANSPARENT) -> void:
	if page == next_page and theme_tint == tint:
		return
	page = next_page
	theme_tint = tint
	queue_redraw()

func painting_rect() -> Rect2:
	var texture: Texture2D = WorkshopPainting if page == "workshop" else MapPainting
	var texture_size := Vector2(texture.get_size())
	var zoom := maxf(size.x/texture_size.x, size.y/texture_size.y)
	return Rect2((size-texture_size*zoom)*0.5,texture_size*zoom)

func _draw() -> void:
	if not size.x > 0.0 or not size.y > 0.0: return
	var texture: Texture2D = WorkshopPainting if page == "workshop" else MapPainting
	draw_texture_rect(texture,painting_rect(),false)
	if page == "workshop" and theme_tint.a > 0.0:
		draw_rect(Rect2(Vector2.ZERO,size),theme_tint)
