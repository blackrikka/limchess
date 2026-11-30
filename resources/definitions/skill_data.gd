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
## 키워드 부여 규칙(KeywordRules.Trigger 값): 0 EVERY 적중 코인마다, 1 HEADS 앞면 코인만, 2 LAST 행동당 마지막 코인에만.
@export var kw_trigger: int = 0
## true면 마지막 코인 적중 후 대상에게 진동 폭발(TREMOR 유닛 s2/s3/u4).
@export var burst: bool = false
## true면 침잠 T3 '침잠 쇄도' 대상 스킬(SINKING 유닛 s2/s3/u4). 마지막 코인에 쇄도 발동.
@export var surge: bool = false
