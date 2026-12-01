# autoloads/ServerConnectionManager.gd
extends Node

signal connection_established   # emitted after login ACK ("ok")
signal connection_failed        # emitted on any fatal transport error
signal connection_closed        # emitted when server closes gracefully
signal raw_message_received(text: String)

const SERVER_KEY := "SOME_KEY"
const TIME_CHANGE_MIN_INTERVAL_MS := 120

var _ws: WebSocketPeer = null
var _state := State.IDLE
var _ip := ""
var _port := 0

var _game_ended: bool = false
var _pending_raw: Array[String] = []   # messages received while no scene was listening

var _last_time_send_ms: int = -TIME_CHANGE_MIN_INTERVAL_MS
var _pending_time_unit: int = -1
var _time_send_pending: bool = false

enum State { IDLE, CONNECTING, AUTHENTICATING, CONNECTED, CLOSED }

# Public API 

func connect_to_server(ip: String, port: int) -> void:
	_ip = ip
	_port = port
	_state = State.CONNECTING
	_ws = WebSocketPeer.new()
	var tls = TLSOptions.client_unsafe()        # self-signed cert on server
	var url = "wss://%s:%d" % [ip, port]
	print("[SCM] Connecting to %s" % url)
	var err = _ws.connect_to_url(url, tls)
	if err != OK:
		push_error("[SCM] connect_to_url failed: %d" % err)
		connection_failed.emit()
		_state = State.IDLE

func disconnect_from_server() -> void:
	if _ws and _ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		_ws.close()
	_state = State.CLOSED

# Main loop 
func _ready() -> void:
	CommandProcessor.game_over.connect(func (winner: String) -> void:
		_game_ended = true
	)

func _process(_delta: float) -> void:
	if not _ws or _game_ended:
		return
	_ws.poll()
	_check_state()

	if _time_send_pending and Time.get_ticks_msec() - _last_time_send_ms >= TIME_CHANGE_MIN_INTERVAL_MS:
		_dispatch_time_change(_pending_time_unit, Time.get_ticks_msec())

func _check_state() -> void:
	var ws_state := _ws.get_ready_state()

	match ws_state:
		WebSocketPeer.STATE_CONNECTING:
			pass    # still waiting

		WebSocketPeer.STATE_OPEN:
			if _state == State.CONNECTING:
				# Do NOT emit connection_established here: it is emitted once the server
				# accepted the login ("ok"). Emitting early switched to the game scene before
				# authentication, so a wrong key left you in an empty world with no error.
				print("[SCM] WebSocket open — waiting for bienvenue")
				_state = State.AUTHENTICATING
			_drain_packets()

		WebSocketPeer.STATE_CLOSING:
			pass

		WebSocketPeer.STATE_CLOSED:
			if _state != State.IDLE and _state != State.CLOSED:
				print("[SCM] Connection closed (code=%d)" % _ws.get_close_code())
				_state = State.CLOSED
				connection_closed.emit()

func _drain_packets() -> void:
	while _ws.get_available_packet_count() > 0:
		var raw := _ws.get_packet().get_string_from_utf8()
		print("[SCM] RAW ← %s" % raw)
		_on_raw_message(raw)

func _on_raw_message(text: String) -> void:
	match _state:
		State.AUTHENTICATING:
			_handle_authenticating(text)
		State.CONNECTED:
			# The scene switch happens right after the login "ok", while the server is already
			# sending the snapshot: keep messages until someone is listening (see flush_pending).
			if raw_message_received.get_connections().is_empty():
				_pending_raw.append(text)
			else:
				raw_message_received.emit(text)

# Deliver messages that arrived while nobody was connected to raw_message_received.
func flush_pending() -> void:
	var queued := _pending_raw.duplicate()
	_pending_raw.clear()
	for text in queued:
		raw_message_received.emit(text)

func _handle_authenticating(text: String) -> void:
	var j := JSON.new()
	if j.parse(text) != OK:
		return
	var d: Dictionary = j.data
	var t: String = d.get("type", "")

	if t == "bienvenue":
		print("[SCM] Got bienvenue — sending login")
		_send_login()

	elif t == "ok":
		print("[SCM] Login accepted — waiting for snapshot")
		_state = State.CONNECTED
		connection_established.emit()

	elif d.has("map"):
		# Snapshot arrived before "ok" — forward it anyway
		print("[SCM] Snapshot received early (before ok) — forwarding")
		raw_message_received.emit(text)

	elif t == "error":
		push_error("[SCM] Login rejected: %s" % str(d))
		connection_failed.emit()

func _send_login() -> void:
	var payload := JSON.stringify({
		"type": "login",
		"key":  SERVER_KEY,
		"role": "observer"
	})
	_ws.send_text(payload)
	print("[SCM] → login sent")
	
func send_time_change_request(new_time_unit: int) -> void:
	var now := Time.get_ticks_msec()
	var elapsed := now - _last_time_send_ms
	
	if elapsed >= TIME_CHANGE_MIN_INTERVAL_MS:
		_dispatch_time_change(new_time_unit, now)
	else:
		# Too soon -> remember the new unit, flush once the window closes
		_pending_time_unit = new_time_unit
		_time_send_pending = true
		
func _dispatch_time_change(value: int, now: int) -> void:
	var payload := JSON.stringify({
		"type": "observer",
		"action": "time",
		"arg": str(value)
	})
	_ws.send_text(payload)
	_last_time_send_ms = now
	_time_send_pending = false
	print("Sending time change request to server with new time unit value of ", value)

func _exit_tree() -> void:
	disconnect_from_server()
