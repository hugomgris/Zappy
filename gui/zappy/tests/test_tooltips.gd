extends Node

var _failed: bool = false

func _assert(cond: bool, msg: String) -> void:
	if _failed:
		return
	if not cond:
		_failed = true
		push_error("[FAIL] " + msg)
		print("[FAIL] " + msg)
		get_tree().quit(1)

func _ready() -> void:
	var scene: PackedScene = preload("res://scenes/ui/TooltipManager.tscn")
	var tm: Control = scene.instantiate()
	add_child(tm)
	TooltipManager.initialize(tm)

	# Seed minimal GameData state
	GameData.tiles.clear()
	GameData.players.clear()

	var t0 := GameData.TileState.new(Vector2i(2, 3))
	t0.resources["nourriture"] = 4
	t0.resources["linemate"] = 2
	t0.player_ids.append(7)
	GameData.tiles[Vector2i(2, 3)] = t0

	var t1 := GameData.TileState.new(Vector2i(0, 0))
	t1.resources["nourriture"] = 6
	GameData.tiles[Vector2i(0, 0)] = t1

	var p7 := GameData.PlayerData.new(7)
	p7.team = "team_alpha"
	p7.pos = Vector2i(2, 3)
	p7.orientation = 2
	p7.level = 4
	p7.inventory["nourriture"] = 9
	p7.inventory["sibur"] = 2
	GameData.players[7] = p7

	# 1. Tile tooltip populates stats and is mutually exclusive
	TooltipManager.show_tile(Vector2i(2, 3))
	_assert(tm.tile_tooltip.visible, "tile_tooltip should be visible")
	_assert(not tm.player_tooltip.visible and not tm.resource_tooltip.visible, "other tooltips must be hidden")
	_assert(tm._tile_title.text == "TILE (2, 3)", "tile title mismatch")
	_assert(tm._tile_body.text.contains("Nourriture: 4"), "tile body missing nourriture count")
	_assert(tm._tile_body.text.contains("Players: 1"), "tile body missing player count")

	# 2. Player tooltip populates stats and hides tile tooltip
	TooltipManager.show_player(7)
	_assert(tm.player_tooltip.visible and not tm.tile_tooltip.visible, "player_tooltip should be exclusive")
	_assert(tm._player_title.text == "PLAYER #7", "player title mismatch")
	_assert(tm._player_body.text.contains("team_alpha"), "player body missing team")
	_assert(tm._player_body.text.contains("Level: 4 / 8"), "player body missing level")
	_assert(tm._player_body.text.contains("[E]"), "player body missing orientation")

	# 3. Resource tooltip populates per-tile and map-total counts
	TooltipManager.show_resource(Vector2i(2, 3), "nourriture")
	_assert(tm.resource_tooltip.visible and not tm.player_tooltip.visible, "resource_tooltip should be exclusive")
	_assert(tm._resource_title.text == "NOURRITURE", "resource title mismatch")
	_assert(tm._resource_body.text.contains("On tile: 4"), "resource body missing on-tile count")
	_assert(tm._resource_body.text.contains("Map total: 10"), "resource body missing map-total count")

	# 4. Inner viewport clamping (135..945) on all four edges/corners
	var inner: Rect2 = tm.INNER_VIEWPORT_RECT
	var pad: float = tm.CLAMP_PADDING
	_assert(tm._tile_title.get_theme_font_size("font_size") >= 20, "title font too small for 5px halftone")
	_assert(tm._tile_body.get_theme_font_size("font_size") >= 16, "body font too small for 5px halftone")
	var sz := Vector2(240.0, 220.0)
	for probe in [Vector2(0, 0), Vector2(1080, 0), Vector2(0, 1080), Vector2(1080, 1080), Vector2(540, 540)]:
		var pos: Vector2 = tm.compute_clamped_position(probe, sz)
		_assert(pos.x >= inner.position.x + pad - 0.01, "tooltip overlapped left frame")
		_assert(pos.y >= inner.position.y + pad - 0.01, "tooltip overlapped top frame")
		_assert(pos.x + sz.x <= inner.end.x - pad + 0.01, "tooltip overlapped right frame")
		_assert(pos.y + sz.y <= inner.end.y - pad + 0.01, "tooltip overlapped bottom frame")

	# 5. Smart left-flip when cursor is near right edge of inner viewport
	var near_right := Vector2(inner.end.x - 30.0, 540.0)
	var flipped_pos: Vector2 = tm.compute_clamped_position(near_right, sz)
	_assert(flipped_pos.x + sz.x < near_right.x, "tooltip should flip to left of cursor near right edge")

	# 6. Player tooltip border contrasts with its background
	var player_sb: StyleBoxFlat = tm.player_tooltip.get_theme_stylebox("panel")
	_assert(player_sb.border_color != player_sb.bg_color, "player_tooltip border must contrast with bg_color")

	# 7. Stepped 12-fps tracking holds position between frames and updates on step
	TooltipManager.update_mouse_position(Vector2(300.0, 300.0))
	TooltipManager.show_tile(Vector2i(2, 3))
	var start_pos: Vector2 = tm.tile_tooltip.position
	TooltipManager.update_mouse_position(Vector2(500.0, 500.0))
	tm._process(0.01)
	_assert(tm.tile_tooltip.position.is_equal_approx(start_pos), "tooltip should hold position between 12-fps ticks")
	tm._process(1.0 / tm.animation_fps)
	_assert(not tm.tile_tooltip.position.is_equal_approx(start_pos), "tooltip should move on 12-fps tick")

	# 8. hide_all hides everything
	TooltipManager.hide_all()
	_assert(not tm.tile_tooltip.visible and not tm.player_tooltip.visible and not tm.resource_tooltip.visible,
		"hide_all must hide all tooltip panels")

	if _failed:
		return
	print("[PASS] test_tooltips: all assertions passed")
	get_tree().quit(0)
