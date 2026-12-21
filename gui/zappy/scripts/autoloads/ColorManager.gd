extends Node

const SNAP_STEPS := 10

signal ink_shimmer_changed(value: float)
signal palette_changed(palette: Dictionary)

const PALETTES: Array[Dictionary] = [
	{
		"id": "classic_zappy",
		"name": "Classic Zappy",
		"paper": Color(0.93, 0.91, 0.88),
		"ink0": Color("#FF48B0"), # Fluorescent Pink
		"ink1": Color("#0078BF"), # Blue
		"ink2": Color("#FFB511"), # Sunflower
		"opacities": Vector3(0.88, 0.87, 0.90),
	},
	{
		"id": "zine_primary",
		"name": "Zine Primary",
		"paper": Color("#F0ECE1"), # Newsprint
		"ink0": Color("#F15060"), # Bright Red
		"ink1": Color("#3255A4"), # Medium Blue
		"ink2": Color("#FFE800"), # Yellow
		"opacities": Vector3(0.88, 0.88, 0.90),
	},
	{
		"id": "botanical_teal",
		"name": "Botanical Teal",
		"paper": Color("#F2EFE6"), # Pale Ivory
		"ink0": Color("#FF6C2F"), # Fluorescent Orange
		"ink1": Color("#00838A"), # Teal
		"ink2": Color("#FFB511"), # Sunflower
		"opacities": Vector3(0.88, 0.88, 0.90),
	},
	{
		"id": "forest_press",
		"name": "Forest Press",
		"paper": Color("#EAE3D2"), # Natural Buff
		"ink0": Color("#F65058"), # Scarlet
		"ink1": Color("#407060"), # Hunter Green
		"ink2": Color("#FFE800"), # Yellow
		"opacities": Vector3(0.88, 0.90, 0.90),
	},
	{
		"id": "electric_mint",
		"name": "Electric Mint",
		"paper": Color("#EEF0EE"), # Cool White
		"ink0": Color("#FF48B0"), # Fluorescent Pink
		"ink1": Color("#3D5588"), # Federal Blue
		"ink2": Color("#82D8D5"), # Mint
		"opacities": Vector3(0.88, 0.90, 0.88),
	},
]

var current_palette_index: int = 0
var current_palette: Dictionary = PALETTES[0].duplicate()
var is_custom_palette: bool = false

func set_ink_shimmer(value: float) -> void:
	ink_shimmer_changed.emit(value)

func get_palette() -> Dictionary:
	return current_palette

func get_palette_count() -> int:
	return PALETTES.size()

func set_palette_index(idx: int) -> void:
	current_palette_index = posmod(idx, PALETTES.size())
	current_palette = PALETTES[current_palette_index].duplicate()
	is_custom_palette = false
	print("[ColorManager] Palette (%d/%d): %s" % [current_palette_index + 1, PALETTES.size(), current_palette["name"]])
	palette_changed.emit(current_palette)

func next_palette() -> void:
	set_palette_index(current_palette_index + 1)

func prev_palette() -> void:
	set_palette_index(current_palette_index - 1)

func set_custom_palette(
	ink0: Color,
	ink1: Color,
	ink2: Color,
	paper: Color,
	opacities: Vector3 = Vector3(0.88, 0.87, 0.90),
	label: String = "Custom"
) -> void:
	current_palette = {
		"id": "custom",
		"name": label,
		"paper": paper,
		"ink0": ink0,
		"ink1": ink1,
		"ink2": ink2,
		"opacities": opacities,
	}
	is_custom_palette = true
	palette_changed.emit(current_palette)

func set_ink_color(drum_index: int, color: Color) -> void:
	var key := "ink%d" % clampi(drum_index, 0, 2)
	current_palette[key] = color
	current_palette["id"] = "custom"
	current_palette["name"] = "Custom"
	is_custom_palette = true
	palette_changed.emit(current_palette)

func set_paper_color(color: Color) -> void:
	current_palette["paper"] = color
	current_palette["id"] = "custom"
	current_palette["name"] = "Custom"
	is_custom_palette = true
	palette_changed.emit(current_palette)
