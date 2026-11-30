class_name EventChoiceData
extends Resource
## 사건 선택지 1개.

@export var text: String = ""
## "" = 조건 없음. 예: "synergy:BURN:4", "synergy:THEME_GEOMGYE:2".
@export var requirement_id: String = ""
@export var cost_gold: int = 0
@export var cost_hp: int = 0
## EventResolver가 처리하는 결과 id.
@export var result_id: String = ""
@export var result_text: String = ""
