# 숨바꼭질 댄스파티 (Godot 4.7 · 웹 · 멀티)

NPC 군중 속에 숨는 2D 픽셀 숨바꼭질 게임.

## 플레이하기

**브라우저에서 바로: https://fine-tuner.github.io/hide-and-dance/** (PC·폰, 설치 없음)

1. 한 명이 **방 만들기** → 로비 위의 **방 코드**(4글자)를 알려주거나 **초대 링크 복사**로 링크를 보낸다
2. 다른 사람은 링크를 열고 **코드로 참가** (또는 메뉴의 방 목록에서 방을 누르거나 **빠른 시작**)
3. 2명 이상이면 방장이 **게임 시작**. 최대 8명
4. 혼자라면 **솔로: 술래 / 도망자**로 AI와 연습

> 방장 브라우저가 게임을 판정한다. 방장은 게임 중에 탭을 바꾸거나 창을 내리지 마세요(모두 멈춰요).
> 회사·학교처럼 직접 연결을 막는 네트워크나 휴대폰 데이터에서는 연결이 안 될 수 있어요(TURN 중계 미설정).

- **도망자**: NPC와 똑같이 생겼다. AI처럼 걷고 멈추며 군중에 섞인다. 흥 게이지가 꾸준히 차고, 100%가 되면 강제로 웃긴 행동(춤바람 · 휠윈드 · 불꽃 회오리 · 축포 발사 · 하트 뿅뿅)을 터뜨린다. 35% 이상이면 Space로 원하는 타이밍에 미리 터뜨릴 수 있다.
- **술래**: 총을 쏜다. 총알은 처음 닿는 사람을 맞히고, 나무 기둥·노점·분수대·가로등·벤치에 막힌다. 도망자를 맞히면 탈락, NPC를 맞히면 술래가 2.5초 기절. 술래는 NPC보다 빠르다.
- **NPC는 절대 이상한 행동을 하지 않는다.** 춤·휠윈드 같은 행동은 유저(도망자)만 한다.
- **랜덤 맵**: 라운드마다 길·광장·노점·가로등·나무 배치가 바뀐다.
- **손전등 시야(밤)**: 술래 화면은 어둡다. 손전등 원뿔, 발밑, 가로등·노점·분수대 불빛 아래만 또렷하고, 어둠 속 사람은 누군지 모를 실루엣이다. 어둠에서 행동 중이면 작은 반짝임만 보인다. 술래는 마우스로 손전등 방향을 돌린다(아니면 걷는 방향). 도망자 화면에는 술래 손전등 범위가 보인다. 판정은 서버가 해서, 시야 밖 정보는 술래에게 아예 보내지 않는다.
- **흥 전염**: 도망자가 흥을 터뜨리면 반경 54px 안의 다른 도망자가 0.3~0.8초 늦게 같은 춤을 따라 추고 흥이 40% 풀린다(NPC는 따라 하지 않는다).
- 라운드 150초. 도망자를 모두 잡으면 술래 승리, 한 명이라도 버티면 도망자 승리. 술래는 라운드마다 돌아가며 맡는다.

조작
- PC: WASD/방향키 이동, 술래는 마우스로 손전등 조준·클릭(또는 Space)으로 발사·우클릭 이동, 도망자는 클릭 이동·Space로 흥 터뜨리기
- 모바일(가로·세로 모두): 왼쪽(세로면 왼쪽 아래)을 누르고 끌면 조이스틱, 화면 탭하면 술래는 그쪽으로 발사·도망자는 그쪽으로 이동, 오른쪽 아래 버튼으로 발사/흥 터뜨리기

## 온라인 구조 (Spell Arena와 동일)

- **방장 브라우저 = 판정 서버**: 방장 기기에서 `GameServer`가 돈다
- **플레이어끼리 WebRTC로 직접 연결**: 게임 데이터는 서버를 거치지 않는다
- **로비 서버** `server/lobby` (Cloudflare Worker + Durable Object, 무료): 방 목록·방 코드·연결 정보 전달만
  - 주소: `wss://hide-and-dance-lobby.fine-tuner.workers.dev/ws`
  - 배포: `cd server/lobby && npx wrangler deploy` / 테스트: `npx wrangler dev --port 8787` 후 `node test/lobby_test.mjs`
- **웹**: GitHub Pages. 배포: `tools/deploy_web.sh`
- 로컬 로비로 테스트: 주소 뒤에 `?lobby=ws://127.0.0.1:8787/ws`

## 개발용 실행 (전용 서버 방식, 같은 와이파이)

```bash
# 1) 멀티 서버 (권한 서버, WebSocket 9080)
godot --headless --path . -- --server            # 포트 바꾸기: -- --server --port 9090

# 2) 웹 빌드
godot --headless --export-release "Web" build/web/index.html

# 3) 웹 서빙 후 브라우저에서 http://localhost:8060
python3 -m http.server 8060 --directory build/web
```

전용 서버로 직접 접속하려면 웹 주소에 `?server=ws://주소:9080`을 붙이면 메뉴에 "직접 접속" 칸이 나온다.
솔로 모드(술래/도망자)는 서버 없이 브라우저 안에서 AI 봇과 돈다.

## 구조

| 파일 | 역할 |
|---|---|
| `scripts/game_server.gd` | 권한 시뮬레이션: NPC AI, 흥 게이지, 잡기 판정, 파티 타임, 봇 술래/도망자, 스냅샷 15Hz |
| `scripts/net.gd` | 오토로드 `Net`. 서버→클라 `cl_*`, 클라→서버 `srv_*` RPC. 솔로는 같은 함수를 직접 호출 |
| `scripts/online.gd` | 오토로드 `Online`. 로비 접속, 방 만들기/참가, WebRTC 연결 |
| `server/lobby/` | Cloudflare 로비(시그널링) 서버 |
| `scripts/world_view.gd` | 맵·캐릭터·이펙트·카메라·HUD·입력 |
| `scripts/char_node.gd` | 캐릭터 보간, 걷기/행동 애니메이션, pixelfx 이펙트 부착 |
| `scripts/art.gd` | 캐릭터·소품·타일 픽셀 아트를 코드로 생성 |
| `scripts/map_data.gd` | 고정 시드 맵과 충돌 (서버·클라 동일) |
| `scripts/fx_player.gd`, `scripts/fx_db.gd` | pixelfx 스프라이트 시트 재생 |
| `test/solo_sim.gd`, `test/net_client.gd` | 헤드리스 자동 점검 |

## 이펙트 (pixelfx)

`assets/fx/*.png`는 [patch-gg/pixelfx](https://github.com/patch-gg/pixelfx)(MIT)에서 `node tools/render.mjs <id> --sheet`로 내보낸 시트다.
`music-notes`(춤바람)는 pixelfx 스킬의 초안→렌더→검토→수정 루프로 이 게임용으로 새로 만든 효과다.

## 점검

```bash
godot --headless --script test/solo_sim.gd -- seeker   # 또는 hider
godot --headless --script test/vision_contagion_test.gd # 시야·전염 단위 점검
godot --headless -- --server &
godot --headless --script test/net_client.gd -- 철수 x &
godot --headless --script test/net_client.gd -- 영희 x
```

## 라이선스

- 이펙트: pixelfx, MIT (`assets/fx/PIXELFX_LICENSE.txt`)
- 폰트: 갈무리11 Galmuri11, SIL OFL 1.1 (`assets/fonts/OFL.md`)
