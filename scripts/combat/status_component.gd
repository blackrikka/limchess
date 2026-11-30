class_name StatusComponent
extends RefCounted
## 키워드 상태이상 보관/처리.
## BURN: 일정 주기마다 potency 고정 피해, 주기마다 count -1.
## BLEED: 보유자가 공격/스킬을 할 때 potency*bleed_mult 자가 피해, count -1.
## CHARGE: potency를 충전 스택으로 사용. 스킬 사용 시 10 소모하면 위력 +40%.
## RUPTURE(파열): 파열 스택이 있는 대상에게 키워드 타격이 들어올 때마다 potency+보너스 고정 피해, count -1.
## TREMOR(진동): 스택(count)이 쌓이고 5 이상이면 potency*3 폭발 피해 + 1.2초 경직, 스택 초기화.
## SINKING(침잠): 타격마다 대상 SP -potency(+보너스), 마나 -3. 대상 SP <= -30이면 potency만큼 추가 피해. 저장하지 않음.
## 보너스(파열/진동/침잠 키워드 시너지)는 공격측 팀의 SynergyEffects.kw_bonus_for()에서 읽는다.
## 주의: 파열 피해는 키워드를 부여하는 타격에서만 발동한다(모든 평타 적중 훅은 unit_view.gd 소관).

const CHARGE_COST := 10
const MAX_POTENCY := 99
const TREMOR_LIMIT := 5
const TREMOR_BURST_MULT := 3
const SINK_MANA_COST := 3.0
const SINK_SP_LIMIT := -30

var unit: Unit = null
var potency: Dictionary = {}  # keyword(int) -> int
var count: Dictionary = {}    # keyword(int) -> int
var burn_interval := 1.0
var burn_timer := 0.0
var bleed_mult := 1.0
var bleed_heal_ratio := 0.0
var bleed_source_team := -1
var charge_cap := 10


func _init(u: Unit) -> void:
	unit = u


func apply(kw: int, p: int, c: int) -> void:
	if kw == Enums.Keyword.NONE:
		return
	if kw == Enums.Keyword.CHARGE:
		potency[kw] = clampi(int(potency.get(kw, 0)) + p, 0, charge_cap)
		return
	if kw == Enums.Keyword.SINKING:
		_sink_hit(p)
		return
	if kw == Enums.Keyword.RUPTURE:
		_rupture_burst()
	if kw == Enums.Keyword.TREMOR:
		c += _attacker_bonus("tremor")
	potency[kw] = clampi(int(potency.get(kw, 0)) + p, 0, MAX_POTENCY)
	count[kw] = int(count.get(kw, 0)) + c
	if int(count[kw]) <= 0:
		clear(kw)
		return
	if kw == Enums.Keyword.TREMOR and int(count[kw]) >= TREMOR_LIMIT:
		_tremor_burst()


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


## 공격측 팀(보유자와 반대 팀)의 키워드 시너지 보너스.
func _attacker_bonus(key: String) -> int:
	if unit == null or unit.team < 0 or unit.team > 1:
		return 0
	return SynergyEffects.kw_bonus_for(1 - unit.team, key)


func _rupture_burst() -> void:
	if not has(Enums.Keyword.RUPTURE) or unit == null or not unit.alive:
		return
	var dmg := float(int(potency.get(Enums.Keyword.RUPTURE, 0)) + _attacker_bonus("rupture"))
	count[Enums.Keyword.RUPTURE] = int(count[Enums.Keyword.RUPTURE]) - 1
	if int(count[Enums.Keyword.RUPTURE]) <= 0:
		clear(Enums.Keyword.RUPTURE)
	if dmg > 0.0:
		EventBus.status_triggered.emit(unit, Enums.Keyword.RUPTURE, int(dmg))
		unit.take_damage(dmg, null)


func _tremor_burst() -> void:
	var dmg := float(int(potency.get(Enums.Keyword.TREMOR, 0)) * TREMOR_BURST_MULT)
	clear(Enums.Keyword.TREMOR)
	if unit == null or not unit.alive:
		return
	EventBus.status_triggered.emit(unit, Enums.Keyword.TREMOR, int(dmg))
	unit.take_damage(dmg, null)
	# 1.2초 경직(StaggerState.DURATION). 이미 행동 불가 상태면 건너뛴다.
	if unit.alive and unit.machine != null and not (unit.state in [&"clash", &"dead", &"stagger"]):
		unit.machine.change(&"stagger")


func _sink_hit(p: int) -> void:
	if unit == null or not unit.alive:
		return
	var sp_loss := p + _attacker_bonus("sink")
	unit.add_sp(-sp_loss)
	unit.mana = maxf(0.0, unit.mana - SINK_MANA_COST)
	if unit.sp <= SINK_SP_LIMIT and p > 0:
		EventBus.status_triggered.emit(unit, Enums.Keyword.SINKING, p)
		unit.take_damage(float(p), null)
