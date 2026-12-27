extends Node

const SNAP_STEPS := 10

signal ink_shimmer_changed(value: float)
signal palette_changed(palette: Dictionary)
signal auto_cycle_changed(enabled: bool)
signal misreg_scale_changed(value: float)
signal dot_pitch_changed(mode_index: int)

const PALETTES: Array[Dictionary] = [
	{
		"id": "classic_zappy",
		"name": "Classic Zappy",
		"paper": Color(0.93, 0.91, 0.88),
		"ink0": Color("#EE2272"), # Fluorescent Berry-Pink
		"ink1": Color("#00A8B8"), # Aqua-Cerulean
		"ink2": Color("#FFE600"), # Lemon Yellow
		"opacities": Vector3(0.90, 0.90, 0.90),
	},
	{
		"id": "acid_cmy",
		"name": "Acid CMY",
		"paper": Color("#F4F3EF"), # Bright Rag
		"ink0": Color("#0092D6"), # Process Cyan
		"ink1": Color("#E82384"), # Hot Magenta
		"ink2": Color("#FFE800"), # Acid Yellow
		"opacities": Vector3(0.90, 0.90, 0.90),
	},
	{
		"id": "golden_pop",
		"name": "Golden Pop",
		"paper": Color("#F6F1E7"), # Warm Cream
		"ink0": Color("#EE5C00"), # Tangerine Orange
		"ink1": Color("#007AF0"), # Electric Cobalt
		"ink2": Color("#FFA8E8"), # Cotton-Candy Pink
		"opacities": Vector3(0.90, 0.92, 0.86),
	},
	{
		"id": "cyber_mint",
		"name": "Cyber Mint",
		"paper": Color("#F0F4F3"), # Cool White
		"ink0": Color("#5218CC"), # Ultraviolet
		"ink1": Color("#F53D1E"), # Neon Coral-Red
		"ink2": Color("#6EF2CE"), # Electric Mint
		"opacities": Vector3(0.92, 0.92, 0.88),
	},
	{
		"id": "matcha_flame",
		"name": "Matcha Flame",
		"paper": Color("#F2EFE4"), # Natural Cream
		"ink0": Color("#007358"), # Deep Jade-Matcha
		"ink1": Color("#F23018"), # Flame Red-Orange
		"ink2": Color("#FFE800"), # Sunny Yellow
		"opacities": Vector3(0.90, 0.90, 0.90),
	},
	{
		"id": "watermelon_kraft",
		"name": "Watermelon Kraft",
		"paper": Color("#E9DFC9"), # Warm Kraft
		"ink0": Color("#F5256A"), # Hot Magenta
		"ink1": Color("#00994D"), # Kelly Green
		"ink2": Color("#FFE600"), # Canary Yellow
		"opacities": Vector3(0.90, 0.90, 0.90),
	},
]

var current_palette_index: int = 0
var current_palette: Dictionary = PALETTES[0].duplicate()
var is_custom_palette: bool = false
var auto_cycle_enabled: bool = false
const MISREG_STEPS: Array[float] = [0.0, 1.0, 2.0, 3.0]
var misreg_step_index: int = 1

func get_misreg_scale() -> float:
	return MISREG_STEPS[misreg_step_index]

func set_misreg_step(idx: int) -> void:
	misreg_step_index = posmod(idx, MISREG_STEPS.size())
	misreg_scale_changed.emit(get_misreg_scale())

func cycle_misreg() -> void:
	set_misreg_step(misreg_step_index + 1)

const DOT_PITCH_MODES: Array[Dictionary] = [
	{"label": "AUTO", "pitch": 0.0},
	{"label": "FINE", "pitch": 2.5},
	{"label": "MED",  "pitch": 4.0},
	{"label": "BOLD", "pitch": 5.5},
]
var dot_pitch_index: int = 0

func get_dot_pitch_px() -> float:
	return float(DOT_PITCH_MODES[dot_pitch_index]["pitch"])

func get_dot_pitch_label() -> String:
	return str(DOT_PITCH_MODES[dot_pitch_index]["label"])

func set_dot_pitch_step(idx: int) -> void:
	dot_pitch_index = posmod(idx, DOT_PITCH_MODES.size())
	dot_pitch_changed.emit(dot_pitch_index)

func cycle_dot_pitch() -> void:
	set_dot_pitch_step(dot_pitch_index + 1)

func set_auto_cycle(enabled: bool) -> void:
	if auto_cycle_enabled == enabled:
		return
	auto_cycle_enabled = enabled
	auto_cycle_changed.emit(auto_cycle_enabled)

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
	set_auto_cycle(false)
	palette_changed.emit(current_palette)

func set_ink_color(drum_index: int, color: Color) -> void:
	var key := "ink%d" % clampi(drum_index, 0, 2)
	current_palette[key] = color
	current_palette["id"] = "custom"
	current_palette["name"] = "Custom"
	is_custom_palette = true
	set_auto_cycle(false)
	palette_changed.emit(current_palette)

func set_paper_color(color: Color) -> void:
	current_palette["paper"] = color
	current_palette["id"] = "custom"
	current_palette["name"] = "Custom"
	is_custom_palette = true
	set_auto_cycle(false)
	palette_changed.emit(current_palette)
