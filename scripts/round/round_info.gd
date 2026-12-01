class_name RoundInfo extends RefCounted
## 한 라운드의 정의 + 런 중 확정되는 값(FLEX 해소 타입, VS 상대, 조우 id, 사건 id).
## FORMAT_REDESIGN §1.9. 값의 출처는 RoundSchedule(고정 표)과 RoundDirector(런 중 확정)뿐이다.

var stage: int = 1
var index_in_stage: int = 1
## 0..24.
var global_index: int = 0
var label: String = "1-1"
var type: int = RoundTypes.RoundType.OPENING
## FLEX 라운드는 레인 선택 후 실제 타입으로 바뀐다. 그 외에는 type과 같다(미해소 FLEX = FLEX).
var resolved_type: int = RoundTypes.RoundType.OPENING
## 준비 시간(초). 준비 타이머는 PREP 페이즈에서만 돈다.
var prep_sec: float = 0.0
## 전투 제한 시간(초). 선택 라운드는 0.
var battle_cap: float = 0.0
## 라운드 종료 기본 수입(표의 Base).
var base_income: int = 0
## 적 파워 지수 목표(표의 PI). 0 = 해당 없음.
var power_index: float = 0.0
## 승리 시 보상 엔케팔린(패배 시 규칙은 RoundRules.reward_gold).
var reward_gold: int = 0
var reward_id: String = ""
## 크립/보스: "creep_1_2", "boss_f1". FLEX 해소 후 ELITE/CREEP는 RoundDirector가 채운다.
var encounter_id: String = ""
## VS: 라이벌 id(준비 시작 시 RoundDirector가 로스터에서 뽑아 채운다).
var opponent_id: String = ""
## EVENT 해소 시 사건 id.
var event_id: String = ""


## 해소 타입(FLEX는 해소 후 실제 타입, 그 외 type).
func effective_type() -> int:
	return resolved_type


func is_combat() -> bool:
	return RoundTypes.is_combat(resolved_type)


func is_final() -> bool:
	return global_index == RoundTypes.TOTAL_ROUNDS - 1


## 저장용: 표에서 복원되지 않는 런 중 확정 값.
func to_overlay() -> Dictionary:
	return {"resolved_type": resolved_type, "encounter_id": encounter_id,
		"opponent_id": opponent_id, "event_id": event_id}


func apply_overlay(d: Dictionary) -> void:
	resolved_type = int(d.get("resolved_type", resolved_type))
	encounter_id = String(d.get("encounter_id", encounter_id))
	opponent_id = String(d.get("opponent_id", opponent_id))
	event_id = String(d.get("event_id", event_id))
