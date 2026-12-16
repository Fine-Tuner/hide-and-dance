// 로비 서버 동작 테스트 (로컬 wrangler dev 상대로)
// 실행: (server/lobby에서) npx wrangler dev --port 8787  &  node test/lobby_test.mjs
const URL = process.env.LOBBY_URL || "ws://127.0.0.1:8787/ws";
let failures = 0;
const check = (cond, msg) => {
	console.log(`${cond ? "ok  " : "FAIL"} ${msg}`);
	if (!cond) failures++;
};

function client() {
	const ws = new WebSocket(URL);
	const inbox = [];
	const waiters = [];
	ws.onmessage = (e) => {
		const msg = JSON.parse(e.data);
		const i = waiters.findIndex((w) => w.type === msg.t);
		if (i >= 0) waiters.splice(i, 1)[0].resolve(msg);
		else inbox.push(msg);
	};
	const opened = new Promise((r) => (ws.onopen = r));
	return {
		ws,
		opened,
		send: (obj) => ws.send(JSON.stringify(obj)),
		next: (type, ms = 3000) => {
			const i = inbox.findIndex((m) => m.t === type);
			if (i >= 0) return Promise.resolve(inbox.splice(i, 1)[0]);
			return new Promise((resolve, reject) => {
				waiters.push({ type, resolve });
				setTimeout(() => reject(new Error(`timeout waiting ${type}`)), ms);
			});
		},
	};
}

const host = client();
const guest = client();
await Promise.all([host.opened, guest.opened]);

host.send({ t: "host", name: "방장", room: "" });
const hosted = await host.next("hosted");
check(/^[A-Z]{4}$/.test(hosted.code) && hosted.id === 1, `방 만들기 → 코드 ${hosted.code}, id 1`);
check(Array.isArray(hosted.ice) && hosted.ice.length >= 1, "ICE 서버 목록 받음");

guest.send({ t: "list" });
const list = await guest.next("rooms");
check(list.rooms.some((r) => r.code === hosted.code && r.name === "방장의 방"), "방 목록에 보임");

guest.send({ t: "join", code: hosted.code.toLowerCase(), name: "손님" });
const joined = await guest.next("joined");
const peerJoined = await host.next("peer_joined");
check(joined.id === 2 && joined.host_name === "방장", "코드로 참가 (소문자도 OK) → id 2");
check(peerJoined.id === 2 && peerJoined.name === "손님", "방장에게 참가 알림");

guest.send({ t: "signal", to: 1, data: { kind: "sdp", type: "offer", sdp: "x" } });
const sig = await host.next("signal");
check(sig.from === 2 && sig.data.sdp === "x", "연결 정보(signal) 전달: 손님 → 방장");
host.send({ t: "signal", to: 2, data: { kind: "ice", name: "c" } });
const sig2 = await guest.next("signal");
check(sig2.from === 1 && sig2.data.name === "c", "연결 정보(signal) 전달: 방장 → 손님");

host.send({ t: "update", players: 2, playing: true });
guest.send({ t: "list" });
const list2 = await guest.next("rooms");
const r = list2.rooms.find((x) => x.code === hosted.code);
check(r && r.players === 2 && r.playing === true, "방장 갱신(인원·진행중) 반영");

const third = client();
await third.opened;
third.send({ t: "quick", name: "빠른" });
const q = await third.next("joined");
check(q.code === hosted.code && q.id === 3, "빠른 시작 → 자리 있는 방에 참가");
await host.next("peer_joined");

third.send({ t: "leave" });
const left = await host.next("peer_left");
check(left.id === 3, "참가자가 leave 하면 방장에게 알림 (웹소켓은 유지)");
third.send({ t: "list" });
const stillOpen = await third.next("rooms");
check(!!stillOpen, "나간 뒤에도 로비 웹소켓은 살아 있음");
third.ws.close();

guest.send({ t: "join", code: "QQQQ", name: "x" });
const err = await guest.next("error");
check(err.msg.includes("찾을 수 없"), "없는 방 코드 → 오류");

host.ws.close();
const closed = await guest.next("room_closed");
check(!!closed, "방장이 나가면 방 닫힘 알림");
guest.send({ t: "list" });
const list3 = await guest.next("rooms");
check(!list3.rooms.some((x) => x.code === hosted.code), "닫힌 방은 목록에서 사라짐");

const lonely = client();
await lonely.opened;
lonely.send({ t: "list" });
const before = await lonely.next("rooms");
if (before.rooms.length === 0) {
	lonely.send({ t: "quick", name: "혼자" });
	const none = await lonely.next("quick_none");
	check(!!none, "빠른 시작인데 방이 없으면 quick_none");
} else {
	console.log(`skip quick_none 확인 (다른 방 ${before.rooms.length}개가 열려 있음 — 실서버)`);
}

guest.ws.close();
lonely.ws.close();
console.log(`\n${failures === 0 ? "ALL PASS" : failures + " FAILURES"}`);
process.exit(failures === 0 ? 0 : 1);
