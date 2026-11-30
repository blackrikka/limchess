# 키워드 · 시너지 설계서 (KEYWORD_DESIGN v1)

대상: Godot 4.3 / GDScript, `limchess` (림버스 체스: 거울 굴절 반). 이 문서는 **설계만** 다룬다. 구현은 §10의 작업 패키지(WP-A~F)로 나눠 진행한다.
근거: 기획서 v1.1 §2·§4·§4.1·§4.2, `docs/MVP_CONTRACT.md`, 현재 코드(2026-11-30 HEAD `22317bc` + 다른 에이전트의 미커밋 WIP: `status_component.gd`, `synergy_effects.gd`, `skill_table.gd`, `unit_table.gd`, `data_registry.gd`).
표기: 시너지 단계는 **T1/T2/T3 = 서로 다른 유닛 2/4/6명**(테마는 T1/T2 = 2/3명). `p` = potency(위력), `c` = count(횟수).

---

## 0. 현재 코드 진단 (설계 전제)

### 0.1 전투 한 틱의 흐름 (현재)
| 단계 | 위치 | 내용 |
|---|---|---|
| 1 | `BattleBoard.step(delta)` | 합(Clash) 진행 중이면 `clash.process_clash`만 수행(전장 정지). 아니면 `dt = delta*speed_scale`, 각 유닛 `tick(dt)`, `_check_end()`(전멸/60초) |
| 2 | `Unit.tick` | `atk_cd`·`retarget_t`·`flash` 감소 → `status.tick(dt)`(화상 타이머) → FSM `update` |
| 3 | `AttackState` | `atk_cd = 1.0/atk_speed_mult`, 마나 +10, 첫 프레임 `on_action()`(출혈 자가피해), 코인 `coin_count`회 `strike(…, basic=true)`. 첫 코인 적중 시 대상 마나 +5 |
| 4 | `SkillState` | 마나 100에서 진입(마나 0), `consume_charge()` 성공 시 ×1.4, `skill_cast_requested` → 합 판정, 코인마다 `strike` |
| 5 | `Unit.strike` | `coin_damage = (base + heads*coin_power) * ATK/50 * power`, 앞면이면 `crit_pct` 확률 ×1.5 → `take_damage` → **코인마다** `_apply_keyword` |
| 6 | `Unit.take_damage` | HP 감소, `stagger += amount`, **SP −2(모든 피해)**, 팝업(CRIMSON), 누적이 `stagger_thresholds[idx]*max_hp`(기본 0.5) 이상이면 경직 1.2초, `idx+1` |
| 7 | `ClashManager` | 대상 마나 ≥75% & 서로 마주봄 → 0.6초, `Σ(base + heads*coin)` 비교(배율 무시), 승자 SP+15·미리 굴린 코인으로 스킬, 패자 넉백·마나 35% |

### 0.2 기준 DPS (1성, SP 0, 앞면 50%, 평타 1회/초, 스킬 ≈9.3초 주기)
| 코스트 | HP | ATK | 평타 기대 피해 | 스킬2 기대 피해 | DPS | 1:1 TTK |
|---|---|---|---|---|---|---|
| 1 | 500 | 45 | 13.5 | 32.4 | 15.5 | 32초 |
| 2 | 700 | 60 | 18.0 | 39.6 | 20.3 | 34초 |
| 3 | 950 | 80 | 27.2 | 57.6 | 30.5 | 31초 |
| 4 | 1300 | 105 | 42.0 | 85.0 | 46.6 | 28초 |
4코 조합(1+2+3+4) 팀 직접 DPS ≈ **113**, 팀 HP 3450 → 대등한 4v4 전투 ≈ 30~38초(이동·재타겟 포함). 제한 시간 60초.

### 0.3 발견된 문제 (반드시 고칠 것)
| # | 문제 | 영향 | 해결(이 문서) |
|---|---|---|---|
| P1 | 화상/출혈 potency가 **코인마다** 누적, 상한 99 | 10초 뒤 화상 20/초 → 2차 함수적 폭증, 평타 DPS의 수 배 | 키워드별 상한(§1.2) + 발동 규칙 `kw_trigger`(§1.4) |
| P2 | 상태 피해도 `take_damage`에서 **SP −2**, 경직 100% 누적 | 화상 틱이 의도치 않은 침잠 효과 | `info.no_sp`, `stagger_mult 0.5`(§1.5) |
| P3 | 상태 피해가 성급과 무관(고정) | 3성 대상에 무력 / 1성 대상에 과강 | 부여자 성급 배율 `scale` = [1.0, 1.5, 2.0] |
| P4 | 합 승리 경로(`pending_skill`)는 **충전 소모·배율 미적용** | 합 이기면 오히려 손해 | `compute_power(consume=true)`를 합 시작 시 계산(§2.7) |
| P5 | `stagger_thresholds=[0.5]` → **유닛당 전투 1회만** 경직 | 진동의 정체성(흐트러짐) 불가 | 별도 `tremor_gauge` + 4초 면역(§2.3) |
| P6 | WIP의 `SynergyEffects.kw_bonus`(static 배열), 진동 5스택 자동 폭발, 파열은 키워드 타격에서만 발동 | 팀 상태가 전역 static, 파열 정체성 불일치 | `TeamSynergy` 컨텍스트 객체로 대체(§10) |
| P7 | 플레이어 로스터에서 RUPTURE/TREMOR/SINKING은 각 1명, POISE 0명 | T1(2명)조차 도달 불가 | 엔진은 지금 구현, 유닛은 이연(§4, 질문 Q1) |
| P8 | LCB 유닛 4종(뫼르소·돈키호테·히스클리프·LCB 그레고르) | LCB 6 도달 불가 | LCB 6은 데이터만, 효과는 구현(§5) |

---

## 1. 공통 상태 모델

### 1.1 상태 항목 (StatusComponent 내부)
`entries[kw] = {"p": int, "c": int, "scale": float, "src": Unit|null}`
- 공격형(BURN·BLEED·TREMOR·RUPTURE·SINKING)은 **대상**에, 자기형(POISE·CHARGE)은 **시전자**에 쌓인다.
- `scale` = 부여자들 중 최대 `STAR_KW_SCALE[star-1]` (= 1.0 / 1.5 / 2.0). 상태 피해 = `p × UNIT[kw] × scale × tier_mult × boss_mult`.
- `src` = 마지막 부여자(피해 기록·처치 판정용, `is_instance_valid` 확인).
- 공격형 상태의 시너지 파라미터는 **상대 팀 컨텍스트**(`status.foe_ctx`)에서, 자기형은 `status.own_ctx`에서 읽는다(아군 오사 없음 → 대상의 공격형 상태는 항상 상대 팀이 건 것).
- `p` 또는 `c`가 0 이하가 되면 항목 삭제(CHARGE는 `c` 미사용, `p`=스택).

### 1.2 키워드 상수표 (`KeywordRules`, 단일 출처)
| 상수 | BURN 화상 | BLEED 출혈 | TREMOR 진동 | RUPTURE 파열 | SINKING 침잠 | POISE 호흡 | CHARGE 충전 |
|---|---|---|---|---|---|---|---|
| `P_CAP` 기본 | 10 | 10 | 15 | 8 | 8 | 10 | 10 |
| `C_CAP` | 10 | 10 | 10 | 12 | 10 | 10 | — |
| `UNIT` (p당 피해) | 1.0 / 틱 | 1.2 / 발동 | 1.5 (폭발 HP) | 0.5 / 코인 | 1.0 (우울) | — | — |
| 발동 시점 | 1.0초 주기 틱 | 보유자 행동(평타 1, 스킬 코인 수) | 진동 폭발 이벤트 | 받는 **코인** 마다 | 받는 **행동** 마다 | 보유자 치명타 | 보유자 스킬 |
| `c` 소모 | 틱당 1 | 발동당 1 | 폭발당 1 | 받는 행동당 1 | 발동당 1 | 치명타당 1 | 스택 소모 |
| 대상 | 적 | 적 | 적 | 적 | 적 | 자신 | 자신 |
| 칩 텍스트 / 색 | `화` `#ff7a1a` | `출` `#c1121f` | `진` `#d9a441` | `파` `#3ccfcf` | `침` `#3f6fd6` | `호` `#a8e0ff` | `충` `#f2c200` |
공통: `STAR_KW_SCALE = [1.0, 1.5, 2.0]`, `BOSS_STATUS_MULT = 0.5`(id가 `boss_`로 시작: 상태 피해·진동 게이지·침잠 SP 감소 절반, 기절 시간 절반).

### 1.3 칩 · 팝업 (UI 규칙, 파티클 없음)
| 요소 | 규칙 |
|---|---|
| 칩 | HP바 아래 한 줄, 칩당 폭 30px, 최대 4개(넘치면 `+N`). 텍스트 `"화 7·4"`(p·c), CHARGE는 `"충 12"`, POISE `"호 5·3"`. 배경 검정 70%, 글자 키워드 색 |
| 팝업 | 상태 피해는 키워드 색 숫자 + 접두: `화상 7`, `출혈 9`, `파열 4`, `우울 8`, `진동 폭발 18`. 이벤트: `흐트러짐!`(금색), `치명!`(하늘색, 크기 +2), `충전 소모`(금색), `혈찬`(초록), `연회`(붉은색) |
| 힌트 | 진동 게이지 ≥70%면 유닛 하단에 금색 얇은 막대, 침잠 우울 구간(SP ≤ 임계)이면 SP 원을 남색으로 칠함, 보호막은 HP바 위 흰색 덧칠 |

### 1.4 키워드 부여 규칙 (`SkillData.kw_trigger`)
| 값 | 이름 | 의미 | 기본 용도 |
|---|---|---|---|
| 0 | `EVERY` | 모든 적중 코인마다 부여 | 마나 스킬(s2/s3/u4) |
| 1 | `HEADS` | 앞면 코인만 부여 | 평타(s1) — SP가 높을수록 키워드가 잘 쌓임 |
| 2 | `LAST` | 행동당 1회, 마지막 코인에 부여 | 자기형(CHARGE/POISE) |
`SkillData.burst: bool` = 마지막 코인 적중 후 대상에게 **진동 폭발**. `SkillData.surge: bool` = 침잠 T3 `침잠 쇄도` 대상 스킬(데이터로 끄고 켬, 기본 SINKING 유닛 s2/s3/u4 = true).

### 1.5 코인 1개 처리 순서 (`Unit.strike`, 고정)
1. `heads` 결정(호출자). **대상이 경직/기절 상태면 heads = true**(교차 X2).
2. `power = compute_power(skill, tgt, basic, consume=false)` — W사 배율, 충전(스킬 진입 시 이미 반영), 붉은 연회, 경직 대상 취약 ×1.25, 진동 T3 파쇄 ×1.30.
3. 치명타: `chance = (heads ? crit_pct : 0) + status.crit_bonus_pct()` (+파열 T3 쾌감이면 100). 성공 시 ×`own_ctx.crit_mult()`(1.5), `status.on_crit()`.
4. `tgt.take_damage(dmg, self, {"coin": true, "crit": crit})` → 보호막 → HP → SP −2 → 경직 누적 100%.
5. 대상 생존 시 `tgt.status.on_coin_received(self, action_seq)` → **파열 발동 → 침잠 발동**(같은 행동의 첫 코인에서만 c 소모).
6. `_apply_keyword(tgt, skill, heads, is_last)` — `kw_trigger` 규칙 + 시너지 부가 부여(화상 T1 +1p 등).
7. `is_last and skill.burst` → `tgt.status.tremor_burst(self)`. `is_last and skill.surge and foe T3 SINKING` → `sinking_surge(self)`.
8. 크로스 효과(§3) 훅.

상태 피해 호출 형식: `unit.take_damage(dmg, null, {"kw": kw, "credit": src, "stagger_mult": 0.5, "no_sp": true})`. 상태 피해는 SP를 깎지 않는다(침잠 제외 — 침잠은 `add_sp`로 직접).

---

## 2. 키워드별 설계

### 2.1 화상 BURN — "시간이 태운다"
| 항목 | 규칙 |
|---|---|
| 의미 | 대상에 p·c. `foe_ctx.burn_interval()`초마다 `p×1.0×scale` 피해, c −1. c=0이면 소멸(p도 사라짐) |
| 상한 | p 10(T1 12, T2·T3 15), c 10 |
| 상호작용 | 경직·합과 무관하게 틱(합 중에는 전장 정지로 틱도 정지). SP 영향 없음. 피해 경직 누적 50% |
| 타이머 | 첫 부여 시 타이머 0부터. 재부여는 타이머 리셋 안 함 |
| 처치 | 화상 틱으로 죽으면 `killer = src`(SP+10 지급) |
| 시너지 | **T1(2):** 화상 부여 시 p +1, p상한 12 · **T2(4):** 틱 주기 1.0 → 0.5초, p상한 15, 부여 시 c +1 · **T3(6):** `잿불 전이` — 화상 보유 적이 죽으면 다음 틱에 인접(체비셰프 1) 적에게 `min(p×c×0.5×scale, 120×scale)` 피해 + 화상 `ceil(p/2)`·c3 부여. 시체당 1회 |
| 실패/악용 | 연쇄 폭발 무한 재귀 → `board.queue_effect`로 다음 step에 처리, 죽은 유닛만 폭발(유닛 수 ≤16이 상한). p/c 상한으로 2차 증가 차단 |

### 2.2 출혈 BLEED — "움직이면 피를 쏟는다"
| 항목 | 규칙 |
|---|---|
| 의미 | 보유자가 **행동할 때** `p×1.2×scale×tier_mult` 자가 피해, c −1. 평타 = 1회 발동, 스킬 = 코인 수만큼 발동(행동 시작 시 일괄) |
| 상한 | p 10(T2·T3 15), c 10 |
| 상호작용 | 경직/기절/이동 중에는 발동 없음 → 진동과 반시너지(의도된 선택지). 합 승자는 스킬 시작 시 발동, 합 패자는 스킬 취소이므로 발동 없음 |
| 처치 | 자가 피해 사망 시 `killer = src` |
| 시너지 | **T1(2):** 출혈 피해 ×1.25 · **T2(4):** p상한 15, 출혈 피해의 20%만큼 출혈을 건 팀의 최저 HP 비율 아군 회복 · **T3(6):** `붉은 연회` — 출혈 유닛의 스킬 위력 ×1.35(출혈 대상 공격 시), 출혈 c 소모가 발동 2회당 1회 |
| 실패/악용 | 다코인 스킬 3~5회 발동이 한 번에 몰림 → 스킬 코인 발동은 `p×UNIT×coins`를 **단일 팝업**으로 합산, c는 코인 수만큼 소모(연회 시 절반, 올림) |

### 2.3 진동 TREMOR — "쌓고, 터뜨리고, 무너뜨린다"
| 항목 | 규칙 |
|---|---|
| 의미 | 대상에 p·c만 쌓임(지속 피해 없음). **진동 폭발** 발생 시: HP 피해 `p×1.5×scale`, `tremor_gauge += p × gauge_per_p`(기본 3%·T1 4%), c −1. p는 유지(원작처럼 c가 '폭발 가능 횟수') |
| 폭발 원인 | ① `burst=true` 스킬의 마지막 코인 ② T1+: 진동 유닛의 평타 3회째마다(유닛별 카운터) ③ 크로스: 충전 소모 스킬이 진동 대상 적중(§3) |
| 흐트러짐 | `tremor_gauge ≥ 1.0` → `stun(1.2)`, 게이지 0. 기존 HP 경직(`stagger_thresholds`)과 **별개**이며 둘 다 `stun_immune_t = 4.0`초 면역 공유(기절 중·면역 중 게이지는 최대 0.99에서 정지) |
| 상한 | p 15, c 10 |
| 시너지 | **T1(2):** 게이지 3% → 4%/p, 평타 3회째마다 폭발 · **T2(4):** 폭발 시 대상 주변 1칸 적에게 HP 피해 50% + 진동 p+1·c+1(이 부여는 폭발을 일으키지 않음) · **T3(6):** 폭발 적중 시 즉시 `stun(1.2)`(면역 규칙 동일) + `파쇄`: 3초간 받는 피해 ×1.30 |
| 실패/악용 | 기절 고정(stun-lock) → 공용 4초 면역. 광역 폭발 연쇄 → 광역 부여는 폭발 불가 플래그. 보스는 게이지 절반 |

### 2.4 파열 RUPTURE — "맞을수록 찢어진다"
| 항목 | 규칙 |
|---|---|
| 의미 | 대상이 **코인에 맞을 때마다** 추가 `p×0.5×scale` 피해(누구의 코인이든). c는 **공격 행동당 1** 소모(같은 `action_seq`의 2번째 코인부터는 소모 없음) |
| 상한 | p 8(T1 10, T3 15), c 12 |
| 상호작용 | 상태 피해(화상 틱·출혈)는 파열을 발동하지 않음(코인만). 합 자체는 발동 없음, 합 승자 스킬 코인은 발동 |
| 시너지 | **T1(2):** p상한 10, 부여 시 c +1 · **T2(4):** 35% 확률로 c 미소모 · **T3(6):** p상한 15, `쾌감` — 파열 p ≥ 10인 대상에게 들어가는 코인은 확정 치명타 |
| 실패/악용 | 다수 공격자 집중 시 폭딜 → 행동당 c 소모 + p 8 상한. 1코 유닛이 팀 피해를 증폭하므로 LCB 그레고르 s1은 `HEADS`로 제한 |

### 2.5 침잠 SINKING — "정신을 가라앉힌다"
| 항목 | 규칙 |
|---|---|
| 의미 | 대상이 **공격 행동에 맞을 때마다**(행동당 1회) 발동, c −1: SP > 임계면 `SP −= ceil(p/2)`, 마나 −2. SP ≤ 임계면 대신 `우울` 피해 `p×1.0×scale×tier_mult` |
| 임계 | 기본 SP −45(바닥), T1부터 −30 |
| 상한 | p 8, c 10 |
| 상호작용 | SP가 낮을수록 앞면 확률 `clamp(50+SP,5,95)`가 떨어져 피해·키워드 부여(HEADS)·합 승률 모두 하락. SP 회복 경로(처치 +10, 합 승리 +15)는 그대로 |
| 시너지 | **T1(2):** 임계 −30, 마나 감소 2 → 4 · **T2(4):** 우울 피해 ×1.5 · **T3(6):** `침잠 쇄도` — 침잠 유닛의 `surge` 스킬 마지막 코인: `p×c×1.0×scale` 피해 후 침잠 제거 |
| 실패/악용 | 적 침잠이 플레이어 SP를 바닥으로 → 합 전패 스노볼. 대응: 1층 적은 침잠 T1까지만(§7), 사건 `start_team_sp` 보상이 카운터 |

### 2.6 호흡 POISE — "숨을 고르고 급소를 찌른다"
| 항목 | 규칙 |
|---|---|
| 의미 | 자신에게 p·c. **모든 코인**(앞면 무관) 치명 확률 `+4%×p`. 치명 시 c −1. 치명 배율 ×1.5 |
| 획득 | 호흡 유닛 스킬의 자기 부여(`kw_trigger`: s1 `HEADS`, 스킬 `LAST`) |
| 상한 | p 10(=40%), T3 20, c 10 |
| 상호작용 | 기프트 `crit_pct`는 앞면 코인에만(기존 유지) + 호흡과 합산. 합 계산에는 미반영 |
| 시너지 | **T1(2):** 호흡 획득 시 p +1 · **T2(4):** 치명 시 3초간 공속 +5%(최대 4중첩) · **T3(6):** `명경지수` — p상한 20, 치명 확률 100% 초과분 1%당 치명 피해 +1% |
| 실패/악용 | 공속 중첩 → 4중첩 상한, 지속시간 갱신형 |

### 2.7 충전 CHARGE — "모아서 한 번에"
| 항목 | 규칙 |
|---|---|
| 의미 | 자신에게 스택 p. 스킬 시전 시 `consume_charge(cap)`로 **최대 상한만큼 전부** 소모, 위력 `×(1 + k×소모량)` (k 기본 0.03 → 10 소모 ×1.30) |
| 획득 | 평타 `LAST` +3, 스킬은 획득 없음(소모 전용) |
| 상한 | 10(T3 20) |
| 합 | 합 시작 시 양쪽 `compute_power(consume=false)`를 합계에 곱하고, 승자만 `resolve`에서 실제 소모 → `pending_skill.power`에 반영(P4 수정) |
| 시너지 | **T1(2):** k 0.04(10 소모 ×1.40), 개막 충전 5 · **T2(4):** 소모 시 최대 HP 12% 보호막(5초, 중첩 없이 큰 값으로 갱신), 충전 유닛 마나 획득 ×1.2 · **T3(6):** 개막 충전 10, 상한 20(20 소모 ×1.80) |
| 실패/악용 | 보호막 누적 → 비중첩. 충전은 스킬 주기마다 항상 가득 차므로 본질적으로 "스킬 강화"; 차별점은 T2 보호막·마나 가속 |

---

## 3. 크로스 키워드 상호작용 (4개, 작고 테스트 가능)
| ID | 이름 | 조건 → 효과 | 구현 위치 |
|---|---|---|---|
| X1 | 균열한 심연 (침잠×파열) | 대상 SP ≤ 침잠 임계(−45, T1+ −30)일 때 파열 발동 피해 ×1.5 | `StatusComponent.on_coin_received` |
| X2 | 무너진 자세 (진동×흐트러짐) | 경직·기절 중인 대상에게 쓰는 코인은 전부 앞면, 받는 피해 ×1.25(경직 취약, 기존에 없던 규칙) | `Unit.strike` / `compute_power` |
| X3 | 급소의 피 (호흡×출혈) | 치명타가 출혈 보유 대상에 적중하면 출혈 c +1(상한 내) | `Unit.strike` 3단계 |
| X4 | 과전류 (충전×진동) | 충전을 10 이상 소모한 스킬의 마지막 코인이 진동 보유 대상에 적중하면 진동 폭발 | `Unit.strike` 7단계 |
화상은 단독 완성형으로 두고 크로스 없음(복잡도 제한).

---

## 4. 테마 시너지 (2/3)
| 테마 | 키워드 | T1 (2명) | T2 (3명) | 현재 로스터 | 지금/이연 |
|---|---|---|---|---|---|
| LIU 리우 협회 | 화상 | 리우 유닛 인접(체비셰프 1) 아군 ATK +10%(중복 없음) | +20%, 인접 아군 평타 앞면 코인이 화상 p1·c1 부여 | liu_gregor/ishmael/roja (3) | **지금** |
| LAMANCHALAND 라 만차랜드 | 출혈 | 출혈 보유 적 사망 시 아군 전체 마나 +15 | +30, `혈찬`: 적이 받은 출혈 피해의 25%로 라 만차 아군 중 HP 비율 최저 회복 | otis_barber/gregor_priest/roja_princess (3) | **지금** |
| WSHIP W사 | 충전 | 스킬 위력 ×1.15 | ×1.30, 처치 시 적 후열(아군 기준 가장 먼 x) 인접 빈칸으로 순간이동 + 충전 5(유닛당 3초 쿨) | w_faust/ryoshu/donquixote (3) | **지금** |
| ZWEI 츠바이 | 진동 | 개막 보호막 최대 HP 15%, 도발: 거리 2 이내 적은 츠바이 유닛을 우선 타겟(거리 차 ≤1일 때) | 보호막 25%, HP 40% 미만 첫 진입 시 보호막 15% 재부여 | zwei_gregor (1) | 엔진 지금, 발동은 2번째 츠바이 추가 후 |
| WUTHERING 워더링하이츠 | 침잠 | 적 전체 개막 SP −10, 워더링 아군의 처치 시 적 전체 SP −5·마나 −10 | −20 / SP −10·마나 −15 | edgar_heir_gregor (1) | 엔진 지금, 발동 이연 |
| HEUKSU 흑수 | 파열 | 흑수 이동 속도 +30%, 2칸 이상 이동 후 첫 타격에 파열 p+1·c+2 | 평타 코인 +1 | 0 | 전체 이연(데이터만) |
| GEOMGYE 검계 | 호흡 | `골단`: 합 패배 또는 HP 35% 첫 진입 시 즉시 평타 1회(전부 앞면·확정 치명), 6초 쿨 | 골단 발동 시 호흡 p4·c4 | 0 | 전체 이연(데이터만) |
기존 `synergy_table.gd` 설명 문구(리우/라 만차/W사)는 위와 일치하도록 갱신(WP-D).

---

## 5. LCB 시너지 · 단테의 시계 공명

### 5.1 LCB (2/4/6) — 경제 전용
| 단계 | 라운드 종료 엔케팔린 | 무료 리롤 | 비고 |
|---|---|---|---|
| T1 (2) | +1 | — | 현행 유지 |
| T2 (4) | +2 | +1 (기본 +1과 별도) | 현재 로스터로 도달 가능(뫼르소·돈키호테·히스클리프·LCB 그레고르) |
| T3 (6) | +4 | +1 | 지금은 도달 불가(LCB 7종 중 4종) — 코드만 |
변경 위치: `GameState._synergy_income_bonus()`(반환 1/2/4), `end_round_income()`에서 `free_rerolls += 1 + lcb_reroll`, 반환 Dictionary에 `"lcb_reroll": int` 키 추가(`total`은 엔케팔린만, 기존 키 유지 → `main.gd` 수입 패널 호환). 스모크 테스트의 "무료 리롤 +1" 검사는 LCB<4 보드에서만 유효 → WP-F에서 조건 보강.

### 5.2 히든 시너지 `DANTE_CLOCK` (단테의 시계 공명)
| 단계 | 조건 | 효과(전투 시작, 해당 팀 전원) |
|---|---|---|
| T1 | 서로 다른 `sinner_id`(≥0) 6명 | HP +8%, ATK +8%, 개막 SP +5 |
| T2 | 9명 | HP +15%, ATK +15%, 개막 SP +15, 개막 마나 +20 |
- 카운트: 보드 위 고유 `sinner_id` 수(적 전용 그레고르는 `sinner_id = -1`이라 제외). 현재 로스터 수감자 9명(뫼르소·돈키호테·히스클리프·그레고르·이스마엘·로쟈·오티스·파우스트·료슈) → 버스 9레벨에서 T2 도달 가능.
- `SynergyData.kind = 3`(히든), 임계 `[6, 9]`. HUD는 count ≥ 4일 때부터 `??? 시계 공명 (4/6)`으로 노출, 활성 시 이름 공개.

---

## 6. 데이터 제안 (skill_table / unit_table)

### 6.1 키워드 프로필 (s1 / s2 / s3 / u4) — `[p, c, kw_trigger]`
| 프로필 | s1 (평타) | s2 (★1 스킬) | s3 (★2+ 스킬) | u4 | 기타 |
|---|---|---|---|---|---|
| BURN | 1,2,HEADS | 1,1,EVERY | 2,1,EVERY | 2,2,EVERY | — |
| BLEED | 1,2,HEADS | 1,1,EVERY | 2,1,EVERY | 2,2,EVERY | — |
| RUPTURE | 1,2,HEADS | 1,1,EVERY | 2,2,EVERY | 3,2,EVERY | — |
| TREMOR | 1,1,HEADS | 2,1,EVERY | 2,1,EVERY | 3,2,EVERY | s2/s3/u4 `burst=true` |
| SINKING | 1,2,HEADS | 1,1,EVERY | 2,1,EVERY | 2,2,EVERY | s2/s3/u4 `surge=true` |
| POISE (자신) | 1,1,HEADS | 3,2,LAST | 4,3,LAST | 5,4,LAST | — |
| CHARGE (자신) | 3,0,LAST | 0,0,LAST | 0,0,LAST | 0,0,LAST | 스킬은 소모 전용 |
(WIP의 RUPTURE `[2,3,3,4]/[1,1,2,2]`, TREMOR `[2,3,4,5]`, SINKING `[3,4,5,6]/c0`, CHARGE `[2,3,4,5]` 코인당 부여는 위 표로 교체.)

### 6.2 플레이어 유닛별 오버라이드 (코인 수치는 현행 티어 표 유지)
| unit_id | 코 | 키워드 / 테마 | 오버라이드 | 의도 |
|---|---|---|---|---|
| lcb_meursault | 1 | BURN / — | 없음 | 기본 화상 |
| liu_gregor | 2 | BURN / LIU | s1 p1 c3 | 화상 지속 담당 |
| liu_ishmael | 3 | BURN / LIU | s2 2,1,EVERY | 사거리 2 연타 |
| liu_roja | 4 | BURN / LIU | s3 3,1,EVERY | 상한 빨리 채우는 마무리 |
| lcb_donquixote | 1 | BLEED / — | 없음 | |
| otis_barber | 2 | BLEED / LAMANCHALAND | s1 p1 c3 | 횟수형 |
| gregor_priest | 3 | BLEED / LAMANCHALAND | s3 2,2,EVERY | 위력형 |
| roja_princess | 4 | BLEED / LAMANCHALAND | s3 3,2,EVERY | |
| lcb_heathcliff | 1 | CHARGE / — | 없음 | (기획서는 진동 — 질문 Q2) |
| w_faust / w_ryoshu / w_donquixote | 2/3/4 | CHARGE / WSHIP | w_donquixote s1 4,0,LAST | |
| lcb_gregor | 1 | RUPTURE / — | 없음 (HP500/ATK45, 속도 1.8) | 팀 증폭기 |
| zwei_gregor | 3 | TREMOR / ZWEI | HP1100/ATK72, `stagger_thresholds [0.6]` 유지 | 전열 탱커+흐트러짐 |
| edgar_heir_gregor | 4 | SINKING / WUTHERING | 사거리 2 | SP 억제 캐리 |

### 6.3 적 전용 그레고르 12종 (상점 제외, `sinner_id=-1`)
| unit_id | 등급 | 키워드 (WIP → 제안) | 프로필 비고 |
|---|---|---|---|
| monster_g_chief_gregor | 일반 1코 | NONE → **RUPTURE** | s1만 부여(HEADS p1 c2) |
| monster_ryogopa_assistant_gregor | 일반 1코 | NONE → **POISE** | 호흡 유일 운반자(엔진 검증용) |
| monster_rose_spanner_fixer_gregor | 일반 1코 | NONE → **CHARGE** | |
| monster_firefist_survivor_gregor | 일반 2코 | BURN (유지) | |
| monster_twin_hook_pirate_vice_gregor | 일반 2코 | BLEED (유지) | |
| monster_heukunhoe_vice_gregor | 일반 2코 | NONE → **BLEED** | |
| monster_tarae_nest_b2f_gregor | 일반 2코 | NONE → **SINKING** | 1층에선 침잠 T1 상한(§7) |
| monster_lce_ego_aedd_gregor | 엘리트 3코 | BURN (유지) | |
| monster_heuksu_sa_gregor | 엘리트 3코 | BLEED (유지) | |
| monster_night_awl_capitano_gregor | 엘리트 3코 | CHARGE (유지) | |
| monster_dawn_office_head_gregor | 엘리트 3코 | RUPTURE (유지) | |
| monster_lobotomy_lamp_ego_gregor | 엘리트 3코 | TREMOR (유지) | s2 `burst` |
적 팀도 같은 규칙으로 시너지를 계산한다(같은 키워드 적 2종 = T1). "원작 근사" 배정이며 원작 키워드와 다를 수 있음.

---

## 7. 적 대응 · 실패 사례 종합
| 위험 | 시나리오 | 대책 | 검증 |
|---|---|---|---|
| 2차 함수 폭증 | 코인당 p 누적(P1) | p/c 상한, s1 HEADS | 테스트: 30초 동안 어떤 p도 상한 초과 없음 |
| 무한 루프 | 화상 T3 연쇄, 진동 T2 광역 | `queue_effect` 지연 처리, 광역 부여는 폭발 불가, 시체 1회 | 8적 밀집 + 화상 T3 강제: 폭발 수 ≤ 사망 수 |
| 재진입 | 상태 피해 → 사망 → 사망 훅 → 상태 부여 | `StatusComponent._in_proc` 가드, 사망 훅은 큐로 | 에러 0 |
| 기절 고정 | 진동 T3 + 자동 폭발 | 공용 `stun_immune_t` 4초 | 대상별 기절 횟수 ≤ elapsed/5.2 + 1 |
| 3성 폭딜 | 3성 상태 피해 | `scale` 최대 2.0 (스탯 3.2배 대비 낮음) | S5: 3성에서 상태 비중 ≤ 25% |
| SP 바닥 스노볼 | 적 침잠이 플레이어 SP −45 | 1층 적 키워드 T1 상한, 보스 침잠 없음 | 봇 런 승률 변화 ±15%p |
| 보스 녹이기 | 화상·출혈로 4000HP 보스 | `BOSS_STATUS_MULT 0.5` | 보스전 상태 비중 ≤ 30% |
| 시간 초과 판정 | 상태 피해가 60초 판정 왜곡 | 판정은 남은 HP 합 그대로(상태 피해도 HP) — 허용 | 대등전 타임아웃 < 5% |
| 출혈 무효 | 상대가 행동 안 함(경직) | 의도된 반시너지 — 진동과 같이 쓰지 않도록 툴팁 명시 | — |
| 보호막 누적 | 충전 T2 + 츠바이 | 보호막은 비중첩(큰 값·긴 시간으로 갱신), 최대 HP 25% 상한 | 단위 테스트 |
적 대응 규칙(EnemyBuilder는 이 문서 범위 밖이지만 권장): 층 1의 적 팀 키워드 단계는 `min(tier, 1)`로 고정 → `modifiers["enemy_kw_tier_cap"] = 1` 키로 WP-C가 지원.

---

## 8. 파워 예산 · 검산표

### 8.1 목표
| 지표 | 목표 |
|---|---|
| 대등 4v4(시너지 없음) 평균 전투 시간 | 25~40초, 타임아웃 < 5% |
| 키워드 T1 팀 | 팀 총피해 +8~15% |
| 키워드 T2 팀 | 팀 총피해 +25~35%(테마 T2 포함 +35~45%), 전투 시간 −20% |
| 키워드 T3 팀 | +50~65%(도달 난도 보상) |
| 단일 키워드 유닛, 시너지 없음 | 자기 피해의 15~30%가 상태 피해 |

### 8.2 검산표 (모델 추정: 4명 조합, 1성, 동시에 평균 2명 대상 피격, 가동률 0.8×램프 0.8 = 0.64)
| 조합 | 직접 DPS | 상태 DPS (시너지 끔) | 상태 비중 (끔) | 상태 DPS (켬) | 상태 비중 (켬) | 테마 추가 | 총피해 증가 |
|---|---|---|---|---|---|---|---|
| 화상 4 (뫼르소+리우3) | 113 | 2×10×0.64 = 12.8 | 10% | 2×(15/0.5)×0.64 = 38.4 | 25% | 리우3 ATK+20%(직접 ≈+8%) | ≈ **+28%** |
| 출혈 4 (돈키호테+라만차3) | 113 | 2×10×1.2×1.1×0.64 = 16.9 | 13% | 2×15×1.2×1.25×1.1×0.64 = 31.7 | 22% | 처치 마나+30, 회복 ≈6/초 | ≈ **+20% 피해 + 생존** |
| 충전 4 (히스클리프+W3) | 113 | 스킬 ×1.30 | — | 스킬 ×1.40, 빈도 ×1.2, 보호막 12% | — | W3 스킬 ×1.30 | ≈ **+22% + 보호막** |
| 진동 2 (가정) | 113 | 기절 거의 없음 | — | 대상당 ≈10초마다 1.2초 기절 + 취약 ×1.25 | — | — | ≈ **+12%** |
| 3성 화상 4 | 362 | 2×10×2.0×0.64 = 25.6 | 7% | 2×30×2.0×0.64 = 76.8 | 18% | — | 상태 비중 하락(의도) |
수치는 구현 직후 §9 결정적 결투로 실측하여 이 표를 갱신한다(허용 오차: 비중 ±8%p).

---

## 9. 밸런스 검증 계획

### 9.1 결정적 결투 하네스 (`scripts/dev/keyword_duel.gd/.tscn`, WP-F)
- `run_duel(team_a: Array, team_b: Array, mods: Dictionary, seed_v: int) -> Dictionary` → `{"won": bool, "elapsed": float, "timeout": bool, "dmg": board.damage_report()}`. `seed(seed_v)` 후 `BattleBoard.start`, `step(1.0/30.0)` 반복(렌더 없음), 최대 2400틱.
- 셀 배치 고정: 아군 `(2,0)(2,1)(2,2)(1,1)`, 적 `(5,0)(5,1)(5,2)(6,1)`.
- 시너지 제어 키(WP-C 구현): `mods["synergy_disable"] = true`(양 팀 중립), `mods["synergy_force"] = {0: {"kw": {Enums.Keyword.BURN: 2}, "theme": {}}, 1: "none"}`.
- 시드 100개 × 시나리오. 출력: 승률, 평균/표준편차 전투 시간, 키워드별 피해 비중, 대상별 최대 기절 횟수, p/c 최대치.

| 시나리오 | 팀 A | 팀 B (REF) | 단언 |
|---|---|---|---|
| S0 대등 | REF_W(히스클리프+W3, 시너지 끔) | REF_W 동일 | 승률 40~60%, 시간 25~40초, 타임아웃 < 5% |
| S1 화상4 | 뫼르소+리우3 | REF_W(끔) | 켬 승률 − 끔 승률 ∈ [+15, +40]%p, 화상 비중 켬 20~35% / 끔 6~18% |
| S2 출혈4 | 돈키호테+라만차3 | REF_W(끔) | Δ승률 ∈ [+12, +35]%p, 출혈 비중 켬 15~30% |
| S3 충전4 | 히스클리프+W3 | REF_B(화상4, 끔) | Δ승률 ∈ [+10, +35]%p |
| S4 강제 단계 | lcb_gregor, zwei_gregor, edgar_heir_gregor, liu_roja + `synergy_force` RUPTURE/TREMOR/SINKING T1·T2 | REF_W(끔) | 크래시 0, 모든 p ≤ 해당 상한, 기절 간격 ≥ 4초, 우울 피해는 SP ≤ 임계일 때만 |
| S5 3성 | S1 팀 ★3 | REF_W ★3 | 화상 비중 ≤ 25%, 단일 틱 ≤ 대상 최대 HP 5% |
| S6 악용 | 화상 6 강제 + 적 8명(밀집) | — | 잿불 폭발 수 ≤ 사망 수, 에러 0, 60초 내 종료 |
| S7 보스 | S1 팀 ★2 | boss_nchromer + 졸개 2 | 보스가 받은 피해 중 상태 비중 ≤ 30% |
S0에서 REF가 50%를 벗어나면 단언 전에 시드 수를 늘리고, S1~S3은 **같은 시드 집합에서 켬/끔 차이**만 단언한다(절대 승률에 의존하지 않음).

### 9.2 자동 플레이 봇
- 기준선: 구현 전 `--runs=30 --seed=1` 결과(런 승률, 보스 승률, 유닛별 승률)를 기록.
- 구현 후 같은 명령: 런 승률 변화 ±15%p 이내, 봇 오류 0, 전투 미종료 0.
- 신규 플래그 `--synergy=off`(WP-F): `GameState.battle_modifiers["synergy_disable"]=true`로 매 전투 실행. `on` 런 승률이 `off`보다 5~25%p 높아야 함.
- `--verbose`로 전투별 시간 확인: 평균 전투 시간 20~40초.

---

## 10. 구현 계획 (Haiku 병렬 구현자용 작업 패키지)

### 10.0 공유 인터페이스 (모든 패키지가 이 서명 그대로 사용)

**`scripts/combat/keyword_rules.gd`** — `class_name KeywordRules extends RefCounted` (상수 + static 조회만)
```
const STAR_KW_SCALE := [1.0, 1.5, 2.0]
const BOSS_STATUS_MULT := 0.5
const STUN_IMMUNE := 4.0
const STUN_DURATION := 1.2
enum Trigger { EVERY = 0, HEADS = 1, LAST = 2 }
const P_CAP := {1: 10, 2: 10, 3: 15, 4: 8, 5: 8, 6: 10, 7: 10}   # Enums.Keyword 값 → 기본 상한
const C_CAP := {1: 10, 2: 10, 3: 10, 4: 12, 5: 10, 6: 10}
const UNIT := {1: 1.0, 2: 1.2, 3: 1.5, 4: 0.5, 5: 1.0}
const CHIP := {1: ["화", Color("#ff7a1a")], 2: ["출", Color("#c1121f")], 3: ["진", Color("#d9a441")],
               4: ["파", Color("#3ccfcf")], 5: ["침", Color("#3f6fd6")], 6: ["호", Color("#a8e0ff")], 7: ["충", Color("#f2c200")]}
const POPUP_LABEL := {1: "화상", 2: "출혈", 3: "진동 폭발", 4: "파열", 5: "우울"}
static func is_self_keyword(kw: int) -> bool        # POISE, CHARGE
static func is_boss(u) -> bool                      # u.data.unit_id.begins_with("boss_")
```

**`scripts/combat/team_synergy.gd`** — `class_name TeamSynergy extends RefCounted` (팀별 1개, 전투마다 새로 생성)
```
var team: int = 0
var kw_tier: Dictionary = {}      # Enums.Keyword → 0..3
var theme_tier: Dictionary = {}   # Enums.ThemeTag → 0..2
var lcb_tier: int = 0             # 0..3
var clock_tier: int = 0           # 0..2
var blood_feast: float = 0.0      # 라 만차 혈찬 누적(통계)
func kw(k: int) -> int
func theme(t: int) -> int
func p_cap(k: int) -> int              # §2 단계별 상한
func c_cap(k: int) -> int
func dmg_mult(k: int) -> float         # 출혈 T1 1.25, 침잠 T2 1.5, 그 외 1.0
func apply_bonus_p(k: int) -> int      # 화상 T1 +1, 호흡 T1 +1
func apply_bonus_c(k: int) -> int      # 화상 T2 +1, 파열 T1 +1
func burn_interval() -> float          # 1.0 / T2+ 0.5
func sink_threshold() -> int           # -45 / T1+ -30
func sink_mana_drain() -> float        # 2 / T1+ 4
func tremor_gauge_per_p() -> float     # 0.03 / T1+ 0.04
func rupture_keep_chance() -> float    # T2+ 0.35
func charge_k() -> float               # 0.03 / T1+ 0.04
func charge_cap() -> int               # 10 / T3 20
func crit_mult() -> float              # 1.5
static func neutral(team_id: int) -> TeamSynergy
```

**`StatusComponent`** (`scripts/combat/status_component.gd`, WP-A) — `var unit`은 **덕 타이핑**(테스트용 가짜 호스트 허용)
```
var unit = null                     # 호스트: Unit 또는 테스트 더블
var foe_ctx: TeamSynergy            # 상대 팀(공격형 상태 파라미터)
var own_ctx: TeamSynergy            # 자기 팀(호흡/충전)
func apply(kw: int, p: int, c: int, src = null) -> void      # 상한·scale·보너스 적용, EventBus.status_applied
func get_potency(kw: int) -> int
func get_count(kw: int) -> int
func has(kw: int) -> bool
func consume(kw: int, n: int = 1) -> void
func clear(kw: int) -> void
func clear_all() -> void
func tick(dt: float) -> void                                  # 화상 틱, 호흡 공속 버프 타이머
func on_action(procs: int) -> void                            # 출혈(보유자 행동 시작), 내부에서 take_damage
func on_coin_received(attacker, action_seq: int) -> void      # 파열 → 침잠(X1 포함)
func tremor_burst(src) -> void                                # HP 피해 + host.add_tremor_gauge + 단계 효과(T2 광역은 src.board.queue_effect)
func sinking_surge(src) -> void
func crit_bonus_pct() -> float                                # 호흡 4×p (T3 초과분 처리 포함)
func on_crit() -> void
func charge() -> int
func consume_charge(max_n: int) -> int                        # 실제 소모량 반환
func snapshot() -> Dictionary                                 # {kw: {"p","c","scale"}} 사망 훅용
```
호스트 프로토콜(Unit이 제공, WP-B): `alive`, `team`, `max_hp`, `hp`, `sp`, `mana`, `data`, `board`, `take_damage(amount, source, info)`, `add_sp(d)`, `gain_mana(v)`, `stun(dur, src) -> bool`, `add_tremor_gauge(frac)`.

**`take_damage` info 키** (WP-B 구현, 모두 선택): `"kw": int`(0=코인), `"coin": bool`, `"crit": bool`, `"credit": Unit`(피해 기록 귀속, 없으면 source), `"stagger_mult": float`(코인 1.0, 상태 0.5), `"no_sp": bool`(상태 true), `"label": String`.

**Unit 신규 멤버** (WP-B): `var syn: TeamSynergy`, `var shield := 0.0`, `var shield_t := 0.0`, `var tremor_gauge := 0.0`, `var stun_immune_t := 0.0`, `var action_seq := 0`, `var basic_hits := 0`, `var dealt: Dictionary = {}`(키 `"direct"` 또는 Keyword int → float), `func add_shield(amount: float, dur: float) -> void`, `func stun(dur: float, src = null) -> bool`, `func add_tremor_gauge(frac: float) -> void`, `func compute_power(skill: SkillData, tgt, basic: bool, consume: bool) -> float`, `func strike(tgt, skill, heads: bool, power: float, basic: bool, coin_idx: int = 0, coin_total: int = 1) -> void`.
제거: `burn_tier`, `burn_interval`, `bleed_mult`, `bleed_heal_ratio`, `bleed_kill_mana`(→ `syn`에서 읽음). 유지: `skill_power_mult`(WP-C가 W사·시계 공명으로 설정), `atk_mult`, `crit_pct`.

**BattleBoard 신규/변경** (WP-C): `func queue_effect(cb: Callable) -> void`(step 끝에 일괄 실행, 실행 중 추가된 것은 다음 step), `func units_in_radius(cell: Vector2i, r: int, team: int) -> Array`, `func teleport_to_backline(u) -> bool`, `func damage_report() -> Dictionary`(`{0: {"direct": f, 1: f, …}, 1: {…}}`), `func on_unit_died(dead, killer, snap: Dictionary) -> void`(**서명 변경**: 기존 `bleeding: bool` → `snap`; WP-B의 `Unit.die()`가 `status.snapshot()` 전달), `find_nearest_enemy`는 츠바이 도발 반영.
**SynergyEffects** (WP-C): `static func apply_battle_start(units: Array, modifiers: Dictionary = {}) -> void`, `static func build_team(members: Array, team: int, force = null) -> TeamSynergy`, `static func tier_of(n: int) -> int`, `static func on_unit_died(board, dead, killer, snap: Dictionary) -> void`. static `kw_bonus`/`kw_bonus_for`는 **삭제**.
**EventBus 추가 시그널** (WP-A): `status_applied(unit, keyword: int, potency: int, count: int)`, `tremor_burst(unit, src, potency: int)`, `unit_stunned(unit, duration: float)`, `crit_landed(attacker, target, damage: float)`, `shield_changed(unit, amount: float)`, `synergy_built(team: int, ctx)`. 기존 `status_triggered(unit, keyword, amount)`는 상태 피해 발생 시 계속 방출.
**SkillData 추가 필드** (WP-D): `@export var kw_trigger: int = 0`, `@export var burst: bool = false`, `@export var surge: bool = false`.
**battle modifiers 키** (WP-C 읽음): `"synergy_disable": bool`, `"synergy_force": Dictionary`, `"enemy_kw_tier_cap": int`.

### 10.1 패키지 표
| WP | 이름 | 소유 파일 (독점) | 선행 |
|---|---|---|---|
| A | 상태 코어 | `scripts/combat/status_component.gd`, `scripts/combat/keyword_rules.gd`(신규), `scripts/combat/team_synergy.gd`(신규), `autoload/event_bus.gd`, `scripts/dev/test_status.gd/.tscn`(신규) | 없음(1순위) |
| B | 유닛 전투 파이프라인 | `scenes/battle/unit_view.gd`, `scripts/fsm/*.gd`, `scripts/combat/clash_manager.gd`, `scripts/dev/test_pipeline.gd/.tscn`(신규) | A의 인터페이스(서명만 있으면 병행 가능) |
| C | 시너지 런타임 · 보드 | `scripts/combat/synergy_effects.gd`, `scenes/battle/battle_board.gd`, `scripts/combat/board_grid.gd`, `scripts/dev/test_synergy.gd/.tscn`(신규) | A, B의 `die()` 서명 |
| D | 데이터 | `resources/definitions/skill_data.gd`, `resources/data/skill_table.gd`, `resources/data/unit_table.gd`, `resources/data/synergy_table.gd`, `resources/data/gift_table.gd`, `scripts/dev/test_data.gd/.tscn`(신규) | 없음(현재 다른 에이전트의 표 편집 완료 후 시작) |
| E | 경제 · HUD | `autoload/game_state.gd`, `scenes/ui/synergy_hud.gd`, `scripts/dev/test_economy.gd/.tscn`(신규) | D의 `DANTE_CLOCK` 시너지 데이터 |
| F | 검증 | `scripts/dev/keyword_duel.gd/.tscn`(신규), `scripts/dev/smoke_test.gd`, `scripts/dev/autoplay_bot.gd`, `README.md`(키워드 절) | A~E 병합 후 |
순서: **A, D, E 동시 시작 → A 병합 → B, C 동시 → 통합 → F.** B와 C는 `die()`/`on_unit_died` 서명 변경을 같은 병합 단위로 합친다. `data_registry.gd`, `enemy_builder.gd`, `persona_map.json`은 어느 패키지도 수정하지 않는다(다른 에이전트 소유).

### 10.2 패키지별 작업 · 수용 테스트
테스트 실행(저장소 루트): `G=/tmp/claude-0/-home-user-limchess/306b71a2-fb99-5c59-b8b9-28e77c08fd0b/scratchpad/godot/bin/Godot_v4.3-stable_linux.x86_64; $G --headless --path . --import; $G --headless --path . res://scripts/dev/<test>.tscn` → 종료 코드 0. 모든 패키지 공통: `res://scripts/dev/smoke_test.tscn` 실패 0 유지.

**WP-A 상태 코어**
- 작업: §1.1~1.2·§2 규칙을 `StatusComponent`에 구현, WIP의 `_rupture_burst/_tremor_burst/_sink_hit` 제거, `_in_proc` 재진입 가드, `KeywordRules`/`TeamSynergy` 작성, 시그널 추가.
- 수용(`test_status.tscn`, 가짜 호스트 사용):
  1. `apply(BURN,3,2)` + `tick(1.0)` → 호스트 피해 3.0, c=1; 다시 `tick(1.0)` → 3.0, 항목 삭제.
  2. `apply(BURN,50,50)` → p=10, c=10; `foe_ctx.kw_tier[BURN]=2` → p 상한 15, `burn_interval()==0.5`.
  3. src 성급 3 → `scale 2.0`, 틱 피해 2×p. 보스 호스트 → ×0.5.
  4. `on_action(3)` 출혈 p5 → 피해 18.0(5×1.2×3), c −3; T3이면 c −2.
  5. `on_coin_received(a, 7)` ×3(같은 seq) → 파열 3회 발동, c −1; seq 8 → c −1 추가.
  6. 침잠 p4, 호스트 SP 0 → SP −2, 마나 −2; SP −45 → 우울 4.0, SP 변화 없음.
  7. `tremor_burst` p10 → HP 15.0, 게이지 +0.30, c −1; 게이지 ≥1 → `stun` 1회 호출.
  8. 호흡 p5 → `crit_bonus_pct()==20.0`, `on_crit()` 후 c −1. `consume_charge(10)` (스택 7) → 7 반환, 스택 0.
  9. take_damage 내부에서 다시 apply가 호출돼도 무한 재귀 없음(가드).

**WP-B 유닛 전투 파이프라인**
- 작업: §1.5 순서의 `strike`, `take_damage(info)`(보호막·SP·경직 배율·피해 기록·키워드 색 팝업), `stun()`(StaggerState에 지속시간 파라미터, 4초 면역), `tremor_gauge`, `compute_power`, 칩 렌더(§1.3), `AttackState`(평타 카운터·진동 T1 3회째 폭발·`action_seq++`·`on_action(1)`), `SkillState`(`on_action(coin_count)`, 충전 소모, 붉은 연회), `ClashManager`(합계 × `compute_power(consume=false)`, 승자만 소모해 `pending_skill.power`), `die()`가 `snapshot` 전달.
- 수용(`test_pipeline.tscn`, 실제 BattleBoard 1v1/2v1):
  1. 화상 틱 후 대상 SP 불변, 코인 피격 후 SP −2.
  2. 보호막 100 + 피해 60 → HP 불변, 보호막 40.
  3. `stun(1.2)` 직후 다시 `stun` → false(면역), 4초 후 true.
  4. 충전 10 유닛이 합 승리 → 충전 0, 스킬 코인 피해가 1.30배(T0).
  5. 경직 대상에 대한 코인은 100% 앞면(시드 고정 50회).
  6. 호흡 p10 + 시드 1000코인 → 치명률 35~45%.
  7. 전투 종료 후 Σ`dealt` = 상대 팀 잃은 HP(±1%).
  8. 화상 p는 30초 전투 동안 상한 초과 없음(P1 회귀 방지).

**WP-C 시너지 런타임 · 보드**
- 작업: `build_team`(키워드·테마·LCB·시계 공명 단계, `synergy_force`/`synergy_disable`/`enemy_kw_tier_cap`), 유닛에 `syn`/`foe_ctx`/`own_ctx` 주입, 개막 효과(충전·보호막·SP·HP/ATK), 리우 인접 버프(T2 평타 화상), 라 만차 처치 마나·혈찬, W사 배율·순간이동, 츠바이 도발·보호막, 워더링 SP 억제, 화상 T3 잿불 전이·진동 T2 광역(큐), `damage_report`. HEUKSU/GEOMGYE는 `build_team`에서 단계만 계산(효과 TODO 주석).
- 수용(`test_synergy.tscn`):
  1. BURN 유닛 4종 팀 → `ctx.kw(BURN)==2`, 같은 id 중복은 1회 계산.
  2. `synergy_force {0:{"kw":{4:3}}}` → 파열 T3; `synergy_disable` → 모든 단계 0.
  3. 화상 T3: 화상 보유 적을 처치, 인접 적 2명 → 둘 다 화상 보유 + 피해, 폭발 총수 ≤ 사망 수.
  4. W사 T2: 처치 후 유닛 셀이 x 4..7 빈칸, 3초 내 재이동 없음.
  5. 츠바이 T1(강제): 거리 2 이내 적의 `target`이 츠바이 유닛.
  6. 시계 공명 6(서로 다른 sinner 6명) → 아군 `max_hp` ×1.08.
  7. 라 만차 T1: 출혈 적 사망 → 아군 전원 마나 +15.

**WP-D 데이터**
- 작업: `SkillData` 필드 추가, §6.1 프로필·§6.2 오버라이드·§6.3 적 키워드, `synergy_table`에 RUPTURE·TREMOR·SINKING·POISE·THEME_ZWEI·THEME_WUTHERING·THEME_HEUKSU·THEME_GEOMGYE·`DANTE_CLOCK`(kind 3, `[6,9]`) 추가 및 모든 설명 문구를 §2·§4·§5 수치로 갱신. 선택: 호흡 기프트 `gift_poise_charm`(`{"crit_pct": 5}`)은 보류.
- 수용(`test_data.tscn`): 모든 스킬 `keyword_type != NONE`이면 `kw_trigger ∈ {0,1,2}`; TREMOR 유닛 s2/s3/u4 `burst`; 모든 시너지 `tier_descriptions.size() == thresholds.size()`; 플레이어 15종 + 적 전용 12종 + 몬스터 2 + 보스 1 id 해석 성공; 자기형 프로필의 c ≥ 0, 공격형 s1 trigger == HEADS.

**WP-E 경제 · HUD**
- 작업: `_synergy_income_bonus` 1/2/4, `end_round_income`에 `lcb_reroll`, `_unit_matches_synergy` kind 3(고유 `sinner_id` 수 — `compute_synergies`에서 특수 처리), HUD 히든 표시 규칙(§5.2), HUD 행 툴팁에 단계 설명 3줄 모두 표시.
- 수용(`test_economy.tscn`): LCB 4종 보드 → `inc["synergy"]==2`, `free_rerolls` +2; LCB 2 → +1, +1; `DANTE_CLOCK` count = 고유 수감자 수(같은 그레고르 3명 = 1); count 3이면 HUD에 행 없음, 4면 `???` 행.

**WP-F 검증**
- 작업: §9.1 하네스·시나리오 S0~S7 단언, 스모크 테스트의 수입 검사 조건 보강 및 키워드 회귀 3건 추가(화상 상한, 합 충전 소모, 시너지 끔/켬 전투 종료), 봇 `--synergy=off` 플래그와 보고서에 키워드별 피해 비중 출력, README 키워드 절 갱신.
- 수용: `keyword_duel.tscn` 전 시나리오 통과(종료 코드 0, 약 2~4분), 스모크 실패 0, 봇 30런 오류 0·런 승률 변화 ±15%p.

---

## 11. 리스크 · 사용자 확인 질문 (권장 기본값)
| # | 질문 | 권장 기본값 |
|---|---|---|
| Q1 | 진동·파열·침잠은 플레이어 유닛 1명, 호흡은 0명이라 시너지 단계 도달 불가. 로스터 확장 시점은? | 엔진·단계 효과는 지금 구현하고 강제 단계 테스트로 검증. 다음 콘텐츠 패스에 기획서 4.2의 LCB 이상(침잠)·LCB 오티스(호흡)·츠바이 싱클레어(진동)·흑수-묘 료슈(파열) 4종을 우선 추가 |
| Q2 | 기획서는 LCB 히스클리프 = 진동, MVP는 충전. 바꿀까? | 지금은 충전 유지(충전 4 구성이 깨짐). LCB 로쟈(충전) 추가 시 히스클리프를 진동으로 이동 |
| Q3 | 적 팀도 시너지를 받는가? | 받는다. 단 1층은 `enemy_kw_tier_cap = 1`, 보스 상태 저항 0.5 |
| Q4 | 상태 피해 성급 배율 1.0/1.5/2.0(스탯 1.0/1.8/3.2보다 낮음) → 3성에서 키워드 조합이 상대적으로 약해짐. 허용? | 허용(3성 폭딜 방지). 실측 후 3성 비중이 10% 미만이면 2.4로 상향 |
| Q5 | 진동 흐트러짐을 기존 1회성 HP 경직과 분리하고 4초 면역을 둠 → 기존 전투 리듬이 바뀜. 괜찮은가? | 적용. 경직 취약(×1.25, 자동 앞면)도 함께 도입해 진동 가치를 확보 |
기타 리스크: WIP(다른 에이전트)의 `kw_bonus` static 구조와 수치가 이 문서와 다르므로 WP-A/C 착수 전에 그 작업이 커밋되어야 하며, 착수 시 WIP 효과 코드는 교체 대상이다. 피해 수치(§8)는 모델 추정이며 WP-F 실측 후 `KeywordRules`/`TeamSynergy`만 고쳐 조정한다(코드 분산 금지).
