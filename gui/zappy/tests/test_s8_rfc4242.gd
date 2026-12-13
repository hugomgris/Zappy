extends Node

var _srv: TCPServer = TCPServer.new()
var _peer: StreamPeerTCP = null
var _srv_rx: String = ""
var _phase: int = 0
var _deadline_ms: int = 0

var _conn_established: bool = false
var _snap_ready: bool = false
var _spawned_ids: Array[int] = []
var _moved_events: Array = []
var _rotated_events: Array = []
var _bcast_events: Array = []
var _leveled_events: Array = []
var _died_ids: Array[int] = []
var _winner: String = ""
var _failed: bool = false

func _assert(cond: bool, msg: String) -> void:
	if _failed:
		return
	if not cond:
		_failed = true
		set_process(false)
		push_error("[FAIL] " + msg)
		print("[FAIL] " + msg)
		get_tree().quit(1)

func _ready() -> void:
	var port: int = 0
	for cand in range(18680, 18710):
		if _srv.listen(cand, "127.0.0.1") == OK:
			port = cand
			break
	_assert(port > 0, "Could not bind loopback test port")

	ServerConnectionManager.connection_established.connect(func() -> void:
		_conn_established = true
		# Simulate scene-switch deferred attach to raw_message_received
		ServerConnectionManager.raw_message_received.connect(ProtocolParser.handle)
		ServerConnectionManager.flush_pending.call_deferred()
	)
	ProtocolParser.snapshot_ready.connect(func() -> void:
		_snap_ready = true
	)
	ProtocolParser.event_received.connect(func(ev_type: String, data: Dictionary) -> void:
		CommandProcessor.process_rfc_event(ev_type, data)
	)
	CommandProcessor.player_spawned.connect(func(id: int) -> void: _spawned_ids.append(id))
	CommandProcessor.player_moved.connect(func(id: int, f: Vector2i, t: Vector2i) -> void: _moved_events.append([id, f, t]))
	CommandProcessor.player_rotated.connect(func(id: int, o: int) -> void: _rotated_events.append([id, o]))
	CommandProcessor.broadcast_sent.connect(func(id: int, m: String) -> void: _bcast_events.append([id, m]))
	CommandProcessor.player_leveled_up.connect(func(id: int, l: int) -> void: _leveled_events.append([id, l]))
	CommandProcessor.player_died.connect(func(id: int) -> void: _died_ids.append(id))
	CommandProcessor.game_over.connect(func(w: String) -> void: _winner = w)

	_deadline_ms = Time.get_ticks_msec() + 5000
	ServerConnectionManager.connect_to_server("127.0.0.1", port)

func _srv_send(raw: String) -> void:
	_peer.put_data(raw.to_utf8_buffer())

func _poll_server_rx() -> void:
	if _peer == null:
		return
	_peer.poll()
	var avail: int = _peer.get_available_bytes()
	if avail > 0:
		var res: Array = _peer.get_partial_data(avail)
		if int(res[0]) == OK:
			var chunk: PackedByteArray = res[1]
			_srv_rx += chunk.get_string_from_utf8()

func _process(_delta: float) -> void:
	if Time.get_ticks_msec() > _deadline_ms:
		_assert(false, "Timed out in phase %d (srv_rx=%s)" % [_phase, _srv_rx])
		return

	_poll_server_rx()

	match _phase:
		0:
			if _srv.is_connection_available():
				_peer = _srv.take_connection()
				_peer.set_no_delay(true)
				# Split write of BIENVENUE across two frames
				_srv_send("BIEN")
				_phase = 1
		1:
			_srv_send("VENUE\n")
			_phase = 2
		2:
			if _srv_rx.find("GRAPHIC\n") != -1:
				_srv_rx = ""
				# Send fragmented initial dump for a 3x2 map
				var dump: String = "msz 3 2\nsgt 100\n"
				for y in range(2):
					for x in range(3):
						dump += "bct %d %d %d 1 0 0 0 0 0\n" % [x, y, x + y]
				_srv_send(dump.substr(0, 25))
				_srv_send(dump.substr(25))
				_srv_send("tna team1\ntna team2\npnw #1 1 1 1 1 team1\nenw #7 #1 1 1\n")
				_phase = 3
		3:
			if _conn_established and _snap_ready and _spawned_ids.has(1):
				_assert(GameData.map_size == Vector2i(3, 2), "map_size mismatch")
				_assert(GameData.tiles.size() == 6, "tiles count mismatch")
				_assert(GameData.time_unit == 100, "time_unit mismatch")
				_assert(GameData.teams.has("team1") and GameData.teams.has("team2"), "teams missing")
				_assert(GameData.players.has(1), "player #1 missing")
				# Orientation on wire was 1 (NORTH); must remain 1 (no +1 double conversion)
				_assert(GameData.players[1].orientation == 1, "orientation double-converted")
				_assert(GameData.eggs.has(7), "egg #7 missing")

				# Stream live gameplay events + sst check
				ServerConnectionManager.send_time_change_request(80)
				_srv_send("pnw #2 0 0 4 2 team2\n")
				_srv_send("ppo #1 1 0 3\n")
				_srv_send("pbc #1 RALLY:team1:1:42 hello world\n")
				_srv_send("pgt #1 0\npin #1 1 0 11 0 0 0 0 0 0\nbct 1 0 0 3 0 0 0 0 0\n")
				_srv_send("pic 1 0 1 #1\npie 1 0 1\nplv #1 3\n")
				_srv_send("pdi #2\n")
				_phase = 4
		4:
			if _srv_rx.find("sst 80\n") != -1 and _died_ids.has(2):
				_srv_send("sst 80\nseg team1\n")
				_phase = 5
		5:
			if _winner == "team1":
				_assert(GameData.time_unit == 80, "sst update failed")
				_assert(_moved_events.size() == 1 and _moved_events[0][2] == Vector2i(1, 0), "ppo move failed")
				_assert(_rotated_events.size() == 1 and _rotated_events[0][1] == 3, "ppo rotate failed")
				_assert(_bcast_events.size() == 1 and _bcast_events[0][1] == "RALLY:team1:1:42 hello world", "pbc spaces failed")
				_assert(GameData.players[1].inventory["nourriture"] == 11, "pin update failed")
				_assert(GameData.tiles[Vector2i(1, 0)].resources["linemate"] == 3, "bct update failed")
				_assert(_leveled_events.size() == 1 and _leveled_events[0][1] == 3, "plv update failed")
				_assert(not GameData.players.has(2), "pdi removal failed")
				_assert(GameData.leader_team == "team1" and GameData.leading_level == 3, "leader tracking failed")

				_peer.disconnect_from_host()
				_srv.stop()
				if _failed:
					return
				print("[PASS] test_s8_rfc4242: all assertions passed")
				get_tree().quit(0)
