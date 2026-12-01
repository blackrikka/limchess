class_name PersonaUnits
extends RefCounted
## 페르소나 유닛 테이블 (단일 출처). 한 행 = 페르소나 1종 (스프라이트 폴더 1개 ↔ 유닛 1개).
## 새 페르소나 추가 = 이 표에 행 1개 + tools/persona_map.json 행 1개 + 임포트. 나머지(풀·스킬 명세·DataRegistry)는 자동.
##
## role:
##   "player"        플레이어 로스터 유닛. 생성은 UnitTable.build_roster가 담당하고 이 행은 매핑(스프라이트·검사)만 한다.
##   "enemy_normal"  적 전용 일반(1~2코). BATTLE 풀과 크립 풀에 들어간다.
##   "enemy_elite"   적 전용 엘리트(3코). ELITE 노드 첫 칸, 보스 호위 후보에 들어간다.
##   "enemy_boss_escort"  보스 호위 전용(일반/엘리트 풀에는 안 들어감). 현재 행 없음.
## 적 행 필드: key(persona_key), folder(폴더 이름), sinner("gregor"|"donquixote"), role, unit_id(monster_<key>),
##   name, cost, hp, atk, range, speed, kw(키워드 이름), tier("mon"|"elite": SkillTable 티어), color("normal"|"elite"),
##   names [s1,s2,s3,u4], coins [s1,s2,s3] (선택: 스킬 gif 프레임에서 정한 코인 수, 없으면 티어 기본), kw_slot_limit (선택).
## 적 유닛 sinner_id는 -1, 상점에 나오지 않는다(monster_ 접두사). 스탯 기준: 일반 1코 480/48, 2코 700/55, 엘리트 3코 1050/80.
## coins 규칙(도네 돈키호테 행): 스킬 gif 프레임 수 f에 대해 clamp((f + 2) / 4, 2, 5).

const ROLE_PLAYER := "player"
const ROLE_NORMAL := "enemy_normal"
const ROLE_ELITE := "enemy_elite"
const ROLE_BOSS_ESCORT := "enemy_boss_escort"

const ROWS: Array = [
	# ---- 플레이어 매핑 (그레고르 5 + 돈키호테 2). 유닛 생성은 UnitTable.build_roster ----
	{"key": "lcb_gregor", "folder": "LCB 수감자 그레고르", "sinner": "gregor", "role": "player", "unit_id": "lcb_gregor"},
	{"key": "zwei4_gregor", "folder": "남부 츠바이 협회 4과 그레고르", "sinner": "gregor", "role": "player", "unit_id": "zwei_gregor"},
	{"key": "liu6_gregor", "folder": "남부 리우 협회 6과 그레고르", "sinner": "gregor", "role": "player", "unit_id": "liu_gregor"},
	{"key": "lamancha_priest_gregor", "folder": "라만차랜드 신부 그레고르", "sinner": "gregor", "role": "player", "unit_id": "gregor_priest"},
	{"key": "edgar_heir_gregor", "folder": "에드가 가문 승계자 그레고르", "sinner": "gregor", "role": "player", "unit_id": "edgar_heir_gregor"},
	{"key": "lcb_donquixote", "folder": "LCB 수감자 돈키호테", "sinner": "donquixote", "role": "player", "unit_id": "lcb_donquixote"},
	{"key": "w_cleaner_donquixote", "folder": "W사 3등급 정리 요원 돈키호테", "sinner": "donquixote", "role": "player", "unit_id": "w_donquixote"},

	# ---- 적 전용 그레고르 12 (기존 수치·스킬·키워드 그대로) ----
	{"key": "g_chief_gregor", "folder": "G사 일등대리 그레고르", "sinner": "gregor", "role": ROLE_NORMAL,
		"unit_id": "monster_g_chief_gregor", "name": "G사 일등대리 그레고르", "cost": 1, "hp": 480, "atk": 48, "range": 1, "speed": 1.6,
		"kw": "RUPTURE", "tier": "mon", "color": "normal", "kw_slot_limit": 1,
		"names": ["결재 서류 던지기", "보고 낭독", "대리의 일격", "일등의 호통"]},
	{"key": "ryogopa_assistant_gregor", "folder": "료.고.파. 조수 그레고르", "sinner": "gregor", "role": ROLE_NORMAL,
		"unit_id": "monster_ryogopa_assistant_gregor", "name": "료.고.파. 조수 그레고르", "cost": 1, "hp": 480, "atk": 48, "range": 1, "speed": 1.4,
		"kw": "POISE", "tier": "mon", "color": "normal",
		"names": ["서류 정리", "보조의 가위질", "잡무 돌진", "료고파의 호출"]},
	{"key": "rose_spanner_fixer_gregor", "folder": "장미스패너 공방 해결사 그레고르", "sinner": "gregor", "role": ROLE_NORMAL,
		"unit_id": "monster_rose_spanner_fixer_gregor", "name": "장미스패너 공방 해결사 그레고르", "cost": 1, "hp": 480, "atk": 48, "range": 2, "speed": 1.0,
		"kw": "CHARGE", "tier": "mon", "color": "normal",
		"names": ["스패너 던지기", "볼트 발사", "공방 수리 공격", "해결사의 한방"]},
	{"key": "firefist_survivor_gregor", "folder": "불주먹 사무소 생존자 그레고르", "sinner": "gregor", "role": ROLE_NORMAL,
		"unit_id": "monster_firefist_survivor_gregor", "name": "불주먹 사무소 생존자 그레고르", "cost": 2, "hp": 700, "atk": 55, "range": 1, "speed": 1.2,
		"kw": "BURN", "tier": "mon", "color": "normal",
		"names": ["불주먹", "그을린 연타", "잔불 펀치", "생존자의 화염"]},
	{"key": "twin_hook_pirate_vice_gregor", "folder": "쌍갈고리 해적단 부선장 그레고르", "sinner": "gregor", "role": ROLE_NORMAL,
		"unit_id": "monster_twin_hook_pirate_vice_gregor", "name": "쌍갈고리 해적단 부선장 그레고르", "cost": 2, "hp": 700, "atk": 55, "range": 1, "speed": 1.8,
		"kw": "BLEED", "tier": "mon", "color": "normal",
		"names": ["갈고리 베기", "쌍갈고리 회전", "해적의 찍기", "부선장의 난도질"]},
	{"key": "heukunhoe_vice_gregor", "folder": "흑운회 부조장 그레고르", "sinner": "gregor", "role": ROLE_NORMAL,
		"unit_id": "monster_heukunhoe_vice_gregor", "name": "흑운회 부조장 그레고르", "cost": 2, "hp": 700, "atk": 55, "range": 1, "speed": 1.0,
		"kw": "BLEED", "tier": "mon", "color": "normal",
		"names": ["검은 구름 베기", "흑운 찌르기", "부조장의 돌진", "흑운의 일격"]},
	{"key": "tarae_nest_b2f_gregor", "folder": "오트쿠튀르 르루주 B2F 타래둥지 그레고르", "sinner": "gregor", "role": ROLE_NORMAL,
		"unit_id": "monster_tarae_nest_b2f_gregor", "name": "오트쿠튀르 르루주 B2F 타래둥지 그레고르", "cost": 2, "hp": 700, "atk": 55, "range": 2, "speed": 1.0,
		"kw": "SINKING", "tier": "mon", "color": "normal",
		"names": ["타래 채찍", "둥지 쏘기", "실뭉치 묶기", "타래의 조임"]},
	{"key": "lce_ego_aedd_gregor", "folder": "LCE E.G.O AEDD 그레고르", "sinner": "gregor", "role": ROLE_ELITE,
		"unit_id": "monster_lce_ego_aedd_gregor", "name": "LCE E.G.O AEDD 그레고르", "cost": 3, "hp": 1050, "atk": 80, "range": 2, "speed": 1.0,
		"kw": "BURN", "tier": "elite", "color": "elite",
		"names": ["AEDD 화염 베기", "방화 연속 찌르기", "재의 돌진", "AEDD 폭발"]},
	{"key": "heuksu_sa_gregor", "folder": "흑수 - 사 그레고르", "sinner": "gregor", "role": ROLE_ELITE,
		"unit_id": "monster_heuksu_sa_gregor", "name": "흑수 - 사 그레고르", "cost": 3, "hp": 1050, "atk": 80, "range": 1, "speed": 1.0,
		"kw": "BLEED", "tier": "elite", "color": "elite",
		"names": ["흑수 베기", "사의 연타", "출혈 찌르기", "흑수의 참격"]},
	{"key": "night_awl_capitano_gregor", "folder": "밤의 송곳 카피타노 그레고르", "sinner": "gregor", "role": ROLE_ELITE,
		"unit_id": "monster_night_awl_capitano_gregor", "name": "밤의 송곳 카피타노 그레고르", "cost": 3, "hp": 1050, "atk": 80, "range": 2, "speed": 1.0,
		"kw": "CHARGE", "tier": "elite", "color": "elite",
		"names": ["송곳 찌르기", "방전 송곳", "카피타노 돌진", "밤의 송곳 폭풍"]},
	{"key": "dawn_office_head_gregor", "folder": "새벽 사무소 대표 그레고르", "sinner": "gregor", "role": ROLE_ELITE,
		"unit_id": "monster_dawn_office_head_gregor", "name": "새벽 사무소 대표 그레고르", "cost": 3, "hp": 1050, "atk": 80, "range": 1, "speed": 1.0,
		"kw": "RUPTURE", "tier": "elite", "color": "elite",
		"names": ["결재 파열", "사무소 균열", "대표의 강타", "새벽 붕괴"]},
	{"key": "lobotomy_lamp_ego_gregor", "folder": "로보토미 E.G.O 램프 그레고르", "sinner": "gregor", "role": ROLE_ELITE,
		"unit_id": "monster_lobotomy_lamp_ego_gregor", "name": "로보토미 E.G.O 램프 그레고르", "cost": 3, "hp": 1050, "atk": 80, "range": 2, "speed": 1.0,
		"kw": "TREMOR", "tier": "elite", "color": "elite",
		"names": ["램프 강타", "진동 빛줄기", "E.G.O 지진", "램프의 폭발"]},

	# ---- 적 전용 돈키호테 14 (신규) ----
	{"key": "gumgye_salsu_donquixote", "folder": "검계 살수 돈키호테", "sinner": "donquixote", "role": ROLE_NORMAL,
		"unit_id": "monster_gumgye_salsu_donquixote", "name": "검계 살수 돈키호테", "cost": 2, "hp": 700, "atk": 55, "range": 1, "speed": 1.3,
		"kw": "POISE", "tier": "mon", "color": "normal", "coins": [2, 2, 3],
		"names": ["은밀한 칼끝", "검계 연속 베기", "그림자 돌진", "살수의 일격"]},
	{"key": "n_hammer_donquixote", "folder": "N사 중간 망치 돈키호테", "sinner": "donquixote", "role": ROLE_NORMAL,
		"unit_id": "monster_n_hammer_donquixote", "name": "N사 중간 망치 돈키호테", "cost": 2, "hp": 700, "atk": 55, "range": 1, "speed": 1.0,
		"kw": "TREMOR", "tier": "mon", "color": "normal", "coins": [2, 3, 4],
		"names": ["망치 내려찍기", "진동 타격", "중간 관리 망치", "N사의 망치질"]},
	{"key": "t_collector_donquixote", "folder": "T사 3등급 징수직 직원 돈키호테", "sinner": "donquixote", "role": ROLE_NORMAL,
		"unit_id": "monster_t_collector_donquixote", "name": "T사 3등급 징수직 직원 돈키호테", "cost": 2, "hp": 700, "atk": 55, "range": 1, "speed": 1.2,
		"kw": "CHARGE", "tier": "mon", "color": "normal", "coins": [2, 4, 5],
		"names": ["징수 고지서", "압류 돌진", "징수 전표 찍기", "징수직원의 독촉"]},
	{"key": "east_shank3_donquixote", "folder": "동부 섕크 협회 3과 돈키호테", "sinner": "donquixote", "role": ROLE_NORMAL,
		"unit_id": "monster_east_shank3_donquixote", "name": "동부 섕크 협회 3과 돈키호테", "cost": 2, "hp": 700, "atk": 55, "range": 1, "speed": 1.2,
		"kw": "SINKING", "tier": "mon", "color": "normal", "coins": [2, 2, 3],
		"names": ["동부 섕크 칼날", "3과 연속 찌르기", "가라앉는 돌진", "섕크의 침하"]},
	{"key": "wedge_office_donquixote", "folder": "쐐기 사무소 해결사 돈키호테", "sinner": "donquixote", "role": ROLE_NORMAL,
		"unit_id": "monster_wedge_office_donquixote", "name": "쐐기 사무소 해결사 돈키호테", "cost": 2, "hp": 700, "atk": 55, "range": 1, "speed": 1.0,
		"kw": "POISE", "tier": "mon", "color": "normal", "coins": [3, 2, 2],
		"names": ["쐐기 찍기", "해결 연타", "쐐기 던지기", "해결사의 일격"]},
	{"key": "heuksu_mi_donquixote", "folder": "흑수 - 미 돈키호테", "sinner": "donquixote", "role": ROLE_NORMAL,
		"unit_id": "monster_heuksu_mi_donquixote", "name": "흑수 - 미 돈키호테", "cost": 2, "hp": 700, "atk": 55, "range": 1, "speed": 1.2,
		"kw": "RUPTURE", "tier": "mon", "color": "normal", "coins": [2, 3, 2],
		"names": ["흑수 미의 베기", "미의 파열 찌르기", "흑수 돌진", "미의 일격"]},
	{"key": "middle_finger_donquixote", "folder": "중지 작은 아우 돈키호테", "sinner": "donquixote", "role": ROLE_NORMAL,
		"unit_id": "monster_middle_finger_donquixote", "name": "중지 작은 아우 돈키호테", "cost": 1, "hp": 480, "atk": 48, "range": 1, "speed": 1.4,
		"kw": "BURN", "tier": "mon", "color": "normal", "coins": [2, 3, 5],
		"names": ["작은 아우의 주먹", "불붙은 연타", "중지 돌진", "아우의 분노"]},
	{"key": "lamancha_jangsil_donquixote", "folder": "라만차랜드 실장 돈키호테", "sinner": "donquixote", "role": ROLE_ELITE,
		"unit_id": "monster_lamancha_jangsil_donquixote", "name": "라만차랜드 실장 돈키호테", "cost": 3, "hp": 1100, "atk": 85, "range": 1, "speed": 1.0,
		"kw": "BLEED", "tier": "elite", "color": "elite", "coins": [2, 2, 3],
		"names": ["실장의 명령 봉", "피의 전시 베기", "라만차 실장 돌진", "실장의 최후 통보"]},
	{"key": "gumji_proxy_donquixote", "folder": "검지 대행자 - 개화 E.G.O 대행 돈키호테", "sinner": "donquixote", "role": ROLE_ELITE,
		"unit_id": "monster_gumji_proxy_donquixote", "name": "검지 대행자 - 개화 E.G.O 대행 돈키호테", "cost": 3, "hp": 1050, "atk": 80, "range": 2, "speed": 1.0,
		"kw": "SINKING", "tier": "elite", "color": "elite", "coins": [2, 3, 5],
		"names": ["대행 검지 찌르기", "침묵의 대행", "검지의 낙하", "개화 대행의 심연"]},
	{"key": "south_shank5_donquixote", "folder": "남부 섕크 협회 5과 부장 돈키호테", "sinner": "donquixote", "role": ROLE_ELITE,
		"unit_id": "monster_south_shank5_donquixote", "name": "남부 섕크 협회 5과 부장 돈키호테", "cost": 3, "hp": 1050, "atk": 80, "range": 1, "speed": 1.0,
		"kw": "RUPTURE", "tier": "elite", "color": "elite", "coins": [2, 3, 3],
		"names": ["섕크 파열 찌르기", "5과 연속 타격", "부장의 돌격", "남부 섕크 폭발"]},
	{"key": "south_si5_donquixote", "folder": "남부 시 협회 5과 부장 돈키호테", "sinner": "donquixote", "role": ROLE_ELITE,
		"unit_id": "monster_south_si5_donquixote", "name": "남부 시 협회 5과 부장 돈키호테", "cost": 3, "hp": 1050, "atk": 80, "range": 2, "speed": 1.0,
		"kw": "BURN", "tier": "elite", "color": "elite", "coins": [2, 2, 3],
		"names": ["시 협회 화염 베기", "5과 방화 연타", "부장의 불꽃 돌진", "시 협회 소각"]},
	{"key": "couture_renoir_donquixote", "folder": "오트쿠튀르 르누아르 브랜드 매니저 돈키호테", "sinner": "donquixote", "role": ROLE_ELITE,
		"unit_id": "monster_couture_renoir_donquixote", "name": "오트쿠튀르 르누아르 브랜드 매니저 돈키호테", "cost": 3, "hp": 1050, "atk": 80, "range": 2, "speed": 1.0,
		"kw": "BLEED", "tier": "elite", "color": "elite", "coins": [2, 3, 3],
		"names": ["르누아르 가위질", "브랜드 출혈 연타", "매니저의 돌진", "르누아르 피날레"]},
	{"key": "lobotomy_love_hate_donquixote", "folder": "로보토미 E.G.O 사랑과 증오의 이름으로 돈키호테", "sinner": "donquixote", "role": ROLE_ELITE,
		"unit_id": "monster_lobotomy_love_hate_donquixote", "name": "로보토미 E.G.O 사랑과 증오의 이름으로 돈키호테", "cost": 3, "hp": 1150, "atk": 88, "range": 1, "speed": 1.0,
		"kw": "RUPTURE", "tier": "elite", "color": "elite", "coins": [2, 5, 2],
		"names": ["사랑의 파열", "증오의 연속 베기", "이름 없는 돌진", "증오의 폭발"]},
	{"key": "lobotomy_lantern_donquixote", "folder": "로보토미 E.G.O 초롱 돈키호테", "sinner": "donquixote", "role": ROLE_ELITE,
		"unit_id": "monster_lobotomy_lantern_donquixote", "name": "로보토미 E.G.O 초롱 돈키호테", "cost": 3, "hp": 1050, "atk": 80, "range": 2, "speed": 1.0,
		"kw": "TREMOR", "tier": "elite", "color": "elite", "coins": [3, 4, 5],
		"names": ["초롱 불빛 강타", "진동 등불", "초롱 돌진", "초롱의 폭발"]},

	# ---- 로쟈 (R사/T사/N사/LCCB/거미집/… 신규 적 전용 14종 + 플레이어 매핑 2) ----
	{"key": "liu4_rodion", "folder": "남부 리우 협회 4과 부장 로쟈", "sinner": "rodion", "role": "player", "unit_id": "liu_roja"},
	{"key": "lamancha_princess_rodion", "folder": "라만차랜드 공주 로쟈", "sinner": "rodion", "role": "player", "unit_id": "roja_princess"},
	{"key": "n_hammer_rodion", "folder": "N사 중간 망치 로쟈", "sinner": "rodion", "role": ROLE_NORMAL,
		"unit_id": "monster_n_hammer_rodion", "name": "N사 중간 망치 로쟈", "cost": 2, "hp": 700, "atk": 55, "range": 1, "speed": 1.0,
		"kw": "TREMOR", "tier": "mon", "color": "normal", "coins": [2, 2, 5],
		"names": ["망치 타격", "로쟈의 연속 망치", "중간 관리 내려찍기", "N사 망치의 울림"]},
	{"key": "reindeer4_rodion", "folder": "R사 제 4무리 순록팀 로쟈", "sinner": "rodion", "role": ROLE_ELITE,
		"unit_id": "monster_reindeer4_rodion", "name": "R사 제 4무리 순록팀 로쟈", "cost": 3, "hp": 1050, "atk": 80, "range": 2, "speed": 1.0,
		"kw": "CHARGE", "tier": "elite", "color": "elite", "coins": [2, 5, 5],
		"names": ["순록 돌격", "팀 연쇄 뿔", "순록의 사냥", "4무리 돌진"]},
	{"key": "t_collector2_rodion", "folder": "T사 2등급 징수직 직원 로쟈", "sinner": "rodion", "role": ROLE_NORMAL,
		"unit_id": "monster_t_collector2_rodion", "name": "T사 2등급 징수직 직원 로쟈", "cost": 2, "hp": 700, "atk": 55, "range": 1, "speed": 1.2,
		"kw": "BLEED", "tier": "mon", "color": "normal", "coins": [5, 4, 5],
		"names": ["이차 징수 고지", "징수 압류 돌진", "2등급 독촉", "징수직원의 판결"]},
	{"key": "spider_thumb_rodion", "folder": "거미집 엄지 아비 로쟈", "sinner": "rodion", "role": ROLE_ELITE,
		"unit_id": "monster_spider_thumb_rodion", "name": "거미집 엄지 아비 로쟈", "cost": 3, "hp": 1050, "atk": 80, "range": 2, "speed": 1.0,
		"kw": "SINKING", "tier": "elite", "color": "elite", "coins": [2, 4, 4],
		"names": ["거미줄 베기", "엄지 연타", "아비의 함정", "거미집의 심연"]},
	{"key": "lccb_deputy_rodion", "folder": "LCCB 대리 로쟈", "sinner": "rodion", "role": ROLE_NORMAL,
		"unit_id": "monster_lccb_deputy_rodion", "name": "LCCB 대리 로쟈", "cost": 2, "hp": 700, "atk": 55, "range": 1, "speed": 1.0,
		"kw": "RUPTURE", "tier": "mon", "color": "normal", "coins": [2, 3, 3],
		"names": ["대리 결재 일격", "LCCB 연속 찌르기", "대리의 돌진", "대리 최종 결재"]},
	{"key": "zwei5_rodion", "folder": "남부 츠바이 협회 5과 로쟈", "sinner": "rodion", "role": ROLE_ELITE,
		"unit_id": "monster_zwei5_rodion", "name": "남부 츠바이 협회 5과 로쟈", "cost": 3, "hp": 1050, "atk": 80, "range": 1, "speed": 1.0,
		"kw": "TREMOR", "tier": "elite", "color": "elite", "coins": [3, 3, 3],
		"names": ["5과 진동 강타", "츠바이 충격 파동", "5과 지진 연타", "츠바이 5과의 폭발"]},
	{"key": "dh4_rodion", "folder": "남부 디에치 협회 4과 로쟈", "sinner": "rodion", "role": ROLE_NORMAL,
		"unit_id": "monster_dh4_rodion", "name": "남부 디에치 협회 4과 로쟈", "cost": 2, "hp": 700, "atk": 55, "range": 1, "speed": 1.2,
		"kw": "SINKING", "tier": "mon", "color": "normal", "coins": [2, 3, 5],
		"names": ["디에치 침하 베기", "4과 연속 찌르기", "디에치 돌진", "4과의 심연"]},
	{"key": "couture_repair_rodion", "folder": "오트쿠튀르 수선실 로쟈", "sinner": "rodion", "role": ROLE_NORMAL,
		"unit_id": "monster_couture_repair_rodion", "name": "오트쿠튀르 수선실 로쟈", "cost": 2, "hp": 700, "atk": 55, "range": 1, "speed": 1.0,
		"kw": "POISE", "tier": "mon", "color": "normal", "coins": [2, 2, 5],
		"names": ["수선 바늘", "실 감기 연타", "수선실 돌진", "로쟈의 수선"]},
	{"key": "lobotomy_tears_sword_rodion", "folder": "로보토미 E.G.O 눈물로 벼려낸 검 로쟈", "sinner": "rodion", "role": ROLE_ELITE,
		"unit_id": "monster_lobotomy_tears_sword_rodion", "name": "로보토미 E.G.O 눈물로 벼려낸 검 로쟈", "cost": 3, "hp": 1100, "atk": 85, "range": 1, "speed": 1.0,
		"kw": "RUPTURE", "tier": "elite", "color": "elite", "coins": [2, 2, 3],
		"names": ["눈물의 검 베기", "벼린 연속 찌르기", "절규의 돌진", "눈물의 파열"]},
	{"key": "zebazzi3_rodion", "folder": "북부 제뱌찌 협회 3과 로쟈", "sinner": "rodion", "role": ROLE_NORMAL,
		"unit_id": "monster_zebazzi3_rodion", "name": "북부 제뱌찌 협회 3과 로쟈", "cost": 2, "hp": 700, "atk": 55, "range": 1, "speed": 1.0,
		"kw": "BURN", "tier": "mon", "color": "normal", "coins": [2, 2, 3],
		"names": ["제뱌찌 화염 베기", "3과 연타", "북부 돌진", "제뱌찌의 불길"]},
	{"key": "yakji_docent_rodion", "folder": "약지 야수파 도슨트 로쟈", "sinner": "rodion", "role": ROLE_ELITE,
		"unit_id": "monster_yakji_docent_rodion", "name": "약지 야수파 도슨트 로쟈", "cost": 3, "hp": 1050, "atk": 80, "range": 1, "speed": 1.0,
		"kw": "BLEED", "tier": "elite", "color": "elite", "coins": [2, 2, 5],
		"names": ["도슨트 해설 베기", "야수파 연속 찌르기", "약지 돌진", "도슨트의 절규"]},
	{"key": "wakashu_rodion", "folder": "흑운회 와카슈 로쟈", "sinner": "rodion", "role": ROLE_NORMAL,
		"unit_id": "monster_wakashu_rodion", "name": "흑운회 와카슈 로쟈", "cost": 2, "hp": 700, "atk": 55, "range": 1, "speed": 1.0,
		"kw": "BLEED", "tier": "mon", "color": "normal", "coins": [2, 4, 3],
		"names": ["와카슈 베기", "흑운 연속 찌르기", "와카슈 돌진", "와카슈의 일격"]},
	{"key": "rose_spanner_head_rodion", "folder": "장미스패너 공방 대표 로쟈", "sinner": "rodion", "role": ROLE_ELITE,
		"unit_id": "monster_rose_spanner_head_rodion", "name": "장미스패너 공방 대표 로쟈", "cost": 3, "hp": 1050, "atk": 80, "range": 2, "speed": 1.0,
		"kw": "CHARGE", "tier": "elite", "color": "elite", "coins": [2, 5, 5],
		"names": ["대표 스패너 던지기", "공방 볼트 발사", "대표의 수리", "스패너의 한방"]},
	{"key": "heuksu_sa_rodion", "folder": "흑수 - 사 로쟈", "sinner": "rodion", "role": ROLE_NORMAL,
		"unit_id": "monster_heuksu_sa_rodion", "name": "흑수 - 사 로쟈", "cost": 2, "hp": 700, "atk": 55, "range": 1, "speed": 1.0,
		"kw": "BLEED", "tier": "mon", "color": "normal", "coins": [2, 3, 3],
		"names": ["로쟈 흑수 베기", "사의 연타", "흑수 찌르기", "흑수의 참격"]},
	{"key": "lcb_ryoshu", "folder": "LCB 수감자 료슈", "sinner": "ryoshu", "role": ROLE_NORMAL,
		"unit_id": "monster_lcb_ryoshu", "name": "LCB 수감자 료슈", "cost": 1, "hp": 480, "atk": 48, "range": 1, "speed": 1.2,
		"kw": "SINKING", "tier": "mon", "color": "normal",
		"names": ["수감 결박 베기", "감옥 연타", "LCB 돌진", "수감자의 일격"]},
	{"key": "n_ego_ryoshu", "folder": "N사 E.G.O 경멸, 경외 료슈", "sinner": "ryoshu", "role": ROLE_ELITE,
		"unit_id": "monster_n_ego_ryoshu", "name": "N사 E.G.O 경멸, 경외 료슈", "cost": 3, "hp": 1050, "atk": 80, "range": 1, "speed": 1.0,
		"kw": "POISE", "tier": "elite", "color": "elite",
		"names": ["경멸의 시선", "경외의 참격", "N사 돌진", "E.G.O 심판"]},
	{"key": "lccb_deputy_ryoshu", "folder": "LCCB 대리 료슈", "sinner": "ryoshu", "role": ROLE_NORMAL,
		"unit_id": "monster_lccb_deputy_ryoshu", "name": "LCCB 대리 료슈", "cost": 1, "hp": 480, "atk": 48, "range": 1, "speed": 1.3,
		"kw": "CHARGE", "tier": "mon", "color": "normal",
		"names": ["대리 서류 베기", "결재 찌르기", "LCCB 돌진", "대리의 일격"]},
	{"key": "district20_eurojibi_ryoshu", "folder": "20구 유로지비 료슈", "sinner": "ryoshu", "role": ROLE_NORMAL,
		"unit_id": "monster_district20_eurojibi_ryoshu", "name": "20구 유로지비 료슈", "cost": 2, "hp": 700, "atk": 55, "range": 1, "speed": 1.2,
		"kw": "BLEED", "tier": "mon", "color": "normal",
		"names": ["유로지비 춤 베기", "20구 연타", "지비 돌진", "유로지비의 일격"]},
	{"key": "lobotomy_loneliness_ego_ryoshu", "folder": "로보토미 E.G.O 잔향 · 외로움 료슈", "sinner": "ryoshu", "role": ROLE_ELITE,
		"unit_id": "monster_lobotomy_loneliness_ego_ryoshu", "name": "로보토미 E.G.O 잔향 · 외로움 료슈", "cost": 3, "hp": 1050, "atk": 80, "range": 2, "speed": 1.0,
		"kw": "TREMOR", "tier": "elite", "color": "elite",
		"names": ["잔향 베기", "외로움의 연타", "잔향 돌진", "잔향의 폭발"]},
	{"key": "south_seven6_ryoshu", "folder": "남부 세븐 협회 6과 료슈", "sinner": "ryoshu", "role": ROLE_NORMAL,
		"unit_id": "monster_south_seven6_ryoshu", "name": "남부 세븐 협회 6과 료슈", "cost": 2, "hp": 700, "atk": 55, "range": 1, "speed": 1.0,
		"kw": "BURN", "tier": "mon", "color": "normal",
		"names": ["세븐 베기", "6과 연타", "세븐 돌진", "6과의 일격"]},
	{"key": "spider_sword_ryoshu", "folder": "거미집의 검 료슈", "sinner": "ryoshu", "role": ROLE_NORMAL,
		"unit_id": "monster_spider_sword_ryoshu", "name": "거미집의 검 료슈", "cost": 2, "hp": 700, "atk": 55, "range": 1, "speed": 1.1,
		"kw": "BLEED", "tier": "mon", "color": "normal",
		"names": ["거미줄 베기", "검의 연타", "거미집 돌진", "거미집의 일격"]},
	{"key": "w_cleaner_ryoshu", "folder": "W사 3등급 정리 요원 료슈", "sinner": "ryoshu", "role": "player", "unit_id": "w_ryoshu"},
	{"key": "liu4_ryoshu", "folder": "남부 리우 협회 4과 료슈", "sinner": "ryoshu", "role": ROLE_NORMAL,
		"unit_id": "monster_liu4_ryoshu", "name": "남부 리우 협회 4과 료슈", "cost": 2, "hp": 700, "atk": 55, "range": 1, "speed": 1.0,
		"kw": "BURN", "tier": "mon", "color": "normal",
		"names": ["리우 베기", "4과 연타", "리우 돌진", "리우의 일격"]},
	{"key": "edgar_butler_ryoshu", "folder": "에드가 가문 치프 버틀러 료슈", "sinner": "ryoshu", "role": ROLE_ELITE,
		"unit_id": "monster_edgar_butler_ryoshu", "name": "에드가 가문 치프 버틀러 료슈", "cost": 3, "hp": 1050, "atk": 80, "range": 1, "speed": 1.0,
		"kw": "SINKING", "tier": "elite", "color": "elite",
		"names": ["버틀러 베기", "치프의 연타", "에드가 돌진", "치프 버틀러의 일격"]},
	{"key": "couture_renoir_shoe_ryoshu", "folder": "오트쿠튀르 르누아르 신발관 료슈", "sinner": "ryoshu", "role": ROLE_NORMAL,
		"unit_id": "monster_couture_renoir_shoe_ryoshu", "name": "오트쿠튀르 르누아르 신발관 료슈", "cost": 2, "hp": 700, "atk": 55, "range": 1, "speed": 1.1,
		"kw": "POISE", "tier": "mon", "color": "normal",
		"names": ["신발 차기", "구두 연타", "신발관 돌진", "르누아르의 일격"]},
	{"key": "lobotomy_red_eyes_ego_ryoshu", "folder": "로보토미 E.G.O 적안 · 참회 료슈", "sinner": "ryoshu", "role": ROLE_ELITE,
		"unit_id": "monster_lobotomy_red_eyes_ego_ryoshu", "name": "로보토미 E.G.O 적안 · 참회 료슈", "cost": 3, "hp": 1050, "atk": 80, "range": 1, "speed": 1.0,
		"kw": "RUPTURE", "tier": "elite", "color": "elite",
		"names": ["적안 베기", "참회의 연타", "적안 돌진", "참회의 폭발"]},
	{"key": "ryogopa_chef_ryoshu", "folder": "료.고.파. 주방장 료슈", "sinner": "ryoshu", "role": ROLE_NORMAL,
		"unit_id": "monster_ryogopa_chef_ryoshu", "name": "료.고.파. 주방장 료슈", "cost": 1, "hp": 480, "atk": 48, "range": 1, "speed": 1.2,
		"kw": "POISE", "tier": "mon", "color": "normal",
		"names": ["주방 칼질", "요리 연타", "료고파 돌진", "주방장의 호출"]},
	{"key": "heuksu_mao_ryoshu", "folder": "흑수 - 묘 료슈", "sinner": "ryoshu", "role": ROLE_NORMAL,
		"unit_id": "monster_heuksu_mao_ryoshu", "name": "흑수 - 묘 료슈", "cost": 2, "hp": 700, "atk": 55, "range": 1, "speed": 1.0,
		"kw": "RUPTURE", "tier": "mon", "color": "normal",
		"names": ["흑수 베기", "묘의 연타", "흑수 돌진", "묘의 일격"]},
	{"key": "heukunhoe_wakashu_ryoshu", "folder": "흑운회 와카슈 료슈", "sinner": "ryoshu", "role": ROLE_NORMAL,
		"unit_id": "monster_heukunhoe_wakashu_ryoshu", "name": "흑운회 와카슈 료슈", "cost": 2, "hp": 700, "atk": 55, "range": 1, "speed": 1.0,
		"kw": "BLEED", "tier": "mon", "color": "normal",
		"names": ["와카슈 베기", "흑운 연타", "와카슈 돌진", "흑운의 일격"]},
	{"key": "hongwon_wanderer_ryoshu", "folder": "홍원 방랑무사 료슈", "sinner": "ryoshu", "role": ROLE_NORMAL,
		"unit_id": "monster_hongwon_wanderer_ryoshu", "name": "홍원 방랑무사 료슈", "cost": 2, "hp": 700, "atk": 55, "range": 1, "speed": 1.1,
		"kw": "RUPTURE", "tier": "mon", "color": "normal",
		"names": ["방랑 베기", "홍원 연타", "무사 돌진", "홍원의 일격"]},
]


## 전체 행 (복사본).
static func rows() -> Array:
	return ROWS.duplicate(true)


## 적 전용 행. sinner가 비면 전부, 아니면 그 sinner만.
static func enemy_rows(sinner: String = "") -> Array:
	var out: Array = []
	for r in ROWS:
		if String(r["role"]).begins_with("enemy_") and (sinner == "" or r["sinner"] == sinner):
			out.append(r.duplicate(true))
	return out


## 역할별 unit_id 목록. sinner가 비면 전체.
static func unit_ids(role: String, sinner: String = "") -> Array[String]:
	var out: Array[String] = []
	for r in ROWS:
		if r["role"] == role and (sinner == "" or r["sinner"] == sinner):
			out.append(String(r["unit_id"]))
	return out


## 행 1개 (persona_key 기준). 없으면 {}.
static func by_key(key: String) -> Dictionary:
	for r in ROWS:
		if r["key"] == key:
			return (r as Dictionary).duplicate(true)
	return {}


## SkillTable용 명세 (고정 6칸): [unit_id, tier, kw 이름, [s1,s2,s3,u4], coins [s1,s2,s3] 또는 [], kw_slot_limit (0 = 전 슬롯)].
static func skill_specs() -> Array:
	var out: Array = []
	for r in ROWS:
		if not String(r["role"]).begins_with("enemy_"):
			continue
		var coins: Array = r.get("coins", [])
		out.append([r["unit_id"], r["tier"], r["kw"], r["names"], coins, int(r.get("kw_slot_limit", 0))])
	return out
