# 포맷 재설계 (v2): TFT 시점 · 라운드 진행 · 크립/VS 라운드 · 2D 스프라이트 · 합(Clash) v2

> 상태: **설계 확정안(구현 전)**. 이 문서는 `docs/MVP_CONTRACT.md`(v1, 노드 맵 로그라이크 + 평면 2D 사이드뷰)를 **대체하는 부분**과 **그대로 유지하는 부분**을 함께 정의한다.
> 언어 규칙: 설명은 한국어, 식별자(클래스·함수·시그널·파일)는 영어.
> 병행 작업: `docs/KEYWORD_DESIGN.md`(키워드/시너지 v1)와 호환되도록 작성했다. 작업 패키지 이름이 겹치지 않게 이 문서는 **FR-A ~ FR-F**(Format Redesign), 키워드 문서는 **WP-A ~ WP-F**를 쓴다. 충돌 지점과 호환 규칙은 §5.6.

---

## 0. 결정 요약 (TL;DR)

| 주제 | 결정 | 근거 한 줄 |
|---|---|---|
| 런 구조 | **3층 = 3스테이지, 총 25라운드**(1-1 ~ 3-8). 크립(PvE)·VS(유령 보드 PvP)·선택(오프닝/거울 선택/분기) 라운드 혼합 | TFT 리듬 + 기존 층/보스/사건 자산 재사용, 32~38분 |
| VS 상대 | **RivalRoster: 거울 너머의 단테 7명**(기본, 3~7 설정). 각자 HP 100·탈락·순위. 매 VS 라운드에 1명과 유령 보드 전투, 나머지는 결정적 자동 판정 | 싱글플레이에서 TFT식 HP 레이스와 순위를 재현 |
| 노드 맵 | **폐지하고 "분기 라운드(FLEX)"로 축소**. 층마다 3레인 × 1~2칸 미리보기, 거울 굴절은 FLEX 칸 치환/레인 연결로 유지. 사건·정비소는 FLEX 레인 선택지 | VS 일정은 고정해야 라이벌 HP 레이스가 성립 |
| 카메라 | **(b) 실제 3D 씬 + 기울어진 원근 Camera3D + 카메라 정면 Sprite3D(AnimatedSprite3D) + 2D UI 오버레이** | 진짜 원근·피킹·확장성, Compatibility 렌더러로 웹 가능 |
| 카메라 값 | FOV 30°(세로), pitch −45°, 주시점 (0,0,0.4)에서 거리 13 m → 위치 (0, 9.19, 9.59) | 1280×720에서 보드 x≈235~1045px, 벤치 y≈581px, 유닛 키 ≈131px(현행 130px와 동일) |
| 보드 축 | **TFT의 "위/아래 대치"가 아니라 "좌/우 대치" 유지**(아군 왼쪽, 적 오른쪽), 카메라는 남쪽에서 내려다봄 | 스프라이트가 사이드뷰라 좌우 대치여야 서로 마주 봄 |
| 보드 형상 | **정사각 격자 유지, 8×4(진영당 4×4)**. 헥스 7×4 기각 | BoardGrid/GameState.board(16칸)/EnemyBuilder/인접 시너지 전부 재사용 |
| 합(Clash) | **(D)+(B) 혼합: "합 창(Clash Window)" + 제자리 경량 합**. 카메라 탈취·전역 슬로모 없음, 코인 하나씩 깎는 원작식 결투, 미리 굴린 결정적 결과 재생 | 기울어진 카메라·북적이는 보드에서도 읽히고, 헤드리스 테스트 가능 |
| 구현 전략 | **"그림자 시뮬레이션"**: 기존 `BattleBoard`(Node2D)를 숨긴 채 그대로 돌리고, `BoardView3D`가 유닛 상태를 따라 그린다. 전투 코드 수정 없이 수직 슬라이스 가능 | 지금 전투 코드를 다른 에이전트가 편집 중 |

---

## 1. 라운드 구조

### 1.1 용어와 라운드 타입

```gdscript
# scripts/round/round_types.gd
class_name RoundTypes extends RefCounted
enum RoundType { OPENING, CREEP, ELITE, VS, CAROUSEL, FLEX, EVENT, REST, BOSS }
enum Phase { NONE, CHOICE, PREP, COMBAT, RESULT, INCOME, TRANSITION, GAME_OVER, VICTORY }
```

| RoundType | 한글 | 전투 | 상대 | 연승/연패 영향 | 비고 |
|---|---|---|---|---|---|
| `OPENING` | 거울 선택(개막) | X | - | 없음 | 1-1. 1코 인격+1티어 기프트 카드 5장 중 1장 |
| `CREEP` | 크립 라운드 | O | 몬스터/환상체 | 없음(유지) | 전리품 보장. 패배 시 소량 피해 |
| `ELITE` | 위험 조우 | O | 엘리트 그레고르/환상체 | 없음 | FLEX 레인 선택지. 거울 조각 +1 |
| `VS` | 대결 라운드 | O | 라이벌 단테 유령 보드 | **있음** | 경제 연승/연패의 유일한 원천 |
| `CAROUSEL` | 거울 선택(공유) | X | 라이벌과 공유 드래프트 | 없음 | 2-5, 3-5. HP 낮은 순으로 선택 |
| `FLEX` | 분기 | 결과 타입에 따름 | - | 결과 타입에 따름 | 레인 선택 후 `ELITE`/`EVENT`/`REST`/`CREEP`로 치환되어 실행 |
| `EVENT` | 사건 | X | - | 없음 | 기존 `EventModal`/`EventResolver` 그대로 |
| `REST` | 정비소 | X | - | 없음 | 기존 `RestModal` 그대로 |
| `BOSS` | 층 보스 | O | 보스 + 호위 | 없음 | 1층 크로머 / 2층 피쿼드 선장(데이터 추가 전엔 크로머 강화형) / 3층 최종 |

### 1.2 전체 타임라인 (25라운드)

표기: Prep = 준비 시간(초), Cap = 전투 제한(초), Base = 라운드 기본 수입, PI = 적 파워 지수 목표(§1.6).

**1층 (Stage 1) — 크립 도입 → 첫 VS → 보스**

| 라운드 | 타입 | Prep | Cap | 내용 | 보상 | Base | PI |
|---|---|---|---|---|---|---|---|
| 1-1 | OPENING | 20 | - | 카드 5장(1코 인격+T1 기프트) 중 1. 라이벌도 각자 1장 | 선택 카드 | 0 | - |
| 1-2 | CREEP | 20 | 30 | 사냥개 ×2 | 3 엔케팔린 | 2 | 2 |
| 1-3 | CREEP | 25 | 30 | 사냥개 ×2 + 폭력배 ×1 | 1코 인격 1 + 2 엔케 | 2 | 3 |
| 1-4 | CREEP | 25 | 35 | 폭력배 ×2 + 그레고르 일반 ×1 | T1 기프트 3택1 + 3 엔케 | 3 | 4.5 |
| 1-5 | VS | 30 | 40 | 라이벌 A | 승리 시 +1 엔케 | 5 | (라이벌) |
| 1-6 | FLEX | 25 | 35 | 레인: 위험 조우 / 사건 / 정비소 | 타입별 | 5 | 6 |
| 1-7 | VS | 30 | 40 | 라이벌 B | +1 | 5 | - |
| 1-8 | VS | 30 | 40 | 라이벌 C | +1 | 5 | - |
| 1-9 | BOSS | 40 | 60 | N사 크로머 + 호위 2 | T2 기프트 3택1 + 거울 조각 2 + 6 엔케 | 5 | 9 |

**2층 (Stage 2) — VS 중심 중반**

| 라운드 | 타입 | Prep | Cap | 내용 | 보상 | Base | PI |
|---|---|---|---|---|---|---|---|
| 2-1 | VS | 30 | 40 | 라이벌 | +1 | 5 | - |
| 2-2 | VS | 30 | 40 | 라이벌 | +1 | 5 | - |
| 2-3 | FLEX | 25 | 40 | 레인: 위험 조우 / 사건 / 크립 | 타입별 | 5 | 11 |
| 2-4 | VS | 30 | 40 | 라이벌 | +1 | 5 | - |
| 2-5 | CAROUSEL | 25 | - | 공유 거울 선택 8장(2~3코 인격+T2 기프트) | 선택 카드 | 5 | - |
| 2-6 | VS | 30 | 40 | 라이벌 | +1 | 5 | - |
| 2-7 | FLEX | 25 | 40 | 레인: 사건 / 정비소 / 위험 조우 | 타입별 | 5 | 14 |
| 2-8 | BOSS | 40 | 60 | 피쿼드호 선장(대체: 크로머 2성) + 호위 3 | T3 기프트 3택1 + 4코 인격 1 + 조각 2 | 5 | 17 |

**3층 (Stage 3) — 후반 · 최종전**

| 라운드 | 타입 | Prep | Cap | 내용 | 보상 | Base | PI |
|---|---|---|---|---|---|---|---|
| 3-1 | VS | 30 | 45 | 라이벌 | +1 | 5 | - |
| 3-2 | VS | 30 | 45 | 라이벌 | +1 | 5 | - |
| 3-3 | FLEX | 25 | 45 | 레인: 위험 조우 / 사건 / 정비소 | 타입별 | 5 | 20 |
| 3-4 | VS | 30 | 45 | 라이벌 | +1 | 5 | - |
| 3-5 | CAROUSEL | 25 | - | 공유 거울 선택 8장(3~4코+T3) | 선택 카드 | 5 | - |
| 3-6 | VS | 30 | 45 | 라이벌 | +1 | 5 | - |
| 3-7 | FLEX | 30 | 45 | 레인: 정비소 / 사건 / 위험 조우 | 타입별 | 5 | 24 |
| 3-8 | BOSS(최종) | 45 | 75 | 최종 보스 + 호위 4 | 클리어 | - | 28 |

집계: 전투 라운드 19(크립 3·VS 11·보스 3·FLEX 전투형 최대 5), 비전투 2~7. VS 11회.

### 1.3 런 길이 추정

| 항목 | 횟수 | 평균 초 | 합계 |
|---|---|---|---|
| 준비(전투 라운드) | 19 | 28 (타이머 30, 조기 시작 포함) | 532 |
| 전투(1x 기준, 실제 평균 ≈ Cap의 60%) | 19 | 27 | 513 |
| 결과/수입 패널·전환 | 25 | 6 | 150 |
| 선택 라운드(오프닝·공유·사건·정비소) | 6 | 35 | 210 |
| 합계 | | | **≈ 23.5분 + 사고 시간·일시정지 ≈ 32~38분** |

(2x 배속 사용 시 26~30분. Prep 타이머는 기본 ON, 일시정지 허용 — §6 Q3.)

### 1.4 경제 · HP · XP 규칙 (라운드 단위)

| 규칙 | v1(노드) | v2(라운드) | 구현 위치 |
|---|---|---|---|
| 라운드 수입 | 기본 5 + 이자 + 연승 + LCB | **표의 Base** + 이자(10당 1, 최대 5) + 연승/연패 + LCB. 모든 라운드 종료 시 1회 | `GameState.end_round_income(base_override)` (인자 추가, 기본값 −1 = 기존 5) |
| 연승/연패 | 전투 노드마다 | **VS 라운드에서만** 기록. 크립·보스·선택 라운드는 유지 | `GameState.record_battle()` 호출 위치를 RoundDirector가 결정 |
| 연승 보너스 | 2→+1, 4→+2, 6→+3 | 동일(연패도 동일 표) | 기존 `_streak_bonus()` |
| VS 승리 보너스 | 전투 보상 2~4 + 30% 기프트 | **+1 엔케팔린 고정**(TFT식), 기프트 없음 | RoundDirector |
| 크립 전리품 | - | 표의 보상(확정). 패배해도 **절반**(엔케만, 카드/기프트는 승리 시) | `CreepBuilder.rewards()` |
| 무료 리롤 | 매 노드 +1 | **선택 라운드·FLEX 종료 시에만 +1**(라운드 수가 늘어나므로) + LCB 시너지 | RoundDirector |
| 패시브 XP | 없음 | **매 라운드 +2 XP**(1-1 제외), 기존 `add_bus_xp()` | RoundDirector |
| XP 구매/리롤 | 4→4XP / 2 | 동일 | 기존 |
| 시작 레벨 | 3 | 3 유지(=최대 배치 3) | 기존 |
| 거울 조각 | 층마다 2, 위험 조우 +1 | 층마다 2, 위험 조우 +1, 보스 +2 | FLEX 전용 소비 |

**단테 HP 손실 공식** (`RoundRules.loss_damage(info, survivors)`):

```
VS 패배    : dmg = STAGE_BASE[stage] + Σ_{생존 적} (star + (1 if cost >= 4 else 0))
             STAGE_BASE = {1: 2, 2: 5, 3: 8}
크립/엘리트: dmg = 1 + stage + 생존 적 수          (1층 1-2 ~ 1-4는 최대 4로 캡)
보스 패배  : dmg = {1: 8, 2: 12, 3: 15} + 생존 적 수
타임아웃   : 양측 남은 HP% 합 비교로 승패 판정(기존), 패자 쪽 생존 수 그대로 적용
```

검산: VS 11회 중 절반 패배, 평균 생존 3체(별 1.6) → 회당 약 2~13, 누적 ≈ 45~60. 보스 1회 패배 +15. 단테 HP 100으로 상위권은 3층 진입 시 50~70 잔존.

### 1.5 승리 / 패배 조건과 순위

| 조건 | 결과 |
|---|---|
| 단테 HP ≤ 0 | 즉시 게임 오버. 순위 = (생존 라이벌 수 + 1)위 / (라이벌 수 + 1) |
| 1층·2층 보스 패배 | 피해만 받고 진행(보스 보상 중 엔케만 절반). 재도전 없음 |
| 3-8 최종 보스 패배 | 피해 후 **같은 라운드 재도전**(준비 단계 다시). HP 0까지 |
| 3-8 최종 보스 승리 | **클리어**. 순위 = 1 + (나보다 HP가 높은 생존 라이벌 수) |
| 라이벌 전원 탈락 | 남은 VS 라운드는 `Mirror Echo`(가장 강했던 탈락 라이벌의 마지막 보드, 별 +1 한 명)로 대체, 연승은 계속 기록 |

결과 화면은 "CLEAR/FAILED" + "순위 N/8" 두 축으로 표시.

### 1.6 라이벌(VS 상대) 설계

**RivalRoster**: 기본 7명(설정 3~7). 모두 "거울 굴절로 갈라진 다른 세계의 단테"라는 설정으로 키워드 하나를 선호한다.

| id | 이름 | 선호 키워드/테마 | 성향 |
|---|---|---|---|
| `rival_ash` | 잿빛 거울의 단테 | 화상 / 리우 | 레벨 우선 |
| `rival_feast` | 핏빛 연회의 단테 | 출혈 / 라 만차랜드 | 리롤 우선(1~2코 3성) |
| `rival_oath` | 강철 서약의 단테 | 진동 / 츠바이 | 탱커 전열 |
| `rival_beast` | 검은 짐승의 단테 | 파열 / 흑수 | 연승 공격형 |
| `rival_hill` | 폭풍 언덕의 단테 | 침잠 / 워더링하이츠 | 연패 이자형 |
| `rival_sheath` | 칼집의 단테 | 호흡 / 검계 | 합 특화 |
| `rival_train` | 정리 열차의 단테 | 충전 / W사 | 균형 |

데이터에 없는 키워드 유닛은 현재 풀(`DataRegistry.enemy_pool`, 12종 + `monster_*`)로 대체한다.

```gdscript
# scripts/round/rival_state.gd
class_name RivalState extends RefCounted
var id: String; var display_name: String; var keyword: int; var theme: int
var hp: int = 100; var level: int = 3; var alive: bool = true
var eliminated_round: int = -1; var placement: int = 0
var board: Array = []            # GameState.board와 같은 형식(길이 16, {"unit_id","star","gifts"})
var recent_opponents: Array[String] = []
func power_score() -> float      # Σ cost × STAR_MULT[star-1] × (1 + 0.05×기프트수)
func to_dict() -> Dictionary; static func from_dict(d: Dictionary) -> RivalState
```

- **성장(RivalAI.evolve)**: 라운드마다 목표 레벨표와 목표 파워 지수(PI)를 향해 보드를 갱신. 기존 유닛은 유지하고(라이벌 정체성), 추가/별 상승/교체만 한다. 성향에 따라 ±15%.
  - 목표 레벨: 1-5: 4, 1-8: 5, 2-1: 5, 2-4: 6, 2-6: 7, 3-1: 7, 3-4: 8, 3-6: 8.
  - 목표 PI(평균 플레이어 추정): 1-5: 6, 1-8: 8, 2-2: 11, 2-6: 15, 3-2: 20, 3-6: 25.
  - 모든 무작위는 `RandomNumberGenerator`(seed = `run_seed ^ hash(rival.id) ^ round_index`) — 결정적.
- **매칭(RivalRoster.pick_opponent)**: 생존 라이벌 중 `recent_opponents`(직전 2명) 제외 후, HP가 플레이어와 가장 가까운 순으로 가중치 추첨. 후보가 없으면 제외 규칙 완화.
- **AI 대 AI 판정(RivalRoster.simulate_others)**: 전투 시뮬 없이 파워 비교.
  `P(A승) = 1 / (1 + exp(-(PS_A − PS_B) / (0.15 × (PS_A + PS_B)/2)))`, 패자 생존 적 수 = `clampi(round(n_W × (1 − PS_L/PS_W)) + 1, 1, n_W)`, 피해는 VS 공식 동일. 홀수 인원이면 남는 1명은 `Mirror Echo`와 판정.
- **유령 보드**: VS 전투의 적 배치 = 상대 라이벌의 `board`를 좌우 반전(`x = 7 − col`, `y = row`)한 setup 배열(`VsBuilder.build(rival)`). 라이벌 유닛에는 기프트가 실제로 붙는다(플레이어와 대칭) — 단 v1처럼 적 기프트 미적용 규칙이 있으면 `modifiers["enemy_gifts"]=true`일 때만 적용.

### 1.7 맵 · 거울 굴절 · 사건의 처리

| 기존 요소 | 결정 | 설명 |
|---|---|---|
| 8열×3줄 노드 맵(`MirrorMap`) | **메인 흐름에서 퇴역**(파일은 유지, 레거시/디버그) | VS 일정이 고정되어야 하므로 경로가 라운드 수를 바꾸면 안 됨 |
| 분기 선택 | **FLEX 라운드 + 층별 3레인 루트 스트립** | 층 시작 시 그 층의 FLEX 칸(1층 1칸, 2·3층 2칸) × 3레인 내용을 공개. FLEX 도달 시 현재 레인 및 인접 레인(\|Δ\|≤1) 중 선택 |
| 거울 굴절: 노드 치환 | **FLEX 칸 치환** | 조각 1: 아직 안 온 FLEX 칸 1개를 `ELITE/EVENT/REST/CREEP` 중 하나로 덮어쓰기 |
| 거울 굴절: 경로 연결 | **레인 점프** | 조각 1: 다음 FLEX에서 \|Δ\|=2 레인도 선택 가능 |
| 사건 6종 | **FLEX 레인의 EVENT로 유지**, 결과 처리 그대로 | `EventModal.open(event_id)`, `closed` 시그널 그대로 |
| 정비소 | FLEX 레인의 REST | `RestModal` 그대로 |
| "비전투 노드도 수입·연승 유지" | 그대로 계승 | 모든 라운드 종료 시 수입, 연승은 VS만 변경 |
| 캐러셀 | **CAROUSEL = 카드 드래프트 모달**(빙글빙글 도는 3D 회전목마는 만들지 않음) | 8장 공개, HP 오름차순으로 차례 선택, 라이벌은 선호 키워드 우선 자동 선택 |

루트 스트립 데이터(`GameState.route`):
```
{"floor": 2, "lane": 1, "slots": [ {"round_label":"2-3", "lanes":[t0,t1,t2], "event_ids":["",..]},
                                   {"round_label":"2-7", "lanes":[...], "event_ids":[...]} ],
 "jump_ready": false}
```

### 1.8 라운드 페이즈 흐름

```
           ┌─────────── CHOICE (OPENING / CAROUSEL / FLEX lane / EVENT / REST) ───────────┐
start_run ─┤                                                                                ├─> RESULT ─> INCOME ─> TRANSITION ─> next
           └─ PREP(타이머, 상점·배치·기프트, 적 보드 미리보기) ─> COMBAT(BattleBoard) ──────┘
                                                                     │ 보스(최종) 패배 → PREP 재진입
                                                         HP ≤ 0 → GAME_OVER / 3-8 승리 → VICTORY
```
- FLEX: CHOICE(레인 선택) → 선택 타입이 전투형이면 PREP→COMBAT, 아니면 EVENT/REST 모달.
- 준비 단계 동안 **적 진영에 다음 상대가 대기 포즈로 서 있다**(크립·보스·라이벌 유령 모두). TFT보다 친절한 정보 공개 = 싱글 보정.

### 1.9 RoundDirector API

```gdscript
# scripts/round/round_info.gd
class_name RoundInfo extends RefCounted
var stage: int; var index_in_stage: int; var global_index: int   # 0..24
var label: String                 # "2-4"
var type: int                     # RoundTypes.RoundType
var resolved_type: int            # FLEX 해소 후 타입(그 외 = type)
var prep_sec: float; var battle_cap: float; var base_income: int
var encounter_id: String          # 크립/보스: "creep_1_2", "boss_f1" ...
var reward_id: String
var opponent_id: String = ""      # VS: rival id
var event_id: String = ""

# scripts/round/round_schedule.gd  (static, 위 표가 유일한 데이터 출처)
class_name RoundSchedule extends RefCounted
static func build_run() -> Array[RoundInfo]
static func label_of(stage: int, idx: int) -> String

# scripts/round/round_rules.gd (static, 순수 함수)
class_name RoundRules extends RefCounted
static func loss_damage(info: RoundInfo, survivors: Array) -> int   # survivors: [{"unit_id","star"}]
static func passive_xp(info: RoundInfo) -> int
static func affects_streak(info: RoundInfo) -> bool
static func grants_free_reroll(info: RoundInfo) -> bool

# scripts/round/round_director.gd
class_name RoundDirector extends Node
signal round_started(info: RoundInfo)
signal phase_changed(info: RoundInfo, phase: int)
signal prep_tick(seconds_left: float)
signal combat_requested(info: RoundInfo, enemy_setup: Array, modifiers: Dictionary)
signal choice_requested(info: RoundInfo, payload: Dictionary)   # {"kind":"opening"|"carousel"|"flex"|"event"|"rest", ...}
signal round_resolved(info: RoundInfo, summary: Dictionary)     # {"won","damage","loot":[],"income":{},"rivals":[...]}
signal run_ended(victory: bool, placement: int)

var roster: RivalRoster
var schedule: Array[RoundInfo]
var timer_enabled: bool = true
func start_run(seed: int, rival_count: int = 7) -> void
func current() -> RoundInfo
func begin_round() -> void                   # 현재 라운드 시작 → CHOICE 또는 PREP
func tick(delta: float) -> void              # 준비 타이머(테스트는 수동 호출). 0이면 ready_up()
func ready_up() -> void                      # 전투 개시: combat_requested 방출
func report_combat(player_won: bool, enemy_survivors: Array) -> Dictionary
func report_choice(result: Dictionary) -> void
func advance() -> void                       # 수입·XP·라이벌 진화·다음 라운드
func save_to_dict() -> Dictionary
func load_from_dict(d: Dictionary) -> void
```
RoundDirector는 **화면을 모른다**(Node지만 `_process`는 `tick` 위임만). Main이 시그널을 받아 화면을 띄운다.

---

## 2. 카메라 / 원근 + 2D 스프라이트 (Godot 4.3)

### 2.1 방식 비교

| 기준 | (a) 순수 2D 가짜 원근(사다리꼴 보드, 행별 스케일, y-sort) | (b) 3D 씬 + 기울인 Camera3D + Sprite3D(카메라 정면) | (c) 2D 아이소메트릭 TileMap |
|---|---|---|---|
| 스프라이트 선명도 | 최고(픽셀 1:1 근접) | 좋음(밉맵+선형, 유닛당 ~131px) | 최고 |
| 원근감(TFT 느낌) | 흉내만, 이동 중 스케일 보간 필요 | **진짜 원근**, 카메라 미세 조정 자유 | 원근 없음(평행 투영) |
| 큰 스킬 캔버스(이펙트 포함) | 쉬움 | 쉬움(같은 노드, no_depth_test + 정렬) | 쉬움 |
| 드래그 앤 드롭 피킹 | 사다리꼴 역변환 직접 작성 | `project_ray_origin/normal` + 평면 교차(물리 불필요) | 다이아몬드 좌표 변환 |
| 좌우 반전(사이드뷰) | flip_h | 부모 Node3D scale.x = ±1 | flip_h |
| 깊이 정렬/겹침 | y-sort(현행) | 거리 정렬(원점 기준) = y-sort와 동치 | y-sort |
| 그림자 | 2D 타원 | 블롭 쿼드(Decal은 Compatibility 미지원) | 2D 타원 |
| 저사양/웹 | 최고 | 좋음(유닛 ≤ 30, 라이트 없음, unshaded) | 최고 |
| 헤드리스 테스트 | 쉬움 | 쉬움(투영은 순수 수학, SubViewport로 검증) | 쉬움 |
| HP바/데미지 | 2D 그대로 | 2D 오버레이 + `unproject_position` | 2D 그대로 |
| 확장(카메라 펀치, 보드 회전 연출, 3D 배경) | 어려움 | **쉬움** | 어려움 |
| 아이소 축과 사이드뷰 스프라이트 충돌 | - | - | **대각 축이라 좌우 대치가 어색** |
| 구현량 | 중(가짜 원근 수식이 곳곳에 퍼짐) | 중(뷰 1벌, 로직 무변경) | 중상 |

**결정: (b).** (a)는 "TFT 시점"의 핵심인 원근·카메라 연출이 나중에 막히고, 수식이 피킹/팝업/VFX에 흩어진다. (c)는 대각 축이라 사이드뷰 스프라이트와 맞지 않는다.

### 2.2 보드 축 방향 (핵심 결정)

TFT는 내 진영이 화면 아래, 적이 위다. 우리 스프라이트는 **좌우를 보는 사이드뷰**라 위/아래 대치에서는 서로 옆을 보며 싸우게 된다. 따라서:

```
            (먼 쪽, 화면 위)                       카메라: 남쪽(+Z)에서 45° 내려다봄
   z=-2  ┌───┬───┬───┬───╥───┬───┬───┬───┐
         │0,0│1,0│2,0│3,0║4,0│5,0│6,0│7,0│   row 0 (가장 먼 줄)
         ├───┼───┼───┼───╫───┼───┼───┼───┤
         │   │ 아군 4×4  │║│  적군 4×4  │   │
         ├───┼───┼───┼───╫───┼───┼───┼───┤
         │0,3│   │   │3,3║4,3│   │   │7,3│   row 3 (가장 가까운 줄)
   z=+2  └───┴───┴───┴───╨───┴───┴───┴───┘
   z=+3     [b0][b1][b2][b3][b4][b5][b6][b7][b8]      ← 벤치 9칸(메피스토 좌석), 화면 하단
           x=-4                0                +4
```
- **TFT의 기울기·원근·라운드 감각은 가져오되 대치 축은 좌/우**(림버스 원작 전투 화면과 동일한 감각).
- 유닛은 상대를 향해 좌우로 마주 본다. 위/아래(row) 이동은 앞으로 걸어가는 것이 아니라 "옆으로 비켜 서기"로 읽힌다 — 사이드뷰에서 자연스럽다.

### 2.3 배틀 뷰 씬 트리 (코드로 생성, `.tscn` 추가 없음 원칙 유지)

```
Arena (Node3D)                                  scenes/arena/arena_3d.gd
├─ WorldEnvironment                             배경색 LimbusTheme.BG, ambient 1.0, tonemap 끔
├─ ArenaCamera (Camera3D)                       scenes/arena/arena_camera.gd
├─ BoardMesh (MeshInstance3D: PlaneMesh 8.4×4.4) unshaded, 격자는 셰이더 또는 텍스처(금색 선, 중앙선 붉게)
├─ BenchMesh (MeshInstance3D: PlaneMesh 9×0.9, z=+3) 좌석 9칸
├─ Highlights (Node3D)                          칸 하이라이트 쿼드 풀(MeshInstance3D, y=0.005)
├─ Shadows (Node3D)                             블롭 그림자 쿼드 풀(y=0.01)
├─ Units (Node3D)                               UnitView3D × N
│   └─ UnitView3D (Node3D)                      scenes/arena/unit_view_3d.gd  (발 위치 = 원점)
│       └─ Facing (Node3D, scale.x = ±1)
│           ├─ Body (AnimatedSprite3D)           SpriteLibrary 프레임 공유
│           └─ Plate (Sprite3D)                  스킨 없을 때: Unit.card_texture() 또는 생성 플레이트
├─ Vfx3D (Node3D)                               합 스파크 등(가산 블렌드 Sprite3D)
├─ BoardView3D (Node)                           scenes/arena/board_view_3d.gd (BoardView 구현, 피킹/팝업/하이라이트)
├─ SimHost (Node)                               숨긴 BattleBoard(Node2D, visible=false)가 붙는 자리 = 그림자 시뮬레이션
└─ HudOverlay (CanvasLayer layer=10)            scenes/arena/hud_overlay.gd
    ├─ UnitBars (Control)                       유닛별 HP/마나/SP/별 위젯(unproject_position)
    ├─ Popups (Control)                         데미지 숫자, 코인 ●/○, 합 결과
    └─ (Prep UI: ShopPanel, SynergyHUD, GiftPanel, RoundTrackHud, 타이머, 판매 영역 – FR-D)
```

### 2.4 카메라 파라미터 (1280×720, `keep_aspect = KEEP_HEIGHT`)

| 항목 | 값 | 비고 |
|---|---|---|
| projection | PERSPECTIVE | |
| fov | 30° | 좁은 FOV = 가장자리 스프라이트 왜곡 최소 |
| pitch | −45° (`rotation_degrees.x = -45`) | 50°면 보드가 납작, 40°면 뒷줄 가림 증가 |
| 주시점 | (0, 0, 0.4) | 벤치 쪽으로 0.4 m 치우침 |
| 거리 | 13.0 m → 위치 (0, 9.19, 9.59) | |
| near / far | 0.5 / 60 | |
| 화면 결과(검산) | 먼 줄 y≈205px, 가까운 줄 y≈488px, 벤치 y≈581px, 보드 x≈235~1045px, 유닛 1.3 m ≈ 131px | 상단 HUD 0~56px, 상점 600~720px와 겹치지 않음 |
| 카메라 펀치 | `h_offset/v_offset` ±0.03 m, 0.12 s | 합(플레이어 유닛 관여 시만), 1.5 s 쿨다운 |
| 화면 흔들림 | 기존 `BattleBoard.shake()` 대응: offset ±0.05 m | |

수용 테스트(§5): 32개 칸 중심 + 9개 벤치 중심을 투영했을 때 전부 안전 영역 `x∈[40,1240], y∈[70,590]` 안, 그리고 투영→피킹 왕복이 같은 칸을 돌려줄 것. 값은 이 테스트를 통과하는 범위에서 조정한다.

### 2.5 스프라이트 규칙

| 항목 | 설정 | 이유 |
|---|---|---|
| 노드 | `AnimatedSprite3D`(스킨) / `Sprite3D`(플레이트) | SpriteLibrary의 `SpriteFrames`를 그대로 사용 |
| billboard | **`BaseMaterial3D.BILLBOARD_ENABLED`** (FIXED_Y 아님) | 카메라가 고정(요 회전 없음)이라 모든 판이 평행 → 깊이가 유닛 원점 하나로 결정. FIXED_Y는 45°에서 세로 0.71배로 찌그러짐 |
| centered | false | 발 기준 오프셋 사용 |
| offset | `ofs3 = Vector2(o.x, -(o.y + frame_h))`, `o = SpriteLibrary.get_offset(id, anim, star)` | Sprite3D는 y-up. **FR-C 테스트로 AABB 바닥 ≈ 0 검증 필수** |
| pixel_size | `UNIT_HEIGHT_M × SpriteLibrary.get_scale_for_height(id, 1.0, star)` (`UNIT_HEIGHT_M = 1.3`) | `get_scale_for_height(id, 1.0)` = 1/idle_ref_px → idle 키가 1.3 m. 보스는 ×1.35 |
| texture_filter | `TEXTURE_FILTER_LINEAR_WITH_MIPMAPS` | 원본은 최대 512px 고해상도 → 축소 표시. 도트 아트 아님 |
| 밉맵 | `SpriteLibrary._load_texture`에서 `img.generate_mipmaps()` 후 텍스처 생성 | 없으면 축소 시 반짝임(FR-C가 이 한 줄 소유) |
| alpha_cut | `ALPHA_CUT_DISABLED`(투명 블렌드) | 부드러운 가장자리, 이펙트 반투명 |
| no_depth_test | **true** | 큰 스킬 캔버스의 발 아래 이펙트가 보드 평면에 잘리지 않음 |
| 정렬 | `sorting_use_aabb_center = false`(원점=발 기준 거리), 시전/합 중 `sorting_offset = +0.5` | 2D의 `z_index = row*10 + CASTER_Z`와 동치 |
| shaded | false(unshaded), `double_sided = true` | 라이트 없음, scale.x=−1 반전 시 뒷면 컬링 방지 |
| render_priority | 유닛 0, VFX 1, 블롭 그림자 −1 | |
| 블롭 그림자 | `QuadMesh 0.9×0.45`를 바닥에 눕힘, `GradientTexture2D`(방사형, 검정 α0.45→0), unshaded/transparent | Compatibility 렌더러는 Decal 미지원 |
| 반전(facing) | `Facing.scale.x = +1`(오른쪽) / −1(왼쪽). 원본은 오른쪽을 봄(`SKIN_NATIVE_FACES_RIGHT`) | flip_h 대신 발 원점 기준 거울상이 확실 |

**facing 규칙(위/아래 이동 포함):**
1. 타깃이 있으면 `sign(target.x − self.x)`(월드 x). 차이가 0.15 m 미만이면 이전 방향 유지.
2. 이동 중 타깃 없음: 이동 벡터의 x 부호, x 성분이 0(순수 row 이동)이면 **이전 방향 유지**(옆으로 비켜 서는 연출).
3. 시전·합·경직 중에는 방향 고정(시작 시점 값).
4. 초기값: 아군 +1, 적 −1.

**스킬 오버레이:** 스킬 gif는 이펙트가 캔버스에 포함되어 있으므로 별도 레이어 없이 Body가 그대로 재생. 시전자는 `sorting_offset +0.5`로 이웃 위에 그려진다. 합 스파크·코인 아이콘처럼 추가 VFX는 `Vfx3D`(가산 블렌드, render_priority 1) 또는 2D 오버레이(코인·숫자: 선명도 우선 → **2D**).

**HP바/팝업:** `Label3D` 대신 **2D 오버레이**. 매 프레임 `camera.unproject_position(unit_world + Vector3(0, 1.45, 0))`에 위젯 배치(LimbusWidgets 재사용, 한글 폰트 선명). `camera.is_position_behind()` 체크. 위젯은 풀링.

### 2.6 피킹 (드래그 앤 드롭)

```gdscript
# scripts/arena/board_layout.gd 의 static 함수 + BoardView3D
static func screen_to_ground(cam: Camera3D, screen: Vector2) -> Variant:   # Vector3 또는 null
	var o := cam.project_ray_origin(screen)
	var n := cam.project_ray_normal(screen)
	return Plane(Vector3.UP, 0.0).intersects_ray(o, n)
```
- 지면 점 → `BoardLayout.world_to_cell()` / `bench_index_at()`. 물리 바디·콜리전 불필요.
- 유닛을 "집을 때"는 발 칸 판정 + 몸통 판정 보조: 화면상 유닛 사각형(발 투영점 기준 폭 70px × 키 130px) 안이면 그 유닛(뒷줄 유닛 머리를 클릭해도 집히게). 여러 개면 카메라에 가까운 것.
- 드래그 중 유닛 뷰는 커서 지면 점을 따라가고(y=+0.15 m 띄움), 놓을 때 `GameState.move_unit(zone, idx, zone2, idx2)` 호출 — 기존 로직 무변경.

### 2.7 로직/뷰 분리: BoardView 인터페이스

```gdscript
# scripts/arena/board_view.gd  (인터페이스 베이스, 구현은 BoardView3D. 2D 레거시는 BattleBoard 자체)
class_name BoardView extends Node
signal slot_pressed(slot: Dictionary, button: int)        # slot = {"zone":"board"|"bench"|"enemy"|"", "index":int, "cell":Vector2i}
signal slot_released(slot: Dictionary)
func bind_sim(sim: BattleBoard) -> void                   # 전투 시작 시. sim은 숨겨진 Node2D
func unbind_sim() -> void
func show_prep(board: Array, bench: Array, enemy_setup: Array) -> void   # 준비 단계 정적 표시
func screen_to_slot(screen: Vector2) -> Dictionary
func slot_to_screen(zone: String, index: int) -> Vector2
func highlight(slots: Array, color: Color) -> void
func popup_world(world: Vector3, text: String, color: Color) -> void
func punch(strength: float) -> void
```

```gdscript
# scripts/arena/board_layout.gd  (순수 static, 헤드리스 테스트 대상)
class_name BoardLayout extends RefCounted
const COLS := 8; const ROWS := 4; const CELL_M := 1.0
const BENCH_SIZE := 9; const BENCH_Z := 3.0; const BENCH_SPACING := 0.95
static func cell_to_world(c: Vector2i) -> Vector3          # (c.x - 3.5, 0, c.y - 1.5)
static func world_to_cell(p: Vector3) -> Vector2i          # 범위 밖이면 (-1,-1)
static func bench_to_world(i: int) -> Vector3
static func bench_index_at(p: Vector3) -> int              # 없으면 -1
static func board_index_to_cell(idx: int) -> Vector2i      # GameState.board 인덱스 row*4+col → (col,row)
static func cell_to_board_index(c: Vector2i) -> int        # 아군 진영 밖이면 -1
static func mirror_cell(c: Vector2i) -> Vector2i           # (7 - x, y)
static func sim_px_to_world(px: Vector2) -> Vector3        # BoardGrid 픽셀 → 월드: (px.x/CELL_W - 4, 0, px.y/CELL_H - 2)
```

**그림자 시뮬레이션(Phase 1):** `BattleBoard`를 `SimHost` 밑에 `visible=false`로 붙여 기존대로 `start()`. `UnitView3D`는 매 프레임 대응 `Unit`의 `position`(BoardGrid 픽셀) → `sim_px_to_world`, `sprite.animation/frame/speed_scale`(2D 스킨이 있으면 그대로 복제), `alive`, `state`, `target`을 읽는다. HP 변화량은 뷰가 직접 감지해 데미지 숫자를 띄운다. `BattleBoard`의 CanvasLayer(타이머·배속·배너)는 그대로 보인다(CanvasLayer는 부모 Node2D 가시성을 상속하지 않음 — 쓸모 있음). **전투 코드 0줄 수정**으로 슬라이스 가능.

**Phase 2(FR-E 이후):** `Unit`이 `EventBus.unit_visual(unit, kind: StringName, data: Dictionary)`(kind ∈ `&"anim"`, `&"coin"`, `&"popup"`, `&"hit"`, `&"died"`)를 방출 → 2D/3D 뷰가 동일하게 소비. `BattleBoard.popup()`은 바인딩된 뷰가 있으면 위임. 이후 `Unit extends Node2D`는 `board_pos: Vector2`(칸 단위)를 추가해 픽셀 의존을 제거할 수 있으나 필수는 아님.

---

## 3. 보드 형상

### 3.1 비교

| 기준 | 정사각 8×4 (진영 4×4) | TFT식 헥스 진영 7×4(오프셋 행) |
|---|---|---|
| 기존 코드 | `BoardGrid`(체비셰프, BFS `plan_approach`, 예약, 유령화), `GameState.board`(16), `EnemyBuilder`, prep, 인접 시너지 전부 그대로 | BoardGrid 재작성, 인덱스 체계·저장 형식·적 배치·테스트 전부 변경 |
| 길찾기 | 현행 BFS(8방향). `AStarGrid2D`도 사각 격자만 지원 | `AStarGrid2D` 불가 → `AStar2D` 그래프 수작업 |
| 근접 접근 | 대각 포함 8칸 접근, 4줄이라 길막은 유령화로 해결됨 | 6칸 접근, 균일 거리 |
| 인접 시너지(리우: 인접 ATK) | 8이웃 = 직관적 | 6이웃 |
| 사거리 의미 | 체비셰프 r(정사각 범위) | 헥스 거리(원형에 가까움) |
| 사이드뷰 아트 | 좌우 대치에 열(column)이 곧 전선 → 깔끔 | 오프셋 행이 좌우 대치에서 지그재그 전선 |
| 9명 배치 여유 | 16칸에 최대 9(56%) | 28칸에 최대 9(32%) |
| 깊이 가림 | 4줄 | 4줄(동일), 가로 7은 화면 폭 부족 |

**결정: 정사각 8×4 유지.** 헥스의 이점(균일 거리)은 오토배틀 체감에서 작고 비용은 전 시스템에 퍼진다. 공간 부족은 Q2(4×5 확장 옵션)로 남긴다 — `BoardLayout.ROWS`, `BoardGrid.ROWS`, `GameState.board` 길이만 바꾸면 되도록 상수화 유지.

### 3.2 최종 치수

| 항목 | 값 |
|---|---|
| 논리 격자 | `BoardGrid` 8×4, x 0..3 아군 / 4..7 적, y 0(먼 줄)..3(가까운 줄) |
| 월드 칸 | 1.0 m × 1.0 m, 보드 중심 = 원점, 칸 (x,y) 중심 = (x−3.5, 0, y−1.5) |
| 벤치 | 9칸, z = +3.0, x = (i−4)×0.95, 보드보다 한 칸 앞(화면 하단) |
| 판매 영역 | 2D 오버레이(상점 위 붉은 띠) — 기존 prep 규칙 그대로 |
| 적 미러 | VS/유령 보드: 상대가 저장한 자기 진영 (col,row) → 전장 (7−col, row). 크립/보스는 `CreepBuilder`가 직접 x 4..7에 배치 |
| 적 벤치 | 표시 안 함(VS 중 상대 벤치 미공개) |

---

## 4. 합(Clash) 권고

### 4.1 옵션 평가

| 옵션 | 장점 | 단점 | 판정 |
|---|---|---|---|
| (A) 현행: 스킬 시전 순간 근접 자동 합, 0.6 s, 전역 슬로모(`Engine.time_scale=0.4`), 전장 정지 | 이미 구현 | 전역 정지/슬로모가 다른 전투를 멈춰 북적이는 보드에서 끊김, 카메라 연출이 3D 원근과 충돌, 한 번에 하나만 | 기각 |
| (B) 제자리 경량 합(카메라 탈취 없음) | TFT 템포 유지, 동시 다발 가능 | 원작 손맛(코인 결투)이 약할 수 있음 | **채택(연출 층)** |
| (C) 원작식 속도 주사위 슬롯 사전 배정 | 원작 충실 | 실시간 오토배틀과 근본적으로 충돌, 준비 UI 부담 큼 | 기각 |
| (D) 마나 임계 "합 창" | 텔레그래프 가능(마나 링 금색), 반응형 상호작용 | 조건 설계 필요 | **채택(규칙 층)** |

**결정: "합 창(D) 규칙 + 제자리 경량 연출(B) + 원작식 코인 하나씩 깎기 결투".**

### 4.2 발동 조건 (`ClashRules.can_clash(a_caster, b_target, ctx) -> bool`)

| # | 조건 | 값 |
|---|---|---|
| 1 | A가 마나 100%로 **단일 대상** 스킬 시전 요청(`skill_cast_requested`) | - |
| 2 | B는 A의 적, 생존, 상태 ∈ {idle, move, attack} (skill/stagger/clash/dead 불가) | - |
| 3 | **B가 합 창 안**: `B.mana ≥ 0.75 × max_mana` | `WINDOW_RATIO = 0.75` |
| 4 | 교전 관계: `B.target == A` **또는** `chebyshev(A,B) ≤ B.attack_range` | 원거리 B도 사거리면 응수 |
| 5 | 광역 제외: A나 B의 이번 스킬이 광역(`aoe_radius > 0`)이면 불성립 | 필드 추가 전엔 `boss_*` 유닛 = 광역 취급 |
| 6 | 쿨다운: A·B 각자 마지막 합 종료 후 `4.0 s`(전투 시간), 같은 쌍은 `8.0 s` | `UNIT_CD`, `PAIR_CD` |
| 7 | 동시 합 수 < `MAX_ACTIVE = 2`, A·B 모두 다른 합에 묶이지 않음 | |
| 8 | 남은 전투 시간 ≥ 2.0 s | 종료 직전 합 방지 |

**짝짓기(북적이는 보드):** 같은 틱에 여러 요청이 오면 `unit.spawn_index` 오름차순으로 처리, 먼저 짝지어진 유닛은 이후 요청에서 제외(결정적). B를 노리는 시전자가 둘이면 먼저 처리된 쪽만 합, 나머지는 일반 시전(B에게 그대로 적중).

### 4.3 결투 규칙 (원작식, 순수 함수)

```gdscript
# scripts/combat/clash_resolver.gd  (순수, 헤드리스)
class_name ClashResolver extends RefCounted
## a/b = {"base":int, "coin_power":int, "coins":int, "sp":int}
## 반환 ClashResult(Dictionary):
## {"exchanges":[{"a_heads":[bool..], "b_heads":[..], "a_power":int, "b_power":int, "lost":"a"|"b"|"tie"}],
##  "winner":"a"|"b", "a_coins_left":int, "b_coins_left":int}
static func resolve(a: Dictionary, b: Dictionary, rng: RandomNumberGenerator, max_exchanges := 6) -> Dictionary
```
- 매 교환: 양측이 **남은 코인 전부**를 토스. 앞면 확률 `clamp(50 + SP, 5, 95)%`(SP는 합 시작 시점 값). 위력 = `(base + 앞면수 × coin_power) × mult`.
  `mult`는 합 시작 시 `unit.compute_power(skill, tgt, false, consume=false)`(KEYWORD_DESIGN §2.7/P4)로 1회 계산해 입력 Dictionary에 `"mult": float`로 넣는다. 충전 등 실제 소모는 **승자만** 결과 적용 시 `consume=true`로 수행 → `pending_skill.power`.
- 위력이 낮은 쪽이 **코인 1개 상실**. 동점이면 상실 없음(다시 교환).
- 한쪽 코인이 0이 되면 종료. `max_exchanges` 도달 시 남은 코인 많은 쪽, 그래도 같으면 시전자 A 승.
- 승자는 **남은 코인으로** 스킬을 적중(`pending_skill.coins_left`). 결과는 시작 순간 전부 계산 → 연출은 재생일 뿐(결정적, 리플레이·헤드리스 즉시 해소 `instant=true` 가능).

### 4.4 타임라인 (전투 시간 ms, `speed_scale` 적용, `Engine.time_scale` 미사용)

```
 t(ms)   A(시전자)                         B(응수자)                       공용
 ─────────────────────────────────────────────────────────────────────────────────────────
    0    합 성립. 둘 다 잠금(타깃 고정)   잠금                            머리 위 금색 「合」 마커, 마나 링 번쩍
  0-180  접근: 근접이면 중점으로 0.3칸    접근(원거리는 제자리, 방향만)   (플레이어 관여 시) 카메라 펀치 0.03 m
180-300  접촉 포즈: guard                 guard                           중점 스파크 VFX + 히트스톱 60 ms(두 유닛만)
300-...  교환 k=1..n (각 160 ms)
           +0   코인 토스: 남은 코인 수만큼 ●/○ 아이콘이 머리 위에서 뒤집힘(80 ms)
           +80  위력 숫자 표시 "12 vs 9", 진 쪽 코인 아이콘 1개 깨짐 + 진 쪽 hurt 1프레임(40 ms)
           +160 다음 교환
 결과    승자: skill_N 재생(남은 코인)    패자: hurt 포즈 + 넉백 0.2 s    "합 승리!" 금색 / "합 패배" 붉은 팝업
         SP +15                          마나 = 35%, 스킬 취소
 상한    전체 합 연출 ≤ 300 + 6×160 + 200 = 1460 ms (와치독 2.0 s)
```
일반 길이: 코인 2~3개 → 교환 3~4회 → 약 0.95~1.1 s. 전장의 다른 유닛은 **계속 싸운다**.

### 4.5 승패 효과 · 수치

| 항목 | 값 | 비고 |
|---|---|---|
| 승자 SP | +15 | v1 유지 |
| 승자 스킬 | 남은 코인으로 발동, 위력 배율 1.0 | 코인 손실이 곧 피해 감소 = 원작식 |
| 패자 | 스킬 취소, `mana = 0.35 × max`, 1칸 넉백(빈칸일 때), 경직 게이지 +15% | v1 유지 + 경직 |
| 패자 SP | −5 | 신규(원작 감각) |
| `clash_loss_half_power`(검의 무덤) | 패자(아군)도 **원래 코인 수**로 50% 위력 발동(승자 적중 후) | v1 계약 유지 |
| `clash_win_team_mana/sp` | 아군 승리 시 팀 전체 적용 | v1 유지 |
| 응수자 승리 보너스 | B가 이기면 B의 다음 스킬 마나 비용 −10%(마나 +10) | 합 창 진입 동기 부여 |
| 목표 빈도 | 전투당 2~5회(자동 플레이 봇으로 측정) | 범위 밖이면 `WINDOW_RATIO` 0.7~0.8에서 조정 |

### 4.6 시너지 · 반격 훅 (뷰 비의존)

`EventBus.clash_resolved(result: Dictionary)` 신규 시그널(키: `winner`, `loser`, `exchanges`, `coins_left`, `margin`). 시너지는 `SynergyEffects`(또는 KEYWORD_DESIGN의 훅 레지스트리)에서 구독.

효과 수치의 **단일 출처는 KEYWORD_DESIGN §4**(테마 표)다. 이 표는 합 연출 쪽에서 필요한 트리거·스프라이트만 정의한다.

| 훅 | 조건 | 효과(출처) | 스프라이트(폴백) |
|---|---|---|---|
| 검계 `골단`(GEOMGYE 2) | 검계 유닛이 합 패배(또는 HP 35% 첫 진입) | 즉시 평타 1회, 전부 앞면·확정 치명, 6초 쿨(KEYWORD §4). 합 연출에서는 **넉백 생략**, 패배 결과 직후 재생 | `counter` → `skill_1` → `evade` |
| 검계(GEOMGYE 3) | 골단 발동 | 호흡 p4·c4(KEYWORD §4) | - |
| 츠바이 보호막·도발(ZWEI 2/3) | 개막/저체력(KEYWORD §4) | 보호막 수치는 KEYWORD. 합 연출 추가분: 츠바이가 합 패배 시 보호막이 남아 있으면 넉백 무효 + `guard` 포즈 0.4 s | `guard` → `idle` |
| 충전 | 합 승리 | 승자만 충전 소모(KEYWORD §2.7) | - |
| (제안·기본 OFF) 호흡 | 합 승리 | 남은 코인 첫 타 확정 치명 — KEYWORD 측 합의 후 활성 | - |

### 4.7 스프라이트 상태 폴백 (합 전용)

| 연출 단계 | 1순위 | 2순위 | 3순위(없음) |
|---|---|---|---|
| 접근 | `move` | `idle` | 플레이트 위치 보간 |
| 접촉/교환 | `guard` | `skill3_pose` | `idle` + 상대 쪽 0.1 m 기울임(rotation_z 6°) |
| 교환 패배 순간 | `hurt` | `guard` | 흰색 플래시 |
| 반격 | `counter` | `skill_1` | `evade` → 절차적 돌진 |
| 패배 결과 | `hurt` | `idle` | 넉백 보간만 |
`SpriteLibrary.resolve_state()`와 `has_real_state()`로 판단, 플레이트(스킨 없음)는 3순위 규칙.

### 4.8 소프트락 · 카메라 혼잡 방지

- 와치독: 합 시작 후 2.0 s(전투 시간) 지나면 강제 해소(미리 계산된 결과 즉시 적용).
- 합 중 사망(도트 등): 남은 쪽 자동 승리, 승자는 스킬 대신 idle 복귀(타깃 없음).
- 합 중 경직 임계 돌파: 즉시 패배 처리.
- 전투 종료/일시정지: 전투 종료 시 `cancel()`(둘 다 idle), 일시정지 시 타임라인도 정지(`speed_scale=0`).
- 합 중 유닛도 **다른 적의 공격을 받는다**(무적 아님) — 잠금이지 정지가 아님.
- 카메라: 전역 줌·회전 없음. 펀치는 플레이어 유닛 관여 시만, 1.5 s 쿨다운. 선택 옵션 "합 강조"(기본 OFF): 활성 합이 1개뿐이고 최종 교환일 때만 `speed_scale × 0.5`로 150 ms.

### 4.9 텔레그래프 UI

| 상태 | 표시 |
|---|---|
| 마나 < 75% | 기존 마나 바(MANA 보라) |
| 75% ≤ 마나 < 100% (합 창) | 마나 바 테두리 금색 + 발밑 링(블롭 그림자 위 금색 원, 0.8 s 맥동) |
| 합 성립 | 두 유닛 사이 금색 사선 + 「合」 아이콘, 코인 슬롯 아이콘(남은 코인 수) |
| 교환 | ●(금) / ○(회) 뒤집기, 위력 숫자, 깨진 코인 |
| 결과 | "합 승리!"(금) / "합 패배"(붉은), 승자 SP +15 팝업 |

### 4.10 결정성 · 테스트 요구

- `BattleBoard`에 `rng: RandomNumberGenerator`(seed = `run_seed ^ round_index`), **모든 코인/판정 무작위는 이 rng 경유**(현재는 전역 `randf()`). — FR-E, 키워드 작업과 공동 규칙(§5.6).
- `ClashManager.instant_mode`(헤드리스·자동 플레이 봇): 연출 없이 성립 즉시 결과 적용.
- 동일 seed·동일 배치 → 동일 승패/합 횟수(테스트로 고정).

---

## 5. 마이그레이션 계획

### 5.1 유지 / 변경 매핑

| 영역 | 현재 파일 | 처리 |
|---|---|---|
| 경제·합성·기프트·시너지 계산 | `autoload/game_state.gd` | **유지** + 필드 추가(`run_seed`, `stage`, `round_index`, `rivals`, `route`), `end_round_income(base_override := -1)` |
| 상점 | `scripts/economy/shop_logic.gd` | 유지 |
| 데이터 테이블 | `resources/data/*`, `DataRegistry` | 유지(다른 에이전트 편집 중). 크립 편성은 새 파일 `creep_table.gd`로 분리해 충돌 회피 |
| 스프라이트 | `scripts/art/sprite_library.gd` | 유지 + `generate_mipmaps()` 1줄 |
| FSM | `scripts/fsm/*.gd` | 유지. FR-E에서 `clash_state.gd`, `skill_state.gd`(coins_left) 수정 |
| 전투 로직 | `battle_board.gd`, `unit_view.gd`, `board_grid.gd` | Phase 1 무수정(그림자 시뮬레이션). Phase 2에서 rng/visual 이벤트 |
| 합 | `clash_manager.gd` | FR-E 재작성 + `clash_resolver.gd`, `clash_rules.gd` 신규 |
| 맵 흐름 | `scenes/map/mirror_map.gd`, `map_generator.gd` | 퇴역(유지·미사용). 루트 스트립은 새 `route_generator.gd` |
| 사건/정비소 | `event_modal.gd`, `rest_modal.gd`, `event_resolver.gd` | 그대로 재사용 |
| 메인 흐름 | `scenes/main/main.gd` | RoundDirector 기반으로 교체 |
| 준비 화면 | `scenes/battle/prep_screen.gd` | 레거시 유지, 신규 `arena_prep_controller.gd`가 3D 보드 위에서 대체. `ShopPanel`/`SynergyHUD`/`GiftPanel` 재사용 |
| 적 구성 | `scripts/economy/enemy_builder.gd` | 유지(크립 폴백), 신규 `creep_builder.gd`/`vs_builder.gd` |

### 5.2 작업 패키지 (Haiku 병렬 구현용, 파일 소유권 겹침 없음)

| WP | 이름 | 소유 파일(신규 ★ / 수정 ✎) | 선행 | 착수 |
|---|---|---|---|---|
| **FR-A** | 라운드 코어(로직) | ★`scripts/round/round_types.gd`, ★`round_info.gd`, ★`round_schedule.gd`, ★`round_rules.gd`, ★`round_director.gd`, ★`route_generator.gd`, ★`scripts/dev/test_round_core.gd/.tscn` | 없음(FR-B 인터페이스는 이 문서 시그니처로 목업) | 즉시 |
| **FR-B** | 라이벌·조우 빌더 | ★`scripts/round/rival_state.gd`, ★`rival_roster.gd`, ★`rival_ai.gd`, ★`scripts/economy/creep_builder.gd`, ★`creep_table.gd`, ★`vs_builder.gd`, ★`scripts/dev/test_rivals.gd/.tscn` | 없음 | 즉시 |
| **FR-C** | 3D 아레나 뷰 + 수직 슬라이스 | ★`scripts/arena/board_layout.gd`, ★`board_view.gd`, ★`scenes/arena/arena_3d.gd`, ★`arena_camera.gd`, ★`board_view_3d.gd`, ★`unit_view_3d.gd`, ★`hud_overlay.gd`, ✎`scripts/art/sprite_library.gd`(밉맵 1줄), ★`scripts/dev/arena_slice.gd/.tscn`, ★`scripts/dev/test_arena_view.gd/.tscn` | 없음 | 즉시 |
| **FR-D** | 아레나 준비·선택 UI | ★`scenes/arena/arena_prep_controller.gd`(3D 드래그·판매·상점/시너지/기프트 패널 배치·타이머), ★`scenes/ui/round_track_hud.gd`, ★`scenes/ui/draft_modal.gd`(OPENING/CAROUSEL), ★`scenes/ui/route_modal.gd`(FLEX + 거울 굴절), ★`scripts/dev/test_arena_prep.gd/.tscn` | FR-C의 `BoardView`/`BoardLayout`(시그니처는 이 문서로 선고정) | C와 동시(목업 뷰) |
| **FR-E** | 합 v2 + 전투 훅 | ★`scripts/combat/clash_resolver.gd`, ★`clash_rules.gd`, ✎`clash_manager.gd`, ✎`scripts/fsm/clash_state.gd`, ✎`skill_state.gd`, ✎`scenes/battle/unit_view.gd`(쿨다운 필드·visual 이벤트·coins_left), ✎`battle_board.gd`(rng·뷰 위임), ★`scripts/dev/test_clash.gd/.tscn` | **키워드 WP-B·WP-C 병합**(전투 파일 반납), FR-C 슬라이스 확인 | 2차 |
| **FR-F** | 통합 | ✎`scenes/main/main.gd`, ✎`autoload/game_state.gd`, ✎`autoload/event_bus.gd`, ✎`scripts/dev/smoke_test.gd`, ✎`scripts/dev/autoplay_bot.gd`, ✎`scripts/dev/screenshot_run.gd`, ✎`README.md` | FR-A·B·C·D 최소 기능, 키워드 WP-E(`game_state` 수입)·WP-F(테스트·README) 병합 | 3차 |

**공유 파일 규칙:** `event_bus.gd`(키워드 WP-A 소유)와 `game_state.gd`(키워드 WP-E 소유)는 키워드 작업과 겹치므로 **FR-A~E는 건드리지 않는다.** FR-A~D는 `RoundDirector`/`BoardView` 자체 시그널과 `RoundDirector.save_to_dict()`(루트·라이벌 상태 보관)만 쓰고, FR-F가 키워드 병합 후 아래 블록을 `event_bus.gd` 끝에 append-only로 추가하고 `game_state.gd`에 필드(`run_seed`, `stage`, `round_index`, `rivals`, `route`)와 `end_round_income(base_override := -1)`를 기본값 호환으로 추가한다(RoundDirector 시그널을 EventBus로 중계).

```gdscript
# --- Format v2 (FORMAT_REDESIGN.md) ---
signal round_started(label: String, round_type: int)
signal round_phase_changed(label: String, phase: int)
signal round_finished(summary: Dictionary)
signal prep_timer_tick(seconds_left: float)
signal rival_hp_changed(rival_id: String, hp: int)
signal clash_resolved(result: Dictionary)
signal unit_visual(unit, kind: StringName, data: Dictionary)
```
(`request_scene`의 name 허용 값에 `"arena"`, `"draft"`, `"route"` 추가.)

### 5.3 의존 순서

```
Day 1  ├─ FR-A 라운드 코어 ─────────────┐
       ├─ FR-B 라이벌/크립/VS 빌더 ─────┤
       ├─ FR-C 3D 뷰 ──> [M1 수직 슬라이스] ─┐
       └─ FR-D 준비 UI(목업 뷰로 시작) ──────┤
Day 3                                         ├─> FR-F 통합(Main=RoundDirector) ─> [M2 25라운드 런 완주]
Day 3+ (키워드 에이전트 전투 파일 반납 후) FR-E 합 v2 ──────────────────────────> [M3 합 v2 + 결정성]
```

### 5.4 마일스톤 M1: 수직 슬라이스 (사용자 시연용)

- 내용: 기울어진 카메라 전투 1회 이상, **스킨 있는 유닛 2종**(`liu_gregor`, `gregor_priest` — `skins.json`에 존재), 피킹 + 벤치→보드 드래그 앤 드롭, **크립 라운드 1회**(사냥개 ×2) + **VS 라운드 1회**(RivalRoster 유령 보드, 미러 배치).
- 드라이버: `scripts/dev/arena_slice.gd`(FR-C). `GameState.new_run()` → 두 유닛 벤치 지급 → `BoardView3D.slot_to_screen()` 좌표로 `Input.parse_input_event(InputEventMouseButton/Motion)` 주입해 드래그 → 준비 스크린샷 → 크립 전투(3배속) 중간·종료 스크린샷 → VS 전투 중간 스크린샷(합 발생 시 그 프레임) → 종료 코드 0.
- FR-B가 미완이면 슬라이스 내부 상수 편성으로 대체(파일 소유권 침범 금지).
- 실행:
```bash
GODOT=/tmp/claude-0/-home-user-limchess/306b71a2-fb99-5c59-b8b9-28e77c08fd0b/scratchpad/godot/bin/Godot_v4.3-stable_linux.x86_64
$GODOT --headless --path . --import
xvfb-run -a -s "-screen 0 1280x720x24" $GODOT --rendering-driver opengl3 --path . \
  res://scripts/dev/arena_slice.tscn -- --out=/tmp/claude-0/-home-user-limchess/306b71a2-fb99-5c59-b8b9-28e77c08fd0b/scratchpad/shots
```
- 산출 PNG: `slice_01_prep.png`, `slice_02_drag.png`, `slice_03_creep_mid.png`, `slice_04_creep_end.png`, `slice_05_vs_mid.png`, `slice_06_vs_end.png`.
- 판정(사람 확인): 유닛이 발로 보드에 서 있음(떠 있거나 묻히지 않음), 적이 왼쪽을 봄, 뒷줄이 앞줄 뒤에 그려짐, HP바가 머리 위, 스킬 이펙트가 보드에 잘리지 않음.

### 5.5 패키지별 헤드리스 수용 테스트

| WP | 테스트(모두 `.tscn`으로 실행, 실패 시 종료 코드 1) |
|---|---|
| A | ① `RoundSchedule.build_run()` 25개, 라벨 1-1..3-8 순서, VS 11개 ② `loss_damage` 표 값 일치(VS 2층 생존 [2★,1★,4코1★] → 5+2+1+2=10) ③ VS만 `affects_streak` ④ `RoundInfo.base_income` 일치(1-2=2, 1-4=3, 이후 5) + `passive_xp` 2(1-1은 0) — GameState 연동은 FR-F ⑤ 고정 seed로 FLEX 루트 동일 생성, 레인 \|Δ\|≤1 규칙·거울 굴절 치환/점프 ⑥ 3-8 패배 시 같은 라운드 재진입, HP≤0 → `run_ended(false, rank)` ⑦ `save_to_dict/load_from_dict` 왕복 동일 |
| B | ① 라이벌 7명 생성·고정 seed 결정성(두 번 생성 결과 동일) ② `pick_opponent` 직전 2명 제외 ③ `simulate_others` 후 HP 감소·탈락·순위 일관(순위 중복 없음) ④ `VsBuilder.build` 셀이 전부 x 4..7, 미러 `(7-col,row)` ⑤ `CreepBuilder.build("creep_1_2")` = 사냥개 2, 보스 편성에 보스 1 포함 ⑥ 라운드 진행에 따라 라이벌 평균 PI 단조 증가(±15% 허용) ⑦ 라이벌 전원 탈락 시 Mirror Echo 반환 |
| C | ① `BoardLayout` 왕복: 32칸 `world_to_cell(cell_to_world(c)) == c`, 벤치 9칸 ② SubViewport 1280×720 + `ArenaCamera`: 모든 칸/벤치 중심 투영이 안전 영역 안 ③ 투영 → `screen_to_ground` → 칸 왕복 일치 ④ `UnitView3D`(스킨 있을 때) idle AABB 바닥 \|y\| < 0.02, 키 1.3±0.05 m ⑤ facing 규칙(타깃 왼쪽 → scale.x −1, 순수 row 이동 시 유지) ⑥ 그림자 시뮬레이션: 숨긴 BattleBoard 3배속 전투가 `battle_finished`까지, 매 프레임 유닛 뷰 위치 = `sim_px_to_world(unit.position)` ⑦ 스킨 없는 유닛은 플레이트로 표시(오류 없음) |
| D | ① 화면 좌표 드래그 이벤트로 벤치→보드 이동 시 `GameState.board` 갱신 ② 배치 상한 초과 드롭 거부 ③ 판매 영역 드롭 = `sell_unit` 환급 ④ 타이머 0 → `ready_up` 호출(타이머 OFF면 호출 안 됨) ⑤ `draft_modal` 선택 → 벤치 추가 + 기프트 보관함 ⑥ `route_modal` 레인 선택/치환/점프가 `GameState.route`와 조각 수에 반영 |
| E | ① `ClashResolver` 고정 seed 결과 고정, 코인 0 종료·동점 무손실·max_exchanges 규칙 ② `can_clash` 8조건 각각 단위 테스트(광역 제외, 쿨다운, MAX_ACTIVE) ③ 동시 3요청 → 최대 2개 성립, 짝 중복 없음 ④ 와치독·합 중 사망·전투 종료 cancel 후 모든 유닛 상태 ∈ {idle, skill, move, attack, dead} ⑤ 동일 seed 4v4 전투 2회 → 승패·합 횟수 동일 ⑥ 기존 스모크(겹침 불변식 포함) 회귀 0 ⑦ 자동 플레이 봇 30런 평균 합 횟수 2~5/전투 |
| F | ① 기존 smoke_test 전부 통과(맵 관련 항목은 라운드 흐름 항목으로 대체) ② 자동 플레이 봇: 25라운드 런 완주 30회, 오류 0, 평균 런 시간(시뮬레이션 배속 환산) 30~40분 범위 ③ screenshot_run에 아레나 준비/전투/드래프트/루트 화면 추가 |

### 5.6 키워드/시너지 작업과의 호환 (`docs/KEYWORD_DESIGN.md`)

KEYWORD_DESIGN v1(§10)의 파일 소유: WP-A `status_component.gd`·`keyword_rules.gd`·`team_synergy.gd`·EventBus 시그널, WP-B `unit_view.gd`·`scripts/fsm/*`·`clash_manager.gd`, WP-C `synergy_effects.gd`·`battle_board.gd`·`board_grid.gd`, WP-D 데이터(`SkillData` 필드), WP-F `smoke_test.gd`·`autoplay_bot.gd`·`README.md`.

| 충돌 지점 | 이 설계의 요구 | 호환 규칙 |
|---|---|---|
| 전투 파일(WP-B/C 소유) | FR-E 수정 | **키워드 WP-B·C 병합 후** FR-E 착수. 그 전까지 Phase 1(그림자 시뮬레이션)로 전투 파일 0수정. FR-E는 키워드의 `compute_power`·`take_damage(info)`·`on_unit_died(snap)`·`queue_effect` 서명을 그대로 사용 |
| 합 중 전장 정지 | v2는 **정지·전역 슬로모 폐지**(다른 유닛 계속 전투) | KEYWORD §2.1 "합 중에는 전장 정지로 틱도 정지" 문구는 v2에서 "합 중에도 상태 틱 진행"으로 바뀜 → 화상 틱·출혈은 합 중에도 정상. 합 중 사망 처리 규칙은 §4.8 |
| 합 위력 계산 | `ClashResolver`에 `mult` 입력 | KEYWORD P4 수정(`compute_power(consume=false)` 곱, 승자만 소모)을 그대로 계승 |
| 검계·츠바이 | 합 연출 훅 | 수치는 KEYWORD §4 단일 출처, 이 문서는 트리거·포즈만(§4.6) |
| 무작위 | `BattleBoard.rng` 단일 경유 | 키워드 신규 확률(파열 35% 미차감, 치명 등)·결투 하네스(KEYWORD §9.1)도 `unit.board.rng` 사용 권장 → 하네스 결정성이 강해짐 |
| EventBus | 이 문서 블록(§5.2) + 키워드 블록(`status_applied` 등) | 둘 다 **append-only 블록**, 이름 겹침 없음 확인됨. `unit_visual`의 kind에 `&"status"`, `&"shield"` 포함 → 키워드 칩·팝업도 3D 뷰가 그림 |
| 인접/범위 의미 | 체비셰프 1 = 인접(8이웃), 보드 8×4 불변 | KEYWORD의 리우 인접·잿불 전이·진동 광역(`units_in_radius`)과 동일 정의 |
| 뷰 의존 | 전투 코어는 픽셀 좌표에 새로 의존하지 않기 | KEYWORD §1.3 칩/팝업은 `Unit._draw`에 그려짐 → Phase 1에서는 3D에서 안 보임(2D 숨김). Phase 2에서 `unit_visual`로 이관(FR-E) |
| `SkillData` 필드 | `aoe_radius:int = 0` 필요 | 키워드 WP-D가 `kw_trigger/burst/surge` 추가할 때 함께 추가 요청(기본 0 → 기존 데이터 무영향) |
| `GameState.end_round_income` | `base_override` 인자 추가(FR-F) | 키워드 WP-E가 `lcb_reroll` 키 추가 → 둘 다 기본값 호환, FR-F는 키워드 WP-E 병합 후 작업. v2의 "무료 리롤은 선택/FLEX 라운드만" 규칙은 `free_rerolls += 1` 부분만 조건화하고 `lcb_reroll`은 유지 |
| `smoke_test.gd`/`autoplay_bot.gd`/`README.md` | FR-F 수정 | 키워드 WP-F 다음 순서(순차) |
| `enums.gd` | 수정하지 않음 | `RoundTypes` 별도 파일 |
| 적 시너지 | 크립·라이벌에도 시너지 적용 | KEYWORD Q3 기본값(적도 받음, 1층 `enemy_kw_tier_cap = 1`)을 `CreepBuilder`/`VsBuilder`가 modifiers로 전달 |

---

## 6. 리스크 · 열린 질문 (권장 기본값 포함)

| # | 질문/리스크 | 권장 기본값 |
|---|---|---|
| Q1 | **보드 축**: TFT처럼 위/아래 대치로 할지, 좌/우 대치(사이드뷰 친화)로 할지 | **좌/우 대치 + TFT 기울기**. 위/아래는 스프라이트가 상대를 보지 않음 |
| Q2 | 진영 4×4(16칸)에 최대 9명은 빽빽함. 4×5로 넓힐지 | **4×4로 슬라이스·M2 진행**, 플레이테스트 후 결정(상수화로 1일 작업) |
| Q3 | 준비 타이머 기본 ON? (싱글플레이) | **ON(30초) + 일시정지 허용 + 설정에서 "느긋한 모드"(타이머 OFF)** |
| Q4 | 라이벌 수 7명 vs 3~5명 | **7명**(8인 로비 감각, 자동 판정이라 비용 낮음), 설정 3~7 |
| R1 | Compatibility 렌더러에서 `no_depth_test`·`sorting_use_aabb_center`·밉맵 동작, Sprite3D 오프셋 부호 | FR-C 테스트 ④와 슬라이스 스크린샷으로 1일 차에 검증. 실패 시 대안: billboard ENABLED + depth test + `render_priority`를 행 번호로 |
| R2 | 전투 파일 동시 편집 충돌(키워드 에이전트) | **Phase 1 그림자 시뮬레이션으로 전투 파일 0수정**, FR-E는 반납 이후에만 착수 |
