class_name RoundDirector extends Node
## 라운드 진행 컨트롤러 (FORMAT_REDESIGN §1.8~1.9). 화면을 모른다. 시그널만 방출한다.
## 자체 시그널만 쓰며 EventBus는 쓰지 않는다. FR-F가 시그널을 중계하고 GameState에 경제를 반영한다.
##
## 소유: 일정 인덱스, 단테 HP, 연승/연패(VS 전용), FLEX 루트, 라이벌 로스터 참조, 페이즈.
## 경제(골드·이자·XP·리롤)는 소유하지 않는다. advance()가 반환하는 income 패킷을 GameState에 적용한다.
##
## 라이벌 로스터: FR-B의 RivalRoster(scripts/round/rival_roster.gd)를 직접 쓴다.
## roster가 null이면 start_run이 RivalRoster.new(seed, count)를 만든다. 다른 구현(목업)을 주입할 때는 아래 메서드를 제공한다:
##   pick_opponent(label: String, player_hp: int) -> RivalState|String   (전원 탈락이면 Mirror Echo)
##   resolve_vs_round(label, opponent_id, player_won, player_survivors) -> Dictionary
##       {"rival_damage": int, "opponent_eliminated": bool, "others": Array, ...}
##   alive_count() -> int,  player_placement(player_hp: int) -> int
##   evolve_all(label: String) -> void,  to_dict() -> Dictionary,  static from_dict(d) 또는 load_from_dict(d)
##   선택: snapshot() -> Array([{"id","hp","alive"}]), board_of(id) -> Array, reset(seed, count)
##
## encounter_builder(선택): build(info: RoundInfo, opponent_id: String) -> Array 를 가지면 적 구성에 쓴다.
## 적 구성 원소: {"unit_id": String, "star": int, "gifts": Array, "cell": Vector2i}.

signal round_started(info: RoundInfo)
signal phase_changed(info: RoundInfo, phase: int)
signal prep_tick(seconds_left: float)
signal combat_requested(info: RoundInfo, enemy_setup: Array, modifiers: Dictionary)
signal choice_requested(info: RoundInfo, payload: Dictionary)
signal round_resolved(info: RoundInfo, summary: Dictionary)
signal run_ended(victory: bool, placement: int)

var roster = null
var encounter_builder = null
var schedule: Array[RoundInfo] = []
var timer_enabled: bool = true
var run_seed: int = 0
var rival_count: int = RoundTypes.RIVAL_COUNT_DEFAULT
var cursor: int = 0
var phase: int = RoundTypes.Phase.NONE
var dante_hp: int = RoundTypes.DANTE_MAX_HP
var dante_max_hp: int = RoundTypes.DANTE_MAX_HP
var win_streak: int = 0
var lose_streak: int = 0
var route: Dictionary = {}
var time_left: float = 0.0
## 마지막으로 방출한 수입 패킷. advance()도 같은 값을 반환한다.
var last_income: Dictionary = {}
var last_won: bool = false
## FLEX 2단계 진행: 0 = 레인 선택 대기, 1 = 레인 선택 후 사건/정비소 모달 대기.
var sub_step: int = 0
## 게임 종료 순위(run_ended와 같은 값).
var rank: int = 0


## 런 시작. 일정·루트·로스터를 초기화한다. 페이즈는 NONE이 되고 begin_round()를 호출해야 한다.
func start_run(seed_value: int, count: int = RoundTypes.RIVAL_COUNT_DEFAULT) -> void:
	run_seed = seed_value
	rival_count = clampi(count, RoundTypes.RIVAL_COUNT_MIN, RoundTypes.RIVAL_COUNT_MAX)
	schedule = RoundSchedule.build_run()
	cursor = 0
	dante_hp = RoundTypes.DANTE_MAX_HP
	dante_max_hp = RoundTypes.DANTE_MAX_HP
	win_streak = 0
	lose_streak = 0
	time_left = 0.0
	sub_step = 0
	last_won = false
	rank = 0
	last_income = {}
	route = RouteGenerator.generate(run_seed)
	RouteGenerator.on_floor_start(route, 1)
	if roster == null or roster is RivalRoster:
		roster = RivalRoster.new(run_seed, rival_count)
	else:
		roster.reset(run_seed, rival_count)
	phase = RoundTypes.Phase.NONE


func current() -> RoundInfo:
	if cursor < 0 or cursor >= schedule.size():
		return null
	return schedule[cursor]


## 현재 라운드 시작 → CHOICE(선택 타입) 또는 PREP(전투 타입).
## 재도전(3-8 패배 후 TRANSITION)에도 같은 라운드로 다시 호출한다.
func begin_round() -> void:
	var info := current()
	if info == null or phase == RoundTypes.Phase.GAME_OVER or phase == RoundTypes.Phase.VICTORY:
		return
	if info.type == RoundTypes.RoundType.VS and info.opponent_id == "":
		info.opponent_id = _pick_opponent_id(info)
	sub_step = 0
	round_started.emit(info)
	if info.type == RoundTypes.RoundType.OPENING:
		_enter_choice(info, {"kind": "opening"})
	elif info.type == RoundTypes.RoundType.CAROUSEL:
		_enter_choice(info, {"kind": "carousel", "order": _hp_order()})
	elif info.type == RoundTypes.RoundType.FLEX:
		_enter_choice(info, {"kind": "flex", "options": RouteGenerator.options(route),
			"current_lane": int(route["lane"]), "shards": int(route["shards"]),
			"jump_ready": bool(route["jump_ready"])})
	elif info.type == RoundTypes.RoundType.EVENT:
		_enter_choice(info, {"kind": "event", "event_id": info.event_id})
	elif info.type == RoundTypes.RoundType.REST:
		_enter_choice(info, {"kind": "rest"})
	else:
		_enter_prep(info)


## 준비 타이머. PREP에서만 흐르며 0이 되면 ready_up(). timer_enabled가 false면 아무것도 안 한다.
## 일시정지는 호출 측이 tick을 멈추는 것으로 구현한다.
func tick(delta: float) -> void:
	if phase != RoundTypes.Phase.PREP or not timer_enabled:
		return
	time_left = maxf(0.0, time_left - delta)
	prep_tick.emit(time_left)
	if time_left <= 0.0:
		ready_up()


## 전투 개시: COMBAT으로 바꾸고 combat_requested를 방출한다.
func ready_up() -> void:
	if phase != RoundTypes.Phase.PREP:
		return
	var info := current()
	phase = RoundTypes.Phase.COMBAT
	phase_changed.emit(info, phase)
	combat_requested.emit(info, _enemy_setup(info), _modifiers(info))


## 전투 결과 보고. enemy_survivors = 패배 측 피해 계산에 쓸 적 생존 유닛,
## player_survivors = VS에서 라이벌이 받는 피해 계산용 플레이어 생존 유닛(VS 외에는 무시).
## 결과 요약을 반환하고 round_resolved를 방출한다. 페이즈 RESULT.
func report_combat(player_won: bool, enemy_survivors: Array, player_survivors: Array = []) -> Dictionary:
	var info := current()
	if info == null or phase != RoundTypes.Phase.COMBAT:
		return {}
	last_won = player_won
	var eff := info.effective_type()
	var damage := 0
	var rival_result := {}
	var others: Array = []
	if eff == RoundTypes.RoundType.VS:
		# 라이벌 측 처리(상대 피해·나머지 자동 판정·직전 상대 기록)는 로스터가 한 번에 한다.
		var vs: Dictionary = roster.resolve_vs_round(info.label, info.opponent_id, player_won, player_survivors)
		rival_result = {"id": info.opponent_id, "damage": int(vs.get("rival_damage", 0)),
			"eliminated": bool(vs.get("opponent_eliminated", false))}
		others = Array(vs.get("others", []))
		if not player_won:
			damage = RoundRules.loss_damage(info, enemy_survivors)
		_record_streak(player_won)
	elif not player_won:
		damage = RoundRules.loss_damage(info, enemy_survivors)

	var shards := 0
	if eff == RoundTypes.RoundType.ELITE:
		shards += 1
	if eff == RoundTypes.RoundType.BOSS and player_won:
		shards += 2
	if shards > 0:
		route["shards"] = int(route.get("shards", 0)) + shards

	dante_hp = maxi(0, dante_hp - damage)
	last_income = _income_packet(info, player_won)
	var summary := {
		"won": player_won,
		"damage": damage,
		"loot": [String(info.reward_id)] if player_won and info.reward_id != "" else [],
		"reward_gold": RoundRules.reward_gold(info, player_won),
		"shards_gained": shards,
		"income": last_income.duplicate(),
		"rivals": _roster_snapshot(),
		"rival": rival_result,
		"others": others,
		"dante_hp": dante_hp,
	}
	phase = RoundTypes.Phase.RESULT
	phase_changed.emit(info, phase)
	round_resolved.emit(info, summary)
	return summary


## 선택 결과 보고. kind별: opening/carousel은 바로 종료, flex는 레인 선택(result["lane"]),
## event/rest는 모달 종료. FLEX가 전투 타입으로 해소되면 PREP로 들어간다.
func report_choice(result: Dictionary) -> void:
	var info := current()
	if info == null or phase != RoundTypes.Phase.CHOICE:
		return
	if info.type == RoundTypes.RoundType.FLEX and sub_step == 0:
		_resolve_flex(info, result)
		return
	sub_step = 0
	_finish_non_battle(info, result)


## 라운드 종료 처리. RESULT에서 호출. 수입 패킷을 반환(FR-F가 GameState에 적용).
## HP<=0 → GAME_OVER + run_ended(false, rank). 3-8 승리 → VICTORY + run_ended(true, placement).
## 3-8 패배 → TRANSITION(같은 라운드 재도전, begin_round() 재호출). 그 외 → 다음 라운드 TRANSITION.
func advance() -> Dictionary:
	if phase != RoundTypes.Phase.RESULT:
		return {}
	var info := current()
	if dante_hp <= 0:
		rank = _placement()
		phase = RoundTypes.Phase.GAME_OVER
		phase_changed.emit(info, phase)
		run_ended.emit(false, rank)
		return last_income
	if info.is_final():
		if last_won:
			rank = _placement()
			phase = RoundTypes.Phase.VICTORY
			phase_changed.emit(info, phase)
			run_ended.emit(true, rank)
			return last_income
		phase = RoundTypes.Phase.TRANSITION
		phase_changed.emit(info, phase)
		return last_income
	var prev_stage := info.stage
	cursor += 1
	var nxt := current()
	if nxt.stage != prev_stage:
		RouteGenerator.on_floor_start(route, nxt.stage)
	if roster.has_method("evolve_all"):
		roster.evolve_all(nxt.label)
	phase = RoundTypes.Phase.TRANSITION
	phase_changed.emit(nxt, phase)
	return last_income


func save_to_dict() -> Dictionary:
	var overlay: Array = []
	for info in schedule:
		overlay.append(info.to_overlay())
	return {
		"version": 1,
		"run_seed": run_seed,
		"rival_count": rival_count,
		"cursor": cursor,
		"phase": phase,
		"dante_hp": dante_hp,
		"dante_max_hp": dante_max_hp,
		"win_streak": win_streak,
		"lose_streak": lose_streak,
		"timer_enabled": timer_enabled,
		"time_left": time_left,
		"sub_step": sub_step,
		"last_won": last_won,
		"rank": rank,
		"last_income": last_income.duplicate(true),
		"route": route.duplicate(true),
		"overlay": overlay,
		"roster": _roster_to_dict(),
	}


func load_from_dict(d: Dictionary) -> void:
	run_seed = int(d.get("run_seed", 0))
	rival_count = clampi(int(d.get("rival_count", RoundTypes.RIVAL_COUNT_DEFAULT)),
		RoundTypes.RIVAL_COUNT_MIN, RoundTypes.RIVAL_COUNT_MAX)
	schedule = RoundSchedule.build_run()
	var overlay: Array = d.get("overlay", [])
	for i in range(mini(overlay.size(), schedule.size())):
		schedule[i].apply_overlay(overlay[i])
	cursor = int(d.get("cursor", 0))
	phase = int(d.get("phase", RoundTypes.Phase.NONE))
	if phase == RoundTypes.Phase.COMBAT:
		phase = RoundTypes.Phase.PREP
	dante_hp = int(d.get("dante_hp", RoundTypes.DANTE_MAX_HP))
	dante_max_hp = int(d.get("dante_max_hp", RoundTypes.DANTE_MAX_HP))
	win_streak = int(d.get("win_streak", 0))
	lose_streak = int(d.get("lose_streak", 0))
	timer_enabled = bool(d.get("timer_enabled", true))
	time_left = float(d.get("time_left", 0.0))
	sub_step = int(d.get("sub_step", 0))
	last_won = bool(d.get("last_won", false))
	rank = int(d.get("rank", 0))
	last_income = {}
	for k in Dictionary(d.get("last_income", {})):
		last_income[String(k)] = int(d["last_income"][k])
	route = RouteGenerator.normalize(Dictionary(d.get("route", {})))
	var rd := Dictionary(d.get("roster", {}))
	if roster == null or roster is RivalRoster:
		roster = RivalRoster.from_dict(rd)
	else:
		roster.load_from_dict(rd)


# ------------------------------------------------------------------ 내부

func _enter_choice(info: RoundInfo, payload: Dictionary) -> void:
	phase = RoundTypes.Phase.CHOICE
	phase_changed.emit(info, phase)
	choice_requested.emit(info, payload)


func _enter_prep(info: RoundInfo) -> void:
	phase = RoundTypes.Phase.PREP
	time_left = info.prep_sec
	phase_changed.emit(info, phase)
	prep_tick.emit(time_left)


func _resolve_flex(info: RoundInfo, result: Dictionary) -> void:
	var picked := RouteGenerator.choose_lane(route, int(result.get("lane", -1)))
	if picked.is_empty():
		push_warning("RoundDirector: invalid FLEX lane %s" % str(result.get("lane", -1)))
		return
	info.resolved_type = int(picked["type"])
	info.event_id = String(picked["event_id"])
	if info.is_combat():
		info.encounter_id = _resolved_encounter_id(info)
		_enter_prep(info)
		return
	sub_step = 1
	if info.resolved_type == RoundTypes.RoundType.EVENT:
		choice_requested.emit(info, {"kind": "event", "event_id": info.event_id})
	elif info.resolved_type == RoundTypes.RoundType.REST:
		choice_requested.emit(info, {"kind": "rest"})


func _finish_non_battle(info: RoundInfo, result: Dictionary) -> void:
	last_won = true
	last_income = _income_packet(info, true)
	var summary := {
		"won": true,
		"damage": 0,
		"loot": [],
		"choice": result.duplicate(),
		"reward_gold": RoundRules.reward_gold(info, true),
		"shards_gained": 0,
		"income": last_income.duplicate(),
		"rivals": _roster_snapshot(),
		"rival": {},
		"others": [],
		"dante_hp": dante_hp,
	}
	phase = RoundTypes.Phase.RESULT
	phase_changed.emit(info, phase)
	round_resolved.emit(info, summary)


func _income_packet(info: RoundInfo, won: bool) -> Dictionary:
	return {
		"base": info.base_income,
		"gold_reward": RoundRules.reward_gold(info, won),
		"passive_xp": RoundRules.passive_xp(info),
		"free_reroll": 1 if RoundRules.grants_free_reroll(info) else 0,
		"streak_bonus": _streak_bonus(),
	}


func _record_streak(won: bool) -> void:
	if won:
		win_streak += 1
		lose_streak = 0
	else:
		win_streak = 0
		lose_streak += 1


func _streak_bonus() -> int:
	var s := maxi(win_streak, lose_streak)
	if s >= 6:
		return 3
	if s >= 4:
		return 2
	if s >= 2:
		return 1
	return 0


func _pick_opponent_id(info: RoundInfo) -> String:
	var picked = roster.pick_opponent(info.label, dante_hp)
	if picked == null:
		return RoundTypes.MIRROR_ECHO_ID
	var id := String(picked.id) if picked is RivalState else String(picked)
	return id if id != "" else RoundTypes.MIRROR_ECHO_ID


## 로스터 스냅샷 [{"id","hp","alive"}]. 목업이 snapshot()을 주지 않으면 rivals 배열에서 만든다.
func _roster_snapshot() -> Array:
	if roster.has_method("snapshot"):
		return roster.snapshot()
	var out: Array = []
	for r in roster.rivals:
		out.append({"id": String(r.id), "hp": int(r.hp), "alive": bool(r.alive)})
	return out


func _placement() -> int:
	if roster.has_method("player_placement"):
		return int(roster.player_placement(dante_hp))
	var n := 0
	for r in _roster_snapshot():
		if bool(r["alive"]) and (dante_hp <= 0 or int(r["hp"]) > dante_hp):
			n += 1
	return n + 1


func _roster_to_dict() -> Dictionary:
	if roster.has_method("to_dict"):
		return roster.to_dict()
	return roster.save_to_dict()


func _resolved_encounter_id(info: RoundInfo) -> String:
	var key := info.label.replace("-", "_")
	if info.resolved_type == RoundTypes.RoundType.ELITE:
		return "elite_" + key
	return "creep_" + key


func _hp_order() -> Array:
	var alive: Array = []
	for r in _roster_snapshot():
		if bool(r["alive"]):
			alive.append(r)
	alive.sort_custom(func(a, b): return int(a["hp"]) < int(b["hp"]))
	var ids: Array = []
	for r in alive:
		ids.append(String(r["id"]))
	return ids


func _enemy_setup(info: RoundInfo) -> Array:
	if encounter_builder != null and encounter_builder.has_method("build"):
		return encounter_builder.build(info, info.opponent_id)
	if info.effective_type() == RoundTypes.RoundType.VS:
		return _mirror_board(_board_of(info.opponent_id))
	return []


func _board_of(id: String) -> Array:
	if roster.has_method("board_of"):
		return roster.board_of(id)
	var r = roster.get_rival(id)
	return r.board if r != null else []


## 라이벌 board(GameState 형식, row*4+col)를 전장 x 4..7로 좌우 반전.
func _mirror_board(board: Array) -> Array:
	var out: Array = []
	for idx in range(board.size()):
		var e = board[idx]
		if e == null:
			continue
		var col := idx % 4
		var row := idx / 4
		out.append({"unit_id": String(e["unit_id"]), "star": int(e["star"]),
			"gifts": e.get("gifts", []), "cell": Vector2i(7 - col, row)})
	return out


func _modifiers(info: RoundInfo) -> Dictionary:
	return {
		"round_label": info.label,
		"battle_cap": info.battle_cap,
		"power_index": info.power_index,
		"is_vs": info.effective_type() == RoundTypes.RoundType.VS,
		"opponent_id": info.opponent_id,
		"enemy_kw_tier_cap": 1 if info.stage == 1 else -1,
	}
