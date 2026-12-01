# 스프라이트 임포트 가이드

팬 제작 게임용으로 받은 스프라이트 팩을 `assets/sprites/`에 변환해 두고, 런타임에 `SpriteLibrary`가 읽어 유닛 뷰에 씁니다. 에셋이 없으면 모든 호출이 `false`/`null`/빈 값을 돌려주고, 게임은 기존 플레이스홀더 드로잉으로 동작합니다.

## 라이선스 / 배포 주의

- 원본 스프라이트는 공식 자산(림버스 컴퍼니)입니다. 설계 문서상 재배포가 금지되어 있으므로 **`assets/sprites/`는 `.gitignore`에 있어 커밋되지 않습니다.** 로컬에서만 쓰세요.
- 공개 배포 전에는 반드시 팬 제작 아트로 교체하세요. 이 디렉터리를 그대로 포함한 빌드나 저장소를 공개하면 안 됩니다.
- 원본 zip과 임포트 결과물을 저장소 밖(스크래치패드 등)에 두세요.

## 한 번에 들이기 (권장)

```bash
# zip 파일들 또는 zip이 든 폴더(예: 업로드 폴더). 폴더는 바로 아래 *.zip만 읽는다.
python3 -I tools/ingest_uploads.py /root/.claude/uploads/<세션>/ --contact-sheets <시트 폴더>
python3 -I tools/ingest_uploads.py <폴더> --dry-run      # zip 해시만 보고 무엇을 들일지 보여 줌 (쓰기 없음)
python3 -I tools/ingest_uploads.py <폴더> --store-only   # 저장소에만 넣고 매핑/임포트는 나중에
```

한 번의 실행이 네 단계를 차례로 처리합니다 (다시 돌려도 바뀐 것만 처리합니다):

1. **저장 (store)**: zip의 sha256을 `assets/sprite_parts/_manifest.json`과 비교해 새 zip만 풀어서 `assets/sprite_parts/<zip 이름>/`에 persona 폴더를 저장합니다. 매니페스트가 없던 기존 항목은 현재 해시로 등록합니다 (bootstrap).
2. **매핑 (map)**: `tools/gen_persona_rows.py --map-only`가 맵에 없는 persona 폴더마다 `tools/persona_map.json` 항목을 만듭니다 (`persona_key`, `sinner`, `unit_id`, `note`).
3. **임포트 (import)**: 방금 저장되었거나 아직 임포트되지 않은 zip의 persona만 `import_sprites.py --only <키>`로 20개씩 나눠 임포트합니다. 성공하면 매니페스트의 `imported`를 true로 표시합니다.
4. **행 (rows)**: `tools/gen_persona_rows.py`가 맵에 있지만 `resources/data/persona_units.gd`의 `ROWS`에 없는 persona에 행을 추가합니다. 적 코인 수는 임포트된 `meta.json`의 프레임 수에서 계산합니다.

- 풀 때 zip마다 **새 빈 임시 폴더**에 안전하게 풉니다 (절대 경로·`..`·심볼릭 링크는 중단). 압축 안의 아무것도 실행하지 않습니다.
- 여러 zip에 나뉜 같은 이름의 persona 폴더는 임포트 때 병합됩니다 (`import_sprites.py`의 merge).
- 실행이 끝나면 실패한 persona를 `failures:`로 출력합니다. 같은 명령을 다시 돌리면 실패한 zip만 다시 시도합니다.
- 맵 규칙 (`gen_persona_rows.py` 상단 주석 참고): 키는 `<조직 슬러그>_<죄수 슬러그>[_<n>]`, 플레이어는 `PLAYER` 표에 명시, 엘리트 판정은 이름 단어 또는 스프라이트 20개 이상, 키워드는 `ORG_KW` -> `DEFAULT_KW`, 스킬 이름은 템플릿(`<태그> 베기` 등)입니다. 템플릿 이름은 필요하면 `resources/data/persona_units.gd`에서 직접 고치세요.
- 맵에 없는 단어는 키에서 빠지고 `note: unknown words skipped`로 출력됩니다. `ORG` 표에 단어를 추가하고 다시 돌리면 됩니다 (키가 바뀌려면 맵 항목을 지우고 다시 돌려야 합니다).

현재 매핑 표(요약)는 `python3 -I tools/gen_persona_rows.py --table`로 출력합니다.

## 새 배치 임포트 방법

저장소 루트에서 실행합니다 (`-I`로 사용자 site/환경을 무시합니다. Pillow와 numpy가 필요합니다).

```bash
# zip 파일들이 든 폴더를 통째로 지정 (zip과 이미 풀린 persona 폴더 모두 가능, 여러 번 --src 가능)
python3 -I tools/import_sprites.py --src <zip들이 있는 폴더>

# 검수용 컨택트 시트(프레임 썸네일 표)를 함께 만들기
python3 -I tools/import_sprites.py --src <폴더> --contact-sheets <시트 저장 폴더>
```

- 기본 출력은 `assets/sprites/`입니다 (`--out`으로 변경 가능). `--max-side`(기본 512)는 최장변 상한입니다.
- 다시 실행하면 이번 배치에 포함된 persona의 출력 폴더만 지우고 새로 만듭니다. `skins.json`은 항상 다시 씁니다.
- zip은 임시 폴더에 풀며, 절대 경로·`..`·심볼릭 링크 항목이 있으면 즉시 중단합니다. 압축 안의 어떤 파일도 실행하지 않습니다.
- zip 안의 한글 파일명(cp437로 저장된 cp949 이름)은 자동으로 복원합니다.
- 폴더 이름은 NFC로 정규화해서 매칭합니다.

## 입력 폴더 규칙

한 persona 폴더 = 스프라이트 파일이 들어 있는 폴더 하나. 두 가지 레이아웃을 모두 지원합니다.

- 중첩형: `<persona>/스프라이트/*.png|gif`, `<persona>/스킬 애니메이션/*.gif`
- 평면형: `<persona>/*.png|gif` (파일이 바로 아래에 있음)

파일은 이름으로 찾습니다 (대소문자 무시, 하위 폴더 어디에 있어도 됨).

| 상태 | 파일명 | 비고 |
|---|---|---|
| idle | `Idle_Animation.gif` | 애니메이션. 없으면 `Idle_Sprite.png`를 정지 1프레임으로 사용 |
| move | `Moving_Sprite.png` | |
| hurt | `Hurt_Sprite.png` | |
| guard | `Guard_Sprite.png` | |
| evade | `Evade_Sprite.png` | |
| dead | `Dead_Sprite.png` | 현재는 LCB 팩에만 있음 |
| skill_1..3 | `Skill_1.gif` ~ `Skill_3.gif` | 애니메이션 |
| skill3_pose | `Skill3_Sprite.png` | 스킬 3 사용 중 정지 포즈 (1프레임) |
| counter | `Counter.gif` | 반격 애니메이션 |
| skill_N_enhanced | `Skill_1_Enhanced.gif`, `Skill_2_Enhanced.gif` | 강화 스킬 애니메이션. 없으면 `skill_N`으로 폴백 |
| skill_3b | `Skill_3-2.gif` | 스킬 3의 두 번째 부분. 자동 연결은 하지 않음 (`skill_3` 뒤에 재생하는 것은 전투 뷰의 몫, 현재 미연결) |
| counter (강화) | `Skill_Clashable_Counter_*.gif` | 반격 애니메이션의 강화판 파일명(오타 포함 패턴). `counter` 상태로 저장 |
| counter_pose | `Enhanced_Counter_Sprite.png` | 반격 정지 포즈 (1프레임) |
| skillN_pose | `SkillN_Enhanced_Attack_Sprite.png` (N=1,2) | 강화 공격 정지 포즈 (1프레임). `Skill3_Enhanced_Attack_Sprite.png`는 무시 (`skill3_pose`와 이름이 겹쳐 제외) |
| idle2_pose | `Idle_2_Sprite.png` | 두 번째 대기 포즈 (1프레임, 선택) |
| special_guard | `Special_Guard_Sprite.gif` | 특수 방어 애니메이션. 없으면 `guard`로 폴백 |
| skillN (no underscore) | `Skill1.gif` ... `Skill3.gif` | `Skill_N`과 같은 상태로 인식 |

### 파일명 변형: 접두사 세트 (variant)

- 팩에 `Masked_`, `Procuration_`, `Reversed_` 같은 **접두사가 붙은 완전한 세트**가 있으면, 그것은 같은 persona의 **다른 스킨(변형)** 입니다. 접두사 단어(소문자)가 변형 이름이 됩니다.
- 평범한 이름 세트가 기본 세트입니다. 기본 세트가 불완전하면 `persona_map.json`의 `default_variant`로 변형을 기본값으로 씁니다 (예: 검지 대행자는 평범한 세트에 `Skill_3`가 없어서 `procuration`이 기본).
- `variant_by_star`(예: `{"2": "masked", "3": "masked"}`)는 별 등급에 따라 변형을 고릅니다 (T사 징수직은 2성 이상이 `masked`).
- 무시하는 접두사: `Old_`, `AF_` (`IGNORED_PREFIXES`). `AF_2025_*` 중복 파일은 평범한 이름 파일이 있으면 그것을 씁니다.
- 변형 출력 폴더는 `<key>__<variant>`입니다. 루트 `meta.json`에 `variants`, `default_variant`, `variant_by_star`가 들어갑니다. 변형의 크기 기준(`scale_ref_height`)은 기본 세트와 같게 맞춥니다. 그래서 변형을 바꿔도 화면 크기가 바뀌지 않습니다.


- `AF_2025_*` 접두사가 붙은 중복 파일은 같은 상태의 평범한 이름 파일이 있으면 무시합니다 (예: `AF_2025_LCB_..._Idle_Animation.gif`는 `Idle_Animation.gif`가 있으면 쓰지 않음).
- **폼(II_/III_)**: 파일 이름이 `II_`나 `III_`로 시작하면 해당 폼입니다. 접두사가 없으면 폼 I입니다. 예: `라만차랜드 신부 그레고르`는 폼 I(무접두사), `II_Idle_Animation.gif` 등이 있는 폼 II, `III_...` 폼 III로 나뉩니다.
- 폼 II/III에 없는 상태는 폼 I의 파일로 채우고, `inherited_from_form`으로 표시합니다.
- 어떤 상태도 없으면 `missing_states`에 기록됩니다 (`dead`, `evade` 등). 스킬 애니메이션이 없는 팩(`오트쿠튀르 르루주 B2F 타래둥지 그레고르`)도 같은 방식입니다.

## persona_map.json (폴더 -> persona/유닛 매핑)

`tools/persona_map.json`은 **폴더 이름**을 키로 합니다.

```json
"라만차랜드 신부 그레고르": {
  "persona_key": "lamancha_priest_gregor",
  "sinner": "gregor",
  "unit_id": "gregor_priest",
  "note": "3 forms: I (no prefix), II_ (star 2), III_ (star 3)"
}
```

- `persona_key`: 출력 폴더 이름이 됩니다.
- `unit_id`: 게임 유닛 ID. `null`이면 아직 연결 안 됨 (스킬/스프라이트는 임포트되지만 `skins.json`에는 안 들어감).
- `default_variant`: (선택) 기본으로 쓸 변형 이름. 평범한 세트가 불완전할 때만 씁니다.
- `variant_by_star`: (선택) `{"성급": "변형 이름"}`. 해당 별 등급에서 그 변형을 씁니다.
- `note`: 사람이 읽는 메모 (JSON 주석 대용). 임포트는 무시합니다.
- 맵에 없는 폴더는 ASCII 슬러그 키(영문/숫자가 없으면 폴더 이름의 해시)로 `unit_id: null`이 되어 임포트되고 경고가 출력됩니다. 이 경우 맵에 추가하세요.
- 유닛 연결: `unit_id`를 바꾸고 다시 임포트하면 `skins.json`이 갱신됩니다. 한 유닛에 여러 폼이 있으면 같은 `unit_id`를 가진 persona 하나만 두고 폼은 폴더 안에서 처리합니다.

`skins.json`은 `{ "unit_id": "persona_key" }` 형태이며, `unit_id`가 있는 항목으로만 만들어집니다.

## 현재 매핑 (persona 49종: 그레고르 17 + 돈키호테 16 + 로쟈 16)

`tools/persona_map.json`이 기준이고, 역할·스탯·스킬은 `resources/data/persona_units.gd`가 기준입니다. 플레이어 9종(그레고르 5, 돈키호테 2, 로쟈 2) + 적 전용 40종(일반 22 / 엘리트 18). 여러 팩에 나뉜 persona(`라만차랜드 공주 로쟈`: z41+z42, `약지 야수파 도슨트 로쟈`: z47+z48)는 한 행으로 병합됩니다.

| 폴더 이름 | persona_key | unit_id | 구분 | 변형 | 메모 |
|---|---|---|---|---|---|
| 에드가 가문 승계자 그레고르 | `edgar_heir_gregor` | `edgar_heir_gregor` | 플레이어 |  | player unit (WUTHERING 4-cost, SINKING, range 2) |
| 라만차랜드 신부 그레고르 | `lamancha_priest_gregor` | `gregor_priest` | 플레이어 |  | player unit (existing); 3 forms: I (no prefix), II_ (star 2), III_ (star 3) |
| 라만차랜드 공주 로쟈 | `lamancha_princess_rodion` | `roja_princess` | 플레이어 |  | player unit (existing roja_princess); SPLIT PACK z41 + z42 (merged by the importer); 3 forms |
| LCB 수감자 돈키호테 | `lcb_donquixote` | `lcb_donquixote` | 플레이어 |  | player unit (existing lcb_donquixote, BLEED); pack has AF_2025 duplicates and Old_Idle_Sprite (ignored) |
| LCB 수감자 그레고르 | `lcb_gregor` | `lcb_gregor` | 플레이어 |  | player unit (LCB 1-cost, RUPTURE) |
| 남부 리우 협회 4과 부장 로쟈 | `liu4_rodion` | `liu_roja` | 플레이어 |  | player unit (existing liu_roja) |
| 남부 리우 협회 6과 그레고르 | `liu6_gregor` | `liu_gregor` | 플레이어 |  | player unit (existing) |
| W사 3등급 정리 요원 돈키호테 | `w_cleaner_donquixote` | `w_donquixote` | 플레이어 |  | player unit (existing w_donquixote, CHARGE) |
| 남부 츠바이 협회 4과 그레고르 | `zwei4_gregor` | `zwei_gregor` | 플레이어 |  | player unit (ZWEI 3-cost, TREMOR) |
| 오트쿠튀르 수선실 로쟈 | `couture_repair_rodion` | `monster_couture_repair_rodion` | 적 전용 일반 |  | enemy-only normal (POISE) |
| 남부 디에치 협회 4과 로쟈 | `dh4_rodion` | `monster_dh4_rodion` | 적 전용 일반 |  | enemy-only normal (SINKING) |
| 동부 섕크 협회 3과 돈키호테 | `east_shank3_donquixote` | `monster_east_shank3_donquixote` | 적 전용 일반 |  | enemy-only normal (SINKING) |
| 불주먹 사무소 생존자 그레고르 | `firefist_survivor_gregor` | `monster_firefist_survivor_gregor` | 적 전용 일반 |  | enemy-only normal (BURN); has Skill3_Sprite pose |
| G사 일등대리 그레고르 | `g_chief_gregor` | `monster_g_chief_gregor` | 적 전용 일반 |  | enemy-only normal |
| 검계 살수 돈키호테 | `gumgye_salsu_donquixote` | `monster_gumgye_salsu_donquixote` | 적 전용 일반 |  | enemy-only normal (POISE); z18 pack |
| 흑수 - 미 돈키호테 | `heuksu_mi_donquixote` | `monster_heuksu_mi_donquixote` | 적 전용 일반 |  | enemy-only normal (RUPTURE, HEUKSU flavour); plain full set |
| 흑수 - 사 로쟈 | `heuksu_sa_rodion` | `monster_heuksu_sa_rodion` | 적 전용 일반 |  | enemy-only normal (BLEED, HEUKSU flavour) |
| 흑운회 부조장 그레고르 | `heukunhoe_vice_gregor` | `monster_heukunhoe_vice_gregor` | 적 전용 일반 |  | enemy-only normal; folder was announced as 흑흑운회 부조장; actual name 흑운회 부조장 그레고르 |
| LCCB 대리 로쟈 | `lccb_deputy_rodion` | `monster_lccb_deputy_rodion` | 적 전용 일반 |  | enemy-only normal (RUPTURE); no Evade sprite |
| 중지 작은 아우 돈키호테 | `middle_finger_donquixote` | `monster_middle_finger_donquixote` | 적 전용 일반 |  | enemy-only normal (BURN); plain full set |
| N사 중간 망치 돈키호테 | `n_hammer_donquixote` | `monster_n_hammer_donquixote` | 적 전용 일반 |  | enemy-only normal (TREMOR); skill files Skill1.gif (no underscore); no Evade sprite |
| N사 중간 망치 로쟈 | `n_hammer_rodion` | `monster_n_hammer_rodion` | 적 전용 일반 |  | enemy-only normal (TREMOR); no Evade sprite |
| 장미스패너 공방 해결사 그레고르 | `rose_spanner_fixer_gregor` | `monster_rose_spanner_fixer_gregor` | 적 전용 일반 |  | enemy-only normal; no Evade sprite |
| 료.고.파. 조수 그레고르 | `ryogopa_assistant_gregor` | `monster_ryogopa_assistant_gregor` | 적 전용 일반 |  | enemy-only normal |
| T사 2등급 징수직 직원 로쟈 | `t_collector2_rodion` | `monster_t_collector2_rodion` | 적 전용 일반 |  | enemy-only normal (BLEED) |
| T사 3등급 징수직 직원 돈키호테 | `t_collector_donquixote` | `monster_t_collector_donquixote` | 적 전용 일반 | 별 2성 이상 masked | enemy-only normal (CHARGE); Masked_ set used at star 2+; Special_Guard gif |
| 오트쿠튀르 르루주 B2F 타래둥지 그레고르 | `tarae_nest_b2f_gregor` | `monster_tarae_nest_b2f_gregor` | 적 전용 일반 |  | enemy-only normal; no Skill_*.gif; no Evade skill |
| 쌍갈고리 해적단 부선장 그레고르 | `twin_hook_pirate_vice_gregor` | `monster_twin_hook_pirate_vice_gregor` | 적 전용 일반 |  | enemy-only normal (BLEED) |
| 흑운회 와카슈 로쟈 | `wakashu_rodion` | `monster_wakashu_rodion` | 적 전용 일반 |  | enemy-only normal (BLEED, HEUKSU flavour) |
| 쐐기 사무소 해결사 돈키호테 | `wedge_office_donquixote` | `monster_wedge_office_donquixote` | 적 전용 일반 |  | enemy-only normal (POISE); no Skill_3 (falls back to skill_2); Idle_2_Sprite pose |
| 북부 제뱌찌 협회 3과 로쟈 | `zebazzi3_rodion` | `monster_zebazzi3_rodion` | 적 전용 일반 |  | enemy-only normal (BURN) |
| 오트쿠튀르 르누아르 브랜드 매니저 돈키호테 | `couture_renoir_donquixote` | `monster_couture_renoir_donquixote` | 적 전용 엘리트 |  | enemy-only elite (BLEED); plain full set |
| 새벽 사무소 대표 그레고르 | `dawn_office_head_gregor` | `monster_dawn_office_head_gregor` | 적 전용 엘리트 |  | enemy-only elite (RUPTURE); has Counter.gif |
| 검지 대행자 - 개화 E.G.O 대행 돈키호테 | `gumji_proxy_donquixote` | `monster_gumji_proxy_donquixote` | 적 전용 엘리트 | 기본 변형 procuration | enemy-only elite (SINKING); plain set lacks Skill_3, default is the Procuration_ set |
| 흑수 - 사 그레고르 | `heuksu_sa_gregor` | `monster_heuksu_sa_gregor` | 적 전용 엘리트 |  | enemy-only elite (BLEED); pack folder name has " - " |
| 라만차랜드 실장 돈키호테 | `lamancha_jangsil_donquixote` | `monster_lamancha_jangsil_donquixote` | 적 전용 엘리트 |  | enemy-only elite (BLEED, strongest); Enhanced skill gifs; Clashable counter |
| LCE E.G.O AEDD 그레고르 | `lce_ego_aedd_gregor` | `monster_lce_ego_aedd_gregor` | 적 전용 엘리트 |  | enemy-only elite (BURN) |
| 로보토미 E.G.O 램프 그레고르 | `lobotomy_lamp_ego_gregor` | `monster_lobotomy_lamp_ego_gregor` | 적 전용 엘리트 |  | enemy-only elite (TREMOR) |
| 로보토미 E.G.O 초롱 돈키호테 | `lobotomy_lantern_donquixote` | `monster_lobotomy_lantern_donquixote` | 적 전용 엘리트 |  | enemy-only elite (TREMOR); plain full set |
| 로보토미 E.G.O 사랑과 증오의 이름으로 돈키호테 | `lobotomy_love_hate_donquixote` | `monster_lobotomy_love_hate_donquixote` | 적 전용 엘리트 |  | enemy-only elite (RUPTURE, strongest); Skill_3-2 part; Reversed_ alternate set |
| 로보토미 E.G.O 눈물로 벼려낸 검 로쟈 | `lobotomy_tears_sword_rodion` | `monster_lobotomy_tears_sword_rodion` | 적 전용 엘리트 |  | enemy-only elite (RUPTURE); despair variant = alternate idle only (Idle_Animation_Despair / Idle_Sprite_Despair) |
| 밤의 송곳 카피타노 그레고르 | `night_awl_capitano_gregor` | `monster_night_awl_capitano_gregor` | 적 전용 엘리트 |  | enemy-only elite (CHARGE) |
| R사 제 4무리 순록팀 로쟈 | `reindeer4_rodion` | `monster_reindeer4_rodion` | 적 전용 엘리트 | 별 2성 이상 helmet | enemy-only elite (CHARGE); Helmet_ set at star 2+ |
| 장미스패너 공방 대표 로쟈 | `rose_spanner_head_rodion` | `monster_rose_spanner_head_rodion` | 적 전용 엘리트 |  | enemy-only elite (CHARGE); no Evade sprite |
| 남부 섕크 협회 5과 부장 돈키호테 | `south_shank5_donquixote` | `monster_south_shank5_donquixote` | 적 전용 엘리트 |  | enemy-only elite (RUPTURE) |
| 남부 시 협회 5과 부장 돈키호테 | `south_si5_donquixote` | `monster_south_si5_donquixote` | 적 전용 엘리트 |  | enemy-only elite (BURN) |
| 거미집 엄지 아비 로쟈 | `spider_thumb_rodion` | `monster_spider_thumb_rodion` | 적 전용 엘리트 |  | enemy-only elite (SINKING); every file has the same long English prefix (stripped by the importer) |
| 약지 야수파 도슨트 로쟈 | `yakji_docent_rodion` | `monster_yakji_docent_rodion` | 적 전용 엘리트 |  | enemy-only elite (BLEED); SPLIT PACK z47 + z48 (merged); Masked_ set; Critique gifs; Mask_on |
| 남부 츠바이 협회 5과 로쟈 | `zwei5_rodion` | `monster_zwei5_rodion` | 적 전용 엘리트 |  | enemy-only elite (TREMOR) |

## 출력 구조

```
assets/sprites/
  skins.json
  <persona_key>/                 폼 I (폼이 하나뿐이면 이것만)
    meta.json
    idle/idle_000.png ...        애니메이션 프레임 (idle_NNN.png)
    move/move_000.png            단일 프레임 상태도 _000 한 장
    skill_1/skill_1_000.png ...
    counter/..., skill3_pose/...
  <persona_key>_ii/              폼 II (있을 때)
  <persona_key>_iii/             폼 III (있을 때)
  <persona_key>__<variant>/      변형 세트 (같은 구조: 폼 I, _ii, _iii)
```

`meta.json` 주요 필드:

- `persona_key`, `form`, `dir`, `forms` (`{"1": dir, "2": dir, ...}`), `sinner`, `display_name`(폴더 이름), `folder_name`, `unit_id`, `note`
- `scale` (persona 공통 축소 배율), `max_side`, `scale_ref_height` (idle 캐릭터의 높이, 저장 px: 발~머리 윗변)
- `anchor` (앵커 규칙 설명)
- `missing_states`, `inherited_states` (무엇이 실제로 없거나 다른 폼에서 왔는지)
- `states.<name>`: `frames`(상대 경로), `durations_ms`, `size` [w,h], `offset` [x,y], `source_canvas` [W,H], `source_file`, `figure` [l,t,r,b] (앵커 기준 캐릭터 영역), `figure_height`, `figure_scale` (상태별 배율 보정), 선택적으로 `inherited_from_form`, `hit_frames`

## 크기 / 축소

- 최장변이 `--max-side`(512)를 넘으면 **persona 전체에 같은 배율**을 적용합니다 (한 persona 안의 상태와 폼끼리 상대 크기를 유지). 배율은 `scale`에 기록됩니다.
- 배율은 `min(1, max_side / 원본 최대 변)`로 정합니다. 원본 캔버스가 2500px 이상인 팩(라만차랜드 신부, 밤의 송곳 카피타노)은 배율이 0.2 근처가 되어 idle이 약 110px로 줄어듭니다. 화면에 맞추는 것은 `get_scale_for_height`로 처리하세요.

## 앵커(발 기준) 규칙

캔버스의 아래쪽 중앙은 캐릭터 발과 일치하지 않습니다(캔버스 여백, 스킬 이펙트, 캐릭터 위치 차이). 그래서 캐릭터 자체를 기준으로 맞춥니다.

1. 캐릭터 영역(figure)은 프레임마다 **어두운 저채도의 불투명 픽셀**(알파 ≥ 200, 채도 < 60, 밝기 < 150)로 찾습니다. 그런 픽셀이 30개 미만이면 불투명 픽셀 전체를 씁니다. 행·열은 백분위로 자르므로 흩어진 이펙트 픽셀에 영향을 덜 받습니다.
2. 상태의 앵커 = 프레임들의 **중앙 열(median x)** 과 **발 행(99.5 백분위 아래쪽)** 의 중앙값. 그래서 캐릭터 발이 유닛 발 위치에 놓입니다.
3. `offset` = −앵커 (잘라낸 이미지의 왼쪽 위 모서리가 발 기준에서 얼마나 떨어졌는지). `figure` = 캐릭터 영역의 [l, t, r, b] (앵커 기준, 저장 px).
4. 한 애니메이션의 모든 프레임은 같은 크기와 오프셋을 씁니다(union bbox로 자르기). 떨림은 없습니다.

**상태별 배율(`figure_scale`)**: 스킬 GIF는 캐릭터를 이펙트 캔버스 안에 작게 그리는 경우가 있습니다(예: 라만차랜드 신부). 상태의 캐릭터 높이가 idle과 같아지도록 `figure_scale = idle 높이 / 상태 높이`를 저장합니다. 범위는 0.5~2.0으로 제한합니다. 확대하면 같은 GIF의 이펙트도 같이 커지므로, 상한을 넘는 경우 캐릭터가 idle보다 작게 남습니다(알려진 한계). `dead`는 누운 자세라 높이로 배율을 정하지 않습니다(1.0).

런타임 사용법 (`SpriteLibrary`, `UnitSprite`):
- 노드를 발 위치에 두고 `Sprite2D.centered = false`, `offset = SpriteLibrary.get_offset(unit_id, anim, star)`, `scale = SpriteLibrary.get_state_scale(unit_id, anim, target_px, star)`로 설정합니다. `get_state_scale` = `get_scale_for_height` × `get_figure_scale`.
- 좌우 반전: `flip_h`일 때 오프셋 x는 `-x - w` (w = 상태의 텍스처 폭). flip_h는 텍스처를 제자리에서 좌우 대칭하므로 이 식이어야 발 기준 x=0이 유지됩니다.
- HUD(이름·바·칩)는 `SpriteLibrary.get_figure_rect(unit_id, target_px, star)`(idle 캐릭터의 발 기준 사각형)로 놓습니다. 재생 중인 프레임과 무관합니다.

측정: `scripts/dev/test_sprite_align.tscn`(xvfb에서 렌더, PNG 저장)과 `scripts/dev/sprite_align_measure.py`(PNG 측정)로 페르소나·폼·진영·상태별 발/중심 오차를 확인합니다.

알려진 한계: Idle_Sprite.png는 Idle_Animation.gif보다 크게 그려진 파일(예: z2 팩에서 약 1.3배)이라 정지 이미지로 쓰지 않습니다. 라만차랜드 신부의 스킬 GIF는 캐릭터가 캔버스에 매우 작게 들어 있어 상한(2.0)에서도 idle보다 작게 보입니다. 라만차랜드 신부 폼 III에서는 `skill3_pose`(정지 포즈)가 같은 persona의 idle보다 커 보입니다 (원본 캔버스 크기 차이). 스킬 GIF 안의 돌진·도약은 의도된 움직임이라 앵커와 무관하게 발·중심이 옮겨질 수 있습니다.

## 스킬 히트 프레임 휴리스틱

- 스킬 GIF의 연속 프레임 차이(RGBA 평균 절대 차, 알파 포함)를 계산합니다.
- 차이가 평균 + 0.5·표준편차를 넘고 주변보다 큰 지점(지역 최대)을 후보로 삼습니다.
- 서로 최소 2프레임 떨어진 상위 2개를 골라 `hit_frames`(프레임 인덱스, 오름차순)로 저장합니다.
- 런타임 `SpriteLibrary.skill_hit_times(unit_id, skill_idx, star)`는 `index / (프레임 수 - 1)`을 반환합니다 (0 = 첫 프레임, 1 = 마지막 프레임).
- 이는 근사치입니다. 효과가 한꺼번에 나타나는 장면이나 이펙트 위주 스킬에서는 타격 시점과 어긋날 수 있으니, 필요하면 수동으로 `hit_frames`를 고치세요.

## 런타임 API (`scripts/art/sprite_library.gd`, `class_name SpriteLibrary`)

모든 메서드는 static이며 autoload가 없습니다. `star`(1~3)는 폼을 고르며, 기본값은 1입니다. 해당 폼이 없으면 `star` 이하의 가장 높은 폼, 그것도 없으면 가장 낮은 폼을 씁니다.

- 변형: 모든 `get_*`는 마지막 인수로 `variant: String = ""`를 받습니다. `""`는 자동 선택입니다 (`variant_by_star[star]` -> `default_variant` -> 평범한 세트). 이름을 주면 그 변형을 쓰고, 없는 이름이면 평범한 세트를 씁니다. 한 유닛의 프레임·오프셋·스케일은 항상 같은 변형에서 옵니다.
- `get_variants(unit_id) -> Array`, `get_resolved_variant(unit_id, star=1, variant="") -> String`
- `has_skin(unit_id, star=1) -> bool`
- `get_frames(unit_id, star=1) -> SpriteFrames` (캐시됨, 이미지는 `Image.load_from_file` + `ImageTexture`, 없으면 `null`)
- `get_unit_meta(unit_id, star=1) -> Dictionary` (`get_meta`는 Godot `Object.get_meta`와 충돌하므로 사용 불가)
- `get_offset(unit_id, anim, star=1) -> Vector2`
- `get_scale_for_height(unit_id, target_px, star=1) -> float` (idle이 `target_px`가 되는 배율)
- `skill_hit_times(unit_id, skill_idx, star=1) -> Array[float]`
- `has_real_state(unit_id, anim, star=1) -> bool` (폴백이 아닌 실제 상태인지)
- `get_missing_states(unit_id, star=1) -> Array`
- `resolve_state(states, anim) -> String`: 폴백 체인을 따라 실제 상태 이름을 찾습니다.

애니메이션 이름: `idle`, `move`, `hurt`, `guard`, `evade`, `dead`, `special_guard`, `skill_1`, `skill_1_enhanced`, `skill_2`, `skill_2_enhanced`, `skill_3`, `skill_3b`, `skill1_pose`, `skill2_pose`, `skill3_pose`, `counter`, `counter_pose`, `idle2_pose`.
- 루프: `idle`, `move`. 나머지는 1회 재생.
- 폴백: `move`/`hurt`/`guard` -> idle, `evade` -> guard -> idle, `dead` -> hurt -> idle, `special_guard` -> guard -> idle, `skill_1` -> idle, `skill_2` -> idle, `skill_3` -> skill_2 -> idle (스킬 3이 없는 쐐기 사무소 해결사), `skill_N_enhanced` -> `skill_N` -> idle, `skillN_pose`/`skill3_pose` -> idle, `counter` -> skill_1 -> idle, `counter_pose` -> counter. `skill_3b`와 `idle2_pose`는 폴백이 없습니다 (있을 때만 재생). 스킬이 없을 때 절차적 돌진 등은 `has_real_state`로 판단하세요.
- 프레임 시간은 `durations_ms`를 쓰며, 애니메이션 속도 1000fps에 프레임 배율로 넣어 재생 시간이 ms와 같게 맞춰져 있습니다.

## 여러 팩에 나뉜 persona (병합)

같은 persona 폴더 이름이 여러 zip에 있으면 **합칩니다**: 파일 목록의 합집합입니다. 같은 파일명이 두 곳에 있고 내용이 다르면 큰 파일을 쓰고 `conflict`로 보고합니다. 팩이 다른 실행에 들어와도 됩니다: `tools/ingest_uploads.py`가 각 zip의 persona 폴더를 `assets/sprite_parts/<zip 이름>/<persona 폴더>/`에 보관하므로 다음 실행에서 함께 합쳐집니다 (`assets/sprite_parts/`는 gitignore).

## 균일 캐릭터 크기 (uniform body size)

- **목표**: idle 몸 높이는 `Unit.SKIN_HEIGHT_PX`(120 px)입니다. 애니메이션마다 **배율 상수 하나**를 쓰고, 그 애니메이션의 모든 프레임에 같은 값을 적용합니다. 그래서 돌진·웅크림은 자연스러운 자세의 크기를 유지하고 프레임 사이에서 맥박처럼 커졌다 작아지지 않습니다. 프레임별 배율(`frame_scales`)은 더 이상 쓰지 않습니다.
- **기준 몸 높이**(임포터 `robust_body`): 세트의 idle 프레임 중 **가장 큰 30%**의 중앙값입니다. 각 애니메이션도 같은 규칙으로 자기 기준 몸 높이를 구합니다. 몸 측정(`body_height`)은 어두운 저채도 마스크에서 **가장 넓은 행의 2.2배를 넘는 행**(무기 휘두름·이펙트)을 뺀 뒤, 남은 행 중 최대 폭의 10% 이상인 행의 높이입니다.
- **상수**: `state_scale = idle 기준 / 애니메이션 기준`을 `[0.5, 4.5]`로 제한합니다. 스킬 gif가 캐릭터를 작게 그린 경우(예: 라만차랜드 신부, 약 1/4)를 맞추려고 4.5까지 허용합니다.
- **긴 이펙트 캔버스**: 배율을 곱했을 때 가장 긴 변이 1024 px를 넘는 애니메이션은 프레임을 더 작게 저장합니다(`canvas_shrink`). 이때 `state_scale`은 같은 비율로 커지므로 화면 크기는 그대로입니다. 메타의 `display_scale`이 줄이기 전 상수입니다(검사 기준).
- **런타임**: 노드 배율 = `target / scale_ref_height × state_scale` (`SpriteLibrary.get_frame_scale_px`). `UnitSprite`는 애니메이션을 시작할 때 한 번 적용하고, 프레임이 바뀌어도 바꾸지 않습니다. 노드 원점은 발이므로 발 위치는 그대로입니다.
- **누운 자세(`dead`)**: 몸 높이를 맞출 수 없으므로 배율 1.0(idle과 같음)을 씁니다.
- **변형·폼**: 변형(`__masked` 등)과 폼(II/III)은 각자 세트의 idle 기준을 씁니다. 변형에 없는 상태는 평범한 세트의 상태와 그 배율을 씁니다.

수동 보정 (`tools/persona_map.json`, persona 행에 씀):
- `state_scale`: `{"skill_1": 1.2, "move": 0.9, ...}` 처럼 상태별 배율을 곱합니다(검사 후 필요한 것만). 임포트 후 `display_scale`에 반영됩니다.
- `figure_height_px`: 측정한 idle 몸 높이가 실제와 다를 때, 실제 idle 몸 높이(저장 px)를 적으면 기준값(`scale_ref_height`)이 그 값으로 바뀌어 idle이 목표 높이로 맞습니다.

검증 도구:
- `python3 -I scripts/dev/sprite_size_measure.py [--csv f] [--sheet-dir d]`: PNG를 알파 기반으로 **독립 측정**합니다(다른 방법: 알파 픽셀, 2.2배 행 제외, 같은 상위 30% 규칙). idle ±5 %, 다른 애니메이션 ±12 %, 저장 상수와 독립 비율의 차이 ±15 %를 확인하고 이상치를 출력합니다. 시트: idle + skill_1/2/3의 처음·가운데·마지막 프레임을 같은 배율로 그립니다.
- `scripts/dev/test_sprite_size.tscn`(헤드리스): 상수 범위(`display_scale` 0.5~4.5), dead = 1.0, 프레임 키 없음, UnitSprite가 한 애니메이션의 모든 프레임에 같은 노드 배율을 주는지 확인합니다.

알려진 한계: 알파 기반 독립 측정은 스킬 이펙트의 세로로 긴 픽셀을 몸으로 세므로 스킬 프레임 수치는 과대 판정될 수 있습니다. 한 장짜리 `move`/`guard` 포즈는 원본 캔버스에서 캐릭터가 작게 그려진 페르소나가 있어 배율이 1.5~2.7배가 됩니다(예: LCB 수감자 돈키호테, T사 징수직 — 시트로 확인 필요).

## 새 persona 추가 (한 행 작업)

1. `resources/data/persona_units.gd`의 `ROWS`에 행 1개를 추가합니다: `key`(persona_key), `folder`(폴더 이름), `sinner`, `role`, `unit_id`, `name`, `cost`, `hp`, `atk`, `range`, `speed`, `kw`(키워드), `tier`(`mon`|`elite`), `color`, `names`(스킬 4개), 선택 `coins`(s1..s3), `kw_slot_limit`.
   - `role`: `"player"`(로스터 유닛 매핑만; 유닛 자체는 `UnitTable.build_roster`), `ROLE_NORMAL`(적 일반 1~2코, BATTLE/크립 풀), `ROLE_ELITE`(적 엘리트 3코, ELITE 노드·보스 호위 풀), `ROLE_BOSS_ESCORT`(보스 호위 전용).
   - 적 스탯 기준: 일반 1코 480/48, 2코 700/55, 엘리트 3코 1050/80 (엘리트는 약 1.5배 졸개).
   - `coins`: 스킬 gif 프레임 수 `f`에 대해 `clamp((f + 2) / 4, 2, 5)`로 정했습니다 (돈키호테 행은 이 규칙).
2. `tools/persona_map.json`에 폴더 이름 키로 행을 추가합니다 (`persona_key`, `sinner`, `unit_id`, 선택 `default_variant` / `variant_by_star`).
3. `python3 -I tools/ingest_uploads.py <zip>`으로 임포트합니다 (또는 `import_sprites.py`).
4. 검사: `godot --headless --path . res://scripts/dev/test_persona_table.tscn` (행 ↔ 맵 ↔ 스킨 ↔ 풀 일치). 실패하면 `persona_key`와 `unit_id`가 두 파일에서 같은지 확인하세요.

적 전용 행은 상점 풀에 들어가지 않습니다 (`monster_` 접두사, `sinner_id` -1). 일반/엘리트 풀 `DataRegistry.enemy_normal_ids()` / `enemy_elite_ids()`와 보스 풀에 자동으로 들어갑니다.

## 알려진 한계

- `skill_3b`(스킬 3의 두 번째 부분)는 스프라이트 상태로만 저장합니다. 전투 뷰가 `skill_3` 뒤에 이어 재생하도록 연결하지 않았습니다 (`has_animation("skill_3b")`로 확인 가능).
- `Skill3_Enhanced_Attack_Sprite.png`는 무시합니다 (이름이 `skill3_pose`와 겹칩니다).
- 스킬 히트 프레임 휴리스틱은 근사치입니다 (돈키호테 팩 일부는 두 개 이상의 타격이 한 장면에 몰려 있습니다).

## 검증

개발용 체크 씬(헤드리스):

```bash
godot --headless --path . --import
godot --headless --path . res://scripts/dev/sprite_library_check.tscn
```

`liu_gregor` 애니메이션 목록과 `gregor_priest`의 star 1~3 폼 정보를 출력하고 종료합니다.

참고: 프로젝트에 다른 autoload 오류가 있으면 씬이 멈출 수 있습니다. 그때는 `sprite_library.gd`와 체크 스크립트만 복사한 최소 프로젝트에서 실행해 보세요.
