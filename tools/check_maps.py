#!/usr/bin/env python3
"""maps/*.txt 맵 파일 검사기 (표준 라이브러리만 사용).

사용법: python3 tools/check_maps.py [맵 파일 ...]
인자가 없으면 프로젝트의 maps/*.txt 전부를 검사한다. 하나라도 실패하면 종료 코드 1.
"""
import glob
import os
import sys
from collections import deque

FLOORS = {"grass", "stone", "tile", "sand", "asphalt", "wood"}
WALLS = {"palace", "building", "station", "rock", "hotel"}
REQUIRED_HEADERS = ("name", "desc", "floor", "wall")

WALKABLE = set(".=:%P")
BLOCKING = set("#wTSBLf")
ALLOWED = WALKABLE | BLOCKING
BORDER_OK = set("#w")

MIN_W, MAX_W = 60, 90
MIN_H, MAX_H = 36, 56
MIN_WALK_RATIO = 0.45


def parse(path):
    headers = {}
    grid = []
    errors = []
    with open(path, encoding="utf-8") as f:
        lines = f.read().splitlines()
    in_grid = False
    for n, raw in enumerate(lines, 1):
        line = raw.rstrip("\r")
        if not in_grid and line.startswith("@"):
            key, _, value = line[1:].partition(" ")
            if key in headers:
                errors.append(f"헤더 @{key} 중복 (줄 {n})")
            headers[key] = value.strip()
            continue
        if not in_grid and line.strip() == "":
            continue
        in_grid = True
        if line == "" and all(l == "" for l in lines[n - 1:]):
            break  # 파일 끝의 빈 줄은 허용
        grid.append(line)
    return headers, grid, errors


def check_map(path):
    headers, grid, errors = parse(path)
    warnings = []

    # 헤더
    for key in REQUIRED_HEADERS:
        if key not in headers or headers[key] == "":
            errors.append(f"헤더 @{key} 없음")
    unknown = set(headers) - set(REQUIRED_HEADERS)
    if unknown:
        errors.append(f"알 수 없는 헤더: {', '.join('@' + k for k in sorted(unknown))}")
    if "floor" in headers and headers["floor"] not in FLOORS:
        errors.append(f"@floor 값 '{headers['floor']}' 은 {sorted(FLOORS)} 중 하나여야 함")
    if "wall" in headers and headers["wall"] not in WALLS:
        errors.append(f"@wall 값 '{headers['wall']}' 은 {sorted(WALLS)} 중 하나여야 함")

    if not grid:
        errors.append("그리드 없음")
        return headers, grid, errors, warnings, None

    # 직사각형, 크기
    h = len(grid)
    w = len(grid[0])
    for y, row in enumerate(grid):
        if len(row) != w:
            errors.append(f"줄 길이 불일치: {y}행 길이 {len(row)} (기대 {w})")
    if errors and any("줄 길이" in e for e in errors):
        return headers, grid, errors, warnings, None
    if not (MIN_W <= w <= MAX_W):
        errors.append(f"너비 {w} 이 {MIN_W}~{MAX_W} 범위 밖")
    if not (MIN_H <= h <= MAX_H):
        errors.append(f"높이 {h} 이 {MIN_H}~{MAX_H} 범위 밖")

    # 문자
    bad = {}
    for y, row in enumerate(grid):
        for x, c in enumerate(row):
            if c not in ALLOWED:
                bad.setdefault(c, (x, y))
    for c, (x, y) in bad.items():
        errors.append(f"허용되지 않는 문자 {c!r} (예: x={x}, y={y})")

    # P
    ps = [(x, y) for y, row in enumerate(grid) for x, c in enumerate(row) if c == "P"]
    if len(ps) != 1:
        errors.append(f"P(술래 시작점)는 정확히 1개여야 함, 현재 {len(ps)}개")

    # 테두리
    border_bad = []
    for x in range(w):
        for y in (0, h - 1):
            if grid[y][x] not in BORDER_OK:
                border_bad.append((x, y))
    for y in range(h):
        for x in (0, w - 1):
            if grid[y][x] not in BORDER_OK:
                border_bad.append((x, y))
    if border_bad:
        errors.append(f"테두리가 막혀 있지 않음: {len(border_bad)}칸 (예: {border_bad[:3]})")

    def walk(x, y):
        return 0 <= x < w and 0 <= y < h and grid[y][x] in WALKABLE

    walk_cells = [(x, y) for y in range(h) for x in range(w) if grid[y][x] in WALKABLE]

    # 연결성 (4방향)
    regions = 0
    sizes = []
    seen = set()
    for start in walk_cells:
        if start in seen:
            continue
        regions += 1
        q = deque([start])
        seen.add(start)
        size = 0
        while q:
            x, y = q.popleft()
            size += 1
            for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                nx, ny = x + dx, y + dy
                if walk(nx, ny) and (nx, ny) not in seen:
                    seen.add((nx, ny))
                    q.append((nx, ny))
        sizes.append((size, start))
    if regions != 1:
        sizes.sort(reverse=True)
        small = ", ".join(f"{s}칸@{p}" for s, p in sizes[1:6])
        errors.append(f"걸을 수 있는 영역이 {regions}개로 나뉨 (본체 외: {small})")

    # 1칸 통로: 모든 걸을 수 있는 칸은 2x2 걸을 수 있는 블록에 속해야 함
    narrow = []
    for x, y in walk_cells:
        ok = False
        for ox in (-1, 0):
            for oy in (-1, 0):
                if all(walk(x + ox + dx, y + oy + dy) for dx in (0, 1) for dy in (0, 1)):
                    ok = True
                    break
            if ok:
                break
        if not ok:
            narrow.append((x, y))
    if narrow:
        errors.append(f"1칸 폭 통로/구석 {len(narrow)}칸 (예: {narrow[:6]})")

    # 대각선 끼임: 2x2 안에서 대각선 두 칸이 막히고 나머지 두 칸이 열린 경우
    pinches = []
    for y in range(h - 1):
        for x in range(w - 1):
            a, b = walk(x, y), walk(x + 1, y)
            c, d = walk(x, y + 1), walk(x + 1, y + 1)
            if (a and d and not b and not c) or (b and c and not a and not d):
                pinches.append((x, y))
    if pinches:
        errors.append(f"대각선 끼임 {len(pinches)}곳 (예: {pinches[:6]})")

    ratio = len(walk_cells) / float(w * h)
    if ratio < MIN_WALK_RATIO:
        errors.append(f"걸을 수 있는 비율 {ratio:.1%} < {MIN_WALK_RATIO:.0%}")

    count = lambda ch: sum(row.count(ch) for row in grid)
    stats = {
        "w": w, "h": h, "ratio": ratio,
        "bush": count("%"), "lamp": count("L"), "tree": count("T"),
        "stall": count("S"), "bench": count("B"), "water": count("w"),
    }
    return headers, grid, errors, warnings, stats


def main(argv):
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    paths = argv[1:] or sorted(glob.glob(os.path.join(root, "maps", "*.txt")))
    if not paths:
        print("검사할 맵이 없습니다 (maps/*.txt)")
        return 1
    failed = 0
    for path in paths:
        headers, grid, errors, warnings, stats = check_map(path)
        name = headers.get("name", "?")
        status = "통과" if not errors else "실패"
        print(f"[{status}] {os.path.basename(path)} ({name})")
        if stats:
            print(
                f"    크기 {stats['w']}x{stats['h']} | 걸을 수 있는 칸 {stats['ratio']:.1%} | "
                f"수풀 {stats['bush']} | 가로등 {stats['lamp']} | 나무 {stats['tree']} | "
                f"노점 {stats['stall']} | 벤치 {stats['bench']} | 물 {stats['water']}"
            )
        for e in errors:
            print(f"    - {e}")
        for wmsg in warnings:
            print(f"    ! {wmsg}")
        if errors:
            failed += 1
    print(f"\n{len(paths) - failed}/{len(paths)} 맵 통과")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
