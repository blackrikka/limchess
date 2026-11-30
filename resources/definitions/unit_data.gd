class_name UnitData
extends Resource
## 유닛 종족(카드) 데이터. 플레이어 로스터 12종 + 적 몬스터 2종 + 보스 1종이 모두 이 타입을 쓴다.

@export var unit_id: String = ""
@export var display_name: String = ""
## Enums.Sinner 값. 몬스터/보스는 -1.
@export var sinner_id: int = -1
@export var cost: int = 1
## Enums.ThemeTag 값.
@export var theme_tag: int = 0
## Enums.Keyword 값 목록.
@export var keyword_tags: Array[int] = []
@export var unique_trait_id: String = ""
@export var base_hp: int = 500
@export var base_atk: int = 45
## 1=근접, 2=돌진/중거리, 3+=원거리.
@export var attack_range: int = 1
## 칸/초.
@export var move_speed: float = 1.0
## 스태거 임계값 목록. 최대 체력 대비 비율(0..1) 기준.
@export var stagger_thresholds: Array[float] = []
@export var skill_1: SkillData
@export var skill_2: SkillData
@export var skill_3: SkillData
@export var uptie4_skill_3: SkillData
## MVP에서는 null(도형 드로잉 사용).
@export var sprite_frames: SpriteFrames
@export var placeholder_color: Color = Color.WHITE


## LCB(림버스 컴퍼니 1코 죄인) 여부. 키 규칙: unit_id가 "lcb_"로 시작.
func is_lcb() -> bool:
	return unit_id.begins_with("lcb_")
