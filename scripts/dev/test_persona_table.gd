extends Node
## 페르소나 테이블 검사 (헤드리스): PersonaUnits 행 ↔ DataRegistry ↔ persona_map.json ↔ assets/sprites 일치,
## 상점 풀 불변, 적 풀·편성 유효성(전 층·열·노드), 스킬 코인/키워드 반영, 스프라이트 변형·폴백 API.
## assets/sprites 가 없으면 스프라이트 검사는 SKIP (데이터 검사는 항상 실행).
## 실행: godot --headless --path /home/user/limchess res://scripts/dev/test_persona_table.tscn
## 종료 코드: 실패가 없으면 0, 있으면 1.

const PROBE_SKIN := "lcb_gregor"   # 스킨이 있으면 assets가 있는 것으로 본다
const DQ_MASKED := "monster_t_collector_donquixote"   # Masked_ 변형, star 2+ 자동 선택
const DQ_PROCURATION := "monster_gumji_proxy_donquixote"  # default_variant = procuration
const DQ_ENHANCED := "monster_lamancha_jangsil_donquixote"  # skill_1/2_enhanced, counter, counter_pose
const DQ_REVERSED_3B := "monster_lobotomy_love_hate_donquixote"  # skill_3b
const DQ_NO_SKILL3 := "monster_wedge_office_donquixote"  # skill_3 missing -> skill_2 fallback

var _passes := 0
var _fails := 0
var _skips := 0


func _ready() -> void:
	call_deferred("_run")


func _check(cond: bool, msg: String) -> void:
	if cond:
		_passes += 1
		print("  PASS  %s" % msg)
	else:
		_fails += 1
		print("  FAIL  %s" % msg)


func _skip(msg: String) -> void:
	_skips += 1
	print("  SKIP  %s" % msg)


func _dr():
	return get_tree().root.get_node("/root/DataRegistry")


func _gs():
	return get_tree().root.get_node("/root/GameState")


func _run() -> void:
	await get_tree().process_frame
	print("== persona table check start")
	_test_table_rows()
	_test_persona_map_consistency()
	_test_shop_pool()
	_test_pools()
	_test_enemy_builders()
	_test_skill_numbers()
	_test_enemy_balance()
	_test_sprites()
	print("== result: %d passed, %d failed, %d skipped" % [_passes, _fails, _skips])
	get_tree().quit(1 if _fails > 0 else 0)


# ---------------------------------------------------------------- 1) 행 ↔ 유닛

func _test_table_rows() -> void:
	print("[persona table rows]")
	var rows := PersonaUnits.rows()
	_check(rows.size() == _map_count(), "PersonaUnits rows match persona_map.json entries (%d rows, %d entries)" % [rows.size(), _map_count()])
	var keys := {}
	var uids := {}
	var unresolved := []
	var bad_roles := []
	for r in rows:
		keys[r["key"]] = true
		uids[r["unit_id"]] = true
		if _dr().get_unit(String(r["unit_id"])) == null:
			unresolved.append(r["unit_id"])
		var role := String(r["role"])
		if role != "player" and role not in ["enemy_normal", "enemy_elite", "enemy_boss_escort"]:
			bad_roles.append(role)
	_check(keys.size() == rows.size(), "persona keys are unique (%d)" % keys.size())
	_check(uids.size() == rows.size(), "unit ids are unique (%d)" % uids.size())
	_check(unresolved.is_empty(), "every row's unit_id resolves via DataRegistry.get_unit (missing %s)" % str(unresolved))
	_check(bad_roles.is_empty(), "every row has a known role (bad %s)" % str(bad_roles))

	var enemy_rows := PersonaUnits.enemy_rows()
	_check(enemy_rows.size() == _count_enemy_rows(rows), "enemy-only persona rows match the table (%d)" % enemy_rows.size())
	var sinner_bad := 0
	var stat_bad := 0
	var coin_bad := 0
	for r in enemy_rows:
		var u: UnitData = _dr().get_unit(String(r["unit_id"]))
		if u == null:
			continue
		if u.sinner_id != -1 or not String(r["unit_id"]).begins_with("monster_"):
			sinner_bad += 1
		if u.base_hp != int(r["hp"]) or u.base_atk != int(r["atk"]) or u.cost != int(r["cost"]):
			stat_bad += 1
		if r.has("coins") and (u.skill_1.coin_count != int(r["coins"][0]) or u.skill_2.coin_count != int(r["coins"][1]) or u.skill_3.coin_count != int(r["coins"][2])):
			coin_bad += 1
	_check(sinner_bad == 0, "enemy rows: sinner_id -1 and monster_ id (bad %d)" % sinner_bad)
	_check(stat_bad == 0, "enemy rows: hp / atk / cost match the unit data (bad %d)" % stat_bad)
	_check(coin_bad == 0, "enemy rows with coins: skill coin_count matches the row (bad %d)" % coin_bad)

	var dq_enemy := 0
	for r in enemy_rows:
		if r["sinner"] == "donquixote":
			dq_enemy += 1
	_check(dq_enemy == 14, "14 enemy-only donquixote personas (%d)" % dq_enemy)


# ---------------------------------------------------------------- 2) persona_map.json 일치

func _test_persona_map_consistency() -> void:
	print("[persona_map.json consistency]")
	var f := FileAccess.open("res://tools/persona_map.json", FileAccess.READ)
	_check(f != null, "persona_map.json opens")
	if f == null:
		return
	var m: Dictionary = JSON.parse_string(f.get_as_text())
	var by_key := {}
	for folder in m:
		by_key[String((m[folder] as Dictionary)["persona_key"])] = [folder, String((m[folder] as Dictionary)["unit_id"])]
	var mismatch := []
	for r in PersonaUnits.rows():
		var k := String(r["key"])
		if not by_key.has(k):
			mismatch.append("no map entry for " + k)
			continue
		var pair: Array = by_key[k]
		if pair[0] != r["folder"] or pair[1] != r["unit_id"]:
			mismatch.append(k)
	_check(mismatch.is_empty(), "every PersonaUnits row matches persona_map.json folder / unit_id (%s)" % str(mismatch))
	_check(by_key.size() == PersonaUnits.rows().size(), "persona_map.json has exactly one entry per row (%d)" % by_key.size())


# ---------------------------------------------------------------- 3) 상점 풀 불변

func _test_shop_pool() -> void:
	print("[shop pool unchanged]")
	var bad := []
	for c in [1, 2, 3, 4]:
		for uid in _dr().units_of_cost(c):
			if String(uid.unit_id).begins_with("monster_") or String(uid.unit_id).begins_with("boss_"):
				bad.append(uid.unit_id)
	_check(bad.is_empty(), "no monster_/boss_ unit in any cost pool (%s)" % str(bad))
	_check(_dr().all_units().size() == 15, "player roster still has 15 units (%d)" % _dr().all_units().size())


# ---------------------------------------------------------------- 4) 풀

func _test_pools() -> void:
	print("[enemy pools]")
	var normal: Array[String] = _dr().enemy_normal_ids()
	var elite: Array[String] = _dr().enemy_elite_ids()
	var want_normal := PersonaUnits.unit_ids(PersonaUnits.ROLE_NORMAL).size()
	var want_elite := PersonaUnits.unit_ids(PersonaUnits.ROLE_ELITE).size()
	_check(normal.size() == want_normal, "enemy_normal_ids matches the table (%d, want %d)" % [normal.size(), want_normal])
	_check(elite.size() == want_elite, "enemy_elite_ids matches the table (%d, want %d)" % [elite.size(), want_elite])
	_check(DQ_ENHANCED in elite and DQ_MASKED in normal and DQ_PROCURATION in elite,
		"new donquixote personas are in the normal / elite pools (table-driven)")
	var overlap := 0
	for uid in normal:
		if uid in elite:
			overlap += 1
	_check(overlap == 0, "normal and elite pools do not overlap")
	_check(_dr().normal_gregor_ids().size() == 7 and _dr().elite_gregor_ids().size() == 5,
		"legacy gregor wrappers still return 7 normal / 5 elite")
	var boss_pool: Array[String] = _dr().enemy_pool(1, Enums.NodeType.BOSS)
	_check(DQ_ENHANCED in boss_pool and DQ_MASKED in boss_pool, "boss escort pool includes the new personas")
	var pool_bad := []
	for node_type in [Enums.NodeType.BATTLE, Enums.NodeType.ELITE, Enums.NodeType.BOSS]:
		for floor_no in [1, 2, 3]:
			for uid in _dr().enemy_pool(floor_no, node_type):
				if _dr().get_unit(uid) == null:
					pool_bad.append(uid)
	_check(pool_bad.is_empty(), "every enemy_pool id resolves on all floors and node types (%s)" % str(pool_bad))


# ---------------------------------------------------------------- 5) 편성 (EnemyBuilder / CreepBuilder)

func _test_enemy_builders() -> void:
	print("[enemy builders with the new pools]")
	seed(9091)
	var bad_ids := 0
	var bad_cells := 0
	var bad_count := 0
	var dup := 0
	var new_seen := 0
	var n := 0
	for floor_no in [1, 2, 3]:
		for col in range(8):
			for node_type in [Enums.NodeType.BATTLE, Enums.NodeType.ELITE, Enums.NodeType.BOSS]:
				for rep in range(10):
					var setup: Array = EnemyBuilder.build(floor_no, col, node_type)
					n += 1
					if setup.size() < 2 or setup.size() > 9:
						bad_count += 1
					var used := {}
					for e in setup:
						var uid := String(e["unit_id"])
						if _dr().get_unit(uid) == null:
							bad_ids += 1
						if uid.begins_with("monster_") and uid.ends_with("_donquixote"):
							new_seen += 1
						var c: Vector2i = e["cell"]
						if c.x < 4 or c.x > 7 or c.y < 0 or c.y > 3:
							bad_cells += 1
						if used.has(c):
							dup += 1
						used[c] = true
	_check(bad_ids == 0, "EnemyBuilder: all ids resolve over %d setups (bad %d)" % [n, bad_ids])
	_check(bad_cells == 0 and dup == 0, "EnemyBuilder: cells in range and unique (bad %d, dup %d)" % [bad_cells, dup])
	_check(bad_count == 0, "EnemyBuilder: setup sizes 2..9 (bad %d)" % bad_count)
	_check(new_seen > 0, "EnemyBuilder: new donquixote personas appear in rolls (%d)" % new_seen)

	var enc_ids := ["creep_1_2", "creep_1_3", "creep_1_4", "boss_f1", "boss_f2", "boss_f3",
		"creep_flex_1", "creep_flex_2", "creep_flex_3", "elite_1", "elite_2", "elite_3"]
	var creep_bad := []
	var creep_empty := []
	for eid in enc_ids:
		for rs in [1, 2, 3]:
			var sp: Array = CreepBuilder.build(eid, rs)
			if sp.is_empty():
				creep_empty.append(eid)
			for e in sp:
				if _dr().get_unit(String(e["unit_id"])) == null:
					creep_bad.append(e["unit_id"])
	_check(creep_empty.is_empty(), "CreepBuilder: every encounter builds a non-empty setup (%s)" % str(creep_empty))
	_check(creep_bad.is_empty(), "CreepBuilder: all encounter ids resolve (%s)" % str(creep_bad))


# ---------------------------------------------------------------- 6) 스킬 수치

func _test_skill_numbers() -> void:
	print("[skill numbers]")
	var u: UnitData = _dr().get_unit(DQ_ENHANCED)
	_check(u != null and u.skill_1 != null and u.skill_1.skill_name == "실장의 명령 봉", "lamancha jangsil skill_1 name comes from the table")
	_check(u != null and u.skill_1.keyword_type == Enums.Keyword.BLEED, "lamancha jangsil skill_1 carries BLEED")
	var g: UnitData = _dr().get_unit("monster_g_chief_gregor")
	_check(g != null and g.skill_1.keyword_type == Enums.Keyword.RUPTURE and g.skill_2.keyword_type == Enums.Keyword.NONE,
		"g_chief keeps its keyword on the basic attack only (kw slot limit 1)")
	var dup_spec := 0
	var seen := {}
	for spec in PersonaUnits.skill_specs():
		if seen.has(spec[0]):
			dup_spec += 1
		seen[spec[0]] = true
	_check(dup_spec == 0, "PersonaUnits skill specs have unique unit ids")


# ---------------------------------------------------------------- 7) 스프라이트 (assets 있을 때만)

func _test_sprites() -> void:
	print("[sprite variants / states]")
	# 없음 경로: 어떤 입력에도 크래시 없이 빈 값
	_check(SpriteLibrary.get_frames("no_such_unit_xyz") == null, "unknown unit: get_frames is null")
	_check(SpriteLibrary.get_variants("no_such_unit_xyz").is_empty(), "unknown unit: no variants")
	_check(SpriteLibrary.get_resolved_variant("no_such_unit_xyz", 2, "masked") == "", "unknown unit: resolved variant is empty")
	if not SpriteLibrary.has_skin(PROBE_SKIN):
		_skip("sprite variant / fallback checks (no assets/sprites present)")
		return
	var rows := PersonaUnits.rows()
	var no_skin := []
	for r in rows:
		if not SpriteLibrary.has_skin(String(r["unit_id"])):
			no_skin.append(r["unit_id"])
	_check(no_skin.is_empty(), "every persona unit has a skin (missing %s)" % str(no_skin))

	# 변형 선택
	_check(SpriteLibrary.get_variants(DQ_MASKED).has("masked"), "t_collector has the masked variant")
	_check(SpriteLibrary.get_resolved_variant(DQ_MASKED, 1) == "", "t_collector star 1 uses the plain set")
	_check(SpriteLibrary.get_resolved_variant(DQ_MASKED, 2) == "masked", "t_collector star 2 picks masked (variant_by_star)")
	_check(SpriteLibrary.get_resolved_variant(DQ_MASKED, 2, "") == "masked", "automatic variant equals star selection")
	_check(SpriteLibrary.get_resolved_variant(DQ_MASKED, 1, "masked") == "masked", "explicit variant wins over star")
	_check(SpriteLibrary.get_resolved_variant(DQ_MASKED, 1, "no_such") == "", "unknown explicit variant falls back to plain")
	_check(SpriteLibrary.get_resolved_variant(DQ_PROCURATION, 1) == "procuration", "gumji proxy default_variant = procuration")
	var sf_plain: SpriteFrames = SpriteLibrary.get_frames(DQ_MASKED, 1)
	var sf_mask: SpriteFrames = SpriteLibrary.get_frames(DQ_MASKED, 2)
	_check(sf_plain != null and sf_mask != null and sf_plain != sf_mask, "masked and plain frames are different resources")
	_check(sf_mask != null and sf_mask.has_animation("idle"), "masked set has an idle animation")
	_check(is_equal_approx(SpriteLibrary.get_scale_for_height(DQ_MASKED, 100.0, 1), SpriteLibrary.get_scale_for_height(DQ_MASKED, 100.0, 2)),
		"variant switch keeps the on-screen scale (shared reference height)")

	# 폴백 / 신규 상태
	var sf_proc: SpriteFrames = SpriteLibrary.get_frames(DQ_PROCURATION, 1)
	_check(sf_proc != null and sf_proc.has_animation("skill_3"), "gumji proxy (procuration default) has skill_3")
	var sf_wedge: SpriteFrames = SpriteLibrary.get_frames(DQ_NO_SKILL3, 1)
	_check(sf_wedge != null and sf_wedge.has_animation("skill_3"), "wedge office skill_3 is present as a fallback animation")
	_check(sf_wedge != null and sf_wedge.get_frame_count("skill_3") == sf_wedge.get_frame_count("skill_2"),
		"wedge office skill_3 falls back to the skill_2 frames")
	_check(not SpriteLibrary.has_real_state(DQ_NO_SKILL3, "skill_3"), "wedge office has no real skill_3 state")
	var sf_en: SpriteFrames = SpriteLibrary.get_frames(DQ_ENHANCED, 1)
	_check(sf_en != null and sf_en.has_animation("skill_1_enhanced") and sf_en.get_frame_count("skill_1_enhanced") > 1,
		"lamancha jangsil has skill_1_enhanced frames")
	_check(sf_en != null and sf_en.has_animation("counter") and sf_en.has_animation("counter_pose"),
		"lamancha jangsil has counter and counter_pose")
	_check(sf_en != null and sf_en.has_animation("skill1_pose"), "lamancha jangsil has skill1_pose")
	_check(sf_en != null and not sf_en.has_animation("skill_3b"), "lamancha jangsil has no skill_3b (no fallback)")
	var sf_lh: SpriteFrames = SpriteLibrary.get_frames(DQ_REVERSED_3B, 1)
	_check(sf_lh != null and sf_lh.has_animation("skill_3b") and sf_lh.get_frame_count("skill_3b") > 1,
		"love-hate persona has the skill_3b part")
	var sf_g: SpriteFrames = SpriteLibrary.get_frames("lcb_gregor", 1)
	_check(sf_g != null and sf_g.has_animation("special_guard") and sf_g.get_frame_count("special_guard") == sf_g.get_frame_count("guard"),
		"special_guard falls back to guard frames when the persona has none")
	var sf_t: SpriteFrames = SpriteLibrary.get_frames(DQ_MASKED, 1)
	_check(sf_t != null and sf_t.has_animation("special_guard") and sf_t.get_frame_count("special_guard") > 1,
		"t_collector has a real animated special_guard")
	_check(SpriteLibrary.get_state_scale(DQ_ENHANCED, "skill_1_enhanced", 100.0, 1) > 0.0,
		"state scale for an enhanced skill is positive")
	_check(SpriteLibrary.get_missing_states(DQ_NO_SKILL3).has("skill_3"), "wedge office reports skill_3 as missing")


# ---------------------------------------------------------------- 6b) 적 전용 행 밸런스 sanity

## 티어별 허용 범위(PersonaUnits 적 행의 현재 분포 + 여유). 범위를 벗어나면 행 값이 깨진 것으로 본다.
const TIER_BOUNDS := {
	"mon": {"hp": [400, 800], "atk": [40, 70]},
	"elite": {"hp": [900, 1300], "atk": [70, 95]},
}
const COIN_MIN := 2
const COIN_MAX := 5


func _test_enemy_balance() -> void:
	print("[enemy-only persona balance]")
	var enemy_rows := PersonaUnits.enemy_rows()
	var hp_bad := []
	var atk_bad := []
	var zero_bad := []
	var coin_bad := []
	var skill_bad := []
	var name_bad := []
	var kw_bad := []
	var cost_bad := []
	var tier_bad := []
	var keywords := Enums.Keyword.keys()
	for r in enemy_rows:
		var uid := String(r["unit_id"])
		var u: UnitData = _dr().get_unit(uid)
		if u == null:
			skill_bad.append(uid + " (no unit)")
			continue
		var tier := String(r["tier"])
		if not TIER_BOUNDS.has(tier):
			tier_bad.append("%s:%s" % [uid, tier])
			continue
		var b: Dictionary = TIER_BOUNDS[tier]
		if u.base_hp <= 0:
			zero_bad.append(uid)
		if u.base_hp < b["hp"][0] or u.base_hp > b["hp"][1]:
			hp_bad.append("%s=%d" % [uid, u.base_hp])
		if u.base_atk < b["atk"][0] or u.base_atk > b["atk"][1]:
			atk_bad.append("%s=%d" % [uid, u.base_atk])
		if u.cost < 1 or u.cost > 3:
			cost_bad.append("%s=%d" % [uid, u.cost])
		if String(u.display_name).strip_edges() == "":
			name_bad.append(uid)
		var slots := [u.skill_1, u.skill_2, u.skill_3]
		for i in range(slots.size()):
			var sk: SkillData = slots[i]
			if sk == null:
				skill_bad.append("%s.s%d missing" % [uid, i + 1])
				continue
			if sk.coin_count < COIN_MIN or sk.coin_count > COIN_MAX:
				coin_bad.append("%s.s%d=%d" % [uid, i + 1, sk.coin_count])
			if sk.skill_name.strip_edges() == "":
				name_bad.append("%s.s%d" % [uid, i + 1])
			if sk.hit_frames.size() != sk.coin_count:
				skill_bad.append("%s.s%d frames" % [uid, i + 1])
		var kw := String(r["kw"])
		if not keywords.has(kw):
			kw_bad.append("%s=%s" % [uid, kw])
	_check(tier_bad.is_empty(), "enemy rows use a known tier (bad %s)" % str(tier_bad.slice(0, 5)))
	_check(zero_bad.is_empty(), "enemy rows: base_hp > 0 (bad %s)" % str(zero_bad.slice(0, 5)))
	_check(hp_bad.is_empty(), "enemy rows: base_hp within tier bounds (%d out, e.g. %s)" % [hp_bad.size(), str(hp_bad.slice(0, 5))])
	_check(atk_bad.is_empty(), "enemy rows: base_atk within tier bounds (%d out, e.g. %s)" % [atk_bad.size(), str(atk_bad.slice(0, 5))])
	_check(cost_bad.is_empty(), "enemy rows: cost in 1..3 (bad %s)" % str(cost_bad.slice(0, 5)))
	_check(skill_bad.is_empty(), "enemy rows: 3 skills present with hit_frames == coin_count (bad %s)" % str(skill_bad.slice(0, 5)))
	_check(coin_bad.is_empty(), "enemy rows: every skill coin_count in %d..%d (bad %s)" % [COIN_MIN, COIN_MAX, str(coin_bad.slice(0, 5))])
	_check(name_bad.is_empty(), "enemy rows: display name and skill names non-empty (bad %s)" % str(name_bad.slice(0, 5)))
	_check(kw_bad.is_empty(), "enemy rows: keyword is a valid Enums.Keyword name (bad %s)" % str(kw_bad.slice(0, 5)))


func _map_count() -> int:
	var f := FileAccess.open("res://tools/persona_map.json", FileAccess.READ)
	if f == null:
		return -1
	var m: Dictionary = JSON.parse_string(f.get_as_text())
	return m.size()


func _count_enemy_rows(rows: Array) -> int:
	var n := 0
	for r in rows:
		if String(r["role"]).begins_with("enemy_"):
			n += 1
	return n
