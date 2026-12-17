extends Node
## 네트워크 허브(오토로드 "Net"). 서버→클라이언트 cl_*, 클라이언트→서버 srv_* RPC.
## 솔로 모드에서는 같은 함수를 네트워크 없이 바로 호출한다.

signal lobby_updated(state: Dictionary)
signal round_started(info: Dictionary)
signal snapshot_received(data: PackedInt32Array, me: Dictionary)
signal event_received(ev: Dictionary)
signal connected_ok
signal connect_failed(reason: String)

const DEFAULT_PORT := 9080

var server: GameServer = null
var is_solo := false
var is_dedicated := false
var my_name := ""


func _ready() -> void:
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(func() -> void: connect_failed.emit("서버에 연결할 수 없어요"))
	multiplayer.server_disconnected.connect(func() -> void: connect_failed.emit("서버와 연결이 끊겼어요"))
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)


# ------------------------------------------------------------ 시작

func host_dedicated(port: int) -> Error:
	var peer := WebSocketMultiplayerPeer.new()
	var err := peer.create_server(port)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	is_dedicated = true
	server = GameServer.new()
	server.name = "GameServer"
	add_child(server)
	server.setup_online()
	return OK


func join(url: String, player_name: String) -> void:
	leave()
	my_name = player_name
	var peer := WebSocketMultiplayerPeer.new()
	var err := peer.create_client(url)
	if err != OK:
		connect_failed.emit("주소가 올바르지 않아요: %s" % url)
		return
	multiplayer.multiplayer_peer = peer


## 인터넷 방의 방장: Online이 WebRTC 서버를 연 뒤 부른다. 내 브라우저가 판정한다.
func start_online_host(player_name: String) -> void:
	if server != null:
		server.queue_free()
	is_solo = false
	my_name = player_name
	server = GameServer.new()
	server.name = "GameServer"
	add_child(server)
	server.setup_online()
	server.add_player(1, player_name)


func start_solo(player_name: String, role: String) -> void:
	leave()
	is_solo = true
	my_name = player_name
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	server = GameServer.new()
	server.name = "GameServer"
	add_child(server)
	server.setup_solo(player_name, role)


func leave() -> void:
	Online.leave_room()
	if server != null:
		server.queue_free()
		server = null
	is_solo = false
	if multiplayer.multiplayer_peer != null and not (multiplayer.multiplayer_peer is OfflineMultiplayerPeer):
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()


func is_local_server() -> bool:
	return server != null


func _on_connected() -> void:
	srv_join.rpc_id(1, my_name)
	connected_ok.emit()


func _on_peer_connected(id: int) -> void:
	if is_dedicated:
		print("[server] 접속: %d" % id)


func _on_peer_disconnected(id: int) -> void:
	if server != null and multiplayer.is_server():
		if is_dedicated:
			print("[server] 퇴장: %d" % id)
		server.remove_player(id)


# ------------------------------------------------------------ 서버 → 클라이언트

## 서버가 peer에게 보낸다. 로컬(솔로) 대상이면 바로 호출.
func send_to(peer: int, method: String, args: Array) -> void:
	if peer == multiplayer.get_unique_id():
		callv(method, args)
		return
	if multiplayer.multiplayer_peer == null:
		return
	if multiplayer.multiplayer_peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return
	if multiplayer.is_server() and not multiplayer.get_peers().has(peer):
		return
	var call_args: Array = [peer, method]
	call_args.append_array(args)
	callv("rpc_id", call_args)


@rpc("authority", "call_remote", "reliable")
func cl_lobby(state: Dictionary) -> void:
	lobby_updated.emit(state)


@rpc("authority", "call_remote", "reliable")
func cl_round_start(info: Dictionary) -> void:
	round_started.emit(info)


@rpc("authority", "call_remote", "unreliable_ordered")
func cl_snap(data: PackedInt32Array, me: Dictionary) -> void:
	snapshot_received.emit(data, me)


@rpc("authority", "call_remote", "reliable")
func cl_event(ev: Dictionary) -> void:
	event_received.emit(ev)


# ------------------------------------------------------------ 클라이언트 → 서버

func send_input(dir: Vector2, aim: Vector2 = Vector2.ZERO, run: bool = false) -> void:
	if is_local_server():
		server.on_input(multiplayer.get_unique_id(), dir, aim, run)
	elif _online():
		srv_input.rpc_id(1, dir, aim, run)


func send_action(target_id: int, dir: Vector2 = Vector2.ZERO) -> void:
	if is_local_server():
		server.on_action(multiplayer.get_unique_id(), target_id, dir)
	elif _online():
		srv_action.rpc_id(1, target_id, dir)


func send_spectate(target_id: int) -> void:
	if is_local_server():
		server.on_spectate(multiplayer.get_unique_id(), target_id)
	elif _online():
		srv_spectate.rpc_id(1, target_id)


@rpc("any_peer", "call_remote", "reliable")
func srv_spectate(target_id: int) -> void:
	if server != null and multiplayer.is_server():
		server.on_spectate(multiplayer.get_remote_sender_id(), target_id)


func send_start() -> void:
	if is_local_server():
		server.request_start(multiplayer.get_unique_id())
	elif _online():
		srv_start.rpc_id(1)


func _online() -> bool:
	var p := multiplayer.multiplayer_peer
	return p != null and not (p is OfflineMultiplayerPeer) and not multiplayer.is_server() \
		and p.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED


@rpc("any_peer", "call_remote", "reliable")
func srv_join(player_name: String) -> void:
	if server != null and multiplayer.is_server():
		server.add_player(multiplayer.get_remote_sender_id(), player_name)


@rpc("any_peer", "call_remote", "unreliable_ordered")
func srv_input(dir: Vector2, aim: Vector2, run: bool) -> void:
	if server != null and multiplayer.is_server():
		server.on_input(multiplayer.get_remote_sender_id(), dir, aim, run)


@rpc("any_peer", "call_remote", "reliable")
func srv_action(target_id: int, dir: Vector2) -> void:
	if server != null and multiplayer.is_server():
		server.on_action(multiplayer.get_remote_sender_id(), target_id, dir)


@rpc("any_peer", "call_remote", "reliable")
func srv_start() -> void:
	if server != null and multiplayer.is_server():
		server.request_start(multiplayer.get_remote_sender_id())
