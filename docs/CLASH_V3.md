# 합 v3 설계서 (CLASH_V3): 교전 · 교환 · 합마다 SP

> 상태: 설계 확정안(구현 전). 이 문서는 **설계만** 다룬다. 코드 변경은 §7 작업 패키지가 수행한다.
> 상위·연관 문서: 원작 사양 v1.1 §2.2(SP·코인 토스·합), `FORMAT_REDESIGN.md` §2(기울인 카메라)·§4(합 v2 "합 창"),
> `KEYWORD_DESIGN.md` §1.5(코인 처리 순서)·§2.5(침잠)·§2.7(충전), `TFT_APPLICATION.md` §4(전투 AI·마나), `SPRITES.md`.
> 수치의 근거가 된 몬테카를로 모델은 §4.6 · §2.5 표에 결과만 싣는다(시드 300~60000회, Python 모델, Godot 측정으로 재확인 필요).

## 0. 요약 (TL;DR)

사용자 요청: "싸우는 도중 주기적으로 실제로 붙어서 칼과 칼을 맞대고 **합**을 하거나, 한쪽이 치고 다른 쪽이 받게. 그냥 때리는 게 아니라 **합을 대고 합을 치면서, 합을 칠 때마다 SP가 차게**."

| # | 결정 | 핵심 수치 |
|---|---|---|
| D1 | 서로 노리는 근접 1:1 쌍은 **교전(Engagement)** 상태가 된다. 논리 칸은 그대로, **시각 위치만** 두 칸 사이 접촉점으로 미끄러진다 | 가로 쌍 각자 28 px(0.233칸), 세로 22 px(0.2칸), 진입 180 ms / 복귀 160 ms, 접촉 간격 64 px |
| D2 | 교전 중 평타는 **교환(Exchange)** 루프로 대체된다: `CLASH`(둘 다 휘두름, 코인 결투) 또는 `ATTACK_RECEIVE`(한쪽이 치고 다른 쪽이 가드/회피/피격) | 교전 개시 첫 교환은 항상 CLASH, 이후 약 3교환에 1회 CLASH(합 미터 +0.34±0.08/교환) |
| D3 | 공속 토큰(`swing`)을 보존해 **DPS 중립**: CLASH는 양쪽 토큰 1개씩, AR은 공격자 1개 소모. CLASH 승자만 남은 코인으로 타격, 배율 `M_n` | `M = [2.0, 2.25, 2.35, 2.4]`(코인 1/2/3/4+) |
| D4 | **합마다 SP**: 경합 합(light clash) 1회마다 양쪽 모두 SP 획득 | SP 0~19: 승자 **+3**, 패자 **+2**, 무승부 +2/+2. 합으로 오르는 SP 상한 **+30** |
| D5 | 피격 SP 페널티를 코인당 −2 → **받은 공격 행동당 −1**(합 결과 타격은 0) | 현행은 SP가 전투 초반 바닥(−45)에 붙는 것으로 추정(§0.2) |
| D6 | 기존 마나 스킬 합(마나 ≥75%)은 **중합(HEAVY CLASH)** 으로 유지·통합. 전역 정지/슬로모(`Engine.time_scale`) 제거 | 승자 SP +15(원작 사양), 패자 +2, 패자 마나 35%·넉백(교전 해제) |
| D7 | 원거리(사거리 ≥2)는 거리 2에서 **견제 교전(REACH)**: 미끄러짐 없이 탄/창끝 합, 거리 ≥3은 교전 없음(일반 평타) | REACH 합 미터 +0.25/교환 |
| D8 | 3:1 혼잡: 교전은 1:1만. 나머지는 **측면 공격자(flanker)** 로 현행 `AttackState` 평타(제자리, SP 합 없음) | spawn 순서로 결정적 짝짓기 |
| D9 | 연출: 스킬 GIF는 **적중 프레임 주변 구간만 잘라** 재생(전 0.30 s + 후 0.25 s), 쌍 국소 히트스톱 40~60 ms, 선 그리기 스파크 | CLASH 780 ms, AR 520 ms(공속 1.0, 전투 시간) |

### 0.1 상위 문서와의 관계

| 문서 | 유지 | 이 문서가 바꾸는 것 |
|---|---|---|
| 원작 사양 §2.2 | `P_heads = clamp(50+SP, 5, 95)%`, SP −45..+45, 합 승리 +15(중합) | "합"이 마나 스킬 전용 → **교전 중 주기적 경합 합 + 중합** 2단 |
| FORMAT §4 (합 v2) | 합 창(마나 ≥75%) 조건·쿨다운·코인 깎기 결투·전역 정지 없음·결정성 | 중합 패자 SP −5 → **+2**(합마다 SP), 접근 0.3칸 → §1.5 접촉 오프셋 |
| FORMAT §2 (3D 카메라) | 오프셋을 **칸 단위**로 정의 → `CELL_M = 1.0 m`에 그대로 매핑 | 없음 |
| KEYWORD §1.5 | 코인 처리 1~8단계 순서 | 4단계 SP −2/코인 → −1/행동(§4.3), `strike(..., kw_mult)` 인자 추가 |
| TFT §4 | 락온·마나 공식·마나 잠금(`clash` 상태) | 교전 상태(`engage`)는 마나 잠금 **없음**, 락온에 "도전 수락" 규칙 추가(§1.2) |

### 0.2 현재 코드 진단 (근거)

| 위치 | 현재 동작 | v3 영향 |
|---|---|---|
| `ClashManager._start` | `Engine.time_scale = 0.4`, `BattleBoard.step`이 합 중 **전장 전체 틱 정지**, 한 번에 1개 | 제거. 중합은 쌍 국소 타임라인(FORMAT §4 결정과 일치) |
| `ClashManager.process_clash` | 두 유닛 `position`을 중점 방향 70% 지점으로 보간, 끝나면 `snap_to_cell` | 교전 오프셋 API로 대체(§1.5) |
| `AttackState.enter` | `atk_cd = 1/공속`, 마나 +10, `skill_1` gif 전체를 `basic_duration()`(0.6~1.2 s ÷ 공속)에 압축 | 교전 밖(측면·원거리)에서만 사용 |
| `Unit.take_damage` | 코인 피해마다 `add_sp(-2)` | 교전 중 초당 피격 코인 ≈2 → **−4 SP/s, 약 11초 후 −45 바닥**(추정). 앞면 5%로 고정되는 셈 → §4.3에서 수정 |
| `Unit.roll_one`, `BattleBoard._update_shake`, 합 번개 `_draw` | 전역 `randf()` 사용 | 연출 무작위가 게임 RNG를 소비 → 렌더/헤드리스 결과가 달라질 수 있음. v3 연출은 별도 `fx_rng` |
| `UnitSprite` | `guard/hurt/move/evade`는 전 페르소나 **1프레임**, `counter`는 `dawn_office_head_gregor`만, `tarae_nest_b2f_gregor`는 스킬 gif 없음 | §5.1 폴백 체인 |
| 데이터 | 사거리 1(대부분)·2(돈키호테, 이스마엘, W 돈키호테 등)·3(로쟈 2종). 평타 s1 코인 2개(보스 3개) | §1.4 거리 분류 |

---

## 1. 교전 모델 (Engagement)

### 1.1 용어

| 용어 | 정의 |
|---|---|
| 교전(`EngagePair`) | 두 적 유닛 a, b의 1:1 결합. 각 유닛은 동시에 최대 1개 교전 |
| 종류 `kind` | `MELEE`(체비셰프 1) / `REACH`(체비셰프 2) |
| 교환(Exchange) | 교전 안의 한 합 단위 행동: `CLASH`, `ATTACK_RECEIVE`(AR), `HEAVY`(중합), `SKILL_AR`(스킬을 받아냄) |
| 측면 공격자(flanker) | 교전 중인 적을 노리지만 그 교전에 속하지 않은 유닛. 현행 `AttackState` 사용 |
| 접촉 오프셋 | 교전 유닛의 시각 위치 = `cell_to_world(cell) + engage_offset` |

### 1.2 성립 조건 (`EngageManager._form_pairs`, 매 스텝 유닛 tick 이전, spawn 순서)

| # | 조건 (u = 신청자, v = 상대) |
|---|---|
| 1 | u, v 생존 · 적대 · 둘 다 교전 없음 · `is_passing() == false` · 상태 ∈ {`idle`, `engage`} (진행 중인 `attack`/`skill`/`move`/`stagger`/`clash`는 끝날 때까지 대기) |
| 1' | (폴리시) 쿨다운이 끝난 평타 대기 유닛은 `EngageManager.should_wait_for_pair(u)`가 판정: 상호 조준한 근접 적이 쌍이 없고 쌍이 성립할 수 있으면 평타 대신 `idle`로 기다린다. 평타 경계(공격 끝 → idle)에서 양쪽이 idle이 되면 다음 스텝 짝짓기. 1v1 실스킨(liu_gregor vs monster_g_chief_gregor) 쌍 성립 1.72 s → 2.17 s (≤ 3 s). `Unit.decide()`는 이 판정만 묻는다 |
| 2 | `u.target == v` 이고 `d = chebyshev(u.cell, v.cell) ≤ min(u.attack_range, 2)` 그리고 `d ≤ v.attack_range` |
| 3 | 상호 조준: `v.target == u` **또는 도전 수락** — v의 현재 타겟이 v 사거리 밖이거나 무효이거나, v가 그 타겟과 교전 중이 아니면서 u가 v를 노린다 → `v.target = u` (츠바이 도발 대상은 예외: 도발이 우선) |
| 4 | 두 유닛 모두 `untargetable_t <= 0`(TA-5 도입 후), 경직 아님 |
| 5 | 짝짓기 순서: `spawn_index` 오름차순(TA-5 이전에는 `board.units` 배열 순서). 먼저 짝지어진 유닛은 이후 후보에서 제외 → 결정적 |

### 1.3 해제 조건

| 사유 `reason` | 조건 | 처리 |
|---|---|---|
| `dead` | 한쪽 사망 | 생존자 복귀 160 ms, `idle` → `decide()` 재타겟 |
| `range` | 넉백·순간이동(W사 T2)으로 `chebyshev > kind 거리` | 양쪽 복귀 |
| `heavy_loss` | 중합 패자 넉백 | 위와 같음 |
| `taunt` | 츠바이 도발이 한쪽 타겟을 바꿈 | 양쪽 복귀 |
| `untargetable` | 한쪽이 대상 지정 불가 | 양쪽 복귀 |
| `end` | 전투 종료/취소 | `cancel_all()`: 즉시 `snap_to_cell` |
| (해제 아님) 경직/기절 | 한쪽 `stagger` | 교전 **유지**. 경직 측은 교환 불참(토큰 정지), 상대는 AR만 수행(경직 대상 전부 앞면, KEYWORD X2) |
| (해제 아님) 스킬 | 한쪽 `skill` | 교전 유지, 쌍 `busy`. 상대 토큰은 계속 쌓임(상한 2.0) |

### 1.4 거리 분류 · 원거리

| 거리 d | 조건 | 교전 | 시각 | 합 형태 | 합 미터 증가 |
|---|---|---|---|---|---|
| 1 | 항상(사거리 ≥1) | `MELEE` | 접촉점으로 미끄러짐(§1.5) | 칼날 맞댐 | 0.34 |
| 2 | 양쪽 사거리 ≥2 | `REACH` | 미끄러짐 0, 전방 기울임 8 px | 탄/창끝 합: 스파크는 두 유닛 중점 | 0.25 |
| ≥3 | — | 없음 | — | 없음(일반 평타, 피격자는 hurt 오버레이) | — |

원거리 유닛이 근접 적과 인접(d=1)하면 MELEE 교전으로 "근접 패링"한다. 사거리 1 유닛이 원거리 적에게 접근 중이면 교전 없음(현행 `MoveState`).

### 1.5 시각 위치 (접촉 오프셋)

> 폴리시(몸 분리, `VisualSeparation`): 비파트너 두 유닛의 몸 중심이 56 px보다 가까우면 쌍에 들지 않은 쪽이 밀린다(둘 다 쌍 없으면 절반씩, 상한 28 px). 시각 전용이며 칸·이동 적분에는 들어가지 않는다. 4v4 20시드 × 20 s 측정: 비파트너 간격 ≥ 40 px인 스텝 98.87%, 최악 0.9 px(교차 통과 중 두 유닛, 잔여 위반).


`EngageRules.contact_offsets(cell_a, cell_b, kind) -> [Vector2, Vector2]`

| 상수 | 값 | 칸 단위(3D 매핑) | 의미 |
|---|---|---|---|
| `CELL_W`, `CELL_H` | 120, 110 px | 1.0 m | 현행 `BoardGrid` |
| `CONTACT_GAP_X` | 64 px | 0.533 | 가로 쌍 두 발 사이 거리 |
| `CONTACT_GAP_Y` | 66 px | 0.6 | 세로 성분 거리 |
| `SLIDE_X = (CELL_W − 64)/2` | **28 px** | 0.233 | 유닛당 x 미끄러짐 × `sign(dx)` |
| `SLIDE_Y = (CELL_H − 66)/2` | **22 px** | 0.2 | 유닛당 y 미끄러짐 × `sign(dy)` |
| `ENGAGE_IN_MS` | 180 ms, ease-out quad | — | 진입 |
| `ENGAGE_OUT_MS` | 160 ms, ease-in-out sine | — | 복귀(해제 시) |
| `IMPACT_PUSH` | +6 px(합 충돌 순간, 상대 방향) | 0.05 | 연출 전용 |
| `LUNGE_AR` | 공격자 +10 px, 수비자 −6 px | — | AR 연출 전용 |
| `MIN_SEP` | 56 px(서로 다른 쌍·비교전 유닛 간) | 0.47 | 불변식 |
| `MIN_SEP_PARTNER` | 48 px(같은 쌍, "접촉 허용치") | 0.4 | 불변식 |

- **(CV-3 보정) 몸 폭 기준 간격**: 스킨이 있으면 `EngageRules.contact_offsets_w(ca, cb, team, wa, wb)`를 쓴다. `wa, wb` = 아이들 인물 폭(`SpriteLibrary.get_figure_rect`, 스킨 높이 120 px 기준, 실측 43~51 px, 큰 몸 110~137 px). 목표는 두 몸 사이 간격 `BODY_GAP = 12 px`: `sx = (CELL_W − (wa+wb)/2 − BODY_GAP)/2`를 `[0, SLIDE_MAX_X = 48]`으로 자른다(0.4 칸). 같은 열 쌍은 x 비켜섬을 `max(10, (wa+wb)/4 + 6)`(상한 48)로 키운다. 스킨이 없으면 위의 고정값(28/22/±10)을 그대로 쓴다. 칸보다 넓은 두 몸은 간격이 12 px보다 작아질 수 있다(허용).
- **바라보기(facing)**: 방향은 팀이 아니라 현재 상대로 정한다(`Unit._update_facing`). 상대 = 교전 쌍 상대 > 현재 타겟 > 가장 가까운 적. `dx = 상대 x − 자기 x`의 부호로 정하고 `|dx| ≤ 8 px`는 방향을 유지한다(데드존). 교전 밖 전환은 0.2 s 잠금(`FACE_LOCK`), 교전 쌍 안은 잠금 없이 즉시 쌍 상대를 본다. 돌진·넉백 기본 방향·접촉 밀림·플레이트 기울임은 모두 `face_right`에서 파생한다. 20 시드 × (1:1, 4:4) 주사(scripts/dev/test_facing.gd (b))에서 교전 쌍 위반 0.
- 오프셋 = `(SLIDE_X·sign(dx), SLIDE_Y·sign(dy))`, b는 부호 반대. 대각 쌍은 x·y 모두 미끄러져 두 발 사이 `√(64²+66²) ≈ 92 px`, 칼끝은 스프라이트 폭(≈60~80 px)으로 맞닿는다.
- 같은 열 세로 쌍(dx=0): y만 22 px, 그리고 **팀 0은 x −10, 팀 1은 x +10** 비켜서서 서로를 향해 보이게 한다(방향 고정: 팀 0 오른쪽).
- 검산: 서로 다른 두 쌍이 맞닿는 최악(교차 대각 X자): 같은 x, y 간격 110 − 2·22 = **66 ≥ 56**. 가로 이웃 쌍: 120 − 2·28 = **64 ≥ 56**. AR 돌진(공격자 +10)과 밀림(수비자 −6, 멀어지는 방향)은 같은 쌍 안에서만 작용한다(64 − 10 + 6 = 60 ≥ 48). 충돌 순간 64 − 2·6 = **52 ≥ 48**.
- 구현: 교전 유닛은 `MoveState`가 아니므로 `Unit.position`을 직접 쓴다. `Unit.set_engage_offset(v)`가 `position = grid.cell_to_world(cell) + v + nudge`를 설정(트윈 대신 `EngageManager`가 매 스텝 보간 → 배속·일시정지·헤드리스에 자동 적용). 복귀가 끝나면 `engage_offset = ZERO`, `snap_to_cell()`.
- HUD·플레이트·팝업은 `Unit` 노드 자식이므로 같이 움직인다(정렬 작업 결과 유지). `z_index`는 `visual_cell.y` 기준(현행) + 교환 중 공격자 `CASTER_Z`.
- 3D(FORMAT §2): `engage_offset_cells = engage_offset / Vector2(CELL_W, CELL_H)` → `Vector3(ox, 0, oy)` m. 스파크 높이 0.55 m.

### 1.6 혼잡 · 특수 상황

| 상황 | 규칙 |
|---|---|
| 3:1 | 1:1만 교전. 나머지 공격자는 측면 공격자: 제자리에서 `AttackState`(평타 시간·마나 현행), 피격 측 교전 유닛은 hurt 오버레이만(교환을 끊지 않음). 측면 공격자에게는 합·합 SP 없음 |
| 측면 → 교전 승계 | 교전 해제 시 다음 `_form_pairs`에서 spawn 순서로 새 쌍 성립(별도 대기열 없음) |
| 아군 유령 통과 | `is_passing()` 유닛은 교전 불가. 통과 유닛과의 간격은 불변식 검사에서 제외 |
| 플레이스홀더(스킨 없음) | 오프셋·스파크·코인 아이콘 동일. 포즈 대신 플래시(0.12 s) + 기울임 `rotation 0.08 rad` 120 ms |
| 사망 | 교환 진행 중 사망 → 그 교환 즉시 종료(남은 타격 취소), §1.3 `dead` |
| 경직 진입(교환 중) | 진행 중 CLASH는 **그 순간 결과 확정 생략, 경직 측 패배 처리 없이 중단**(피해 없음), AR은 남은 코인 계속 |
| 넉백(중합 패자) | `knockback_from` 후 해제. 이동 칸이 막혀 넉백 실패해도 해제 후 600 ms 동안 같은 쌍 재성립 금지(`PAIR_REFORM_CD`) |
| 일시정지 · 배속 | 모든 타이머는 전투 시간(`dt = delta × speed_scale`). 일시정지면 보간도 정지 |

---

## 2. 교환 스케줄러 (Exchange Scheduler)

### 2.1 공속 토큰 `swing`

| 항목 | 규칙 |
|---|---|
| 축적 | 교전 중 `swing += attack_speed() × dt`(경직·`skill` 중 제외), 상한 `SWING_CAP = 2.0`. 상한에서 버린 양은 `swing_overflow`로 기록(텔레메트리) |
| 진입 | `swing = clamp(1 − atk_cd × attack_speed(), 0, 1)`(남은 쿨다운 승계) |
| 이탈 | `atk_cd = max(0, (1 − swing) / attack_speed())`, `swing = 0` |
| 소모 | AR: 공격자 −1. CLASH/HEAVY: 양쪽 −1(음수 허용, 최저 −0.5 = "빌려 쓰기") |

### 2.2 종류 선택 (결정적, `EngageRules.pick_kind`)

```
매 스텝, 쌍이 busy가 아니고 gap_t <= 0 일 때:
  ready_a = a.swing >= 1.0 ; ready_b = b.swing >= 1.0
  if not (ready_a or ready_b): return
  if a.mana >= a.max_mana or b.mana >= b.max_mana:   # 스킬은 decide()가 처리(§2.6)
      return
  clash_ok = meter >= 1.0 and a.swing >= CLASH_JOIN and b.swing >= CLASH_JOIN
             and both can_exchange (경직 아님)
  if clash_ok:  kind = CLASH ; meter -= 1.0
  else:
      attacker = ready 중 swing 큰 쪽; 같으면 last_attacker가 아닌 쪽 ; kind = AR
  meter += METER_STEP[kind_of_pair] + rng.randf_range(-0.08, 0.08)
           + (0.12 if a 또는 b가 합 창(마나 >= 75%)) 
  gap_t = GAP_MS / pace
```

| 상수 | 값 | 이유 |
|---|---|---|
| `meter` 초기값 | **1.0** | 교전 개시 = 칼이 처음 맞부딪힘(첫 교환 CLASH 확정) |
| `METER_STEP` | MELEE 0.34 / REACH 0.25 | 약 3교환(≈2 s)에 1회 합 |
| 지터 | ±0.08(`EngageManager.rng`) | 리듬이 기계적이지 않게, 시드로 재현 |
| 합 창 보너스 | +0.12 | 마나가 차오를수록 합이 잦아짐 → 중합 텔레그래프와 연결 |
| `CLASH_JOIN` | 0.5 | 한쪽 토큰이 반쯤 차 있으면 합에 끼어듦 |
| `GAP_MS` | 40 ms | 교환 사이 숨 |
| AR 교대 | 동일 공속이면 공격자 연속 최대 3회(테스트 단언) | 토큰 크기 비교 + 동률 교대 |

### 2.3 길이 (전투 시간, 공속 1.0 기준)

| 교환 | 기준 길이 | 배속 계수 `pace` |
|---|---|---|
| AR | 520 ms | `clamp(attacker.attack_speed(), 1.0, 2.0)` (느린 유닛이 상대를 막지 않게 하한 1.0) |
| CLASH | 780 ms | `clamp(max(r_a, r_b), 1.0, 2.0)` |
| HEAVY | FORMAT §4.4: 300 + 교환 수 × 160 + 200 ms, 상한 1460 | 1.0(고정, 드문 이벤트) |
| SKILL_AR | `SkillState` 현행 `skill_duration()` | 현행 |

예산 검산(공속 1.0 대칭): 토큰 2개/s, 주기 [AR, AR, CLASH] = 토큰 4개 = **2.00 s**, 연출 520+520+780+3×40 = **1.94 s** → 여유 3%. 합 비율이 0.40까지 올라가도 토큰이 병목(연출이 먼저 끝남).

### 2.4 빈도 (모델 결과, 공속 1.0 대칭 MELEE)

| 항목 | 값 |
|---|---|
| 교환/초 | 1.5 |
| CLASH 비율 | ≈ 0.34 (단언 밴드 0.28~0.40) |
| CLASH/초 (쌍당) | ≈ 0.5 → 교전 42 s 동안 **≈ 21회** |
| 유닛당 전투 중 합 횟수(4v4, 교전 가동률 ≈ 60%) | 12~20회 |

### 2.5 DPS 중립 공식

- 기준(현행): `DPS_i = R_i · D_i`, `D_i = Σ_{c=1..n_i} (b_i + P_i·cp_i) · ATK_i/50`, `R_i = attack_speed`.
- v3 교전: 유닛 i의 토큰 중 CLASH에 쓰는 비율 `φ_i = 2f/(1+f)` (f = 교환 중 CLASH 비율; f=1/3 → φ=0.5).
  `DPS_i = R_i · D_i · [(1 − φ_i) + φ_i · W_i · E[k_i | win] · M_{n_i} / n_i] − overflow`
- 중립 조건: `W · E[k|win] · M_n / n = 1` → `M_n = n / (W · E[k|win])`, 대칭에서 `W = (1 − P_draw)/2`.

| 코인 n | P(승, 한쪽) | P(무) | E[k \| 승] | 평균 라운드 | `M_n` 이론 | **채택 `CLASH_HIT_MULT`** |
|---|---|---|---|---|---|---|
| 1 | 0.492 | 0.016 | 1.00 | 1.97 | 2.03 | **2.00** |
| 2 | 0.482 | 0.040 | 1.83 | 3.47 | 2.26 | **2.25** |
| 3 | 0.473 | 0.053 | 2.69 | 4.58 | 2.36 | **2.35** |
| 4+ | 0.471 | 0.062 | 3.55 | 5.37 | 2.39 | **2.40** |

- 승자 타격 코인의 앞면은 **새로 굴린다**(`roll_one`) — 결투 라운드의 앞면을 재사용하면 승자 선택 편향으로 +5~6% 인플레이션.
- 키워드 중립: 승자 타격은 `kw_mult = 2`(코인당 `_apply_keyword` 2회, 상한 준수). 근거: 토큰 2개당 착탄 코인 4개(기준) vs AR 2 + CLASH 0.5×1.83×2 ≈ 3.8.
- 비대칭(강한 쪽이 합을 더 이김)은 의도된 분산이다. 평균 TTK는 대칭 기준 ±5% 이내(§6 단언).

### 2.6 마나 스킬 · 중합(HEAVY CLASH) 통합

| 경우 | 처리 |
|---|---|
| 교전 중 a 마나 100% | `decide()` → `skill`. 쌍 busy. `SkillState`가 `skill_cast_requested(a, b)` 방출 |
| b 마나 ≥ 75%(합 창) + FORMAT §4.2 조건 2,5~8 충족 | **HEAVY CLASH**: `ClashManager`(재작성)가 `ClashResolver`로 스킬 코인 결투(교환당 남은 코인 전부 토스, 진 쪽 코인 1개 상실, FORMAT §4.3). 같은 교전 쌍이면 쌍을 풀지 않고 접촉 위치에서 붙잡는다(뒤로 물러남 없음, 진행 중 교환 취소, 교환 미예약). 접촉 홀드 0.12 s(히트스톱 0.06 s) 뒤 교환. 승자 남은 코인으로 스킬 적중(배율 1.0, 충전은 승자만 소모), 패자 스킬 취소·마나 35%·넉백 → 쌍 해제(`heavy_loss`, 재성립 쿨다운 0.6 s) |
| b가 합 창 밖 | **SKILL_AR**: a 스킬 그대로 적중, b는 수비 반응(§5.1). b 토큰은 쌓임 |
| 비교전 시전(원거리 등) | FORMAT §4.2 그대로(조건 4: `b.target == a` 또는 사거리 내) |
| 전역 연출 | 없음(`Engine.time_scale` 사용 금지, 전장 계속 진행). 동시 중합 최대 2 |

### 2.7 교전 밖

측면 공격자, 거리 ≥3 원거리, 상대가 교전 중인 유닛을 노리는 유닛: 현행 `AttackState`/`SkillState` 그대로(평타 마나 +10, 피격 +5 또는 TA-5 공식).

---

## 3. 합 해소 (CLASH Resolution)

### 3.1 경합 합 결투 (`ClashResolver.resolve`)

```gdscript
# scripts/combat/clash_resolver.gd (순수, 헤드리스) — FORMAT §4.3 서명에 draw·mult 확장
class_name ClashResolver extends RefCounted
## a/b = {"base":int, "coin_power":int, "coins":int, "sp":int, "mult":float}
## 반환: {"rounds":[{"a_heads":[bool], "b_heads":[bool], "a_power":float, "b_power":float, "lost":"a"|"b"|"tie"}],
##        "winner":"a"|"b"|"draw", "a_coins_left":int, "b_coins_left":int}
static func resolve(a: Dictionary, b: Dictionary, rng: RandomNumberGenerator,
		max_rounds := 6, tie_winner := "") -> Dictionary
```

| 항목 | 경합 합(light, CLASH) | 중합(HEAVY) |
|---|---|---|
| 코인 | 양쪽 평타 `basic_skill()` 코인(보통 2, 보스 3) | 양쪽 `pick_skill()` 코인 |
| 라운드 위력 | `(base + 앞면수 × coin_power) × mult`, `mult = compute_power(skill, 상대, basic=true, consume=false)` | `mult = compute_power(skill, 상대, false, consume=false)` |
| 앞면 확률 | `clamp(50 + SP, 5, 95)%`, SP는 합 시작 시점 스냅샷 | 동일 |
| 라운드 패배 | 위력 낮은 쪽 코인 1개 상실 | 동일 |
| 동점 라운드 | 상실 없음, 라운드 수는 소모 | 동일 |
| 종료 | 한쪽 코인 0 또는 `max_rounds = 6` | 동일 |
| 6라운드 후 | 남은 코인 많은 쪽 승, 같으면 **무승부(draw)** | 같으면 **시전자 승**(`tie_winner = "a"`) |
| RNG | `EngageManager.rng`(시드 고정) | 동일 |

### 3.2 결과 효과

| 항목 | 경합 합 승자 | 경합 합 패자 | 무승부 | 중합 승자 | 중합 패자 |
|---|---|---|---|---|---|
| 피해 | 남은 k코인 `strike(패자, s1, roll_one(), M_n, basic=true, i, k, kw_mult=2)` | 받음 | 없음(양쪽 튕김) | 남은 코인으로 스킬(FORMAT) | 받음, 스킬 취소 |
| SP | §4.2 표(SP 0~19: +3) | §4.2 표(+2) | +2 / +2 | **+15** | **+2** |
| 마나 | +10(타격 행위) | +10(휘두름) + `take_damage` 피격 마나 | +10 / +10 | 시전 중 잠금 | `mana = 0.35 × max` |
| 행동 seq · 출혈 | 양쪽 `begin_action(1)`(둘 다 휘둘렀다) | 〃 | 〃 | 현행 | 현행 |
| 경직 누적 | — | 피해만큼(현행) | — | — | 현행 + FORMAT 경직 +15% |
| 위치 | 유지 | 4 px/잃은 코인 밀림(연출) 후 복귀 | ±10 px 튕김 후 복귀 | 유지 | 넉백 1칸 → 교전 해제 |
| 이벤트 | `EventBus.exchange_resolved(result)` | | | `clash_won(winner, loser)` + `clash_resolved(result)` | |

### 3.3 키워드 파이프라인 연동 (KEYWORD §1.5)

| 단계 | 경합 합 / AR 처리 |
|---|---|
| 1 heads | AR: 호출자 `roll_one()`(현행 평타). 합 승자 타격: 새로 굴림. 경직 대상 → 강제 앞면(현행) |
| 2 power | AR: `power = 1.0`(현행 평타). 합 승자: `power = CLASH_HIT_MULT[n_orig − 1]`. 대상 요인(`_target_part`)은 `strike` 내부 그대로 |
| 3 치명 | 현행(호흡·파열 T3 포함). **결투 라운드 위력에는 치명·호흡 미반영**(KEYWORD §2.6 "합 계산에는 미반영" 유지) |
| 4 피해 | `take_damage(dmg, self, {..., "clash": true})` — `clash` 키가 있으면 SP 페널티 0(§4.3) |
| 5 파열/침잠 | `on_coin_received(self, action_seq)` 현행(행동당 1회 c 소모) |
| 6 키워드 부여 | `kw_mult` 회 반복(합 승자 2, 그 외 1). `kw_trigger` 규칙(HEADS/LAST/EVERY) 그대로. CHARGE s1 LAST +3 → 합 승자 +6(토큰당 평균 +3 = 중립) |
| 7 진동 폭발 | 진동 T1 "평타 3회째": CLASH는 양쪽 `basic_hits += 1`. 3회째가 패배한 합이면 다음 착탄 평타로 **이월**(`burst_carry = true`) |
| 충전 소모 | 경합 합: 소모 없음(평타). 중합: 승자만 `compute_power(consume=true)` (KEYWORD P4 유지) |
| `SynergyEffects.after_basic_coin` | 합 승자 타격 코인도 `basic=true`라 호출됨(리우 T2 화상) |

### 3.4 코인 취소 표시

| 요소 | 그리기(`ClashFx`, 파티클 없음) |
|---|---|
| 코인 슬롯 | 각 유닛 머리 위(`popup_anchor() + (0, 14)`), 코인 수만큼 원 r=5, 간격 12 px |
| 앞면/뒷면 | 금 `#f2c200` 채움 / 회색 `#8a8a8a` 테두리. 라운드마다 x 방향 스케일 1→0→1(40 ms) "뒤집기" |
| 위력 숫자 | 라운드 결과 시 두 유닛 사이에 `"12 : 9"` 14 px, 진 쪽 숫자 붉은색 |
| 깨짐 | 진 쪽 코인 1개: 붉은 `#c1121f`, 균열선 2개(대각 ±45°, 길이 8 px), 100 ms 후 알파 0 |
| 결과 | 경합 합은 팝업 없이 SP 팝업만(§5.6). 중합은 FORMAT §4.9 "합 승리!/합 패배" 유지 |

---

## 4. SP 규칙 (사용자 핵심 요청)

### 4.1 SP 변화 전체 표 (v3 이후)

| 출처 | 값 | 비고 |
|---|---|---|
| **경합 합 1회** | 승자 +3 / 패자 +2 / 무승부 +2·+2 (SP 0~19 구간, §4.2) | **합마다 양쪽 모두 참**. 합으로 오르는 상한 +30 |
| 중합 | 승자 +15 / 패자 +2 | 원작 사양 +15 유지, FORMAT v2의 패자 −5는 폐기. 상한 45만 적용 |
| 받은 공격 행동 | **−1**(공격자 `action_seq`의 첫 코인에서 1회) | 현행 코인당 −2에서 변경(§4.3). 합 결과 타격·상태 피해는 0 |
| 처치 | +10 | 현행 |
| 아군 사망 | −10 | 현행 |
| 침잠 발동 | `−ceil(p/2)`(KEYWORD §2.5) | 현행 |
| 워더링 개막 / 처치 | −10/−20, −5/−10 | 현행 |
| 시계 공명 | +5 / +15 | 현행 |
| 사건/권능 `start_team_sp` | 값 그대로 | 현행 |
| `clash_win_team_sp`(검의 무덤 ②) | **중합 승리에만** | 경합 합(전투당 20회)에 걸면 팀 전체 SP 폭주 → Q3 |
| 클램프 | −45..+45 | 현행 `MAX_SP` |

### 4.2 경합 합 SP 구간표 (`EngageRules.sp_gain_light(sp, result, sinking)`)

| 합 시작 시 SP | 승자 | 패자 / 무승부 | 의도 |
|---|---|---|---|
| ≤ −1 | +4 | +3 | 러버밴드: 몰린 쪽이 합으로 회복 |
| 0 ~ 19 | **+3** | **+2** | 기본 |
| 20 ~ 29 | +2 | +1 | 체감 |
| ≥ 30 | 0 | 0 | 합만으로는 +30(앞면 80%)까지. 그 이상은 처치·기프트·시너지 |
| 침잠 보유(p > 0) | 위 값의 절반(내림), 음수 구간 러버밴드 없음(+1/+1) | | 침잠의 SP 억제 정체성 유지 |

최종 적용: `gain = min(gain, max(0, 30 − sp))`(합 SP 상한), 그다음 `add_sp(gain)`(±45 클램프). 승자 기준 SP 표기는 합 **시작** 시 값.

### 4.3 피격 SP 페널티 변경 (KEYWORD §1.5 4단계 개정)

| 항목 | 현재 | v3 |
|---|---|---|
| 코인 피해 | 코인마다 −2 | 공격자·`action_seq` 쌍당 1회 **−1** (`_sp_hit_seen[attacker_id] = seq`, 침잠의 행동당 판정과 같은 방식) |
| 합 결과 타격(`info.clash`) | — | 0 |
| 상태 피해(`no_sp`) | 0 | 0(현행) |
| 이유 | 교전 밀도에서 −2/코인은 전원을 −45로 고정(앞면 5%) → "합마다 SP가 찬다"가 화면에 드러나지 않음 | 피격 압력은 초당 ≈ −0.5~−1.0, 합 획득 ≈ +1.25/s와 균형 |

### 4.4 침잠 · 워더링 상호작용

| 상황 | 결과(모델) |
|---|---|
| 침잠 대상(발동당 −2 가정, 합 획득 절반) | 0 s 0 → 20 s −14 → 30 s −23 → 40 s **−33**(T1 임계 −30 도달 → 우울 피해) |
| 상대(침잠 부여자) | 같은 시각 +14 → +22 → +28 |
| 워더링 개막 −20 | 러버밴드(+4/+3)로 약 10 s 후 0 부근 회복. 처치 −5/−10이 열세를 다시 강요 |

### 4.5 스노볼 검사 (대칭 1:1, 400 시드)

| 규칙 | 10 s 격차 | 20 s | 30 s | 40 s | SP 우위 쪽 합 승률 |
|---|---|---|---|---|---|
| v3(구간표 + 상한 30) | 1.5 | 2.4 | 2.7 | 2.4 | **53.5%** |
| 구간표 없음(+3/+2 고정) | 1.5 | 2.4 | 3.4 | 4.4 | 54.6% |
| 참고: SP 격차 +10 / +20의 2코인 합 승률 | | | | | 66% / 78% |

결론: "합은 양쪽 수위를 함께 올리고, 처치·사망·침잠이 격차를 만든다." 승자 추가분이 +1뿐이라 합 자체의 스노볼은 약하다. 결투 확률식(clamp 5..95)은 원작 사양 그대로 둔다.

### 4.6 목표 SP 시간 곡선 (교전 유닛 1명 평균, 300 시드, 교전 개시 3 s)

| 시각(s) | 대등 | 이기는 쪽(18 s 처치, 25 s 아군 사망, 30 s 처치) | 지는 쪽(18 s 아군 사망, 25 s 처치, 30 s 아군 사망) | 침잠 대상 | 비교전 원거리(처치 2회) |
|---|---|---|---|---|---|
| 5 | +2.5 | +2.5 | +2.5 | +1 | −1 |
| 10 | +4.4 | +4.4 | +4.4 | −5 | −3 |
| 15 | +9.1 | +9.1 | +9.1 | −10 | −6 |
| 20 | +12.3 | +21.7 | +2.4 | −14 | +2 |
| 25 | +16.6 | +23.8 | +6.4 | −18 | −1 |
| 30 | +19.8 | +17.3 → +28(처치 직후) | +19.7 → +10(사망 직후) | −23 | −4 |
| 35 | +21.9 | +28.3 | +13.3 | −28 | +4 |
| 40 | +23.4 | +28.9 | +16.8 | −33 | +2 |
| 45 | +24.6 | +29.1 | +19.7 | −38 | −1 |

권장 기본값의 근거: 25~45 s 전투에서 대등 교전 유닛이 전투 중반(20 s) 앞면 ≈62%, 후반 ≈72~75%. KEYWORD §0.2의 설계 기준(SP 0, 앞면 50%) 대비 평타 코인 기대 피해 +4~8%, HEADS 키워드 부여 +25~45% → §6 재기준 필요. 원거리 비교전 유닛은 SP ≈ 0 근처(합이 없으므로) — 근접 교전의 보상으로 의도.

---

## 5. 애니메이션 · 연출 매핑

### 5.1 단계별 스프라이트 폴백 (`SpriteLibrary.has_real_state` 기준)

| 단계 | 1순위 | 2순위 | 3순위 | 플레이트 |
|---|---|---|---|---|
| 접근(진입 180 ms) | `move` + bob(현행 `_start_bob`) | `idle` | — | 위치 보간만 |
| 교전 대기(교환 사이) | `idle` | — | — | 기본 |
| 합 와인드업 / 공격 | `skill_1` 잘린 구간(§5.4) | 절차적 돌진(`move` + lunge) | — | 플래시 + lunge |
| 결투 라운드(코인) | `guard`(1프레임) | `skill3_pose` | `skill_1` 적중 프레임 정지(`freeze_at`) | 기울임 0.08 rad |
| 합 승자 타격 | `skill_1` 적중 후 구간 | 절차적 돌진 | — | lunge |
| 합 패자 / AR 피격(강) | `hurt`(1프레임, 200 ms) | `guard` | 흰 플래시 | 플래시 |
| AR 가드 | `guard` | `hurt` | 흰 플래시 | 플래시 |
| AR 회피 | `evade`(뒤로 14 px, α 0.85) | `guard` | — | 뒤로 14 px |
| 검계 반격·중합 패자 | `counter`(실제 원본만) | `hurt` | — | 플래시 |

페르소나 현황(실측 `assets/sprites/*/meta.json`): `guard`·`hurt`·`move` 17/17 모두 1프레임, `evade` 15/17(없음: `g_chief_gregor`, `rose_spanner_fixer_gregor`), `counter` 1/17(`dawn_office_head_gregor` 3.2 s), 스킬 gif 없음 1/17(`tarae_nest_b2f_gregor` → 절차적), `dead` 1/17(`lcb_gregor`).

**AR 수비 반응 선택**(연출 전용, 피해 불변, `fx_rng` = 쌍 id × 교환 번호 해시 — 게임 RNG 미소비):
1. 치명, 대상 경직, 또는 이번 행동 피해 ≥ 최대 HP 6% → `hurt`
2. 공격 코인이 전부 뒷면이고 `evade` 원본 있음 → `evade`
3. `guard` 원본 있음(또는 츠바이 보호막 > 0) → `guard` + 가드 스파크(소)
4. 그 외 `hurt`

### 5.2 CLASH 타임라인 (전투 시간 ms, `pace` 1.0, 총 780)

```
 t(ms)    a                                   b                                   공용(ClashFx)
 0        skill_1 전 구간 재생 시작             동일                                코인 슬롯 표시(n개)
 0-150    접촉점으로 IMPACT_PUSH +6 px          +6 px                              —
 150      ── 충돌 ──                             ── 충돌 ──                         대형 스파크 @접촉점, 보드 흔들림 2 px 80 ms(아군 관여·쿨 0.5 s)
 150-210  히트스톱 60 ms(두 유닛만 정지)        정지                                X자 섬광 60 ms
 210-480  guard 포즈 유지                        guard                              라운드 r=1..R: 길이 270/R ms(최소 45)
            라운드마다: 뒤집기 40 ms → 위력 숫자 → 진 쪽 코인 깨짐 + 소형 스파크 + 진 쪽 4 px 밀림 + 플래시 40 ms
 480      승자: skill_1 후 구간(적중→+0.25 s)    패자: hurt 200 ms, 8 px 뒤로        —
 480,550  승자 코인 1·2 타격(strike), 첫 타 히트스톱 40 ms
 560      SP 팝업 "+3"(승자, 금) / "+2"(패자, 연금) · SP 링 맥동 250 ms
 640-780  오프셋을 접촉 위치로 되돌림, idle
 무승부   480에 둘 다 10 px 튕김, 회색 "무승부" 소형 팝업, 560 SP +2/+2
```

### 5.3 ATTACK_RECEIVE 타임라인 (총 520 ms, 공격자 pace)

```
 0        공격자: skill_1 잘린 구간 재생(배율 = 구간 자연 길이 / 470 ms), lunge 0→+10 px
 t_hit    코인 1 strike (t_hit = (h − seg_start)/배율, 보통 ≈ 255 ms) → 히트스톱 40 ms(쌍 국소)
          수비: 반응 포즈 시작(§5.1), 가드면 흰 소형 스파크 @수비자 전면, 피격이면 플래시
 t_hit+130 코인 2 strike(2번째 hit frame이 구간 안이면 그 시각, 아니면 +90 ms + 히트스톱)
 +200     수비 반응 종료, −6 px 밀림 복귀
 520      종료 → gap 40 ms → 다음 교환
```

### 5.4 GIF 구간 자르기 (`UnitSprite.play_segment`)

규칙: 첫 적중 시각 `h`(= `skill_hit_times[0] × 자연 길이`), 구간 `[max(0, h − 0.30), min(len, h + 0.25)]` 자연 초. 구간 길이 < 0.40 s면 뒤로 늘림. 재생 배율 = 구간 / 470 ms(AR) 또는 0.30/150 ms 전 + 0.25/160 ms 후(CLASH, 배율 상한 3.0, 넘으면 첫 프레임을 늦게 시작).

| 페르소나 | skill_1 길이(s) | 첫 적중(s) | 구간(s) | AR 배율 | 비고 |
|---|---|---|---|---|---|
| lcb_gregor | 0.96 | 0.42 | 0.12–0.67 | 1.17 | 2타 0.54 → 같은 구간 |
| liu6_gregor | 1.00 | 0.36 | 0.06–0.61 | 1.17 | |
| edgar_heir_gregor | 0.84 | 0.36 | 0.06–0.61 | 1.17 | |
| zwei4_gregor | 2.77 | 0.33 | 0.03–0.58 | 1.17 | 2타 1.38은 구간 밖 → +90 ms |
| lamancha_priest_gregor | 1.55 | 0.50 | 0.20–0.75 | 1.17 | 2타 0.85 밖 |
| dawn_office_head_gregor | 2.70 | 0.85 | 0.55–1.10 | 1.17 | |
| lce_ego_aedd_gregor | 3.85 | 0.50 | 0.20–0.75 | 1.17 | 가장 긴 gif(현행은 1.2 s에 3.2배 압축) |
| g_chief / heukunhoe_vice | 0.84 / 0.68 | 0.20 | 0.00–0.45 → 0.40 보정 | 0.96 | h < 0.30 |
| rose_spanner_fixer_gregor | 1.70 | 1.00 | 0.70–1.25 | 1.17 | |
| tarae_nest_b2f_gregor | — | — | — | — | 절차적 돌진 |

배속: 모든 ms는 **전투 시간**. 실제 시간 = ms / `speed_scale`(2× → CLASH 390 ms, 3× → 260 ms, 히트스톱 3×에서 20 ms ≈ 1프레임). 로직 타이밍은 배속과 무관하게 동일(결정성).

### 5.5 스파크 · 흔들림 (`scenes/battle/clash_fx.gd`, Node2D, z 95)

| 효과 | 그리기 | 수명(실시간) | 상한 |
|---|---|---|---|
| 대형 스파크(CLASH 충돌) | 광선 6개(60° 간격 + `fx_rng` ±12°), 길이 8→26 px, 폭 2→0, 금→흰 + 고리 r 10→30 α 1→0 | 140 ms | 동시 6개(풀, 가장 오래된 것 재사용) |
| 소형 스파크(라운드·가드) | 광선 4개, 길이 5→14 px, 흰색 | 90 ms | 〃 |
| 중합 스파크 | 대형 × 1.6, 진홍 테두리 | 220 ms | 〃 |
| 접촉점 | `(vis_a + vis_b)/2 + (0, −0.45 × SKIN_HEIGHT_PX)` = 위로 54 px(플레이트 −20 px) | — | — |
| 보드 흔들림 | 기존 `board.shake(0.08, 2.0)`(경합 합), `(0.2, 5.0)`(중합). 아군 관여 시만, 쿨 0.5 s, 배속 ≥3 이면 끔. `fx_rng` 사용으로 교체 | — | — |
| 합 번개(현행 `_draw`) | 삭제(중합은 금색 사선만, FORMAT §4.9) | — | — |

### 5.6 SP 표시

| 요소 | 규칙 |
|---|---|
| 팝업 | 기존 `board.popup_unit`, 접두 `"SP +"`, 승자 `LimbusTheme.GOLD`, 패자 GOLD 60% 밝기. 같은 유닛 0.25 s 병합 규칙 재사용 |
| 배속 감축 | 2×: 승자 팝업만, 3×: 팝업 없음(링 맥동만) |
| SP 링 맥동 | `Unit.sp_pulse = 0.25 s`: SP 원 반지름 ×1.35 → 1.0, 테두리 금색. 합 SP 상한(30) 도달 시 링 테두리 2 px 금색 유지 |

---

## 6. AI · 텔레메트리 · 테스트

### 6.1 결정성

| 규칙 |
|---|
| `EngageManager.rng: RandomNumberGenerator`, `seed = hash([board_seed, 0xC1A5])`. 결투 코인·미터 지터는 이것만 사용 |
| `board_seed`: FORMAT FR-E의 `BattleBoard.rng` 도입 전에는 `start()`에서 `randi()` 1회(현행 `_order_rng`와 같은 방식) |
| 연출 무작위(스파크 각도, 반응 선택, 흔들림)는 `fx_rng`(별도 시드) — 게임 결과에 영향 없음. 렌더/헤드리스 결과 동일 |
| `instant_mode`(헤드리스 하네스): 교환 타임라인을 건너뛰지 않고 **같은 길이로** 진행(타이밍이 DPS 계산의 일부이므로). 연출 노드만 생성하지 않음 |
| 피처 플래그: `modifiers["engage_off"] = true`면 v2(현행) 경로 → 비교용 기준선 |
| 디버그: `modifiers["sp_freeze"] = true`면 `add_sp` 무시(DPS 중립 검증용) |

### 6.2 텔레메트리 · 디버그

| 항목 | 내용 |
|---|---|
| `EngageManager.stats()` | `{pairs_formed, exchanges, clashes, ar, heavy, draws, swing_overflow_total, sp_from_clash[team], mean_engaged_time}` |
| 로그 `--engage-log=<path>` | CSV 행: `t, pair_id, kind, attacker, rounds, winner, coins_left, dmg, sp_a, sp_b, meter` |
| 오버레이 F9(디버그 빌드) | 교전 쌍 금색 선, 쌍 라벨 `"C 3/9 m0.68 s0.4|1.0"`, 접촉점 십자, MIN_SEP 위반 시 붉은 원 |
| `keyword_duel` 출력 추가 | 평균 SP(10/20/30 s), 전투당 합 수, CLASH 비율 |

### 6.3 헤드리스 테스트 (`scripts/dev/test_engage_rules.gd/.tscn`, `scripts/dev/test_engage.gd/.tscn`)

| # | 스위트 | 단언(수치) |
|---|---|---|
| E1 | rules | `contact_offsets((2,1),(3,1))` = (+28,0)/(−28,0); `((2,1),(3,2))` = (+28,+22)/(−28,−22); `((2,1),(2,2))` = (−10,+22)/(+10,−22); REACH = 0 |
| E2 | rules | `sp_gain_light`: SP 0 승/패 3/2, SP 19 → 3/2, SP 20 → 2/1, SP 29 → 1(상한 30 적용)/1, SP 30 → 0/0, SP −10 → 4/3, 침잠 SP 0 → 1/1 |
| E3 | rules | `CLASH_HIT_MULT` = [2.0, 2.25, 2.35, 2.4], 코인 7 → 2.4 |
| E4 | rules | `ClashResolver`: 고정 rng 시드에서 결과 재현, 동점 라운드 코인 불변, 6라운드 동수 → light `draw` / heavy `a` |
| E5 | rules | 대칭 2코인 20000회: P(승) 0.47~0.50, P(무) 0.02~0.06, E[k\|승] 1.78~1.88 |
| E6 | engage | 1:1 가로 쌍: 진입 후 200 ms 시각 거리 64 ± 1 px; 해제 후 180 ms 내 `cell_to_world` 거리 < 0.5 px |
| E7 | engage | 무작위 4v4 50전 × 매 스텝: 생존·비통과 유닛 간 시각 거리 ≥ 56 px, 같은 쌍 ≥ 48 px, 같은 논리 칸 정지 0 |
| E8 | engage | 대칭 c1 거울 1:1, 200 시드 × 30 s: CLASH 비율 0.28~0.40, 첫 교환 CLASH 100%, 같은 공격자 연속 AR ≤ 3, 교전 10 s당 합 4~6회 |
| E9 | engage | SP 누적: 강제 결과 주입(`rng` 고정)으로 합 10회 후 승자/패자 SP = 구간표 합계와 일치, 합만으로 SP > 30 없음, 중합 승자 +15 |
| E10 | engage | DPS 중립: `sp_freeze`로 거울 1:1 TTK(v3) / TTK(`engage_off`) ∈ [0.92, 1.08], 공속 2.0 vs 0.5 비대칭에서 빠른 쪽 `swing_overflow` 손실 < 12% |
| E11 | engage | 3:1: 교전 쌍 정확히 1개, 측면 2명은 `attack` 상태, 측면 유닛 SP 합 획득 0 |
| E12 | engage | 경직/사망/넉백: 교환 중 사망 → 남은 strike 0회, 넉백 → 해제 + 600 ms 재성립 금지 |
| E13 | engage | 결정성: 같은 시드 2회 → 교환 로그 해시 동일 |
| E14 | smoke | `smoke_test` 20전: 크래시 0, 미종료 0, 타임아웃 ≤ 5%, 교환 하나가 1.5 s(중합 2.0 s) 초과 0 |
| E15 | duel | `keyword_duel` S0~S7: 밴드 유지, 또는 §6.4 절차로 재기준 |

### 6.4 재기준 절차 (keyword_duel)

1. 구현 전 `--engage=off`로 S0~S7과 **평균 SP(10/20/30 s)** 를 기록(현행 SP가 바닥인지 확인).
2. 구현 후 `--engage=on` 같은 시드: S0 시간 25~40 s·타임아웃 < 5% 필수. S1~S3은 켬/끔 차이(Δ승률) 밴드 유지.
3. 화상·출혈 비중이 밴드 상단을 넘으면(HEADS 부여 증가) 먼저 `CLASH_SP_SOFTCAP` 30 → 25, 그래도 넘으면 KEYWORD 소유자가 s1 HEADS 부여를 조정. 새 밴드는 이 문서 §6.3 E15와 KEYWORD §9.1에 함께 기록.

### 6.5 README 추가 명령

```bash
godot --headless --path . res://scripts/dev/test_engage_rules.tscn
godot --headless --path . res://scripts/dev/test_engage.tscn -- --seeds=200
godot --headless --path . res://scripts/dev/keyword_duel.tscn -- --seeds=100 --engage=off   # v2 기준선
godot --headless --path . res://scripts/dev/keyword_duel.tscn -- --seeds=100 --engage-log=/abs/engage.csv
godot --headless --path . res://scripts/dev/smoke_test.tscn
```

---

## 7. 마이그레이션 계획

### 7.1 파일 변경 표

| 파일 | 신규/수정 | 내용 |
|---|---|---|
| `scripts/combat/engage_rules.gd` | 신규 | 상수, `contact_offsets`, `sp_gain_light`, `clash_hit_mult`, `pick_kind`(순수) |
| `scripts/combat/clash_resolver.gd` | 신규 | §3.1 순수 결투 |
| `scripts/combat/engage_pair.gd` | 신규 | `EngagePair` 레코드(RefCounted) |
| `scripts/combat/engage_manager.gd` | 신규 | 짝짓기·해제·스케줄러·교환 타임라인·SP 지급·텔레메트리 |
| `scripts/fsm/engage_state.gd` | 신규 | `engage` 상태: `pose(&"idle")`, update는 마나 100이면 `skill`, 교전이 사라지면 `idle` |
| `scripts/combat/clash_manager.gd` | 재작성 | 중합: 비차단, `ClashResolver`, `Engine.time_scale` 제거, SP +15/+2, `process(dt)` |
| `scripts/fsm/clash_state.gd`, `skill_state.gd` | 수정 | 중합 `coins_left` 반영(FORMAT FR-E) |
| `scenes/battle/unit_view.gd` | 수정 | §7.3 Unit API, `decide()`의 `engage` 분기, SP 페널티 §4.3, `strike(kw_mult)`, `engage` 상태 등록, SP 링 맥동 |
| `scenes/battle/unit_sprite.gd` | 수정 | `play_segment`, `hold`, `set_nudge` |
| `scenes/battle/battle_board.gd` | 수정 | `engage` 생성·`update`, 합 정지 분기 제거, 번개 삭제, `ClashFx`·디버그 오버레이 노드 추가, `fx_rng` 흔들림 |
| `scenes/battle/clash_fx.gd` | 신규 | §3.4, §5.5 그리기 |
| `autoload/event_bus.gd` | 수정 | `engage_started(a, b)`, `engage_ended(a, b, reason)`, `exchange_resolved(result)`, `clash_resolved(result)` |
| `scripts/dev/test_engage_rules.*`, `test_engage.*` | 신규 | §6.3 |
| `scripts/dev/keyword_duel.gd`, `smoke_test.gd`, `README.md` | 수정 | 플래그·출력·명령 |

### 7.2 순서 · 소유권 (병렬 Haiku 구현자)

현재 상태(`git log`): `933c746 wip: sprite/HUD alignment fix in progress (unverified)` — 다른 에이전트가 `unit_sprite.gd`, `unit_view.gd`, `tools/import_sprites.py`를 작업 중. **CV-3은 이 작업의 완료 커밋**(메시지에 `wip`/`in progress` 없음 + `test_sprite_align.tscn`·`test_sprites.tscn` 통과) **이후** 시작한다. TFT TA-5도 `unit_view.gd`(`decide`, `gain_mana`, `spawn_index`)를 수정하므로, 나중에 착수하는 쪽이 리베이스하고 `spawn_index`는 없을 때만 추가한다.

| 패키지 | 소유 파일(이 파일만 수정) | 선행 | 시작 가능 |
|---|---|---|---|
| **CV-1 규칙·결투** | `engage_rules.gd`, `clash_resolver.gd`, `test_engage_rules.*` | 없음 | 즉시 |
| **CV-2 교전 관리자** | `engage_manager.gd`, `engage_pair.gd`, `engage_state.gd`, `battle_board.gd`, `event_bus.gd` | CV-1 서명 | 즉시(Unit API는 §7.3 서명대로 호출, 통합 테스트는 CV-3 후) |
| **CV-3 유닛·스프라이트 훅** | `unit_view.gd`, `unit_sprite.gd` | 정렬 작업 완료 | 정렬 완료 커밋 후 |
| **CV-4 중합 재작성** | `clash_manager.gd`, `clash_state.gd`, `skill_state.gd` | CV-1 | 즉시 |
| **CV-5 연출·테스트·문서** | `clash_fx.gd`, `test_engage.*`, `keyword_duel.gd`, `smoke_test.gd`, `README.md` | CV-2·3·4 | 마지막 |

### 7.3 공유 서명 (모든 패키지가 이대로 사용)

```gdscript
# EngageRules (CV-1, static)
const SLIDE_X := 28.0; const SLIDE_Y := 22.0; const SAME_COL_SIDESTEP := 10.0
const ENGAGE_IN := 0.18; const ENGAGE_OUT := 0.16; const MIN_SEP := 56.0; const MIN_SEP_PARTNER := 48.0
const METER_STEP := {&"melee": 0.34, &"reach": 0.25}; const METER_JITTER := 0.08; const WINDOW_BONUS := 0.12
const CLASH_JOIN := 0.5; const SWING_CAP := 2.0; const SWING_MIN := -0.5; const GAP := 0.04
const AR_DUR := 0.52; const CLASH_DUR := 0.78; const CLASH_SP_SOFTCAP := 30; const PAIR_REFORM_CD := 0.6
const CLASH_HIT_MULT := [2.0, 2.25, 2.35, 2.4]; const KW_MULT_CLASH := 2; const HEAVY_WIN_SP := 15; const HEAVY_LOSE_SP := 2
static func contact_offsets(ca: Vector2i, cb: Vector2i, team_a: int) -> Array   # [Vector2 a, Vector2 b]
static func engage_kind(ca: Vector2i, cb: Vector2i) -> StringName              # &"melee" | &"reach" | &""
static func sp_gain_light(sp: int, result: StringName, sinking: bool) -> int    # result: &"win" | &"lose" | &"draw"
static func clash_hit_mult(coins: int) -> float
static func pick_kind(s: Dictionary, rng: RandomNumberGenerator) -> Dictionary
#   s = {"meter","swing_a","swing_b","stun_a","stun_b","last":0|1,"window":bool,"kind":StringName}
#   -> {"kind": &"clash"|&"ar"|&"none", "attacker": 0|1, "meter": float}

# ClashResolver (CV-1) — §3.1 서명

# EngageManager (CV-2) extends Node
var board; var rng: RandomNumberGenerator; var fx_rng: RandomNumberGenerator; var pairs: Array
func setup(board_ref, seed_v: int) -> void
func update(dt: float) -> void          # BattleBoard.step: 유닛 tick 이전
func is_engaged(u: Unit) -> bool
func partner_of(u: Unit) -> Unit
func dissolve(u: Unit, reason: StringName) -> void
func cancel_all() -> void
func stats() -> Dictionary
signal fx_event(kind: StringName, data: Dictionary)   # CV-5 ClashFx가 구독(spark/coin/round/sp)

# Unit (CV-3) 추가
var engage_offset := Vector2.ZERO
var swing := 0.0
var sp_pulse := 0.0
func set_engage_offset(v: Vector2, nudge: Vector2 = Vector2.ZERO) -> void
func enter_engage() -> void            # atk_cd → swing 승계
func leave_engage() -> void            # swing → atk_cd 환원
func play_exchange_anim(kind: StringName, phase: StringName, dur: float) -> void
#   phase ∈ &"windup", &"hold", &"strike", &"guard", &"evade", &"hurt", &"bounce"
func strike(tgt, skill, heads, power, basic, coin_idx := 0, coin_total := 1, kw_mult := 1) -> void
# take_damage: info["clash"] == true 이면 SP 0, 아니면 (source, action_seq)당 1회 −1
# decide(): board.engage != null and board.engage.is_engaged(self) → &"skill"(마나 100) / &"engage"

# UnitSprite (CV-3) 추가
func play_segment(state: StringName, t_from: float, t_to: float, logic_dur: float) -> bool
func hold(dur: float) -> void          # 히트스톱: dur(전투 시간) 동안 speed_scale 0
func set_nudge(px: Vector2) -> void    # 연출 밀림(lunge와 별도, 발 기준 유지)
```

### 7.4 패키지별 수용 테스트

| 패키지 | 수용 기준 |
|---|---|
| CV-1 | E1~E5 통과, 순수 함수(씬 트리·전역 RNG 미사용) |
| CV-2 | `engage_off` 플래그로 현행 동작 동일(smoke 20전 결과 동일 시드 일치), E6·E8·E11·E12·E13 통과(CV-3 병합 후) |
| CV-3 | 정렬 테스트(`test_sprite_align`, `test_sprites`) 회귀 0, `play_segment`가 지정 구간 밖 프레임을 표시하지 않음(단위 단언), `test_pipeline`·`test_status` 통과(SP 단언은 §4.3로 갱신) |
| CV-4 | `smoke_test::_test_clash_charge_consumption` 유지(승자 충전 소모 ×1.30, 패자 보존), `Engine.time_scale` 참조 0(grep), 중합 중 다른 유닛 tick 진행 |
| CV-5 | E7·E9·E10·E14·E15, 스크린샷 1장(`screenshot_run`)에서 접촉점 스파크·코인 슬롯 확인, README 명령 실행 가능 |

---

## 8. 리스크 · 열린 질문

### 8.1 리스크

| # | 리스크 | 완화 |
|---|---|---|
| R1 | SP가 바닥(추정) → +20대로 바뀌며 앞면·HEADS 키워드 부여 증가, 기존 밴드 이탈 | §6.4 재기준, 1차 노브 `CLASH_SP_SOFTCAP` |
| R2 | 4~6개 교전 동시 진행 시 스파크·팝업 혼잡 | 스파크 풀 6, 배속별 팝업 감축, 경합 합 결과 문구 없음 |
| R3 | 긴 gif(zwei 2.77 s, lce 3.85 s)의 잘린 구간이 어색함 | 페르소나별 `clash_segment` 수동 오버라이드(메타 필드, 후속) |
| R4 | 공속 비대칭 쌍에서 빠른 쪽 토큰 넘침 → DPS 손실 | `pace` 상한 2.0, overflow 텔레메트리, E10 밴드 |
| R5 | `unit_view.gd` 동시 수정(정렬 작업, TA-5) | §7.2 순서, CV-3 단독 소유 |
| R6 | 연출 코드가 전역 `randf()`를 쓰면 결정성 파괴 | `fx_rng` 강제, E13 |
| R7 | 중합 넉백 → 교전 해제 → 재접근으로 TTK 소폭 증가 | 재성립 쿨 0.6 s만, 측정 후 필요 시 넉백 생략 옵션 |

### 8.2 열린 질문 (권장 기본값)

| # | 질문 | 권장 기본값 |
|---|---|---|
| Q1 | 경합 합에서 패자도 감쇠 피해를 줄까? | **아니오.** 승자만 남은 코인 × `M_n`(원작식 "합에 지면 못 때린다", DPS는 §2.5로 중립) |
| Q2 | 피격 SP 페널티를 코인당 −2 → 행동당 −1로 바꿀까? | **예.** 바꾸지 않으면 합으로 쌓인 SP가 피격으로 즉시 소멸해 요청 효과가 보이지 않음 |
| Q3 | 사건·권능의 "합 승리/패배 시" 효과(`clash_win_team_sp/mana`, `clash_loss_half_power`)를 경합 합에도 적용? | **중합만.** 검계 골단(합 패배 반격)은 경합 합에도 적용하되 기존 6 s 쿨 유지 |
| Q4 | 거리 2 견제 교전(REACH, 탄/창끝 합)을 켤까? | **켬**(미터 0.25). 거리 ≥3은 교전 없음 — 원거리는 합 SP 대신 안전한 위치를 얻는다 |
