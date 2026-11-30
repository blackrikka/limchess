class_name GiftTable
extends RefCounted
## 기프트 데이터 테이블. 화상 제단 보상은 "gift_ember_wing"을 사용한다.

static func build_all() -> Array[GiftData]:
	var out: Array[GiftData] = []
	# burn_bonus / bleed_bonus: 이 유닛이 부여하는 화상·출혈 위력(potency)에 더해지는 값.
	out.append(_make("gift_ember_wing", "화상의 날개", 1, "화상 부여량 +1", {"burn_bonus": 1}))
	out.append(_make("gift_ember_heart", "불씨 심장", 2, "화상 부여량 +2, 체력 +5%", {"burn_bonus": 2, "hp_pct": 5}))
	out.append(_make("gift_bleed_fang", "출혈 송곳니", 1, "출혈 부여량 +1", {"bleed_bonus": 1}))
	out.append(_make("gift_bleed_mark", "피의 표식", 2, "출혈 부여량 +2", {"bleed_bonus": 2}))
	out.append(_make("gift_hp_plate", "강철 흉갑", 1, "체력 +10%", {"hp_pct": 10}))
	out.append(_make("gift_atk_blade", "날 선 검", 1, "공격력 +10%", {"atk_pct": 10}))
	out.append(_make("gift_crit_lens", "정밀 렌즈", 2, "치명타 확률 +8%", {"crit_pct": 8}))
	out.append(_make("gift_speed_boots", "가속 장화", 1, "공격 속도 +8%", {"atk_speed_pct": 8}))
	out.append(_make("gift_mana_seed", "마나의 씨앗", 2, "전투 시작 마나 +20", {"mana_start": 20}))
	return out


static func _make(gid: String, dname: String, tier: int, desc: String, mods: Dictionary) -> GiftData:
	var g := GiftData.new()
	g.gift_id = gid
	g.display_name = dname
	g.tier = tier
	g.description = desc
	g.stat_mods = mods
	return g
