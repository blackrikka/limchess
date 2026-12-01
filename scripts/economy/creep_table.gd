class_name CreepTable extends RefCounted
## 크립/보스 편성 + 전리품 표 (FORMAT_REDESIGN §1.2). 편성·보상의 단일 출처. 데이터만 가진다.
## members: [[unit_id, star], ...] — 적 배치 순서는 CreepBuilder가 시드로 정한다(보스는 항상 중앙 전방 (6,1)).
## loot 항목: {"type":"encephalin","amount"} | {"type":"gift","tier","choices"} | {"type":"unit","cost"} | {"type":"mirror_shards","amount"}
## 패배 시에는 encephalin만 절반(내림)으로 지급한다(CreepBuilder.rewards).

const TIMELINE: Dictionary = {
	"creep_1_2": {"stage": 1, "label": "1-2", "kind": "creep", "final": false,
		"members": [["monster_hound", 1], ["monster_hound", 1]],
		"loot": [{"type": "encephalin", "amount": 3}]},
	"creep_1_3": {"stage": 1, "label": "1-3", "kind": "creep", "final": false,
		"members": [["monster_hound", 1], ["monster_hound", 1], ["monster_thug", 1]],
		"loot": [{"type": "unit", "cost": 1}, {"type": "encephalin", "amount": 2}]},
	"creep_1_4": {"stage": 1, "label": "1-4", "kind": "creep", "final": false,
		"members": [["monster_thug", 1], ["monster_thug", 1], ["monster_g_chief_gregor", 1]],
		"loot": [{"type": "gift", "tier": 1, "choices": 3}, {"type": "encephalin", "amount": 3}]},
	# 1층 보스 (1-9): 크로머 1체 + 호위 2
	"boss_f1": {"stage": 1, "label": "1-9", "kind": "boss", "final": false,
		"members": [["boss_nchromer", 1], ["monster_thug", 1], ["monster_firefist_survivor_gregor", 1]],
		"loot": [{"type": "gift", "tier": 2, "choices": 3}, {"type": "mirror_shards", "amount": 2},
			{"type": "encephalin", "amount": 6}]},
	# 2층 보스 (2-8): 피쿼드 데이터 전 대체 = 크로머 2성 + 호위 3
	"boss_f2": {"stage": 2, "label": "2-8", "kind": "boss", "final": false,
		"members": [["boss_nchromer", 2], ["monster_twin_hook_pirate_vice_gregor", 1],
			["monster_firefist_survivor_gregor", 1], ["monster_lce_ego_aedd_gregor", 1]],
		"loot": [{"type": "gift", "tier": 3, "choices": 3}, {"type": "unit", "cost": 4},
			{"type": "mirror_shards", "amount": 2}, {"type": "encephalin", "amount": 8}]},
	# 3층 최종 보스 (3-8): 크로머 3성 + 호위 4. 승리 = 클리어(RoundDirector가 판정).
	"boss_f3": {"stage": 3, "label": "3-8", "kind": "boss", "final": true,
		"members": [["boss_nchromer", 3], ["monster_lce_ego_aedd_gregor", 1], ["monster_heuksu_sa_gregor", 1],
			["monster_night_awl_capitano_gregor", 1], ["monster_lobotomy_lamp_ego_gregor", 1]],
		"loot": [{"type": "encephalin", "amount": 10}]},
}

## 기프트 티어 목록. T3는 현재 데이터에 없어 T2로 대체한다(gift_pool 폴백).
const GIFT_TIER_FALLBACK: Dictionary = {3: 2}


## 타임라인 편성 1개(복사본). 없으면 {}.
static func spec(encounter_id: String) -> Dictionary:
	if not TIMELINE.has(encounter_id):
		return {}
	return (TIMELINE[encounter_id] as Dictionary).duplicate(true)


static func timeline_ids() -> Array[String]:
	var out: Array[String] = []
	for k in TIMELINE.keys():
		out.append(String(k))
	return out


## 일반 크립(FLEX 크립 레인) 인원 범위: stage 1 → 2~3, 2 → 3~4, 3 → 4~5.
static func creep_count_base(stage: int) -> int:
	return 1 + clampi(stage, 1, 3)


## 위험 조우(엘리트) 기본 인원(엘리트 1체 포함): 1층 2, 2·3층 3.
static func elite_count(stage: int) -> int:
	return 2 if stage <= 1 else 3


## 일반 전리품(FLEX 크립): 엔케팔린 2+stage, 기프트 3택1(티어 = min(stage, 2)).
static func generic_creep_loot(stage: int) -> Array:
	return [{"type": "encephalin", "amount": 2 + stage},
		{"type": "gift", "tier": clampi(stage, 1, 2), "choices": 3}]


## 위험 조우 전리품: 엔케 4, 거울 조각 1, 기프트 3택1(1층 T1, 이후 T2). 엘리트는 거울 조각 +1(FORMAT §1.4).
static func elite_loot(stage: int) -> Array:
	return [{"type": "encephalin", "amount": 4}, {"type": "mirror_shards", "amount": 1},
		{"type": "gift", "tier": clampi(stage, 1, 2), "choices": 3}]


## 보스 호위 수: 1층 2, 2층 3, 3층 4(문서 기준).
static func escort_count(stage: int) -> int:
	return clampi(stage + 1, 2, 4)


## 티어별 기프트 id 목록(DataRegistry). 없는 티어는 GIFT_TIER_FALLBACK, 그래도 없으면 가장 가까운 낮은 티어.
static func gift_pool(tier: int) -> Array[String]:
	var t := tier
	if GIFT_TIER_FALLBACK.has(t):
		t = int(GIFT_TIER_FALLBACK[t])
	var out: Array[String] = []
	for g in DataRegistry.all_gifts():
		if g.tier == t:
			out.append(g.gift_id)
	while out.is_empty() and t > 1:
		t -= 1
		for g in DataRegistry.all_gifts():
			if g.tier == t:
				out.append(g.gift_id)
	return out


## 코스트별 로스터 유닛 id(상점 대상 15종 중). 카드 보상에 쓴다.
static func unit_pool_of_cost(cost: int) -> Array[String]:
	var out: Array[String] = []
	for u in DataRegistry.units_of_cost(cost):
		out.append(u.unit_id)
	return out
