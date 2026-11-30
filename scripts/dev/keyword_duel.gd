extends Node
## WP-F 결정적 결투 하네스 (KEYWORD_DESIGN §9.1).
## 실행: godot --headless --path /home/user/limchess res://scripts/dev/keyword_duel.tscn [-- --seeds=N]
## 같은 시드 집합에서 시너지 켬/끔을 비교하고 시나리오 S0~S7의 단언 밴드를 검사한다.
## 시드마다 BattleBoard.step()을 직접 돌린다(렌더·프레임 없음, 최대 2400틱 = 80초 게임 시간).
## 출력: 시나리오 표(승률 on/off, Δ, 평균 전투 시간, 시간 초과, 키워드별 피해 비중)와 단언 결과.
## 종료 코드: 단언 실패가 없으면 0, 있으면 1.

const STEP := 1.0 / 30.0
const MAX_TICKS := 2400
const SEEDS_DEFAULT := 100
## S6/S7은 기본 시드 수를 줄인다(--seeds=N을 주면 N을 그대로 쓴다). 전체 실행 시간 약 3~4분 목표.
const S67_SEEDS_DEFAULT := 40
const KW_NAMES := {1: "BURN", 2: "BLEED", 3: "TREMOR", 4: "RUPTURE", 5: "SINKING", 6: "POISE", 7: "CHARGE"}

## 4v4 고정 배치 (§9.1). 아군은 x 0..3, 적은 x 4..7 구역.
const ALLY_CELLS: Array = [Vector2i(2, 0), Vector2i(2, 1), Vector2i(2, 2), Vector2i(1, 1)]
const ENEMY_CELLS: Array = [Vector2i(5, 0), Vector2i(5, 1), Vector2i(5, 2), Vector2i(6, 1)]
## S6 밀집 8명 (적 구역 x 4..5 블록).
const DENSE_CELLS: Array = [Vector2i(4, 0), Vector2i(4, 1), Vector2i(4, 2), Vector2i(4, 3),
	Vector2i(5, 0), Vector2i(5, 1), Vector2i(5, 2), Vector2i(5, 3)]
## S7 보스 배치: 졸개 2 + 보스(6,1).
const BOSS_CELLS: Array = [Vector2i(5, 0), Vector2i(5, 2), Vector2i(6, 1)]

const REF_W: Array = ["lcb_heathcliff", "w_faust", "w_ryoshu", "w_donquixote"]     # 충전4 (W사)
const REF_B: Array = ["lcb_meursault", "liu_gregor", "liu_ishmael", "liu_roja"]    # 화상4 (리우)
const LAMANCHA: Array = ["lcb_donquixote", "otis_barber", "gregor_priest", "roja_princess"]  # 출혈4
const S4_TEAM: Array = ["lcb_gregor", "zwei_gregor", "edgar_heir_gregor", "liu_roja"]
const S6_MOBS: Array = ["monster_thug", "monster_thug", "monster_thug", "monster_thug",
	"monster_hound", "monster_hound", "monster_hound", "monster_hound"]
const S7_MOBS: Array = ["monster_thug", "monster_hound", "boss_nchromer"]

var _passes := 0
var _fails := 0
var _seeds := SEEDS_DEFAULT
var _seeds_explicit := false
var _rows: Array = []
## 진단용: --interleave 이면 전투 시작 직후 board.units를 양 팀 교차 순서로 재배열한다(기본은 생성 순서, 팀 0 우선).
var _interleave := false
## 진단용: --only=S0,S3 처럼 지정한 시나리오만 실행(결정성 검사는 항상 실행).
var _only: Array = []
## 진단용: --ablate 이면 S3 충전4 팀의 시너지를 항목별로 나눠 잰다(키워드 충전 T2만 / W사 테마 T2만 / 자연 단계).
var _ablate := false


## 한 번의 결투에서 상태 불변식과 이벤트를 수집하는 기록기.
class DuelRec extends RefCounted:
	var board: BattleBoard = null
	var max_p: Dictionary = {}
	var max_c: Dictionary = {}
	var viol_p := 0
	var viol_c := 0
	var burn_ratio := 0.0
	var stun_last: Dictionary = {}
	var stun_count: Dictionary = {}
	var stun_gap_min := INF
	var stun_rate_viol := 0
	var stuns := 0
	var viol_sink := 0
	var explosions := 0
	var deaths := 0
	var boss_iid := -1
	var boss_status := 0.0

	func on_tick() -> void:
		for u in board.all_units:
			if not is_instance_valid(u) or not u.alive or u.status == null:
				continue
			var st: StatusComponent = u.status
			for kw in st.entries.keys():
				var k := int(kw)
				var p := st.get_potency(k)
				var c := st.get_count(k)
				var is_self := KeywordRules.is_self_keyword(k)
				var ctx: TeamSynergy = st.own_ctx if is_self else st.foe_ctx
				if ctx == null:
					continue
				if p > ctx.p_cap(k):
					viol_p += 1
				if not is_self and c > ctx.c_cap(k):
					viol_c += 1
				if p > int(max_p.get(k, 0)):
					max_p[k] = p
				if c > int(max_c.get(k, 0)):
					max_c[k] = c

	func on_status(unit: Variant, kw: int, amount: int) -> void:
		if not (unit is Unit) or not is_instance_valid(unit):
			return
		var u: Unit = unit
		if kw == Enums.Keyword.BURN and amount > 0:
			burn_ratio = maxf(burn_ratio, float(amount) / maxf(1.0, u.max_hp))
		if kw == Enums.Keyword.SINKING and u.status != null and u.status.foe_ctx != null:
			# 우울(T1·T2)은 SP가 임계 이하일 때만 발생해야 한다. 침잠 쇄도(T3)는 조건 없음.
			if float(u.sp) > float(u.status.foe_ctx.sink_threshold()):
				viol_sink += 1
		if u.get_instance_id() == boss_iid:
			boss_status += float(amount)

	func on_stunned(unit: Variant, _dur: float) -> void:
		if not (unit is Unit):
			return
		var iid: int = unit.get_instance_id()
		var t := board.elapsed
		if stun_last.has(iid):
			stun_gap_min = minf(stun_gap_min, t - float(stun_last[iid]))
		stun_last[iid] = t
		var n := int(stun_count.get(iid, 0)) + 1
		stun_count[iid] = n
		stuns += 1
		if float(n) > t / 5.2 + 1.0:
			stun_rate_viol += 1

	func on_died(unit: Variant) -> void:
		if not (unit is Unit):
			return
		deaths += 1
		var u: Unit = unit
		if u.status != null and u.status.has(Enums.Keyword.BURN) and u.status.foe_ctx != null \
				and u.status.foe_ctx.kw(Enums.Keyword.BURN) >= 3:
			explosions += 1


func _ready() -> void:
	call_deferred("_run")


func _want(id: String) -> bool:
	return _only.is_empty() or _only.has(id)


## S6/S7 시드 수: --seeds=N을 명시했으면 N, 아니면 S67_SEEDS_DEFAULT.
func _seeds_s67() -> int:
	return _seeds if _seeds_explicit else S67_SEEDS_DEFAULT


func check(cond: bool, msg: String) -> void:
	if cond:
		_passes += 1
		print("  PASS  %s" % msg)
	else:
		_fails += 1
		print("  FAIL  %s" % msg)


func _run() -> void:
	await get_tree().process_frame
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--seeds="):
			_seeds = maxi(10, int(a.substr(8)))
			_seeds_explicit = true
		elif a == "--interleave":
			_interleave = true
		elif a.begins_with("--only="):
			_only = Array(a.substr(7).split(","))
		elif a == "--ablate":
			_ablate = true
	print("== keyword duel start (seeds per scenario %d, S6/S7 %d, step 1/30s, max %d ticks)" % [_seeds, _seeds_s67(), MAX_TICKS])
	_check_determinism()
	if _want("S0"):
		_s0_mirror()
	if _want("S1"):
		_s_pair("S1", "화상4 vs REF_W", REF_B, REF_W, 15.0, 40.0, "BURN", 20.0, 35.0, 6.0, 18.0)
	if _want("S2"):
		_s_pair("S2", "출혈4 vs REF_W", LAMANCHA, REF_W, 12.0, 35.0, "BLEED", 15.0, 30.0, -1.0, -1.0)
	if _want("S3"):
		_s_pair("S3", "충전4 vs 화상4(끔)", REF_W, REF_B, 10.0, 35.0, "CHARGE", -1.0, -1.0, -1.0, -1.0)
	if _want("S4"):
		_s4_forced()
	if _want("S5"):
		_s5_three_star()
	if _want("S6"):
		_s6_dense_burn()
	if _want("S7"):
		_s7_boss()
	if _ablate:
		_s3_ablation()
	_print_table()
	print("== result: %d passed, %d failed" % [_passes, _fails])
	get_tree().quit(1 if _fails > 0 else 0)


# ---------------------------------------------------------------- 시너지 모드

## 시너지 끔: 양 팀 중립.
func mods_off() -> Dictionary:
	return {"synergy_disable": true}


## 시너지 켬: A 팀은 자연 단계, B 팀(REF)은 중립으로 고정.
func mods_on() -> Dictionary:
	return {"synergy_force": {1: "none"}}


# ---------------------------------------------------------------- 결투 1회

func _setup(ids: Array, star: int, cells: Array) -> Array:
	var out: Array = []
	for i in range(mini(ids.size(), cells.size())):
		out.append({"unit_id": String(ids[i]), "star": star, "gifts": [], "cell": cells[i]})
	return out


## 결정적 결투 1회. 반환: won, finished, timeout, elapsed, dmg(팀 A 피해 기록), 기록기 항목들.
func run_duel(team_a: Array, team_b: Array, mods: Dictionary, seed_v: int, star_a: int = 1, star_b: int = 1,
		cells_a: Array = ALLY_CELLS, cells_b: Array = ENEMY_CELLS, boss_id: String = "",
		force_kw: int = 0, force_tier: int = 0) -> Dictionary:
	seed(seed_v)
	var board := BattleBoard.new()
	add_child(board)
	var rec := DuelRec.new()
	rec.board = board
	EventBus.status_triggered.connect(rec.on_status)
	EventBus.unit_stunned.connect(rec.on_stunned)
	EventBus.unit_died.connect(rec.on_died)
	board.start(_setup(team_a, star_a, cells_a), _setup(team_b, star_b, cells_b), mods)
	if _interleave:
		var t0: Array = []
		var t1: Array = []
		for u in board.units:
			if int(u.team) == 0:
				t0.append(u)
			else:
				t1.append(u)
		var mixed: Array = []
		for i in range(maxi(t0.size(), t1.size())):
			if i < t0.size():
				mixed.append(t0[i])
			if i < t1.size():
				mixed.append(t1[i])
		board.units = mixed
	var syn_ok := true
	for u in board.units:
		if not is_instance_valid(u):
			continue
		if force_kw > 0 and int(u.team) == 0 and u.syn != null and u.syn.kw(force_kw) != force_tier:
			syn_ok = false
		if boss_id != "" and String(u.data.unit_id) == boss_id:
			rec.boss_iid = u.get_instance_id()
	var boss_ref: Unit = null
	for u in board.units:
		if is_instance_valid(u) and u.get_instance_id() == rec.boss_iid:
			boss_ref = u
	board.tick_hook = rec.on_tick
	var ticks := 0
	while board.running and ticks < MAX_TICKS:
		board.step(STEP * Engine.time_scale)
		ticks += 1
	board.tick_hook = Callable()
	var finished := board.is_finished()
	var alive0 := 0
	var alive1 := 0
	for u in board.units:
		if is_instance_valid(u) and u.alive:
			if int(u.team) == 0:
				alive0 += 1
			else:
				alive1 += 1
	var rep: Dictionary = board.damage_report()
	var d0: Dictionary = rep.get(0, {})
	var boss_total := 0.0
	if boss_ref != null and is_instance_valid(boss_ref):
		boss_total = float(boss_ref.max_hp) - float(boss_ref.hp)
	var out := {
		"won": board.result_won, "finished": finished, "elapsed": board.elapsed, "ticks": ticks,
		"timeout": finished and alive0 > 0 and alive1 > 0, "dmg": d0.duplicate(),
		"max_p": rec.max_p.duplicate(), "max_c": rec.max_c.duplicate(),
		"viol_p": rec.viol_p, "viol_c": rec.viol_c, "burn_ratio": rec.burn_ratio,
		"stun_gap_min": rec.stun_gap_min, "stun_rate_viol": rec.stun_rate_viol, "stuns": rec.stuns,
		"viol_sink": rec.viol_sink, "explosions": rec.explosions, "deaths": rec.deaths,
		"boss_status": rec.boss_status, "boss_total": boss_total, "syn_ok": syn_ok,
	}
	EventBus.status_triggered.disconnect(rec.on_status)
	EventBus.unit_stunned.disconnect(rec.on_stunned)
	EventBus.unit_died.disconnect(rec.on_died)
	Engine.time_scale = 1.0
	remove_child(board)
	board.free()
	return out


func _new_agg() -> Dictionary:
	return {"n": 0, "wins": 0, "t_sum": 0.0, "timeouts": 0, "unfinished": 0, "dmg": {},
		"max_p": {}, "max_c": {}, "viol_p": 0, "viol_c": 0, "stun_gap_min": INF, "stun_rate_viol": 0,
		"stuns": 0, "viol_sink": 0, "burn_ratio": 0.0, "explosions": 0, "deaths": 0,
		"boss_status": 0.0, "boss_total": 0.0, "syn_ok": true}


func sweep(a_ids: Array, b_ids: Array, mods: Dictionary, n: int, star_a: int = 1, star_b: int = 1,
		cells_a: Array = ALLY_CELLS, cells_b: Array = ENEMY_CELLS, boss_id: String = "",
		force_kw: int = 0, force_tier: int = 0) -> Dictionary:
	var agg := _new_agg()
	for i in range(n):
		var r := run_duel(a_ids, b_ids, mods, 1000 + i, star_a, star_b, cells_a, cells_b, boss_id, force_kw, force_tier)
		agg["n"] = int(agg["n"]) + 1
		if bool(r["won"]):
			agg["wins"] = int(agg["wins"]) + 1
		agg["t_sum"] = float(agg["t_sum"]) + float(r["elapsed"])
		if bool(r["timeout"]):
			agg["timeouts"] = int(agg["timeouts"]) + 1
		if not bool(r["finished"]):
			agg["unfinished"] = int(agg["unfinished"]) + 1
		var dm: Dictionary = agg["dmg"]
		for k in r["dmg"]:
			dm[k] = float(dm.get(k, 0.0)) + float(r["dmg"][k])
		_max_into(agg["max_p"], r["max_p"])
		_max_into(agg["max_c"], r["max_c"])
		agg["viol_p"] = int(agg["viol_p"]) + int(r["viol_p"])
		agg["viol_c"] = int(agg["viol_c"]) + int(r["viol_c"])
		agg["stun_gap_min"] = minf(float(agg["stun_gap_min"]), float(r["stun_gap_min"]))
		agg["stun_rate_viol"] = int(agg["stun_rate_viol"]) + int(r["stun_rate_viol"])
		agg["stuns"] = int(agg["stuns"]) + int(r["stuns"])
		agg["viol_sink"] = int(agg["viol_sink"]) + int(r["viol_sink"])
		agg["burn_ratio"] = maxf(float(agg["burn_ratio"]), float(r["burn_ratio"]))
		agg["explosions"] = int(agg["explosions"]) + int(r["explosions"])
		agg["deaths"] = int(agg["deaths"]) + int(r["deaths"])
		agg["boss_status"] = float(agg["boss_status"]) + float(r["boss_status"])
		agg["boss_total"] = float(agg["boss_total"]) + float(r["boss_total"])
		agg["syn_ok"] = bool(agg["syn_ok"]) and bool(r["syn_ok"])
	return agg


func _max_into(dst: Dictionary, src: Dictionary) -> void:
	for k in src:
		if int(src[k]) > int(dst.get(k, 0)):
			dst[k] = int(src[k])


# ---------------------------------------------------------------- 파생 지표

func _rate(agg: Dictionary) -> float:
	return 100.0 * float(agg["wins"]) / maxf(1.0, float(agg["n"]))


func _mean_t(agg: Dictionary) -> float:
	return float(agg["t_sum"]) / maxf(1.0, float(agg["n"]))


## 팀 A 피해 중 키워드 비중(%). 키 "direct" 또는 Keyword 정수.
func _share(agg: Dictionary, key) -> float:
	var dm: Dictionary = agg["dmg"]
	var total := 0.0
	for k in dm:
		total += float(dm[k])
	if total <= 0.0:
		return 0.0
	return 100.0 * float(dm.get(key, 0.0)) / total


func _share_str(agg: Dictionary) -> String:
	var dm: Dictionary = agg["dmg"]
	var total := 0.0
	for k in dm:
		total += float(dm[k])
	var parts: Array = []
	for k in dm:
		var name: String = "direct" if typeof(k) == TYPE_STRING else String(KW_NAMES.get(int(k), str(k)))
		parts.append([_share(agg, k), name])
	parts.sort_custom(func(a, b): return a[0] > b[0])
	var out: Array = []
	for i in range(mini(3, parts.size())):
		out.append("%s %.1f%%" % [parts[i][1], parts[i][0]])
	return ", ".join(PackedStringArray(out))


func _add_row(id: String, name: String, n: int, on: Dictionary, off: Dictionary) -> void:
	_rows.append({"id": id, "name": name, "n": n, "on": on, "off": off})


# ---------------------------------------------------------------- 결정성 자체 검사

func _check_determinism() -> void:
	print("[determinism] same seed -> identical outcome")
	var a := run_duel(REF_B, REF_W, mods_on(), 7)
	var b := run_duel(REF_B, REF_W, mods_on(), 7)
	var same := bool(a["won"]) == bool(b["won"]) and is_equal_approx(float(a["elapsed"]), float(b["elapsed"]))
	var da: Dictionary = a["dmg"]
	var db: Dictionary = b["dmg"]
	same = same and da.hash() == db.hash()
	check(same, "seed 7 twice: same winner, elapsed %.2fs, damage record" % float(a["elapsed"]))


# ---------------------------------------------------------------- S0 대등

func _s0_mirror() -> void:
	print("[S0 대등: REF_W vs REF_W, 시너지 끔]")
	var n := _seeds
	var agg := sweep(REF_W, REF_W, mods_off(), n)
	var wr := _rate(agg)
	check(wr >= 40.0 and wr <= 60.0, "S0 win rate %.1f%% in 40~60%% (n=%d)" % [wr, n])
	var mt := _mean_t(agg)
	check(mt >= 25.0 and mt <= 40.0, "S0 mean battle time %.1fs in 25~40s" % mt)
	var tr := 100.0 * float(agg["timeouts"]) / float(n)
	check(tr < 5.0, "S0 timeout rate %.1f%% < 5%%" % tr)
	_add_row("S0", "대등 (REF_W 양측, 끔)", n, agg, {})


# ---------------------------------------------------------------- S1 S2 S3 (켬/끔 차이)

func _s_pair(id: String, name: String, a_ids: Array, b_ids: Array, lo: float, hi: float, kw_name: String,
		share_on_lo: float, share_on_hi: float, share_off_lo: float, share_off_hi: float) -> void:
	print("[%s %s]" % [id, name])
	var on := sweep(a_ids, b_ids, mods_on(), _seeds)
	var off := sweep(a_ids, b_ids, mods_off(), _seeds)
	var delta := _rate(on) - _rate(off)
	check(delta >= lo and delta <= hi, "%s win gain (on - off) %+.1fpp in [%+.0f, %+.0f]  (on %.1f%%, off %.1f%%)" % [
		id, delta, lo, hi, _rate(on), _rate(off)])
	var kw_key := -1
	for k in KW_NAMES:
		if KW_NAMES[k] == kw_name:
			kw_key = int(k)
	if kw_key > 0:
		var s_on := _share(on, kw_key)
		var s_off := _share(off, kw_key)
		if share_on_lo >= 0.0:
			check(s_on >= share_on_lo and s_on <= share_on_hi, "%s %s share on %.1f%% in [%.0f, %.0f]" % [
				id, kw_name, s_on, share_on_lo, share_on_hi])
		if share_off_lo >= 0.0:
			check(s_off >= share_off_lo and s_off <= share_off_hi, "%s %s share off %.1f%% in [%.0f, %.0f]" % [
				id, kw_name, s_off, share_off_lo, share_off_hi])
	_add_row(id, name, _seeds, on, off)


# ---------------------------------------------------------------- S4 강제 단계

func _s4_forced() -> void:
	print("[S4 강제 단계: lcb_gregor, zwei_gregor, edgar_heir_gregor, liu_roja + synergy_force]")
	var configs: Array = [
		["RUPTURE T1", Enums.Keyword.RUPTURE, 1], ["RUPTURE T2", Enums.Keyword.RUPTURE, 2],
		["TREMOR T1", Enums.Keyword.TREMOR, 1], ["TREMOR T2", Enums.Keyword.TREMOR, 2],
		["SINKING T1", Enums.Keyword.SINKING, 1], ["SINKING T2", Enums.Keyword.SINKING, 2],
	]
	for cfg in configs:
		var label: String = cfg[0]
		var kw: int = cfg[1]
		var tier: int = cfg[2]
		var mods := {"synergy_force": {0: {"kw": {kw: tier}}, 1: "none"}}
		var agg := sweep(S4_TEAM, REF_W, mods, _seeds, 1, 1, ALLY_CELLS, ENEMY_CELLS, "", kw, tier)
		var kn: String = KW_NAMES[kw]
		var cap_ok := int(agg["viol_p"]) == 0 and int(agg["viol_c"]) == 0
		check(cap_ok, "S4 %s: every p/c within tier cap (p viol %d, c viol %d, max p %s)" % [
			label, int(agg["viol_p"]), int(agg["viol_c"]), str(agg["max_p"])])
		check(bool(agg["syn_ok"]), "S4 %s: forced tier applied to team A units" % label)
		check(int(agg["unfinished"]) == 0, "S4 %s: no crash, every duel finished (unfinished %d)" % [label, int(agg["unfinished"])])
		var gap := float(agg["stun_gap_min"])
		check(gap >= 3.99 and int(agg["stun_rate_viol"]) == 0,
			"S4 %s: stun gap >= 4s (min gap %s, %d stuns, rate viol %d)" % [
				label, "n/a" if is_inf(gap) else "%.2fs" % gap, int(agg["stuns"]), int(agg["stun_rate_viol"])])
		if kw == Enums.Keyword.SINKING:
			check(int(agg["viol_sink"]) == 0, "S4 %s: 우울 damage only while SP <= threshold (viol %d)" % [label, int(agg["viol_sink"])])
		_add_row("S4/" + label, "강제 %s (team A forced)" % kn, _seeds, agg, {})


# ---------------------------------------------------------------- S5 3성

func _s5_three_star() -> void:
	print("[S5 3성: 화상4 ★3 vs REF_W ★3, 시너지 켬]")
	var agg := sweep(REF_B, REF_W, mods_on(), _seeds, 3, 3)
	var s := _share(agg, Enums.Keyword.BURN)
	check(s <= 25.0, "S5 burn share %.1f%% <= 25%%" % s)
	check(float(agg["burn_ratio"]) <= 0.05, "S5 largest single burn tick %.2f%% of target max HP <= 5%%" % (100.0 * float(agg["burn_ratio"])))
	_add_row("S5", "화상4 ★3 vs REF_W ★3 (켬)", _seeds, agg, {})


# ---------------------------------------------------------------- S6 악용 (잿불 연쇄)

func _s6_dense_burn() -> void:
	print("[S6 악용: 화상 T3 강제 + 밀집 적 8명]")
	var mods := {"synergy_force": {0: {"kw": {Enums.Keyword.BURN: 3}}, 1: "none"}}
	var agg := sweep(REF_B, S6_MOBS, mods, _seeds_s67(), 1, 1, ALLY_CELLS, DENSE_CELLS, "", Enums.Keyword.BURN, 3)
	check(int(agg["unfinished"]) == 0, "S6 no errors, every duel finished (unfinished %d)" % int(agg["unfinished"]))
	check(int(agg["timeouts"]) == 0, "S6 every battle ends within 60s (timeouts %d)" % int(agg["timeouts"]))
	check(int(agg["explosions"]) <= int(agg["deaths"]), "S6 burn explosions %d <= deaths %d" % [int(agg["explosions"]), int(agg["deaths"])])
	print("  info  S6 burn explosions %d over %d deaths (%.2f per death)" % [
		int(agg["explosions"]), int(agg["deaths"]), float(agg["explosions"]) / maxf(1.0, float(agg["deaths"]))])
	_add_row("S6", "화상 T3 강제 vs 밀집 8 (잿불 연쇄)", _seeds_s67(), agg, {})


# ---------------------------------------------------------------- S7 보스

func _s7_boss() -> void:
	print("[S7 보스: 화상4 ★2 vs boss_nchromer + 졸개 2]")
	var agg := sweep(REF_B, S7_MOBS, mods_on(), _seeds_s67(), 2, 1, ALLY_CELLS, BOSS_CELLS, "boss_nchromer")
	var total := float(agg["boss_total"])
	var share := 100.0 * float(agg["boss_status"]) / maxf(1.0, total)
	check(share <= 30.0, "S7 status share of boss damage %.1f%% <= 30%% (boss dmg %.0f)" % [share, total])
	check(int(agg["unfinished"]) == 0, "S7 every duel finished (unfinished %d)" % int(agg["unfinished"]))
	print("  info  S7 boss win %.1f%%, timeouts %d/%d, mean t %.1fs" % [
		_rate(agg), int(agg["timeouts"]), int(agg["n"]), _mean_t(agg)])
	_add_row("S7", "화상4 ★2 vs boss (켬)", _seeds_s67(), agg, {})


# ---------------------------------------------------------------- S3 분해 (진단)

## 충전4 팀(REF_W)의 자연 시너지를 충전 키워드 T2 / W사 테마 T2로 나눠 REF_B(끔)와 비교한다.
func _s3_ablation() -> void:
	print("[S3 분해 (진단): REF_W 시너지 항목별 승률 vs REF_B(끔)]")
	var parts := [
		["충전 키워드 T2만", {"synergy_force": {0: {"kw": {Enums.Keyword.CHARGE: 2}}, 1: "none"}}],
		["W사 테마 T2만", {"synergy_force": {0: {"theme": {Enums.ThemeTag.WSHIP: 2}}, 1: "none"}}],
		["자연 단계 (충전4+W사3)", mods_on()],
	]
	for part in parts:
		var label: String = part[0]
		var agg := sweep(REF_W, REF_B, part[1], _seeds)
		_add_row("S3a", "S3 분해: " + label, _seeds, agg, {})
	var off := sweep(REF_W, REF_B, mods_off(), _seeds)
	_add_row("S3a", "S3 분해: 끔 (기준)", _seeds, off, {})


# ---------------------------------------------------------------- 표

func _print_table() -> void:
	print("")
	print("==== KEYWORD DUEL TABLE (win = team A win rate; on = synergy on, off = synergy disabled; same seeds) ====")
	print("%-7s %-34s %5s %8s %8s %8s %8s %6s  %s" % ["id", "scenario", "seeds", "win on", "win off", "delta", "t on(s)", "TO on", "damage share of team A (on)"])
	for r in _rows:
		var on: Dictionary = r["on"]
		var off: Dictionary = r["off"]
		var has_off := not off.is_empty()
		var win_on := "%6.1f%%" % _rate(on)
		var win_off := "%6.1f%%" % _rate(off) if has_off else "-"
		var delta := "%+6.1fpp" % (_rate(on) - _rate(off)) if has_off else "-"
		print("%-7s %-34s %5d %8s %8s %8s %8.1f %6d  %s" % [r["id"], String(r["name"]).left(34), int(r["n"]),
			win_on, win_off, delta, _mean_t(on), int(on["timeouts"]), _share_str(on)])
	print("==== END TABLE ====")
	print("")
