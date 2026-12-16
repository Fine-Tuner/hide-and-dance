extends RefCounted
class_name Emotes
## 흥 게이지가 터지면 나오는 웃긴 행동들. id 0은 "없음".

const NONE := 0
const DANCE := 1
const WHIRLWIND := 2
const FIRE_SPIN := 3
const FIREWORK := 4
const HEARTS := 5
const CONFUSED := 6
const STUNNED := 7 # 술래 헛방 기절 (게이지 행동 아님)

## 게이지로 터지는 행동 목록
const FUNNY: Array[int] = [DANCE, WHIRLWIND, FIRE_SPIN, FIREWORK, HEARTS]

const INFO := {
	DANCE: {"name": "춤바람", "time": 3.0, "fx": ["music-notes"], "fx_head": true},
	WHIRLWIND: {"name": "휠윈드", "time": 3.0, "fx": ["tornado"], "fx_head": false},
	FIRE_SPIN: {"name": "불꽃 회오리", "time": 3.0, "fx": ["fire-tornado"], "fx_head": false},
	FIREWORK: {"name": "축포 발사", "time": 2.6, "fx": ["firework-burst", "confetti"], "fx_head": false},
	HEARTS: {"name": "하트 뿅뿅", "time": 2.4, "fx": ["heal"], "fx_head": false},
	CONFUSED: {"name": "어리둥절", "time": 2.4, "fx": ["confused"], "fx_head": true},
	STUNNED: {"name": "기절", "time": 2.5, "fx": ["stunned"], "fx_head": true},
}


static func duration(id: int) -> float:
	if INFO.has(id):
		return float(INFO[id]["time"])
	return 0.0


static func moves_in_circle(id: int) -> bool:
	return id == WHIRLWIND or id == FIRE_SPIN
