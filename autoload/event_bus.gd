extends Node
## 전역 시그널 허브 (오토로드 EventBus). 시그널만 정의한다.

signal gold_changed(new_value: int)
signal hp_changed(new_value: int)
## unit: Unit (unit_view.gd)
signal unit_died(unit)
signal clash_started(a, b)
signal clash_won(winner, loser)
signal skill_cast_requested(caster, target)
signal status_triggered(unit, keyword: int, amount: int)
signal battle_finished(player_won: bool)
## name ∈ "map", "prep", "event", "rest", "gameover", "victory", "battle"
signal request_scene(name: String, payload: Dictionary)
signal node_chosen(col: int, row: int)
signal bench_changed()
signal board_changed()
signal shop_changed()
signal synergy_changed()
## 기프트 장착/해제/강화/이동 등 기프트 상태가 바뀌었을 때.
signal gifts_changed()

## --- 키워드 상태 (WP-A, KEYWORD_DESIGN §10.0) ---
## 상태 부여: potency/count는 부여 후 값.
signal status_applied(unit, keyword: int, potency: int, count: int)
## 진동 폭발 발생. potency는 폭발 시점의 p.
signal tremor_burst(unit, src, potency: int)
signal unit_stunned(unit, duration: float)
signal crit_landed(attacker, target, damage: float)
signal shield_changed(unit, amount: float)
signal synergy_built(team: int, ctx)
