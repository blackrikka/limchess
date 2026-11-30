extends Node
## 데이터 레지스트리 (오토로드 DataRegistry). resources/data/*_table.gd의 static 함수로 만든 리소스를 캐시한다.
## 첫 접근 시 자동 로드(_ensure_loaded)하므로 autoload 초기화 순서에 의존하지 않는다.

var _loaded: bool = false
var _roster: Array[UnitData] = []
var _enemy_units: Array[UnitData] = []
var _unit_by_id: Dictionary = {}
var _synergy_list: Array[SynergyData] = []
var _synergy_by_id: Dictionary = {}
var _event_by_id: Dictionary = {}
var _gift_list: Array[GiftData] = []
var _gift_by_id: Dictionary = {}

const NORMAL_GREGOR_IDS: Array[String] = [
	"monster_g_chief_gregor", "monster_ryogopa_assistant_gregor", "monster_rose_spanner_fixer_gregor",
	"monster_firefist_survivor_gregor", "monster_twin_hook_pirate_vice_gregor",
	"monster_heukunhoe_vice_gregor", "monster_tarae_nest_b2f_gregor",
]
const ELITE_GREGOR_IDS: Array[String] = [
	"monster_lce_ego_aedd_gregor", "monster_heuksu_sa_gregor", "monster_night_awl_capitano_gregor",
	"monster_dawn_office_head_gregor", "monster_lobotomy_lamp_ego_gregor",
]


func _ready() -> void:
	_ensure_loaded()


func _ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true

	var skills: Dictionary = SkillTable.build_all()

	_roster = UnitTable.build_roster(skills)
	_enemy_units = UnitTable.build_enemies(skills)
	_enemy_units.append_array(UnitTable.build_enemy_gregors(skills))
	_unit_by_id.clear()
	for u in _roster:
		_unit_by_id[u.unit_id] = u
	for u in _enemy_units:
		_unit_by_id[u.unit_id] = u

	_synergy_list = SynergyTable.build_all()
	_synergy_by_id.clear()
	for s in _synergy_list:
		_synergy_by_id[s.synergy_id] = s

	_event_by_id.clear()
	for e in EventTable.build_all():
		_event_by_id[e.event_id] = e

	_gift_list = GiftTable.build_all()
	_gift_by_id.clear()
	for g in _gift_list:
		_gift_by_id[g.gift_id] = g


## id로 유닛 조회. 로스터 15종(플레이어), 몬스터, 적 전용 그레고르, 보스 모두 가능. 없으면 null.
func get_unit(id: String) -> UnitData:
	_ensure_loaded()
	return _unit_by_id.get(id, null) as UnitData


## 플레이어 로스터 15종(몬스터/보스/적 전용 그레고르 제외). 상점/시너지 계산 대상.
func all_units() -> Array[UnitData]:
	_ensure_loaded()
	var out: Array[UnitData] = []
	out.append_array(_roster)
	return out


func units_of_cost(c: int) -> Array[UnitData]:
	_ensure_loaded()
	var out: Array[UnitData] = []
	for u in _roster:
		if u.cost == c:
			out.append(u)
	return out


func get_synergy(id: String) -> SynergyData:
	_ensure_loaded()
	return _synergy_by_id.get(id, null) as SynergyData


func all_synergies() -> Array[SynergyData]:
	_ensure_loaded()
	var out: Array[SynergyData] = []
	out.append_array(_synergy_list)
	return out


func get_event(id: String) -> EventData:
	_ensure_loaded()
	return _event_by_id.get(id, null) as EventData


## 강화된 기프트 id("gift_x+")도 기본 id로 조회한다(정비소 강화 시 '+' 접미사를 붙이므로).
func get_gift(id: String) -> GiftData:
	_ensure_loaded()
	var base := id.rstrip("+")
	return _gift_by_id.get(base, null) as GiftData


func all_gifts() -> Array[GiftData]:
	_ensure_loaded()
	var out: Array[GiftData] = []
	out.append_array(_gift_list)
	return out


## 적 전용 그레고르 일반(1~2코) monster_ id 목록.
func normal_gregor_ids() -> Array[String]:
	var out: Array[String] = []
	for id in NORMAL_GREGOR_IDS:
		out.append(id)
	return out


## 적 전용 그레고르 엘리트(3코) monster_ id 목록. ELITE 노드 1체, BOSS 호위 일부에 쓴다.
func elite_gregor_ids() -> Array[String]:
	var out: Array[String] = []
	for id in ELITE_GREGOR_IDS:
		out.append(id)
	return out


func boss_unit_ids() -> Array[String]:
	var out: Array[String] = ["boss_nchromer"]
	return out


## 적 풀(유닛 id 목록).
## BATTLE: 로스터(코스트 상한 floor+1) + 사냥개·폭력배 + 일반 그레고르(1~2코).
## ELITE: 로스터 3~4코 + 엘리트 그레고르(3코). BOSS: 사냥개·폭력배 + 일반/엘리트 그레고르(보스 호위용).
## 보스 자체는 boss_unit_ids()를 쓴다. 1층 기준 max cost = floor_index + 1 (1~4 클램프).
func enemy_pool(floor_index: int, node_type: int) -> Array[String]:
	_ensure_loaded()
	var pool: Array[String] = []
	if node_type == Enums.NodeType.BOSS:
		pool.append("monster_hound")
		pool.append("monster_thug")
		pool.append_array(NORMAL_GREGOR_IDS)
		pool.append_array(ELITE_GREGOR_IDS)
		return pool

	var min_cost := 1
	var max_cost := clampi(floor_index + 1, 1, 4)
	if node_type == Enums.NodeType.ELITE:
		min_cost = 3
		max_cost = 4
	for u in _roster:
		if u.cost >= min_cost and u.cost <= max_cost:
			pool.append(u.unit_id)
	if node_type == Enums.NodeType.ELITE:
		pool.append_array(ELITE_GREGOR_IDS)
	else:
		pool.append("monster_hound")
		pool.append("monster_thug")
		pool.append_array(NORMAL_GREGOR_IDS)
	return pool
