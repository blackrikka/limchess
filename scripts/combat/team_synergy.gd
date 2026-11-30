class_name TeamSynergy
extends RefCounted
## 팀별 키워드·테마 시너지 컨텍스트. 팀마다 1개, 전투마다 새로 생성 (KEYWORD_DESIGN §10.0).
## 공격형 상태의 파라미터는 상대 팀(부여자) 컨텍스트에서 읽는다.
## 단계: kw_tier 0..3 (T1=2명, T2=4명, T3=6명), theme_tier 0..2 (2/3명).

var team: int = 0
var kw_tier: Dictionary = {}      # Enums.Keyword → 0..3
var theme_tier: Dictionary = {}   # Enums.ThemeTag → 0..2
var lcb_tier: int = 0             # 0..3
var clock_tier: int = 0           # 0..2
var blood_feast: float = 0.0      # 라 만차 혈찬 누적(통계)


func kw(k: int) -> int:
	return int(kw_tier.get(k, 0))


func theme(t: int) -> int:
	return int(theme_tier.get(t, 0))


## 단계별 potency 상한 (§1.2 / §2). 표에 없는 단계는 T1 값을 따른다.
func p_cap(k: int) -> int:
	var t := kw(k)
	match k:
		1:  # BURN
			return [10, 12, 15, 15][t]
		2:  # BLEED
			return 15 if t >= 2 else 10
		3:  # TREMOR
			return 15
		4:  # RUPTURE
			return 15 if t >= 3 else (10 if t >= 1 else 8)
		5:  # SINKING
			return 8
		6:  # POISE
			return 20 if t >= 3 else 10
		7:  # CHARGE
			return charge_cap()
	return int(KeywordRules.P_CAP.get(k, 10))


## 단계별 count 상한.
func c_cap(k: int) -> int:
	return int(KeywordRules.C_CAP.get(k, 10))


## 공격형 상태 피해 배율 (출혈 T1 1.25, 침잠 T2 1.5).
func dmg_mult(k: int) -> float:
	if k == 2 and kw(2) >= 1:
		return 1.25
	if k == 5 and kw(5) >= 2:
		return 1.5
	return 1.0


## 부여 시 potency 보너스 (화상 T1 +1, 호흡 T1 +1).
func apply_bonus_p(k: int) -> int:
	if (k == 1 or k == 6) and kw(k) >= 1:
		return 1
	return 0


## 부여 시 count 보너스 (화상 T2 +1, 파열 T1 +1).
func apply_bonus_c(k: int) -> int:
	if k == 1 and kw(1) >= 2:
		return 1
	if k == 4 and kw(4) >= 1:
		return 1
	return 0


func burn_interval() -> float:
	return 0.5 if kw(1) >= 2 else 1.0


func sink_threshold() -> int:
	return -30 if kw(5) >= 1 else -45


func sink_mana_drain() -> float:
	return 4.0 if kw(5) >= 1 else 2.0


func tremor_gauge_per_p() -> float:
	return 0.04 if kw(3) >= 1 else 0.03


func rupture_keep_chance() -> float:
	return 0.35 if kw(4) >= 2 else 0.0


func charge_k() -> float:
	return 0.04 if kw(7) >= 1 else 0.03


func charge_cap() -> int:
	return 20 if kw(7) >= 3 else 10


func crit_mult() -> float:
	return 1.5


static func neutral(team_id: int) -> TeamSynergy:
	var c := TeamSynergy.new()
	c.team = team_id
	return c
