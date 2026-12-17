extends RefCounted
class_name WebTouch
## 웹(모바일 브라우저) 게임 화면 터치를 브라우저 이벤트로 직접 받는다.
## 이유: 아이폰 사파리는 터치 identifier가 0,1,2가 아니라 큰 임의의 수라서 엔진의 터치 처리(조이스틱 드래그)가 안 된다.
## 또 엔진은 첫 손가락만 마우스로 바꿔서, 조이스틱을 잡은 채 두 번째 손가락으로 버튼을 못 누른다.
## 그래서 조이스틱·달리기·행동 버튼·화면 탭을 모두 여기서 처리한다. 좌표는 캔버스 기준 0~1 비율.

const JS := """
(function () {
  if (window.__hd) return;
  const s = window.__hd = {
    enabled: false, zone: [0, 0, 0.42, 1], act: [0, 0, 0, 0], run: [0, 0, 0, 0],
    joy: false, joyId: null, sx: 0, sy: 0, x: 0, y: 0,
    runId: null, runHeld: false, taps: [], acts: 0, touches: 0, lastId: 0,
    tapId: null, tx: 0, ty: 0
  };
  const canvas = () => document.querySelector('canvas');
  const norm = (t) => {
    const r = canvas().getBoundingClientRect();
    return [(t.clientX - r.left) / r.width, (t.clientY - r.top) / r.height];
  };
  const inside = (p, b) => p[0] >= b[0] && p[1] >= b[1] && p[0] <= b[0] + b[2] && p[1] <= b[1] + b[3];
  const start = (e) => {
    s.touches += 1;
    if (!s.enabled) return;
    for (const t of e.changedTouches) {
      const p = norm(t);
      s.lastId = t.identifier;
      if (inside(p, s.act)) { s.acts += 1; continue; }
      if (inside(p, s.run)) { s.runId = t.identifier; s.runHeld = true; continue; }
      if (!s.joy && inside(p, s.zone)) {
        s.joy = true; s.joyId = t.identifier; s.sx = p[0]; s.sy = p[1]; s.x = p[0]; s.y = p[1];
        continue;
      }
      if (s.tapId === null) { s.tapId = t.identifier; s.tx = p[0]; s.ty = p[1]; }
    }
  };
  const move = (e) => {
    if (!s.enabled) return;
    for (const t of e.changedTouches) {
      if (s.joy && t.identifier === s.joyId) { const p = norm(t); s.x = p[0]; s.y = p[1]; }
    }
  };
  const end = (e) => {
    for (const t of e.changedTouches) {
      if (s.joy && t.identifier === s.joyId) { s.joy = false; s.joyId = null; }
      if (t.identifier === s.runId) { s.runId = null; s.runHeld = false; }
      if (t.identifier === s.tapId) {
        const p = norm(t);
        const r = canvas().getBoundingClientRect();
        const moved = Math.hypot((p[0] - s.tx) * r.width, (p[1] - s.ty) * r.height);
        if (s.enabled && moved < 14) s.taps.push(p[0], p[1]);
        s.tapId = null;
      }
    }
  };
  // 게임 쪽에서 부르는 함수 (숫자/문자열만 주고받는다)
  s.setZones = function (zx, zy, zw, zh, ax, ay, aw, ah, rx, ry, rw, rh) {
    s.zone = [zx, zy, zw, zh]; s.act = [ax, ay, aw, ah]; s.run = [rx, ry, rw, rh];
  };
  s.takeTaps = function () { const t = JSON.stringify(s.taps); s.taps = []; return t; };
  s.takeActs = function () { const n = s.acts; s.acts = 0; return n; };
  const opts = { passive: false, capture: true };
  window.addEventListener('touchstart', start, opts);
  window.addEventListener('touchmove', move, opts);
  window.addEventListener('touchend', end, opts);
  window.addEventListener('touchcancel', end, opts);
  // 사파리 확대(두 손가락) 제스처 막기
  document.addEventListener('gesturestart', (e) => e.preventDefault(), { passive: false });
})();
"""

var ok := false
var _hd: JavaScriptObject


func setup() -> void:
	if not OS.has_feature("web"):
		return
	JavaScriptBridge.eval(JS, true)
	var win: JavaScriptObject = JavaScriptBridge.get_interface("window")
	if win == null:
		return
	_hd = win.__hd
	ok = _hd != null


func set_enabled(v: bool) -> void:
	if ok:
		_hd.enabled = v


## 영역들을 화면 비율(0~1)로 알려준다
func set_zones(joy: Rect2, act: Rect2, run: Rect2) -> void:
	if not ok:
		return
	_hd.setZones(joy.position.x, joy.position.y, joy.size.x, joy.size.y,
		act.position.x, act.position.y, act.size.x, act.size.y,
		run.position.x, run.position.y, run.size.x, run.size.y)


func joy_active() -> bool:
	return ok and bool(_hd.joy)


## 조이스틱 시작점과 현재점 (화면 비율)
func joy_points() -> Array[Vector2]:
	return [Vector2(float(_hd.sx), float(_hd.sy)), Vector2(float(_hd.x), float(_hd.y))]


func run_held() -> bool:
	return ok and bool(_hd.runHeld)


## 쌓인 행동 버튼 누름 횟수를 가져오고 비운다
func take_acts() -> int:
	if not ok:
		return 0
	return int(_hd.takeActs())


## 쌓인 탭 위치(화면 비율)를 가져오고 비운다
func take_taps() -> Array[Vector2]:
	var out: Array[Vector2] = []
	if not ok:
		return out
	var raw: Variant = JSON.parse_string(str(_hd.takeTaps()))
	if raw is Array:
		var arr: Array = raw
		var i := 0
		while i + 1 < arr.size():
			out.append(Vector2(float(arr[i]), float(arr[i + 1])))
			i += 2
	return out


func touch_count() -> int:
	return int(_hd.touches) if ok else 0
