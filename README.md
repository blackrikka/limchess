# Limbus Mirror Board (MVP)

림버스 컴퍼니 세계관을 차용한 팬 메이드 오토배틀러 프로토타입입니다. Godot 4.3 (GDScript)로 작성되었고, 1개 층 · 15종 플레이어 유닛(+ 적 전용 그레고르 12종) · 시너지 · 상점 · 사건 · 정비소 · 보스로 구성된 MVP 범위를 다룹니다. 구현 규칙과 파일 소유권은 `docs/MVP_CONTRACT.md`를 기준으로 합니다.

## 실행 방법 (Godot 4.3)

1. Godot 4.3 이상(표준 버전, GL Compatibility 렌더러 사용)을 설치합니다.
2. Godot Project Manager에서 **Import**를 누르고 이 저장소 루트의 `project.godot`을 선택합니다.
3. 에디터를 열고 **F5(Run Project)** 를 누릅니다. 메인 씬은 `res://scenes/main/Main.tscn`입니다.
창 크기는 1280×720, 스트레치 모드는 `canvas_items`입니다. 모든 UI는 코드로 생성하며 `.tscn`은 `scenes/main/Main.tscn`과 테스트용 `scripts/dev/smoke_test.tscn` 두 개뿐입니다.

### 헤드리스 검사 / 스모크 테스트

CI나 터미널에서 Godot 4.3 바이너리(`godot`)로 확인할 수 있습니다. 아래 명령은 저장소 루트에서 실행합니다.

```
# 1) 클래스 캐시 생성 (처음 한 번, 또는 스크립트 추가 후)
godot --headless --path . --import

# 2) 메인 씬을 120프레임 실행하고 종료 (파싱/초기화 오류 확인)
godot --headless --path . --quit-after 120

# 3) 스모크 테스트 (런 시작, 상점/리롤/수입, 시너지, 적 구성, 3배속 전투 1회 이상 끝까지,
#    맵 경로 걷기, 사건 결과, Main 전체 흐름). 실패가 있으면 종료 코드 1.
godot --headless --path . res://scripts/dev/smoke_test.tscn
```

현재 스모크 테스트 결과: 163개 확인 통과, 실패 0개(무작위 4v4 전투 20회 — 매 틱 "두 유닛이 같은 칸에 정지하지 않음" 불변식 검사 포함, 경로 계획기, 일시정지/배속 키, 디버그 치트, 전투 2회 `battle_finished`까지, 기프트 장착/합성/판매/스탯/강화/준비 화면 드롭 포함). 종료 시 "ObjectDB instances leaked" 경고가 나오는데 테스트가 만든 일부 노드를 명시적으로 해제하지 않아서이며 결과에는 영향이 없습니다.

### 실제 창으로 실행 / 화면 캡처 (Linux, 가상 디스플레이)

GL 렌더러를 쓰는 창이 필요하면 `xvfb-run`(Xvfb + Mesa llvmpipe)으로 띄울 수 있습니다. `scripts/dev/screenshot_run.tscn`은 타이틀 → 맵 → 준비(기프트 장착·툴팁·기프트 패널) → 전투 → 정비소 강화 목록을 차례로 거치며 PNG를 저장합니다.

```
xvfb-run -a -s "-screen 0 1280x720x24" godot --path . res://scripts/dev/screenshot_run.tscn -- --out=/절대/경로/shots
```

출력 디렉터리는 `--out=` 로 지정합니다(생략 시 `user://shots`). 한글은 `Noto Sans CJK KR` 등 시스템 폰트가 있어야 제대로 보입니다.

## 조작법 (준비 화면 · 기프트)

- **기프트 보관함 열기:** 오른쪽 열 `E.G.O 기프트 (N)` 버튼. 다시 누르면 `← 적 미리보기`로 돌아갑니다.
- **장착:** 보관함의 기프트 카드를 유닛 칸(보드/벤치)으로 드래그. 유닛당 최대 3개입니다. 칸 아래 3개의 다이아몬드가 장착 상태를 보여 줍니다(금색 = 장착됨).
- **해제:** 다이아몬드를 클릭하거나, 장착된 기프트를 보관함 패널로 드래그합니다. 기프트는 보관함으로 돌아갑니다.
- **유닛 간 이동:** 장착된 기프트 다이아몬드를 다른 유닛 칸으로 드래그합니다.
- **툴팁:** 유닛 위에 마우스를 올리면 체력·공격력과 장착 기프트 목록이 나옵니다.
- **판매:** 유닛을 판매 영역에 드롭하면 장착 기프트도 보관함으로 돌아갑니다. 합성 시에는 기프트를 합치고, 3개를 넘는 기프트는 보관함으로 돌아갑니다.
- **정비소 강화:** `기프트 강화`에서 보관함 또는 장착 기프트 하나를 고릅니다. `+`는 효과 ×1.5, `++`는 ×2.0입니다(최대 `++`).

기프트 효과는 전투 시작 시 `Unit.setup`에서 `GameState.gift_effective_mods()`로 합산되어 적용됩니다. 적 유닛에는 기프트가 붙지 않습니다.
- `hp_pct` / `atk_pct` / `atk_speed_pct`: 체력·공격력·공격 속도 배율(%)
- `crit_pct`: 코인 앞면 피해의 치명타 확률(%), 적중 시 피해 ×1.5
- `mana_start`: 전투 시작 마나
- `burn_bonus` / `bleed_bonus`: 이 유닛이 화상·출혈을 부여할 때 더해지는 위력(potency)

> 참고: `godot -s scripts/dev/smoke_test.gd`처럼 `SceneTree` 스크립트로 직접 실행하면 파서가 오토로드 이름(`GameState` 등)을 알지 못해 실패합니다. 반드시 `.tscn`으로 실행하세요.

## 유닛 로스터

**플레이어 유닛 15종** (상점 판매 대상, `resources/data/unit_table.gd`의 `build_roster`)
- 기존 12종: LCB 3종, 리우 협회(화상) 3종, 라 만차랜드(출혈) 3종, W사(충전) 3종.
- 신규 3종: `LCB 수감자 그레고르`(1코, 파열 RUPTURE, 빠른 근접), `남부 츠바이 협회 4과 그레고르`(3코, 진동 TREMOR, 경직 임계 상향 전열), `에드가 가문 승계자 그레고르`(4코, 침잠 SINKING, 사거리 2).

**적 전용 그레고르 12종** (`monster_` 접두사, 상점·`all_units()` 제외, `build_enemy_gregors`)
- 일반(1~2코, 사냥개/폭력배 수준): `G사 일등대리 그레고르`, `료.고.파. 조수 그레고르`, `장미스패너 공방 해결사 그레고르`, `불주먹 사무소 생존자 그레고르`, `쌍갈고리 해적단 부선장 그레고르`, `흑운회 부조장 그레고르`, `오트쿠튀르 르루주 B2F 타래둥지 그레고르`.
- 엘리트(3코, 폭력배의 약 1.5배): `LCE E.G.O AEDD 그레고르`, `흑수 - 사 그레고르`, `밤의 송곳 카피타노 그레고르`, `새벽 사무소 대표 그레고르`, `로보토미 E.G.O 램프 그레고르`.
- 배치: 일반 BATTLE 노드는 로스터·사냥개/폭력배와 섞이고, ELITE 노드 첫 칸은 엘리트 그레고르(별 1), BOSS 호위 2체 중 하나는 50% 확률로 엘리트입니다(`scripts/economy/enemy_builder.gd`).

## 폴더 구조

```
project.godot                  프로젝트 설정 · 오토로드 등록
autoload/                      전역 싱글톤 (이름으로 바로 접근)
  event_bus.gd                 EventBus: 시그널 허브
  game_state.gd                GameState: 런 상태, 보드/벤치/상점, 합성, 수입, XP
  data_registry.gd             DataRegistry: 데이터 캐시 및 조회 API
resources/
  definitions/                 Resource 타입 정의 (class_name)
    enums.gd                   Enums: Keyword / ThemeTag / NodeType / Sinner (ThemeTag: 네이티브 Theme 클래스와 이름 충돌 회피)
    skill_data.gd, unit_data.gd, synergy_data.gd,
    event_data.gd, event_choice_data.gd, gift_data.gd
  data/                        데이터 테이블 (static 함수가 리소스를 생성)
    unit_table.gd, skill_table.gd, synergy_table.gd,
    event_table.gd, gift_table.gd
scenes/
  main/Main.tscn, main.gd      진입점 · 화면 전환
  battle/                      전투 보드, 유닛 뷰, 준비 화면
  map/                         거울 맵
  ui/                          상점 패널, 시너지 HUD, 기프트 보관함(gift_panel.gd), 사건/정비소 모달
scripts/
  combat/, fsm/                전투 로직 · 유닛 상태 머신
  economy/                     상점 롤, 적 구성
  map/                         맵 생성, 사건 결과 처리
  ui/                          limbus_theme.gd (스타일/폰트), limbus_widgets.gd (위젯)
  dev/smoke_test.gd, .tscn     헤드리스 스모크 테스트 (게임 런타임에는 포함되지 않음)
  dev/screenshot_run.gd, .tscn 개발용 화면 캡처 드라이버 (xvfb로 실행, 게임 런타임에는 포함되지 않음)
  dev/autoplay_bot.gd, .tscn   헤드리스 자동 플레이 봇(N회 런, 통계 출력)
  dev/gregor_roster_check.gd, .tscn 그레고르 로스터·적 구성·신규 키워드 검사(헤드리스)
scenes/dev/debug_overlay.gd    디버그 빌드 전용 치트/단축키 오버레이 (Main이 부착)
docs/MVP_CONTRACT.md           구현 계약서
```

새 유닛/시너지/기프트/사건을 추가하려면 `resources/data/*_table.gd`에 항목을 넣으면 됩니다. 유닛 id는 snake_case 규칙을 따릅니다(예: `lcb_meursault`, `liu_gregor`, `w_faust`).

## 구현 현황

**동작하는 것 (MVP 흐름 한 바퀴 완주 가능)**

- 시작 화면 → `새 게임` → LCB 3종 중 2종을 벤치에 지급 → 1층 맵(8열 × 3줄).
- 맵: 노드 이동(금색 펄스), 툴팁, 거울 굴절(노드 치환 / 임시 통로 연결, 거울 조각 소모).
- 준비 화면: 4×4 아군 배치 · 9칸 벤치 · 드래그 앤 드롭 이동 · 판매 영역 · 상점 5슬롯 구매 · 리롤(무료 리롤 우선) · 버스 경험치 구매 · 시너지 HUD · 적 미리보기 · E.G.O 기프트 보관함(장착/해제/이동, 유닛 툴팁).
- 전투: 실시간 8×4 격자, A* 이동, 평타/마나 스킬/코인 토스, SP, 합(Clash, 슬로모션 + 번개 연출), 경직, 1x/2x/3x 배속, 60초 제한 시간.
- 키워드 7종 (설계: `docs/KEYWORD_DESIGN.md`, 상수 단일 출처 `scripts/combat/keyword_rules.gd`):
  - 화상: 대상에 쌓여 1초마다(T2부터 0.5초) 틱 피해. 상한 p 10(T1 12, T2 15) · c 10.
  - 출혈: 보유자가 행동할 때 자가 피해(평타 1회, 스킬은 코인 수만큼). 상한 p 10(T2 15).
  - 진동: 폭발 시 HP 피해와 게이지 누적. 게이지가 차면 1.2초 흐트러짐(기절). 기절은 4초 면역을 공유.
  - 파열: 코인을 맞을 때마다 추가 피해. 공격 행동당 c 1 소모. 상한 p 8~15.
  - 침잠: 공격 행동을 맞을 때 SP 감소·마나 감소, SP가 임계(-45, T1 -30) 이하이면 우울 피해.
  - 호흡(자신): 치명 확률 +4%×p. 치명 시 c 1 소모.
  - 충전(자신): 스택을 스킬 시전에 소모해 위력 ×(1 + k×소모량). 합 승리 시에만 실제 소모.
  - 상태 피해는 SP를 깎지 않고 경직 누적은 50%입니다. 보스(id `boss_`)는 상태 피해·진동 게이지·침잠 SP 감소가 절반입니다.
- 시너지: LCB(수입·무료 리롤 보너스, 히든 `단테의 시계 공명` 포함), 화상·출혈·충전·파열·진동·침잠 티어(2/4/6명), 리우 협회(인접 ATK·평타 화상), 라 만차랜드(처치 시 마나·혈찬), W사(위력·처치 후 순간이동·충전), 남부 츠바이 협회(도발·보호막), 에드가 가문(워더링 개막 SP 억제).
- 사건 3종(제단 / 깨진 거울 / 검의 무덤) + 고정 `지나간다`. 정비소(체력 +20, 기프트 강화 `+`/`++`, +2 엔케팔린).
- 기프트: 9종(`resources/data/gift_table.gd`)을 유닛당 최대 3개 장착. 효과는 전투 시작 시 유닛 스탯에 반영됩니다. 합성 시 기프트는 합쳐지고, 넘치는 기프트와 판매 시 기프트는 보관함으로 돌아갑니다.
- 라운드 수입: 기본 5 + 이자(10당 1, 최대 5) + 연승/연패 보너스 + LCB 시너지. 노드마다 무료 리롤 1회.
- 전투 보상 엔케팔린 +2~4(30% 확률 기프트), 패배 시 단테 피해 `5 + 2 × 남은 적`.
- 보스(크로머 N사) 승리 시 승리 화면, 단테 체력 0 이하 시 게임 오버 화면, 둘 다 `다시 시작`. 보스에게 패배하면 같은 노드에 다시 도전할 수 있습니다.

**TODO / 알려진 한계**

- 전투 중 아군은 서로 통과할 수 있습니다(화면상 겹쳐 지나가는 순간은 정상). 정지는 항상 비어 있는 칸에서만 하며, 목적지를 못 찾으면 제자리에서 기다립니다.
- 기프트 전투 효과는 수치만 반영됩니다. 전장 위에 장착 기프트를 따로 표시하지는 않습니다(툴팁·준비 화면 다이아몬드로만 확인).
- 유닛 고유 스킬 `uptie4_skill_3`는 데이터만 있고 전투에서 사용하지 않습니다(스킬3 사용 중).
- 흑수(HEUKSU)·검계(GEOMGYE) 테마는 단계만 계산하고 효과는 `synergy_effects.gd`의 TODO로 남아 있습니다.
- 로스터에 진동·파열·침잠 유닛이 각 1명, 호흡 유닛은 0명이라 해당 키워드의 T2 이상 단계는 플레이어 편성으로 도달할 수 없습니다. 이 단계들은 `keyword_duel`의 강제 단계 시나리오(S4)로만 검증합니다.
- 5코스트 전설 유닛, 2층 이상, 세이브/로드(`GameState.save_to_dict` 등은 구현됨, 호출 경로 없음)는 MVP 범위 밖입니다.
- 밸런스(적 구성, 수치, 리롤 확률)는 임의 값이며 플레이테스트로 조정하지 않았습니다.
- 모든 비주얼은 코드로 그립니다(에셋 없음). 사운드는 없습니다.
- 한글 폰트가 `assets/fonts/`에 없으면 시스템 폰트에 의존합니다(위 섹션 참고).

## Test play (플레이테스트)

### 에디터에서 열기 / 실행
1. Godot 4.3 Project Manager에서 저장소 루트의 `project.godot`을 Import합니다.
2. 에디터에서 **F5(Run Project)** 를 누르면 메인 씬(`Main.tscn`)이 디버그 빌드로 실행됩니다. 디버그 빌드에서만 치트가 켜집니다.

### 조작
- 시작: `새 게임` → 맵에서 노드 선택(금색으로 펄스하는 노드만 이동 가능) → 준비 화면에서 구매·배치·기프트 장착 → `전투 시작`.
- 준비 화면: 상점 구매, 리롤, 버스 XP, 유닛 드래그 배치, 기프트 드래그 장착(위 "조작법" 참고).
- 전투: `1x / 2x / 3x` 버튼 또는 키보드 **1 / 2 / 3**(배속), **Space**(일시정지 / 재개). 일시정지 중에는 합(Clash)도 멈춥니다.

### 디버그 단축키 (디버그 빌드 전용)
| 키 | 동작 |
|---|---|
| F1 | 도움말 패널 열기 / 닫기 |
| F2 | 엔케팔린 +20 |
| F3 | 무작위 유닛 3명을 벤치에 추가 |
| F4 | 무작위 기프트 3개를 보관함에 추가 |
| F5 | 단테 체력 전부 회복 |
| F6 | 진행 중인 전투 즉시 승리 |
| F7 | 거울 조각 +2 |
| F8 | 버스 경험치 +8 (레벨업 시도) |

### 스모크 테스트 (헤드리스)
```
godot --headless --path /절대/경로/limchess --import
godot --headless --path /절대/경로/limchess res://scripts/dev/smoke_test.tscn
```
기대 결과: `== result: 175 passed, 0 failed`, 종료 코드 0. 키워드 회귀(화상 상한, 합 충전 소모, 시너지 켬/끔 전투 종료)와 LCB 수입/리롤 검사를 포함합니다.

### 키워드 결정적 결투 하네스 (헤드리스)
같은 시드 집합에서 시너지 켬/끔을 비교하고, `docs/KEYWORD_DESIGN.md` §9.1의 시나리오 S0~S7 단언 밴드를 검사합니다. 전투는 렌더링 없이 `BattleBoard.step()`으로 진행합니다.
```
godot --headless --path /절대/경로/limchess res://scripts/dev/keyword_duel.tscn
godot --headless --path /절대/경로/limchess res://scripts/dev/keyword_duel.tscn -- --seeds=100 --only=S1,S3
```
- `--seeds=N`(기본 시나리오당 100; S6·S7은 기본 40이며 `--seeds`를 주면 N을 따른다), `--only=S0,S4`(지정한 시나리오만; 결정성 검사는 항상 실행), `--interleave`(진단용: 시작 직후 양 팀 유닛을 교차 순서로 틱, 아래 참고).
- 출력: 시나리오별 승률(시너지 켬/끔), Δ, 평균 전투 시간, 시간 초과 수, 팀 A 피해의 키워드별 비중, 그리고 단언 결과.
- 단언 위반이 하나라도 있으면 종료 코드 1입니다. 전체 기본 실행은 약 3~4분 걸립니다(S0 자동 재실행은 제거됨; S0 밴드를 벗어나면 `--seeds=300`으로 직접 다시 돌리세요).
- 틱 순서: `BattleBoard.step()`은 매 스텝 유닛 순서를 무작위로 섞어(시드 고정 시 결정적) 동시 공격에서 한 팀이 늘 먼저 맞히는 편향을 없앴습니다. 이전에는 팀 0 승률이 대칭 편성(S0)에서 약 84~89%였습니다. `--interleave`는 진단용으로 남아 있습니다.

### 그레고르 로스터 검사 (헤드리스)
```
godot --headless --path /절대/경로/limchess res://scripts/dev/gregor_roster_check.tscn
```
persona 17종 unit_id 조회, 상점 풀(신규 플레이어 3종 포함, `monster_` 제외), 적 구성 유효성, 신규 시너지/키워드 효과(파열·진동·침잠), 2v2 전투 1회를 검사합니다. 기대 결과: `== result: 40 passed, 0 failed`.

### 자동 플레이 봇 (헤드리스)
실제 `Main` 흐름(맵 → 준비 → 전투 → 결과)을 휴리스틱으로 플레이하고 통계를 출력합니다. 전투는 프레임 대기 없이 3배속 시뮬레이션으로 진행합니다.
```
godot --headless --path /절대/경로/limchess res://scripts/dev/autoplay_bot.tscn -- --runs=30 --seed=1
godot --headless --path /절대/경로/limchess res://scripts/dev/autoplay_bot.tscn -- --runs=5 --seed=1 --verbose   # 전투별 로그 포함
godot --headless --path /절대/경로/limchess res://scripts/dev/autoplay_bot.tscn -- --runs=30 --seed=1 --synergy=off   # 모든 전투 시너지 끔
```
- `--runs=N`(기본 30), `--seed=N`(기본 1), `--verbose`(전투마다 한 줄), `--synergy=off|on`(기본 on, off는 모든 전투에 `synergy_disable`).
- 출력: 런 승률, 평균 도달 깊이, 보스 승률·시도 횟수, 종료 시 단테 체력, 노드 종류별 전투 승률, 구매 상위/하위 유닛, 유닛별 출전 승률, 팀별 키워드 피해 비중(전 전투 합산), 봇이 잡은 오류 수.
- 30런 기준 약 35초(렌더링 없는 헤드리스 실행). 오류가 있으면 종료 코드 1.

## 한글 폰트

기본 Godot 폰트는 한글을 지원하지 않습니다. 다음 중 하나로 설정하세요.

- **권장:** Noto Sans KR 또는 Pretendard 같은 라이선스가 허용하는 한글 폰트를 `assets/fonts/NotoSansKR-Regular.ttf`로 넣습니다. 경로를 바꾸려면 `scripts/ui/limbus_theme.gd`의 `FONT_PATH` 상수를 수정하세요.
- **대체:** 파일이 없으면 시스템 폰트(`Noto Sans CJK KR`, `Malgun Gothic`, `Apple SD Gothic Neo` 순)를 `SystemFont`로 사용합니다. 시스템에 한글 폰트가 없으면 글자가 깨질 수 있습니다.

## 팬 콘텐츠 · 리소스 정책

- 이 프로젝트는 팬이 만든 비영리 학습/프로토타입 작업입니다. Project Moon 및 림버스 컴퍼니와 공식적인 관계가 없습니다.
- 원작의 이미지, 음악, 음성, 대사 원문, 폰트 파일은 저장소에 포함하지 않습니다.
- 모든 비주얼(유닛 플레이트, 노드 아이콘, 패널, 버튼)은 코드(`_draw`, `StyleBoxFlat`, `Label`)로 그립니다. 죄인 색 등은 식별을 위한 색 참조입니다.
- 인물과 단체의 이름은 게임 내 식별 목적으로만 사용합니다. 외부에 배포하거나 상업적으로 쓰려면 원작 권리자의 가이드라인과 폰트 라이선스를 별도로 확인하세요.

## 스프라이트 (로컬 전용)

- 팬 스프라이트는 `assets/sprites/`(gitignore, 커밋 금지)에 임포트해 두고 `SpriteLibrary`가 읽습니다. 없으면 플레이트 드로잉으로 동작합니다. 임포트 방법은 `docs/SPRITES.md`.
- `assets/sprites/`와 `assets/sprite_parts/`는 빈 `.gdignore`로 Godot 임포트에서 의도적으로 제외합니다. 스프라이트는 런타임에 직접 읽으므로 임포트가 필요 없고, 그래서 `--import`가 수 초에 끝납니다. 데스크톱 빌드에 스프라이트를 넣으려면 실행 파일 옆에 `assets/sprites/`를 복사하세요 (`docs/SPRITES.md`의 "Godot에서 실행과 빌드").
- 재생 로직은 `scenes/battle/unit_sprite.gd`(`UnitSprite`)에 있고, `Unit`이 소유하며 FSM 상태(`pose` / `start_action` / `hurt`)가 호출합니다. 배속·일시정지는 `speed_scale`로 반영하고, 합 슬로모션(`Engine.time_scale`)은 엔진이 자동 반영합니다.
- 원본은 오른쪽을 봅니다. 아군은 그대로, 적은 좌우 반전(오프셋 x 부호 반전)합니다.
- 개발용 오버라이드: `--skin-all=<persona_key 또는 unit_id>` 또는 env `LIMCHESS_SKIN_ALL`, `--no-sprites`.
- 포즈 보드(페르소나별 idle/move/hurt/guard/skill/dead 한 장): `xvfb-run -a -s "-screen 0 1280x720x24" godot --path . res://scripts/dev/screenshot_run.tscn -- --persona-shots --personas=liu6_gregor --out=/abs/dir --timeout=300`
- 테스트: `godot --headless --path . res://scripts/dev/test_sprites.tscn` (에셋이 없으면 스킨 검사는 SKIP).
- 합 폴리시 테스트: `godot --headless --path . res://scripts/dev/test_clash_polish.tscn` (중합 쌍 유지·넉백 해제, 승리 스파크 획 수, 실스킨 1v1 쌍 성립 시간, 4v4 시각 간격 스캔; 스킨이 없으면 시간 검사는 SKIP).
- 스프라이트 동작 쇼케이스 영상(개발용, Movie Maker): 페르소나별 포즈 순회(Part 1) → 실제 `BattleBoard` 전투 1x(Part 2)를 녹화합니다. 복사본 저장소에서 실행하세요(`--write-movie`는 경로를 바꿀 수 있는 임시 폴더에 씁니다).
  ```
  xvfb-run -a -s "-screen 0 1280x720x24" godot --path <복사본> res://scripts/dev/sprite_video.tscn --write-movie <out>/raw.avi --fixed-fps 30 --quit-after 20000 -- --timeout=900
  ffmpeg -y -i <out>/raw.avi -c:v libx264 -pix_fmt yuv420p -crf 20 -movflags +faststart <out>/sprite_test.mp4
  ```
  옵션(`--` 뒤): `--skill-speed=2.0`(스킬 재생 배속), `--parts=1` 또는 `--parts=2`(한쪽만), `--seed=N`(전투 시드).
