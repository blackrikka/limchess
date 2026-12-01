class_name RoundSchedule extends RefCounted
## 25라운드 고정 일정 (FORMAT_REDESIGN §1.2). 이 표가 일정의 유일한 데이터 출처.
## 행: [label, type, prep_sec, battle_cap, base_income, power_index, reward_gold, encounter_id, reward_id]


static func build_run() -> Array[RoundInfo]:
	var out: Array[RoundInfo] = []
	var rows := _rows()
	for i in range(rows.size()):
		var r: Array = rows[i]
		var info := RoundInfo.new()
		info.label = String(r[0])
		var parts := info.label.split("-")
		info.stage = int(parts[0])
		info.index_in_stage = int(parts[1])
		info.global_index = i
		info.type = int(r[1])
		info.resolved_type = info.type
		info.prep_sec = float(r[2])
		info.battle_cap = float(r[3])
		info.base_income = int(r[4])
		info.power_index = float(r[5])
		info.reward_gold = int(r[6])
		info.encounter_id = String(r[7])
		info.reward_id = String(r[8])
		out.append(info)
	return out


static func label_of(stage: int, idx: int) -> String:
	return "%d-%d" % [stage, idx]


static func _rows() -> Array:
	var C := RoundTypes.RoundType.CREEP
	var V := RoundTypes.RoundType.VS
	var F := RoundTypes.RoundType.FLEX
	var B := RoundTypes.RoundType.BOSS
	var K := RoundTypes.RoundType.CAROUSEL
	return [
		# 1층 (9라운드)
		["1-1", RoundTypes.RoundType.OPENING, 20, 0, 0, 0.0, 0, "", "opening_pick"],
		["1-2", C, 20, 30, 2, 2.0, 3, "creep_1_2", "loot_1_2"],
		["1-3", C, 25, 30, 2, 3.0, 2, "creep_1_3", "loot_1_3"],
		["1-4", C, 25, 35, 3, 4.5, 3, "creep_1_4", "loot_1_4"],
		["1-5", V, 30, 40, 5, 0.0, 1, "", "vs_win"],
		["1-6", F, 25, 35, 5, 6.0, 0, "", ""],
		["1-7", V, 30, 40, 5, 0.0, 1, "", "vs_win"],
		["1-8", V, 30, 40, 5, 0.0, 1, "", "vs_win"],
		["1-9", B, 40, 60, 5, 9.0, 6, "boss_f1", "boss_f1_clear"],
		# 2층 (8라운드)
		["2-1", V, 30, 40, 5, 0.0, 1, "", "vs_win"],
		["2-2", V, 30, 40, 5, 0.0, 1, "", "vs_win"],
		["2-3", F, 25, 40, 5, 11.0, 0, "", ""],
		["2-4", V, 30, 40, 5, 0.0, 1, "", "vs_win"],
		["2-5", K, 25, 0, 5, 0.0, 0, "", "carousel_2"],
		["2-6", V, 30, 40, 5, 0.0, 1, "", "vs_win"],
		["2-7", F, 25, 40, 5, 14.0, 0, "", ""],
		["2-8", B, 40, 60, 5, 17.0, 0, "boss_f2", "boss_f2_clear"],
		# 3층 (8라운드)
		["3-1", V, 30, 45, 5, 0.0, 1, "", "vs_win"],
		["3-2", V, 30, 45, 5, 0.0, 1, "", "vs_win"],
		["3-3", F, 25, 45, 5, 20.0, 0, "", ""],
		["3-4", V, 30, 45, 5, 0.0, 1, "", "vs_win"],
		["3-5", K, 25, 0, 5, 0.0, 0, "", "carousel_3"],
		["3-6", V, 30, 45, 5, 0.0, 1, "", "vs_win"],
		["3-7", F, 30, 45, 5, 24.0, 0, "", ""],
		["3-8", B, 45, 75, 0, 28.0, 0, "boss_f3", "final_boss"],
	]
