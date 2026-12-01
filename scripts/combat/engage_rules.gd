class_name EngageRules
extends RefCounted
## CV-1: 교전(Engagement) 규칙 · SP 구간표 · 교환 종류 선택. 순수 정적 함수만 둔다(씬 트리·전역 RNG 미사용).
## 설계 근거: docs/CLASH_V3.md §1.5, §2.2, §4.2, §7.3.
##
## 서명 결정 (CV-2·CV-4가 이대로 호출):
##   contact_offsets(ca: Vector2i, cb: Vector2i, team_a: int) -> Array  # [Vector2 a, Vector2 b], px
##       - 체비셰프 거리 1만 미끄러짐을 준다. 거리 2(REACH)와 그 외는 [ZERO, ZERO].
##       - 같은 열(dx=0)이면 x 비켜섬 ±SAME_COL_SIDESTEP: team_a == 0 이면 a.x = -10, b.x = +10 (E1 수치 기준).
##   engage_kind(ca: Vector2i, cb: Vector2i) -> StringName  # &"melee"(d=1) | &"reach"(d=2) | &""
##       - 사거리 조건(양쪽 사거리 >= 2 등)은 호출자가 §1.2 규칙 2로 검사한다. 이 함수는 거리만 본다.
##   sp_gain_light(sp: int, result: StringName, sinking: bool) -> int  # result: &"win" | &"lose" | &"draw"
##       - 상한 적용 포함: gain = min(gain, max(0, CLASH_SP_SOFTCAP - sp)) (E2의 "SP 29 -> 1" 수치와 일치).
##   clash_hit_mult(coins: int) -> float   # coins <= 1 -> 2.0, 2 -> 2.25, 3 -> 2.35, >= 4 -> 2.4
##   pick_kind(s: Dictionary, rng: RandomNumberGenerator) -> Dictionary
##       s = {"meter": float, "swing_a": float, "swing_b": float, "stun_a": bool, "stun_b": bool,
##            "last": int (0|1, 없으면 -1), "window": bool, "kind": StringName (&"melee"|&"reach"),
##            "first": bool (선택, 교전 개시 첫 교환 = 항상 CLASH)}
##       -> {"kind": &"clash" | &"ar" | &"none", "attacker": int, "meter": float}
##       - attacker: AR일 때만 0|1, 그 외 -1. 경직 중인 쪽은 ready에서 제외(§1.3: 경직 측은 교환 불참).
##       - 토큰 소모(swing -1 / 양쪽 -1)는 호출자 책임. 이 함수는 meter만 갱신하고 반환한다.
##       - meter는 교환이 일어난 경우에만 갱신: clash면 -1.0 후 step, ar이면 step만. none이면 변화 없음.
##       - 지터는 rng.randf_range(-0.08, 0.08)를 교환마다 정확히 1회 소모.

# --- 기하 (px) ---
const CELL_W := 120.0
const CELL_H := 110.0
const CONTACT_GAP_X := 64.0
const CONTACT_GAP_Y := 66.0
const SLIDE_X := 28.0                    # (CELL_W - 64) / 2
const SLIDE_Y := 22.0                    # (CELL_H - 66) / 2
const SAME_COL_SIDESTEP := 10.0
const MIN_SEP := 56.0
const MIN_SEP_PARTNER := 48.0
const BODY_GAP := 12.0                   # 몸 폭 기준 접촉 간격(px, 목표 8~16)
const SLIDE_MAX_X := 48.0                # 유닛당 x 미끄러짐 상한(0.4 칸)

# --- 연출 시간 (전투 시간, s) ---
const ENGAGE_IN := 0.18
const ENGAGE_OUT := 0.16
const AR_DUR := 0.52
const CLASH_DUR := 0.78
const PAIR_REFORM_CD := 0.6

# --- 교환 스케줄러 ---
const METER_STEP := {&"melee": 0.34, &"reach": 0.25}
const METER_JITTER := 0.08
const WINDOW_BONUS := 0.12               # 합 창(마나 >= 75%)
const CLASH_JOIN := 0.5
const SWING_CAP := 2.0
const SWING_MIN := -0.5
const GAP := 0.04

# --- SP · 합 결과 ---
const CLASH_SP_SOFTCAP := 30             # 합만으로 오르는 SP 상한
const HEAVY_WIN_SP := 15
const HEAVY_LOSE_SP := 2
const CLASH_HIT_MULT := [2.0, 2.25, 2.35, 2.4]   # 승자 타격 코인 1/2/3/4+
const KW_MULT_CLASH := 2                 # 합 승자 타격의 키워드 부여 배율


## 접촉 오프셋. 거리 1만 미끄러짐, 나머지 0.
static func contact_offsets(ca: Vector2i, cb: Vector2i, team_a: int) -> Array:
	var dx := cb.x - ca.x
	var dy := cb.y - ca.y
	var d := maxi(absi(dx), absi(dy))
	if d != 1:
		return [Vector2.ZERO, Vector2.ZERO]
	var a := Vector2.ZERO
	if dx != 0 and dy != 0:
		a = Vector2(SLIDE_X * signf(dx), SLIDE_Y * signf(dy))
	elif dx != 0:
		a = Vector2(SLIDE_X * signf(dx), 0.0)
	else:
		var side := -SAME_COL_SIDESTEP if team_a == 0 else SAME_COL_SIDESTEP
		a = Vector2(side, SLIDE_Y * signf(dy))
	return [a, -a]


## 몸 폭 기준 접촉 오프셋(CV-3 보정, CLASH_V3 §1.5). wa, wb = 두 아이들 인물 폭(px, 0이면 contact_offsets와 같다).
## 목표: 두 몸 사이 간격 BODY_GAP (두 몸 중심 거리 − 폭 합/2 = BODY_GAP)이 되도록 칸 안에서 미끄러뜨린다.
## 인접 칸 중심 거리는 CELL_W이므로 유닛당 미끄러짐 sx = (CELL_W − (wa+wb)/2 − BODY_GAP)/2, [0, SLIDE_MAX_X]로 자른다.
## 두 몸이 칸보다 넓으면(sx가 0으로 잘림) 간격은 BODY_GAP보다 작아질 수 있다(허용: 겹침은 칼날 교차 수준).
## 같은 열(dx=0)이면 x 비켜섬을 같은 기준(절반 간격)으로 키우고, 같은 상한을 쓴다.
static func contact_offsets_w(ca: Vector2i, cb: Vector2i, team_a: int, wa: float, wb: float) -> Array:
	if wa <= 0.0 or wb <= 0.0:
		return contact_offsets(ca, cb, team_a)
	var dx := cb.x - ca.x
	var dy := cb.y - ca.y
	if maxi(absi(dx), absi(dy)) != 1:
		return [Vector2.ZERO, Vector2.ZERO]
	var half_need := ((wa + wb) * 0.5 + BODY_GAP) * 0.5
	var sx := clampf(CELL_W * 0.5 - half_need, 0.0, SLIDE_MAX_X)
	var a := Vector2.ZERO
	if dx != 0 and dy != 0:
		a = Vector2(sx * signf(dx), SLIDE_Y * signf(dy))
	elif dx != 0:
		a = Vector2(sx * signf(dx), 0.0)
	else:
		var side := clampf(maxf(SAME_COL_SIDESTEP, half_need), 0.0, SLIDE_MAX_X)
		a = Vector2(-side if team_a == 0 else side, SLIDE_Y * signf(dy))
	return [a, -a]


## 몸 폭 기준 간격 측정(테스트·검산): 두 몸 중심 거리 − 폭 합/2. 같은 행 인접 쌍 기준.
static func body_gap(wa: float, wb: float, sx: float) -> float:
	return (CELL_W - 2.0 * sx) - (wa + wb) * 0.5


## 거리 기준 교전 종류. 사거리 조건은 호출자 책임.
static func engage_kind(ca: Vector2i, cb: Vector2i) -> StringName:
	var d := maxi(absi(cb.x - ca.x), absi(cb.y - ca.y))
	if d == 1:
		return &"melee"
	if d == 2:
		return &"reach"
	return &""


## 경합 합 1회의 SP 획득량 (§4.2). 합 시작 시 SP 기준.
static func sp_gain_light(sp: int, result: StringName, sinking: bool) -> int:
	var win := result == &"win"
	var g: int
	if sp <= -1:
		g = 4 if win else 3
	elif sp < 20:
		g = 3 if win else 2
	elif sp < 30:
		g = 2 if win else 1
	else:
		g = 0
	if sinking:
		if sp <= -1:
			g = 1                        # 침잠: 음수 구간 러버밴드 없음
		else:
			g = g / 2                    # 절반(내림)
	return mini(g, maxi(0, CLASH_SP_SOFTCAP - sp))


## 승자 타격 코인 수에 따른 위력 배율 (§2.5).
static func clash_hit_mult(coins: int) -> float:
	return float(CLASH_HIT_MULT[clampi(coins - 1, 0, CLASH_HIT_MULT.size() - 1)])


## 매 교환 직전 종류 선택 (§2.2). 결정적: 같은 입력·같은 rng 상태 → 같은 출력.
static func pick_kind(s: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var meter := float(s.get("meter", 0.0))
	var sa := float(s.get("swing_a", 0.0))
	var sb := float(s.get("swing_b", 0.0))
	var stun_a := bool(s.get("stun_a", false))
	var stun_b := bool(s.get("stun_b", false))
	var last := int(s.get("last", -1))
	var window := bool(s.get("window", false))
	var pair_kind := StringName(s.get("kind", &"melee"))
	var first := bool(s.get("first", false))
	var both_free := not stun_a and not stun_b

	var kind: StringName
	var attacker := -1
	if both_free and (first or (meter >= 1.0 and sa >= CLASH_JOIN and sb >= CLASH_JOIN)):
		kind = &"clash"
		meter -= 1.0
	else:
		var ready_a := sa >= 1.0 and not stun_a
		var ready_b := sb >= 1.0 and not stun_b
		if not (ready_a or ready_b):
			return {"kind": &"none", "attacker": -1, "meter": float(s.get("meter", 0.0))}
		if ready_a and ready_b:
			if absf(sa - sb) > 0.000001:
				attacker = 0 if sa > sb else 1
			else:
				attacker = (1 - last) if (last == 0 or last == 1) else 0
		elif ready_a:
			attacker = 0
		else:
			attacker = 1
		kind = &"ar"

	meter += _meter_step(pair_kind) + rng.randf_range(-METER_JITTER, METER_JITTER)
	if window:
		meter += WINDOW_BONUS
	return {"kind": kind, "attacker": attacker, "meter": meter}


static func _meter_step(pair_kind: StringName) -> float:
	return float(METER_STEP.get(pair_kind, METER_STEP[&"melee"]))
