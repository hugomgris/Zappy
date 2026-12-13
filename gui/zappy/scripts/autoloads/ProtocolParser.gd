# autoloads/ProtocolParser.gd
extends Node

signal snapshot_ready
signal event_received(event_type: String, data: Dictionary)

var _snapshot_received: bool = false
var _expected_initial_bct: int = 0
var _initial_bct_coords: Dictionary = {} # Vector2i -> bool

func reset() -> void:
	_snapshot_received = false
	_expected_initial_bct = 0
	_initial_bct_coords.clear()

func handle(text: String) -> void:
	var line: String = text.trim_suffix("\r").trim_suffix("\n")
	if line.is_empty():
		return

	var first_sp: int = line.find(" ")
	var cmd: String = line if first_sp == -1 else line.substr(0, first_sp)

	match cmd:
		"msz":
			_on_msz(line.split(" ", false))
		"sgt", "sst":
			_on_time_unit(cmd, line.split(" ", false))
		"bct":
			_on_bct(line.split(" ", false))
		"tna":
			var team_name: String = "" if first_sp == -1 else line.substr(first_sp + 1).strip_edges()
			_on_tna(team_name)
		"pnw":
			_on_pnw(line.split(" ", false))
		"ppo":
			_on_ppo(line.split(" ", false))
		"plv":
			_on_plv(line.split(" ", false))
		"pin":
			_on_pin(line.split(" ", false))
		"pgt", "pdr":
			_on_resource_action(cmd, line.split(" ", false))
		"pex":
			_on_pex(line.split(" ", false))
		"pbc":
			var rest: String = "" if first_sp == -1 else line.substr(first_sp + 1)
			_on_pbc(rest)
		"pic":
			_on_pic(line.split(" ", false))
		"pie":
			_on_pie(line.split(" ", false))
		"pfk":
			_on_pfk(line.split(" ", false))
		"pdi":
			_on_pdi(line.split(" ", false))
		"enw":
			_on_enw(line.split(" ", false))
		"eht":
			_on_egg_simple("eht", line.split(" ", false), false)
		"ebo", "edi":
			_on_egg_simple(cmd, line.split(" ", false), true)
		"seg":
			var winner: String = "" if first_sp == -1 else line.substr(first_sp + 1).strip_edges()
			_on_seg(winner)
		"smg":
			var msg: String = "" if first_sp == -1 else line.substr(first_sp + 1)
			if _snapshot_received:
				event_received.emit("smg", {"type": "smg", "message": msg})
		"suc", "sbp":
			push_warning("[PP] Server GFX error reply: %s" % line)
		_:
			push_warning("[PP] Unrecognized RFC 4242 line: %s" % line)

func _parse_id(token: String) -> int:
	if token.begins_with("#"):
		return int(token.substr(1))
	return int(token)

func _check_snapshot_ready() -> void:
	if _snapshot_received or _expected_initial_bct <= 0:
		return
	if _initial_bct_coords.size() < _expected_initial_bct:
		return
	if GameData.teams.is_empty():
		return
	_snapshot_received = true
	print("[PP] RFC 4242 snapshot ready — map=%s, tiles=%d, teams=%d, players=%d" % [
		str(GameData.map_size), GameData.tiles.size(), GameData.teams.size(), GameData.players.size()
	])
	snapshot_ready.emit()

func _refresh_leader() -> void:
	var best_team: String = ""
	var best_level: int = 0
	for pid in GameData.players:
		var pd: GameData.PlayerData = GameData.players[pid]
		if pd.level > best_level:
			best_level = pd.level
			best_team = pd.team
	if best_team != GameData.leader_team or best_level != GameData.leading_level:
		GameData.leader_team = best_team
		GameData.leading_level = best_level
		if best_level >= 1:
			GameData.update_leader_status.emit(best_team, best_level)

func _on_msz(parts: PackedStringArray) -> void:
	if parts.size() < 3:
		return
	var w: int = int(parts[1])
	var h: int = int(parts[2])
	if w <= 0 or h <= 0:
		return

	if not _snapshot_received:
		GameData.map_size = Vector2i(w, h)
		GameData.tiles.clear()
		GameData.players.clear()
		GameData.eggs.clear()
		GameData.teams.clear()
		GameData.leader_team = ""
		GameData.leading_level = 0
		for y in range(h):
			for x in range(w):
				var pos: Vector2i = Vector2i(x, y)
				GameData.tiles[pos] = GameData.TileState.new(pos)
		_expected_initial_bct = w * h
		_initial_bct_coords.clear()

func _on_time_unit(cmd: String, parts: PackedStringArray) -> void:
	if parts.size() < 2:
		return
	var t: int = int(parts[1])
	if t <= 0:
		return
	GameData.time_unit = t
	GameData.time_unit_changed.emit(t)
	if _snapshot_received:
		event_received.emit(cmd, {"type": cmd, "time_unit": t})

func _on_bct(parts: PackedStringArray) -> void:
	if parts.size() < 10:
		return
	var pos: Vector2i = Vector2i(int(parts[1]), int(parts[2]))
	var ts: GameData.TileState = GameData.get_tile(pos)
	if ts == null:
		ts = GameData.TileState.new(pos)
		GameData.tiles[pos] = ts

	var res_dict: Dictionary = {}
	for i in range(GameConfig.RESOURCE_NAMES.size()):
		var r_name: String = GameConfig.RESOURCE_NAMES[i]
		var qty: int = maxi(0, int(parts[3 + i]))
		ts.resources[r_name] = qty
		res_dict[r_name] = qty

	GameData.tile_change.emit(pos)

	if not _snapshot_received:
		_initial_bct_coords[pos] = true
		_check_snapshot_ready()
	else:
		event_received.emit("bct", {
			"type": "bct",
			"pos": pos,
			"resources": res_dict,
		})

func _on_tna(team_name: String) -> void:
	if team_name.is_empty():
		return
	if not GameData.teams.has(team_name):
		GameData.teams[team_name] = {
			"name": team_name,
			"player_count": 0,
			"remaining_connections": 0,
		}
	GameData.team_changed.emit(team_name)
	if not _snapshot_received:
		_check_snapshot_ready()
	else:
		event_received.emit("tna", {"type": "tna", "team": team_name})

func _on_pnw(parts: PackedStringArray) -> void:
	if parts.size() < 7:
		return
	var pid: int = _parse_id(parts[1])
	var pos: Vector2i = Vector2i(int(parts[2]), int(parts[3]))
	# RFC 4242 wire orientation is ALREADY 1..4 (1=N, 2=E, 3=S, 4=W) — do NOT add +1.
	var orient: int = clampi(int(parts[4]), 1, 4)
	var lvl: int = clampi(int(parts[5]), 1, 8)
	var team_name: String = parts[6]

	var is_new: bool = not GameData.players.has(pid)
	var pd: GameData.PlayerData = GameData.players[pid] if not is_new else GameData.PlayerData.new(pid)
	if not is_new and pd.pos != pos:
		var prev_tile: GameData.TileState = GameData.get_tile(pd.pos)
		if prev_tile != null:
			prev_tile.player_ids.erase(pid)

	pd.id = pid
	pd.pos = pos
	pd.orientation = orient
	pd.level = lvl
	pd.team = team_name
	GameData.players[pid] = pd

	var ts: GameData.TileState = GameData.get_tile(pos)
	if ts != null and not ts.player_ids.has(pid):
		ts.player_ids.append(pid)

	if not GameData.teams.has(team_name):
		GameData.teams[team_name] = {"name": team_name, "player_count": 0, "remaining_connections": 0}
	if is_new:
		var cnt: int = int(GameData.teams[team_name].get("player_count", 0))
		GameData.teams[team_name]["player_count"] = cnt + 1

	_refresh_leader()
	GameData.player_changed.emit(pid)

	if _snapshot_received:
		event_received.emit("pnw", {
			"type": "pnw",
			"player_id": pid,
			"pos": pos,
			"orientation": orient,
			"level": lvl,
			"team": team_name,
		})

func _on_ppo(parts: PackedStringArray) -> void:
	if parts.size() < 5:
		return
	var pid: int = _parse_id(parts[1])
	var pd: GameData.PlayerData = GameData.get_player(pid)
	if pd == null:
		push_warning("[PP] ppo for unknown player #%d" % pid)
		return

	var old_pos: Vector2i = pd.pos
	var old_orient: int = pd.orientation
	var new_pos: Vector2i = Vector2i(int(parts[2]), int(parts[3]))
	var new_orient: int = clampi(int(parts[4]), 1, 4)

	if new_pos != old_pos:
		var old_tile: GameData.TileState = GameData.get_tile(old_pos)
		var new_tile: GameData.TileState = GameData.get_tile(new_pos)
		if old_tile != null:
			old_tile.player_ids.erase(pid)
		if new_tile != null and not new_tile.player_ids.has(pid):
			new_tile.player_ids.append(pid)
		pd.pos = new_pos

	pd.orientation = new_orient
	GameData.player_changed.emit(pid)

	if _snapshot_received:
		event_received.emit("ppo", {
			"type": "ppo",
			"player_id": pid,
			"from": old_pos,
			"to": new_pos,
			"old_orientation": old_orient,
			"orientation": new_orient,
		})

func _on_plv(parts: PackedStringArray) -> void:
	if parts.size() < 3:
		return
	var pid: int = _parse_id(parts[1])
	var pd: GameData.PlayerData = GameData.get_player(pid)
	if pd == null:
		return
	pd.level = clampi(int(parts[2]), 1, 8)
	_refresh_leader()
	GameData.player_changed.emit(pid)
	if _snapshot_received:
		event_received.emit("plv", {
			"type": "plv",
			"player_id": pid,
			"level": pd.level,
		})

func _on_pin(parts: PackedStringArray) -> void:
	if parts.size() < 11:
		return
	var pid: int = _parse_id(parts[1])
	var pd: GameData.PlayerData = GameData.get_player(pid)
	if pd == null:
		return
	for i in range(GameConfig.RESOURCE_NAMES.size()):
		var r_name: String = GameConfig.RESOURCE_NAMES[i]
		pd.inventory[r_name] = maxi(0, int(parts[4 + i]))
	GameData.player_changed.emit(pid)
	if _snapshot_received:
		event_received.emit("pin", {"type": "pin", "player_id": pid})

func _on_resource_action(cmd: String, parts: PackedStringArray) -> void:
	if parts.size() < 3:
		return
	var pid: int = _parse_id(parts[1])
	var res_idx: int = int(parts[2])
	if res_idx < 0 or res_idx >= GameConfig.RESOURCE_NAMES.size():
		return
	var res_name: String = GameConfig.RESOURCE_NAMES[res_idx]
	if _snapshot_received:
		event_received.emit(cmd, {
			"type": cmd,
			"player_id": pid,
			"cmd": "prend" if cmd == "pgt" else "pose",
			"arg": res_name,
			"status": "ok",
		})

func _on_pex(parts: PackedStringArray) -> void:
	if parts.size() < 2:
		return
	var pid: int = _parse_id(parts[1])
	if _snapshot_received:
		event_received.emit("pex", {
			"type": "pex",
			"player_id": pid,
			"cmd": "expulse",
			"status": "ok",
		})

func _on_pbc(rest: String) -> void:
	if rest.is_empty():
		return
	var sp: int = rest.find(" ")
	var pid_tok: String = rest if sp == -1 else rest.substr(0, sp)
	var msg: String = "" if sp == -1 else rest.substr(sp + 1)
	var pid: int = _parse_id(pid_tok)
	if _snapshot_received:
		event_received.emit("pbc", {
			"type": "pbc",
			"player_id": pid,
			"message": msg,
			"cmd": "broadcast",
			"arg": msg,
			"status": "ok",
		})

func _on_pic(parts: PackedStringArray) -> void:
	if parts.size() < 4:
		return
	var pos: Vector2i = Vector2i(int(parts[1]), int(parts[2]))
	var lvl: int = int(parts[3])
	var pids: Array[int] = []
	for i in range(4, parts.size()):
		var pid: int = _parse_id(parts[i])
		pids.append(pid)
		var pd: GameData.PlayerData = GameData.get_player(pid)
		if pd != null:
			pd.status = GameConfig.PlayerStatus.INCANTATION
	if _snapshot_received:
		event_received.emit("pic", {
			"type": "pic",
			"pos": pos,
			"level": lvl,
			"player_ids": pids,
			"player_id": pids[0] if not pids.is_empty() else -1,
			"cmd": "incantation",
			"status": "in_progress",
		})

func _on_pie(parts: PackedStringArray) -> void:
	if parts.size() < 4:
		return
	var pos: Vector2i = Vector2i(int(parts[1]), int(parts[2]))
	var ok: bool = int(parts[3]) == 1
	var ts: GameData.TileState = GameData.get_tile(pos)
	if ts != null:
		for pid in ts.player_ids:
			var pd: GameData.PlayerData = GameData.get_player(pid)
			if pd != null and pd.status == GameConfig.PlayerStatus.INCANTATION:
				pd.status = GameConfig.PlayerStatus.NORMAL
	if _snapshot_received:
		event_received.emit("pie", {
			"type": "pie",
			"pos": pos,
			"success": ok,
		})

func _on_pfk(parts: PackedStringArray) -> void:
	if parts.size() < 2:
		return
	var pid: int = _parse_id(parts[1])
	if _snapshot_received:
		event_received.emit("pfk", {
			"type": "pfk",
			"player_id": pid,
			"cmd": "fork",
			"status": "ok",
		})

func _on_pdi(parts: PackedStringArray) -> void:
	if parts.size() < 2:
		return
	var pid: int = _parse_id(parts[1])
	var pd: GameData.PlayerData = GameData.get_player(pid)
	var team_name: String = pd.team if pd != null else ""
	var last_pos: Vector2i = pd.pos if pd != null else Vector2i.ZERO
	if pd != null:
		var ts: GameData.TileState = GameData.get_tile(pd.pos)
		if ts != null:
			ts.player_ids.erase(pid)
		if GameData.teams.has(team_name):
			var cur_cnt: int = int(GameData.teams[team_name].get("player_count", 1))
			GameData.teams[team_name]["player_count"] = maxi(0, cur_cnt - 1)
		GameData.players.erase(pid)
	_refresh_leader()
	GameData.player_removed.emit(pid)
	if _snapshot_received:
		event_received.emit("pdi", {
			"type": "pdi",
			"player_id": pid,
			"team": team_name,
			"pos": last_pos,
		})

func _on_enw(parts: PackedStringArray) -> void:
	if parts.size() < 5:
		return
	var egg_id: int = _parse_id(parts[1])
	var parent_id: int = _parse_id(parts[2])
	var pos: Vector2i = Vector2i(int(parts[3]), int(parts[4]))

	var egg: GameData.EggData = GameData.EggData.new(parent_id)
	egg.id = egg_id
	egg.pos = pos
	var parent_pd: GameData.PlayerData = GameData.get_player(parent_id)
	if parent_pd != null:
		egg.team = parent_pd.team

	GameData.eggs[egg_id] = egg
	var ts: GameData.TileState = GameData.get_tile(pos)
	if ts != null and not ts.egg_ids.has(egg_id):
		ts.egg_ids.append(egg_id)

	GameData.egg_added.emit(egg_id)
	if _snapshot_received:
		event_received.emit("enw", {
			"type": "enw",
			"egg_id": egg_id,
			"player_id": parent_id,
			"pos": pos,
		})

func _on_egg_simple(cmd: String, parts: PackedStringArray, remove_egg: bool) -> void:
	if parts.size() < 2:
		return
	var egg_id: int = _parse_id(parts[1])
	if remove_egg and GameData.eggs.has(egg_id):
		var egg: GameData.EggData = GameData.eggs[egg_id]
		var ts: GameData.TileState = GameData.get_tile(egg.pos)
		if ts != null:
			ts.egg_ids.erase(egg_id)
		GameData.eggs.erase(egg_id)
		GameData.egg_removed.emit(egg_id)
	if _snapshot_received:
		event_received.emit(cmd, {"type": cmd, "egg_id": egg_id})

func _on_seg(winner: String) -> void:
	GameData.game_over.emit(winner)
	event_received.emit("seg", {
		"type": "seg",
		"winner_team": winner,
	})
