extends Node
## Two-process LAN smoke test. Host: `godot --headless --path . res://tests/lan_smoke.tscn -- host`
## Client: `godot --headless --path . res://tests/lan_smoke.tscn -- client`

var role: String = "host"
var frames: int = 0
var world: Node = null
var started: bool = false
var connected_at: int = -1


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		role = String(args[0])
	NetworkManager.game_start_requested.connect(_on_start)
	NetworkManager.connection_failed.connect(func(reason): print("[LAN] %s connection_failed: %s" % [role, reason]))
	NetworkManager.connected_to_server.connect(func(): print("[LAN] %s connected_to_server" % role))
	NetworkManager.lobby_updated.connect(func():
		print("[LAN] %s lobby update: players=%d" % [role, NetworkManager.players.size()])
		if role == "client" and NetworkManager.players.has(NetworkManager.local_id()) and not bool(NetworkManager.players[NetworkManager.local_id()].get("ready", false)):
			NetworkManager.set_ready(true))
	if role == "host":
		var ok := NetworkManager.host_game("مضيف-اختبار", 7799)
		print("[LAN] host_game=", ok)
	else:
		var ok := NetworkManager.join_game("127.0.0.1", "لاعب-اختبار", 7799)
		print("[LAN] join_game=", ok)


func _on_start(seed_value: int) -> void:
	print("[LAN] %s game_start_requested seed=%d" % [role, seed_value])
	var scene: PackedScene = load("res://scenes/game/game_world.tscn")
	world = scene.instantiate()
	add_child(world)


func _process(_delta: float) -> void:
	frames += 1
	var all_ready := NetworkManager.players.size() >= 2
	for pid in NetworkManager.players:
		if int(pid) != 1 and not bool(NetworkManager.players[pid].get("ready", false)):
			all_ready = false
	if role == "host" and not started and all_ready:
		started = true
		connected_at = frames
		print("[LAN] host sees %d players, requesting start" % NetworkManager.players.size())
		NetworkManager.request_start_game()
	if world != null and frames % 60 == 0:
		var pcount := get_tree().get_nodes_in_group("players").size()
		var gcount := get_tree().get_nodes_in_group("guards").size()
		var local = GameState.local_player
		var pos_text := "none"
		if local != null:
			pos_text = "(%.1f, %.1f, %.1f)" % [local.global_position.x, local.global_position.y, local.global_position.z]
		print("[LAN] %s frame=%d world_players=%d guards=%d local=%s day=%d alarm=%d" % [role, frames, pcount, gcount, pos_text, GameState.day, GameState.alarm_level])
	if frames >= 360:
		print("[LAN] %s FINISHED players_in_lobby=%d remote_sync_ok=%s" % [role, NetworkManager.players.size(), str(world != null and get_tree().get_nodes_in_group("players").size() == 2)])
		NetworkManager.leave_game()
		get_tree().quit(0)
