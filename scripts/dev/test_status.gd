extends Node
## WP-A 상태 코어 수용 테스트 (KEYWORD_DESIGN §10.2). 가짜 호스트 사용.
## 실행: godot --headless --path /home/user/limchess res://scripts/dev/test_status.tscn
## 종료 코드: 실패가 없으면 0, 있으면 1.

var _passes := 0
var _fails := 0


class FakeData extends RefCounted:
	var unit_id := "lcb_test"


## 호스트 프로토콜(KEYWORD_DESIGN §10.0)의 최소 구현.
class FakeHost extends RefCounted:
	var alive := true
	var team := 0
	var star := 1
	var hp := 100.0
	var max_hp := 100.0
	var sp := 0
	var mana := 10.0
	var data := FakeData.new()
	var board = null
	var cell := Vector2i.ZERO
	var dmg_log: Array = []        # [amount, info]
	var stun_calls := 0
	var gauge := 0.0
	var hook: Callable = Callable()

	func take_damage(amount: float, _source, info: Dictionary = {}) -> void:
		dmg_log.append([amount, info])
		hp -= amount
		if hp <= 0.0:
			alive = false
		if hook.is_valid():
			var h := hook
			hook = Callable()
			h.call()

	func add_sp(d: int) -> void:
		sp += d

	func stun(_dur: float, _src = null) -> bool:
		stun_calls += 1
		return true

	## Unit과 같은 동작: 게이지 1 이상이면 1.2초 기절 후 0으로.
	func add_tremor_gauge(frac: float) -> void:
		gauge += frac
		if gauge >= 1.0:
			gauge = 0.0
			stun(1.2)

	func total_dmg() -> float:
		var t := 0.0
		for entry in dmg_log:
			t += float(entry[0])
		return t

	func dmg_kinds(kw: int) -> int:
		var n := 0
		for entry in dmg_log:
			if int((entry[1] as Dictionary).get("kw", 0)) == kw:
				n += 1
		return n


func _ready() -> void:
	call_deferred("_run")


func check(cond: bool, msg: String) -> void:
	if cond:
		_passes += 1
		print("  PASS  %s" % msg)
	else:
		_fails += 1
		print("  FAIL  %s" % msg)


func _near(a: float, b: float) -> bool:
	return absf(a - b) < 0.0001


func _run() -> void:
	await get_tree().process_frame
	print("== test_status start")
	_t1_burn_tick()
	_t2_burn_cap_and_tier()
	_t3_burn_scale_and_boss()
	_t4_bleed_on_action()
	_t5_rupture_per_coin()
	_t6_sinking()
	_t7_tremor_burst()
	_t8_poise_and_charge()
	_t9_reentrancy()
	_t10_extras()
	print("== result: %d passed, %d failed" % [_passes, _fails])
	get_tree().quit(1 if _fails > 0 else 0)


# 1. apply(BURN,3,2) + tick(1.0) → 피해 3.0, c=1; 다시 tick(1.0) → 3.0, 항목 삭제.
func _t1_burn_tick() -> void:
	print("[1 burn tick]")
	var h := FakeHost.new()
	var s := StatusComponent.new(h)
	s.apply(Enums.Keyword.BURN, 3, 2)
	s.tick(1.0)
	check(h.dmg_log.size() == 1 and _near(float(h.dmg_log[0][0]), 3.0), "first burn tick deals 3.0 (got %s)" % str(h.dmg_log))
	check(s.get_count(Enums.Keyword.BURN) == 1, "burn count 2 -> 1 after one tick")
	s.tick(1.0)
	check(h.dmg_log.size() == 2 and _near(float(h.dmg_log[1][0]), 3.0), "second burn tick deals 3.0")
	check(not s.has(Enums.Keyword.BURN), "burn entry removed when count reaches 0")
	check(_near(h.hp, 94.0), "host hp reduced by burn only (hp %.1f)" % h.hp)
	check(int((h.dmg_log[0][1] as Dictionary).get("kw", 0)) == Enums.Keyword.BURN, "burn damage tagged kw=BURN")
	check(h.sp == 0, "status damage does not touch SP")
	s.clear_all()


# 2. apply(BURN,50,50) → p=10, c=10; foe tier BURN=2 → p 상한 15, burn_interval 0.5.
func _t2_burn_cap_and_tier() -> void:
	print("[2 burn cap / tier]")
	var h := FakeHost.new()
	var s := StatusComponent.new(h)
	s.apply(Enums.Keyword.BURN, 50, 50)
	check(s.get_potency(Enums.Keyword.BURN) == 10 and s.get_count(Enums.Keyword.BURN) == 10, "base cap p=10 c=10 (got p=%d c=%d)" % [s.get_potency(Enums.Keyword.BURN), s.get_count(Enums.Keyword.BURN)])
	var h2 := FakeHost.new()
	var s2 := StatusComponent.new(h2)
	var foe := TeamSynergy.neutral(1)
	foe.kw_tier[Enums.Keyword.BURN] = 2
	s2.foe_ctx = foe
	s2.apply(Enums.Keyword.BURN, 50, 50)
	check(s2.get_potency(Enums.Keyword.BURN) == 15, "BURN T2 p cap 15 (got %d)" % s2.get_potency(Enums.Keyword.BURN))
	check(_near(foe.burn_interval(), 0.5), "BURN T2 burn_interval == 0.5")
	s2.tick(0.5)
	check(h2.dmg_log.size() == 1, "BURN T2 ticks every 0.5s")
	check(_near(float(h2.dmg_log[0][0]), 15.0), "BURN T2 tick = p15 x 1.0 = 15.0 (got %s)" % str(h2.dmg_log))


# 3. src 성급 3 → scale 2.0, 틱 피해 2×p. 보스 호스트 → ×0.5.
func _t3_burn_scale_and_boss() -> void:
	print("[3 burn scale / boss]")
	var src := FakeHost.new()
	src.star = 3
	var h := FakeHost.new()
	var s := StatusComponent.new(h)
	s.apply(Enums.Keyword.BURN, 3, 2, src)
	s.tick(1.0)
	check(h.dmg_log.size() == 1 and _near(float(h.dmg_log[0][0]), 6.0), "3-star source -> scale 2.0, tick 6.0 (got %s)" % str(h.dmg_log))
	var hb := FakeHost.new()
	hb.data.unit_id = "boss_nchromer"
	var sb := StatusComponent.new(hb)
	sb.apply(Enums.Keyword.BURN, 3, 2, src)
	sb.tick(1.0)
	check(hb.dmg_log.size() == 1 and _near(float(hb.dmg_log[0][0]), 3.0), "boss host -> x0.5 (6.0 -> 3.0) (got %s)" % str(hb.dmg_log))


# 4. on_action(3) 출혈 p5 → 피해 18.0(5×1.2×3), c −3; T3이면 c −2.
func _t4_bleed_on_action() -> void:
	print("[4 bleed on_action]")
	var h := FakeHost.new()
	var s := StatusComponent.new(h)
	s.apply(Enums.Keyword.BLEED, 5, 5)
	s.on_action(3)
	check(h.dmg_log.size() == 1 and _near(float(h.dmg_log[0][0]), 18.0), "bleed p5 x3 procs = 18.0 (got %s)" % str(h.dmg_log))
	check(s.get_count(Enums.Keyword.BLEED) == 2, "bleed c -3 (5 -> 2)")
	var h3 := FakeHost.new()
	var s3 := StatusComponent.new(h3)
	var foe := TeamSynergy.neutral(1)
	foe.kw_tier[Enums.Keyword.BLEED] = 3
	s3.foe_ctx = foe
	s3.apply(Enums.Keyword.BLEED, 5, 5)
	s3.on_action(3)
	check(s3.get_count(Enums.Keyword.BLEED) == 3, "bleed T3 (red feast) c -2 per 3 procs (5 -> 3)")
	check(h3.dmg_log.size() == 1 and _near(float(h3.dmg_log[0][0]), 22.5), "bleed T3 damage x1.25 = 22.5 (got %s)" % str(h3.dmg_log))


# 5. on_coin_received(a, 7) ×3 → 파열 3회 발동, c −1; seq 8 → c −1 추가.
func _t5_rupture_per_coin() -> void:
	print("[5 rupture per coin]")
	var h := FakeHost.new()
	var s := StatusComponent.new(h)
	var a := FakeHost.new()
	s.apply(Enums.Keyword.RUPTURE, 3, 5)
	s.on_coin_received(a, 7)
	s.on_coin_received(a, 7)
	s.on_coin_received(a, 7)
	var n := h.dmg_kinds(Enums.Keyword.RUPTURE)
	check(n == 3, "rupture fires on each coin (3 times, got %d)" % n)
	check(s.get_count(Enums.Keyword.RUPTURE) == 4, "rupture c -1 per action seq (5 -> 4)")
	s.on_coin_received(a, 8)
	check(s.get_count(Enums.Keyword.RUPTURE) == 3, "new action seq consumes c again (4 -> 3)")
	check(_near(float(h.dmg_log[0][0]), 1.5), "rupture damage p3 x0.5 = 1.5 (got %s)" % str(h.dmg_log[0]))


# 6. 침잠 p4, SP 0 → SP −2, 마나 −2; SP −45 → 우울 4.0, SP 변화 없음.
func _t6_sinking() -> void:
	print("[6 sinking]")
	var h := FakeHost.new()
	var s := StatusComponent.new(h)
	var a := FakeHost.new()
	s.apply(Enums.Keyword.SINKING, 4, 3)
	s.on_coin_received(a, 1)
	check(h.sp == -2, "sinking above threshold: SP -ceil(4/2)=-2 (got %d)" % h.sp)
	check(_near(h.mana, 8.0), "sinking mana -2 (10 -> 8, got %.1f)" % h.mana)
	check(h.dmg_log.is_empty(), "sinking above threshold deals no damage")
	check(s.get_count(Enums.Keyword.SINKING) == 2, "sinking c -1 per action")
	s.on_coin_received(a, 1)
	check(s.get_count(Enums.Keyword.SINKING) == 2 and h.sp == -2, "sinking once per action seq (no second activation)")
	var hd := FakeHost.new()
	hd.sp = -45
	var sd := StatusComponent.new(hd)
	sd.apply(Enums.Keyword.SINKING, 4, 3)
	sd.on_coin_received(a, 2)
	check(hd.dmg_log.size() == 1 and _near(float(hd.dmg_log[0][0]), 4.0), "SP <= -45: 우울 4.0 (got %s)" % str(hd.dmg_log))
	check(hd.sp == -45, "SP unchanged when depressed")


# 7. tremor_burst p10 → HP 15.0, 게이지 +0.30, c −1; 게이지 ≥1 → stun 1회 호출.
func _t7_tremor_burst() -> void:
	print("[7 tremor burst]")
	var h := FakeHost.new()
	var s := StatusComponent.new(h)
	s.apply(Enums.Keyword.TREMOR, 10, 3)
	s.tremor_burst(null)
	check(h.dmg_log.size() == 1 and _near(float(h.dmg_log[0][0]), 15.0), "tremor burst p10 -> 15.0 (got %s)" % str(h.dmg_log))
	check(_near(h.gauge, 0.30), "tremor gauge +0.30 (got %.3f)" % h.gauge)
	check(s.get_count(Enums.Keyword.TREMOR) == 2, "tremor burst c -1 (3 -> 2)")
	check(s.get_potency(Enums.Keyword.TREMOR) == 10, "tremor potency kept after burst")
	var hg := FakeHost.new()
	hg.gauge = 0.8
	var sg := StatusComponent.new(hg)
	sg.apply(Enums.Keyword.TREMOR, 10, 3)
	sg.tremor_burst(null)
	check(hg.stun_calls == 1, "gauge reaching 1.0 -> host stun called once (got %d)" % hg.stun_calls)


# 8. 호흡 p5 → crit_bonus_pct 20.0, on_crit 후 c −1. consume_charge(10) (스택 7) → 7, 스택 0.
func _t8_poise_and_charge() -> void:
	print("[8 poise / charge]")
	var h := FakeHost.new()
	var s := StatusComponent.new(h)
	s.apply(Enums.Keyword.POISE, 5, 3)
	check(_near(s.crit_bonus_pct(), 20.0), "poise p5 -> crit bonus 20.0 (got %.2f)" % s.crit_bonus_pct())
	s.on_crit()
	check(s.get_count(Enums.Keyword.POISE) == 2, "crit consumes poise c -1 (3 -> 2)")
	s.apply(Enums.Keyword.CHARGE, 7, 0)
	var used := s.consume_charge(10)
	check(used == 7, "consume_charge(10) with stack 7 returns 7 (got %d)" % used)
	check(s.charge() == 0 and not s.has(Enums.Keyword.CHARGE), "charge stack 0 after consume")


# 9. take_damage 내부에서 다시 apply/tick/on_coin_received가 호출돼도 무한 재귀 없음.
func _t9_reentrancy() -> void:
	print("[9 reentrancy guard]")
	var h := FakeHost.new()
	var s := StatusComponent.new(h)
	var a := FakeHost.new()
	var ran := [false]
	s.apply(Enums.Keyword.BURN, 3, 2)
	h.hook = func() -> void:
		ran[0] = true
		s.apply(Enums.Keyword.BURN, 1, 1)
		s.tick(1.0)
		s.on_coin_received(a, 9)
		s.on_action(1)
	s.tick(1.0)
	check(ran[0], "re-entrant hook executed inside take_damage")
	check(h.dmg_log.size() == 1, "nested tick skipped by guard (damage events = 1, got %d)" % h.dmg_log.size())
	check(s.get_count(Enums.Keyword.BURN) == 2, "hook's re-apply merged (c = 1 after tick + 1 = 2, got %d)" % s.get_count(Enums.Keyword.BURN))


# 10. 추가: 파열 상한, 시너지 끔(중립) 기본값, snapshot, 원소 제거 규칙.
func _t10_extras() -> void:
	print("[10 extras]")
	var h := FakeHost.new()
	var s := StatusComponent.new(h)
	s.apply(Enums.Keyword.RUPTURE, 50, 50)
	check(s.get_potency(Enums.Keyword.RUPTURE) == 8 and s.get_count(Enums.Keyword.RUPTURE) == 12, "rupture caps p8 c12 (got p=%d c=%d)" % [s.get_potency(Enums.Keyword.RUPTURE), s.get_count(Enums.Keyword.RUPTURE)])
	s.apply(Enums.Keyword.BURN, 0, 3)
	check(not s.has(Enums.Keyword.BURN), "apply with p=0 creates no entry")
	var snap := s.snapshot()
	check(snap.has(Enums.Keyword.RUPTURE) and int(snap[Enums.Keyword.RUPTURE]["p"]) == 8, "snapshot holds p/c/scale")
	s.consume(Enums.Keyword.RUPTURE, 12)
	check(not s.has(Enums.Keyword.RUPTURE), "consume to zero removes entry")
	s.apply(Enums.Keyword.POISE, 2, 1)
	s.apply(Enums.Keyword.POISE, 9, 0)
	check(s.get_potency(Enums.Keyword.POISE) == 10 and s.get_count(Enums.Keyword.POISE) == 1, "poise potency cap 10 (T0), c unchanged by p-only apply")
	s.clear_all()
	check(s.entries.is_empty(), "clear_all empties entries")
