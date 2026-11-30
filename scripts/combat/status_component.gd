class_name StatusComponent
extends RefCounted
## 키워드 상태이상 보관/처리.
## BURN: 일정 주기마다 potency 고정 피해, 주기마다 count -1.
## BLEED: 보유자가 공격/스킬을 할 때 potency*bleed_mult 자가 피해, count -1.
## CHARGE: potency를 충전 스택으로 사용. 스킬 사용 시 10 소모하면 위력 +40%.
## RUPTURE/TREMOR/SINKING/POISE는 MVP에서 데이터만 보관(TODO: 효과 미구현).

const CHARGE_COST := 10
const MAX_POTENCY := 99

var unit: Unit = null
var potency: Dictionary = {}  # keyword(int) -> int
var count: Dictionary = {}    # keyword(int) -> int
var burn_interval := 1.0
var burn_timer := 0.0
var bleed_mult := 1.0
var bleed_heal_ratio := 0.0
var bleed_source_team := -1
var charge_cap := 40


func _init(u: Unit) -> void:
	unit = u


func apply(kw: int, p: int, c: int) -> void:
	if kw == Enums.Keyword.NONE:
		return
	if kw == Enums.Keyword.CHARGE:
		potency[kw] = clampi(int(potency.get(kw, 0)) + p, 0, charge_cap)
		return
	potency[kw] = clampi(int(potency.get(kw, 0)) + p, 0, MAX_POTENCY)
	count[kw] = int(count.get(kw, 0)) + c
	if int(count[kw]) <= 0:
		clear(kw)


func has(kw: int) -> bool:
	return int(count.get(kw, 0)) > 0


func charge() -> int:
	return int(potency.get(Enums.Keyword.CHARGE, 0))


## 충전 10 소모. 성공 시 true.
func consume_charge() -> bool:
	if charge() < CHARGE_COST:
		return false
	potency[Enums.Keyword.CHARGE] = charge() - CHARGE_COST
	return true


func clear(kw: int) -> void:
	potency.erase(kw)
	count.erase(kw)


func clear_all() -> void:
	potency.clear()
	count.clear()


func tick(dt: float) -> void:
	if unit == null or not unit.alive or not has(Enums.Keyword.BURN):
		burn_timer = 0.0
		return
	burn_timer += dt
	if burn_timer < burn_interval:
		return
	burn_timer -= burn_interval
	var dmg := float(int(potency.get(Enums.Keyword.BURN, 0)))
	count[Enums.Keyword.BURN] = int(count[Enums.Keyword.BURN]) - 1
	if int(count[Enums.Keyword.BURN]) <= 0:
		clear(Enums.Keyword.BURN)
	if dmg > 0.0:
		EventBus.status_triggered.emit(unit, Enums.Keyword.BURN, int(dmg))
		unit.take_damage(dmg, null)


## 보유자가 행동할 때 호출. 자가 피해량을 반환한다(0이면 없음).
func bleed_on_action() -> float:
	if not has(Enums.Keyword.BLEED):
		return 0.0
	var dmg := float(int(potency.get(Enums.Keyword.BLEED, 0))) * bleed_mult
	count[Enums.Keyword.BLEED] = int(count[Enums.Keyword.BLEED]) - 1
	if int(count[Enums.Keyword.BLEED]) <= 0:
		clear(Enums.Keyword.BLEED)
	if dmg > 0.0:
		EventBus.status_triggered.emit(unit, Enums.Keyword.BLEED, int(dmg))
	return dmg
