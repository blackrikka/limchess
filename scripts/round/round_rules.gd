class_name RoundRules extends RefCounted
## 라운드 규칙 순수 함수 (FORMAT_REDESIGN §1.4). 화면·GameState에 의존하지 않는다.
## 단, 별·코스트 보조 조회만 DataRegistry를 쓴다(survivor에 "cost"가 있으면 조회하지 않음).

## 인덱스 = 층(1..3). VS 패배 기본 피해.
const STAGE_BASE_VS := [0, 2, 5, 8]
## 인덱스 = 층. 보스 패배 기본 피해.
const BOSS_BASE := [0, 8, 12, 15]
## 1층 크립 패배 피해 상한(1-2..1-4).
const CREEP_CAP_STAGE1 := 4
## 이 코스트 이상이면 생존 값 +1.
const COST_BONUS_FROM := 4
const PASSIVE_XP := 2
## FLEX에서 크립 레인을 골랐을 때 승리 보상 엔케(패배는 절반).
const FLEX_CREEP_GOLD := 2


## 패배 측이 받는 피해. survivors: [{"unit_id": String, "star": int, "cost"?: int}] (이긴 쪽의 생존 유닛).
static func loss_damage(info: RoundInfo, survivors: Array) -> int:
	var n := survivors.size()
	var stage := clampi(info.stage, 1, 3)
	var t := info.effective_type()
	if t == RoundTypes.RoundType.VS:
		var total: int = STAGE_BASE_VS[stage]
		for s in survivors:
			total += _survivor_value(s)
		return total
	if t == RoundTypes.RoundType.CREEP or t == RoundTypes.RoundType.ELITE:
		var d := 1 + stage + n
		if t == RoundTypes.RoundType.CREEP and info.stage == 1:
			d = mini(d, CREEP_CAP_STAGE1)
		return d
	if t == RoundTypes.RoundType.BOSS:
		return int(BOSS_BASE[stage]) + n
	return 0


## 패시브 XP: 1-1 제외 매 라운드 2.
static func passive_xp(info: RoundInfo) -> int:
	return 0 if info.global_index == 0 else PASSIVE_XP


## 연승/연패는 VS 라운드에서만 기록한다.
static func affects_streak(info: RoundInfo) -> bool:
	return info.effective_type() == RoundTypes.RoundType.VS


## 무료 리롤 +1: 선택 라운드(OPENING/CAROUSEL)와 FLEX 라운드 종료 시.
static func grants_free_reroll(info: RoundInfo) -> bool:
	return info.type == RoundTypes.RoundType.OPENING or info.type == RoundTypes.RoundType.CAROUSEL \
		or info.type == RoundTypes.RoundType.FLEX


## 승리/패배 시 엔케팔린 보상. 크립·보스 패배는 절반(내림), VS 패배 0.
static func reward_gold(info: RoundInfo, won: bool) -> int:
	if info.type == RoundTypes.RoundType.FLEX:
		if info.effective_type() == RoundTypes.RoundType.CREEP:
			return FLEX_CREEP_GOLD if won else FLEX_CREEP_GOLD / 2
		return 0
	if won:
		return info.reward_gold
	var t := info.effective_type()
	if t == RoundTypes.RoundType.CREEP or t == RoundTypes.RoundType.BOSS:
		return info.reward_gold / 2
	return 0


static func _survivor_value(s: Dictionary) -> int:
	var star := int(s.get("star", 1))
	var cost: int = int(s["cost"]) if s.has("cost") else _cost_of(String(s.get("unit_id", "")))
	return star + (1 if cost >= COST_BONUS_FROM else 0)


static func _cost_of(uid: String) -> int:
	if uid == "":
		return 1
	var ud = DataRegistry.get_unit(uid)
	return int(ud.cost) if ud != null else 1
