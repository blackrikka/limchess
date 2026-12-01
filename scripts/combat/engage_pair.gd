class_name EngagePair
extends RefCounted
## 교전 쌍 1건(CV-2, CLASH_V3 §1.1). EngageManager가 소유한다. 로직 상태만 담고 그리기는 하지 않는다.
## a는 spawn 순서가 앞선 유닛(짝짓기 결정성의 기준), b는 상대다. 유닛 참조는 Variant로 둔다(순환 참조 회피).

## 교전 종류: &"melee"(거리 1) | &"reach"(거리 2).
var kind: StringName = &"melee"
var a = null
var b = null
## 쌍 식별 키("min_iid:max_iid", 재성립 쿨다운용).
var key := ""
## 경합 합 미터(§2.2). 개시 시 1.0.
var meter := 1.0
## 마지막 교환 공격자 인덱스(0 = a, 1 = b). 없으면 -1.
var last := -1
## 다음 교환까지 남은 숨(전투 시간).
var gap := 0.0
## 진행 중 교환 사전. 비어 있으면 교환 없음. 내용은 EngageManager._begin_exchange 참고.
var ex: Dictionary = {}
## 접촉 연출 진행도 0..1(진입 ↑, 복귀 ↓).
var vis := 0.0
## 복귀 중(해제됨). 복귀가 끝나면 쌍이 제거된다.
var returning := false
## 해제 사유(returning 이후 기록).
var reason: StringName = &""
## 쌍 성립 후 경과 시간(전투 시간). 통계용.
var age := 0.0
## 접촉 오프셋(칸 중심 기준 px). a/b 각각.
var off_a := Vector2.ZERO
var off_b := Vector2.ZERO
## 완료된 교환 수.
var exchanges := 0


func has(u: Variant) -> bool:
	return u == a or u == b


## 상대 유닛. u가 쌍에 없으면 null.
func other(u: Variant):
	if u == a:
		return b
	if u == b:
		return a
	return null


func off_of(u: Variant) -> Vector2:
	return off_a if u == a else off_b
