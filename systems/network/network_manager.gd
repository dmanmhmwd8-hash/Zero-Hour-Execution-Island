extends Node
## NetworkManager: LAN multiplayer for up to 4 players (ENetMultiplayerPeer).
## The host owns all authoritative decisions. Solo uses the same systems with
## no network peer.

signal lobby_updated
signal connection_failed(reason: String)
signal connected_to_server
signal server_closed
signal game_start_requested(rng_seed: int)
signal player_list_changed
signal returned_to_menu

enum Mode { SOLO, HOST, CLIENT }

const DEFAULT_PORT: int = 7777
const MAX_PLAYERS: int = 4
const PLAYER_COLORS: Array[Color] = [
	Color(0.95, 0.55, 0.25), Color(0.35, 0.7, 0.95),
	Color(0.55, 0.85, 0.4), Color(0.9, 0.45, 0.75),
]

var mode: Mode = Mode.SOLO
var players: Dictionary = {}
var room_name: String = "جزيرة الإعدام"
var host_ip: String = "127.0.0.1"
var port: int = DEFAULT_PORT
var local_player_name: String = "سجين"
var rng_seed: int = 0
var join_reason: String = ""


func _ready() -> void:
	SaveSystem.load_all()
	local_player_name = str(SaveSystem.settings.get("player_name", "سجين"))
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)


func is_host() -> bool:
	return mode != Mode.CLIENT


func local_id() -> int:
	if mode == Mode.SOLO:
		return 1
	return multiplayer.get_unique_id()


func player_count() -> int:
	return players.size() if mode != Mode.SOLO else 1


func host_game(pname: String = "", p_port: int = DEFAULT_PORT) -> bool:
	leave_game()
	local_player_name = pname.strip_edges() if pname.strip_edges() != "" else "سجين"
	port = p_port if p_port > 0 else DEFAULT_PORT
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(port, MAX_PLAYERS)
	if err != OK:
		connection_failed.emit("تعذر إنشاء الغرفة. المنفذ مستخدم أو غير متاح.")
		return false
	multiplayer.multiplayer_peer = peer
	mode = Mode.HOST
	players = {1: _make_player(1, local_player_name)}
	lobby_updated.emit()
	return true


func join_game(ip: String, pname: String = "", p_port: int = DEFAULT_PORT) -> bool:
	leave_game()
	local_player_name = pname.strip_edges() if pname.strip_edges() != "" else "سجين"
	host_ip = ip.strip_edges()
	port = p_port if p_port > 0 else DEFAULT_PORT
	if host_ip == "":
		connection_failed.emit("أدخل عنوان IP للمضيف.")
		return false
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(host_ip, port)
	if err != OK:
		connection_failed.emit("تعذر الاتصال بالعنوان المحدد.")
		return false
	multiplayer.multiplayer_peer = peer
	mode = Mode.CLIENT
	return true


func leave_game(notify_menu: bool = true) -> void:
	if multiplayer.multiplayer_peer != null:
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = null
	mode = Mode.SOLO
	players = {}
	join_reason = ""
	if notify_menu:
		lobby_updated.emit()


func start_solo() -> void:
	leave_game(false)
	mode = Mode.SOLO
	players = {1: _make_player(1, local_player_name)}
	rng_seed = randi()
	game_start_requested.emit(rng_seed)


func set_local_name(pname: String) -> void:
	local_player_name = pname.strip_edges() if pname.strip_edges() != "" else "سجين"
	SaveSystem.settings["player_name"] = local_player_name
	SaveSystem.save_all()
	if mode == Mode.HOST:
		players[1]["name"] = local_player_name
		_broadcast_lobby()
	elif mode == Mode.CLIENT:
		_request_set_name.rpc_id(1, local_player_name)


func set_ready(ready: bool) -> void:
	if mode == Mode.HOST:
		_apply_ready(1, ready)
	elif mode == Mode.CLIENT:
		_request_ready.rpc_id(1, ready)


func request_start_game() -> void:
	if mode == Mode.HOST:
		if players.size() > MAX_PLAYERS:
			return
		# The host can start when every remote player is ready.
		for id in players:
			if id != 1 and not bool(players[id].get("ready", false)):
				GameState.notify("بانتظار جاهزية جميع اللاعبين.")
				return
		rng_seed = randi()
		_begin_game.rpc(rng_seed)
	elif mode == Mode.SOLO:
		start_solo()


func _make_player(id: int, pname: String, color_index: int = -1) -> Dictionary:
	var idx := color_index
	if idx < 0:
		var used: Array = []
		for pid in players:
			used.append(int(players[pid].get("color", 0)))
		idx = 0
		while used.has(idx) and idx < PLAYER_COLORS.size() - 1:
			idx += 1
	return {"name": pname, "ready": id == 1, "color": idx}


func _broadcast_lobby() -> void:
	if mode == Mode.SOLO:
		lobby_updated.emit()
		return
	_apply_lobby.rpc(players)


func _apply_ready(id: int, ready: bool) -> void:
	if not players.has(id):
		return
	players[id]["ready"] = ready
	_broadcast_lobby()


# --- RPC from clients to host ---

@rpc("any_peer", "call_remote", "reliable")
func _request_join(pname: String) -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	if players.size() >= MAX_PLAYERS:
		_join_rejected.rpc_id(id, "الغرفة ممتلئة (الحد 4 لاعبين).")
		return
	if id == 1:
		return
	players[id] = _make_player(id, pname.strip_edges() if pname.strip_edges() != "" else "سجين")
	_broadcast_lobby()


@rpc("any_peer", "call_remote", "reliable")
func _request_ready(ready: bool) -> void:
	if not multiplayer.is_server():
		return
	_apply_ready(multiplayer.get_remote_sender_id(), ready)


@rpc("any_peer", "call_remote", "reliable")
func _request_set_name(pname: String) -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	if players.has(id):
		players[id]["name"] = pname
		_broadcast_lobby()


@rpc("authority", "call_remote", "reliable")
func _join_rejected(reason: String) -> void:
	join_reason = reason
	leave_game()
	connection_failed.emit(reason)


@rpc("authority", "call_remote", "reliable")
func _apply_lobby(lobby_data: Dictionary) -> void:
	if mode != Mode.CLIENT:
		return
	players = lobby_data
	lobby_updated.emit()


@rpc("authority", "call_local", "reliable")
func _begin_game(seed_value: int) -> void:
	rng_seed = seed_value
	game_start_requested.emit(rng_seed)


@rpc("any_peer", "call_local", "reliable")
func _player_left_lobby(id: int) -> void:
	players.erase(id)
	lobby_updated.emit()


# --- ENet callbacks ---

func _on_peer_connected(_id: int) -> void:
	if mode == Mode.HOST:
		# The peer sends its name with _request_join right after connecting.
		pass


func _on_peer_disconnected(id: int) -> void:
	if mode == Mode.HOST and players.has(id):
		players.erase(id)
		_broadcast_lobby()
		_game_player_left.rpc(id)


@rpc("authority", "call_local", "reliable")
func _game_player_left(_id: int) -> void:
	player_list_changed.emit()


func _on_connected_to_server() -> void:
	if mode == Mode.CLIENT:
		connected_to_server.emit()
		_request_join.rpc_id(1, local_player_name)


func _on_connection_failed() -> void:
	if mode != Mode.CLIENT:
		return
	leave_game()
	connection_failed.emit("فشل الاتصال. تأكد من عنوان IP وأن الجهازين على نفس الشبكة.")


func _on_server_disconnected() -> void:
	if mode != Mode.CLIENT:
		return
	leave_game()
	server_closed.emit()
