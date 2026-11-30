class_name SynergyData
extends Resource
## 시너지 정의. synergy_id 규칙: LCB / 키워드명(BURN, BLEED, CHARGE) / THEME_<테마명>(THEME_LIU 등).

@export var synergy_id: String = ""
@export var display_name: String = ""
## 0=LCB, 1=키워드, 2=테마.
@export var kind: int = 0
## kind=1일 때 Enums.Keyword 값.
@export var keyword: int = 0
## kind=2일 때 Enums.ThemeTag 값.
@export var theme: int = 0
## 활성 임계값(오름차순). 예: 키워드 [2,4,6], 테마 [2,3], LCB [2,4,6].
@export var thresholds: Array[int] = []
## thresholds와 같은 길이의 효과 설명.
@export var tier_descriptions: Array[String] = []
