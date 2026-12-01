# TFT 반영 설계서 (TFT_APPLICATION v1)

> 상태: **설계 전용(구현 전)**. 근거: 사용자 업로드 TFT 분석 2종(`tft.md` 게임 메커니즘, `tft_ai.md` 공유 풀·전투 AI), 기획서 v1.1, `docs/MVP_CONTRACT.md`, `docs/KEYWORD_DESIGN.md`, `docs/FORMAT_REDESIGN.md`, 코드 HEAD `cb2b94b`.
> 언어 규칙: 설명은 한국어, 식별자는 영어. 작업 패키지 접두어는 **TA-1 ~ TA-6**(키워드 문서의 WP-*, 포맷 문서의 FR-*와 겹치지 않음).
> 원칙: (1) 싱글플레이 + 라이벌 유령(FORMAT §1.6) 구조에 맞춘다. (2) 림버스 정체성(코인·SP·합·키워드·완성형 기프트)은 바꾸지 않는다. (3) 테스트로 고정된 불변식(같은 칸 정지 금지, 키워드 상한, 결정성)을 깨지 않는다.

---

## 0. 요약 (TL;DR)

| 우선 | 무엇을 | 핵심 수치 |
|---|---|---|
| P0 | **공유 풀 + 2단계 상점 추첨** (`UnitPool`) | 챔피언당 수량 1코 22 / 2코 18 / 3코 14 / 4코 10 / 5코 8. `P(A|c) = N_A / Σ N_i`. 라이벌이 풀을 점유(선호 키워드 30%+공통 10%, 진행도 비례) |
| P0 | 판매 환급 −1 규칙(계약서 §3 문구대로), 벤치 가득 찬 상태에서 **합성 완성 구매 허용**, 상점 **잠금**, 자동 배치(옵션) | 2★ = 3c−1, 3★ = 9c−1 (c≥2), 1코는 3/9 |
| P1 | **단테의 권능(증강체)** 3회 선택, 3등급(흐린/맑은/굴절 거울) | 1-5 · 2-2 · 3-2(v1 흐름: `round_no` 1/3/5), 시작 목록 12종 |
| P1 | 전투 AI: **락온 타겟팅**, 피격 마나 공식, **시전 중 마나 잠금**, 적중 시 마나, 대상 지정 불가(어그로 해제), **연장전 + 무승부=양패** | 피격 마나 = 첫 코인 +2 + 코인마다 `100×피해/최대HP`(코인당 ≤5). 연장전 `cap−15초`부터 3초마다 피해 ×0.25 증가(최대 ×2.25) |
| P1 | XP 곡선 재조정(FR-F 패시브 XP와 동시 적용), 중복 기프트 자동 강화 | `XP_THRESHOLDS = [0,0,2,6,12,22,40,64,96]` (L3→L9 총 94) |
| P2 | 스킬 타겟 규칙(`target_rule`), 개막 돌입(암살자 도약), 5코 전설 열, 기프트 재련 | — |
| 안 함 | 헥스 그리드, 조합형 아이템(부품 2→완성), 회피(dodge), 전설이 아바타, 시점 전환 정찰 | 이유는 §1 표 |

---

## 1. 매핑 표 — TFT 메커니즘 → 우리 게임 상태 → 채택 여부

표기: **같음** = 이미 동일/동치, **다름** = 있으나 규칙이 다름, **없음** = 미구현, **계획** = FORMAT_REDESIGN에 설계됨(미구현). 채택: **Y** 그대로 / **A** 변형 / **N** 안 함.

### 1.1 게임 구조 · 경제 (`tft.md`)

| # | TFT 메커니즘 | 우리 현재 | 상태 | 채택 | 근거 / 상세 위치 |
|---|---|---|---|---|---|
| E1 | 8인 개인전, HP 100, 매 라운드 1:1 | 라이벌 7명 유령 보드(FORMAT §1.6) | 계획 | Y | FR-A/B 그대로 |
| E2 | 패배 HP 손실 = 스테이지 계수 + 생존 유닛 | v1 `5 + 2×생존`(main.gd) / FORMAT `STAGE_BASE{1:2,2:5,3:8} + Σ(star + [cost≥4])` | 계획 | Y | FORMAT 공식이 TFT와 동치. §2.10 검산 |
| E3 | 탈락·최후 1인·순위 | FORMAT 순위 N/8 | 계획 | Y | — |
| E4 | **공유 기물 풀** | 무한 풀(`pool.pick_random()`) | 없음 | A | §2.1. 라이벌이 풀을 점유하는 형태로 싱글 보정 |
| E5 | 3개 → 2성, 9개 → 3성 자동 합성 | `try_merge()` 보드+벤치, 보드 칸 우선 | 같음 | Y | 벤치 가득 참 예외만 추가(§2.6) |
| E6 | 이자 10당 1, 최대 5 | 동일 | 같음 | Y | 증강체로 상한 +2 가능(§3) |
| E7 | 연승/연패 보너스 | 2→+1, 4→+2, 6→+3(연패 동일) | 같음 | Y | TFT 최신(3/5/6 구간)과 체감 동일, 변경 비용 > 이득 |
| E8 | 승리 보상 +1 | v1 2~4 무작위 + 30% 기프트 / FORMAT +1 | 계획 | Y | FORMAT 그대로 |
| E9 | 골드 용도: 구매/리롤 2/XP 4→4 | 동일 | 같음 | Y | — |
| E10 | 레벨 = 배치 한도 | `get_max_units_on_board() = bus_level` | 같음 | Y | 증강체 `board_slots` 가산만(§3) |
| E11 | 레벨별 코스트 확률표 | 4열 표(ShopLogic.ODDS_TABLE) | 같음 | A | 5열 확장 + 빈 코스트 폴백 수정(§2.3) |
| E12 | XP 곡선 | 누적 `[0,0,2,6,10,20,36,56,80]`(L3→L9 78) | 다름 | A | 패시브 XP 도입 시 재조정(§2.4) |
| E13 | 특성/시너지 | 키워드 2/4/6, 테마 2/3, LCB, 시계 공명 | 같음 | Y | KEYWORD_DESIGN이 단일 출처 |
| E14 | 조합 아이템(부품 2 → 완성) | 완성형 기프트 + `+`/`++` 강화 | 다름 | **N** | §2.9. 기획서 §5 결정 + 거울 던전 정체성 유지. 대신 중복 획득 자동 강화 채택 |
| E15 | 아이템 몰아주기(캐리/탱커) | 유닛당 3칸 | 같음 | Y | — |
| E16 | 증강 3회(2-1/3-2/4-2) | 기획서 Phase 3 "단테의 권능" 미구현 | 없음 | A | §3 |
| E17 | 준비 30초 / 전투 30초 + 추가시간 | v1 타이머 없음·전투 60초 / FORMAT 준비 타이머 | 다름 | A | 준비 타이머는 FORMAT, **연장전·무승부는 이 문서 §4.7** |
| E18 | 초반 PvE 1-1~1-4 | FORMAT 1-2~1-4 크립 | 계획 | Y | — |
| E19 | PvP X-1/2/3/5/6 | FORMAT VS 11회 | 계획 | Y | — |
| E20 | 홀수 → 무작위 복제 팀 | FORMAT `Mirror Echo` | 계획 | Y | — |
| E21 | 공동 선택(HP 낮은 순 2명씩) | FORMAT CAROUSEL 2-5/3-5 카드 드래프트 | 계획 | A | §2.8: 카드 = 인격+기프트 묶음, **풀에서 차감**, 라이벌 2명씩 |
| E22 | 정기 PvE X-7 | FORMAT FLEX/BOSS | 계획 | Y | — |
| E23 | 고정 쿼터뷰 | FORMAT 기울인 Camera3D | 계획 | Y | — |
| E24 | 헥스 7×4 | 정사각 8×4(진영 4×4) | 다름 | **N** | FORMAT §3 결정(사이드뷰·BoardGrid 재사용) |
| E25 | 전설이(아바타) | 없음 | 없음 | **N** | 드래그 UI로 충분, 비용만 큼 |
| E26 | 정찰(다른 보드 보기) | FORMAT: 준비 중 다음 상대 보드 공개 | 계획 | A | + 상점 카드에 풀 잔여 표시(§2.2), 라이벌 HP 목록(FORMAT HUD) |
| E27 | HUD 배치(상단 라운드/좌 시너지/우 순위/하 상점) | prep_screen 유사 | 같음 | Y | — |

### 1.2 상점 확률 (`tft_ai.md` §1)

| # | TFT 규칙 | 우리 현재 | 상태 | 채택 | 근거 |
|---|---|---|---|---|---|
| S1 | 2단계 추첨: 레벨표로 코스트 → 풀 수량 가중으로 기물 | 1단계는 동일, 2단계는 균등 `pick_random()` | 다름 | Y | §2.2 |
| S2 | `P(A|c) = N_A / Σ_{i∈c} N_i` | 없음 | 없음 | Y | §2.2 `ShopLogic.prob_of()` |
| S3 | 코스트별 수량 30/25/18/10/9 | 무한 | 없음 | A | 22/18/14/10/8(§2.1 산출 근거) |
| S4 | 판매·탈락 시 풀 반환 | 해당 없음 | 없음 | Y | 풀 = **재계산식**이라 판매/탈락은 자동 반환 |
| S5 | 덱 압축(같은 코스트 타 기물 보유) | 사건 `mirror_exclude`(영구 제외)만 | 다름 | Y | 풀 도입으로 자연 발생 |
| S6 | 견제(홀딩) | 없음 | 없음 | A | 라이벌이 선호 키워드를 점유 → "경합". 라이벌 탈락 시 해제 |
| S7 | 복제기는 풀 0이어도 생성 | 사건 `mirror_copy` | 같음 | Y | 복사 계열(사건·증강 `aug_mirror_twin`)은 풀 무시 생성 |
| S8 | 상점 표시 중인 기물은 풀에서 빠짐(관행) | — | 없음 | Y | 같은 굴림 안에서 순차 차감, 잠긴 상점도 점유 |

### 1.3 전투 AI (`tft_ai.md` §2 + 요청 항목)

| # | TFT 규칙 | 우리 현재(코드) | 상태 | 채택 | 근거 |
|---|---|---|---|---|---|
| C1 | 틱 루프: 타겟 → 사거리 → 이동 → 공격/스킬 | `Unit.decide()` idle/move/attack/skill | 같음 | Y | — |
| C2 | 최단 거리 타겟 | 체비셰프 최소, 동률 유클리드(`find_nearest_enemy`) | 같음 | Y | 3차 동률은 `units` 배열 순서(스폰 순) — 결정성 유지, 무작위 **N** |
| C3 | **락온**: 사망/사거리 이탈/대상 불가/도발 때만 교체 | `retarget_t` 0.5초마다 무조건 재탐색 | 다름 | Y | §4.1. 합 짝(`target.target == caster`) 안정화 효과 |
| C4 | 이동 중 사거리에 들어온 다른 적으로 교체 | 0.5초 재탐색으로 사실상 동일 | 같음 | A | 이동 중에만 재탐색 + 히스테리시스 1칸 |
| C5 | 헥스 최단 경로·길막 우회 | BFS 8방향 `plan_approach`, 아군 유령 통과, 목적지 예약 | 다름 | **N** | 기획서의 유령화가 4줄 보드에 더 적합. 유지 |
| C6 | 근접 전진/원거리 최소 전진 | `plan_approach(reach=attack_range)` 가장 가까운 정지 가능 칸 | 같음 | Y | — |
| C7 | 어그로 해제(대상 지정 불가) | 없음 | 없음 | Y | §4.4 `untargetable_t` (사용처: W사 순간이동, 흑수 돌입, 검계 회피) |
| C8 | 스킬 고유 타겟(가장 먼/최저 HP/밀집) | 현재 대상 고정(`SkillState._resolve_target`) | 없음 | A(P2) | §4.8 `SkillData.target_rule`. 합은 단일 대상 CURRENT일 때만 |
| C9 | 공격당 마나 ≈10 | `AttackState.enter`에서 +10 | 같음 | A | **적중 시** 지급으로 이동(§4.2) — 취소된 평타는 0 |
| C10 | 피격 마나(피해 비례, 상한) | 평타 첫 코인에 대상 +5 고정, 스킬 피격 0 | 다름 | Y | §4.2 공식 |
| C11 | 시전 중 마나 잠금 | 없음(스킬 중 피격 마나가 쌓임) | 없음 | Y | §4.3 |
| C12 | 공속·선딜 | 쿨 `1/공속`, 모션 0.45초(스킨 길이) | 같음 | Y | 기본 공속 차등은 P2(데이터) |
| C13 | 치명타 | 앞면 코인 × `crit_pct` + 호흡, ×1.5 | 다름 | **N** | 코인 앞면 연동이 림버스식. 유지 |
| C14 | 회피(dodge) | 없음 | 없음 | **N** | 코인/합으로 이미 분산 큼. 검계 `evade`는 연출만 |
| C15 | 기절/CC | 경직 + 진동 흐트러짐, 공용 4초 면역 | 다름 | **N** | KEYWORD §2.3 결정(스턴락 방지) 유지 |
| C16 | 도발 | 츠바이 소프트 도발(거리 ≤2, 차 ≤1) | 같음 | A | 락온의 **강제 재타겟 조건**으로 편입(§4.1) |
| C17 | 암살자 후열 도약 | W사 T2 처치 후 순간이동만 | 없음 | A(P2) | §4.6 `dive` |
| C18 | 시간 초과/연장전 | 60초 후 남은 HP 합 비교(동률 = 패배) | 다름 | A | §4.7 연장전 + 무승부(양패) |
| C19 | 동시 행동 공정성 | 매 스텝 `_tick_order()` 셔플(시드 고정) | 같음 | Y | — |

---

## 2. 경제 · 상점 · 합성 상세 사양

### 2.1 공유 풀 (`UnitPool`, 신규 `scripts/economy/unit_pool.gd`)

**설계 원칙: 풀은 저장 상태가 아니라 재계산 값이다.** 증감 누적(drift)·저장/불러오기 불일치를 원천 차단한다.

```
remaining(id) = max(0, BAG[cost(id)] − player_copies(id) − rival_copies(id) − shop_copies(id) − (excluded(id) ? BAG : 0))
copies(star) = 3^(star−1)          # 1★=1, 2★=3, 3★=9
player_copies = Σ copies over GameState.board + GameState.bench (같은 unit_id)
shop_copies   = GameState.shop 안의 같은 id 개수(굴림 중에는 순차 차감)
rival_copies  = GameState.rival_holdings.get(id, 0)   # §2.1.2
```

#### 2.1.1 수량(BAG) 산출

| 코스트 | TFT(8인) | **우리** | 현재 플레이어 상점 유닛 수 | 코스트 총량 | 3★(9장) 동시 가능 수(라이벌 점유 전) | 근거 |
|---|---|---|---|---|---|---|
| 1 | 30 | **22** | 4 (뫼르소·돈키호테·히스클리프·LCB 그레고르) | 88 | 2 | 1코 리롤 3★은 "경합 없으면 가능"해야 함 |
| 2 | 25 | **18** | 3 (리우 그레고르·오티스·W 파우스트) | 54 | 2 | — |
| 3 | 18 | **14** | 4 (이스마엘·신부·W 료슈·츠바이) | 56 | 1 | 3코 3★은 라이벌 경합 시 사실상 불가 |
| 4 | 10 | **10** | 4 (리우 로쟈·공주·W 돈키호테·에드가) | 40 | 1 | TFT와 동일: 1명만 3★ 가능 |
| 5 | 9 | **8** | 0 (데이터 추가 시) | 0 | 0 | 전설은 2★가 목표 |

`const BAG_SIZE := {1: 22, 2: 18, 3: 14, 4: 10, 5: 8}` (UnitPool). 몬스터·보스·적 전용(`sinner_id < 0` 또는 `monster_`/`boss_` 접두)은 풀 대상 아님.

#### 2.1.2 라이벌 점유(싱글 보정)

TFT의 "다른 7명이 같은 기물을 산다"를 라이벌이 대신한다. 라이벌 7명은 키워드 7개를 하나씩 선호하므로(FORMAT §1.6) **모든 키워드는 정확히 한 라이벌과 경합**한다. 그 라이벌을 탈락시키면 풀이 풀린다 — 서사("잿빛 거울의 단테를 꺾어야 리우 로쟈가 돈다")와 전략이 연결된다.

| 단계 | 출처 | 공식 |
|---|---|---|
| FR-B 구현 전(임시) | `UnitPool.simulated_rival_holdings(round_idx, alive_by_kw: Dictionary) -> Dictionary` | `hold(id) = floori(BAG[c] × (PREF[c] × alive_pref(id) + OFF[c] × alive_frac) × p)`, `p = clamp(round_idx / 20.0, 0, 1)`, `alive_pref` = 그 유닛 키워드 선호 라이벌 생존 1/탈락 0, `alive_frac` = 생존 라이벌 수 / 7 |
| FR-B 구현 후 | `RivalRoster.holdings() -> Dictionary` | Σ 생존 라이벌 `board`의 copies(star). **RivalAI.evolve는 유닛 추가·별 상승 시 `UnitPool.remaining(id) ≥ 필요 copies`일 때만 수행**, 부족하면 같은 키워드 다른 유닛으로 대체(FR-B 인터페이스 요구) |
| 공통 상한 | — | `rival_copies(id) ≤ floori(0.6 × BAG[c])` (플레이어가 최소 1★ 몇 장은 볼 수 있게) |

| 상수 | 1코 | 2코 | 3코 | 4코 | 5코 |
|---|---|---|---|---|---|
| `RIVAL_PREF` | 0.25 | 0.30 | 0.30 | 0.30 | 0.25 |
| `RIVAL_OFF` | 0.10 | 0.10 | 0.10 | 0.10 | 0.05 |
| p=1, 전원 생존 점유량 | 7 / 22 | 7 / 18 | 5 / 14 | 4 / 10 | 2 / 8 |

결과 검산: 4코 10 − 라이벌 4 = 6 → **선호 라이벌 생존 중에는 4코 3★ 불가**(TFT의 "2장만 홀딩해도 3★ 불가"와 같은 감각), 탈락 후 10 → 가능. 1코 22 − 7 = 15 → 3★ 가능.

`GameState.rival_holdings: Dictionary`(id → int)를 저장 필드로 둔다. 갱신 주체: 지금은 `end_round_income()` 직후 `UnitPool.refresh_rival_holdings()`(TA-4가 main.gd에서 호출), FR-F 이후는 `RoundDirector.advance()`.

#### 2.1.3 반환 규칙

| 사건 | 처리 |
|---|---|
| 판매 | 재계산식이므로 자동 반환(copies 그대로, 2★ 판매 = 3장 반환) |
| 합성 | copies 보존(1★×3 = 2★ 3장) — 풀 변화 없음 |
| 라이벌 탈락 | 그 라이벌 점유 0 → 다음 상점 굴림부터 반영(TFT "다음 준비 단계부터 체감"과 동일) |
| 사건 `mirror_exclude` | 해당 id `remaining = 0`(기존 `excluded_units` 유지) |
| 복제(`mirror_copy`, `aug_mirror_twin`) | 풀 확인 없이 생성(TFT 복제기 예외). 생성분은 이후 player_copies로 계산되어 remaining이 음수가 되면 0으로 클램프 |

### 2.2 2단계 추첨 (`ShopLogic`)

```
roll_slot(level, counts: Dictionary, rng) -> String|null
  1) row = ODDS[level] (5열). 후보 코스트 = {c | row[c] > 0 and Σ_{i∈c} counts[i] > 0}
     후보가 비면 null. 가중치는 row[c]를 후보끼리 재정규화(빈 코스트는 제외 후 재굴림과 동치)
  2) c 안에서 id를 counts[id] 가중으로 선택:  P(A|c) = counts[A] / Σ_{i∈c} counts[i]
  3) counts[A] -= 1   # 같은 굴림의 다음 슬롯에 반영(상점 점유)
roll_shop(level, rng = null):
  counts = UnitPool.remaining_all(shop_excluded = true)  # 기존 상점은 교체되므로 점유에서 제외
  5회 roll_slot → GameState.shop
prob_of(id, level, counts) -> float = row[c]/Σrow_candidates × counts[id]/Σ_{i∈c} counts[i]
```

**버그 수정 포함:** 현재 `_roll_one`은 선택 코스트가 비면 1코부터 첫 비지 않은 코스트로 폴백 → 1코 편향. 위 재정규화로 교체.

수치 예시(검산, 테스트 단언에 사용):

| 상황 | 계산 | 값 |
|---|---|---|
| L7, 4코 전부 10장, 아무도 보유 안 함 → 리우 로쟈 1슬롯 (5코 1%는 유닛 0이라 재정규화: 10/99) | 0.10101 × 10/40 | **2.525%** |
| 같은 상황, 5슬롯 중 ≥1 | 1 − 0.974747^5 | **12.00%** |
| 플레이어가 W 돈키호테 3장 보유(덱 압축) | 0.10101 × 10/37 | **2.730%** |
| 라이벌 4장씩 점유(균등) | 0.10101 × 6/24 | 2.525% (균등 점유는 상대 확률 불변) |
| 위 + 공주 선호 라이벌 탈락(공주 10) | 0.10101 × 6/28 | **2.165%** |
| L6, 이스마엘(3코 14장, 4종, 5코 열 0) | 0.25 × 14/56 | 6.250% |

핵심 해석: 균등한 점유는 상대 확률을 바꾸지 않는다. 풀이 체감되는 경로는 ① 3★에 필요한 9장의 **상한**(4코 10 − 라이벌 4 = 6 → 불가), ② 라이벌 탈락·플레이어 자신의 보유로 생기는 **비대칭**(덱 압축/견제)이다.

### 2.3 레벨 확률표 점검 (5열 확장)

| 레벨 | 우리 현재(1~4코) | TFT 최신(1~5코) | **채택(1/2/3/4/5코)** | 합 |
|---|---|---|---|---|
| 3 | 75/25/0/0 | 75/25/0/0/0 | 75/25/0/0/0 | 100 |
| 4 | 60/35/5/0 | 55/30/15/0/0 | 60/35/5/0/0 | 100 |
| 5 | 45/40/15/0 | 45/33/20/2/0 | 45/38/15/2/0 | 100 |
| 6 | 30/40/25/5 | 30/40/25/5/0 | 30/40/25/5/0 | 100 |
| 7 | 20/35/35/10 | 19/35/35/10/1 | 19/35/35/10/1 | 100 |
| 8 | 15/25/35/25 | 18/25/32/22/3 | 15/25/32/25/3 | 100 |
| 9 | 10/20/35/35 | 15/20/25/30/10 | 10/18/30/34/8 | 100 |

변경 이유: 5코 열은 전설 데이터가 생기기 전까지 §2.2 재정규화로 자동 무시된다(현 동작과 동일 효과). L5에 4코 2%는 TFT식 "초반 4코 하이롤" 재미, 크기는 작다.

### 2.4 XP / 레벨 곡선

| 전이 | 현재 필요 XP | TFT(참고) | **채택** | 누적(L3 기준) |
|---|---|---|---|---|
| 3→4 | 4 | 6 | 4 | 4 |
| 4→5 | 4 | 10 | 6 | 10 |
| 5→6 | 10 | 20 | 10 | 20 |
| 6→7 | 16 | 36 | 18 | 38 |
| 7→8 | 20 | 48 | 24 | 62 |
| 8→9 | 24 | 76 | 32 | 94 |

`XP_THRESHOLDS := [0, 0, 2, 6, 12, 22, 40, 64, 96]`(기존 의미 그대로: 레벨 n→n+1 = T[n] − T[n−1]).
검산(25라운드, 패시브 +2/라운드 1-2부터 = 최대 48): 3-1(라운드 인덱스 17) 시점 패시브 32 → L8까지 30 XP = **32 엔케(8회 구매)**, 런 총수입 ≈170 대비 19%(TFT L8 ≈ 20%). L9 = 46 XP 추가 구매 ≈ 28%(TFT ≈ 33%). 라이벌 목표 레벨(FORMAT: 2-4 L6, 3-4 L8)과 맞음.
**적용 조건:** 패시브 XP(FR-F)가 없는 v1 노드 흐름에서는 레벨업이 느려지므로 `const XP_CURVE_V2 := true` 플래그와 함께 FR-F 병합 시점에 켠다(기본 false → 기존 표).

### 2.5 수입 · 연승 · HP 손실 점검

| 항목 | 현재 | TFT | 판정 |
|---|---|---|---|
| 기본 수입 | 5(v1) / FORMAT 표(1-2 2, 1-4 3, 이후 5) | 2→3→5 | 같음 |
| 이자 | `min(gold/10, 5)` | 동일 | 같음. 증강 `interest_cap` 가산 |
| 연승/연패 | 2/4/6 → +1/+2/+3, 큰 쪽 하나 | 3·4 +1, 5 +2, 6+ +3 | 유지(2연승 +1은 짧은 25라운드 보정) |
| VS 승리 | FORMAT +1 | +1 | 같음 |
| 무료 리롤 | 라운드마다 +1(+LCB) | 없음(자동 새로고침만) | 유지(기획서 기둥). FORMAT이 선택/FLEX 라운드로 축소 |
| HP 손실 | FORMAT `STAGE_BASE + Σ(star + [cost≥4])` | 스테이지 + 유닛별 | 같음. 무승부도 같은 공식(§4.7) |

### 2.6 합성 규칙 (현행 유지 + 예외 1개)

| 규칙 | 현재 | 채택 |
|---|---|---|
| 대상 | 보드+벤치 같은 id·같은 star 3개 | 유지 |
| 결과 위치 | 보드 칸 우선(보드 → 벤치 순 탐색, 첫 발견) | 유지(TFT 동일) |
| 연쇄 | `while` 반복 → 2★×3 → 3★ 즉시 | 유지 |
| 기프트 | 대상 칸 우선, 3개 초과는 보관함 | 유지 |
| **벤치 가득 참 구매** | `add_unit_to_bench` 실패 → 구매 불가 | **변경:** 보드+벤치에 같은 id 1★가 2개 이상이면 구매 허용 → 즉시 2★ 합성(빈칸 불필요) → 연쇄 `try_merge()` |
| 전투 중 합성 | 해당 없음(준비 단계만 구매) | — |

```gdscript
# GameState (TA-2)
func can_accept_unit(unit_id: String) -> bool          # 빈 벤치 칸 있음 or 1★ 사본 ≥ 2
func add_unit_to_bench(unit_id: String, star: int = 1) -> bool   # 가득 찼으면 _merge_incoming(unit_id) 경로
func _merge_incoming(unit_id: String) -> void          # 1★ 사본 refs(보드 우선) 2개: refs[0].star=2(기프트 합집합 규칙), refs[1]=null, try_merge()
func copies_owned(unit_id: String, star: int = 1) -> int
```

### 2.7 판매 · 상점 잠금 · 자동 배치

**판매 환급(계약서 §3 문구 "cost 1은 star≥2일 때 −1이 아닌 그대로"의 구현 누락 수정):**

| star | 1코 | c≥2 | 예 |
|---|---|---|---|
| 1 | 1 | c | 리우 그레고르 2 |
| 2 | 3 | 3c − 1 | 리우 로쟈 2★ = **11** |
| 3 | 9 | 9c − 1 | 리우 그레고르 3★ = **17** |

`_sell_refund = cost × SELL_MULT[star−1] − (1 if star >= 2 and cost >= 2 else 0)`. 판매 UI: 판매 영역 호버 시 `판매 +N` 미리보기(TA-4).

**상점 잠금(TFT lock):**

| API (GameState, TA-2) | 규칙 |
|---|---|
| `var shop_locked: bool = false` (저장 필드) | — |
| `func toggle_shop_lock() -> bool` | 반환 = 새 상태, `EventBus.shop_changed` |
| `func consume_shop_lock() -> bool` | 라운드 시작 시 호출. 잠겨 있었으면 true 반환 + **자동 해제**(1회 보존 후 풀림) |
| 수동 리롤 | 잠금 상태에서도 허용, 잠금 유지 |
| 구매 | 잠긴 슬롯 구매 → 빈칸 유지 |
| `ShopLogic.start_round_shop(level) -> Array` (TA-1) | `GameState.has_method("consume_shop_lock") and GameState.consume_shop_lock()`이면 기존 상점 반환, 아니면 `roll_shop` |

**자동 배치(TFT: 레벨보다 적게 올리면 전투 시작 시 벤치에서 채움):**

`GameState.auto_fill_board() -> int`(배치 수 반환). 조건: `board_auto_fill`(설정, 기본 true). 순서: 벤치 유닛을 (cost 내림, star 내림, 벤치 인덱스 오름)으로 정렬해 한도까지. 칸 선택: 사거리 1 → col 3(전열) row 1,2,0,3 → col 2; 사거리 2 → col 2 → col 1; 사거리 ≥3 → col 0 → col 1. 빈칸 없으면 남은 아무 칸. prep `전투 개시`에서 호출(TA-4).

### 2.8 공동 선택(CAROUSEL) 보정 — FORMAT §1.7 확장

| 항목 | 규칙 |
|---|---|
| 카드 | 8장 = **인격(1★) + 기프트 1개 묶음**(TFT "아이템 든 챔피언"). 2-5: 2~3코 + T2, 3-5: 3~4코 + T3 |
| 풀 | 카드 인격은 `UnitPool.remaining > 0`인 id에서만 생성(가중치 = remaining), 생성 즉시 shop_copies처럼 점유 |
| 순서 | HP 오름차순, **2명씩** 동시 선택 묶음(플레이어 차례는 그 묶음 안에서 먼저) |
| 라이벌 선택 | 선호 키워드 → 높은 코스트 → 무작위(시드). 가져간 인격은 라이벌 보드/점유에 합산 |
| 획득 | 벤치 가득 참이면 `can_accept_unit` 규칙 적용, 그래도 불가 시 인격 대신 엔케팔린 = cost |

### 2.9 기프트(아이템) — TFT 조합 시스템 비교와 결정

| 기준 | TFT 부품 2 → 완성 | 우리 완성형 + `+`/`++` |
|---|---|---|
| 데이터 | 부품 9 → 완성 45 | 현재 9종(목표 20) |
| 결정 피로 | 조합표 암기 필요 | 낮음 |
| 원작 정체성 | — | 거울 던전 기프트 그대로 |
| 기획서 §5 | — | "복잡한 파편 조합표 대신 완성형 + 강화" 명시 |

**결정: 조합형 도입 안 함(N).** 대신 TFT의 좋은 점 3개만 가져온다:

| 채택 | 사양 | 소유 |
|---|---|---|
| 중복 획득 자동 강화(기획서 §5 문구, 미구현) | `GameState.gain_gift(gift_id) -> String`(결과 id): 같은 base의 사본 중 plus < 2인 것 — **장착본 우선, 그다음 plus 높은 것** — 을 +1. 대상 없으면(전부 `++`) 보관함에 추가 | TA-2 |
| 보상 지급 경로 통일 | main.gd·사건 보상의 `owned_gifts.append` → `gain_gift` | TA-4(main.gd) |
| 기프트 재련(TFT 리포저, P2) | 정비소 선택지: 보유 기프트 1개 → 같은 tier 다른 기프트(plus 유지) | P2, `rest_modal.gd` |

### 2.10 HP 손실 검산(무승부 포함)

VS 2층 패배, 생존 [2★ 2코, 1★ 1코, 1★ 4코] → 5 + 2 + 1 + (1+1) = **10**(FORMAT A② 단언과 동일). 무승부(§4.7) 시 플레이어는 상대 생존 기준, 라이벌은 플레이어 생존 기준으로 같은 공식 피해.

---

## 3. 단테의 권능 (증강체)

### 3.1 시점 · 등급 · 선택

| 항목 | 값 |
|---|---|
| 횟수 | 3회 |
| v2 시점 | 1-5, 2-2, 3-2 라운드 시작(CHOICE 단계, PREP 전). FR-A가 `RoundInfo.augment_pick: int`(0/1/2, 없으면 −1) 추가 |
| v1 시점(현재 노드 흐름) | `GameState.round_no`(라운드 완료 수, TA-2가 `end_round_income()`에서 +1)가 `[1, 3, 5]` 이상이고 `augments.size()`가 해당 인덱스일 때 준비 화면 진입 시 |
| 등급 | 0 흐린 거울(Silver) / 1 맑은 거울(Gold) / 2 굴절 거울(Prismatic). 한 번의 제시 3장은 **같은 등급** |
| 등급 확률(선택 회차별) | 1회차 50/40/10, 2회차 30/50/20, 3회차 20/45/35 |
| 제시 | 그 등급에서 미보유 3장(시드 RNG) |
| 리롤 | 카드마다 1회(같은 등급, 현재 제시·보유 제외) |
| 라이벌 | 같은 시점에 등급만 굴림 → `power_score × (1 + 0.04/0.07/0.10)` 누적(FR-B) |

### 3.2 시작 목록 12종 (`resources/data/augment_table.gd`, Dictionary 행)

행 형식: `{"id", "name", "tier", "desc", "now": {...}, "mods": {...}}` — `now`는 선택 즉시 1회, `mods`는 `GameState.augment_mods`에 **가산 누적**.

| id | 이름 | 등급 | 효과 | now / mods 키 | 의존 |
|---|---|---|---|---|---|
| `aug_encephalin_cache` | 엔케팔린 비축고 | 0 | 즉시 +8 엔케팔린 | now `gold: 8` | 없음 |
| `aug_mephisto_fuel` | 메피스토펠레스의 연료 | 0 | 즉시 버스 XP +6 | now `xp: 6` | 없음 |
| `aug_first_aid` | 림버스 응급 처치 | 0 | 단테 HP +15(최대 HP 초과 불가) | now `heal: 15` | 없음 |
| `aug_polished_coin` | 닳은 동전 광내기 | 0 | 매 전투 아군 시작 SP +5 | mods `start_team_sp: 5` | 기존 키(battle_board 102행) |
| `aug_overclock` | 과충전 서약 | 1 | 매 전투 아군 시작 마나 +20 | mods `start_team_mana: 20` | TA-3 synergy_effects |
| `aug_lcb_accounting` | LCB 경리부 | 1 | 이자 상한 5 → 7 | mods `interest_cap: 2` | TA-2 |
| `aug_tailor_sample` | 재봉사의 견본 | 1 | 선택한 키워드 시너지 카운트 +1(상징). 선택은 모달 2단계: 현재 보드 키워드 중 택1 | mods `synergy_bonus: {kw: 1}` | TA-2(HUD 계산), TA-3(전투) |
| `aug_sword_grave_mark` | 검의 무덤 각인 | 1 | 합 패배 시 50% 위력 발동 + 합 승리 시 아군 SP +5(영구) | mods `clash_loss_half_power: 1`, `clash_win_team_sp: 5` | 기존 키 |
| `aug_mirror_twin` | 거울 쌍둥이 | 2 | 보드 위 1★ 유닛 1명(최고 코스트)의 1★ 사본 2개 즉시(풀 무시) → 대개 즉시 2★ | now `copy_best: 2` | TA-2 |
| `aug_clock_spring` | 단테의 시계 태엽 | 2 | 즉시 레벨 +1, 배치 한도 영구 +1(최대 10) | now `level: 1`, mods `board_slots: 1` | TA-2 |
| `aug_keyword_crown` | 일곱 키워드의 왕관 | 2 | 보드에서 카운트가 가장 높은 키워드 +2(동률 시 enum 작은 값). 라운드마다 재계산 | mods `crown: 1` | TA-2, TA-3 |
| `aug_golden_bough` | 황금가지 파편 | 2 | 라운드 수입 +3, 무료 리롤 +1/라운드 | mods `flat_income: 3`, `free_reroll: 1` | TA-2 |

### 3.3 GameState·전투 연결

```gdscript
# GameState (TA-2) — AugmentTable을 직접 참조하지 않는다(패키지 독립). AugmentLogic이 값을 써 넣는다.
var augments: Array[String] = []           # 저장
var augment_mods: Dictionary = {}          # 저장. 숫자 키는 합, synergy_bonus는 {kw:int} 합
func augment_value(key: String, default_v: float = 0.0) -> float
func battle_payload_modifiers() -> Dictionary
    # = battle_modifiers.duplicate() 에 augment_mods 병합:
    #   start_team_sp/start_team_mana/clash_win_team_sp/clash_win_team_mana: 가산
    #   clash_loss_half_power: OR
    #   synergy_bonus: {0: effective_synergy_bonus()}  (전투 팀 0 전용)
func effective_synergy_bonus() -> Dictionary   # synergy_bonus + crown(현재 보드 최다 키워드 +2)
# 기존 함수 수정:
#   end_round_income(): interest = min(gold/10, 5 + interest_cap), total += flat_income, free_rerolls += free_reroll, round_no += 1
#   get_max_units_on_board(): mini(bus_level + int(board_slots), 10)
#   compute_synergies(): 키워드 시너지 count += effective_synergy_bonus().get(kw, 0) (표시·사건 판정용)
```

```gdscript
# AugmentLogic (TA-3, static) — scripts/economy/augment_logic.gd
const PICK_TIER_WEIGHTS := [[50, 40, 10], [30, 50, 20], [20, 45, 35]]
const V1_ROUNDS := [1, 3, 5]
static func offer_due() -> int                                   # 다음 선택 인덱스 또는 −1
static func roll_tier(pick: int, rng: RandomNumberGenerator) -> int
static func make_offer(pick: int, rng: RandomNumberGenerator) -> Array[String]   # 3개, 같은 등급, 미보유
static func reroll_card(offer: Array, idx: int, rng: RandomNumberGenerator) -> String
static func apply(aug_id: String, choice: Dictionary = {}) -> void   # now 실행 + augment_mods 가산 + augments.append
```

전투 측(TA-3, `synergy_effects.gd`의 `apply_battle_start` 앞부분만 추가): `modifiers["synergy_bonus"][team]` → `build_team` 카운트에 가산(테마/LCB 아님, 키워드만), `modifiers["start_team_mana"]` → 팀 0 유닛 `gain_mana`. `main.gd`는 `GameState.battle_modifiers.duplicate()` 대신 `GameState.battle_payload_modifiers()`를 전달하고, 전투 후 지우는 것은 `battle_modifiers`(1회성)뿐이다(TA-4).

---

## 4. 전투 AI 사양 (FSM · 키워드 파이프라인 호환)

### 4.1 타겟 선택과 락온 (`Unit.decide`, `BattleBoard.find_nearest_enemy`)

| 규칙 | 값 |
|---|---|
| 획득 | `find_nearest_enemy`: 대상 지정 가능(`untargetable_t <= 0`)한 생존 적 중 체비셰프 최소 → 유클리드 최소 → `spawn_index` 최소. 츠바이 도발(거리 ≤2, 차 ≤1) 우선(현행) |
| **락온 유지** | 타겟이 유효(생존·지정 가능)하고 `chebyshev ≤ attack_range`이면 재탐색 안 함 |
| 이동 중 재평가 | 사거리 밖일 때만 `RETARGET_MOVE = 0.5`초마다. 새 후보 거리 `d_new ≤ d_cur − HYSTERESIS(1)`일 때만 교체 |
| 강제 재탐색 | 타겟 사망 / `untargetable_t > 0` / 넉백·순간이동으로 `chebyshev > attack_range + 1` / 츠바이 도발 신규 성립(도발 유닛이 거리 ≤2로 들어온 첫 틱) |
| 합 상태 | `clash` 중에는 타겟 고정(현행) |

```gdscript
# Unit (TA-5)
const RETARGET_MOVE := 0.5
const RETARGET_HYST := 1
var spawn_index: int = 0                 # BattleBoard._spawn_team에서 부여
var untargetable_t: float = 0.0
func is_targetable() -> bool             # alive and untargetable_t <= 0
func _lock_holds() -> bool               # target_valid() and target.is_targetable() and chebyshev <= attack_range
```

### 4.2 마나 공식

| 항목 | 현재 | **채택** |
|---|---|---|
| 평타 마나 | `AttackState.enter` +10 | **첫 코인 적중 시** +10(`strike` 직전). 타겟이 선딜 중 사망·이탈 → 0 |
| 피격 마나 | 평타 첫 코인에 대상 +5 | `take_damage`에서 코인 피해(`info.coin`)일 때: `m = min(TAKEN_CAP, TAKEN_PCT × 100 × amount / max_hp)` + (같은 공격자 `action_seq`의 첫 코인이면 `TAKEN_FLAT`) |
| 상수 | — | `TAKEN_FLAT = 2.0`, `TAKEN_PCT = 1.0`, `TAKEN_CAP = 5.0`(코인당) |
| 상태 피해 마나 | 0 | 0 유지(화상 틱으로 탱커 마나 폭주 방지) |
| 보호막 흡수분 | — | 흡수 전 `amount` 기준(TFT의 경감 전 비율 성분) |
| 충전 T2 ×1.2 | `gain_mana` 내부 | 유지(평타·피격 모두 적용) |

검산(현행 +5와 등가 확인): 1코 평타 13.5 → 500HP 대상: 2 + 2.7 = **4.7**. 4코 평타 42 → 1300HP: 2 + 3.23 = **5.23**. 3코인 스킬(코인당 11) → 700HP: 2 + 1.57×3 = **6.71**. 집중 포화 탱커(초당 3회 피격) ≈ +15/초 → 약 6.7초에 스킬(TFT "단독 전열" 전략 성립).

### 4.3 시전 중 마나 잠금

`Unit.gain_mana(v)`: `state == &"skill" or state == &"clash"`이면 `v > 0` 무시. 예외: 합 패자의 `mana = 0.35 × max`(직접 대입, 현행), 합 응수자 보너스(FORMAT §4.5)도 직접 대입. 효과: 스킬 직후 연속 시전·합 창 상시 체류 방지.

### 4.4 대상 지정 불가 · 어그로 해제

| 항목 | 규칙 |
|---|---|
| 필드 | `untargetable_t`(초), `tick`에서 감소 |
| 효과 | `find_nearest_enemy` 제외, 그 유닛을 타겟 중인 적은 다음 `decide`에서 강제 재탐색, 합 성립 불가, **피해는 받음**(TFT와 달리 무적 아님 — 광역·상태 피해 정상) |
| 사용처(P1) | W사 T2 순간이동 직후 0.3초(`SynergyEffects._wship_teleport` 뒤 `u.untargetable_t = 0.3`) |
| 사용처(P2) | 흑수 개막 돌입 0.4초, 검계 `evade` 0.3초 |

### 4.5 이동 · 간격

현행 유지: 아군 유령 통과, 목적지 예약, 8방향 BFS(`plan_approach`), 같은 칸 정지 금지 불변식(smoke 20전 검사). TFT의 "우회"는 예약 실패 시 `REPLAN_INTERVAL 0.4`초 재계획으로 이미 대응. **변경 없음.**

### 4.6 개막 돌입(암살자 도약, P2)

`UnitData` 또는 테마(흑수 T1) 플래그 `dive`: 전투 시작 `t = 0.1`초에 `untargetable_t = 0.4` → `board.teleport_to_backline(u)`(기존 API) → 타겟 = 착지 칸 인접 적 중 x가 가장 먼(아군 기준 후열) 유닛으로 락온. 보스 팀은 사용 안 함. 흑수 유닛 데이터 추가(KEYWORD Q1) 후 착수.

### 4.7 연장전 · 시간 초과 · 무승부

| 항목 | 현재 | **채택** |
|---|---|---|
| 제한 | `TIMEOUT 60`(v1), FORMAT 라운드별 Cap | 동일 |
| 연장전 | 없음 | `OT_START = cap − 15`. `ot_mult(t) = 1 + 0.25 × clampi(floori((t − OT_START)/3) + 1, 0, 5)` (t < OT_START면 1.0). 모든 **코인 피해**에 곱(상태 피해 제외, KEYWORD 상한 보호) |
| 표시 | — | 타이머 붉은색 + 「광기」 라벨(battle_board UI) |
| 시간 초과 | HP 합 비교(동률 = 패배) | **무승부**: `result_draw = true`, `battle_finished(false)` 방출. v1/크립/보스: 패배 처리(현행 피해 공식). VS: 플레이어·라이벌 **양쪽 모두** 패배 피해, 연승은 양쪽 끊김(TFT 동일) |
| 레거시 | — | `modifiers["timeout_rule"] = "hp_sum"`이면 기존 비교(keyword_duel S0 비교용) |

`ot_mult` 값 고정 단언: t=44 → 1.00, 45.0 → 1.25, 48.0 → 1.50, 51 → 1.75, 57 → 2.25, 59.9 → 2.25 (cap 60).

### 4.8 스킬 타겟 규칙(P2)

`SkillData.target_rule: int = 0` — 0 `CURRENT`(기본, 합 가능), 1 `FARTHEST`, 2 `LOWEST_HP_PCT`, 3 `HIGHEST_HP`, 4 `DENSEST`(체비셰프 1 반경 적 수 최대). 비 CURRENT 스킬은 `skill_cast_requested`를 보내지 않음(합 불성립, FORMAT §4.2 조건 1 "단일 대상" 해석과 일치). 사거리: 스킬은 `attack_range + 1`까지 허용(현행 `_resolve_target`과 같은 여유).

### 4.9 불변식 체크리스트(TA-5가 깨면 안 되는 것)

| 불변식 | 검증 스위트 |
|---|---|
| 두 유닛이 같은 칸에 정지하지 않음 | smoke_test(무작위 4v4 20전) |
| 키워드 p/c 상한, 상태 피해 SP 불변 | test_status 47, test_pipeline 28 |
| 츠바이 도발 타겟 | test_synergy 54 (#5) |
| 같은 시드 → 같은 결과 | keyword_duel(시드 집합 비교), test_pipeline |
| 전투 시간 25~40초, 타임아웃 < 5% | keyword_duel S0 (연장전 도입 후 재측정, 밴드는 밸런스 소유자 판단) |

---

## 5. 우선순위 백로그

| ID | 항목 | 우선 | 공수 | 위험 | 바뀌는/추가 테스트 | 패키지 |
|---|---|---|---|---|---|---|
| B1 | UnitPool + 2단계 추첨 + 폴백 수정 + 5열 표 | P0 | M(1일) | 낮음 — 상점 경로만 | ★test_shop_pool; smoke "shop rolls 5 slots" 유지 | TA-1 |
| B2 | 판매 −1 규칙 | P0 | S | 낮음 | smoke 판매(>0만 검사, 통과 유지); ★test_economy_tft | TA-2 |
| B3 | 벤치 가득 참 합성 구매 | P0 | S | 낮음 | ★test_economy_tft | TA-2 |
| B4 | 상점 잠금 | P0 | S | 낮음 | ★test_economy_tft, ★test_prep_tft | TA-1/2/4 |
| B5 | 자동 배치 | P0 | S | 중 — 의도치 않은 배치 불만 → 설정 | ★test_economy_tft | TA-2/4 |
| B6 | 상점 카드 풀 잔여·2★ 미리보기 표시 | P0 | S | 낮음 | ★test_prep_tft | TA-4 |
| B7 | 중복 기프트 자동 강화 + 보상 경로 통일 | P1 | S | 낮음 | smoke 기프트 합성/판매 회귀 | TA-2/4 |
| B8 | 증강체 12종 + 모달 + 수입/배치/시너지 훅 | P1 | L(2일) | 중 — 밸런스 | ★test_augments; test_synergy 회귀(기본값 무영향) | TA-2/3/4 |
| B9 | 락온·강제 재탐색·untargetable | P1 | M | 중 — 전투 리듬 | ★test_combat_ai; test_synergy #5; gregor_roster_check 45 | TA-5 |
| B10 | 마나: 적중 시 지급·피격 공식·시전 잠금 | P1 | M | 중 — 스킬 주기 ±10% | ★test_combat_ai; keyword_duel S0~S3 재측정 | TA-5 |
| B11 | 연장전·무승부 | P1 | S | 중 — 결과 규칙 변경(Q1) | ★test_combat_ai; smoke 전투 종료 검사; keyword_duel 타임아웃 정의 | TA-5 |
| B12 | XP 곡선 v2 | P1 | S | 낮음(플래그) | ★test_economy_tft; smoke xp_buy(>0) 유지 | TA-2(플래그), FR-F(켜기) |
| B13 | 라이벌 점유 실데이터(RivalRoster.holdings) | P1 | S | 낮음 | FR-B test_rivals에 단언 추가 | FR-B |
| B14 | CAROUSEL 풀 연동·2명씩 | P1 | S | 낮음 | FR-D test | FR-D |
| B15 | 스킬 target_rule, 개막 돌입 | P2 | M | 중 | test_data 66(필드 기본값), test_combat_ai 확장 | TA-6 |
| B16 | 기프트 재련(정비소) | P2 | S | 낮음 | — | 후속 |

---

## 6. 작업 패키지 (Haiku 병렬 구현용)

공통: 실행 `G=/tmp/claude-0/-home-user-limchess/306b71a2-fb99-5c59-b8b9-28e77c08fd0b/scratchpad/godot/bin/Godot_v4.3-stable_linux.x86_64; $G --headless --path . --import; $G --headless --path . res://scripts/dev/<test>.tscn` → 종료 코드 0. 새 테스트는 기존 스위트와 같은 `check(cond, msg)` 패턴, 실패 1개 이상이면 `quit(1)`. **모든 패키지 공통 회귀:** test_status 47, test_data 66, test_economy 34, test_pipeline 28, test_synergy 54, test_popups 15, smoke_test 175, gregor_roster_check 45 전부 통과(수치 = 현재 확인 수, 증가는 허용).
무작위: 새 코드는 `rng: RandomNumberGenerator` 인자(기본 null → 전역)로 결정성 확보.

### 6.0 소유권 · 순서

| 패키지 | 소유 파일(★신규 / ✎수정) | 시작 | 선행 / 주의 |
|---|---|---|---|
| **TA-1** 풀·상점 | ★`scripts/economy/unit_pool.gd`, ✎`scripts/economy/shop_logic.gd`, ★`scripts/dev/test_shop_pool.gd/.tscn` | 즉시 | GameState 신규 필드는 `GameState.get("rival_holdings")`처럼 **덕 타이핑**으로 읽기(TA-2 병합 순서 무관) |
| **TA-2** 경제 규칙 | ✎`autoload/game_state.gd`, ★`scripts/dev/test_economy_tft.gd/.tscn` | 즉시 | FORMAT FR-F도 이 파일을 수정 예정 → **TA-2가 먼저 병합**, FR-F는 그 위에서 작업. 기존 키·시그널·반환 Dictionary 키 유지 |
| **TA-3** 증강체 | ★`resources/data/augment_table.gd`, ★`scripts/economy/augment_logic.gd`, ★`scenes/ui/augment_modal.gd`, ✎`scripts/combat/synergy_effects.gd`(apply_battle_start 앞 10~20줄 추가만), ★`scripts/dev/test_augments.gd/.tscn` | 즉시 | 착수 전 `git status`로 `synergy_effects.gd` 미커밋 수정이 없는지 확인. 있으면 그 부분만 TA-5 창으로 이연. GameState 접근은 TA-2 API 이름 그대로(병합 전에는 테스트에서 `has_method` 가드) |
| **TA-4** 준비·메인 연결 | ✎`scenes/battle/prep_screen.gd`, ✎`scenes/ui/shop_panel.gd`, ✎`scenes/main/main.gd`, ★`scripts/dev/test_prep_tft.gd/.tscn` | TA-1·2·3 병합 후 | main.gd는 FR-F가 RoundDirector로 교체 예정 → 변경은 **함수 3개 이내 국소 수정**으로 제한 |
| **TA-5** 전투 AI | ✎`scenes/battle/unit_view.gd`, ✎`scenes/battle/battle_board.gd`, ✎`scripts/fsm/attack_state.gd`, ✎`scripts/combat/synergy_effects.gd`(W사 untargetable 1줄), ★`scripts/dev/test_combat_ai.gd/.tscn` | **현재 진행 중인 스프라이트 통합(unit_view.gd)·밸런스(battle_board.gd, keyword_duel.gd) 작업 병합 후** | FORMAT FR-E(합 v2)보다 **먼저** 병합(작은 변경 먼저). keyword_duel 밴드 재측정은 밸런스 소유자에게 요청(파일 수정 금지) |
| **TA-6** (P2) 스킬 타겟·돌입 | ✎`resources/definitions/skill_data.gd`, ✎`resources/data/skill_table.gd`, ✎`scripts/fsm/skill_state.gd`, test_combat_ai 확장 | FR-E 이후 | 데이터 표는 데이터 담당과 순차 |

```
Day 1 ─ TA-1 ─┐
       ─ TA-2 ─┼─> Day 2 TA-4 ─> (FR-F가 RoundDirector로 이관)
       ─ TA-3 ─┘
[스프라이트·밸런스 병합] ─> TA-5 ─> FR-E(합 v2) ─> TA-6
```

### 6.1 TA-1 풀·상점

```gdscript
class_name UnitPool extends RefCounted
const BAG_SIZE := {1: 22, 2: 18, 3: 14, 4: 10, 5: 8}
const RIVAL_PREF := {1: 0.25, 2: 0.30, 3: 0.30, 4: 0.30, 5: 0.25}
const RIVAL_OFF := {1: 0.10, 2: 0.10, 3: 0.10, 4: 0.10, 5: 0.05}
const RIVAL_CAP_RATIO := 0.6
static func copies_of_star(star: int) -> int                       # 1/3/9
static func is_pool_unit(d: UnitData) -> bool                      # monster_/boss_/sinner_id<0 제외
static func pool_ids() -> Array[String]
static func player_copies() -> Dictionary                          # GameState.board+bench
static func remaining_all(include_shop: bool = true) -> Dictionary # id -> int (≥0), 제외·라이벌 반영
static func remaining(id: String) -> int
static func simulated_rival_holdings(round_idx: int, alive_by_kw: Dictionary = {}) -> Dictionary
static func refresh_rival_holdings(round_idx: int) -> void         # GameState.set("rival_holdings", ...) (필드 없으면 무시)

# ShopLogic 추가/변경
const ODDS_TABLE := {3:[75,25,0,0,0], 4:[60,35,5,0,0], 5:[45,38,15,2,0], 6:[30,40,25,5,0], 7:[19,35,35,10,1], 8:[15,25,32,25,3], 9:[10,18,30,34,8]}
static func roll_slot(level: int, counts: Dictionary, rng: RandomNumberGenerator = null) -> Variant
static func roll_shop(level: int, rng: RandomNumberGenerator = null) -> Array
static func prob_of(id: String, level: int, counts: Dictionary) -> float
static func start_round_shop(level: int) -> Array
```

`test_shop_pool.tscn` 단언(≈24개):
1. ODDS 7행 모두 합 100, 5열.
2. `copies_of_star` 1/3/9; 플레이어 보드 `liu_roja` 2★ + 벤치 1★ → `player_copies()["liu_roja"] == 4`, `remaining("liu_roja") == 6`(라이벌 0).
3. `mirror_exclude`로 `otis_barber` 제외 → `remaining == 0`, 1만 회 굴림에 0회 등장.
4. 고정 rng(seed 7), counts 인위 설정(1·2·4코 BAG 그대로, 3코: ishmael 12, priest 6, ryoshu 0, zwei 12, 5코 유닛 없음) + L9 2만 슬롯 → 3코 비율 30/92 = 32.6% ±1.5%p, 3코 중 ishmael 40% ±2%p, priest 20% ±2%p, ryoshu **정확히 0**, 5코 0.
5. `prob_of("liu_roja", 7, full)` == 0.025253 (±1e-5); W 돈키호테 3장 보유 → 0.027300 (±1e-5); L6 이스마엘 == 0.0625.
6. 폴백: 2코 전부 제외, L3 → 5천 슬롯 전부 1코, null 0개. 모든 코스트 0 → `roll_slot` null.
7. 같은 굴림 점유: counts {liu_roja:1, 나머지 4코 0}, L9에서 5슬롯 강제 4코(테스트용 odds 주입 함수 `_roll_with_odds`) → `liu_roja` 최대 1회.
8. `simulated_rival_holdings(20)` 전원 생존 → 4코 각 4, 1코 각 7, 3코 각 5; 화상 라이벌 탈락(`{BURN: false}`) → `liu_roja` = floor(10 × 0.1 × 6/7) = **0**, 다른 4코 = floor(10 × (0.3 + 0.1 × 6/7)) = **3**. `round_idx 0` → 전부 0.
9. 결정성: 같은 seed로 `roll_shop` 두 번 → 동일 배열.
10. `start_round_shop`: `GameState.shop_locked = true`(TA-2 병합 후) → 상점 불변 + 잠금 해제됨; 병합 전이면 해당 항목 SKIP 출력.

### 6.2 TA-2 경제 규칙

API는 §2.6, §2.7, §2.9, §3.3 그대로. 추가 저장 필드: `shop_locked`, `rival_holdings`, `augments`, `augment_mods`, `board_auto_fill`(기본 true), `run_seed`(FR-F와 같은 이름). `save_to_dict/load_from_dict`에 모두 포함(기본값 호환). `const XP_CURVE_V2 := false`, `const XP_THRESHOLDS_V2 := [0,0,2,6,12,22,40,64,96]`, `xp_to_next_level`은 플래그로 표 선택.

`test_economy_tft.tscn` 단언(≈30개):
1. 판매: liu_gregor 1★ 2 / liu_roja 2★ **11** / lcb_meursault 2★ **3** / liu_gregor 3★ **17** / lcb_meursault 3★ **9**.
2. 벤치 9칸 가득(서로 다른 유닛) + 보드 liu_gregor 1★ + 벤치 liu_gregor 1★(가득 찬 9칸 중 하나) → `can_accept_unit("liu_gregor") == true`, `add_unit_to_bench` true, 보드 칸 star 2, 벤치 빈칸 1개, liu_gregor 총 1개.
3. 같은 조건에서 사본 1개뿐 → false, 상태 불변.
4. 연쇄: 2★ 2개 + 1★ 2개 보유 + 1개 추가 → 3★ 1개.
5. 잠금: `toggle_shop_lock()` true → `consume_shop_lock()` true → 다시 `consume_shop_lock()` false.
6. 자동 배치: bus_level 5, 보드 2(liu_gregor·w_faust), 벤치 [lcb_meursault, liu_roja, otis_barber, liu_ishmael] → 반환 3, 배치 = liu_roja(사거리 3 → col 0), liu_ishmael(사거리 2 → col 2), otis_barber(사거리 1 → col 3), 보드 5명, 벤치에 lcb_meursault만. `board_auto_fill=false` → 0.
7. `gain_gift`: 보관함 [hp_plate] + gain hp_plate → [`gift_hp_plate+`]; 장착 `gift_hp_plate+` + 보관함 `gift_hp_plate` + gain → 장착 `++`, 보관함 그대로; 전부 `++` → 보관함에 기본 추가.
8. 증강 훅: `augment_mods = {"interest_cap": 2}`, gold 70 → `interest == 7`; `flat_income 3` → total +3; `free_reroll 1` → free_rerolls +2(기본 1 + 1, LCB 0); `board_slots 1`, bus 9 → 한도 10; `round_no` 매 호출 +1.
9. `synergy_bonus {BURN:1}` + 보드 화상 1종 → `compute_synergies()["BURN"]["count"] == 2`, tier 2. `crown 1` + 보드 화상 2·출혈 1 → 화상 count 4.
10. `battle_payload_modifiers()`: battle_modifiers `start_team_sp 10` + augment `start_team_sp 5` → 15, `synergy_bonus` → `{0: {...}}`. 호출 후 `battle_modifiers` 원본 불변.
11. XP v2(플래그를 테스트에서 덮어쓰는 `_xp_table()` 경유): L3 xp0 + 4 → L4, +6 → L5, L3→L9 총 94.
12. 저장 왕복: 신규 필드 5종 동일.

### 6.3 TA-3 증강체

API §3.3. 모달 `AugmentModal extends Control`(`signal closed(aug_id: String)`, `open(pick: int, rng_seed: int)`), LimbusTheme 카드 3장(등급 테두리: 흐린 `#9aa3ad`, 맑은 `GOLD`, 굴절 = 금·청 그라데이션 테두리), 카드별 `다시 굴리기` 버튼 1회, `aug_tailor_sample`은 2단계 키워드 선택.
`synergy_effects.gd` 추가(기본값이면 동작 불변):
```gdscript
# apply_battle_start 내부, build_team 직후: 키워드 단계 재계산
var bonus = modifiers.get("synergy_bonus", {})    # {team: {kw: n}}
# ctx.kw_tier[kw] = tier_of(count + n)  (count = build_team이 센 서로 다른 유닛 수, force/disable 시 무시)
# 팀 0 유닛 전원: u.gain_mana(float(modifiers.get("start_team_mana", 0)))  — 시너지 개막 효과 이전
```
`test_augments.tscn` 단언(≈20개): 표 12행·등급별 4개·id 유일; `roll_tier` seed 1 1만 회 1회차 비율 50/40/10 ±2%p; `make_offer` 3개 같은 등급·중복 없음·보유 제외(등급 4개 중 2개 보유 → 그 등급 굴림 시 2개+다음 등급 보충 규칙: **부족분은 한 단계 아래 등급에서 채움**); `reroll_card` 결과 ∉ offer ∪ owned; `apply("aug_encephalin_cache")` gold +8; `aug_clock_spring` 레벨 +1·한도 +1; `aug_mirror_twin` 보드 최고 코스트 1★(liu_roja) 사본 2 → liu_roja 2★ 생성(풀 0이어도); `offer_due()`: round_no 0 → −1, 1 → 0, 증강 1개 보유 + round_no 2 → −1, 3 → 1; `apply_battle_start`에 `synergy_bonus {0:{BURN:1}}` + 화상 유닛 1 → 팀 0 `ctx.kw(BURN) == 1`(T1); `start_team_mana 20` → 팀 0 마나 20, 팀 1 0; 기본 modifiers → test_synergy 결과와 동일(대표 1건 비교).

### 6.4 TA-4 준비·메인 연결

| 변경 | 위치 |
|---|---|
| `_start_round()`: `ShopLogic.start_round_shop` 사용, 진입 시 `AugmentLogic.offer_due() >= 0`이면 `AugmentModal`을 먼저 띄움 | prep_screen.gd |
| 잠금 버튼(자물쇠 `🔒`/`🔓` 텍스트 대신 `잠금`/`해제` Label 버튼, 금색 테두리), `전투 개시` 시 `GameState.auto_fill_board()` | prep_screen.gd |
| 판매 영역 호버 시 `판매 +N` | prep_screen.gd |
| 카드: `잔여 N/BAG` 소형 표시(DIM), 보유 1★ 2개 이상이면 금색 외곽 맥동(2★ 미리보기), 가득 찬 벤치에서도 합성 가능 카드는 활성 | shop_panel.gd |
| 전투 payload `GameState.battle_payload_modifiers()`, 보상 기프트 `GameState.gain_gift()`, 수입 후 `UnitPool.refresh_rival_holdings(GameState.round_no)` | main.gd |

`test_prep_tft.tscn` 단언(≈15개): 잠금 후 `_start_round` 재호출 → `GameState.shop` 동일; 다음 호출 → 변경 가능(시드 고정 시 다름); 증강 대기 상태에서 prep 열면 `AugmentModal` 노드 존재, 선택 후 상점 생성; 벤치 가득 + 사본 2 → 카드 활성 & 클릭 구매 성공; `전투 개시` 후 보드 수 == 한도; 판매 미리보기 텍스트 `판매 +11`(liu_roja 2★).

### 6.5 TA-5 전투 AI

API §4.1~§4.4, §4.7. 변경 지점: `Unit.decide()`(락온), `Unit.gain_mana()`(잠금), `Unit.take_damage()`(피격 마나, OT 배율은 `strike`에서 `board.ot_mult()` 곱), `AttackState`(enter의 +10 제거 → 첫 코인 직전 +10, 기존 `tgt.gain_mana(5)` 제거), `BattleBoard`(`spawn_index` 부여, `find_nearest_enemy` 지정 불가 제외·3차 동률, `ot_mult()`, `static func overtime_mult(elapsed, cap) -> float`, `result_draw`, `timeout_rule`), `SynergyEffects._wship_teleport` 뒤 `untargetable_t = 0.3`.
`test_combat_ai.tscn` 단언(≈22개, 실제 BattleBoard, `step(1/30)` 수동 구동, 시드 고정):
1. 락온: 원거리 A(사거리 3, (1,1)) vs B(5,1)… B가 사거리 안에서 공격 시작 후 적 C를 (2,1)로 이동 배치(grid occupy) → 2.0초 동안 매 스텝 `A.target == B`. (구 코드는 0.5초 안에 C로 바뀜 — 회귀 의미 확인용 주석)
2. B 사망 → 다음 스텝 안에 `A.target == C`.
3. `C.untargetable_t = 0.5` → 1스텝 안에 C를 노리던 적 전원 타겟 변경, 0.5초 동안 `find_nearest_enemy`가 C 반환 0회, 이후 재획득 가능.
4. 히스테리시스: 이동 중 후보 거리 차 0 → 교체 없음, 차 1 → 교체.
5. 피격 마나: 500HP 대상, 1코인 평타 13.5 → 마나 +4.7(±0.05); 상태 피해 20 → +0; 3코인 각 7(700HP) → 2+1+1+1 = **5.0**(±0.05); 코인 1발 100 피해(500HP) → +2+5(캡) = **7.0**.
6. 적중 시 마나: 공격자 enter 직후 마나 0 유지, 첫 코인 후 10; 타겟을 첫 코인 전에 제거 → 공격자 마나 0.
7. 마나 잠금: 스킬 상태 유닛을 3회 타격 → 스킬 종료 시 마나 0.
8. `overtime_mult` 6점 값(§4.7). cap 60, 두 팀 HP 1e6 강제 → 60초 시 `result_draw == true`, `result_won == false`, `battle_finished` 1회. `timeout_rule "hp_sum"` → 기존 판정.
9. 츠바이 도발(강제 T1) 하에서 락온 중인 적도 도발 성립 첫 틱에 츠바이로 전환.
10. 회귀: smoke 4v4 20전 겹침 0, test_synergy 54·test_pipeline 28·gregor_roster_check 45 통과.
11. 지표 출력(단언 아님): 4v4 REF 100시드 평균 전투 시간, 스킬 시전 수/유닛, 합 횟수/전투 → 밸런스 소유자에게 전달(목표: 시간 25~40초, 합 2~5).

### 6.6 TA-6 (P2) 스킬 타겟 · 돌입
`SkillData.target_rule`(기본 0, test_data 66 무영향), `SkillState._resolve_target`이 규칙별 선택, 비 CURRENT는 `skill_cast_requested` 생략. 돌입은 흑수 데이터 추가 후. 단언: FARTHEST 스킬이 x 최대 적을 친다, DENSEST가 3인 밀집 중심을 고른다, 합 0회.

---

## 7. 리스크

| # | 리스크 | 영향 | 대응 |
|---|---|---|---|
| R1 | 풀 + 라이벌 점유로 특정 키워드 4코 3★ 불가 → "운 나쁨" 체감 | 중 | 상점 카드 `잔여 N` 공개, 라이벌 탈락 시 해제 피드백 팝업("리우 로쟈 풀 개방"), 수치는 `RIVAL_PREF`만 조정 |
| R2 | 로스터가 코스트당 3~4종이라 풀 효과(덱 압축)가 TFT보다 큼 | 중 | 4종 기준 BAG 산정. 5코·로스터 확장 시 BAG 재검토(코스트 총량 ≈ 50~90 유지) |
| R3 | 마나 공식 변경으로 스킬 주기·합 빈도 변화 | 중 | 평타 기준 등가 설계(4.7 vs 5), TA-5 지표 출력 → 밸런스 소유자가 keyword_duel 밴드 재측정 |
| R4 | 락온으로 원거리 유닛이 먼 적에 고정, 근접 위협 무시 | 낮음 | TFT도 동일(의도된 배치 전략). 필요 시 `RETARGET_HYST`만 조정 |
| R5 | 무승부=양패가 기존 HP 합 판정보다 가혹 | 중 | 연장전으로 타임아웃 자체를 줄임(목표 < 3%), `timeout_rule` 레거시 키 |
| R6 | game_state.gd / main.gd / synergy_effects.gd 동시 편집(FR-F, 밸런스) | 높음 | §6.0 순서 고정, TA-4 main.gd 국소 수정, TA-3 착수 전 `git status` 확인 |
| R7 | 증강 밸런스(굴절 등급 과강) | 중 | 시작 12종만, 오토플레이 봇에 `--augment=random` 플래그 후속(WP-F/FR-F 소유 파일이므로 요청만) |

## 8. 열린 질문 (권장 기본값)

| # | 질문 | 권장 기본값 |
|---|---|---|
| Q1 | 시간 초과 처리: TFT식 "연장전 + 무승부 = 양쪽 패배" vs 기존 "남은 HP 합 비교" | **연장전 + 무승부=패배**(VS는 라이벌도 피해). 레거시 키로 되돌릴 수 있게 유지 |
| Q2 | 상점 카드에 풀 잔여 수(`잔여 6/10`)를 보여 줄까? (TFT는 숨김, 정찰로 추정) | **보여 준다** — 싱글플레이 정보 보정, 경합 시스템을 읽히게 함 |
| Q3 | 라이벌이 풀을 점유(경합)하는가? | **예.** FR-B 전에는 PREF 0.30/OFF 0.10 임시 모델, 이후 실제 보드 |
| Q4 | XP 곡선 v2(L3→L9 94)를 언제 켤까? | **FR-F 패시브 XP(+2/라운드)와 같은 병합**. 그 전엔 기존 표 |
| Q5 | 자동 배치 기본값 | **ON**(설정에서 끄기). 전투 개시 시에만, 한도 미달일 때만 |
