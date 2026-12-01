class_name RoundTypes extends RefCounted
## 라운드 타입/페이즈 열거형 (FORMAT_REDESIGN §1.1). 순수 상수 파일.
## 식별자는 영문, 주석은 한국어.

enum RoundType { OPENING, CREEP, ELITE, VS, CAROUSEL, FLEX, EVENT, REST, BOSS }
enum Phase { NONE, CHOICE, PREP, COMBAT, RESULT, INCOME, TRANSITION, GAME_OVER, VICTORY }

const TOTAL_ROUNDS := 25
## 층별 라운드 수(1층 9 = 1-1..1-9, 2층 8, 3층 8).
const STAGE_LENGTHS := [9, 8, 8]
const RIVAL_COUNT_MIN := 3
const RIVAL_COUNT_MAX := 7
const RIVAL_COUNT_DEFAULT := 7
const DANTE_MAX_HP := 100
## 라이벌 전원 탈락 후 VS 상대로 쓰이는 대체 id.
const MIRROR_ECHO_ID := "mirror_echo"

const TYPE_NAMES := ["OPENING", "CREEP", "ELITE", "VS", "CAROUSEL", "FLEX", "EVENT", "REST", "BOSS"]
const PHASE_NAMES := ["NONE", "CHOICE", "PREP", "COMBAT", "RESULT", "INCOME", "TRANSITION", "GAME_OVER", "VICTORY"]


static func type_name(t: int) -> String:
	return TYPE_NAMES[t] if t >= 0 and t < TYPE_NAMES.size() else "?"


static func phase_name(p: int) -> String:
	return PHASE_NAMES[p] if p >= 0 and p < PHASE_NAMES.size() else "?"


## 전투를 치르는 타입인지(해소 타입 기준으로 호출).
static func is_combat(t: int) -> bool:
	return t == RoundType.CREEP or t == RoundType.ELITE or t == RoundType.VS or t == RoundType.BOSS


## 선택 화면을 거치는 타입인지.
static func is_choice(t: int) -> bool:
	return t == RoundType.OPENING or t == RoundType.CAROUSEL or t == RoundType.FLEX \
		or t == RoundType.EVENT or t == RoundType.REST
