class_name RouteGenerator extends RefCounted
## FLEX 루트 생성 / 레인 선택 / 거울 굴절(치환·점프) (FORMAT_REDESIGN §1.7). 순수 static, seed로 결정적.
##
## 루트 구조 (전 런 1개, RoundDirector.route에 보관):
##   {"seed": int, "floor": int, "lane": int, "cursor": int, "shards": int, "jump_ready": bool,
##    "slots": [{"round_label": "1-6", "floor": 1, "lanes": [{"type": int, "event_id": String}x3], "replaced": bool}, ...]}
## cursor = 아직 해소되지 않은 다음 FLEX 칸 인덱스(slots 기준). 레인 이동은 |Δ| <= 1, jump_ready면 |Δ| <= 2.

const START_LANE := 1
const LANE_COUNT := 3
const EVENT_IDS := ["event_altar", "event_broken_mirror", "event_sword_grave"]
## 층 시작 시 거울 조각 지급량.
const SHARDS_PER_FLOOR := 2
const REPLACE_COST := 1
const JUMP_COST := 1
## 치환으로 덮어쓸 수 있는 타입(문서 §1.7).
const REPLACEABLE_TYPES := [
	RoundTypes.RoundType.ELITE, RoundTypes.RoundType.EVENT,
	RoundTypes.RoundType.REST, RoundTypes.RoundType.CREEP,
]
## FLEX 칸 라벨(일정 순서). 각 칸 레인 타입 집합은 문서 §1.2 표.
const FLEX_ORDER := ["1-6", "2-3", "2-7", "3-3", "3-7"]
const FLEX_LANE_SETS := {
	"1-6": [RoundTypes.RoundType.ELITE, RoundTypes.RoundType.EVENT, RoundTypes.RoundType.REST],
	"2-3": [RoundTypes.RoundType.ELITE, RoundTypes.RoundType.EVENT, RoundTypes.RoundType.CREEP],
	"2-7": [RoundTypes.RoundType.EVENT, RoundTypes.RoundType.REST, RoundTypes.RoundType.ELITE],
	"3-3": [RoundTypes.RoundType.ELITE, RoundTypes.RoundType.EVENT, RoundTypes.RoundType.REST],
	"3-7": [RoundTypes.RoundType.REST, RoundTypes.RoundType.EVENT, RoundTypes.RoundType.ELITE],
}


## 런 전체 루트 생성. 레인 순서와 사건 id는 seed로 섞는다.
static func generate(run_seed: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = run_seed
	var slots: Array = []
	for label in FLEX_ORDER:
		var types: Array = (FLEX_LANE_SETS[label] as Array).duplicate()
		_shuffle(types, rng)
		var lanes: Array = []
		for t in types:
			var ev := ""
			if int(t) == RoundTypes.RoundType.EVENT:
				ev = EVENT_IDS[rng.randi() % EVENT_IDS.size()]
			lanes.append({"type": int(t), "event_id": ev})
		slots.append({"round_label": label, "floor": int(label.substr(0, 1)), "lanes": lanes, "replaced": false})
	return {"seed": run_seed, "floor": 1, "lane": START_LANE, "cursor": 0,
		"shards": 0, "jump_ready": false, "slots": slots}


## 층 시작: 거울 조각 지급 + 현재 층 갱신.
static func on_floor_start(route: Dictionary, floor_no: int) -> void:
	route["floor"] = floor_no
	route["shards"] = int(route.get("shards", 0)) + SHARDS_PER_FLOOR


## 지금 선택 가능한 레인 목록: [{"lane", "type", "event_id"}]. 현재 칸이 없으면 빈 배열.
static func options(route: Dictionary) -> Array:
	var out: Array = []
	var slots: Array = route.get("slots", [])
	var cur := int(route.get("cursor", 0))
	if cur < 0 or cur >= slots.size():
		return out
	var lane_now := int(route.get("lane", START_LANE))
	var reach := 2 if bool(route.get("jump_ready", false)) else 1
	var lanes: Array = slots[cur]["lanes"]
	for i in range(lanes.size()):
		if absi(i - lane_now) <= reach:
			out.append({"lane": i, "type": int(lanes[i]["type"]), "event_id": String(lanes[i]["event_id"])})
	return out


## 레인 선택. 성공하면 {"type","event_id","slot_index","round_label","delta"}, 실패하면 {}.
## 성공 시 lane 갱신, cursor 전진, |Δ|=2였으면 jump_ready 소비.
static func choose_lane(route: Dictionary, lane: int) -> Dictionary:
	for o in options(route):
		if int(o["lane"]) != lane:
			continue
		var cur := int(route["cursor"])
		var delta := absi(lane - int(route["lane"]))
		if delta == 2:
			route["jump_ready"] = false
		var slot: Dictionary = route["slots"][cur]
		route["lane"] = lane
		route["cursor"] = cur + 1
		return {"type": int(o["type"]), "event_id": String(o["event_id"]), "slot_index": cur,
			"round_label": String(slot["round_label"]), "delta": delta}
	return {}


## 거울 굴절 치환: 아직 해소되지 않은 칸(index >= cursor) 하나의 모든 레인을 new_type으로 덮는다. 조각 1 소비.
static func replace_slot(route: Dictionary, slot_index: int, new_type: int) -> bool:
	var slots: Array = route.get("slots", [])
	var cur := int(route.get("cursor", 0))
	if slot_index < cur or slot_index >= slots.size():
		return false
	if not REPLACEABLE_TYPES.has(new_type):
		return false
	if int(route.get("shards", 0)) < REPLACE_COST:
		return false
	var lanes: Array = slots[slot_index]["lanes"]
	for i in range(lanes.size()):
		lanes[i]["type"] = new_type
		if new_type == RoundTypes.RoundType.EVENT and String(lanes[i]["event_id"]) == "":
			lanes[i]["event_id"] = EVENT_IDS[(int(route["seed"]) + slot_index + i) % EVENT_IDS.size()]
		elif new_type != RoundTypes.RoundType.EVENT:
			lanes[i]["event_id"] = ""
	slots[slot_index]["replaced"] = true
	route["shards"] = int(route["shards"]) - REPLACE_COST
	return true


## 레인 점프: 다음 FLEX에서 |Δ|=2 레인도 고를 수 있게 한다. 조각 1 소비. 이미 준비돼 있으면 false.
static func buy_jump(route: Dictionary) -> bool:
	if bool(route.get("jump_ready", false)) or int(route.get("shards", 0)) < JUMP_COST:
		return false
	route["shards"] = int(route["shards"]) - JUMP_COST
	route["jump_ready"] = true
	return true


## JSON 왕복 후 타입 정규화(숫자 → int, 불리언). 새 Dictionary를 반환한다.
static func normalize(route: Dictionary) -> Dictionary:
	if route.is_empty():
		return {}
	var slots_out: Array = []
	for s in route.get("slots", []):
		var lanes_out: Array = []
		for ln in s["lanes"]:
			lanes_out.append({"type": int(ln["type"]), "event_id": String(ln["event_id"])})
		slots_out.append({"round_label": String(s["round_label"]), "floor": int(s["floor"]),
			"lanes": lanes_out, "replaced": bool(s["replaced"])})
	return {"seed": int(route.get("seed", 0)), "floor": int(route.get("floor", 1)),
		"lane": int(route.get("lane", START_LANE)), "cursor": int(route.get("cursor", 0)),
		"shards": int(route.get("shards", 0)), "jump_ready": bool(route.get("jump_ready", false)),
		"slots": slots_out}


static func _shuffle(arr: Array, rng: RandomNumberGenerator) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp
