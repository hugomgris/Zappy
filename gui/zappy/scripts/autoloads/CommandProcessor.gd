extends Node

# Signals
signal tile_updated(tile_pos: Vector2i, new_state: Dictionary)
signal player_spawned(id: int)
signal player_moved(id: int, from: Vector2i, to: Vector2i)
signal player_rotated(id: int, new_orientation: int)
signal player_died(id: int)
signal player_leveled_up(id: int, new_level: int)
signal player_status_changed(id: int, status: GameConfig.PlayerStatus)
signal resource_placed(tile_pos: Vector2i, resource: String, quantity: int)
signal resource_taken(tile_pos: Vector2i, resource: String, reserve: int)
signal egg_laid(egg_id: int, tile_pos: Vector2i)
signal egg_hatched(egg_id: int)
signal egg_died(egg_id: int)
signal incantatation_started(tile_pos: Vector2i, level: int, player_ids: Array[int])
signal incantation_ended(tile_pos: Vector2i, success:bool)
signal broadcast_sent(player_id: int, message: String)
signal game_over(winning_team: String)


func process_rfc_event(event_type: String, data: Dictionary) -> void:
	match event_type:
		"bct":
			var pos: Vector2i = data["pos"]
			var res: Dictionary = data["resources"]
			tile_updated.emit(pos, res)
		"pnw":
			player_spawned.emit(int(data["player_id"]))
		"ppo":
			var pid: int = int(data["player_id"])
			var from_pos: Vector2i = data["from"]
			var to_pos: Vector2i = data["to"]
			var old_orient: int = int(data["old_orientation"])
			var new_orient: int = int(data["orientation"])
			if from_pos != to_pos:
				player_moved.emit(pid, from_pos, to_pos)
			if old_orient != new_orient:
				player_rotated.emit(pid, new_orient)
		"plv":
			player_leveled_up.emit(int(data["player_id"]), int(data["level"]))
		"pbc":
			broadcast_sent.emit(int(data["player_id"]), str(data["message"]))
		"pic":
			var pids: Array[int] = []
			var raw_pids: Array = data.get("player_ids", [])
			for p in raw_pids:
				pids.append(int(p))
			incantatation_started.emit(data["pos"], int(data["level"]), pids)
		"pie":
			incantation_ended.emit(data["pos"], bool(data["success"]))
		"enw":
			egg_laid.emit(int(data["egg_id"]), data["pos"])
		"eht":
			egg_hatched.emit(int(data["egg_id"]))
		"ebo", "edi":
			egg_died.emit(int(data["egg_id"]))
		"pdi":
			player_died.emit(int(data["player_id"]))
		"seg":
			_game_end(data)
		_:
			pass

func process_resource_update(data) -> void:
	var new_data: Array = data["tiles"]
	
	for i in range(new_data.size()):
		var tile_pos := Vector2i(new_data[i]["x"], new_data[i]["y"])
		var tile_resources: Dictionary = new_data[i]["resources"]
		tile_updated.emit(tile_pos, tile_resources)

func process_command(cmd: Dictionary) -> void:
	# The server announces the real end of the game ({"type":"game_end","winner_team":...}).
	# It carries no "cmd" field, so it has to be recognised before the generic checks.
	if cmd.get("type", "") == "game_end":
		_game_end(cmd)
		return

	var command: String = cmd.get("cmd", "")
	if command.is_empty():
		if (cmd.has("type") and cmd.get("type") == "event" and \
			cmd.has("status") and cmd.get("status") == "level_up"):
			command = cmd.get("status")
		else:
			push_error("CommandProcessor: received command with no value")
			return

	match command:
		"avance":				_avance(cmd)
		"gauche":				_rotate(cmd, -1)
		"droite":				_rotate(cmd, 1)
		"prend":					_prend(cmd)
		"pose":					_pose(cmd)
		"fork":					_fork(cmd) # egg laid here
		"incantation":
			if cmd.get("status") == "in_progress":
				_incantation_start(cmd)
			elif cmd.get("status") == "ok":
				_incantation_end(cmd)
		#"broadcast":			_broadcast(cmd)
		#"death":				_death(cmd)
		#"level_up":				_level_up(cmd)
		#"egg_hatch":			_egg_hatch(cmd)
		#"egg_death":			_egg_death(cmd)
		#"game_end":				_game_end(cmd)
		_:
			push_error("CommandProcessor: unknown command '%s'" % command)

func _avance(cmd: Dictionary) -> void:
	var id: int = cmd.get("player_id", -1)
	var player: GameData.PlayerData = GameData.get_player(id)
	if not player:
		push_error("CommandProcessor: avance: player %d not found" % id)
		return

	var from: Vector2i = player.pos
	var to: Vector2i = _advance_pos(from, player.orientation)

	# always update data before signal emission
	var old_tile: GameData.TileState = GameData.get_tile(from)
	var new_tile: GameData.TileState = GameData.get_tile(to)
	if old_tile: old_tile.player_ids.erase(id)
	if new_tile and not new_tile.player_ids.has(id):
		new_tile.player_ids.append(id)
	player.pos = to

	player_moved.emit(id, from, to)

	return
	
func _rotate(cmd: Dictionary, direction: int) -> void:
	var id: int = cmd.get("player_id", -1)
	var player: GameData.PlayerData = GameData.get_player(id)
	if not player:
		push_error("CommandProcessor: rotate: player %d not found" % id)
		return

	var new_orientation: int = GameData.players[id].orientation + 1 if direction > 0 else GameData.players[id].orientation - 1
	
	if new_orientation > 4:
		new_orientation = 1
	elif new_orientation < 1:
		new_orientation = 4

	GameData.players[id].orientation = new_orientation

	player_rotated.emit(id, new_orientation)

	return

func _prend(cmd: Dictionary) -> void:
	var id: int = cmd.get("player_id", -1)
	var target: String = cmd.get("arg", "")
	var player: GameData.PlayerData = GameData.get_player(id)
	if not player:
		push_error("CommandProcessor: prend: player %d not found" % id)
		return
	var pos: Vector2i = player.pos
	if not GameData.tiles.has(pos) or not GameData.tiles[pos].resources.has(target) \
			or not player.inventory.has(target):
		push_error("CommandProcessor: prend: bad tile %s or resource '%s'" % [str(pos), target])
		return

	print("%d is picking up %s at %d-%d" % [id, target, pos.x, pos.y])

	var tile_reserve: int = GameData.tiles[pos].resources[target]
	if tile_reserve > 0:
		# Take resource from tile, add it to player inventory
		GameData.tiles[pos].resources[target] -= 1
		player.inventory[target] += 1
		# emit what is LEFT on the tile (same meaning as in _pose)
		resource_taken.emit(pos, target, GameData.tiles[pos].resources[target])

	return

func _pose(cmd: Dictionary) -> void:
	var id: int = cmd.get("player_id", -1)
	var target: String = cmd.get("arg", "")
	var player: GameData.PlayerData = GameData.get_player(id)
	if not player:
		push_error("CommandProcessor: pose: player %d not found" % id)
		return
	var pos: Vector2i = player.pos
	if not GameData.tiles.has(pos) or not GameData.tiles[pos].resources.has(target) \
			or not player.inventory.has(target):
		push_error("CommandProcessor: pose: bad tile %s or resource '%s'" % [str(pos), target])
		return

	print("%d is putting down %s at %d-%d" % [id, target, pos.x, pos.y])

	var player_reserve: int = GameData.players[id].inventory[target]
	if (player_reserve > 0):
		GameData.tiles[pos].resources[target] += 1
		GameData.players[id].inventory[target] -= 1
		resource_placed.emit(pos, target, GameData.tiles[pos].resources[target])

	return

func _fork(cmd: Dictionary) -> void:
	var id: int = cmd.get("player_id", -1)
	if not GameData.players.has(id) or not GameData.tiles.has(GameData.players[id].pos):
		push_error("CommandProcessor: fork: player %d or its tile not found" % id)
		return
	var data = GameData.EggData.new(id)
	data.id = GameData.eggs.size()
	data.layer_id = id
	data.team = GameData.players[id].team
	data.pos = GameData.players[id].pos

	GameData.eggs[data.id] = data
	GameData.tiles[data.pos].egg_ids.append(data.id)

	egg_laid.emit(data.id, data.pos)

	return

func _incantation_start(cmd: Dictionary) -> void:
	var player_id: int = cmd.get("player_id")
	print("Player [%d] went into incantation" % player_id)
	return

func _incantation_end(cmd: Dictionary) -> void:
	# TODO: manage the visual transitions et all
	# TODO: manage KO
	_level_up(cmd)
	return

func _broadcast(cmd: Dictionary) -> void:
	print("Processing ", cmd.get("cmd", ""))
	return

func _death(cmd: Dictionary) -> void:
	print("Processing ", cmd.get("cmd", ""))
	return

func _level_up(cmd: Dictionary) -> void:
	var id: int = cmd.get("player_id", -1)
	if not GameData.players.has(id):
		push_error("CommandProcessor: level_up: player %d not found" % id)
		return
	GameData.players[id].level = min(8, GameData.players[id].level + 1)

	player_leveled_up.emit(id, GameData.players[id].level)

	#leader cell management
	if GameData.leading_level < GameData.players[id].level:
		GameData.update_leader_status.emit(GameData.players[id].team, GameData.players[id].level)

	# NOTE: reaching level 8 does NOT end the game. The subject requires 6 players of one team
	# at max level; the server decides and tells us with "game_end" (see _game_end).
	return

func _egg_hatch(cmd: Dictionary) -> void:
	print("Processing ", cmd.get("cmd", ""))
	return

func _egg_death(cmd: Dictionary) -> void:
	print("Processing ", cmd.get("cmd", ""))
	return

func _game_end(cmd: Dictionary) -> void:
	var winner: String = str(cmd.get("winner_team", ""))
	print("GAME OVER, winner: ", winner)
	game_over.emit(winner)
	return

# helpers
func _advance_pos(pos: Vector2i, orientation: int) -> Vector2i:
	var new_pos := pos

	match orientation:
		1: #NORTH
			new_pos.y -= 1
		2: #EAST
			new_pos.x += 1
		3: #SOUTH
			new_pos.y += 1
		4: #WEST
			new_pos.x -= 1

	if new_pos.x < 0:
		new_pos.x = GameData.map_size.x - 1
	elif new_pos.x >= GameData.map_size.x:
		new_pos.x = 0
	
	if new_pos.y < 0:
		new_pos.y = GameData.map_size.y - 1
	elif new_pos.y >= GameData.map_size.y:
		new_pos.y = 0

	return new_pos
