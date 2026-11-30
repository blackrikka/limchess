class_name UnitTable
extends RefCounted
## 유닛 데이터 테이블. skills는 SkillTable.build_all() 결과를 넘긴다.
## build_roster(): 플레이어 로스터 15종(상점 판매 대상). build_enemies(): 몬스터 2종 + 보스.
## build_enemy_gregors(): 적 전용 그레고르 12종(monster_ 접두사, 상점 제외).
## 스탯 가이드(1성): 1코 500/45, 2코 700/60, 3코 950/80, 4코 1300/105 (HP/ATK).

static func build_roster(skills: Dictionary) -> Array[UnitData]:
	var out: Array[UnitData] = []
	var lcb_color_m := Color(0.851, 0.851, 0.851)
	var crimson := Color(0.757, 0.071, 0.122)
	var lcb_blue := Color(0.169, 0.424, 0.690)
	var liu_color := Color(0.85, 0.42, 0.18)
	var lamancha_color := Color(0.35, 0.62, 0.30)
	var wship_color := Color(0.45, 0.45, 0.78)

	# LCB (1코)
	out.append(_make("lcb_meursault", "뫼르소", Enums.Sinner.MEURSAULT, 1, Enums.ThemeTag.NONE,
		[Enums.Keyword.BURN], 500, 45, 1, 1.3, lcb_color_m, skills, "trait_meursault"))
	out.append(_make("lcb_donquixote", "돈키호테", Enums.Sinner.DONQUIXOTE, 1, Enums.ThemeTag.NONE,
		[Enums.Keyword.BLEED], 500, 45, 2, 1.3, crimson, skills, "trait_donquixote"))
	out.append(_make("lcb_heathcliff", "히스클리프", Enums.Sinner.HEATHCLIFF, 1, Enums.ThemeTag.NONE,
		[Enums.Keyword.CHARGE], 500, 45, 1, 1.3, lcb_blue, skills, "trait_heathcliff"))

	# 리우 협회 (화상)
	out.append(_make("liu_gregor", "그레고르", Enums.Sinner.GREGOR, 2, Enums.ThemeTag.LIU,
		[Enums.Keyword.BURN], 700, 60, 1, 1.2, liu_color, skills, "trait_liu_gregor"))
	out.append(_make("liu_ishmael", "이스마엘", Enums.Sinner.ISHMAEL, 3, Enums.ThemeTag.LIU,
		[Enums.Keyword.BURN], 950, 80, 2, 1.1, liu_color, skills, "trait_liu_ishmael"))
	out.append(_make("liu_roja", "로쟈", Enums.Sinner.ROJA, 4, Enums.ThemeTag.LIU,
		[Enums.Keyword.BURN], 1300, 105, 3, 1.0, liu_color, skills, "trait_liu_roja"))

	# 라 만차랜드 (출혈)
	out.append(_make("otis_barber", "오티스", Enums.Sinner.OUTIS, 2, Enums.ThemeTag.LAMANCHALAND,
		[Enums.Keyword.BLEED], 700, 60, 1, 1.2, lamancha_color, skills, "trait_otis_barber"))
	out.append(_make("gregor_priest", "그레고르 신부", Enums.Sinner.GREGOR, 3, Enums.ThemeTag.LAMANCHALAND,
		[Enums.Keyword.BLEED], 950, 80, 1, 1.1, lamancha_color, skills, "trait_gregor_priest"))
	out.append(_make("roja_princess", "로쟈 공주", Enums.Sinner.ROJA, 4, Enums.ThemeTag.LAMANCHALAND,
		[Enums.Keyword.BLEED], 1300, 105, 3, 1.0, lamancha_color, skills, "trait_roja_princess"))

	# W사 (충전)
	out.append(_make("w_faust", "파우스트", Enums.Sinner.FAUST, 2, Enums.ThemeTag.WSHIP,
		[Enums.Keyword.CHARGE], 700, 60, 1, 1.2, wship_color, skills, "trait_w_faust"))
	out.append(_make("w_ryoshu", "료슈", Enums.Sinner.RYOSHU, 3, Enums.ThemeTag.WSHIP,
		[Enums.Keyword.CHARGE], 950, 80, 1, 1.1, wship_color, skills, "trait_w_ryoshu"))
	out.append(_make("w_donquixote", "돈키호테 (W사)", Enums.Sinner.DONQUIXOTE, 4, Enums.ThemeTag.WSHIP,
		[Enums.Keyword.CHARGE], 1300, 105, 2, 1.0, wship_color, skills, "trait_w_donquixote"))

	# 그레고르 페르소나 (플레이어 3종: 설계 로스터 기준)
	var rupture_color := Color(0.62, 0.46, 0.22)
	var zwei_color := Color(0.40, 0.55, 0.45)
	var edgar_color := Color(0.36, 0.30, 0.52)
	# LCB 수감자 그레고르 (1코, 빠른 근접, 파열)
	out.append(_make("lcb_gregor", "LCB 수감자 그레고르", Enums.Sinner.GREGOR, 1, Enums.ThemeTag.NONE,
		[Enums.Keyword.RUPTURE], 500, 45, 1, 1.8, rupture_color, skills, "trait_lcb_gregor"))
	# 남부 츠바이 협회 4과 그레고르 (3코, 근접 전열, 진동)
	var zwei := _make("zwei_gregor", "남부 츠바이 협회 4과 그레고르", Enums.Sinner.GREGOR, 3, Enums.ThemeTag.ZWEI,
		[Enums.Keyword.TREMOR], 1100, 72, 1, 1.0, zwei_color, skills, "trait_zwei_gregor")
	zwei.stagger_thresholds.assign([0.6])  # 전열: 경직 임계 상향(버티는 편)
	out.append(zwei)
	# 에드가 가문 승계자 그레고르 (4코, 중거리, 침잠)
	out.append(_make("edgar_heir_gregor", "에드가 가문 승계자 그레고르", Enums.Sinner.GREGOR, 4, Enums.ThemeTag.WUTHERING,
		[Enums.Keyword.SINKING], 1300, 105, 2, 1.0, edgar_color, skills, "trait_edgar_heir_gregor"))
	return out


static func build_enemies(skills: Dictionary) -> Array[UnitData]:
	var out: Array[UnitData] = []
	var mon_color := Color(0.45, 0.40, 0.35)
	var boss_color := Color(0.50, 0.05, 0.08)
	out.append(_make("monster_hound", "사냥개", -1, 1, Enums.ThemeTag.NONE, [], 480, 50, 1, 1.8,
		mon_color, skills, "trait_monster_hound"))
	out.append(_make("monster_thug", "폭력배", -1, 1, Enums.ThemeTag.NONE, [], 700, 55, 1, 1.0,
		mon_color, skills, "trait_monster_thug"))
	var boss := _make("boss_nchromer", "크로머 (N사)", -1, 5, Enums.ThemeTag.NONE, [], 4000, 110, 2, 0.8,
		boss_color, skills, "trait_boss_nchromer")
	boss.stagger_thresholds.assign([0.35, 0.7])
	out.append(boss)
	return out


## 적 전용 그레고르 12종(상점 제외, id 접두사 monster_). 일반 7종(1~2코) + 엘리트 5종(3코, 몬스터 2종의 약 1.5배).
static func build_enemy_gregors(skills: Dictionary) -> Array[UnitData]:
	var out: Array[UnitData] = []
	var normal_color := Color(0.42, 0.38, 0.34)
	var elite_color := Color(0.55, 0.12, 0.10)
	# 일반 (코스트 1: 480/48, 코스트 2: 700/55 — 사냥개·폭력배 수준)
	out.append(_make("monster_g_chief_gregor", "G사 일등대리 그레고르", -1, 1, Enums.ThemeTag.NONE, [Enums.Keyword.RUPTURE], 480, 48, 1, 1.6,
		normal_color, skills, "trait_monster_g_chief_gregor"))
	out.append(_make("monster_ryogopa_assistant_gregor", "료.고.파. 조수 그레고르", -1, 1, Enums.ThemeTag.NONE, [Enums.Keyword.POISE], 480, 48, 1, 1.4,
		normal_color, skills, "trait_monster_ryogopa_assistant_gregor"))
	out.append(_make("monster_rose_spanner_fixer_gregor", "장미스패너 공방 해결사 그레고르", -1, 1, Enums.ThemeTag.NONE, [Enums.Keyword.CHARGE], 480, 48, 2, 1.0,
		normal_color, skills, "trait_monster_rose_spanner_fixer_gregor"))
	out.append(_make("monster_firefist_survivor_gregor", "불주먹 사무소 생존자 그레고르", -1, 2, Enums.ThemeTag.NONE,
		[Enums.Keyword.BURN], 700, 55, 1, 1.2, normal_color, skills, "trait_monster_firefist_survivor_gregor"))
	out.append(_make("monster_twin_hook_pirate_vice_gregor", "쌍갈고리 해적단 부선장 그레고르", -1, 2, Enums.ThemeTag.NONE,
		[Enums.Keyword.BLEED], 700, 55, 1, 1.8, normal_color, skills, "trait_monster_twin_hook_pirate_vice_gregor"))
	out.append(_make("monster_heukunhoe_vice_gregor", "흑운회 부조장 그레고르", -1, 2, Enums.ThemeTag.NONE, [Enums.Keyword.BLEED], 700, 55, 1, 1.0,
		normal_color, skills, "trait_monster_heukunhoe_vice_gregor"))
	out.append(_make("monster_tarae_nest_b2f_gregor", "오트쿠튀르 르루주 B2F 타래둥지 그레고르", -1, 2, Enums.ThemeTag.NONE, [Enums.Keyword.SINKING], 700, 55, 2, 1.0,
		normal_color, skills, "trait_monster_tarae_nest_b2f_gregor"))
	# 엘리트 (코스트 3, 약 1.5배 스탯)
	out.append(_make("monster_lce_ego_aedd_gregor", "LCE E.G.O AEDD 그레고르", -1, 3, Enums.ThemeTag.NONE,
		[Enums.Keyword.BURN], 1050, 80, 2, 1.0, elite_color, skills, "trait_monster_lce_ego_aedd_gregor"))
	out.append(_make("monster_heuksu_sa_gregor", "흑수 - 사 그레고르", -1, 3, Enums.ThemeTag.NONE,
		[Enums.Keyword.BLEED], 1050, 80, 1, 1.0, elite_color, skills, "trait_monster_heuksu_sa_gregor"))
	out.append(_make("monster_night_awl_capitano_gregor", "밤의 송곳 카피타노 그레고르", -1, 3, Enums.ThemeTag.NONE,
		[Enums.Keyword.CHARGE], 1050, 80, 2, 1.0, elite_color, skills, "trait_monster_night_awl_capitano_gregor"))
	out.append(_make("monster_dawn_office_head_gregor", "새벽 사무소 대표 그레고르", -1, 3, Enums.ThemeTag.NONE,
		[Enums.Keyword.RUPTURE], 1050, 80, 1, 1.0, elite_color, skills, "trait_monster_dawn_office_head_gregor"))
	out.append(_make("monster_lobotomy_lamp_ego_gregor", "로보토미 E.G.O 램프 그레고르", -1, 3, Enums.ThemeTag.NONE,
		[Enums.Keyword.TREMOR], 1050, 80, 2, 1.0, elite_color, skills, "trait_monster_lobotomy_lamp_ego_gregor"))
	return out


static func _make(uid: String, dname: String, sinner: int, cost: int, theme: int, kws: Array,
		hp: int, atk: int, rng: int, spd: float, color: Color, skills: Dictionary, trait_id: String) -> UnitData:
	var u := UnitData.new()
	u.unit_id = uid
	u.display_name = dname
	u.sinner_id = sinner
	u.cost = cost
	u.theme_tag = theme
	u.keyword_tags.assign(kws)
	u.unique_trait_id = trait_id
	u.base_hp = hp
	u.base_atk = atk
	u.attack_range = rng
	u.move_speed = spd
	u.stagger_thresholds.assign([0.5])
	u.skill_1 = skills["%s.s1" % uid]
	u.skill_2 = skills["%s.s2" % uid]
	u.skill_3 = skills["%s.s3" % uid]
	u.uptie4_skill_3 = skills["%s.u4" % uid]
	u.sprite_frames = null
	u.placeholder_color = color
	return u
