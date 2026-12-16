// 숨바꼭질 댄스파티 로비(시그널링) 서버 (Spell Arena 로비에서 가져옴)
//
// 하는 일: 방 목록 · 방 만들기 · 방 코드로 참가 · 빠른 시작 · WebRTC 연결 정보(SDP/ICE) 전달.
// 하지 않는 일: 게임 데이터 중계. 게임은 방장 기기가 판정하고, 플레이어끼리 WebRTC로 직접 주고받는다.
//
// 구조: Worker가 /ws 웹소켓 요청을 하나의 Durable Object("로비")로 넘긴다.
// 웹소켓 "휴면(Hibernation)" API를 써서, 아무도 말하지 않는 동안에는 비용(실행 시간)이 들지 않는다.
// 휴면하면 메모리가 사라지므로, 방 정보는 각 소켓에 붙인 attachment에 저장하고 필요할 때 다시 모은다.
//
// 메시지 (JSON, 필드 t = 종류)
//   클라이언트 → 서버
//     list                       방 목록 요청
//     host  {name, room}         방 만들기 (나는 peer id 1)
//     join  {code, name}         방 코드로 참가
//     quick {name}               빠른 시작: 자리 있는 방에 참가, 없으면 quick_none
//     signal {to, data}          같은 방의 상대에게 WebRTC 연결 정보 전달
//     update {players, playing}  (방장) 인원·진행 상태 갱신
//     leave                      방에서 나가기 (웹소켓은 유지 → 로비 화면으로)
//   서버 → 클라이언트
//     rooms {rooms}              방 목록
//     hosted {code, id, ice}     방을 만들었음
//     joined {code, id, host_name, ice}
//     peer_joined {id, name}     (방장에게) 누가 들어옴
//     peer_left {id}             (방장에게) 누가 나감
//     room_closed                방장이 나가서 방이 없어짐
//     signal {from, data}
//     quick_none                 들어갈 방이 없음 → 클라이언트가 방을 만든다
//     error {msg}

const MAX_PLAYERS = 8;
const CODE_CHARS = "ABCDEFGHJKLMNPQRSTUVWXYZ"; // 헷갈리는 I, O 제외
const MAX_NAME = 12;
// 방장은 게임 중 2초마다 update를 보낸다. 이만큼 소식이 없으면 끊긴 방(유령 방)으로 보고 지운다
// (브라우저 탭이 갑자기 닫히면 웹소켓 종료가 서버에 늦게 전달되거나 안 될 수 있다)
const STALE_MS = 20000;

export default {
	async fetch(request, env) {
		const url = new URL(request.url);
		if (url.pathname === "/ws") {
			if (request.headers.get("Upgrade") !== "websocket") {
				return new Response("websocket only", { status: 426 });
			}
			const stub = env.LOBBY.get(env.LOBBY.idFromName("main"));
			return stub.fetch(request);
		}
		return new Response("Hide and Dance lobby OK", { headers: { "content-type": "text/plain; charset=utf-8" } });
	},
};

export class Lobby {
	constructor(ctx, env) {
		this.ctx = ctx;
		this.env = env;
	}

	async fetch(request) {
		const pair = new WebSocketPair();
		const [client, server] = Object.values(pair);
		this.ctx.acceptWebSocket(server);
		server.serializeAttachment({ code: null, id: 0, name: "", host: false });
		return new Response(null, { status: 101, webSocket: client });
	}

	async webSocketMessage(ws, raw) {
		let msg;
		try {
			msg = JSON.parse(typeof raw === "string" ? raw : new TextDecoder().decode(raw));
		} catch {
			return;
		}
		const me = ws.deserializeAttachment() || {};
		if (me.host && me.room) {
			me.room.seen = Date.now(); // 방장의 모든 메시지가 "살아 있음" 신호
			ws.serializeAttachment(me);
		}
		switch (msg.t) {
			case "list":
				send(ws, { t: "rooms", rooms: this.listRooms() });
				break;
			case "host":
				await this.host(ws, me, msg);
				break;
			case "join":
				await this.join(ws, me, String(msg.code || "").toUpperCase(), msg.name);
				break;
			case "quick": {
				const room = this.listRooms()
					.filter((r) => r.players < r.max)
					.sort((a, b) => b.players - a.players)[0];
				if (room) await this.join(ws, me, room.code, msg.name);
				else send(ws, { t: "quick_none" });
				break;
			}
			case "signal": {
				if (!me.code) return;
				const target = this.socketsIn(me.code).find((s) => att(s).id === msg.to);
				if (target) send(target, { t: "signal", from: me.id, data: msg.data });
				break;
			}
			case "leave":
				this.leave(ws);
				break;
			case "update": {
				if (!me.host) return;
				me.room.players = clampInt(msg.players, 1, MAX_PLAYERS);
				me.room.playing = !!msg.playing;
				ws.serializeAttachment(me);
				break;
			}
		}
	}

	async webSocketClose(ws) {
		this.leave(ws);
		try {
			ws.close(1000, "bye");
		} catch {}
	}

	async webSocketError(ws) {
		this.leave(ws);
	}

	// ─────────────── 방 ───────────────

	async host(ws, me, msg) {
		this.leave(ws); // 이미 다른 방에 있었다면 정리
		const code = this.newCode();
		const name = cleanName(msg.name);
		const roomName = cleanName(msg.room) || `${name}의 방`;
		const next = { code, id: 1, name, host: true, room: { name: roomName, players: 1, max: MAX_PLAYERS, playing: false, nextId: 2, seen: Date.now() } };
		ws.serializeAttachment(next);
		send(ws, { t: "hosted", code, id: 1, ice: await this.iceServers() });
	}

	async join(ws, me, code, rawName) {
		const host = this.hostOf(code);
		if (!host) return send(ws, { t: "error", msg: "방을 찾을 수 없어요" });
		const hostAtt = att(host);
		if (this.socketsIn(code).length >= hostAtt.room.max) return send(ws, { t: "error", msg: "방이 꽉 찼어요" });
		this.leave(ws);
		const id = hostAtt.room.nextId++;
		host.serializeAttachment(hostAtt);
		const name = cleanName(rawName);
		ws.serializeAttachment({ code, id, name, host: false });
		send(ws, { t: "joined", code, id, host_name: hostAtt.name, ice: await this.iceServers() });
		send(host, { t: "peer_joined", id, name });
	}

	// 소켓이 방에서 나갈 때: 방장이면 방을 닫고, 참가자면 방장에게 알린다
	leave(ws) {
		const me = ws.deserializeAttachment();
		if (!me || !me.code) return;
		const code = me.code;
		ws.serializeAttachment({ code: null, id: 0, name: me.name, host: false });
		if (me.host) {
			for (const s of this.socketsIn(code)) {
				send(s, { t: "room_closed" });
				s.serializeAttachment({ code: null, id: 0, name: att(s).name, host: false });
			}
		} else {
			const host = this.hostOf(code);
			if (host) send(host, { t: "peer_left", id: me.id });
		}
	}

	listRooms() {
		const rooms = [];
		for (const s of this.ctx.getWebSockets()) {
			const a = att(s);
			if (a.host && a.code && this.isStale(s, a)) continue;
			if (a.host && a.code) {
				rooms.push({ code: a.code, name: a.room.name, host: a.name, players: a.room.players, max: a.room.max, playing: a.room.playing });
			}
		}
		return rooms;
	}

	socketsIn(code) {
		return this.ctx.getWebSockets().filter((s) => att(s).code === code);
	}

	hostOf(code) {
		const host = this.ctx.getWebSockets().find((s) => att(s).code === code && att(s).host);
		return host && !this.isStale(host, att(host)) ? host : undefined;
	}

	// 오래 소식 없는 방장 소켓이면 방을 닫고 소켓도 정리한다
	isStale(ws, a) {
		const seen = (a.room && a.room.seen) || 0;
		if (Date.now() - seen < STALE_MS) return false;
		this.leave(ws);
		try {
			ws.close(1001, "stale");
		} catch {}
		return true;
	}

	newCode() {
		const used = new Set(this.listRooms().map((r) => r.code));
		for (let tries = 0; tries < 1000; tries++) {
			let code = "";
			for (let i = 0; i < 4; i++) code += CODE_CHARS[Math.floor(Math.random() * CODE_CHARS.length)];
			if (!used.has(code)) return code;
		}
		return "ZZZZ";
	}

	// STUN(무료·무제한) + TURN 중계(설정돼 있으면 Cloudflare TURN 임시 자격증명, 24시간)
	// TURN은 휴대폰 데이터처럼 "직접 연결"이 막힌 네트워크에서 대신 데이터를 전달해 준다 (매달 1,000GB 무료)
	async iceServers() {
		const fallback = [{ urls: ["stun:stun.cloudflare.com:3478", "stun:stun.l.google.com:19302"] }];
		const keyId = this.env.TURN_KEY_ID;
		const token = this.env.TURN_KEY_API_TOKEN;
		if (!keyId || !token) return fallback;
		try {
			const res = await fetch(`https://rtc.live.cloudflare.com/v1/turn/keys/${keyId}/credentials/generate-ice-servers`, {
				method: "POST",
				headers: { Authorization: `Bearer ${token}`, "Content-Type": "application/json" },
				body: JSON.stringify({ ttl: 86400 }),
			});
			if (res.ok) {
				const data = await res.json();
				const servers = Array.isArray(data.iceServers) ? data.iceServers : data.iceServers ? [data.iceServers] : [];
				if (servers.length > 0) return servers;
			}
		} catch {}
		return fallback;
	}
}

function att(ws) {
	return ws.deserializeAttachment() || {};
}

function send(ws, obj) {
	try {
		ws.send(JSON.stringify(obj));
	} catch {}
}

function cleanName(raw) {
	return String(raw || "").trim().replace(/\s+/g, " ").slice(0, MAX_NAME);
}

function clampInt(v, lo, hi) {
	const n = Math.round(Number(v) || 0);
	return Math.max(lo, Math.min(hi, n));
}
