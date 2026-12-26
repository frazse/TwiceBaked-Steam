extends Node
# Sends one JSON message per line to DroidDeck, which listens while the page is open.
# Never blocks the game: what the socket will not take now waits in a bounded buffer.

signal opened

const RETRY_SECONDS := 2.0
const CONNECT_SECONDS := 5.0
const MAX_BUFFER := 1 << 20

var _token := ""
var _port := 0
var _tcp: StreamPeerTCP = null
var _buffer := PoolByteArray()
var _open := false
var _wait := 0.0

func setup(token: String, port: int) -> void:
	_token = token
	_port = port

func _ready() -> void:
	pause_mode = Node.PAUSE_MODE_PROCESS

func _exit_tree() -> void:
	_drop()

func is_open() -> bool:
	return _open

func send(message: Dictionary) -> bool:
	if not _open:
		return false
	var bytes := (to_json(message) + "\n").to_utf8()
	if _buffer.size() + bytes.size() > MAX_BUFFER:
		return false
	_buffer.append_array(bytes)
	return true

func _process(delta: float) -> void:
	if _tcp == null:
		_wait -= delta
		if _wait <= 0.0:
			_tcp = StreamPeerTCP.new()
			_wait = CONNECT_SECONDS
			if _tcp.connect_to_host("127.0.0.1", _port) != OK:
				_drop()
		return
	match _tcp.get_status():
		StreamPeerTCP.STATUS_CONNECTING:
			_wait -= delta
			if _wait <= 0.0:
				_drop()
		StreamPeerTCP.STATUS_CONNECTED:
			if not _open:
				_open = true
				_tcp.set_no_delay(true)
				_buffer = (_token + "\n").to_utf8()
				emit_signal("opened")
			_flush()
		_:
			_drop()

func _flush() -> void:
	if _buffer.empty():
		return
	var result = _tcp.put_partial_data(_buffer)
	if result[0] != OK:
		_drop()
	elif result[1] >= _buffer.size():
		_buffer = PoolByteArray()
	elif result[1] > 0:
		_buffer = _buffer.subarray(result[1], _buffer.size() - 1)

func _drop() -> void:
	if _tcp != null:
		_tcp.disconnect_from_host()
	_tcp = null
	_open = false
	_buffer = PoolByteArray()
	_wait = RETRY_SECONDS
