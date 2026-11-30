class_name EventResolver
extends RefCounted
## 사건 선택지 결과 처리 (계약 5절). 비용(cost_gold/cost_hp)은 EventModal이 먼저 차감하고,
## 여기서는 result_id에 따른 효과만 적용한다. 결과 문구를 반환한다.


static func resolve(result_id: String) -> String:
	match result_id:
		"altar_burn_gift":
			return _altar_burn_gift()
		"altar_gamble":
			return _altar_gamble()
		"mirror_copy":
			return _mirror_copy()
		"mirror_exclude":
			return _mirror_exclude()
		"grave_half_power":
			GameState.battle_modifiers["clash_loss_half_power"] = true
			return "검의 무덤의 힘을 받았다. 합에서 패배해도 스킬 위력 50%로 발동한다."
		"grave_hp_for_mana":
			GameState.battle_modifiers["clash_win_team_mana"] = 15
			GameState.battle_modifiers["clash_win_team_sp"] = 5
			return "피의 대가로 힘을 얻었다. 합 승리 시 아군 마나 +15, SP +5."
		"pass_gold2":
			GameState.add_gold(2)
			return "엔케팔린 +2를 얻었다."
		"pass_free_reroll":
			GameState.free_rerolls += 1
			return "무료 리롤 1회를 얻었다."
		_:
			return "아무 일도 일어나지 않았다."


static func _altar_burn_gift() -> String:
	var gid: String = _find_gift_with_mod("burn_bonus")
	GameState.battle_modifiers["start_team_sp"] = 10
	if gid == "":
		return "타오르는 나비의 축복을 받았다. 전투 시작 시 아군 SP +10. (화상 기프트 데이터 없음)"
	GameState.owned_gifts.append(gid)
	return "화상 기프트를 얻었다. 전투 시작 시 아군 SP +10."


static func _altar_gamble() -> String:
	if randf() < 0.6:
		GameState.add_gold(6)
		return "불꽃이 엔케팔린을 토해냈다. 엔케팔린 +6."
	GameState.damage_dante(5)
	return "불꽃이 단테를 할퀸다. 체력 -5."


static func _mirror_copy() -> String:
	for slot in GameState.board:
		if slot is Dictionary:
			var uid: String = slot["unit_id"]
			var name_text: String = uid
			var ud: UnitData = DataRegistry.get_unit(uid)
			if ud != null:
				name_text = ud.display_name
			if GameState.add_unit_to_bench(uid, 1):
				return "거울에 비친 %s의 1성 복사본을 벤치에 두었다." % name_text
			return "벤치가 가득 차 복사본을 둘 수 없다."
	return "보드에 복사할 유닛이 없다."


static func _mirror_exclude() -> String:
	if not GameState.event_flags.has("excluded_units"):
		GameState.event_flags["excluded_units"] = []
	var excluded: Array = GameState.event_flags["excluded_units"]
	var owned: Array[String] = _owned_unit_ids()
	var pool: Array[String] = []
	for cost in range(1, 3):
		for u in DataRegistry.units_of_cost(cost):
			var ud: UnitData = u
			if owned.has(ud.unit_id) or excluded.has(ud.unit_id) or pool.has(ud.unit_id):
				continue
			pool.append(ud.unit_id)
	if pool.is_empty():
		return "제외할 유닛이 남아 있지 않다."
	pool.shuffle()
	var picked: int = 0
	for uid in pool:
		if picked >= 2:
			break
		excluded.append(uid)
		picked += 1
	return "거울의 틈에서 유닛 %d종이 상점에서 사라졌다." % picked


static func _owned_unit_ids() -> Array[String]:
	var ids: Array[String] = []
	for slot in GameState.board:
		if slot is Dictionary:
			ids.append(slot["unit_id"])
	for slot in GameState.bench:
		if slot is Dictionary:
			ids.append(slot["unit_id"])
	return ids


static func _find_gift_with_mod(key: String) -> String:
	for g in DataRegistry.all_gifts():
		var gd: GiftData = g
		if gd.stat_mods.has(key):
			return gd.gift_id
	return ""
