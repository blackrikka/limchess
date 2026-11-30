class_name SynergyEffects
extends RefCounted
## 전투 시너지 런타임 (KEYWORD_DESIGN §4·§5·§10.0, WP-C).
## - build_team: 팀의 고유 unit_id를 세어 키워드·테마·LCB·단테의 시계 공명 단계(TeamSynergy)를 만든다.
##   modifiers의 synergy_force(팀별 강제 단계) / synergy_disable / enemy_kw_tier_cap 을 반영한다.
## - apply_battle_start: 팀 컨텍스트를 유닛(syn, status.foe_ctx, status.own_ctx)에 주입하고 개막 효과를 건다.
## - on_unit_died: 사망 훅(라 만차 마나, 워더링 SP·마나, 화상 T3 잿불 전이 큐, W사 T2 순간이동 큐).
## - 전투 중 WP-B가 호출하는 훅: after_basic_coin (리우 T2). 충전 T2 보호막·마나 ×1.2는 Unit에서 처리한다.
## 흑수(HEUKSU)·검계(GEOMGYE)는 단계만 계산하고 효과는 TODO로 남긴다.
## 혈찬(라 만차 T2)과 진동 광역 등 board 이벤트는 BattleBoard가 연결한다.

## 개막 보호막은 전투 내내 유지(깨질 때까지). Unit.add_shield의 dur로 넘긴다.
const OPENING_SHIELD_DUR := 999.0
## 화상 T3 잿불 전이 피해 상한(×scale).
const BURN_SPREAD_CAP := 120.0
## 츠바이 T2: HP 이 비율 미만 첫 진입 시 보호막 재부여.
const ZWEI_REGRANT_HP := 0.4
const ZWEI_REGRANT_RATIO := 0.15
## 1층 적 키워드 단계 상한. 사용자 확정 기본값 2(설계서 초안 1을 대체). modifiers["enemy_kw_tier_cap"]가 있으면 그 값을 우선한다.
const ENEMY_FLOOR1_KW_CAP := 2
const BLOOD_FEAST_RATIO := 0.25
const WSHIP_KILL_CHARGE := 5


## 키워드·LCB 단계: 2/4/6명 → T1/T2/T3.
static func tier_of(n: int) -> int:
	if n >= 6:
		return 3
	if n >= 4:
		return 2
	if n >= 2:
		return 1
	return 0


## 테마 단계: 2/3명 → T1/T2.
static func theme_tier_of(n: int) -> int:
	if n >= 3:
		return 2
	if n >= 2:
		return 1
	return 0


## 단테의 시계 공명: 서로 다른 수감자 6명 → T1, 9명 → T2.
static func clock_tier_of(n: int) -> int:
	if n >= 9:
		return 2
	if n >= 6:
		return 1
	return 0


## 살아있고 데이터가 있는 유닛인가.
static func is_live(u) -> bool:
	return u != null and is_instance_valid(u) and bool(u.get("alive")) and u.get("data") != null


# ---------------------------------------------------------------- 팀 컨텍스트 생성

## members: 팀 유닛 배열(Unit 또는 data·alive·team·cell을 가진 더블). force: null | "none" | Dictionary.
## force Dictionary = {"kw": {Keyword: tier}, "theme": {ThemeTag: tier}, "lcb": int, "clock": int}.
## 강제 지정 시 해당 팀의 단계는 전부 force 값으로 대체된다(지정하지 않은 항목은 0).
static func build_team(members: Array, team: int, force = null) -> TeamSynergy:
	if force is String and String(force) == "none":
		return TeamSynergy.neutral(team)
	if force is Dictionary:
		return _forced_team(force, team)
	var ctx := TeamSynergy.neutral(team)
	var live: Array = []
	for u in members:
		if is_live(u):
			live.append(u)
	for kw in range(1, 8):
		ctx.kw_tier[kw] = tier_of(_count_kw(live, kw))
	for th in range(1, 8):
		ctx.theme_tier[th] = theme_tier_of(_count_theme(live, th))
	ctx.lcb_tier = tier_of(_count_lcb(live))
	ctx.clock_tier = clock_tier_of(_count_sinners(live))
	return ctx


static func _count_kw(members: Array, kw: int) -> int:
	var seen := {}
	for u in members:
		if u.data.keyword_tags.has(kw):
			seen[u.data.unit_id] = true
	return seen.size()


static func _count_theme(members: Array, th: int) -> int:
	var seen := {}
	for u in members:
		if int(u.data.theme_tag) == th:
			seen[u.data.unit_id] = true
	return seen.size()


static func _count_lcb(members: Array) -> int:
	var seen := {}
	for u in members:
		var uid := String(u.data.unit_id)
		if uid.begins_with("lcb_"):
			seen[uid] = true
	return seen.size()


## 고유 sinner_id(>=0) 수. 같은 수감자(그레고르 등)는 1명으로 센다.
static func _count_sinners(members: Array) -> int:
	var seen := {}
	for u in members:
		var sid := int(u.data.sinner_id)
		if sid >= 0:
			seen[sid] = true
	return seen.size()


static func _forced_team(force: Dictionary, team: int) -> TeamSynergy:
	var ctx := TeamSynergy.neutral(team)
	var kws: Dictionary = force.get("kw", {})
	for k in kws:
		ctx.kw_tier[int(k)] = clampi(int(kws[k]), 0, 3)
	var ths: Dictionary = force.get("theme", {})
	for t in ths:
		ctx.theme_tier[int(t)] = clampi(int(ths[t]), 0, 2)
	ctx.lcb_tier = clampi(int(force.get("lcb", 0)), 0, 3)
	ctx.clock_tier = clampi(int(force.get("clock", 0)), 0, 2)
	return ctx


## 적 팀 키워드 단계 상한. modifiers 값이 우선, 없으면 1층에서만 ENEMY_FLOOR1_KW_CAP. -1 = 상한 없음.
static func _enemy_kw_cap(modifiers: Dictionary) -> int:
	if modifiers.has("enemy_kw_tier_cap"):
		return clampi(int(modifiers["enemy_kw_tier_cap"]), 0, 3)
	if GameState.floor_index <= 1:
		return ENEMY_FLOOR1_KW_CAP
	return -1


static func _cap_kw(ctx: TeamSynergy, cap: int) -> void:
	for k in ctx.kw_tier.keys():
		ctx.kw_tier[k] = mini(int(ctx.kw_tier[k]), cap)


# ---------------------------------------------------------------- 전투 개막

## 전투 시작 시 호출(BattleBoard.start). 팀 컨텍스트를 만들어 유닛에 주입하고 개막 효과를 건다.
## units: 양 팀 전체 유닛(배치 완료 상태). modifiers: 전투 변조 사전.
static func apply_battle_start(units: Array, modifiers: Dictionary = {}) -> void:
	var teams: Array = [[], []]
	for u in units:
		if is_live(u) and int(u.team) in [0, 1]:
			teams[int(u.team)].append(u)
	var disabled := bool(modifiers.get("synergy_disable", false))
	var force_all = modifiers.get("synergy_force", null)
	var enemy_cap := _enemy_kw_cap(modifiers)
	var ctxs: Array = []
	for t in 2:
		var ctx: TeamSynergy
		if disabled:
			ctx = TeamSynergy.neutral(t)
		else:
			var force = force_all.get(t) if force_all is Dictionary else null
			ctx = build_team(teams[t], t, force)
			if t == 1 and force == null and enemy_cap >= 0:
				_cap_kw(ctx, enemy_cap)
		ctxs.append(ctx)
	# 주입: 살아있는 유닛 전원(syn / 자기 팀 own_ctx / 상대 팀 foe_ctx).
	for t in 2:
		for u in teams[t]:
			u.syn = ctxs[t]
			var st = u.status
			if st != null:
				st.own_ctx = ctxs[t]
				st.foe_ctx = ctxs[1 - t]
	for t in 2:
		EventBus.synergy_built.emit(t, ctxs[t])
	if disabled:
		return
	for t in 2:
		_battle_start_team(ctxs[t], teams[t])
	for t in 2:
		_wuthering_opening(ctxs[t], teams[1 - t])


static func _battle_start_team(ctx: TeamSynergy, mem: Array) -> void:
	if mem.is_empty():
		return
	_charge_opening(ctx, mem)
	_apply_clock(ctx, mem)
	_zwei_opening_shield(ctx, mem)
	_liu_atk(ctx, mem)
	_wship_power(ctx, mem)
	# TODO(흑수 HEUKSU, 단계만 계산): 이동 속도 +30%, 2칸 이상 이동 후 첫 타격 파열 p+1·c+2, 평타 코인 +1.
	# TODO(검계 GEOMGYE, 단계만 계산): 골단(합 패배 또는 HP 35% 첫 진입 시 평타 1회·6초 쿨), 골단 시 호흡 p4·c4.


## 충전 개막: 충전 T1 5, T3 10 (충전 보유 유닛 전원).
static func _charge_opening(ctx: TeamSynergy, mem: Array) -> void:
	var ch := ctx.kw(Enums.Keyword.CHARGE)
	var amt := 10 if ch >= 3 else (5 if ch >= 1 else 0)
	if amt <= 0:
		return
	for u in mem:
		if u.data.keyword_tags.has(Enums.Keyword.CHARGE):
			u.status.apply(Enums.Keyword.CHARGE, amt, 0)


## 단테의 시계 공명: T1 HP·ATK +8%, 개막 SP +5 / T2 +15%, SP +15, 마나 +20.
static func _apply_clock(ctx: TeamSynergy, mem: Array) -> void:
	var ct := ctx.clock_tier
	if ct <= 0:
		return
	var f := 1.08 if ct == 1 else 1.15
	var sp_gain := 5 if ct == 1 else 15
	for u in mem:
		u.max_hp = float(u.max_hp) * f
		u.hp = float(u.hp) * f
		u.atk_mult = float(u.atk_mult) * f
		u.add_sp(sp_gain)
		if ct >= 2:
			u.gain_mana(20.0)


## 츠바이 개막 보호막: T1 최대 HP 15%, T2 25%. 최대 HP 반영 후(시계 이후)에 건다.
static func _zwei_opening_shield(ctx: TeamSynergy, mem: Array) -> void:
	var zt := ctx.theme(Enums.ThemeTag.ZWEI)
	if zt < 1:
		return
	var frac := 0.25 if zt >= 2 else 0.15
	for u in mem:
		u.add_shield(float(u.max_hp) * frac, OPENING_SHIELD_DUR)


## 리우 협회: 리우 유닛과 인접한 아군 ATK ×1.10(T2 ×1.20). 같은 아군은 한 번만 곱한다.
static func _liu_atk(ctx: TeamSynergy, mem: Array) -> void:
	var lt := ctx.theme(Enums.ThemeTag.LIU)
	if lt < 1:
		return
	var mult := 1.20 if lt >= 2 else 1.10
	var buffed: Array = []
	for l in mem:
		if int(l.data.theme_tag) != Enums.ThemeTag.LIU:
			continue
		for a in mem:
			if a == l or buffed.has(a):
				continue
			if BoardGrid.chebyshev(a.cell, l.cell) <= 1:
				buffed.append(a)
				a.atk_mult = float(a.atk_mult) * mult


## W사: 스킬 위력 ×1.15(T2 ×1.30). 팀 전원에 설정(곱하지 않음).
static func _wship_power(ctx: TeamSynergy, mem: Array) -> void:
	var wt := ctx.theme(Enums.ThemeTag.WSHIP)
	if wt < 1:
		return
	var mult := 1.30 if wt >= 2 else 1.15
	for u in mem:
		u.skill_power_mult = mult


## 에드가 가문(워더링): 개막 적 전체 SP −10(T2 −20). src_ctx는 워더링 팀, victims는 상대 팀.
static func _wuthering_opening(src_ctx: TeamSynergy, victims: Array) -> void:
	var wt := src_ctx.theme(Enums.ThemeTag.WUTHERING)
	if wt < 1:
		return
	var drop := 20 if wt >= 2 else 10
	for v in victims:
		v.add_sp(-drop)


# ---------------------------------------------------------------- 사망 훅 · 전투 중 훅

## 사망 훅(BattleBoard.on_unit_died에서 호출). dead는 이미 보드 목록에서 빠져 있다.
## snap: dead.status.snapshot() = {kw: {"p","c","scale"}}.
static func on_unit_died(board, dead, killer, snap: Dictionary) -> void:
	if board == null or dead == null:
		return
	var killer_ok: bool = killer != null and is_instance_valid(killer)
	# 라 만차랜드(출혈): 출혈을 건 팀(= dead의 상대 팀)의 출혈 보유 적 사망 → 그 팀 전원 마나.
	if snap.has(Enums.Keyword.BLEED):
		var la := _foe_ctx_of(dead)
		var lt := la.theme(Enums.ThemeTag.LAMANCHALAND)
		if lt >= 1:
			board.add_team_mana(la.team, 30.0 if lt >= 2 else 15.0)
	if killer_ok and int(killer.get("team")) != int(dead.get("team")):
		var kdata = killer.get("data")
		var kctx := _ctx_of(killer)
		# 에드가 가문: 워더링 아군의 처치 → 적 전체 SP·마나.
		if kdata != null and int(kdata.theme_tag) == Enums.ThemeTag.WUTHERING and kctx.theme(Enums.ThemeTag.WUTHERING) >= 1:
			var wt := kctx.theme(Enums.ThemeTag.WUTHERING)
			var foe_team := 1 - int(killer.get("team"))
			for u in board.units:
				if is_live(u) and int(u.team) == foe_team:
					u.add_sp(-(10 if wt >= 2 else 5))
					u.gain_mana(-(15.0 if wt >= 2 else 10.0))
		# W사 T2: W사 유닛의 처치 → 순간이동 + 충전 5 (쿨은 board가 관리).
		if kdata != null and int(kdata.theme_tag) == Enums.ThemeTag.WSHIP and kctx.theme(Enums.ThemeTag.WSHIP) >= 2:
			var kref = killer
			board.queue_effect(func() -> void: _wship_teleport(board, kref))
	# 화상 T3 잿불 전이: 화상 보유 적의 사망 → 다음 step에 인접 적에게 (시체당 1회).
	if snap.has(Enums.Keyword.BURN):
		var burner := _foe_ctx_of(dead)
		if burner.kw(Enums.Keyword.BURN) >= 3:
			var b: Dictionary = snap[Enums.Keyword.BURN]
			var p := int(b.get("p", 0))
			var c := int(b.get("c", 0))
			var sc := float(b.get("scale", 1.0))
			var src = killer if killer_ok else null
			var cell: Vector2i = dead.get("cell")
			var dead_team := int(dead.get("team"))
			board.queue_effect(func() -> void: _ember_spread(board, cell, dead_team, p, c, sc, src))


static func _wship_teleport(board, u) -> void:
	if not is_live(u):
		return
	if board.teleport_to_backline(u):
		u.status.apply(Enums.Keyword.CHARGE, WSHIP_KILL_CHARGE, 0)


## 잿불 전이: min(p×c×0.5×scale, 120×scale) 피해 + 화상 ceil(p/2)·c3 부여. 죽은 칸의 상대 팀 인접 유닛.
static func _ember_spread(board, cell: Vector2i, dead_team: int, p: int, c: int, sc: float, src) -> void:
	var base := minf(float(p * c) * 0.5 * sc, BURN_SPREAD_CAP * sc)
	if base <= 0.0:
		return
	var victims: Array = board.units_in_radius(cell, 1, dead_team)
	for v in victims:
		if not is_live(v):
			continue
		var mult := KeywordRules.BOSS_STATUS_MULT if KeywordRules.is_boss(v) else 1.0
		v.take_damage(base * mult, src, {"kw": Enums.Keyword.BURN, "credit": src, "stagger_mult": 0.5,
			"no_sp": true, "label": "잿불"})
		if not is_live(v):
			continue
		var vs = v.status
		if vs != null:
			vs.apply(Enums.Keyword.BURN, ceili(float(p) / 2.0), 3, src)


## 리우 T2: 리우 인접 아군의 평타 앞면 코인이 화상 p1·c1 부여. WP-B의 strike가 평타 코인 적중 후 호출한다.
static func after_basic_coin(attacker, tgt, heads: bool) -> void:
	if not heads or not is_live(attacker) or not is_live(tgt):
		return
	if _ctx_of(attacker).theme(Enums.ThemeTag.LIU) < 2:
		return
	if not _has_liu_neighbor(attacker):
		return
	tgt.status.apply(Enums.Keyword.BURN, 1, 1, attacker)


static func _has_liu_neighbor(a) -> bool:
	var b = a.get("board")
	if b == null:
		return false
	for u in b.units:
		if u != a and is_live(u) and int(u.team) == int(a.team) \
				and int(u.data.theme_tag) == Enums.ThemeTag.LIU \
				and BoardGrid.chebyshev(u.cell, a.cell) <= 1:
			return true
	return false


## 라 만차 T2 혈찬: 출혈 피해의 25%(amount)를 ctx 팀의 라 만차 아군 중 HP 비율 최저 아군에게 회복.
## BattleBoard가 status_triggered(BLEED)에서 호출한다.
static func blood_feast(board, ctx: TeamSynergy, amount: float) -> void:
	if board == null or ctx == null or amount <= 0.0:
		return
	var best = null
	var best_r := 2.0
	for u in board.units:
		if not is_live(u) or int(u.team) != ctx.team or int(u.data.theme_tag) != Enums.ThemeTag.LAMANCHALAND:
			continue
		var r := float(u.hp) / maxf(float(u.max_hp), 0.001)
		if r < best_r:
			best_r = r
			best = u
	if best == null:
		return
	var before := float(best.hp)
	best.hp = minf(float(best.max_hp), before + amount)
	var got := float(best.hp) - before
	ctx.blood_feast += got
	if got > 0.0 and board.has_method("popup"):
		board.popup(best.position + Vector2(0, -58), "혈찬", Color("#7fd16b"))


# ---------------------------------------------------------------- 헬퍼

static func _ctx_of(u) -> TeamSynergy:
	if u != null and is_instance_valid(u):
		var s = u.get("syn")
		if s is TeamSynergy:
			return s
		var t = u.get("team")
		return TeamSynergy.neutral(int(t) if t != null else 0)
	return TeamSynergy.neutral(0)


## 상태 항목의 공격 파라미터 컨텍스트(대상 status.foe_ctx). 사망 유닛에도 쓸 수 있도록 status를 우선한다.
static func _foe_ctx_of(u) -> TeamSynergy:
	var st = u.get("status") if (u != null and is_instance_valid(u)) else null
	if st != null and st.foe_ctx is TeamSynergy:
		return st.foe_ctx
	var t = u.get("team") if (u != null and is_instance_valid(u)) else null
	return TeamSynergy.neutral(1 - (int(t) if t != null else 0))
