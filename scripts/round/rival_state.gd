class_name RivalState extends RefCounted
## 라이벌(거울 너머의 단테) 1명의 상태 (FORMAT_REDESIGN §1.6). 순수 데이터 + 파워 계산. 화면을 모른다.
## board: GameState.board와 같은 형식의 길이 16 배열. index = row*4 + col (col 0..3 = 자기 진영),
##        원소 = null 또는 {"unit_id": String, "star": int, "gifts": Array[String]}.
##        VS 때는 VsBuilder가 좌우 반전해 적 진영(x 4..7)에 놓는다.

const STAR_MULT: Array[float] = [1.0, 2.5, 6.0]
const GIFT_POWER_STEP := 0.05
const HP_START := 100
const BOARD_SIZE := 16
const BOARD_COLS := 4
const ECHO_ID := "mirror_echo"

var id: String = ""
var display_name: String = ""
var keyword: int = 0                 # Enums.Keyword
var theme: int = 0                   # Enums.ThemeTag
var personality: String = "balance"
var power_mult: float = 1.0          # 성향 배율(±15% 이내)
var kw_ratio: float = 0.7            # 신규 유닛 중 선호 키워드 비율
var hp: int = HP_START
var level: int = 3
var alive: bool = true
var eliminated_round: int = -1       # 전역 라운드 인덱스 0..24, 생존 중 -1
var placement: int = 0               # 탈락 시 순위(1..8), 생존 중 0
var evolved_index: int = -1          # 마지막으로 진화한 라운드 인덱스(중복 진화 방지)
var is_echo: bool = false
var board: Array = []
var recent_opponents: Array[String] = []


func _init() -> void:
	board = []
	for i in range(BOARD_SIZE):
		board.append(null)


## 배치된 유닛 수.
func unit_count() -> int:
	var n := 0
	for inst in board:
		if inst is Dictionary:
			n += 1
	return n


## 배치된 유닛 목록: [{"index", "unit_id", "star", "gifts", "cost"}]. index 오름차순.
func units() -> Array:
	var out: Array = []
	for i in range(board.size()):
		var inst = board[i]
		if not (inst is Dictionary):
			continue
		var uid := String(inst.get("unit_id", ""))
		var d: UnitData = DataRegistry.get_unit(uid)
		out.append({
			"index": i,
			"unit_id": uid,
			"star": int(inst.get("star", 1)),
			"gifts": Array(inst.get("gifts", [])),
			"cost": d.cost if d != null else 1,
		})
	return out


## 파워 지수 = Σ cost × STAR_MULT[star-1] × (1 + 0.05 × 기프트 수).
func power_score() -> float:
	var total := 0.0
	for u in units():
		var s: int = clampi(int(u["star"]), 1, STAR_MULT.size())
		var g: int = (u["gifts"] as Array).size()
		total += float(u["cost"]) * STAR_MULT[s - 1] * (1.0 + GIFT_POWER_STEP * float(g))
	return total


## 보유 사본 수 {unit_id: copies}. 별 가중(1★=1, 2★=3, 3★=9). 풀 대상 여부와 무관하게 전부 센다.
func copies() -> Dictionary:
	var out: Dictionary = {}
	for u in units():
		var uid: String = u["unit_id"]
		out[uid] = int(out.get(uid, 0)) + UnitPool.copies_of_star(int(u["star"]))
	return out


## 보드 깊은 복사(원소 Dictionary 포함).
func clone_board() -> Array:
	var out: Array = []
	for inst in board:
		if inst is Dictionary:
			var g: Array[String] = []
			for x in Array(inst.get("gifts", [])):
				g.append(String(x))
			out.append({"unit_id": String(inst["unit_id"]), "star": int(inst["star"]), "gifts": g})
		else:
			out.append(null)
	return out


func to_dict() -> Dictionary:
	return {
		"id": id,
		"display_name": display_name,
		"keyword": keyword,
		"theme": theme,
		"personality": personality,
		"power_mult": power_mult,
		"kw_ratio": kw_ratio,
		"hp": hp,
		"level": level,
		"alive": alive,
		"eliminated_round": eliminated_round,
		"placement": placement,
		"evolved_index": evolved_index,
		"is_echo": is_echo,
		"board": clone_board(),
		"recent_opponents": Array(recent_opponents),
	}


static func from_dict(d: Dictionary) -> RivalState:
	var r := RivalState.new()
	r.id = String(d.get("id", ""))
	r.display_name = String(d.get("display_name", r.id))
	r.keyword = int(d.get("keyword", 0))
	r.theme = int(d.get("theme", 0))
	r.personality = String(d.get("personality", "balance"))
	r.power_mult = float(d.get("power_mult", 1.0))
	r.kw_ratio = float(d.get("kw_ratio", 0.7))
	r.hp = int(d.get("hp", HP_START))
	r.level = int(d.get("level", 3))
	r.alive = bool(d.get("alive", true))
	r.eliminated_round = int(d.get("eliminated_round", -1))
	r.placement = int(d.get("placement", 0))
	r.evolved_index = int(d.get("evolved_index", -1))
	r.is_echo = bool(d.get("is_echo", false))
	var src: Array = d.get("board", [])
	for i in range(mini(src.size(), BOARD_SIZE)):
		var inst = src[i]
		if inst is Dictionary:
			var g: Array[String] = []
			for x in Array(inst.get("gifts", [])):
				g.append(String(x))
			r.board[i] = {"unit_id": String(inst.get("unit_id", "")), "star": int(inst.get("star", 1)), "gifts": g}
	r.recent_opponents.clear()
	for x in Array(d.get("recent_opponents", [])):
		r.recent_opponents.append(String(x))
	return r
