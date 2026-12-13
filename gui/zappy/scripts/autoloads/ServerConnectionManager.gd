# autoloads/ServerConnectionManager.gd
extends Node

signal connection_established   # emitted once GRAPHIC is accepted (first "msz " line)
signal connection_failed        # emitted on connect/handshake failure or timeout
signal connection_closed        # emitted when server closes TCP after CONNECTED
signal raw_message_received(text: String)

const TIME_CHANGE_MIN_INTERVAL_MS: int = 120
const CONNECT_TIMEOUT_MS: int = 5000

enum State { IDLE, CONNECTING, AUTHENTICATING, CONNECTED, CLOSED }

var _tcp: StreamPeerTCP = null
var _rx_buf: PackedByteArray = PackedByteArray()
var _state: State = State.IDLE
var _ip: String = ""
var _port: int = 0
var _handshake_sent: bool = false
var _connect_deadline_ms: int = 0

var _game_ended: bool = false
var _pending_raw: Array[String] = []   # lines received before Main connects raw_message_received

var _last_time_send_ms: int = -TIME_CHANGE_MIN_INTERVAL_MS
var _pending_time_unit: int = -1
var _time_send_pending: bool = false

func _ready() -> void:
	CommandProcessor.game_over.connect(func(_winner: String) -> void:
		_game_ended = true
	)

func connect_to_server(ip: String, port: int) -> void:
	_close_socket_silent()
	_ip = ip.strip_edges()
	_port = port
	_game_ended = false
	_handshake_sent = false
	_time_send_pending = false
	_pending_raw.clear()
	_rx_buf.clear()
	ProtocolParser.reset()

	if _ip.is_empty() or _port <= 0 or _port > 65535:
		push_error("[SCM] Invalid host/port: %s:%d" % [_ip, _port])
		_state = State.IDLE
		connection_failed.emit()
		return

	_tcp = StreamPeerTCP.new()
	print("[SCM] Connecting plain TCP to %s:%d" % [_ip, _port])
	var err: int = _tcp.connect_to_host(_ip, _port)
	if err != OK:
		push_error("[SCM] connect_to_host failed: %d" % err)
		_tcp = null
		_state = State.IDLE
		connection_failed.emit()
		return

	_state = State.CONNECTING
	_connect_deadline_ms = Time.get_ticks_msec() + CONNECT_TIMEOUT_MS

func disconnect_from_server() -> void:
	_close_socket_silent()
	_state = State.CLOSED

func _close_socket_silent() -> void:
	if _tcp != null:
		_tcp.disconnect_from_host()
		_tcp = null
	_rx_buf.clear()
	_pending_raw.clear()
	_time_send_pending = false
	_handshake_sent = false

func _process(_delta: float) -> void:
	if _tcp == null:
		return
	_tcp.poll()
	_check_state()

	if not _game_ended and _state == State.CONNECTED and _time_send_pending:
		var now: int = Time.get_ticks_msec()
		if now - _last_time_send_ms >= TIME_CHANGE_MIN_INTERVAL_MS:
			_dispatch_time_change(_pending_time_unit, now)

func _check_state() -> void:
	if _tcp == null:
		return
	var status: int = _tcp.get_status()

	match status:
		StreamPeerTCP.STATUS_CONNECTING:
			if Time.get_ticks_msec() >= _connect_deadline_ms:
				push_error("[SCM] TCP connect timed out")
				_fail_and_reset()

		StreamPeerTCP.STATUS_CONNECTED:
			if _state == State.CONNECTING:
				_tcp.set_no_delay(true)
				_state = State.AUTHENTICATING
				_handshake_sent = false
				print("[SCM] TCP open — waiting for BIENVENUE")
			_drain_bytes()
			if _state == State.AUTHENTICATING and Time.get_ticks_msec() >= _connect_deadline_ms:
				push_error("[SCM] GRAPHIC handshake timed out")
				_fail_and_reset()

		StreamPeerTCP.STATUS_NONE, StreamPeerTCP.STATUS_ERROR:
			if _state == State.CONNECTING or _state == State.AUTHENTICATING:
				push_error("[SCM] Connection closed before GRAPHIC handshake completed")
				_fail_and_reset()
			elif _state == State.CONNECTED:
				print("[SCM] Connection closed by server")
				_close_socket_silent()
				_state = State.CLOSED
				connection_closed.emit()

func _fail_and_reset() -> void:
	_close_socket_silent()
	_state = State.IDLE
	connection_failed.emit()

func _drain_bytes() -> void:
	while _tcp != null and _tcp.get_status() == StreamPeerTCP.STATUS_CONNECTED:
		var avail: int = _tcp.get_available_bytes()
		if avail <= 0:
			break
		var res: Array = _tcp.get_partial_data(avail)
		var err: int = int(res[0])
		if err != OK:
			push_error("[SCM] TCP read error: %d" % err)
			break
		var chunk: PackedByteArray = res[1]
		if chunk.is_empty():
			break
		_feed_bytes(chunk)

func _feed_bytes(chunk: PackedByteArray) -> void:
	_rx_buf.append_array(chunk)
	while true:
		var nl: int = _rx_buf.find(10) # '\n'
		if nl == -1:
			break
		var line_bytes: PackedByteArray = PackedByteArray() if nl == 0 else _rx_buf.slice(0, nl)
		if nl + 1 >= _rx_buf.size():
			_rx_buf.clear()
		else:
			_rx_buf = _rx_buf.slice(nl + 1, _rx_buf.size())
		if line_bytes.size() > 0 and line_bytes[line_bytes.size() - 1] == 13: # '\r'
			line_bytes = PackedByteArray() if line_bytes.size() == 1 else line_bytes.slice(0, line_bytes.size() - 1)
		var line: String = line_bytes.get_string_from_utf8()
		_on_raw_line(line)

func _on_raw_line(line: String) -> void:
	match _state:
		State.AUTHENTICATING:
			_handle_authenticating(line)
		State.CONNECTED:
			_deliver_or_queue(line)

func _deliver_or_queue(line: String) -> void:
	# Keep strict FIFO ordering if _pending_raw has not been flushed by Main yet.
	if raw_message_received.get_connections().is_empty() or not _pending_raw.is_empty():
		_pending_raw.append(line)
	else:
		raw_message_received.emit(line)

func flush_pending() -> void:
	while not _pending_raw.is_empty() and not raw_message_received.get_connections().is_empty():
		var text: String = _pending_raw.pop_front()
		raw_message_received.emit(text)

func _handle_authenticating(line: String) -> void:
	if not _handshake_sent:
		if line == "BIENVENUE":
			print("[SCM] Got BIENVENUE — sending GRAPHIC")
			_send_line("GRAPHIC")
			_handshake_sent = true
		else:
			push_error("[SCM] Expected BIENVENUE, got: %s" % line)
			_fail_and_reset()
		return

	if line.begins_with("msz "):
		print("[SCM] GRAPHIC accepted (%s)" % line)
		_state = State.CONNECTED
		_deliver_or_queue(line)
		connection_established.emit()
	else:
		push_error("[SCM] Unexpected response to GRAPHIC: %s" % line)
		_fail_and_reset()

func _send_line(line: String) -> void:
	if _tcp == null or _tcp.get_status() != StreamPeerTCP.STATUS_CONNECTED:
		return
	var payload: PackedByteArray = (line + "\n").to_utf8_buffer()
	var err: int = _tcp.put_data(payload)
	if err != OK:
		push_error("[SCM] Failed sending '%s': err=%d" % [line, err])

func send_time_change_request(new_time_unit: int) -> void:
	if _game_ended or _state != State.CONNECTED:
		return
	var clamped: int = maxi(1, new_time_unit)
	var now: int = Time.get_ticks_msec()
	if now - _last_time_send_ms >= TIME_CHANGE_MIN_INTERVAL_MS:
		_dispatch_time_change(clamped, now)
	else:
		_pending_time_unit = clamped
		_time_send_pending = true

func _dispatch_time_change(value: int, now: int) -> void:
	_send_line("sst %d" % maxi(1, value))
	_last_time_send_ms = now
	_time_send_pending = false

func _exit_tree() -> void:
	disconnect_from_server()
