class_name BoardLayout
extends RefCounted
## FR-C: 3D 아레나 좌표 규칙(순수 static, 헤드리스 테스트 대상, docs/FORMAT_REDESIGN.md §2.6 · §3.2).
## 논리 격자는 BattleBoard/BoardGrid 8x4(x 0..3 아군, 4..7 적, y 0 = 먼 줄 .. 3 = 가까운 줄).
## 월드: 칸 1 m, 보드 중심 = 원점, 칸 (x,y) 중심 = (x-3.5, 0, y-1.5). 벤치 9칸은 보드 앞쪽 z = +3.
## 판매 영역은 벤치 오른쪽 바닥의 직사각형(월드 좌표)이다.

const COLS := 8
const ROWS := 4
const ALLY_COLS := 4
const CELL_M := 1.0
const BENCH_SIZE := 9
const BENCH_Z := 3.0
const BENCH_SPACING := 0.95
const BENCH_HALF_DEPTH := 0.5
## 판매 영역(월드 바닥 사각형). 벤치 오른쪽 끝(x ≈ 3.8)보다 바깥쪽.
const SELL_MIN := Vector3(4.7, 0.0, 2.2)
const SELL_MAX := Vector3(6.7, 0.0, 3.6)
## BattleBoard 픽셀 기준(BoardGrid.CELL_W/H). sim_px_to_world 변환에만 쓴다.
const SIM_CELL_W := 120.0
const SIM_CELL_H := 110.0
## 보드 board 인덱스(GameState.board) = row * 4 + col. 아군 16칸만 해당.
const BOARD_SLOTS := 16


## 칸 중심(바닥). c.x 0..7, c.y 0..3 (범위 밖도 산술적으로 계산한다).
static func cell_to_world(c: Vector2i) -> Vector3:
	return Vector3((c.x - (COLS - 1) * 0.5) * CELL_M, 0.0, (c.y - (ROWS - 1) * 0.5) * CELL_M)


## 바닥 점 → 칸. 보드 밖이면 (-1, -1).
static func world_to_cell(p: Vector3) -> Vector2i:
	var fx := p.x / CELL_M + COLS * 0.5
	var fz := p.z / CELL_M + ROWS * 0.5
	var cx := floori(fx)
	var cy := floori(fz)
	if cx < 0 or cx >= COLS or cy < 0 or cy >= ROWS:
		return Vector2i(-1, -1)
	return Vector2i(cx, cy)


## 벤치 i(0..8) 바닥 중심.
static func bench_to_world(i: int) -> Vector3:
	return Vector3((i - (BENCH_SIZE - 1) * 0.5) * BENCH_SPACING, 0.0, BENCH_Z)


## 바닥 점이 속한 벤치 칸 인덱스. 없으면 -1.
static func bench_index_at(p: Vector3) -> int:
	if absf(p.z - BENCH_Z) > BENCH_HALF_DEPTH:
		return -1
	var i := roundi(p.x / BENCH_SPACING + (BENCH_SIZE - 1) * 0.5)
	if i < 0 or i >= BENCH_SIZE:
		return -1
	if absf(p.x - bench_to_world(i).x) > BENCH_SPACING * 0.5:
		return -1
	return i


## GameState.board 인덱스(row*4+col) → 아군 칸 (col, row). 범위 밖이면 (-1, -1).
static func board_index_to_cell(idx: int) -> Vector2i:
	if idx < 0 or idx >= BOARD_SLOTS:
		return Vector2i(-1, -1)
	return Vector2i(idx % ALLY_COLS, idx / ALLY_COLS)


## 아군 칸 → GameState.board 인덱스. 아군 진영(x 0..3) 밖이면 -1.
static func cell_to_board_index(c: Vector2i) -> int:
	if c.x < 0 or c.x >= ALLY_COLS or c.y < 0 or c.y >= ROWS:
		return -1
	return c.y * ALLY_COLS + c.x


## 좌우 대칭 칸(아군 ↔ 적 미러). (7 - x, y).
static func mirror_cell(c: Vector2i) -> Vector2i:
	return Vector2i(COLS - 1 - c.x, c.y)


## BattleBoard 픽셀 좌표(유닛 position 등) → 월드 바닥 점. 칸 중심 px 는 (x*120+60, y*110+55) 이므로 칸 중심과 일치한다.
static func sim_px_to_world(px: Vector2) -> Vector3:
	return Vector3(px.x / SIM_CELL_W - COLS * 0.5, 0.0, px.y / SIM_CELL_H - ROWS * 0.5)


## 판매 영역 안이면 true(바닥 점 기준).
static func sell_contains(p: Vector3) -> bool:
	return p.x >= SELL_MIN.x and p.x <= SELL_MAX.x and p.z >= SELL_MIN.z and p.z <= SELL_MAX.z


static func sell_center() -> Vector3:
	return (SELL_MIN + SELL_MAX) * 0.5


## 바닥 점 → 슬롯 Dictionary {"zone","index","cell"}. zone: "board"(아군 칸) | "enemy" | "bench" | "sell" | "" (밖).
## board: index = 보드 인덱스, cell = 칸. enemy: index = row*4 + (col-4), cell = 칸. bench: index = 벤치 칸, cell = (i, -1).
static func ground_to_slot(p: Vector3) -> Dictionary:
	var bi := bench_index_at(p)
	if bi >= 0:
		return {"zone": "bench", "index": bi, "cell": Vector2i(bi, -1)}
	if sell_contains(p):
		return {"zone": "sell", "index": 0, "cell": Vector2i(-1, -1)}
	var c := world_to_cell(p)
	if c.x < 0:
		return {"zone": "", "index": -1, "cell": Vector2i(-1, -1)}
	if c.x < ALLY_COLS:
		return {"zone": "board", "index": cell_to_board_index(c), "cell": c}
	return {"zone": "enemy", "index": c.y * ALLY_COLS + (c.x - ALLY_COLS), "cell": c}


## 슬롯 → 바닥 중심 점. zone/index가 잘못되면 Vector3.INF 에 준하는 (NAN 대신 큰 값) 을 주지 않고 원점 대신 null 대신 ZERO를 주면 헷갈리므로 is_valid_slot으로 먼저 확인한다.
static func slot_to_ground(zone: String, index: int) -> Vector3:
	match zone:
		"board":
			return cell_to_world(board_index_to_cell(index))
		"enemy":
			return cell_to_world(Vector2i(ALLY_COLS + index % ALLY_COLS, index / ALLY_COLS))
		"bench":
			return bench_to_world(index)
		"sell":
			return sell_center()
	return Vector3.ZERO


static func is_valid_slot(zone: String, index: int) -> bool:
	match zone:
		"board":
			return index >= 0 and index < BOARD_SLOTS
		"enemy":
			return index >= 0 and index < BOARD_SLOTS
		"bench":
			return index >= 0 and index < BENCH_SIZE
		"sell":
			return true
	return false


## 화면 점 → 바닥 점(y=0 평면과의 교점). 시선이 평면과 평행이면 null.
static func screen_to_ground(cam: Camera3D, screen: Vector2) -> Variant:
	var o := cam.project_ray_origin(screen)
	var n := cam.project_ray_normal(screen)
	return Plane(Vector3.UP, 0.0).intersects_ray(o, n)
