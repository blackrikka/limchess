extends Node
## 데이터 검사 (헤드리스). KEYWORD_DESIGN §10.2 WP-D 수용 테스트 + §6 프로필 · 시너지 설명 수치 검사.
## 실행: godot --headless --path /home/user/limchess res://scripts/dev/test_data.tscn
## 종료 코드: 실패가 없으면 0, 있으면 1.

const T_EVERY := 0
const T_HEADS := 1
const T_LAST := 2

var _passes := 0
var _fails := 0
var _skills: Dictionary = {}


func _ready() -> void:
	call_deferred("_run")


func check(cond: bool, msg: String) -> void:
	if cond:
		_passes += 1
		print("  PASS  %s" % msg)
	else:
		_fails += 1
		print("  FAIL  %s" % msg)


func _run() -> void:
	await get_tree().process_frame
	print("== data check start")
	_skills = SkillTable.build_all()
	_test_skill_fields()
	_test_profiles()
	_test_overrides()
	_test_enemy_gregor_keywords()
	_test_unit_consistency()
	_test_unit_ids()
	_test_synergies()
	print("== result: %d passed, %d failed" % [_passes, _fails])
	get_tree().quit(1 if _fails > 0 else 0)


func _dr():
	return get_tree().root.get_node_or_null("DataRegistry")


func _has(s: String, needle: String) -> bool:
	return s.find(needle) >= 0


# ---------------------------------------------------------------- 1) 스킬 필드 일반 규칙

func _test_skill_fields() -> void:
	print("[skill fields]")
	var bad_trigger := []
	var bad_frames := []
	var nonkw_nonzero := []
	for key in _skills:
		var sk: SkillData = _skills[key]
		if sk.keyword_type != Enums.Keyword.NONE and not [0, 1, 2].has(sk.kw_trigger):
			bad_trigger.append(key)
		if sk.hit_frames.size() != sk.coin_count:
			bad_frames.append(key)
		if sk.keyword_type == Enums.Keyword.NONE and (sk.potency_apply != 0 or sk.count_apply != 0):
			nonkw_nonzero.append(key)
	check(bad_trigger.is_empty(), "every keyword skill has kw_trigger in {0,1,2} (bad: %s)" % str(bad_trigger))
	check(bad_frames.is_empty(), "hit_frames length == coin_count for all skills (bad: %s)" % str(bad_frames))
	check(nonkw_nonzero.is_empty(), "NONE skills have potency/count 0 (bad: %s)" % str(nonkw_nonzero))
	# 기대값은 명세 표에서 도출한다(하드코딩 금지): 직접 쓴 플레이어/몬스터 명세 + PersonaUnits 적 행 수.
	var skill_uids := {}
	for key in _skills:
		skill_uids[String(key).get_slice(".", 0)] = true
	var want_units: int = SkillTable._specs().size() + PersonaUnits.skill_specs().size()
	check(skill_uids.size() == want_units, "skill table covers every spec'd unit (%d, want %d)" % [skill_uids.size(), want_units])
	check(_skills.size() == want_units * SkillTable.SLOTS.size(), "skill table has 4 slots per unit (%d entries = %d units x 4)" % [_skills.size(), want_units])
	var missing_slots := []
	for uid in skill_uids:
		for slot in SkillTable.SLOTS:
			if not _skills.has("%s.%s" % [uid, slot]):
				missing_slots.append("%s.%s" % [uid, slot])
	check(missing_slots.is_empty(), "every spec'd unit has s1/s2/s3/u4 (missing %s)" % str(missing_slots.slice(0, 5)))


# ---------------------------------------------------------------- 2) §6.1 프로필

func _slot(uid: String, slot: String) -> SkillData:
	return _skills["%s.%s" % [uid, slot]] as SkillData


func _expect(uid: String, slot: String, kw: int, p: int, c: int, trig: int) -> bool:
	var sk := _slot(uid, slot)
	if sk == null:
		return false
	return sk.keyword_type == kw and sk.potency_apply == p and sk.count_apply == c and sk.kw_trigger == trig


func _expect_profile(uid: String, kw: int, rows: Array, label: String) -> void:
	var ok := true
	var slots := ["s1", "s2", "s3", "u4"]
	for i in range(4):
		var r: Array = rows[i]
		if not _expect(uid, slots[i], kw, int(r[0]), int(r[1]), int(r[2])):
			ok = false
			print("    mismatch %s.%s" % [uid, slots[i]])
	check(ok, "profile %s on %s matches §6.1" % [label, uid])


func _test_profiles() -> void:
	print("[profiles §6.1]")
	var burn := [[1, 2, T_HEADS], [1, 1, T_EVERY], [2, 1, T_EVERY], [2, 2, T_EVERY]]
	var bleed := burn
	var rupture := [[1, 2, T_HEADS], [1, 1, T_EVERY], [2, 2, T_EVERY], [3, 2, T_EVERY]]
	var tremor := [[1, 1, T_HEADS], [2, 1, T_EVERY], [2, 1, T_EVERY], [3, 2, T_EVERY]]
	var sinking := [[1, 2, T_HEADS], [1, 1, T_EVERY], [2, 1, T_EVERY], [2, 2, T_EVERY]]
	var poise := [[1, 1, T_HEADS], [3, 2, T_LAST], [4, 3, T_LAST], [5, 4, T_LAST]]
	var charge := [[3, 0, T_LAST], [0, 0, T_LAST], [0, 0, T_LAST], [0, 0, T_LAST]]
	_expect_profile("lcb_meursault", Enums.Keyword.BURN, burn, "BURN")
	_expect_profile("lcb_donquixote", Enums.Keyword.BLEED, bleed, "BLEED")
	_expect_profile("lcb_gregor", Enums.Keyword.RUPTURE, rupture, "RUPTURE")
	_expect_profile("zwei_gregor", Enums.Keyword.TREMOR, tremor, "TREMOR")
	_expect_profile("edgar_heir_gregor", Enums.Keyword.SINKING, sinking, "SINKING")
	_expect_profile("monster_ryogopa_assistant_gregor", Enums.Keyword.POISE, poise, "POISE(self)")
	_expect_profile("lcb_heathcliff", Enums.Keyword.CHARGE, charge, "CHARGE(self)")

	# burst / surge 플래그
	var burst_ok := true
	for uid in ["zwei_gregor", "monster_lobotomy_lamp_ego_gregor"]:
		burst_ok = burst_ok and not _slot(uid, "s1").burst
		for slot in ["s2", "s3", "u4"]:
			burst_ok = burst_ok and _slot(uid, slot).burst
	check(burst_ok, "TREMOR units: burst on s2/s3/u4 only")
	var surge_ok := true
	for uid in ["edgar_heir_gregor", "monster_tarae_nest_b2f_gregor"]:
		surge_ok = surge_ok and not _slot(uid, "s1").surge
		for slot in ["s2", "s3", "u4"]:
			surge_ok = surge_ok and _slot(uid, slot).surge
	check(surge_ok, "SINKING units: surge on s2/s3/u4 only")
	var flags_elsewhere := true
	for key in _skills:
		var sk: SkillData = _skills[key]
		if (sk.burst or sk.surge) and sk.keyword_type != Enums.Keyword.TREMOR and sk.keyword_type != Enums.Keyword.SINKING:
			flags_elsewhere = false
	check(flags_elsewhere, "burst/surge only on TREMOR/SINKING skills")


# ---------------------------------------------------------------- 3) §6.2 플레이어 오버라이드

func _test_overrides() -> void:
	print("[overrides §6.2]")
	check(_expect("liu_gregor", "s1", Enums.Keyword.BURN, 1, 3, T_HEADS), "liu_gregor s1 = 1/3 HEADS")
	check(_expect("liu_gregor", "s2", Enums.Keyword.BURN, 1, 1, T_EVERY), "liu_gregor s2 keeps BURN profile")
	check(_expect("liu_ishmael", "s2", Enums.Keyword.BURN, 2, 1, T_EVERY), "liu_ishmael s2 = 2/1 EVERY")
	check(_expect("liu_roja", "s3", Enums.Keyword.BURN, 3, 1, T_EVERY), "liu_roja s3 = 3/1 EVERY")
	check(_expect("otis_barber", "s1", Enums.Keyword.BLEED, 1, 3, T_HEADS), "otis_barber s1 = 1/3 HEADS")
	check(_expect("gregor_priest", "s3", Enums.Keyword.BLEED, 2, 2, T_EVERY), "gregor_priest s3 = 2/2 EVERY")
	check(_expect("roja_princess", "s3", Enums.Keyword.BLEED, 3, 2, T_EVERY), "roja_princess s3 = 3/2 EVERY")
	check(_expect("w_donquixote", "s1", Enums.Keyword.CHARGE, 4, 0, T_LAST), "w_donquixote s1 = 4/0 LAST")
	check(_expect("w_donquixote", "s2", Enums.Keyword.CHARGE, 0, 0, T_LAST), "w_donquixote s2 keeps CHARGE profile")


# ---------------------------------------------------------------- 4) §6.3 적 전용 그레고르 키워드

func _test_enemy_gregor_keywords() -> void:
	print("[enemy gregor keywords §6.3]")
	check(_expect("monster_g_chief_gregor", "s1", Enums.Keyword.RUPTURE, 1, 2, T_HEADS),
		"chief gregor s1 = RUPTURE 1/2 HEADS")
	var chief_only_s1 := true
	for slot in ["s2", "s3", "u4"]:
		chief_only_s1 = chief_only_s1 and _slot("monster_g_chief_gregor", slot).keyword_type == Enums.Keyword.NONE
	check(chief_only_s1, "chief gregor: keyword only on s1")
	check(_expect("monster_firefist_survivor_gregor", "s1", Enums.Keyword.BURN, 1, 2, T_HEADS), "firefist BURN profile kept")
	check(_expect("monster_twin_hook_pirate_vice_gregor", "s2", Enums.Keyword.BLEED, 1, 1, T_EVERY), "twin_hook BLEED profile kept")
	check(_expect("monster_heukunhoe_vice_gregor", "s1", Enums.Keyword.BLEED, 1, 2, T_HEADS), "heukunhoe vice = BLEED")
	check(_expect("monster_tarae_nest_b2f_gregor", "s2", Enums.Keyword.SINKING, 1, 1, T_EVERY), "tarae = SINKING")
	check(_expect("monster_rose_spanner_fixer_gregor", "s1", Enums.Keyword.CHARGE, 3, 0, T_LAST), "rose spanner = CHARGE")
	check(_expect("monster_lce_ego_aedd_gregor", "s1", Enums.Keyword.BURN, 1, 2, T_HEADS), "AEDD elite keeps BURN")
	check(_expect("monster_heuksu_sa_gregor", "s1", Enums.Keyword.BLEED, 1, 2, T_HEADS), "heuksu sa elite keeps BLEED")
	check(_expect("monster_night_awl_capitano_gregor", "s1", Enums.Keyword.CHARGE, 3, 0, T_LAST), "night awl elite keeps CHARGE")
	check(_expect("monster_dawn_office_head_gregor", "s1", Enums.Keyword.RUPTURE, 1, 2, T_HEADS), "dawn office elite keeps RUPTURE")
	check(_expect("monster_lobotomy_lamp_ego_gregor", "s1", Enums.Keyword.TREMOR, 1, 1, T_HEADS), "lobotomy lamp elite keeps TREMOR")


# ---------------------------------------------------------------- 5) 유닛 ↔ 스킬 일관성

func _all_units() -> Array:
	var skills := SkillTable.build_all()
	var out: Array = []
	out.append_array(UnitTable.build_roster(skills))
	out.append_array(UnitTable.build_enemies(skills))
	out.append_array(UnitTable.build_enemy_personas(skills))
	return out


func _test_unit_consistency() -> void:
	print("[unit / skill consistency]")
	var units := _all_units()
	var tag_mismatch := []
	var attack_not_heads := []
	var burst_wrong := []
	var self_c_negative := []
	for u in units:
		var ud: UnitData = u
		if ud.keyword_tags.size() > 0:
			if ud.skill_1.keyword_type != ud.keyword_tags[0]:
				tag_mismatch.append(ud.unit_id)
		var kw := ud.skill_1.keyword_type
		if kw in [Enums.Keyword.BURN, Enums.Keyword.BLEED, Enums.Keyword.TREMOR, Enums.Keyword.RUPTURE, Enums.Keyword.SINKING]:
			if ud.skill_1.kw_trigger != T_HEADS:
				attack_not_heads.append(ud.unit_id)
		for sk in [ud.skill_1, ud.skill_2, ud.skill_3, ud.uptie4_skill_3]:
			if sk.count_apply < 0 or sk.potency_apply < 0:
				self_c_negative.append(ud.unit_id)
			if sk.burst and sk.keyword_type != Enums.Keyword.TREMOR:
				burst_wrong.append(ud.unit_id)
	check(tag_mismatch.is_empty(), "unit keyword_tags[0] == skill_1.keyword_type (bad: %s)" % str(tag_mismatch))
	check(attack_not_heads.is_empty(), "attacking keyword s1 uses HEADS (bad: %s)" % str(attack_not_heads))
	check(burst_wrong.is_empty(), "burst only on TREMOR units (bad: %s)" % str(burst_wrong))
	check(self_c_negative.is_empty(), "no negative p/c in any skill (bad: %s)" % str(self_c_negative))
	var zwei: UnitData = null
	for u in units:
		if (u as UnitData).unit_id == "zwei_gregor":
			zwei = u
	check(zwei != null and zwei.stagger_thresholds.size() == 1 and is_equal_approx(zwei.stagger_thresholds[0], 0.6),
		"zwei_gregor keeps stagger threshold [0.6]")


# ---------------------------------------------------------------- 6) id 해석 · 개수

func _resolve(uid: String) -> UnitData:
	var dr = _dr()
	if dr != null:
		return dr.get_unit(uid)
	for u in _all_units():
		if (u as UnitData).unit_id == uid:
			return u
	return null


func _test_unit_ids() -> void:
	print("[unit ids]")
	var roster_ids := [
		"lcb_meursault", "lcb_donquixote", "lcb_heathcliff",
		"liu_gregor", "liu_ishmael", "liu_roja",
		"otis_barber", "gregor_priest", "roja_princess",
		"w_faust", "w_ryoshu", "w_donquixote",
		"lcb_gregor", "zwei_gregor", "edgar_heir_gregor",
	]
	var enemy_ids := ["monster_hound", "monster_thug", "boss_nchromer"]
	var gregor_ids := [
		"monster_g_chief_gregor", "monster_ryogopa_assistant_gregor", "monster_rose_spanner_fixer_gregor",
		"monster_firefist_survivor_gregor", "monster_twin_hook_pirate_vice_gregor", "monster_heukunhoe_vice_gregor",
		"monster_tarae_nest_b2f_gregor", "monster_lce_ego_aedd_gregor", "monster_heuksu_sa_gregor",
		"monster_night_awl_capitano_gregor", "monster_dawn_office_head_gregor", "monster_lobotomy_lamp_ego_gregor",
	]
	var skills := SkillTable.build_all()
	check(UnitTable.build_roster(skills).size() == 15, "build_roster returns 15 player units")
	check(UnitTable.build_enemies(skills).size() == 3, "build_enemies returns 2 monsters + 1 boss")
	check(UnitTable.build_enemy_gregors(skills).size() == 12, "build_enemy_gregors returns 12 units")
	var unresolved := []
	var missing_skill := []
	for uid in roster_ids + enemy_ids + gregor_ids:
		var ud := _resolve(uid)
		if ud == null:
			unresolved.append(uid)
			continue
		for sk in [ud.skill_1, ud.skill_2, ud.skill_3, ud.uptie4_skill_3]:
			if sk == null or sk.skill_name == "":
				missing_skill.append(uid)
	check(unresolved.is_empty(), "player 15 + monsters 2 + boss 1 + enemy gregors 12 resolve (missing: %s)" % str(unresolved))
	check(missing_skill.is_empty(), "every resolved unit has 4 named skills (bad: %s)" % str(missing_skill))


# ---------------------------------------------------------------- 7) 시너지 테이블

func _test_synergies() -> void:
	print("[synergies]")
	var list: Array[SynergyData] = SynergyTable.build_all()
	check(list.size() == 16, "synergy table has 16 entries (%d)" % list.size())
	var by_id := {}
	var dup := false
	for s in list:
		if by_id.has(s.synergy_id):
			dup = true
		by_id[s.synergy_id] = s
	check(not dup, "synergy_id values are unique")

	var bad_len := []
	for s in list:
		if s.tier_descriptions.size() != s.thresholds.size():
			bad_len.append(s.synergy_id)
	check(bad_len.is_empty(), "tier_descriptions.size() == thresholds.size() (bad: %s)" % str(bad_len))

	var required := ["LCB", "BURN", "BLEED", "CHARGE", "RUPTURE", "TREMOR", "SINKING", "POISE",
		"THEME_LIU", "THEME_LAMANCHALAND", "THEME_WSHIP", "THEME_ZWEI", "THEME_WUTHERING",
		"THEME_HEUKSU", "THEME_GEOMGYE", "DANTE_CLOCK"]
	var missing := []
	for rid in required:
		if not by_id.has(rid):
			missing.append(rid)
	check(missing.is_empty(), "all required synergy ids present (missing: %s)" % str(missing))

	var dr = _dr()
	if dr != null:
		var unresolved := []
		for rid in required:
			if dr.get_synergy(rid) == null:
				unresolved.append(rid)
		check(unresolved.is_empty(), "DataRegistry.get_synergy resolves all required ids (missing: %s)" % str(unresolved))

	if by_id.has("DANTE_CLOCK"):
		var dc: SynergyData = by_id["DANTE_CLOCK"]
		check(dc.kind == 3 and dc.thresholds == [6, 9] and dc.thresholds.size() == 2,
			"DANTE_CLOCK kind 3, thresholds [6,9]")
	for kw_id in ["BURN", "BLEED", "CHARGE", "RUPTURE", "TREMOR", "SINKING", "POISE"]:
		if by_id.has(kw_id):
			var ks: SynergyData = by_id[kw_id]
			check(ks.kind == 1 and ks.thresholds == [2, 4, 6], "%s keyword synergy thresholds [2,4,6]" % kw_id)
	for th_id in ["THEME_LIU", "THEME_LAMANCHALAND", "THEME_WSHIP", "THEME_ZWEI", "THEME_WUTHERING", "THEME_HEUKSU", "THEME_GEOMGYE"]:
		if by_id.has(th_id):
			var ts: SynergyData = by_id[th_id]
			check(ts.kind == 2 and ts.thresholds == [2, 3], "%s theme thresholds [2,3]" % th_id)

	# 설명 문구가 설계 수치와 맞는지 (대표 수치 스팟 체크)
	var spot := [
		["LCB", 2, "+4"], ["LCB", 1, "+2"],
		["BURN", 0, "p +1"], ["BURN", 1, "0.5초"],
		["BLEED", 0, "×1.25"], ["BLEED", 2, "×1.35"],
		["CHARGE", 0, "k 0.04"], ["CHARGE", 2, "×1.80"],
		["RUPTURE", 1, "35%"], ["RUPTURE", 2, "확정 치명"],
		["TREMOR", 0, "4%"], ["TREMOR", 2, "×1.30"],
		["SINKING", 0, "-30"], ["SINKING", 1, "×1.5"],
		["POISE", 0, "p +1"], ["POISE", 2, "20"],
		["THEME_LIU", 0, "+10%"], ["THEME_LIU", 1, "+20%"],
		["THEME_LAMANCHALAND", 0, "+15"], ["THEME_LAMANCHALAND", 1, "+30"],
		["THEME_WSHIP", 0, "×1.15"], ["THEME_WSHIP", 1, "×1.30"],
		["THEME_ZWEI", 0, "15%"], ["THEME_ZWEI", 1, "25%"],
		["THEME_WUTHERING", 0, "-10"], ["THEME_WUTHERING", 1, "-20"],
		["THEME_HEUKSU", 0, "+30%"], ["THEME_GEOMGYE", 0, "35%"],
		["DANTE_CLOCK", 0, "+8%"], ["DANTE_CLOCK", 1, "+15%"],
	]
	var spot_bad := []
	for row in spot:
		var sid: String = row[0]
		if not by_id.has(sid):
			spot_bad.append(sid)
			continue
		var descs: Array[String] = (by_id[sid] as SynergyData).tier_descriptions
		if int(row[1]) >= descs.size() or not _has(descs[int(row[1])], String(row[2])):
			spot_bad.append("%s[%d]:%s" % [sid, int(row[1]), row[2]])
	check(spot_bad.is_empty(), "tier descriptions contain the design numbers (bad: %s)" % str(spot_bad))


