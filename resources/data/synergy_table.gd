class_name SynergyTable
extends RefCounted
## 시너지 데이터 테이블. LCB 1 + 키워드 3 + 테마 3 = 7개(계약서의 "6개"는 나열된 항목 기준으로 7개로 구현).
## 키워드 임계 [2,4,6], 테마 [2,3], LCB [2,4,6].

static func build_all() -> Array[SynergyData]:
	var out: Array[SynergyData] = []
	out.append(_make("LCB", "LCB", 0, Enums.Keyword.NONE, Enums.ThemeTag.NONE, [2, 4, 6],
		["LCB 2: 라운드 수입 +1", "LCB 4: 라운드 수입 +2", "LCB 6: 라운드 수입 +3"]))
	out.append(_make("BURN", "화상", 1, Enums.Keyword.BURN, Enums.ThemeTag.NONE, [2, 4, 6],
		["화상 2: 평타 시 화상 +2", "화상 4: 화상 도트 주기 0.5초", "화상 6: 화상 피해 1.5배"]))
	out.append(_make("BLEED", "출혈", 1, Enums.Keyword.BLEED, Enums.ThemeTag.NONE, [2, 4, 6],
		["출혈 2: 출혈 피해 x1.2", "출혈 4: 출혈 피해의 20%만큼 아군 최저 체력 회복", "출혈 6: 출혈 처치 시 아군 전체 마나 +20"]))
	out.append(_make("CHARGE", "충전", 1, Enums.Keyword.CHARGE, Enums.ThemeTag.NONE, [2, 4, 6],
		["충전 2: 개막 충전 10 부여", "충전 4: 충전 상한 20", "충전 6: 충전 스택당 피해 +5%"]))
	out.append(_make("THEME_LIU", "리우 협회", 2, Enums.Keyword.NONE, Enums.ThemeTag.LIU, [2, 3],
		["리우 2: 인접 아군 ATK +10%", "리우 3: 인접 아군 ATK +20%"]))
	out.append(_make("THEME_LAMANCHALAND", "라 만차랜드", 2, Enums.Keyword.NONE, Enums.ThemeTag.LAMANCHALAND, [2, 3],
		["라 만차랜드 2: 출혈 대상 처치 시 아군 마나 +15", "라 만차랜드 3: 출혈 대상 처치 시 아군 마나 +30"]))
	out.append(_make("THEME_WSHIP", "W사", 2, Enums.Keyword.NONE, Enums.ThemeTag.WSHIP, [2, 3],
		["W사 2: 스킬 방어 무시 +15%", "W사 3: 스킬 방어 무시 +30%"]))
	return out


static func _make(sid: String, dname: String, kind: int, kw: int, theme: int, thresholds: Array,
		descs: Array) -> SynergyData:
	var s := SynergyData.new()
	s.synergy_id = sid
	s.display_name = dname
	s.kind = kind
	s.keyword = kw
	s.theme = theme
	s.thresholds.assign(thresholds)
	s.tier_descriptions.assign(descs)
	return s
