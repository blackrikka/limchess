class_name KeywordRules
extends RefCounted
## 키워드 상수표 (단일 출처). KEYWORD_DESIGN §1.2 / §10.0.
## 인스턴스 없이 static 조회만 제공한다. Enums.Keyword 값은 정수 리터럴로 적는다
## (1 BURN, 2 BLEED, 3 TREMOR, 4 RUPTURE, 5 SINKING, 6 POISE, 7 CHARGE).

const STAR_KW_SCALE := [1.0, 1.5, 2.0]
const BOSS_STATUS_MULT := 0.5
const STUN_IMMUNE := 4.0
const STUN_DURATION := 1.2

## SkillData.kw_trigger 값
enum Trigger { EVERY = 0, HEADS = 1, LAST = 2 }

const P_CAP := {1: 10, 2: 10, 3: 15, 4: 8, 5: 8, 6: 10, 7: 10}   # Enums.Keyword 값 → 기본 상한
const C_CAP := {1: 10, 2: 10, 3: 10, 4: 12, 5: 10, 6: 10}
const UNIT := {1: 1.0, 2: 1.2, 3: 1.5, 4: 0.5, 5: 1.0}
const CHIP := {1: ["화", Color("#ff7a1a")], 2: ["출", Color("#c1121f")], 3: ["진", Color("#d9a441")],
		4: ["파", Color("#3ccfcf")], 5: ["침", Color("#3f6fd6")], 6: ["호", Color("#a8e0ff")], 7: ["충", Color("#f2c200")]}
const POPUP_LABEL := {1: "화상", 2: "출혈", 3: "진동 폭발", 4: "파열", 5: "우울"}


## 자기형(시전자에게 쌓이는) 키워드: POISE(호흡), CHARGE(충전).
static func is_self_keyword(kw: int) -> bool:
	return kw == 6 or kw == 7


## 보스 여부. id가 "boss_"로 시작하면 상태 피해·진동 게이지·침잠 SP 감소 ×0.5, 기절 시간 ×0.5.
static func is_boss(u) -> bool:
	if u == null or not is_instance_valid(u):
		return false
	var d = u.get("data")
	if d == null:
		return false
	var uid = d.get("unit_id")
	return uid != null and str(uid).begins_with("boss_")


## 스타 등급 → 상태 피해 배율. 등급 1~3 밖이면 1.0.
static func star_scale(star: int) -> float:
	if star < 1 or star > STAR_KW_SCALE.size():
		return 1.0
	return float(STAR_KW_SCALE[star - 1])
