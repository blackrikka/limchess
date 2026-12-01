class_name ClashResolver
extends RefCounted
## CV-1: 코인 결투 순수 해소 (docs/CLASH_V3.md §3.1). 씬 트리·전역 RNG 미사용, rng 인자만 사용.
##
## 서명 (§3.1 확장):
##   resolve(a: Dictionary, b: Dictionary, rng: RandomNumberGenerator, max_rounds := 6, tie_winner := "") -> Dictionary
##   a / b = {"base": int, "coin_power": int, "coins": int, "sp": int, "mult": float}
##   반환 = {"rounds": [{"a_heads": [bool], "b_heads": [bool], "a_power": float, "b_power": float,
##                       "lost": "a"|"b"|"tie"}],
##           "winner": "a"|"b"|"draw", "a_coins_left": int, "b_coins_left": int}
##
## 규칙 요약:
##   - 매 라운드 양쪽의 **남은 코인 전부**를 던진다. 앞면 확률 = clamp(50 + sp, 5, 95) %, sp는 호출 시점 스냅샷(입력값).
##   - 라운드 위력 = (base + 앞면수 × coin_power) × mult. 낮은 쪽이 코인 1개 상실, 동점이면 상실 없음.
##   - 한쪽 코인 0 또는 max_rounds 도달 시 종료. 코인 0 쪽이 지고, 도달 시 남은 코인 많은 쪽이 이긴다.
##   - 종료 시 동수면 tie_winner가 "a"/"b"이면 그쪽, 아니면 "draw" (경합 합은 "" → draw, 중합은 "a" → 시전자 승).
##   - rng 소비 순서: 라운드마다 a의 코인 → b의 코인 (앞면 판정 randf 1회씩). 같은 시드면 같은 결과.

const DRAW := "draw"


static func resolve(a: Dictionary, b: Dictionary, rng: RandomNumberGenerator,
		max_rounds: int = 6, tie_winner: String = "") -> Dictionary:
	var ca := int(a.get("coins", 0))
	var cb := int(b.get("coins", 0))
	var pa := _p_heads(int(a.get("sp", 0)))
	var pb := _p_heads(int(b.get("sp", 0)))
	var base_a := float(a.get("base", 0))
	var base_b := float(b.get("base", 0))
	var cp_a := float(a.get("coin_power", 0))
	var cp_b := float(b.get("coin_power", 0))
	var mult_a := float(a.get("mult", 1.0))
	var mult_b := float(b.get("mult", 1.0))

	var rounds: Array = []
	var n := 0
	while ca > 0 and cb > 0 and n < max_rounds:
		n += 1
		var a_heads: Array = []
		var ah := 0
		for i in ca:
			var h := rng.randf() < pa
			a_heads.append(h)
			if h:
				ah += 1
		var b_heads: Array = []
		var bh := 0
		for i in cb:
			var h := rng.randf() < pb
			b_heads.append(h)
			if h:
				bh += 1
		var a_power := (base_a + float(ah) * cp_a) * mult_a
		var b_power := (base_b + float(bh) * cp_b) * mult_b
		var lost := "tie"
		if a_power < b_power:
			lost = "a"
			ca -= 1
		elif b_power < a_power:
			lost = "b"
			cb -= 1
		rounds.append({
			"a_heads": a_heads, "b_heads": b_heads,
			"a_power": a_power, "b_power": b_power, "lost": lost,
		})

	var winner: String
	if ca <= 0 and cb > 0:
		winner = "b"
	elif cb <= 0 and ca > 0:
		winner = "a"
	elif ca > cb:
		winner = "a"
	elif cb > ca:
		winner = "b"
	else:
		winner = tie_winner if (tie_winner == "a" or tie_winner == "b") else DRAW

	return {"rounds": rounds, "winner": winner, "a_coins_left": ca, "b_coins_left": cb}


static func _p_heads(sp: int) -> float:
	return clampi(50 + sp, 5, 95) / 100.0
