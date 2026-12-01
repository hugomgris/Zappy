# GAME CONFIG - DATA CONTAINER
extends Node

# Window
const WINDOW_SIZE := Vector2i(1080, 1080)

# Frame
const CELL_SIZE   = 135
const TOTAL_CELLS = 8

# MAP
const TILE_SIZE: float = 2.0
const TILE_GAP: float = 0.0

# TIMING
const MOVE_DURATION: float			= 0.25	# seconds
const ROTATE_DURATION: float			= 0.15
const PREND_DURATION: float			= 0.25
const POSE_DURATION: float			= 0.25
const INCANTATATION_DURATION: float	= 0.5
const DEATH_DURATION: float			= 0.4

# NETWORK
const WS_OBSERVER_HANDSHAKE: Dictionary = {"type": "GRAPHIC"} # sent after ws connection

# RESOURCES
const RESOURCE_NAMES: Array[String]  = [
	"nourriture", "linemate", "deraumere",
	"sibur", "mendiane", "phiras", "thystame"
]

# COMMAND STATES
const COMMAND_STATUSES = ["ok","ko", "level_up", "in_progress", "died"]

# ENUMS
# 1-based on purpose: same as RFC 4242 and as every GUI consumer (CommandProcessor, PlayerManager, mocks).
# The server snapshot is 0-based (N=0..W=3) and is converted once in ProtocolParser._parse_snapshot().
enum Orientation { NORTH = 1, EAST = 2, SOUTH = 3, WEST = 4 }
enum TileType { RED_LIGHT, RED_DARK }
enum PlayerStatus { NORMAL, INCANTATION, BROADCASTING, DEAD }

# TEAMS
const TEAM_COLORS: Dictionary = {
	"Alpha": Color(0.9, 0.2, 0.2),
	"Beta":  Color(0.2, 0.4, 0.9),
	"Gamma": Color(0.2, 0.8, 0.3),
	"Delta": Color(0.9, 0.8, 0.1),
	"Epsilon": Color(0.8, 0.3, 0.9),
}
