class_name MapGenerator
extends RefCounted
## 8열 x 3줄 던전 맵 생성기 (계약 5절).
## 반환: {"cols", "rows", "nodes": Array[Array[Dictionary]], "edges": Dictionary("c,r" -> Array[Vector2i])}

const COLS: int = 8
const ROWS: int = 3
const EVENT_IDS = ["event_altar", "event_broken_mirror", "event_sword_grave"]


static func generate(map_seed: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = map_seed
	var nodes: Array = []
	for c in range(COLS):
		var col: Array = []
		for r in range(ROWS):
			col.append({"type": Enums.NodeType.BATTLE, "visited": false, "event_id": ""})
		nodes.append(col)
	_assign_types(nodes, rng)
	var edges: Dictionary = _build_edges(rng)
	return {"cols": COLS, "rows": ROWS, "nodes": nodes, "edges": edges}


static func _assign_types(nodes: Array, rng: RandomNumberGenerator) -> void:
	# 1~2열(index 0,1): 전투 위주, 무작위 한 칸은 사건
	var early_slots: Array[Vector2i] = []
	for c in range(2):
		for r in range(ROWS):
			early_slots.append(Vector2i(c, r))
	var event_slot: Vector2i = early_slots[rng.randi() % early_slots.size()]
	for slot in early_slots:
		var t: int = Enums.NodeType.EVENT if slot == event_slot else Enums.NodeType.BATTLE
		_set_node(nodes, slot.x, slot.y, t, rng)

	# 3~6열(index 2..5): 전투/위험 조우/사건/정비소 혼합
	for c in range(2, 6):
		for r in range(ROWS):
			_set_node(nodes, c, r, _mid_type(rng), rng)

	# 7열(index 6): 모든 줄 같은 타입 (정비소 또는 사건)
	var t6: int = Enums.NodeType.REST if rng.randf() < 0.5 else Enums.NodeType.EVENT
	for r in range(ROWS):
		_set_node(nodes, 6, r, t6, rng)

	# 8열(index 7): 전 줄 보스
	for r in range(ROWS):
		_set_node(nodes, 7, r, Enums.NodeType.BOSS, rng)


static func _mid_type(rng: RandomNumberGenerator) -> int:
	var roll: float = rng.randf()
	if roll < 0.40:
		return Enums.NodeType.BATTLE
	if roll < 0.65:
		return Enums.NodeType.ELITE
	if roll < 0.85:
		return Enums.NodeType.EVENT
	return Enums.NodeType.REST


static func _set_node(nodes: Array, c: int, r: int, t: int, rng: RandomNumberGenerator) -> void:
	var n: Dictionary = nodes[c][r]
	n["type"] = t
	if t == Enums.NodeType.EVENT:
		n["event_id"] = EVENT_IDS[rng.randi() % EVENT_IDS.size()]
	else:
		n["event_id"] = ""


static func _build_edges(rng: RandomNumberGenerator) -> Dictionary:
	var edges: Dictionary = {}
	for c in range(COLS - 1):
		for r in range(ROWS):
			var targets: Array[Vector2i] = []
			for dr in range(-1, 2):
				var nr: int = r + dr
				if nr < 0 or nr >= ROWS:
					continue
				if rng.randf() < 0.6:
					targets.append(Vector2i(c + 1, nr))
			if targets.is_empty():
				var forced_row: int = _adjacent_row(r, rng)
				targets.append(Vector2i(c + 1, forced_row))
			edges["%d,%d" % [c, r]] = targets
		# 다음 열의 모든 노드가 최소 1개의 진입 간선을 갖도록 보정
		for nr in range(ROWS):
			var has_in: bool = false
			for r in range(ROWS):
				var arr: Array = edges["%d,%d" % [c, r]]
				if arr.has(Vector2i(c + 1, nr)):
					has_in = true
					break
			if not has_in:
				var src: int = _adjacent_row(nr, rng)
				var src_arr: Array = edges["%d,%d" % [c, src]]
				src_arr.append(Vector2i(c + 1, nr))
	return edges


static func _adjacent_row(r: int, rng: RandomNumberGenerator) -> int:
	var cands: Array[int] = []
	for rr in range(ROWS):
		if absi(rr - r) <= 1:
			cands.append(rr)
	return cands[rng.randi() % cands.size()]
