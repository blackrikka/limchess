class_name GiftData
extends Resource
## 기프트(유닛 장착형 강화 아이템) 데이터.

@export var gift_id: String = ""
@export var display_name: String = ""
@export var tier: int = 1
@export var description: String = ""
## 키 예: "hp_pct", "atk_pct", "crit_pct", "atk_speed_pct", "mana_start", "burn_bonus", "bleed_bonus".
@export var stat_mods: Dictionary = {}
