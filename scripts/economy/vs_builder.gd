class_name VsBuilder extends RefCounted
## VS 유령 보드 편성 (FORMAT_REDESIGN §1.6, §3.2). static.
## 라이벌 board(자기 진영 col 0..3, index = row*4+col)를 좌우 반전해 적 진영 x = 7 − col (x 4..7)에 놓는다.
## 배치 수는 min(라이벌 level, MAX_UNITS)를 넘지 않는다(초과분은 파워가 낮은 것부터 제외, 원래 순서 유지).
## 반환 형식은 BattleBoard.start(enemy_setup)와 동일: [{"unit_id", "star", "gifts": [], "cell": Vector2i}, ...]

const ENEMY_X_MIN := 4
const ENEMY_X_MAX := 7


static func build(rival: RivalState) -> Array:
	var entries: Array = []   # {"index", "col", "row", "power", "entry"}
	for i in range(rival.board.size()):
		var inst = rival.board[i]
		if not (inst is Dictionary):
			continue
		var uid := String(inst.get("unit_id", ""))
		var star := int(inst.get("star", 1))
		var d: UnitData = DataRegistry.get_unit(uid)
		var cost := d.cost if d != null else 1
		var g: Array[String] = []
		for x in Array(inst.get("gifts", [])):
			g.append(String(x))
		var col: int = i % RivalState.BOARD_COLS
		var row: int = i / RivalState.BOARD_COLS
		entries.append({"index": i, "col": col, "row": row, "power": cost * star,
			"entry": {"unit_id": uid, "star": star, "gifts": g, "cell": mirror_cell(Vector2i(col, row))}})
	var cap: int = mini(rival.level, RivalAI.MAX_UNITS)
	if entries.size() > cap:
		# 강한 순(파워 내림, 동률은 index 오름차순)으로 cap개 남기고 다시 index 순으로 정렬
		entries.sort_custom(func(a, b):
			if int(a["power"]) != int(b["power"]):
				return int(a["power"]) > int(b["power"])
			return int(a["index"]) < int(b["index"]))
		entries = entries.slice(0, cap)
		entries.sort_custom(func(a, b): return int(a["index"]) < int(b["index"]))
	var out: Array = []
	for e in entries:
		out.append(e["entry"])
	return out


## 자기 진영 셀 (col,row) → 적 진영 셀 (7−col, row). 좌우 대칭.
static func mirror_cell(c: Vector2i) -> Vector2i:
	return Vector2i(ENEMY_X_MAX - c.x, c.y)


## 모든 셀이 적 진영(x 4..7)에 있고 중복이 없는지 검사용 헬퍼.
static func cells_valid(setup: Array) -> bool:
	var seen: Dictionary = {}
	for e in setup:
		var c: Vector2i = e["cell"]
		if c.x < ENEMY_X_MIN or c.x > ENEMY_X_MAX or c.y < 0 or c.y > 3:
			return false
		if seen.has(c):
			return false
		seen[c] = true
	return true


## 공통 modifiers (KEYWORD Q3): 1층 적 팀 키워드 단계 상한 1.
static func modifiers(stage: int) -> Dictionary:
	return CreepBuilder.modifiers(stage)
