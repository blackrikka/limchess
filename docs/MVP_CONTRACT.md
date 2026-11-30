# MVP 구현 계약서 (Phase 1) — 모든 구현자가 반드시 따를 것

타깃: Godot 4.3+ / GDScript (정적 타입 권장). 에셋 파일 없음: 모든 비주얼은 코드(`_draw`, StyleBoxFlat, Label)로 그린다. `.tscn`은 `scenes/main/Main.tscn` 하나만 존재(루트 Node + `main.gd`). 나머지 화면은 스크립트로 노드를 생성한다. 언어는 한국어 UI.

## 0. MVP 범위
LCB 3종(뫼르소·돈키호테·히스클리프, 총 1코 7종 중 3) + 화상·출혈·충전 테마 각 2·3·4코 3명(= 9) = **12종 유닛**. 1개 층(8열×3줄 맵), 사건 3종(타오르는 나비의 제단/깨진 거울 조각/검의 무덤), 정비소, 보스(N사 크로머). 상점·이자·연승·3합성(동기화)·SP·코인토스·합(Clash)·거울 굴절(노드 치환·경로 연결) 구현. 5코스트 전설은 MVP 제외(데이터 슬롯만).

## 1. 파일 소유권 (충돌 금지: 자기 파일만 작성)
| 구현자 | 소유 파일 |
|---|---|
| F 기반 | `project.godot`, `scenes/main/Main.tscn`, `autoload/*.gd`, `resources/definitions/*.gd`, `resources/data/*.gd`, `scripts/ui/limbus_theme.gd`, `scripts/ui/limbus_widgets.gd`, `README.md` |
| B 전투 | `scripts/combat/*.gd`, `scripts/fsm/*.gd`, `scenes/battle/unit_view.gd`, `scenes/battle/battle_board.gd` |
| M 맵·사건 | `scenes/map/*.gd`, `scenes/ui/event_modal.gd`, `scenes/ui/rest_modal.gd`, `scripts/map/*.gd` |
| P 준비·상점 | `scenes/ui/shop_panel.gd`, `scenes/ui/synergy_hud.gd`, `scenes/battle/prep_screen.gd`, `scripts/economy/*.gd` |
| I 통합 | `scenes/main/main.gd` |

## 2. 룩앤필 (림버스 컴퍼니)
`LimbusTheme` 상수(전부 `Color`): `BG=#0b0b0b`, `PANEL=#161616`, `PANEL_LIGHT=#222222`, `GOLD=#f2c200`(강조/선택/타이틀), `CRIMSON=#c1121f`(위험/적/피해), `BONE=#e8e2d0`(본문), `DIM=#7a756a`, `ENCEPHALIN=#f2c200`, `SP_BLUE=#3fa7d6`, `HP_GREEN=#5bbf6a`, `MANA=#7b61ff`. 패널은 **사선 모서리(polygon)** 또는 얇은 금색 테두리 + 좌상단 금색 삼각 마커. 타이틀 문구는 대문자 영문 소제목(예: `MIRROR DUNGEON`, `ENCEPHALIN`) + 한글 본제목 병기. 버튼: 검정 바탕 + 금색 1px 테두리, hover 시 금색 채움+검정 글씨. 죄인 색(유닛 표시용): 뫼르소 `#d9d9d9`, 돈키호테 `#c1121f`, 히스클리프 `#2b6cb0`. 노드 아이콘: 전투=☠ 붉은 마름모, 위험조우=금색 겹마름모, 사건=`?`, 정비소=`+`, 보스=거대 붉은 마름모.
`LimbusTheme` API (static): `build_theme() -> Theme`, `panel_style(border:Color=GOLD, fill:Color=PANEL) -> StyleBoxFlat`, `make_button(text:String, accent:Color=GOLD) -> Button`, `make_label(text:String, size:int=16, color:Color=BONE) -> Label`, `draw_slanted_rect(ci:CanvasItem, rect:Rect2, fill:Color, border:Color, cut:float=8.0)`.
`LimbusWidgets` (static, `extends RefCounted`): `make_bar(color:Color, size:Vector2) -> ProgressBar`, `make_title(en:String, ko:String) -> VBoxContainer`, `make_stat_chip(icon_text:String, value:String, color:Color) -> Control`.

## 3. 오토로드 (project.godot에 등록: EventBus, GameState, DataRegistry)

### EventBus (`autoload/event_bus.gd`) — 시그널만 정의
```
signal gold_changed(new_value:int)
signal hp_changed(new_value:int)
signal unit_died(unit)                    # Unit(=unit_view.gd)
signal clash_started(a, b)
signal clash_won(winner, loser)
signal skill_cast_requested(caster, target)
signal status_triggered(unit, keyword:int, amount:int)
signal battle_finished(player_won:bool)
signal request_scene(name:String, payload:Dictionary)   # name ∈ "map","prep","event","rest","gameover","victory"
signal node_chosen(col:int,row:int)
signal bench_changed()
signal board_changed()
signal shop_changed()
signal synergy_changed()
```

### 열거형 (`resources/definitions/enums.gd`, `class_name Enums`)
```
enum Keyword { NONE, BURN, BLEED, TREMOR, RUPTURE, SINKING, POISE, CHARGE }
enum ThemeTag { NONE, LIU, LAMANCHALAND, ZWEI, HEUKSU, WUTHERING, GEOMGYE, WSHIP }
enum NodeType { BATTLE, ELITE, EVENT, REST, BOSS }
enum Sinner  { YISANG, FAUST, DONQUIXOTE, RYOSHU, MEURSAULT, HONGLU, HEATHCLIFF, ISHMAEL, ROJA, SINCLAIR, OUTIS, GREGOR }
```
(`Enums.Keyword.BURN` 등으로 접근. `NONE`=0.)

### Resource 정의 (`resources/definitions/`)
- `SkillData` (`class_name SkillData extends Resource`): `animation_name:String`, `base_power:int`, `coin_power:int`, `coin_count:int`, `keyword_type:int`, `potency_apply:int`, `count_apply:int`, `hit_frames:Array[float]`, `skill_name:String`.
- `UnitData` (`class_name UnitData`): `unit_id:String`, `display_name:String`, `sinner_id:int`, `cost:int`, `theme_tag:int`, `keyword_tags:Array[int]`, `unique_trait_id:String`, `base_hp:int`, `base_atk:int`, `attack_range:int`(1=근접,2=돌진/중거리,3+=원거리), `move_speed:float`(칸/초), `stagger_thresholds:Array[float]`, `skill_1/2/3:SkillData`, `uptie4_skill_3:SkillData`, `sprite_frames:SpriteFrames`(MVP는 null), `placeholder_color:Color`.
- `SynergyData`: `synergy_id:String`, `display_name:String`, `kind:int`(0=LCB,1=키워드,2=테마), `keyword:int`, `theme:int`, `thresholds:Array[int]`, `tier_descriptions:Array[String]`.
- `EventData`: `event_id:String`, `title:String`, `description:String`, `choices:Array[EventChoiceData]`.
- `EventChoiceData`: `text:String`, `requirement_id:String`(""=없음; 예 `"synergy:BURN:4"`, `"synergy:THEME_GEOMGYE:2"`), `cost_gold:int`, `cost_hp:int`, `result_id:String`(EventResolver가 처리), `result_text:String`.
- `GiftData`: `gift_id:String`, `display_name:String`, `tier:int`, `description:String`, `stat_mods:Dictionary`(키: `"hp_pct"`,`"atk_pct"`,`"crit_pct"`,`"atk_speed_pct"`,`"mana_start"`,`"burn_bonus"`,`"bleed_bonus"` 등).

### DataRegistry (`autoload/data_registry.gd`)
코드로 리소스를 생성해 캐시. API:
`get_unit(id:String)->UnitData`, `all_units()->Array[UnitData]`, `units_of_cost(c:int)->Array[UnitData]`, `get_synergy(id:String)->SynergyData`, `all_synergies()->Array[SynergyData]`, `get_event(id:String)->EventData`, `get_gift(id:String)->GiftData`, `all_gifts()->Array[GiftData]`, `boss_unit_ids()->Array[String]`, `enemy_pool(floor:int, node_type:int)->Array[String]`. 데이터는 `resources/data/unit_table.gd`, `skill_table.gd`, `synergy_table.gd`, `event_table.gd`, `gift_table.gd`의 `static func`로 정의하고 Registry가 읽는다.

**유닛 ID 규칙(snake_case):** `lcb_meursault, lcb_donquixote, lcb_heathcliff` / 화상(리우 협회): `liu_gregor, liu_ishmael, liu_roja` / 출혈(라 만차랜드): `otis_barber, gregor_priest, roja_princess` / 충전(W사): `w_faust, w_ryoshu, w_donquixote`. 보스: `boss_nchromer`(체력 높음, 3코인 광역). 적 일반 유닛은 위 12종 + 몬스터 `monster_hound`, `monster_thug`(코스트 1 취급, 시너지 없음) 풀에서 사용.
- 코스트: LCB=1, 2코(liu_gregor,otis_barber,w_faust)=2, 3코=3, 4코(liu_roja,roja_princess,w_donquixote)=4. 시너지: LCB 3종은 `LCB` 시너지와 각자 키워드(뫼르소=BURN, 돈키호테=BLEED, 히스클리프=CHARGE). 각 테마 3명은 `theme_tag`(LIU/LAMANCHALAND/WSHIP)와 키워드(BURN/BLEED/CHARGE) 모두 보유.
- 스탯 가이드(1성, 1코→4코): HP 500/700/950/1300, ATK 45/60/80/105, 사거리 근접 1 위주(돈키호테·w_donquixote 2, 이스마엘 2, 로쟈 3).

### GameState (`autoload/game_state.gd`)
변수: `dante_hp:int=100`, `dante_max_hp:int=100`, `gold:int=5`, `win_streak:int=0`, `lose_streak:int=0`, `bus_level:int=3`, `bus_xp:int=0`, `floor_index:int=1`, `node_col:int=-1`, `node_row:int=-1`, `mirror_shards:int=2`, `round_no:int=0`, `owned_gifts:Array[String]`(미장착 인벤토리), `event_flags:Dictionary`, `map_data:Dictionary`(MirrorMap이 저장), `board:Array`(길이 16, 아군 4×4 배치. 원소 `null` 또는 `Dictionary` 인스턴스 `{"unit_id":String,"star":int,"gifts":Array[String]}`; 인덱스 = `row*4 + col`, col 0..3 = 전장 x 0..3(좌측), row 0..3), `bench:Array`(길이 9, 동일 원소 형식), `shop:Array`(길이 5, `null` 또는 `unit_id`), `free_rerolls:int=0`, `battle_modifiers:Dictionary`(사건 변조: `"clash_loss_half_power":bool`, `"clash_win_team_mana":int`, `"clash_win_team_sp":int`, `"start_team_sp":int`, `"first_battle_atk_speed_mult":float`).
메서드:
`new_run()`, `add_gold(n)`, `spend_gold(n)->bool`, `damage_dante(n)`, `heal_dante(n)`, `get_max_units_on_board()->int`(= `bus_level`, 최대 9), `count_board_units()->int`, `add_unit_to_bench(unit_id:String, star:int=1)->bool`(빈 칸 없으면 false; 이후 자동 3합성 시도 `try_merge()` 호출), `try_merge()->bool`(보드+벤치 합쳐서 동일 id·동일 star 3개 → 상위 star 1개로 합성(위치는 먼저 발견된 보드칸 우선, 없으면 벤치), 반복), `sell_unit(from_board:bool, index:int)`(환급 = cost × star 3개분: star1=cost, star2=cost*3, star3=cost*9, 단 cost 1은 star≥2일 때 -1이 아닌 그대로), `move_unit(from_zone:String, from_idx:int, to_zone:String, to_idx:int)->bool`(zone ∈ "board","bench"; 보드 배치 상한 초과 시 false; 대상칸 점유 시 스왑), `compute_synergies()->Dictionary`(`{synergy_id:String -> {"count":int,"tier":int}}`; 서로 다른 unit_id 기준으로 카운트, 중복 배치는 1회), `end_round_income()->Dictionary`(기본 5 + 이자 `min(gold/10,5)` + 연승/연패 보너스 연승 2→+1, 4→+2, 6→+3 + LCB 시너지 추가; 즉시 `add_gold` 적용 후 내역 반환 `{"base","interest","streak","synergy","total"}`; `free_rerolls += 1`), `record_battle(player_won:bool)`(승: win_streak+1, lose_streak=0 / 패: win_streak=0 / 비전투 노드는 호출하지 않음 → 연승 유지), `xp_buy()->bool`(4엔케팔린으로 xp+4, 레벨업 임계 `[0,0,2,6,10,20,36,56,80]` 누적, 최대 9), `reroll_cost()->int`(=2; free_rerolls>0이면 0), `save_to_dict()->Dictionary`, `load_from_dict(d)`.
상점 로직은 P 구현자가 `scripts/economy/shop_logic.gd`(`class_name ShopLogic`, static)로 구현: `roll_shop(level:int)->Array`(5슬롯; 레벨별 코스트 확률 표 `3:[75,25,0,0] 4:[60,35,5,0] 5:[45,40,15,0] 6:[30,40,25,5] 7:[20,35,35,10] 8:[15,25,35,25] 9:[10,20,35,35]` 순서=cost1..4, 사건 `shop_excluded_ids`는 `GameState.event_flags["excluded_units"]`(Array[String])로 필터), `buy(slot:int)->bool`, `reroll()->bool`, `unit_price(id)->int`(=cost).

## 4. 전투 (B 구현자)
### BoardGrid (`scripts/combat/board_grid.gd`, `class_name BoardGrid extends RefCounted`)
8×4 좌표계(x 0..7 = 좌→우, y 0..3). 아군 구역 x 0..3, 적군 x 4..7. `AStarGrid2D`, `region=Rect2i(0,0,8,4)`, `cell_size=Vector2.ONE`, `diagonal_mode=DIAGONAL_MODE_AT_LEAST_ONE_WALKABLE`, `default_compute_heuristic/default_estimate_heuristic=HEURISTIC_OCTILE`. API: `setup()`, `occupy(cell:Vector2i, unit)`, `vacate(cell)`, `unit_at(cell)->Object`, `find_path(from:Vector2i, to:Vector2i, mover_team:int)->PackedVector2Array`(**적군 점유 타일만 solid, 같은 팀 점유 타일은 통과 가능**, 최종 목적지가 점유면 그 직전까지), `cell_to_world(cell)->Vector2`, `world_to_cell(pos)->Vector2i`, `cells_in_range(from:Vector2i, r:int)->Array[Vector2i]`(체비셰프 거리), `find_free_adjacent(...)`.
### Unit (`scenes/battle/unit_view.gd`, `class_name Unit extends Node2D`)
필드: `data:UnitData`, `star:int`, `team:int`(0=아군,1=적), `cell:Vector2i`, `hp:float`, `max_hp:float`, `mana:float`, `max_mana:float=100`, `sp:int`(−45..45), `status:StatusComponent`, `gifts:Array[String]`, `state:StringName`, `alive:bool`, `stagger:float`. `setup(unit_data:UnitData, star:int, team:int, gifts:Array, modifiers:Dictionary)`. 스탯 배율 star1=1.0, star2=1.8, star3=3.2 (HP·ATK 모두). 비주얼: `_draw()`로 사선 플레이트(죄인색) + 이름 이니셜(대형 글자) + 성급 별(★) + 체력바(HP_GREEN)·마나바(MANA)·원형 SP 인디케이터. 팀 구분: 적은 붉은 외곽선·좌우 반전. 애니메이션은 Tween으로 모션 표현(돌진=x 이동, 타격=흔들림+플래시, 코인 토스 텍스트 팝업 "●"/"○", 데미지 팝업).
### 전투 루프 (`scenes/battle/battle_board.gd`, `class_name BattleBoard extends Node2D`)
- `start(player_setup:Array, enemy_setup:Array, modifiers:Dictionary)`: setup 원소 = `{"unit_id","star","gifts","cell":Vector2i}`. 전장 배경: 8×4 격자를 `_draw`로 금색 얇은 선, 중앙선은 붉게. 시그널 `battle_finished(player_won:bool)`(EventBus로도 전파). 시간 기반 틱: 유닛별 FSM(`scripts/fsm/state_machine.gd`, `idle_state.gd`, `move_state.gd`, `attack_state.gd`, `skill_state.gd`, `clash_state.gd`, `stagger_state.gd`, `dead_state.gd`, 모두 `State` 베이스(`scripts/fsm/state.gd`) 상속). 배속 버튼(1x/2x/3x) 지원 위해 `speed_scale` 변수 사용(`Engine.time_scale`은 합 연출 슬로모에만).
- 평타: 사거리 안 가장 가까운 적. 평타 1회 = 1스킬 모션(코인 `coin_count`회). 간격 1.0초/공속. 평타마다 마나 +10(적중 대상도 +5). 마나 100 → 스킬2(star≥2이면 스킬3) 시전. star1은 skill_2, star2↑는 skill_3.
- **코인 토스:** 각 코인마다 `heads = randf()*100 < clamp(50+sp,5,95)`; 앞면이면 피해 = (base_power + coin_power) × ATK/100 × (1.0 + 0.0)… 정확히: `dmg = (skill.base_power + (heads ? skill.coin_power : 0)) * atk / 50.0`. (기본 base_power 4~8, coin_power 2~6.) 방어는 없음(MVP). 코인마다 키워드 부여(`keyword_type`, `potency_apply`, `count_apply`)는 `StatusComponent.apply(keyword, potency, count)`.
- **SP:** 처치 +10(처치자), 합 승리 +15, 아군 사망 시 같은 팀 −10, 피격 시 −2, 시작값은 `modifiers["start_team_sp"]`.
- **StatusComponent** (`scripts/combat/status_component.gd`): 키워드별 `{potency,count}`; BURN 1초마다 potency 고정피해 후 count−1; BLEED 공격/스킬 시 potency 피해 후 count−1; CHARGE 소모형(스킬 시 10 소모하면 피해 +40%); RUPTURE/TREMOR/SINKING/POISE는 MVP에서 데이터·UI만(효과는 `# TODO`). 시너지 효과는 `scripts/combat/synergy_effects.gd`(`class_name SynergyEffects`, static `apply_battle_start(units:Array, synergies:Dictionary)`): 화상2: 평타 시 화상 부여 +2, 화상4: 도트 주기 0.5초; 출혈2: 출혈 피해 ×1.2, 출혈4: 출혈 피해의 20% 아군 최저체력 회복; 충전2: 개막 충전 10 부여(충전 스택으로 데미지 +), 충전4: 충전 상한 20; LCB2/4/6는 경제 효과만(Shop 쪽). 테마(리우 2: 인접 아군 ATK +10%, 라 만차랜드 2: 출혈 대상 처치 시 아군 마나 +15, W사 2: 스킬이 방어 무시 +15%).
- **합(Clash)** (`scripts/combat/clash_manager.gd`, `class_name ClashManager extends Node`): `EventBus.skill_cast_requested(caster, target)` 수신. 조건: `target.target == caster`(서로 마주봄), `target.mana >= target.max_mana*0.75`, `target.state`가 행동 가능(Idle/Attack/Move). 성립 시 0.6초 연출(두 유닛 중앙 접근, 금색 번개 라인 `_draw`, `Engine.time_scale=0.4` 후 복구, 화면 흔들림), 코인 위력 대결: 각자 `coin_count`회 토스 후 `(base_power + heads*coin_power)` 합산 비교(동점이면 시전자 승). 승자 SP+15, 패자: 스킬 캔슬+넉백(1칸 후퇴 Tween)+`mana = max_mana*0.35`; 단 `modifiers["clash_loss_half_power"]`가 true면 패자 아군도 스킬을 50% 위력으로 발동. 승리 시 `modifiers["clash_win_team_mana"]`, `["clash_win_team_sp"]` 적용(아군 승리 시).
- 유닛 사망: 격자 vacate, 사망 연출(페이드), `EventBus.unit_died`. 한 팀 전멸 또는 60초 타임아웃(타임아웃 시 남은 체력 합 비교) 시 종료.
- UI 오버레이: 상단 `ROUND`/타이머, 우측 상단 배속 버튼, 하단 중앙 승패 배너("승리 / VICTORY"는 금색, "패배 / DEFEAT"는 붉은색) — 배너는 `battle_board.gd` 내부 CanvasLayer.

## 5. 맵 · 사건 · 정비소 (M 구현자)
- `scripts/map/map_generator.gd` (`class_name MapGenerator`, static): `generate(seed:int)->Dictionary` `{ "cols":8, "rows":3, "nodes":Array(Array[Dictionary]) cols×rows, "edges":Dictionary }`. 노드 `{ "type":int(NodeType), "visited":bool, "event_id":String }`. 간선: key `"c,r"` → `Array[Vector2i]`(다음 열의 (c+1,r')), 인접 줄(|Δr|≤1) 한정, 모든 노드는 최소 1개의 진입/진출을 가지도록 보정. 열 규칙: 1~2열 BATTLE 위주(+1개 EVENT), 3~6열 BATTLE/ELITE/EVENT/REST 섞기, 7열 REST 또는 EVENT 고정(모든 줄 같은 타입), 8열은 전 줄 BOSS(한 노드만 보스로 합쳐도 됨 — 단순화: 8열 3줄 모두 BOSS). 사건 id는 `event_altar`, `event_broken_mirror`, `event_sword_grave` 중 랜덤.
- `scenes/map/mirror_map.gd` (`class_name MirrorMap extends Control`): `GameState.map_data` 없으면 생성. 8열×3줄 노드를 가로 스크롤 없이 화면에 배치(노드 아이콘은 `_draw`), 선은 `Line2D` 또는 `_draw_line`(금색 얇은 선, 방문 경로는 밝게, 도달 불가는 어둡게). 이동 가능한 노드(현재 위치에서 간선으로 연결된 다음 열)만 금색 펄스. 클릭 시 `EventBus.node_chosen(c,r)`. 노드 위 호버 툴팁(유형 한글명). **거울 굴절 패널(좌측 하단)**: 거울 조각 수 표시, 버튼 `노드 치환`(1~2열 앞 노드를 선택 후 유형 선택 BATTLE/EVENT/ELITE로 덮어쓰기, 조각 1 소모), `경로 연결`(현재 열의 인접 줄 사이 임시 통로 개통: 현재 위치 노드에서 `(c+1, r±1)` 간선 추가 — 단, 추가 시 조각 1 소모), 취소 버튼. 좌상단 단테 HP, 엔케팔린, 연승, 층 표시 HUD는 `scripts/ui`가 아니라 이 파일 내부 HUD(`make_hud()`)로 구현하되 스타일은 `LimbusTheme`.
- `scenes/ui/event_modal.gd` (`class_name EventModal extends Control`): `open(event_id:String)`. 제목(금색)·본문·선택지 버튼(조건 불충족은 비활성+DIM 사유 표시; 조건 판정 `requirement_id`는 `GameState.compute_synergies()` 사용). 모든 사건에 최하단 `지나간다` 고정(보상: `+2엔케팔린` 또는 `무료 리롤 1회`). 결과 처리는 `scripts/map/event_resolver.gd`(`class_name EventResolver`, static `resolve(result_id:String)->String`(결과 문구 반환)). 3사건 `result_id` 목록: 
  - 제단(`event_altar`): `altar_burn_gift`(화상4 확정: `GameState.owned_gifts`에 화상 기프트 추가 + `battle_modifiers["start_team_sp"]=10`), `altar_gamble`(60% +6엔케팔린 / 실패 dante_hp−5), `pass_free_reroll`.
  - 깨진 거울(`event_broken_mirror`): `mirror_copy`(5엔케팔린: 보드 첫 유닛 1성 복사본 벤치에 추가), `mirror_exclude`(무료: 미보유 1~2코 유닛 2종 `event_flags["excluded_units"]`에 추가), `pass_gold2`.
  - 검의 무덤(`event_sword_grave`): `grave_half_power`(검계/호흡 확정 — MVP는 합 패배 시 50% 위력: `battle_modifiers["clash_loss_half_power"]=true`; 요구사항은 `synergy:BURN:2`로 대체), `grave_hp_for_mana`(단테 HP −10 → `clash_win_team_mana=15`, `clash_win_team_sp=5`), `pass_free_reroll`.
  결과 확정 후 `EventBus.request_scene("map", {})` 대신 모달 `closed` 시그널(`signal closed`)만 방출한다.
- `scenes/ui/rest_modal.gd` (`class_name RestModal extends Control`, `signal closed`): 정비소. 선택지: 체력 회복(단테 +20), 기프트 강화(MVP는 `owned_gifts` 1개 '+' 접미사 부여), 지나간다(+2엔케팔린).

## 6. 준비 · 상점 · 시너지 HUD (P 구현자)
- `scenes/battle/prep_screen.gd` (`class_name PrepScreen extends Control`): 전투 전 화면. 레이아웃(1280×720 기준 반응형 anchors): 상단 HUD(단테 HP, 엔케팔린 ⟡ 금색, 연승, 층/노드, 버스 레벨·XP바), 좌측 중앙 **4×4 아군 배치 그리드**(칸 호버 하이라이트, `_draw`), 우측 중앙 적 미리보기(실루엣 `?` 또는 이름 목록), 좌측 패널 `SynergyHUD`, 하단 중앙 **벤치 9칸**, 하단 위 **상점 5슬롯**(`ShopPanel`), 버튼들: `리롤 (2)`, `경험치 구매 (4)`, `전투 개시`. 드래그 앤 드롭: 벤치↔보드↔벤치 이동, 상점 카드 클릭=구매→벤치, 유닛을 `판매` 영역(상점 위 붉은 영역)에 드롭하면 판매. 유닛 카드는 `_draw`로 죄인색 사선 플레이트·이니셜·★·코스트 표시.
  `open(node_type:int, enemy_setup:Array)`. `전투 개시` 시 `EventBus.request_scene("battle", {"player_setup":Array,"enemy_setup":Array})`로 전달(player_setup은 보드 상태를 `{"unit_id","star","gifts","cell":Vector2i(col,row)}` 배열로 변환; 아군 x=col(0..3), y=row).
- `scenes/ui/shop_panel.gd` (`class_name ShopPanel extends HBoxContainer`): 5슬롯 카드(코스트별 테두리 색 1=회색 2=초록 3=파랑 4=보라), 클릭 구매, 가격 표시, 엔케팔린 부족 시 어둡게. `GameState.shop` 읽기.
- `scenes/ui/synergy_hud.gd` (`class_name SynergyHUD extends VBoxContainer`): `GameState.compute_synergies()` 결과를 활성(금색)/비활성(DIM) 목록으로 표시. `EventBus.synergy_changed`/`board_changed`/`bench_changed` 수신 시 갱신. 임계 `[2,4,6]`, 테마 `[2,3]`, LCB `[2,4,6]`.
- `scripts/economy/enemy_builder.gd` (`class_name EnemyBuilder`, static): `build(floor:int, node_col:int, node_type:int)->Array`(적 구성 setup 배열, 적 셀은 x 4..7, y 0..3 — 열이 깊어질수록 유닛 수·코스트·star 증가; BOSS는 `boss_nchromer` 1체 + 졸개 2체; ELITE는 star 2 포함).

## 7. 통합 (I 구현자) `scenes/main/main.gd` (`class_name Main extends Node`)
씬 컨테이너 관리. 시작 화면(타이틀: `LIMBUS` 금색 대형 + `MIRROR BOARD` / 버튼 `새 게임`)→`GameState.new_run()`→시작 유닛 지급(LCB 뫼르소·돈키호테·히스클리프 중 2종 벤치)→`map`. `EventBus.request_scene` 및 `node_chosen` 처리:
- 노드 BATTLE/ELITE/BOSS → `prep`(PrepScreen) → `battle`(BattleBoard) → 결과 처리(`GameState.record_battle`, 승리 시 보상 엔케팔린 +2~+4 및 가끔 기프트, 패배 시 `dante_hp -= 5 + 2*살아남은 적 수`; HP ≤ 0 → gameover) → 라운드 수입 `end_round_income()` → map. 보스 승리 시 `victory`.
- EVENT → EventModal 오버레이(맵 위) → 닫히면 `end_round_income()`(연승 유지) → 노드 방문 처리 → map. REST → RestModal 동일.
- 방문 처리: `map_data["nodes"][c][r]["visited"]=true`, `GameState.node_col/row` 갱신.
- 게임오버/승리 화면(Label+버튼 `다시 시작`).
`battle` 씬 전환 payload는 위 `player_setup/enemy_setup` + `battle_modifiers`(= `GameState.battle_modifiers`; 전투 후 `first_battle_atk_speed_mult` 등 1회성 키 제거).
`EventBus.request_scene`의 `name` 허용 값에 `"battle"`도 추가한다.

## 8. 공통 규칙
- `class_name` 사용 파일은 위에 명시된 이름 그대로. 순환 참조 방지: 오토로드(EventBus/GameState/DataRegistry)는 전역 이름으로 참조.
- 주석은 한국어 가능, 식별자는 영어.
- 모든 UI 텍스트 한국어(+영문 소제목). 기본 폰트가 한글을 지원하지 않을 수 있으므로 `ThemeDB.fallback_font` 사용 + README에 "한글 폰트(예: Noto Sans KR/Pretendard)를 `assets/fonts/`에 넣고 `LimbusTheme.FONT_PATH`로 지정" 안내. `LimbusTheme.FONT_PATH` 존재 시 로드, 없으면 시스템 폰트(`SystemFont`, 이름 `["Noto Sans CJK KR","Malgun Gothic","Apple SD Gothic Neo","sans-serif"]`)를 기본 Theme 폰트로 적용.
- 정적 타입 오류 방지: Godot 4.3 문법만 사용(`@export`, `await`, `signal.emit()`, `Callable`).
