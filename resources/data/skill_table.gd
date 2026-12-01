class_name SkillTable
extends RefCounted
## 스킬 데이터 테이블. build_all()은 "<unit_id>.s1" / ".s2" / ".s3" / ".u4" 키의 Dictionary를 반환한다.
## s1 = 평타, s2 = 마나 100 스킬(★1), s3 = ★2 이상 스킬, u4 = 4티어 스킬3(uptie4_skill_3).
## 키워드 프로필은 docs/KEYWORD_DESIGN.md §6.1, 유닛별 오버라이드는 §6.2, 적 전용 그레고르는 §6.3.

const ANIMS := ["basic", "mana", "burst", "ultimate"]
const SLOTS := ["s1", "s2", "s3", "u4"]

## KeywordRules.Trigger와 같은 값(해당 스크립트 로드 순서에 의존하지 않도록 상수로 둔다).
const T_EVERY := 0
const T_HEADS := 1
const T_LAST := 2

## 티어별 [base_power, coin_power, coin_count] (슬롯 s1, s2, s3, u4 순).
static func _tier_stats(tier: String) -> Array:
	match tier:
		"c1":
			return [[6, 3, 2], [10, 4, 3], [14, 5, 4], [18, 6, 5]]
		"c2":
			return [[6, 3, 2], [9, 4, 3], [13, 5, 4], [17, 6, 5]]
		"c3":
			return [[7, 3, 2], [10, 4, 3], [14, 5, 4], [18, 6, 5]]
		"c4":
			return [[8, 4, 2], [11, 5, 3], [15, 6, 4], [20, 7, 5]]
		"boss":
			return [[12, 6, 3], [16, 8, 3], [20, 8, 4], [24, 10, 4]]
		"mon":
			return [[4, 2, 2], [6, 3, 3], [8, 3, 3], [9, 4, 3]]
		"elite":
			return [[7, 3, 3], [10, 4, 4], [13, 5, 4], [17, 6, 5]]
	return [[5, 2, 2], [8, 3, 3], [11, 4, 4], [14, 5, 5]]


## kind(키워드 이름) → [Enums.Keyword, 슬롯별 [p, c, trigger] (s1, s2, s3, u4), 특수 플래그].
## 특수 플래그: "burst" = s2/s3/u4에 진동 폭발, "surge" = s2/s3/u4에 침잠 쇄도, "" = 없음.
static func _kw_profile(kind: String) -> Array:
	match kind:
		"BURN":
			return [Enums.Keyword.BURN,
				[[1, 2, T_HEADS], [1, 1, T_EVERY], [2, 1, T_EVERY], [2, 2, T_EVERY]], ""]
		"BLEED":
			return [Enums.Keyword.BLEED,
				[[1, 2, T_HEADS], [1, 1, T_EVERY], [2, 1, T_EVERY], [2, 2, T_EVERY]], ""]
		"CHARGE":
			# 자기형: 스킬은 소모 전용(potency 0, 획득 없음). 평타 LAST +3.
			return [Enums.Keyword.CHARGE,
				[[3, 0, T_LAST], [0, 0, T_LAST], [0, 0, T_LAST], [0, 0, T_LAST]], ""]
		"POISE":
			# 자기형(호흡): 평타는 HEADS, 스킬은 LAST.
			return [Enums.Keyword.POISE,
				[[1, 1, T_HEADS], [3, 2, T_LAST], [4, 3, T_LAST], [5, 4, T_LAST]], ""]
		"RUPTURE":
			return [Enums.Keyword.RUPTURE,
				[[1, 2, T_HEADS], [1, 1, T_EVERY], [2, 2, T_EVERY], [3, 2, T_EVERY]], ""]
		"TREMOR":
			return [Enums.Keyword.TREMOR,
				[[1, 1, T_HEADS], [2, 1, T_EVERY], [2, 1, T_EVERY], [3, 2, T_EVERY]], "burst"]
		"SINKING":
			return [Enums.Keyword.SINKING,
				[[1, 2, T_HEADS], [1, 1, T_EVERY], [2, 1, T_EVERY], [2, 2, T_EVERY]], "surge"]
	return [Enums.Keyword.NONE, [[0, 0, T_EVERY], [0, 0, T_EVERY], [0, 0, T_EVERY], [0, 0, T_EVERY]], ""]


## §6.2 플레이어 유닛 오버라이드: "<unit_id>.<slot>" → [p, c, trigger]. 없는 슬롯은 프로필 값을 쓴다.
static func _overrides() -> Dictionary:
	return {
		"liu_gregor.s1": [1, 3, T_HEADS],
		"liu_ishmael.s2": [2, 1, T_EVERY],
		"liu_roja.s3": [3, 1, T_EVERY],
		"otis_barber.s1": [1, 3, T_HEADS],
		"gregor_priest.s3": [2, 2, T_EVERY],
		"roja_princess.s3": [3, 2, T_EVERY],
		"w_donquixote.s1": [4, 0, T_LAST],
	}


## 유닛별 스킬 명세: [unit_id, 티어, 키워드 이름, [s1,s2,s3,u4 이름]].
static func _specs() -> Array:
	return [
		["lcb_meursault", "c1", "BURN", ["나비의 베기", "불타는 나비", "나비의 불꽃", "나비 폭풍"]],
		["lcb_donquixote", "c1", "BLEED", ["돌진 찌르기", "풍차 베기", "기사도 돌격", "광기의 기사"]],
		["lcb_heathcliff", "c1", "CHARGE", ["사슬 채찍", "사슬 회전", "폭풍의 사슬", "히스클리프의 분노"]],
		["liu_gregor", "c2", "BURN", ["화염 주먹", "불꽃 연타", "재의 폭발", "그레고르의 불꽃"]],
		["liu_ishmael", "c3", "BURN", ["불씨 화살", "연쇄 화살", "화염 폭우", "이스마엘의 낙화"]],
		["liu_roja", "c4", "BURN", ["화염 창", "불꽃 찌르기", "용광로 폭발", "로쟈의 불길"]],
		["otis_barber", "c2", "BLEED", ["면도날", "출혈 베기", "피의 이발", "오티스의 가위"]],
		["gregor_priest", "c3", "BLEED", ["기도의 손길", "피의 성찬", "참회의 일격", "신부의 심판"]],
		["roja_princess", "c4", "BLEED", ["피의 왕관", "붉은 칼날", "공주의 비명", "로쟈 공주의 학살"]],
		["w_faust", "c2", "CHARGE", ["충전 주먹", "연쇄 방전", "파우스트 폭풍", "전류 과부하"]],
		["w_ryoshu", "c3", "CHARGE", ["부채 베기", "정전 베기", "충격파", "료슈의 신호"]],
		["w_donquixote", "c4", "CHARGE", ["충전 돌격", "전기 풍차", "번개 창", "돈키호테의 뇌격"]],
		["lcb_gregor", "c1", "RUPTURE", ["파열 주먹", "균열 베기", "파열 연타", "수감자의 폭발"]],
		["zwei_gregor", "c3", "TREMOR", ["진동 강타", "충격 파동", "지진 연타", "츠바이의 폭발"]],
		["edgar_heir_gregor", "c4", "SINKING", ["침잠의 창", "그림자 투척", "가문의 침하", "승계자의 심연"]],
		["boss_nchromer", "boss", "NONE", ["기계 발톱", "광역 포격", "결재 명령", "크로머의 심판"]],
		["monster_hound", "mon", "NONE", ["물어뜯기", "빠른 발톱", "광분", "울부짖음"]],
		["monster_thug", "mon", "NONE", ["주먹질", "몽둥이 휘두르기", "난폭한 일격", "폭력의 분노"]],
	]


static func build_all() -> Dictionary:
	var out: Dictionary = {}
	var ovr := _overrides()
	# 플레이어 명세(_specs) + 적 전용 페르소나 명세(PersonaUnits 표, 6칸: uid, 티어, 키워드, 이름, 코인[s1..s3], 슬롯 상한).
	var all_specs: Array = _specs()
	all_specs.append_array(PersonaUnits.skill_specs())
	for spec in all_specs:
		var uid: String = spec[0]
		var stats: Array = _tier_stats(spec[1])
		var prof: Array = _kw_profile(spec[2])
		var names: Array = spec[3]
		var coins: Array = spec[4] if spec.size() > 4 else []
		var limit_n: int = int(spec[5]) if spec.size() > 5 else 0
		var kw_slots: int = limit_n if limit_n > 0 else SLOTS.size()
		for i in range(SLOTS.size()):
			var st: Array = stats[i]
			if i < coins.size():
				st = [st[0], st[1], int(coins[i])]
			var kw: int = prof[0] if i < kw_slots else Enums.Keyword.NONE
			var row: Array = prof[1][i] if i < kw_slots else [0, 0, T_EVERY]
			var key := "%s.%s" % [uid, SLOTS[i]]
			if ovr.has(key):
				row = ovr[key]
			var special: String = prof[2]
			var burst := special == "burst" and i >= 1 and kw != Enums.Keyword.NONE
			var surge := special == "surge" and i >= 1 and kw != Enums.Keyword.NONE
			var s := make_skill(
				names[i], ANIMS[i],
				int(st[0]), int(st[1]), int(st[2]),
				kw, int(row[0]), int(row[1]), int(row[2]), burst, surge)
			out[key] = s
	return out


static func make_skill(skill_name: String, anim: String, base: int, coin_pow: int, coins: int,
		kw: int, pot: int, cnt: int, trigger: int = T_EVERY, burst: bool = false, surge: bool = false) -> SkillData:
	var s := SkillData.new()
	s.skill_name = skill_name
	s.animation_name = anim
	s.base_power = base
	s.coin_power = coin_pow
	s.coin_count = coins
	s.keyword_type = kw
	s.potency_apply = pot
	s.count_apply = cnt
	s.kw_trigger = trigger
	s.burst = burst
	s.surge = surge
	var frames: Array[float] = []
	for i in range(coins):
		frames.append(float(i + 1) / float(coins + 1))
	s.hit_frames = frames
	return s
