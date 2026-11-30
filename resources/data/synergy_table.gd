class_name SynergyTable
extends RefCounted
## 시너지 데이터 테이블. 총 16개: LCB 1 + 키워드 7(화상/출혈/충전/파열/진동/침잠/호흡) + 테마 7 + 히든 1(단테의 시계 공명).
## 임계: 키워드 [2,4,6], 테마 [2,3], LCB [2,4,6], 히든(kind 3) [6,9].
## 수치의 단일 출처는 docs/KEYWORD_DESIGN.md (§2 키워드, §4 테마, §5 LCB·단테의 시계). 효과 구현은 전투 쪽(TeamSynergy 등).
## "(미구현)" 표기는 효과 코드가 아직 없는 단계다.

static func build_all() -> Array[SynergyData]:
	var out: Array[SynergyData] = []
	out.append(_make("LCB", "LCB", 0, Enums.Keyword.NONE, Enums.ThemeTag.NONE, [2, 4, 6],
		["LCB 2: 라운드 종료 엔케팔린 +1",
		 "LCB 4: 라운드 종료 엔케팔린 +2, 무료 리롤 +1 (기본과 별도)",
		 "LCB 6: 라운드 종료 엔케팔린 +4, 무료 리롤 +1 (기본과 별도)"]))
	out.append(_make("BURN", "화상", 1, Enums.Keyword.BURN, Enums.ThemeTag.NONE, [2, 4, 6],
		["화상 2: 화상 부여 시 p +1, 화상 p 상한 12",
		 "화상 4: 화상 틱 주기 1.0초 → 0.5초, 화상 p 상한 15, 부여 시 c +1",
		 "화상 6: 잿불 전이 — 화상 보유 적 처치 시 인접 적에게 p×c×0.5 피해(상한 120), 화상 ceil(p/2)·c3 부여 (시체당 1회)"]))
	out.append(_make("BLEED", "출혈", 1, Enums.Keyword.BLEED, Enums.ThemeTag.NONE, [2, 4, 6],
		["출혈 2: 출혈 피해 ×1.25",
		 "출혈 4: 출혈 p 상한 15, 출혈 피해의 20%만큼 출혈을 건 팀의 최저 HP 비율 아군 회복",
		 "출혈 6: 붉은 연회 — 출혈 대상 공격 시 출혈 유닛 스킬 위력 ×1.35, 출혈 c 소모는 발동 2회당 1회"]))
	out.append(_make("CHARGE", "충전", 1, Enums.Keyword.CHARGE, Enums.ThemeTag.NONE, [2, 4, 6],
		["충전 2: 개막 충전 5, 소모 위력 계수 k 0.04 (10 소모 시 ×1.40)",
		 "충전 4: 충전 소모 시 최대 HP 12% 보호막(5초), 충전 유닛 마나 획득 ×1.2",
		 "충전 6: 개막 충전 10, 충전 상한 20 (20 소모 시 ×1.80)"]))
	out.append(_make("RUPTURE", "파열", 1, Enums.Keyword.RUPTURE, Enums.ThemeTag.NONE, [2, 4, 6],
		["파열 2: 파열 p 상한 10, 파열 부여 시 c +1",
		 "파열 4: 파열 발동 시 35% 확률로 c 미소모",
		 "파열 6: 파열 p 상한 15, 쾌감 — 파열 p 10 이상인 대상에게 들어가는 코인은 확정 치명타"]))
	out.append(_make("TREMOR", "진동", 1, Enums.Keyword.TREMOR, Enums.ThemeTag.NONE, [2, 4, 6],
		["진동 2: 진동 게이지 3% → 4% (p당), 평타 3회째마다 진동 폭발",
		 "진동 4: 진동 폭발 시 대상 주변 1칸 적에게 HP 피해 50% + 진동 p+1·c+1",
		 "진동 6: 진동 폭발 적중 시 기절 1.2초 + 3초간 받는 피해 ×1.30 (파쇄)"]))
	out.append(_make("SINKING", "침잠", 1, Enums.Keyword.SINKING, Enums.ThemeTag.NONE, [2, 4, 6],
		["침잠 2: 침잠 임계 SP -30, 침잠 마나 감소 2 → 4",
		 "침잠 4: 침잠 우울 피해 ×1.5",
		 "침잠 6: 침잠 쇄도 — 쇄도 스킬 마지막 코인 후 p×c 피해, 이후 침잠 제거"]))
	out.append(_make("POISE", "호흡", 1, Enums.Keyword.POISE, Enums.ThemeTag.NONE, [2, 4, 6],
		["호흡 2: 호흡 획득 시 p +1",
		 "호흡 4: 치명 시 3초간 공속 +5% (최대 4중첩)",
		 "호흡 6: 명경지수 — 호흡 p 상한 20, 치명 확률 100% 초과분 1%당 치명 피해 +1%"]))
	out.append(_make("THEME_LIU", "리우 협회", 2, Enums.Keyword.NONE, Enums.ThemeTag.LIU, [2, 3],
		["리우 2: 인접 아군 ATK +10% (중복 없음)",
		 "리우 3: 인접 아군 ATK +20%, 인접 아군 평타 앞면 코인이 화상 p1·c1 부여"]))
	out.append(_make("THEME_LAMANCHALAND", "라 만차랜드", 2, Enums.Keyword.NONE, Enums.ThemeTag.LAMANCHALAND, [2, 3],
		["라 만차랜드 2: 출혈 보유 적 사망 시 아군 전체 마나 +15",
		 "라 만차랜드 3: 아군 전체 마나 +30, 혈찬 — 적이 받은 출혈 피해의 25%만큼 라 만차 아군 중 HP 비율 최저 아군 회복"]))
	out.append(_make("THEME_WSHIP", "W사", 2, Enums.Keyword.NONE, Enums.ThemeTag.WSHIP, [2, 3],
		["W사 2: 스킬 위력 ×1.15",
		 "W사 3: 스킬 위력 ×1.30, 처치 시 적 후열 인접 빈칸으로 순간이동 + 충전 5 (유닛당 3초 쿨)"]))
	out.append(_make("THEME_ZWEI", "남부 츠바이 협회", 2, Enums.Keyword.NONE, Enums.ThemeTag.ZWEI, [2, 3],
		["츠바이 2: 개막 보호막 최대 HP 15%, 도발 — 거리 2 이내 적은 츠바이 유닛을 우선 타겟 (거리 차 1 이하일 때)",
		 "츠바이 3: 개막 보호막 최대 HP 25%, HP 40% 미만 첫 진입 시 보호막 15% 재부여"]))
	out.append(_make("THEME_WUTHERING", "에드가 가문", 2, Enums.Keyword.NONE, Enums.ThemeTag.WUTHERING, [2, 3],
		["가문 2: 적 전체 개막 SP -10, 워더링 아군 처치 시 적 전체 SP -5·마나 -10",
		 "가문 3: 적 전체 개막 SP -20, 워더링 아군 처치 시 적 전체 SP -10·마나 -15"]))
	out.append(_make("THEME_HEUKSU", "흑수", 2, Enums.Keyword.NONE, Enums.ThemeTag.HEUKSU, [2, 3],
		["흑수 2: 이동 속도 +30%, 2칸 이상 이동 후 첫 타격에 파열 p+1·c+2 (미구현)",
		 "흑수 3: 평타 코인 +1 (미구현)"]))
	out.append(_make("THEME_GEOMGYE", "검계", 2, Enums.Keyword.NONE, Enums.ThemeTag.GEOMGYE, [2, 3],
		["검계 2: 골단 — 합 패배 또는 HP 35% 첫 진입 시 즉시 평타 1회(전부 앞면·확정 치명), 6초 쿨 (미구현)",
		 "검계 3: 골단 발동 시 호흡 p4·c4 부여 (미구현)"]))
	out.append(_make("DANTE_CLOCK", "단테의 시계 공명", 3, Enums.Keyword.NONE, Enums.ThemeTag.NONE, [6, 9],
		["단테의 시계 6: 서로 다른 수감자 6명 — 전투 시작 시 팀 전원 HP +8%, ATK +8%, 개막 SP +5",
		 "단테의 시계 9: 서로 다른 수감자 9명 — 전투 시작 시 팀 전원 HP +15%, ATK +15%, 개막 SP +15, 개막 마나 +20"]))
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
