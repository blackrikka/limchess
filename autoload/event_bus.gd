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
