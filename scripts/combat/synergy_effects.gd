class_name SynergyEffects
extends RefCounted
## 전투 개시 시너지 효과. 팀별로 고유 unit_id를 세어 티어(2/4/6)를 정하고 유닛 필드에 반영한다.
## 카운트는 유닛 데이터(keyword_tags / theme_tag)에서 직접 계산한다.
## (synergies 인자는 호환을 위해 받지만 현재 사용하지 않는다.)


## 팀별 키워드 시너지 보너스(파열/진동/침잠). 키: "rupture" / "tremor" / "sink". 전투 시작마다 초기화.
static var kw_bonus: Array = [{}, {}]

const RUPTURE_BONUS := [0, 3, 6, 10]
const TREMOR_BONUS := [0, 1, 2, 3]
const SINK_BONUS := [0, 2, 4, 6]


static func kw_bonus_for(team: int, key: String) -> int:
	if team < 0 or team > 1:
		return 0
	return int((kw_bonus[team] as Dictionary).get(key, 0))


static func apply_battle_start(units: Array, _synergies: Dictionary = {}) -> void:
	kw_bonus = [{}, {}]
	for team in [0, 1]:
		var members: Array = []
		for u in units:
			if is_instance_valid(u) and u.alive and u.team == team:
				members.append(u)
		if not members.is_empty():
			_apply_team(members)


static func tier_of(n: int) -> int:
	if n >= 6:
		return 3
	if n >= 4:
		return 2
	if n >= 2:
		return 1
	return 0


static func _count_keyword(members: Array, kw: int) -> int:
	var seen := {}
	for u in members:
		if u.data.keyword_tags.has(kw):
			seen[u.data.unit_id] = true
	return seen.size()


static func _count_theme(members: Array, theme: int) -> int:
	var seen := {}
	for u in members:
		if u.data.theme_tag == theme:
			seen[u.data.unit_id] = true
	return seen.size()


static func _apply_team(members: Array) -> void:
	var burn_t := tier_of(_count_keyword(members, Enums.Keyword.BURN))
	var bleed_t := tier_of(_count_keyword(members, Enums.Keyword.BLEED))
	var charge_t := tier_of(_count_keyword(members, Enums.Keyword.CHARGE))
	var rupture_t := tier_of(_count_keyword(members, Enums.Keyword.RUPTURE))
	var tremor_t := tier_of(_count_keyword(members, Enums.Keyword.TREMOR))
	var sink_t := tier_of(_count_keyword(members, Enums.Keyword.SINKING))
	kw_bonus[int(members[0].team)] = {
		"rupture": RUPTURE_BONUS[rupture_t],
		"tremor": TREMOR_BONUS[tremor_t],
		"sink": SINK_BONUS[sink_t],
	}
	var liu_on := _count_theme(members, Enums.ThemeTag.LIU) >= 2
	var la_on := _count_theme(members, Enums.ThemeTag.LAMANCHALAND) >= 2
	var ws_on := _count_theme(members, Enums.ThemeTag.WSHIP) >= 2
	for u in members:
		u.burn_tier = burn_t
		u.burn_interval = 0.5 if burn_t >= 2 else 1.0
		u.bleed_mult = 1.2 if bleed_t >= 1 else 1.0
		u.bleed_heal_ratio = 0.2 if bleed_t >= 2 else 0.0
		u.bleed_kill_mana = 15 if la_on else 0
		u.skill_power_mult = 1.15 if ws_on else 1.0
		# 충전 상한은 charge 적용 전에 설정해야 한다.
		# 충전 상한: 기본 10, 충전 4(티어 2 이상)에서 20으로 상승.
		u.status.charge_cap = 20 if charge_t >= 2 else 10
		if charge_t >= 1 and u.data.keyword_tags.has(Enums.Keyword.CHARGE):
			u.status.apply(Enums.Keyword.CHARGE, 10, 0)
	if liu_on:
		_apply_liu(members)


## 리우 2: 리우 태그 유닛은 인접한 아군의 ATK를 10% 올린다(중복 적용 없음).
static func _apply_liu(members: Array) -> void:
	var buffed: Array = []
	for l in members:
		if l.data.theme_tag != Enums.ThemeTag.LIU:
			continue
		for a in members:
			if a == l or buffed.has(a):
				continue
			if BoardGrid.chebyshev(a.cell, l.cell) <= 1:
				buffed.append(a)
				a.atk_mult *= 1.1
