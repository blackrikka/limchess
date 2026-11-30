class_name EventData
extends Resource
## 사건 노드 데이터. 모든 사건 하단의 고정 `지나간다` 선택지는 EventModal이 추가하므로 여기 넣지 않는다.

@export var event_id: String = ""
@export var title: String = ""
@export var description: String = ""
@export var choices: Array[EventChoiceData] = []
