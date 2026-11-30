class_name AutoplayBot
extends Node
## 헤드리스 자동 플레이 봇. 실제 Main 흐름(맵 → 준비 → 전투 → 결과 처리)을 그대로 거치되,
## 상점/배치/기프트/노드 선택은 휴리스틱으로 하고 전투는 BattleBoard.step()으로 프레임 대기 없이 진행한다.
##
## 실행 (저장소 루트, 인자는 -- 뒤에):
##   godot --headless --path . res://scripts/dev/autoplay_bot.tscn -- --runs=30 --seed=1
##   godot --headless --path . res://scripts/dev/autoplay_bot.tscn -- --runs=30 --seed=1 --synergy=off
## --synergy=off: 모든 전투에 battle_modifiers["synergy_disable"]=true (양 팀 키워드·테마·LCB·시계 공명 끔).
## 출력: 노드 종류별 승률, 평균 도달 깊이, 보스 승률, 종료 시 단테 체력, 구매/승률 상위·하위 유닛,
##       팀별 키워드 피해 비중(전 전투 합산), 오류 수.

const SIM_DT := 1.0 / 60.0
const BATTLE_SPEED := 3.0
const MAX_BATTLE_TICKS := 40000
const MAX_NODES_PER_RUN := 40
const REST_HEAL := 20
const SCORE_BUY_MIN := 3.0
const REROLL_SCORE := 9.0
const REROLL_GOLD_FLOOR := 12
const XP_GOLD_FLOOR := 16
const XP_LEVEL_CAP := 6

var _runs := 30
var _seed_base := 1
var _main: Main = null
var _errors: Array[String] = []
var _verbose := false
## --synergy=off 이면 모든 전투에 synergy_disable을 건다(사건 변조와 공존).
var _synergy_off := false

var _stats: Dictionary = {
	"runs": 0, "wins": 0, "end_hp_sum": 0.0, "end_hp_win_sum": 0.0, "depth_sum": 0.0,
	"node_fights": {}, "boss_attempts": 0, "boss_wins": 0,
	"picks": {}, "units": {}, "lost_depth": {}, "stuck": 0, "nodes": 0,
	"events": 0, "rests": 0, "battles": 0, "ticks": 0,
	"dmg": {0: {}, 1: {}},
}

const KW_NAMES := {1: "BURN", 2: "BLEED", 3: "TREMOR", 4: "RUPTURE", 5: "SINKING", 6: "POISE", 7: "CHARGE"}


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--runs="):
			_runs = maxi(1, int(a.substr(7)))
		elif a.begins_with("--seed="):
			_seed_base = int(a.substr(7))
		elif a == "--verbose":
			_verbose = true
		elif a == "--synergy=off":
			_synergy_off = true
		elif a == "--synergy=on":
			_synergy_off = false
	call_deferred("_run")


func _run() -> void:
	var t0 := Time.get_ticks_msec()
	var scene: PackedScene = load("res://scenes/main/Main.tscn")
	_main = scene.instantiate() as Main
	add_child(_main)
	await get_tree().process_frame
	for i in range(_runs):
		seed(_seed_base * 100003 + i)
		var res: Dictionary = await _play_run()
		_stats["runs"] = int(_stats["runs"]) + 1
		print("run %02d: %s  depth %d  dante %d  battles %d" % [i + 1, res["result"], res["depth"], res["hp"], res["battles"]])
		await get_tree().process_frame
	var secs := float(Time.get_ticks_msec() - t0) / 1000.0
	_print_report(secs)
	get_tree().quit(1 if not _errors.is_empty() else 0)


# ---------------------------------------------------------------- 한 런

func _play_run() -> Dictionary:
	_main._start_new_run()
	var battles_before := int(_stats["battles"])
	var result := "stuck"
	var depth := 0
	var nodes := 0
	while nodes < MAX_NODES_PER_RUN:
		nodes += 1
		_stats["nodes"] = int(_stats["nodes"]) + 1
		if not (_main.get("_screen") is MirrorMap):
			_error("run: expected MirrorMap screen before choosing a node")
			break
		var pick := _choose_node()
		if pick.x < 0:
			_error("run: no reachable node from (%d,%d)" % [GameState.node_col, GameState.node_row])
			break
		var c: int = pick.x
		var r: int = pick.y
		var node: Dictionary = GameState.map_data["nodes"][c][r]
		var t: int = int(node["type"])
		_main._pending = {"col": c, "row": r, "type": t, "event_id": String(node.get("event_id", ""))}
		depth = c + 1
		var outcome := ""
		if t == Enums.NodeType.EVENT:
			outcome = _do_event(String(node.get("event_id", "")))
		elif t == Enums.NodeType.REST:
			outcome = _do_rest()
		else:
			outcome = _do_battle(c, t)
		if outcome == "dead":
			result = "lost"
			break
		if outcome == "victory":
			result = "won"
			break
		if outcome == "stuck":
			_stats["stuck"] = int(_stats["stuck"]) + 1
			result = "stuck"
			break
		# 다음 노드로: 결과 패널을 닫고 맵으로
		_main._clear_overlay()
		_main._go_map()
		await _main.get_tree().process_frame
	var hp := GameState.dante_hp
	if result == "lost":
		var lost: Dictionary = _stats["lost_depth"]
		lost[depth] = int(lost.get(depth, 0)) + 1
	_stats["end_hp_sum"] = float(_stats["end_hp_sum"]) + float(hp)
	_stats["depth_sum"] = float(_stats["depth_sum"]) + float(depth)
	if result == "won":
		_stats["wins"] = int(_stats["wins"]) + 1
		_stats["end_hp_win_sum"] = float(_stats["end_hp_win_sum"]) + float(hp)
	return {"result": result, "depth": depth, "hp": hp, "battles": int(_stats["battles"]) - battles_before}


## 가장 가까운 도달 가능 노드 중 무작위. 시작 전(node_col < 0)이면 1열 무작위.
func _choose_node() -> Vector2i:
	var cands: Array[Vector2i] = []
	var nodes: Array = GameState.map_data.get("nodes", [])
	if GameState.node_col < 0:
		for r in range(nodes[0].size()):
			if not bool(nodes[0][r]["visited"]):
				cands.append(Vector2i(0, r))
	else:
		var edges: Dictionary = GameState.map_data.get("edges", {})
		var targets: Array = edges.get("%d,%d" % [GameState.node_col, GameState.node_row], [])
		for v in targets:
			var cv: Vector2i = v
			if not bool(nodes[cv.x][cv.y]["visited"]):
				cands.append(cv)
	if cands.is_empty():
		return Vector2i(-1, -1)
	return cands.pick_random()


# ---------------------------------------------------------------- 전투 노드

## 반환: "victory" / "dead" / "won" (계속) / "stuck".
func _do_battle(col: int, t: int) -> String:
	_prep_turn()
	var player_setup := _player_setup()
	if player_setup.is_empty():
		_error("battle: empty board at node col %d" % col)
		return "stuck"
	var enemy_setup: Array = EnemyBuilder.build(GameState.floor_index, col, t)
	if _synergy_off:
		GameState.battle_modifiers["synergy_disable"] = true
	_main._start_battle({"player_setup": player_setup, "enemy_setup": enemy_setup})
	var board: BattleBoard = _main.get("_battle")
	board.speed_scale = BATTLE_SPEED
	var ticks := 0
	while board.is_active() and ticks < MAX_BATTLE_TICKS:
		board.step(SIM_DT * Engine.time_scale)
		ticks += 1
	_stats["ticks"] = int(_stats["ticks"]) + ticks
	if not board.is_finished():
		_error("battle: did not finish within %d ticks" % MAX_BATTLE_TICKS)
		return "stuck"
	_stats["battles"] = int(_stats["battles"]) + 1
	var won := board.result_won
	_add_damage(board.damage_report())
	if _verbose:
		var pa := 0
		var ea := 0
		for u in board.units:
			if is_instance_valid(u) and u.alive:
				if u.team == 0:
					pa += 1
				else:
					ea += 1
		print("  battle type=%s col=%d won=%s elapsed=%.1fs ticks=%d alive ally=%d enemy=%d" % [
			_type_name(t), col, str(won), board.elapsed, ticks, pa, ea])
	# 노드 종류별 / 유닛별 기록
	var nf: Dictionary = _stats["node_fights"]
	var key := _type_name(t)
	var rec: Dictionary = nf.get(key, {"fights": 0, "wins": 0})
	rec["fights"] = int(rec["fights"]) + 1
	if won:
		rec["wins"] = int(rec["wins"]) + 1
	nf[key] = rec
	if t == Enums.NodeType.BOSS:
		_stats["boss_attempts"] = int(_stats["boss_attempts"]) + 1
		if won:
			_stats["boss_wins"] = int(_stats["boss_wins"]) + 1
	var um: Dictionary = _stats["units"]
	for e in player_setup:
		var uid := String(e["unit_id"])
		var ur: Dictionary = um.get(uid, {"battles": 0, "wins": 0})
		ur["battles"] = int(ur["battles"]) + 1
		if won:
			ur["wins"] = int(ur["wins"]) + 1
		um[uid] = ur
	# 실제 Main 결과 처리(보상/피해/노드 완료/수입 패널). 보드의 CONNECT_ONE_SHOT 연결을 직접 발화한다.
	board.battle_finished.emit(won)
	if GameState.dante_hp <= 0:
		return "dead"
	if t == Enums.NodeType.BOSS and won:
		return "victory"
	return "won" if won else "lost"


## 팀별 피해 기록(damage_report)을 전 전투에 걸쳐 합산한다. 키: "direct" 또는 Keyword 정수.
func _add_damage(rep: Dictionary) -> void:
	var dt: Dictionary = _stats["dmg"]
	for team in [0, 1]:
		var row: Dictionary = rep.get(team, {})
		var acc: Dictionary = dt.get(team, {})
		for k in row:
			acc[k] = float(acc.get(k, 0.0)) + float(row[k])
		dt[team] = acc


func _player_setup() -> Array:
	var out: Array = []
	for i in range(GameState.board.size()):
		var v: Variant = GameState.board[i]
		if v == null:
			continue
		var d: Dictionary = v
		out.append({
			"unit_id": String(d["unit_id"]),
			"star": int(d.get("star", 1)),
			"gifts": (d.get("gifts", []) as Array).duplicate(),
			"cell": Vector2i(i % 4, i / 4),
		})
	return out


# ---------------------------------------------------------------- 준비 (상점 / 기프트 / 배치)

func _prep_turn() -> void:
	ShopLogic.roll_shop(GameState.bus_level)
	_equip_gifts()
	var rerolls := 0
	var guard := 0
	while guard < 16:
		guard += 1
		var best := _best_shop_slot()
		var best_score := float(best["score"]) if not best.is_empty() else -1.0
		# 쓸만한 유닛이 없으면 리롤(골드 여유가 있을 때만, 턴당 2회)
		if best_score < REROLL_SCORE and rerolls < 2 and GameState.gold >= REROLL_GOLD_FLOOR:
			if ShopLogic.reroll():
				rerolls += 1
				continue
		if best.is_empty() or best_score < SCORE_BUY_MIN:
			break
		var slot: int = best["slot"]
		var uid := String(GameState.shop[slot])
		if not ShopLogic.buy(slot):
			break
		var picks: Dictionary = _stats["picks"]
		picks[uid] = int(picks.get(uid, 0)) + 1
	if GameState.bus_level < XP_LEVEL_CAP and GameState.gold >= XP_GOLD_FLOOR:
		GameState.xp_buy()
	_place_bench()


func _best_shop_slot() -> Dictionary:
	var best: Dictionary = {}
	for i in range(GameState.shop.size()):
		var raw: Variant = GameState.shop[i]
		if raw == null:
			continue
		var uid := String(raw)
		var price := ShopLogic.unit_price(uid)
		if price > GameState.gold:
			continue
		var s := _unit_score(uid)
		if best.is_empty() or s > float(best["score"]):
			best = {"slot": i, "score": s, "uid": uid}
	return best


## 구매 점수: 코스트 + 합성 가치(이미 2명 보유 시 큼) + 같은 키워드/테마 보유 수.
func _unit_score(uid: String) -> float:
	var d: UnitData = DataRegistry.get_unit(uid)
	if d == null:
		return 0.0
	var s := float(d.cost) * 2.0
	var owned := _owned_units()
	var same := 0
	var kw_hits := 0
	var theme_hits := 0
	for od in owned:
		if od.unit_id == uid:
			same += 1
		for kw in d.keyword_tags:
			if od.keyword_tags.has(kw):
				kw_hits += 1
				break
		if d.theme_tag != Enums.ThemeTag.NONE and od.theme_tag == d.theme_tag:
			theme_hits += 1
	if same == 2:
		s += 10.0
	elif same == 1:
		s += 2.0
	s += 1.5 * float(kw_hits)
	s += 2.5 * float(theme_hits)
	return s


func _owned_units() -> Array:
	var out: Array = []
	for arr in [GameState.board, GameState.bench]:
		for inst in arr:
			if inst != null:
				var d: UnitData = DataRegistry.get_unit(String(inst["unit_id"]))
				if d != null:
					out.append(d)
	return out


## 벤치 → 보드 배치. 사거리 1 유닛은 가장 앞줄(x=3), 원거리는 뒷줄(x=0,1) 우선.
func _place_bench() -> void:
	var max_units := GameState.get_max_units_on_board()
	var guard := 0
	while GameState.count_board_units() < max_units and guard < 12:
		guard += 1
		var bi := -1
		var best_cost := -1
		for i in range(GameState.bench.size()):
			var inst: Variant = GameState.bench[i]
			if inst == null:
				continue
			var d: UnitData = DataRegistry.get_unit(String(inst["unit_id"]))
			var cst := d.cost if d != null else 0
			if cst > best_cost:
				best_cost = cst
				bi = i
		if bi < 0:
			break
		var d2: UnitData = DataRegistry.get_unit(String(GameState.bench[bi]["unit_id"]))
		var idx := _board_slot_for(d2)
		if idx < 0:
			break
		GameState.move_unit("bench", bi, "board", idx)


func _board_slot_for(d: UnitData) -> int:
	var cols: Array = [3, 2, 1, 0] if d.attack_range <= 1 else [0, 1, 2, 3]
	for col in cols:
		for row in [1, 2, 0, 3]:
			var idx: int = row * 4 + int(col)
			if GameState.board[idx] == null:
				return idx
	return -1


## 기프트 장착: 보관함 기프트를 보드 유닛에 차례로(장착 수가 적고 코스트가 높은 유닛 우선).
func _equip_gifts() -> void:
	for g in GameState.owned_gifts.duplicate():
		var target := -1
		var best_cost := -1
		for i in range(GameState.board.size()):
			var inst: Variant = GameState.board[i]
			if inst == null or (inst["gifts"] as Array).size() >= GameState.MAX_GIFTS_PER_UNIT:
				continue
			var d: UnitData = DataRegistry.get_unit(String(inst["unit_id"]))
			var cst := d.cost if d != null else 0
			if cst > best_cost:
				best_cost = cst
				target = i
		if target < 0:
			break
		GameState.equip_gift(String(g), "board", target)


# ---------------------------------------------------------------- 사건 / 정비소

func _do_event(event_id: String) -> String:
	_stats["events"] = int(_stats["events"]) + 1
	var ev: EventData = DataRegistry.get_event(event_id)
	if ev != null:
		var pick: EventChoiceData = null
		for ch in ev.choices:
			var c: EventChoiceData = ch
			if not _choice_ok(c):
				continue
			pick = c
			break
		if pick != null:
			if pick.cost_gold > 0:
				GameState.spend_gold(pick.cost_gold)
			if pick.cost_hp > 0:
				GameState.damage_dante(pick.cost_hp)
			EventResolver.resolve(pick.result_id)
	if GameState.dante_hp <= 0:
		_main._show_gameover()
		return "dead"
	_main._on_event_closed()
	return "event"


func _choice_ok(c: EventChoiceData) -> bool:
	if c.cost_gold > GameState.gold:
		return false
	if c.cost_hp > 0 and c.cost_hp >= GameState.dante_hp:
		return false
	if c.requirement_id != "":
		var parts := c.requirement_id.split(":")
		if parts.size() == 3 and parts[0] == "synergy":
			var syn: Dictionary = GameState.compute_synergies()
			var have := int((syn.get(parts[1], {}) as Dictionary).get("count", 0))
			if have < int(parts[2]):
				return false
	return true


func _do_rest() -> String:
	_stats["rests"] = int(_stats["rests"]) + 1
	if GameState.dante_hp < GameState.dante_max_hp:
		GameState.heal_dante(REST_HEAL)
	for cand in GameState.enhance_candidates():
		if GameState.enhance_gift_ref(cand):
			break
	_main._on_rest_closed()
	return "rest"


# ---------------------------------------------------------------- 보고

func _type_name(t: int) -> String:
	match t:
		Enums.NodeType.BATTLE:
			return "BATTLE"
		Enums.NodeType.ELITE:
			return "ELITE"
		Enums.NodeType.BOSS:
			return "BOSS"
		Enums.NodeType.EVENT:
			return "EVENT"
		Enums.NodeType.REST:
			return "REST"
	return "?"


func _error(msg: String) -> void:
	_errors.append(msg)
	push_error("AutoplayBot: " + msg)
	print("BOT-ERROR " + msg)


func _print_report(secs: float) -> void:
	var runs := int(_stats["runs"])
	var wins := int(_stats["wins"])
	print("")
	print("==== AUTOPLAY REPORT (%d runs, seed base %d, %.1fs wall) ====" % [runs, _seed_base, secs])
	print("run win rate: %d/%d = %.1f%%" % [wins, runs, 100.0 * wins / maxf(1.0, runs)])
	print("avg survival depth (columns reached, win = 8): %.2f" % (float(_stats["depth_sum"]) / maxf(1.0, runs)))
	print("avg Dante HP at end: %.1f (winning runs: %.1f)" % [
		float(_stats["end_hp_sum"]) / maxf(1.0, runs),
		float(_stats["end_hp_win_sum"]) / maxf(1.0, wins)])
	var ba := int(_stats["boss_attempts"])
	print("boss: %d attempts, %d wins = %.1f%%  (attempts per run %.2f)" % [
		ba, int(_stats["boss_wins"]), 100.0 * int(_stats["boss_wins"]) / maxf(1.0, ba), float(ba) / maxf(1.0, runs)])
	print("nodes visited: %d (events %d, rests %d), battles %d, sim ticks %d, stuck runs %d" % [
		int(_stats["nodes"]), int(_stats["events"]), int(_stats["rests"]), int(_stats["battles"]),
		int(_stats["ticks"]), int(_stats["stuck"])])
	print("[win rate per battle node type]")
	var nf: Dictionary = _stats["node_fights"]
	for k in ["BATTLE", "ELITE", "BOSS"]:
		var rec: Dictionary = nf.get(k, {"fights": 0, "wins": 0})
		var f := int(rec["fights"])
		print("  %-7s  %4d fights  win %5.1f%%" % [k, f, 100.0 * int(rec["wins"]) / maxf(1.0, f)])
	var lost: Dictionary = _stats["lost_depth"]
	var ld := []
	for k in lost.keys():
		ld.append("col%d:%d" % [int(k), int(lost[k])])
	ld.sort()
	print("run losses by column reached: %s" % ", ".join(PackedStringArray(ld)))
	var picks: Dictionary = _stats["picks"]
	var all_ids: Array = []
	for ud in DataRegistry.all_units():
		all_ids.append(ud.unit_id)
	var ranked: Array = []
	for uid in all_ids:
		ranked.append([int(picks.get(uid, 0)), String(uid)])
	ranked.sort_custom(func(a, b): return a[0] > b[0] if a[0] != b[0] else a[1] < b[1])
	var top := []
	for i in range(mini(5, ranked.size())):
		top.append("%s x%d" % [ranked[i][1], ranked[i][0]])
	print("most bought: %s" % ", ".join(PackedStringArray(top)))
	var bottom := []
	for i in range(ranked.size() - 1, maxi(-1, ranked.size() - 4), -1):
		bottom.append("%s x%d" % [ranked[i][1], ranked[i][0]])
	print("least bought: %s" % ", ".join(PackedStringArray(bottom)))
	print("[per-unit win rate when fielded (team battles)]")
	var um: Dictionary = _stats["units"]
	var urows: Array = []
	for uid in um.keys():
		var ur: Dictionary = um[uid]
		var b := int(ur["battles"])
		urows.append([100.0 * int(ur["wins"]) / maxf(1.0, b), b, String(uid)])
	urows.sort_custom(func(a, b): return a[0] > b[0])
	for row in urows:
		print("  %-22s %4d battles  win %5.1f%%" % [row[2], row[1], row[0]])
	print("[damage share by keyword, all battles] synergy %s" % ("OFF" if _synergy_off else "ON"))
	var dt: Dictionary = _stats["dmg"]
	for team in [0, 1]:
		var acc: Dictionary = dt.get(team, {})
		var total := 0.0
		for k in acc:
			total += float(acc[k])
		var parts: Array = []
		for k in acc:
			var name: String = "direct" if typeof(k) == TYPE_STRING else String(KW_NAMES.get(int(k), str(k)))
			parts.append([100.0 * float(acc[k]) / maxf(1.0, total), name])
		parts.sort_custom(func(a, b): return a[0] > b[0])
		var out: Array = []
		for part in parts:
			out.append("%s %.1f%%" % [part[1], part[0]])
		print("  %-6s total %10.0f dmg: %s" % ["player" if team == 0 else "enemy", total, ", ".join(PackedStringArray(out))])
	print("script errors flagged by bot: %d" % _errors.size())
	print("==== END REPORT ====")
