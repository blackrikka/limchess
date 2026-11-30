class_name StatusComponent
extends RefCounted
## 키워드 상태 보관 · 처리 (KEYWORD_DESIGN §1·§2·§3 X1/X2 일부).
## entries[kw] = {"p": int, "c": int, "scale": float, "src": Object|null}
## - 공격형(BURN·BLEED·TREMOR·RUPTURE·SINKING)은 대상에 쌓이고 파라미터는 foe_ctx(부여 팀)에서 읽는다.
## - 자기형(POISE·CHARGE)은 시전자에 쌓이고 파라미터는 own_ctx에서 읽는다.
## - unit은 덕 타이핑 호스트(Unit 또는 테스트 더블). 필요한 멤버는 KEYWORD_DESIGN §10.0 "호스트 프로토콜".
## - 상태 피해는 take_damage(amount, null, info)로 들어가며 SP를 깎지 않는다(침잠 우울 제외).
## - 재진입 가드: tick / on_action / on_coin_received / tremor_burst 는 중첩 호출되면 무시한다.

const _SELF_DEFAULT_CHARGE_CAP := 10

## 공격 팀 컨텍스트(부여자 측). 없으면 중립(기본 수치) 사용.
var foe_ctx: TeamSynergy = null
## 자기 팀 컨텍스트(호흡/충전).
var own_ctx: TeamSynergy = null
var unit = null

var entries: Dictionary = {}

## 파쇄(진동 T3): 남은 시간 동안 받는 피해 배율 ×1.30.
var shatter_t := 0.0
## 호흡 T2: 치명 후 공속 중첩(최대 4), 3초 갱신.
var speed_stacks := 0
var speed_t := 0.0

var _burn_timer := 0.0
var _in_proc := 0
var _rup_seen: Dictionary = {}    # attacker key → 마지막 행동 seq (파열 c 소모 1회 판정)
var _sink_seen: Dictionary = {}   # attacker key → 마지막 행동 seq (침잠 행동당 1회)
var _neutral := TeamSynergy.neutral(-1)
var _info_probe := -1

# --- DEPRECATED shim (removed after WP-B/C). 기존 호출부(unit_view.gd, synergy_effects.gd, smoke_test)용 ---
var burn_interval := 1.0          # DEPRECATED shim: foe_ctx가 없을 때만 사용
var bleed_mult := 1.0             # DEPRECATED shim
var bleed_heal_ratio := 0.0       # DEPRECATED shim
var bleed_source_team := -1       # DEPRECATED shim
var charge_cap := 10              # DEPRECATED shim: own_ctx가 없을 때만 사용
## DEPRECATED shim: {kw: p} 읽기 전용 뷰.
var potency: Dictionary:
	get:
		var out := {}
		for k in entries:
			out[k] = int(entries[k]["p"])
		return out
## DEPRECATED shim: {kw: c} 읽기 전용 뷰.
var count: Dictionary:
	get:
		var out := {}
		for k in entries:
			out[k] = int(entries[k]["c"])
		return out


func _init(u = null) -> void:
	unit = u


# ---------------------------------------------------------------- 부여 · 조회

## 상한·scale·단계 보너스 적용 후 저장. 같은 키워드는 p·c 누적.
func apply(kw: int, p: int, c: int, src = null) -> void:
	if kw == Enums.Keyword.NONE:
		return
	var is_charge: bool = kw == Enums.Keyword.CHARGE
	var ctx := _ctx_for(kw)
	var add_p := maxi(0, p)
	var add_c := 0 if is_charge else maxi(0, c)
	if add_p > 0:
		add_p += ctx.apply_bonus_p(kw)
	if add_c > 0:
		add_c += ctx.apply_bonus_c(kw)
	var e: Dictionary = entries.get(kw, {})
	var fresh := e.is_empty()
	var new_p := int(e.get("p", 0)) + add_p
	var new_c := int(e.get("c", 0)) + add_c
	if is_charge:
		new_p = mini(new_p, _charge_cap())
		new_c = 0
	else:
		new_p = mini(new_p, ctx.p_cap(kw))
		new_c = mini(new_c, ctx.c_cap(kw))
	if new_p <= 0 or (not is_charge and new_c <= 0):
		clear(kw)
		return
	var scale_in := 1.0
	if src != null and is_instance_valid(src):
		scale_in = KeywordRules.star_scale(_star_of(src))
	var keep_src = e.get("src")
	var new_src = src if (src != null and is_instance_valid(src)) else keep_src
	entries[kw] = {
		"p": new_p,
		"c": new_c,
		"scale": maxf(float(e.get("scale", 0.0)), scale_in),
		"src": new_src,
	}
	if kw == Enums.Keyword.BURN and fresh:
		_burn_timer = 0.0
	EventBus.status_applied.emit(unit, kw, new_p, new_c)


func get_potency(kw: int) -> int:
	return int(entries.get(kw, {}).get("p", 0))


func get_count(kw: int) -> int:
	return int(entries.get(kw, {}).get("c", 0))


func has(kw: int) -> bool:
	return entries.has(kw)


## c 감소(CHARGE는 p=스택 감소). 0 이하가 되면 항목 삭제.
func consume(kw: int, n: int = 1) -> void:
	if not entries.has(kw) or n <= 0:
		return
	var e: Dictionary = entries[kw]
	if kw == Enums.Keyword.CHARGE:
		e["p"] = int(e["p"]) - n
		if int(e["p"]) <= 0:
			clear(kw)
	else:
		e["c"] = int(e["c"]) - n
		if int(e["c"]) <= 0:
			clear(kw)


func clear(kw: int) -> void:
	entries.erase(kw)


func clear_all() -> void:
	entries.clear()
	_burn_timer = 0.0
	_rup_seen.clear()
	_sink_seen.clear()
	shatter_t = 0.0
	speed_stacks = 0
	speed_t = 0.0


## 스냅샷(사망 훅용): {kw: {"p","c","scale"}}
func snapshot() -> Dictionary:
	var out := {}
	for k in entries:
		var e: Dictionary = entries[k]
		out[k] = {"p": int(e["p"]), "c": int(e["c"]), "scale": float(e["scale"])}
	return out


# ---------------------------------------------------------------- 시간 · 행동 · 코인

## 화상 틱, 파쇄·호흡 공속 타이머.
func tick(dt: float) -> void:
	shatter_t = maxf(0.0, shatter_t - dt)
	speed_t = maxf(0.0, speed_t - dt)
	if speed_t <= 0.0:
		speed_stacks = 0
	if not _alive() or not has(Enums.Keyword.BURN):
		_burn_timer = 0.0
		return
	if not _enter():
		return
	_burn_timer += dt
	var interval := _burn_interval()
	while _burn_timer >= interval and has(Enums.Keyword.BURN) and _alive():
		_burn_timer -= interval
		_burn_hit()
	_leave()


## 보유자가 행동을 시작할 때 호출. procs = 발동 횟수(평타 1, 스킬 = 코인 수).
## 출혈: p×1.2×scale×출혈 배율×procs 자가 피해, c −procs (붉은 연회 T3: ceil(procs/2)).
func on_action(procs: int) -> void:
	if procs <= 0 or not has(Enums.Keyword.BLEED) or not _alive():
		return
	if not _enter():
		return
	var e: Dictionary = entries[Enums.Keyword.BLEED]
	var foe := _foe()
	var p := int(e["p"])
	var scale := float(e["scale"])
	var src = e.get("src")
	var dmg := float(p) * float(KeywordRules.UNIT[2]) * scale * foe.dmg_mult(2) * _boss_mult() * float(procs)
	var used := procs
	if foe.kw(2) >= 3:
		used = ceili(float(procs) / 2.0)
	consume(Enums.Keyword.BLEED, used)
	if dmg > 0.0:
		EventBus.status_triggered.emit(unit, Enums.Keyword.BLEED, int(dmg))
		_hurt(dmg, _status_info(Enums.Keyword.BLEED, src))
		if foe.kw(2) >= 2 and foe.team >= 0 and foe.team <= 1:
			_heal_lowest(foe.team, dmg * 0.2)
	_leave()


## 대상이 공격 코인을 받았을 때 호출(공격자, 행동 seq).
## 파열 발동 → 침잠 발동 순서. 파열은 코인마다, 침잠은 행동당 1회.
func on_coin_received(attacker, action_seq: int) -> void:
	if not _alive() or not _enter():
		return
	_rupture_coin(attacker, action_seq)
	if _alive():
		_sinking_coin(attacker, action_seq)
	_leave()


## 진동 폭발. HP 피해 p×1.5×scale, 게이지 += p×gpp(보스 절반), c −1. p는 유지.
## T2: 주변 1칸 적에게 50% 피해 + 진동 p+1·c+1(광역 부여는 폭발 불가). T3: stun + 파쇄 3초.
func tremor_burst(src = null) -> void:
	if not has(Enums.Keyword.TREMOR) or not _alive():
		return
	if not _enter():
		return
	var e: Dictionary = entries[Enums.Keyword.TREMOR]
	var foe := _foe()
	var p := int(e["p"])
	var scale := float(e["scale"])
	var boss := _boss_mult()
	var dmg := float(p) * float(KeywordRules.UNIT[3]) * scale * boss
	var frac := float(p) * foe.tremor_gauge_per_p() * boss
	consume(Enums.Keyword.TREMOR, 1)
	EventBus.tremor_burst.emit(unit, src, p)
	if dmg > 0.0:
		EventBus.status_triggered.emit(unit, Enums.Keyword.TREMOR, int(dmg))
		_hurt(dmg, _status_info(Enums.Keyword.TREMOR, src, "진동 폭발"))
	if _alive() and unit.has_method("add_tremor_gauge"):
		unit.add_tremor_gauge(frac)
	if _alive() and foe.kw(3) >= 3:
		shatter_t = 3.0
		if unit.has_method("stun"):
			unit.stun(KeywordRules.STUN_DURATION, src)
	if foe.kw(3) >= 2:
		_queue_tremor_aoe(src, p, dmg)
	_leave()


## 침잠 쇄도(surge 스킬 마지막 코인): p×c×1.0×scale 피해 후 침잠 제거.
func sinking_surge(src = null) -> void:
	if not has(Enums.Keyword.SINKING) or not _alive():
		return
	if not _enter():
		return
	var e: Dictionary = entries[Enums.Keyword.SINKING]
	var dmg := float(int(e["p"]) * int(e["c"])) * float(KeywordRules.UNIT[5]) * float(e["scale"]) * _boss_mult()
	clear(Enums.Keyword.SINKING)
	if dmg > 0.0:
		EventBus.status_triggered.emit(unit, Enums.Keyword.SINKING, int(dmg))
		_hurt(dmg, _status_info(Enums.Keyword.SINKING, src, "침잠 쇄도"))
	_leave()


# ---------------------------------------------------------------- 호흡 · 충전 (자기형)

## 호흡 치명 확률 보너스(%): 4×p. 100 초과분 처리는 caller 책임(crit_overflow_bonus 참고).
func crit_bonus_pct() -> float:
	if not has(Enums.Keyword.POISE):
		return 0.0
	return 4.0 * float(get_potency(Enums.Keyword.POISE))


## 명경지수(호흡 T3): 치명 확률 total_chance_pct 의 100 초과분 1%당 치명 피해 +1%. 반환은 배율 보정값(0.01 = 1%).
func crit_overflow_bonus(total_chance_pct: float) -> float:
	if _own().kw(Enums.Keyword.POISE) < 3:
		return 0.0
	return maxf(0.0, total_chance_pct - 100.0) * 0.01


## 호흡 T2 공속 배율(치명 후 3초, 최대 4중첩 ×1.05^...). 선형 +5%/중첩.
func atk_speed_mult() -> float:
	return 1.0 + 0.05 * float(speed_stacks)


## 치명타 발생 시: 호흡 T2 공속 중첩, 호흡 c −1.
func on_crit() -> void:
	if _own().kw(Enums.Keyword.POISE) >= 2:
		speed_stacks = mini(speed_stacks + 1, 4)
		speed_t = 3.0
	consume(Enums.Keyword.POISE, 1)


func charge() -> int:
	return get_potency(Enums.Keyword.CHARGE)


## 충전 스택을 최대 max_n까지 소모하고 실제 소모량을 반환한다.
## DEPRECATED default: max_n 기본값 10은 기존 호출부(skill_state.gd) 호환용. WP-B가 own_ctx.charge_cap()을 넘긴다.
func consume_charge(max_n: int = _SELF_DEFAULT_CHARGE_CAP) -> int:
	var n := mini(charge(), maxi(0, max_n))
	if n <= 0:
		return 0
	consume(Enums.Keyword.CHARGE, n)
	return n


# ---------------------------------------------------------------- 내부: 키워드별 처리

func _rupture_coin(attacker, seq: int) -> void:
	if not has(Enums.Keyword.RUPTURE):
		return
	var e: Dictionary = entries[Enums.Keyword.RUPTURE]
	var foe := _foe()
	var p := int(e["p"])
	var scale := float(e["scale"])
	var src = e.get("src")
	var mult := 1.5 if _sp_value() <= foe.sink_threshold() else 1.0   # X1 균열한 심연
	var dmg := float(p) * float(KeywordRules.UNIT[4]) * scale * mult * _boss_mult()
	var key := _akey(attacker)
	if int(_rup_seen.get(key, -1)) != seq:
		_rup_seen[key] = seq
		if not (foe.kw(4) >= 2 and randf() < foe.rupture_keep_chance()):
			consume(Enums.Keyword.RUPTURE, 1)
	if dmg > 0.0:
		EventBus.status_triggered.emit(unit, Enums.Keyword.RUPTURE, int(dmg))
		_hurt(dmg, _status_info(Enums.Keyword.RUPTURE, src))


func _sinking_coin(attacker, seq: int) -> void:
	if not has(Enums.Keyword.SINKING):
		return
	var key := _akey(attacker)
	if int(_sink_seen.get(key, -1)) == seq:
		return
	_sink_seen[key] = seq
	var e: Dictionary = entries[Enums.Keyword.SINKING]
	var foe := _foe()
	var p := int(e["p"])
	var scale := float(e["scale"])
	var src = e.get("src")
	var boss := _boss_mult()
	consume(Enums.Keyword.SINKING, 1)
	if _sp_value() > foe.sink_threshold():
		var loss := ceili(float(p) * 0.5 * boss)
		unit.add_sp(-loss)
		unit.mana = maxf(0.0, float(unit.mana) - foe.sink_mana_drain())
	else:
		var dmg := float(p) * float(KeywordRules.UNIT[5]) * scale * foe.dmg_mult(5) * boss
		if dmg > 0.0:
			EventBus.status_triggered.emit(unit, Enums.Keyword.SINKING, int(dmg))
			_hurt(dmg, _status_info(Enums.Keyword.SINKING, src, "우울"))


func _burn_hit() -> void:
	var e: Dictionary = entries[Enums.Keyword.BURN]
	var p := int(e["p"])
	var scale := float(e["scale"])
	var src = e.get("src")
	var dmg := float(p) * float(KeywordRules.UNIT[1]) * scale * _foe().dmg_mult(1) * _boss_mult()
	consume(Enums.Keyword.BURN, 1)
	if dmg > 0.0:
		EventBus.status_triggered.emit(unit, Enums.Keyword.BURN, int(dmg))
		_hurt(dmg, _status_info(Enums.Keyword.BURN, src))


func _queue_tremor_aoe(src, p: int, base_dmg: float) -> void:
	var b = null
	if src != null and is_instance_valid(src) and src.get("board") != null:
		b = src.board
	elif _alive() and unit.get("board") != null:
		b = unit.board
	if b == null or not b.has_method("queue_effect") or not b.has_method("units_in_radius"):
		return
	var cell: Vector2i = unit.get("cell") if unit.get("cell") != null else Vector2i.ZERO
	var team: int = int(unit.team)
	var victim_team := 1 - team
	b.queue_effect(func() -> void:
		for v in b.units_in_radius(cell, 1, victim_team):
			if v == unit or v == null or not is_instance_valid(v) or not bool(v.get("alive")):
				continue
			_deal(v, base_dmg * 0.5, _status_info(Enums.Keyword.TREMOR, src, "진동 폭발"))
			var vs = v.get("status")
			if vs != null:
				vs.apply(Enums.Keyword.TREMOR, p, 0)
				vs.apply(Enums.Keyword.TREMOR, 1, 1)
	)


# ---------------------------------------------------------------- 내부: 헬퍼

func _alive() -> bool:
	return unit != null and is_instance_valid(unit) and bool(unit.get("alive"))


func _enter() -> bool:
	if _in_proc > 0:
		return false
	_in_proc = 1
	return true


func _leave() -> void:
	_in_proc = 0


func _foe() -> TeamSynergy:
	return foe_ctx if foe_ctx != null else _neutral


func _own() -> TeamSynergy:
	return own_ctx if own_ctx != null else _neutral


func _ctx_for(kw: int) -> TeamSynergy:
	if KeywordRules.is_self_keyword(kw):
		return _own()
	return _foe()


func _charge_cap() -> int:
	if own_ctx != null:
		return own_ctx.charge_cap()
	return charge_cap


func _burn_interval() -> float:
	if foe_ctx != null:
		return foe_ctx.burn_interval()
	return burn_interval


func _boss_mult() -> float:
	return KeywordRules.BOSS_STATUS_MULT if KeywordRules.is_boss(unit) else 1.0


func _sp_value() -> int:
	return int(unit.get("sp")) if _alive() and unit.get("sp") != null else 0


func _akey(attacker) -> int:
	if attacker != null and is_instance_valid(attacker):
		return attacker.get_instance_id()
	return 0


func _star_of(src) -> int:
	var s = src.get("star")
	return int(s) if s != null else 1


func _status_info(kw: int, src, label: String = "") -> Dictionary:
	var credit = src if (src != null and is_instance_valid(src)) else null
	return {
		"kw": kw,
		"credit": credit,
		"stagger_mult": 0.5,
		"no_sp": true,
		"label": label if label != "" else str(KeywordRules.POPUP_LABEL.get(kw, "")),
	}


func _hurt(amount: float, info: Dictionary) -> void:
	_deal(unit, amount, info)


## 호스트에 상태 피해를 넣는다. take_damage가 info 인자를 받지 않는 구 Unit이면 2인자로 호출(DEPRECATED shim, WP-B 후 제거).
static func _deal(host, amount: float, info: Dictionary) -> void:
	if amount <= 0.0 or host == null or not is_instance_valid(host) or not bool(host.get("alive")):
		return
	if _host_takes_info(host):
		host.take_damage(amount, null, info)
	else:
		host.take_damage(amount, null)  # DEPRECATED shim


static func _host_takes_info(host) -> bool:
	for m in host.get_method_list():
		if m["name"] == "take_damage":
			return (m["args"] as Array).size() >= 3
	return false


func _heal_lowest(team: int, amount: float) -> void:
	if amount <= 0.0 or unit == null or not is_instance_valid(unit):
		return
	var b = unit.get("board")
	if b != null and b.has_method("heal_lowest_ally"):
		b.heal_lowest_ally(team, amount)


# ---------------------------------------------------------------- DEPRECATED shim

## DEPRECATED shim (removed after WP-B/C): 구 Unit.on_action 호환. 피해는 호출자가 가하고, 여기서는 값만 반환한다.
func bleed_on_action() -> float:
	if not has(Enums.Keyword.BLEED):
		return 0.0
	var dmg := float(get_potency(Enums.Keyword.BLEED)) * bleed_mult
	consume(Enums.Keyword.BLEED, 1)
	if dmg > 0.0:
		EventBus.status_triggered.emit(unit, Enums.Keyword.BLEED, int(dmg))
	return dmg
