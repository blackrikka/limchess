class_name VisualSeparation
extends RefCounted
## 시각 몸 분리(CLASH_V3 §1.5 보강). 논리 칸·이동 적분에는 들어가지 않는 순수 시각 오프셋만 계산한다.
## 파트너가 아닌 두 유닛의 몸 중심이 MIN_SEP(56 px)보다 가까우면 서로 밀어낸다.
## 밀어내는 몫은 쌍에 들지 않은 쪽이 맡는다(쌍 접촉 위치는 건드리지 않는다). 둘 다 쌍이 없으면 절반씩.
## 목표 오프셋은 칸 중심 기준 몸 위치(clean)로만 계산하고, 실제 적용값은 SMOOTH 속도로 목표를 따라간다(BattleBoard).

const MIN_SEP := 56.0     ## 비파트너 몸 중심 최소 간격(px, 목표)
const MAX_SHIFT := 28.0   ## 유닛당 시각 밀림 상한(px)
const SMOOTH := 12.0      ## 목표를 따라가는 속도(1/s)


## pos: 몸 위치(Vector2 배열), paired: 쌍 소속 여부(bool 배열), partner: 파트너 인덱스(없으면 -1).
## 반환: 유닛별 목표 오프셋(Vector2 배열).
static func targets(pos: Array, paired: Array, partner: Array) -> Array:
	var n := pos.size()
	var out: Array = []
	for i in n:
		out.append(Vector2.ZERO)
	for i in n:
		for j in range(i + 1, n):
			if int(partner[i]) == j:
				continue
			var diff: Vector2 = pos[i] - pos[j]
			var d := diff.length()
			if d >= MIN_SEP:
				continue
			var dir := diff / d if d > 0.01 else (Vector2(1.0, 0.0) if (i + j) % 2 == 0 else Vector2(0.0, 1.0))
			var need := MIN_SEP - d
			var wi := 0.5
			var wj := 0.5
			if not bool(paired[i]) and bool(paired[j]):
				wi = 1.0
				wj = 0.0
			elif bool(paired[i]) and not bool(paired[j]):
				wi = 0.0
				wj = 1.0
			out[i] = out[i] + dir * need * wi
			out[j] = out[j] - dir * need * wj
	for i in n:
		out[i] = (out[i] as Vector2).limit_length(MAX_SHIFT)
	return out
