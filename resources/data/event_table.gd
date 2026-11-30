class_name EventTable
extends RefCounted
## 사건 데이터 테이블. 고정 `지나간다`(pass_gold2 / pass_free_reroll)는 EventModal이 추가한다.

static func build_all() -> Array[EventData]:
	var out: Array[EventData] = []

	var altar := _make("event_altar", "타오르는 나비의 제단",
		"제단 위에서 나비 한 마리가 불타고 있다. 불꽃은 무언가를 대가로 요구한다.",
		[
			_choice("화상의 기프트를 받는다 (화상 기프트 확정, 전투 시작 SP +10)", "", 0, 0,
				"altar_burn_gift", "화상의 날개를 얻었다. 다음 전투 시작 시 아군 SP +10."),
			_choice("불꽃에 몸을 맡긴다 (60%: 엔케팔린 +6 / 실패: 단테 체력 -5)", "", 0, 0,
				"altar_gamble", "불꽃이 답했다."),
		])
	out.append(altar)

	var mirror := _make("event_broken_mirror", "깨진 거울 조각",
		"깨진 거울 조각이 주변을 비춘다. 한 조각 속 얼굴이 당신을 바라본다.",
		[
			_choice("거울 복사 (5 엔케팔린 지불: 보드 첫 유닛의 1성 복사본 획득)", "", 5, 0,
				"mirror_copy", "거울 속 복사본이 벤치로 건너왔다."),
			_choice("제외 (무료: 미보유 1~2코 유닛 2종을 이번 런 상점에서 제외)", "", 0, 0,
				"mirror_exclude", "두 얼굴이 거울 밖으로 밀려났다."),
		])
	out.append(mirror)

	var grave := _make("event_sword_grave", "검의 무덤",
		"무덤에 꽂힌 검들이 아직 호흡을 기억하고 있다.",
		[
			_choice("검의 호흡 (요구: 화상 2 시너지 / 합 패배 시 50% 위력으로 스킬 발동)", "synergy:BURN:2", 0, 0,
				"grave_half_power", "검의 호흡이 몸에 스며든다. 합에서 져도 힘이 완전히 꺾이지 않는다."),
			_choice("체력을 바친다 (단테 체력 -10 / 합 승리 시 마나 15, SP 5)", "", 0, 10,
				"grave_hp_for_mana", "피의 대가로 검의 기운을 얻었다."),
		])
	out.append(grave)
	return out


static func _make(eid: String, title: String, desc: String, choices: Array) -> EventData:
	var e := EventData.new()
	e.event_id = eid
	e.title = title
	e.description = desc
	e.choices.assign(choices)
	return e


static func _choice(text: String, req: String, gold: int, hp: int, result_id: String,
		result_text: String) -> EventChoiceData:
	var c := EventChoiceData.new()
	c.text = text
	c.requirement_id = req
	c.cost_gold = gold
	c.cost_hp = hp
	c.result_id = result_id
	c.result_text = result_text
	return c
