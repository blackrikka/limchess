extends Node
## WP-C 시너지 런타임 · 보드 수용 테스트 (KEYWORD_DESIGN §10.2).
## 실행: godot --headless --path /home/user/limchess res://scripts/dev/test_synergy.tscn
## 종료 코드: 실패가 없으면 0, 있으면 1.

var _passes := 0
var _fails := 0


## build_team 단위 테스트용 최소 멤버(data / team / alive / cell).
class FakeMember extends RefCounted:
	var data: UnitData = null
	var team := 0
	var alive := true
	var cell := Vector2i.ZERO

	func _init(d: UnitData, t: int = 0) -> void:
		data = d
		team = t


func _ready() -> void:
	call_deferred("_run")


func check(cond: bool, msg: String) -> void:
	if cond:
		_passes += 1
		print("  PASS  %s" % msg)
	else:
		_fails += 1
		print("  FAIL  %s" % msg)


func _near(a: float, b: float, tol: float = 0.01) -> bool:
	return absf(a - b) <= tol


func _run() -> void:
	await get_tree().process_frame
	print("== test_synergy start")
	var saved_floor: int = GameState.floor_index
	GameState.floor_index = 1
	_t1_build_team_counts()
	_t2_force_and_disable()
	_t3_ember_spread()
	_t4_wship_teleport()
	_t5_zwei_taunt_and_shield()
	_t6_zwei_regrant()
	_t7_clock_tiers()
	_t8_enemy_kw_cap()
	_t9_liu_adjacency()
	_t10_charge_opening()
	_t11_lamancha_kill_mana()
	_t12_blood_feast()
	_t13_damage_report()
	GameState.floor_index = saved_floor
	print("== result: %d passed, %d failed" % [_passes, _fails])
	get_tree().quit(1 if _fails > 0 else 0)


# ---------------------------------------------------------------- 헬퍼

func _entry(uid: String, cell: Vector2i, star: int = 1) -> Dictionary:
	return {"unit_id": uid, "star": star, "gifts": [], "cell": cell}


## 전투 보드를 만들어 start한다. 호출자는 끝나면 board.free()로 정리한다.
func _board(player: Array, enemy: Array, mods: Dictionary) -> BattleBoard:
	var b := BattleBoard.new()
	add_child(b)
	b.start(player, enemy, mods)
	return b


func _find(b: BattleBoard, uid: String, team: int) -> Unit:
	for u in b.units:
		if is_instance_valid(u) and u.data.unit_id == uid and u.team == team:
			return u
	return null


## 아군 구역(x 0..3) 셀을 순서대로 n개.
func _zone_cells(n: int, team: int) -> Array:
	var out: Array = []
	var x0 := 0 if team == 0 else 4
	for x in range(x0, x0 + 4):
		for y in range(4):
			if out.size() < n:
				out.append(Vector2i(x, y))
	return out


func _ids_to_setup(ids: Array, team: int) -> Array:
	var cells := _zone_cells(ids.size(), team)
	var out: Array = []
	for i in ids.size():
		out.append(_entry(String(ids[i]), cells[i]))
	return out


func _udata(uid: String) -> UnitData:
	return DataRegistry.get_unit(uid)


# ---------------------------------------------------------------- 1. build_team 집계

func _t1_build_team_counts() -> void:
	print("[1 build_team counts]")
	var burn4: Array = []
	for uid in ["lcb_meursault", "liu_gregor", "liu_ishmael", "liu_roja"]:
		burn4.append(FakeMember.new(_udata(uid), 0))
	var ctx := SynergyEffects.build_team(burn4, 0)
	check(ctx.kw(Enums.Keyword.BURN) == 2, "4 distinct BURN units -> BURN tier 2 (got %d)" % ctx.kw(Enums.Keyword.BURN))
	check(ctx.theme(Enums.ThemeTag.LIU) == 2, "3 LIU units -> LIU theme tier 2 (got %d)" % ctx.theme(Enums.ThemeTag.LIU))

	var dup: Array = []
	for i in 3:
		dup.append(FakeMember.new(_udata("liu_gregor"), 0))
	var dctx := SynergyEffects.build_team(dup, 0)
	check(dctx.kw(Enums.Keyword.BURN) == 0, "3 copies of the same unit id count once (BURN tier 0, got %d)" % dctx.kw(Enums.Keyword.BURN))
	check(dctx.theme(Enums.ThemeTag.LIU) == 0, "duplicate ids do not reach LIU T1")

	var lcb2: Array = [FakeMember.new(_udata("lcb_meursault"), 0), FakeMember.new(_udata("lcb_donquixote"), 0)]
	check(SynergyEffects.build_team(lcb2, 0).lcb_tier == 1, "2 LCB units -> lcb_tier 1")

	var sinners9: Array = []
	for uid in ["lcb_meursault", "lcb_donquixote", "lcb_heathcliff", "liu_gregor", "liu_ishmael", "liu_roja",
			"otis_barber", "w_faust", "w_ryoshu", "gregor_priest"]:
		sinners9.append(FakeMember.new(_udata(uid), 0))
	check(SynergyEffects.build_team(sinners9, 0).clock_tier == 2, "9 distinct sinners (+1 duplicate GREGOR) -> clock tier 2")
	check(SynergyEffects.build_team(sinners9.slice(0, 5), 0).clock_tier == 0, "5 sinners -> no clock tier")
	check(SynergyEffects.tier_of(2) == 1 and SynergyEffects.tier_of(4) == 2 and SynergyEffects.tier_of(6) == 3,
		"tier_of maps 2/4/6 -> 1/2/3")


# ---------------------------------------------------------------- 2. force / disable

func _t2_force_and_disable() -> void:
	print("[2 synergy_force / synergy_disable]")
	var mods := {"synergy_force": {0: {"kw": {Enums.Keyword.RUPTURE: 3}}, 1: "none"}}
	var b := _board([_entry("lcb_gregor", Vector2i(0, 0))], [_entry("monster_thug", Vector2i(5, 1))], mods)
	var pu := _find(b, "lcb_gregor", 0)
	var eu := _find(b, "monster_thug", 1)
	check(pu.syn.kw(Enums.Keyword.RUPTURE) == 3, "synergy_force {0:{kw:{RUPTURE:3}}} -> RUPTURE T3")
	check(pu.syn.p_cap(Enums.Keyword.RUPTURE) == 15, "forced RUPTURE T3 -> p cap 15")
	check(eu.syn.kw(Enums.Keyword.RUPTURE) == 0 and eu.syn.theme(Enums.ThemeTag.LIU) == 0, "\"none\" team gets neutral synergy")
	check(eu.status.foe_ctx.kw(Enums.Keyword.RUPTURE) == 3, "enemy status.foe_ctx points at the player team context")
	b.free()

	var disable_team := [
		_entry("liu_gregor", Vector2i(0, 0)), _entry("liu_ishmael", Vector2i(0, 1)), _entry("liu_roja", Vector2i(0, 2)),
		_entry("lcb_meursault", Vector2i(1, 0)), _entry("lcb_donquixote", Vector2i(1, 1)), _entry("lcb_heathcliff", Vector2i(1, 2)),
		_entry("otis_barber", Vector2i(2, 0)), _entry("w_faust", Vector2i(2, 1)), _entry("w_ryoshu", Vector2i(2, 2)),
	]
	var b2 := _board(disable_team, [_entry("monster_thug", Vector2i(6, 1))], {"synergy_disable": true})
	var lg := _find(b2, "liu_gregor", 0)
	var clean := true
	for k in [1, 2, 3, 4, 5, 6, 7]:
		if lg.syn.kw(k) != 0:
			clean = false
	check(clean and lg.syn.clock_tier == 0 and lg.syn.lcb_tier == 0, "synergy_disable -> every keyword/clock/LCB tier 0")
	check(lg.syn.theme(Enums.ThemeTag.LIU) == 0 and lg.syn.theme(Enums.ThemeTag.WSHIP) == 0, "synergy_disable -> theme tiers 0")
	check(_near(lg.max_hp, 700.0, 0.01) and lg.sp == 0, "synergy_disable -> no clock HP/SP bonus (max_hp %.1f)" % lg.max_hp)
	check(_near(lg.atk_mult, 1.0, 0.001), "synergy_disable -> no LIU ATK buff")
	b2.free()


# ---------------------------------------------------------------- 3. 화상 T3 잿불 전이

func _t3_ember_spread() -> void:
	print("[3 burn T3 ember spread]")
	var mods := {"synergy_force": {0: {"kw": {Enums.Keyword.BURN: 3}}, 1: "none"}}
	var ps := [_entry("lcb_meursault", Vector2i(2, 1))]
	var es := [
		_entry("monster_thug", Vector2i(5, 1)),
		_entry("monster_hound", Vector2i(6, 1)),
		_entry("monster_thug", Vector2i(5, 2)),
	]
	var b := _board(ps, es, mods)
	var killer := _find(b, "lcb_meursault", 0)
	var dead := _find(b, "monster_thug", 1)
	# 잔여 적: (6,1) 과 (5,2) 는 사망 유닛 (5,1) 의 인접 적.
	var n1 := b.grid.unit_at(Vector2i(6, 1))
	var n2 := b.grid.unit_at(Vector2i(5, 2))
	dead.status.apply(Enums.Keyword.BURN, 4, 3, killer)
	var snap: Dictionary = dead.status.snapshot()
	var bs: Dictionary = snap[Enums.Keyword.BURN]
	var expect := minf(float(int(bs["p"]) * int(bs["c"])) * 0.5 * float(bs["scale"]), 120.0 * float(bs["scale"]))
	var hp1 := float(n1.hp)
	var hp2 := float(n2.hp)
	dead.alive = false
	b.on_unit_died(dead, killer, snap)
	check(hp1 == float(n1.hp) and hp2 == float(n2.hp), "ember spread is deferred until the queue flushes")
	b.flush_effects()
	check(_near(hp1 - float(n1.hp), expect, 0.05), "adjacent enemy 1 takes ember damage %.2f (got %.2f)" % [expect, hp1 - float(n1.hp)])
	check(_near(hp2 - float(n2.hp), expect, 0.05), "adjacent enemy 2 takes ember damage %.2f (got %.2f)" % [expect, hp2 - float(n2.hp)])
	check(n1.status.has(Enums.Keyword.BURN) and n2.status.has(Enums.Keyword.BURN), "both adjacent enemies receive BURN")
	var hp1b := float(n1.hp)
	b.flush_effects()
	check(float(n1.hp) == hp1b, "ember spread fires once per corpse (queue drained)")
	b.free()


# ---------------------------------------------------------------- 4. W사 T2 순간이동

func _t4_wship_teleport() -> void:
	print("[4 W-ship T2 teleport]")
	var mods := {}
	var ps := [
		_entry("w_faust", Vector2i(2, 1)),
		_entry("w_ryoshu", Vector2i(1, 0)),
		_entry("w_donquixote", Vector2i(1, 2)),
	]
	var es := [_entry("monster_thug", Vector2i(5, 1)), _entry("monster_hound", Vector2i(6, 2))]
	var b := _board(ps, es, mods)
	var killer := _find(b, "w_faust", 0)
	var dead := _find(b, "monster_thug", 1)
	check(_near(killer.skill_power_mult, 1.30, 0.001), "W사 T2 skill_power_mult 1.30 (got %.2f)" % killer.skill_power_mult)
	var charge_before := killer.status.get_potency(Enums.Keyword.CHARGE)
	var snap: Dictionary = dead.status.snapshot()
	dead.alive = false
	b.on_unit_died(dead, killer, snap)
	b.flush_effects()
	var c: Vector2i = killer.cell
	check(c.x >= 4 and c.x <= 7, "killer teleported into enemy backline zone (cell %s)" % str(c))
	check(b.grid.units_at(c).size() == 1 and b.grid.units_at(c)[0] == killer, "teleport target cell is free (only killer there)")
	# 3 W units carry CHARGE (T1 opening 5 each), so the kill adds +5 on top of the opening stack.
	check(killer.status.get_potency(Enums.Keyword.CHARGE) == charge_before + 5,
		"W사 T2 teleport grants charge +5 (before %d, after %d)" % [charge_before, killer.status.get_potency(Enums.Keyword.CHARGE)])
	check(not b.teleport_to_backline(killer), "no re-teleport within the 3s cooldown")
	b.tick_synergy(3.0)
	check(b.teleport_to_backline(killer), "teleport allowed again once the 3s cooldown has elapsed")
	b.free()


# ---------------------------------------------------------------- 5. 츠바이 도발 · 개막 보호막

func _t5_zwei_taunt_and_shield() -> void:
	print("[5 zwei taunt + opening shield]")
	var mods := {"synergy_force": {0: "none", 1: {"theme": {Enums.ThemeTag.ZWEI: 1}}}}
	var ps := [_entry("lcb_meursault", Vector2i(3, 1))]
	var es := [_entry("monster_thug", Vector2i(4, 1)), _entry("zwei_gregor", Vector2i(5, 1))]
	var b := _board(ps, es, mods)
	var me := _find(b, "lcb_meursault", 0)
	var zwei := _find(b, "zwei_gregor", 1)
	check(zwei.syn.theme(Enums.ThemeTag.ZWEI) == 1, "forced ZWEI T1 on enemy team")
	check(b.find_nearest_enemy(me) == zwei, "zwei at distance 2 taunts when nearest enemy is within 1 step")
	check(_near(zwei.shield, zwei.max_hp * 0.15, 0.05), "ZWEI T1 opening shield = 15%% max HP (got %.1f / %.1f)" % [zwei.shield, zwei.max_hp])
	b.free()

	# 거리 차가 1을 넘으면 도발 없음: 츠바이를 (6,1)(거리 3)로 옮긴다.
	var b2 := _board(ps, [_entry("monster_thug", Vector2i(4, 1)), _entry("zwei_gregor", Vector2i(6, 1))], mods)
	var me2 := _find(b2, "lcb_meursault", 0)
	var zwei2 := _find(b2, "zwei_gregor", 1)
	var mon2 := _find(b2, "monster_thug", 1)
	check(b2.find_nearest_enemy(me2) == mon2 and zwei2 != mon2, "zwei beyond distance 2 does not taunt")
	b2.free()


# ---------------------------------------------------------------- 6. 츠바이 T2 재부여

func _t6_zwei_regrant() -> void:
	print("[6 zwei T2 regrant below 40% HP]")
	var mods := {"synergy_force": {0: "none", 1: {"theme": {Enums.ThemeTag.ZWEI: 2}}}}
	var b := _board([_entry("lcb_meursault", Vector2i(3, 1))], [_entry("zwei_gregor", Vector2i(5, 1))], mods)
	var zwei := _find(b, "zwei_gregor", 1)
	zwei.shield = 0.0
	zwei.hp = zwei.max_hp * 0.5
	b.tick_synergy(0.0)
	check(zwei.shield == 0.0, "no regrant above 40% HP")
	zwei.hp = zwei.max_hp * 0.3
	b.tick_synergy(0.0)
	check(_near(zwei.shield, zwei.max_hp * 0.15, 0.05), "regrant 15%% shield on first drop below 40%% (got %.1f)" % zwei.shield)
	zwei.shield = 0.0
	b.tick_synergy(0.0)
	check(zwei.shield == 0.0, "regrant happens only once per unit")
	b.free()


# ---------------------------------------------------------------- 7. 단테의 시계 공명

func _t7_clock_tiers() -> void:
	print("[7 dante clock tiers]")
	var six := ["lcb_meursault", "lcb_donquixote", "lcb_heathcliff", "liu_gregor", "liu_ishmael", "liu_roja"]
	var b := _board(_ids_to_setup(six, 0), [_entry("monster_thug", Vector2i(6, 1))], {})
	var lg := _find(b, "liu_gregor", 0)
	check(_near(lg.max_hp, 700.0 * 1.08, 0.05), "clock T1 (6 sinners): liu_gregor max_hp x1.08 (got %.2f)" % lg.max_hp)
	check(lg.sp == 5, "clock T1 opening SP +5 (got %d)" % lg.sp)
	b.free()

	var nine := six + ["otis_barber", "w_faust", "w_ryoshu"]
	var b2 := _board(_ids_to_setup(nine, 0), [_entry("monster_thug", Vector2i(6, 1))], {})
	var lg2 := _find(b2, "liu_gregor", 0)
	check(_near(lg2.max_hp, 700.0 * 1.15, 0.05), "clock T2 (9 sinners): max_hp x1.15 (got %.2f)" % lg2.max_hp)
	check(lg2.sp == 15 and _near(lg2.mana, 20.0, 0.01), "clock T2 opening SP +15, mana +20 (sp %d mana %.1f)" % [lg2.sp, lg2.mana])
	b2.free()


# ---------------------------------------------------------------- 8. 적 키워드 단계 상한

func _t8_enemy_kw_cap() -> void:
	print("[8 enemy kw tier cap]")
	var burn6 := ["monster_firefist_survivor_gregor", "monster_lce_ego_aedd_gregor", "lcb_meursault",
		"liu_gregor", "liu_ishmael", "liu_roja"]
	var player := [_entry("lcb_donquixote", Vector2i(0, 0))]
	var enemy := _ids_to_setup(burn6, 1)
	var b := _board(player, enemy, {})
	check(_find(b, "liu_roja", 1).syn.kw(Enums.Keyword.BURN) == 2, "floor 1: enemy BURN tier capped at 2 (default)")
	check(_find(b, "lcb_donquixote", 0).status.foe_ctx.kw(Enums.Keyword.BURN) == 2,
		"player statuses read the capped enemy BURN tier via foe_ctx")
	b.free()

	var b2 := _board(player, enemy, {"enemy_kw_tier_cap": 3})
	check(_find(b2, "liu_roja", 1).syn.kw(Enums.Keyword.BURN) == 3, "modifiers enemy_kw_tier_cap 3 overrides the floor default")
	b2.free()

	GameState.floor_index = 2
	var b3 := _board(player, enemy, {})
	check(_find(b3, "liu_roja", 1).syn.kw(Enums.Keyword.BURN) == 3, "floor 2+: no default enemy cap")
	b3.free()
	GameState.floor_index = 1


# ---------------------------------------------------------------- 9. 리우 인접 ATK

func _t9_liu_adjacency() -> void:
	print("[9 liu adjacency ATK]")
	var ps := [
		_entry("liu_gregor", Vector2i(1, 1)),
		_entry("liu_ishmael", Vector2i(1, 3)),
		_entry("liu_roja", Vector2i(3, 0)),
		_entry("lcb_meursault", Vector2i(2, 1)),
	]
	var b := _board(ps, [_entry("monster_thug", Vector2i(6, 1))], {})
	var m := _find(b, "lcb_meursault", 0)
	var ish := _find(b, "liu_ishmael", 0)
	check(_near(m.atk_mult, 1.20, 0.001), "LIU T2: adjacent ally ATK x1.20, applied once (got %.3f)" % m.atk_mult)
	check(_near(ish.atk_mult, 1.0, 0.001), "non-adjacent LIU ally not buffed")
	# 리우 T2 평타 앞면 코인 화상: 인접 아군(meursault)이 앞면 적중 → 화상 p1·c1(+T1 p보너스), 뒷면 → 없음.
	var tgt := _find(b, "monster_thug", 1)
	SynergyEffects.after_basic_coin(m, tgt, false)
	check(not tgt.status.has(Enums.Keyword.BURN), "LIU T2 basic burn: tails applies nothing")
	SynergyEffects.after_basic_coin(m, tgt, true)
	# 화상 T2(BURN 유닛 4명) 부여 보너스 c+1 포함: 기본 c1 → 2.
	check(tgt.status.has(Enums.Keyword.BURN) and tgt.status.get_count(Enums.Keyword.BURN) == 2,
		"LIU T2 basic burn: heads applies BURN c1 (+1 BURN T2 bonus) from an adjacent LIU-linked ally (c %d)" % tgt.status.get_count(Enums.Keyword.BURN))
	var c_before := tgt.status.get_count(Enums.Keyword.BURN)
	SynergyEffects.after_basic_coin(ish, tgt, true)
	check(tgt.status.get_count(Enums.Keyword.BURN) == c_before, "LIU T2 basic burn: non-adjacent attacker applies nothing")
	b.free()


# ---------------------------------------------------------------- 10. 충전 개막 충전

func _t10_charge_opening() -> void:
	print("[10 charge opening]")
	var b := _board([_entry("lcb_heathcliff", Vector2i(0, 0)), _entry("w_faust", Vector2i(0, 1))],
		[_entry("monster_thug", Vector2i(6, 1))], {})
	var h := _find(b, "lcb_heathcliff", 0)
	check(h.status.get_potency(Enums.Keyword.CHARGE) == 5, "CHARGE T1 opening charge 5 (got %d)" % h.status.get_potency(Enums.Keyword.CHARGE))
	b.free()

	var b2 := _board([_entry("lcb_heathcliff", Vector2i(0, 0))], [_entry("monster_thug", Vector2i(6, 1))],
		{"synergy_force": {0: {"kw": {Enums.Keyword.CHARGE: 3}}, 1: "none"}})
	var h2 := _find(b2, "lcb_heathcliff", 0)
	check(h2.status.get_potency(Enums.Keyword.CHARGE) == 10, "CHARGE T3 opening charge 10 (got %d)" % h2.status.get_potency(Enums.Keyword.CHARGE))
	b2.free()


# ---------------------------------------------------------------- 11. 라 만차 처치 마나

func _t11_lamancha_kill_mana() -> void:
	print("[11 la mancha kill mana]")
	var ps := [
		_entry("otis_barber", Vector2i(0, 0)),
		_entry("gregor_priest", Vector2i(0, 1)),
		_entry("lcb_meursault", Vector2i(0, 2)),
	]
	var es := [_entry("monster_thug", Vector2i(5, 1)), _entry("monster_hound", Vector2i(6, 2))]
	var b := _board(ps, es, {})
	var otis := _find(b, "otis_barber", 0)
	var priest := _find(b, "gregor_priest", 0)
	var mea := _find(b, "lcb_meursault", 0)
	var e := _find(b, "monster_thug", 1)
	e.status.apply(Enums.Keyword.BLEED, 3, 2, otis)
	var snap: Dictionary = e.status.snapshot()
	e.alive = false
	b.on_unit_died(e, otis, snap)
	check(_near(otis.mana, 15.0) and _near(priest.mana, 15.0) and _near(mea.mana, 15.0),
		"LA T1: bleeding enemy death -> whole team +15 mana (%.1f %.1f %.1f)" % [otis.mana, priest.mana, mea.mana])
	var h := _find(b, "monster_hound", 1)
	h.alive = false
	b.on_unit_died(h, otis, {})
	check(_near(otis.mana, 15.0), "no bleed on the corpse -> no mana bonus")
	b.free()


# ---------------------------------------------------------------- 12. 혈찬 (LA T2)

func _t12_blood_feast() -> void:
	print("[12 la mancha T2 blood feast]")
	var ps := [
		_entry("otis_barber", Vector2i(0, 0)),
		_entry("gregor_priest", Vector2i(0, 1)),
		_entry("roja_princess", Vector2i(0, 2)),
	]
	var b := _board(ps, [_entry("monster_thug", Vector2i(5, 1))], {})
	var otis := _find(b, "otis_barber", 0)
	var priest := _find(b, "gregor_priest", 0)
	var e := _find(b, "monster_thug", 1)
	priest.hp = 500.0
	e.status.apply(Enums.Keyword.BLEED, 10, 5, otis)
	var before := float(priest.hp)
	e.status.on_action(1)
	# 출혈 피해 = 10 × 1.2(procs 1) × 1.25(상대 팀 출혈 T1: 출혈 유닛 3명) = 15 → 25% = 3.75 회복, HP 비율 최저 아군(gregor_priest).
	var expect := 10.0 * 1.2 * 1.25 * 0.25
	check(_near(float(priest.hp) - before, expect, 0.05), "LA T2 blood feast heals 25%% of bleed dmg to lowest-HP LA ally (+%.2f, expect %.2f)" % [float(priest.hp) - before, expect])
	b.free()


# ---------------------------------------------------------------- 13. damage_report

func _t13_damage_report() -> void:
	print("[13 damage_report]")
	var b := _board([_entry("lcb_meursault", Vector2i(0, 0))], [_entry("monster_thug", Vector2i(5, 1))], {})
	var rep := b.damage_report()
	check(rep.has(0) and rep.has(1) and rep[0].has("direct") and rep[1].has("direct"), "damage_report has per-team direct entries")
	var m := _find(b, "lcb_meursault", 0)
	var d = m.get("dealt")
	if d is Dictionary:
		d[Enums.Keyword.BURN] = 3.0
		d["direct"] = 4.0
		var rep2 := b.damage_report()
		check(_near(float(rep2[0]["direct"]), 4.0) and _near(float(rep2[0][Enums.Keyword.BURN]), 3.0),
			"damage_report sums each unit's dealt map by team (direct 4, burn 3)")
	else:
		print("  SKIP  dealt map not present yet (WP-B)")
	b.free()
