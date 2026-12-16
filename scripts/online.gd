extends Node
## 인터넷 대전 (오토로드 "Online"). Spell Arena의 구조를 그대로 가져왔다.
##
## 1) Cloudflare 로비(웹소켓)에서 방을 만들거나 코드로 찾는다.
## 2) 같은 방 사람끼리 WebRTC로 직접 연결한다. 로비는 처음 연결 정보만 전달한다.
## 3) 방장 = peer id 1 = 판정하는 사람. 방장 브라우저에서 GameServer가 돈다.
##    연결되고 나면 Godot multiplayer API(rpc)를 그대로 쓰므로 Net/GameServer는 그대로다.

signal rooms_updated(rooms: Array)
signal room_ready ## 방장: 방이 만들어짐 / 참가자: 방장과 연결됨
signal room_failed(message: String)
signal room_closed

## 배포한 로비 주소. 로컬 테스트는 주소 뒤에 ?lobby=ws://127.0.0.1:8787/ws
const DEFAULT_LOBBY_URL := "wss://hide-and-dance-lobby.fine-tuner.workers.dev/ws"
const CONNECT_TIMEOUT := 15.0
const UPDATE_EVERY := 2.0 ## 방장은 이 간격으로 살아 있음을 알린다 (로비가 20초 소식 없으면 방을 지움)

var lobby_url := DEFAULT_LOBBY_URL
var relay_only := false
var room_code := ""
var rooms: Array = []
var in_room := false
var is_host := false

var _ws := WebSocketPeer.new()
var _last_state := WebSocketPeer.STATE_CLOSED
var _outbox: Array[String] = []
var _rtc: WebRTCMultiplayerPeer
var _connections := {}
var _ice: Array = []
var _my_id := 0
var _name := ""
var _connect_timer := 0.0
var _update_timer := 0.0


func _ready() -> void:
	if OS.has_feature("web"):
		var q: Variant = JavaScriptBridge.eval("(new URLSearchParams(window.location.search).get('lobby') || '')")
		if q is String and String(q) != "":
			lobby_url = String(q)
		relay_only = JavaScriptBridge.eval("(new URLSearchParams(window.location.search).get('relay') === '1')") == true
	var args := OS.get_cmdline_user_args()
	for a: String in args:
		if a.begins_with("--lobby="):
			lobby_url = a.substr(8)
	multiplayer.connected_to_server.connect(_on_connected_to_host)


func _process(delta: float) -> void:
	_ws.poll()
	var state := _ws.get_ready_state()
	if state == WebSocketPeer.STATE_OPEN:
		if _last_state != WebSocketPeer.STATE_OPEN:
			for text in _outbox:
				_ws.send_text(text)
			_outbox.clear()
		while _ws.get_available_packet_count() > 0:
			var msg: Variant = JSON.parse_string(_ws.get_packet().get_string_from_utf8())
			if msg is Dictionary:
				_handle(msg)
	elif state == WebSocketPeer.STATE_CLOSED and _last_state != WebSocketPeer.STATE_CLOSED:
		if not _outbox.is_empty() or (in_room and not is_host):
			room_failed.emit("로비 서버에 연결하지 못했어요")
		_outbox.clear()
	_last_state = state

	if _connect_timer > 0.0:
		# 방장과 연결됐는지 상태를 직접 확인한다 (시그널에 기대지 않는다)
		if _rtc != null and _rtc.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED and _rtc.has_peer(1) \
				and (_rtc.get_peer(1)["connected"] as bool):
			_connect_timer = 0.0
			room_ready.emit()
			return
		_connect_timer -= delta
		if _connect_timer <= 0.0:
			leave_room()
			room_failed.emit("방장과 연결하지 못했어요. 네트워크가 직접 연결을 막고 있을 수 있어요.")

	# 방장: 인원·진행 상태를 로비에 주기적으로 알린다 (방 목록 + 유령 방 정리용)
	if in_room and is_host:
		_update_timer -= delta
		if _update_timer <= 0.0:
			_update_timer = UPDATE_EVERY
			var players := 1
			var playing := false
			if Net.server != null:
				players = maxi(1, Net.server.players.size())
				playing = Net.server.phase != GameServer.Phase.LOBBY
			_send({"t": "update", "players": players, "playing": playing})


# ---------------------------------------------------------------- 메뉴에서 부르는 함수

func refresh_rooms() -> void:
	_send({"t": "list"})


func host_room(player_name: String) -> void:
	_name = player_name
	_send({"t": "host", "name": player_name})


func join_room(code: String, player_name: String) -> void:
	_name = player_name
	_send({"t": "join", "code": code.strip_edges().to_upper(), "name": player_name})


func quick_play(player_name: String) -> void:
	_name = player_name
	_send({"t": "quick", "name": player_name})


func leave_room() -> void:
	if in_room:
		_send({"t": "leave"})
	in_room = false
	is_host = false
	room_code = ""
	_connect_timer = 0.0
	for conn: WebRTCPeerConnection in _connections.values():
		conn.close()
	_connections.clear()
	if _rtc != null:
		_rtc.close()
		if multiplayer.multiplayer_peer == _rtc:
			multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	_rtc = null


# ---------------------------------------------------------------- 로비 메시지

func _send(msg: Dictionary) -> void:
	var text := JSON.stringify(msg)
	if _ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		_ws.send_text(text)
		return
	_outbox.append(text)
	if _ws.get_ready_state() == WebSocketPeer.STATE_CLOSED:
		_ws = WebSocketPeer.new()
		var err := _ws.connect_to_url(lobby_url)
		if err != OK:
			_outbox.clear()
			room_failed.emit("로비 서버 주소가 잘못됐어요 (%s)" % error_string(err))


func _handle(msg: Dictionary) -> void:
	match str(msg.get("t", "")):
		"rooms":
			rooms = msg.get("rooms", [])
			rooms_updated.emit(rooms)
		"hosted":
			_start_room(msg, true)
			room_ready.emit()
		"joined":
			_start_room(msg, false)
			_connect_timer = CONNECT_TIMEOUT
			_create_connection(1)
		"quick_none":
			host_room(_name)
		"peer_joined":
			if is_host:
				_create_connection(int(msg["id"]))
		"peer_left":
			if is_host:
				_drop_peer(int(msg["id"]))
		"signal":
			_on_signal(int(msg.get("from", 0)), msg.get("data", {}))
		"room_closed":
			if in_room and not is_host:
				leave_room()
				room_closed.emit()
		"error":
			room_failed.emit(str(msg.get("msg", "알 수 없는 오류")))


func _start_room(msg: Dictionary, host: bool) -> void:
	leave_room()
	in_room = true
	is_host = host
	room_code = str(msg.get("code", ""))
	_my_id = int(msg.get("id", 1))
	_ice = msg.get("ice", [])
	_update_timer = 0.0
	_rtc = WebRTCMultiplayerPeer.new()
	if host:
		_rtc.create_server()
	else:
		_rtc.create_client(_my_id)
	multiplayer.multiplayer_peer = _rtc


func _on_connected_to_host() -> void:
	if in_room and not is_host and _connect_timer > 0.0:
		_connect_timer = 0.0
		room_ready.emit()


# ---------------------------------------------------------------- WebRTC

func _create_connection(peer_id: int) -> void:
	var conn := WebRTCPeerConnection.new()
	var config := {"iceServers": _ice}
	if relay_only:
		config["iceTransportPolicy"] = "relay"
	var err := conn.initialize(config)
	if err != OK:
		room_failed.emit("WebRTC를 시작하지 못했어요 (%s)" % error_string(err))
		return
	conn.session_description_created.connect(_on_local_description.bind(peer_id, conn))
	conn.ice_candidate_created.connect(_on_local_candidate.bind(peer_id))
	_rtc.add_peer(conn, peer_id)
	_connections[peer_id] = conn
	# 번호가 큰 쪽(참가자)이 연결을 제안한다. 방장(1)은 받기만 한다
	if peer_id < _my_id:
		conn.create_offer()


func _drop_peer(peer_id: int) -> void:
	if _connections.has(peer_id):
		(_connections[peer_id] as WebRTCPeerConnection).close()
		_connections.erase(peer_id)
	if _rtc != null and _rtc.has_peer(peer_id):
		_rtc.remove_peer(peer_id)


func _on_local_description(type: String, sdp: String, peer_id: int, conn: WebRTCPeerConnection) -> void:
	conn.set_local_description(type, sdp)
	_send({"t": "signal", "to": peer_id, "data": {"kind": "sdp", "type": type, "sdp": sdp}})


func _on_local_candidate(media: String, index: int, cand_name: String, peer_id: int) -> void:
	_send({"t": "signal", "to": peer_id, "data": {"kind": "ice", "media": media, "index": index, "name": cand_name}})


func _on_signal(from: int, data: Dictionary) -> void:
	var conn: WebRTCPeerConnection = _connections.get(from)
	if conn == null:
		return
	match str(data.get("kind", "")):
		"sdp":
			conn.set_remote_description(str(data["type"]), str(data["sdp"]))
		"ice":
			conn.add_ice_candidate(str(data["media"]), int(data["index"]), str(data["name"]))
