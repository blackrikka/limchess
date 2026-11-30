class_name SkillData
extends Resource
## 스킬 1개의 데이터. 평타(skill_1), 스킬2(마나 100), 스킬3(★2 이상), 4티어 스킬3 공용.
## 피해 공식(전투): dmg = (base_power + (앞면 ? coin_power : 0)) * ATK / 50.0 (코인마다 1회).

@export var skill_name: String = ""
@export var animation_name: String = ""
@export var base_power: int = 0
@export var coin_power: int = 0
@export var coin_count: int = 1
## Enums.Keyword 값. 코인 적중마다 부여되는 키워드.
@export var keyword_type: int = 0
## 코인 1개당 키워드 potency(화상/출혈 피해량, 충전은 충전 스택 증가량).
@export var potency_apply: int = 0
## 코인 1개당 키워드 count(지속 횟수). 충전은 0.
@export var count_apply: int = 0
## 각 코인 타격의 애니메이션 내 정규화 시점(0..1). 길이 = coin_count.
@export var hit_frames: Array[float] = []
