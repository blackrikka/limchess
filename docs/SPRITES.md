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

현재 매핑 표는 아래 `현재 매핑` 절에 있으며 `python3 -I tools/gen_persona_rows.py --table`로 다시 출력할 수 있습니다.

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
- **`assets/sprites/`와 `assets/sprite_parts/`는 `.gdignore`로 Godot 임포트에서 제외합니다 (의도된 설정).** 두 도구가 이 폴더를 만들거나 쓸 때 빈 `.gdignore`를 자동으로 만듭니다 (멱등). 이 파일만 git에 추적되므로 클론 직후에도 있습니다. 이유: 약 2만 장의 PNG를 Godot이 텍스처로 임포트하면 `--import`가 300 s 이상 걸립니다. 스프라이트는 `SpriteLibrary`가 `Image.load_from_file`로 런타임에 직접 읽으므로 임포트가 필요 없고, 제외하면 `--import`가 약 6 s에 끝납니다. 새 스프라이트 폴더를 Godot 리소스로 쓰고 싶다면 `.gdignore`를 지우지 말고 별도로 다루세요.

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

## 현재 매핑 (persona 180종: 플레이어 15 + 적 전용 165 (일반 113 / 엘리트 52))

`tools/persona_map.json`이 기준이고, 역할·스탯·스킬은 `resources/data/persona_units.gd`가 기준입니다. 여러 팩에 나뉜 persona(`라만차랜드 공주 로쟈`: z41+z42, `약지 야수파 도슨트 로쟈`: z47+z48)는 한 행으로 병합됩니다. 아래 표는 `python3 -I tools/gen_persona_rows.py --table`로 생성했습니다 (변형·폼 폴더는 표에 없고 같은 persona_key로 묶입니다).

| 폴더 이름 | persona_key | unit_id | 구분 | 메모 |
|---|---|---|---|---|
| LCB 수감자 그레고르 | `lcb_gregor` | `lcb_gregor` | 플레이어 | player unit (LCB 1-cost, RUPTURE) |
| LCE E.G.O AEDD 그레고르 | `lce_ego_aedd_gregor` | `monster_lce_ego_aedd_gregor` | 적 전용 엘리트 | enemy-only elite (BURN) |
| G사 일등대리 그레고르 | `g_chief_gregor` | `monster_g_chief_gregor` | 적 전용 일반 | enemy-only normal |
| 남부 츠바이 협회 4과 그레고르 | `zwei4_gregor` | `zwei_gregor` | 플레이어 | player unit (ZWEI 3-cost, TREMOR) |
| 남부 리우 협회 6과 그레고르 | `liu6_gregor` | `liu_gregor` | 플레이어 | player unit (existing) |
| 라만차랜드 신부 그레고르 | `lamancha_priest_gregor` | `gregor_priest` | 플레이어 | player unit (existing); 3 forms: I (no prefix), II_ (star 2), III_ (star 3) |
| 료.고.파. 조수 그레고르 | `ryogopa_assistant_gregor` | `monster_ryogopa_assistant_gregor` | 적 전용 일반 | enemy-only normal |
| 밤의 송곳 카피타노 그레고르 | `night_awl_capitano_gregor` | `monster_night_awl_capitano_gregor` | 적 전용 엘리트 | enemy-only elite (CHARGE) |
| 불주먹 사무소 생존자 그레고르 | `firefist_survivor_gregor` | `monster_firefist_survivor_gregor` | 적 전용 일반 | enemy-only normal (BURN); has Skill3_Sprite pose |
| 로보토미 E.G.O 램프 그레고르 | `lobotomy_lamp_ego_gregor` | `monster_lobotomy_lamp_ego_gregor` | 적 전용 엘리트 | enemy-only elite (TREMOR) |
| 오트쿠튀르 르루주 B2F 타래둥지 그레고르 | `tarae_nest_b2f_gregor` | `monster_tarae_nest_b2f_gregor` | 적 전용 일반 | enemy-only normal; no Skill_*.gif; no Evade skill |
| 장미스패너 공방 해결사 그레고르 | `rose_spanner_fixer_gregor` | `monster_rose_spanner_fixer_gregor` | 적 전용 일반 | enemy-only normal; no Evade sprite |
| 새벽 사무소 대표 그레고르 | `dawn_office_head_gregor` | `monster_dawn_office_head_gregor` | 적 전용 엘리트 | enemy-only elite (RUPTURE); has Counter.gif |
| 쌍갈고리 해적단 부선장 그레고르 | `twin_hook_pirate_vice_gregor` | `monster_twin_hook_pirate_vice_gregor` | 적 전용 일반 | enemy-only normal (BLEED) |
| 에드가 가문 승계자 그레고르 | `edgar_heir_gregor` | `edgar_heir_gregor` | 플레이어 | player unit (WUTHERING 4-cost, SINKING, range 2) |
| 흑수 - 사 그레고르 | `heuksu_sa_gregor` | `monster_heuksu_sa_gregor` | 적 전용 엘리트 | enemy-only elite (BLEED); pack folder name has " - " |
| 흑운회 부조장 그레고르 | `heukunhoe_vice_gregor` | `monster_heukunhoe_vice_gregor` | 적 전용 일반 | enemy-only normal; folder was announced as 흑흑운회 부조장; actual name 흑운회 부조장 그레고르 |
| 검계 살수 돈키호테 | `gumgye_salsu_donquixote` | `monster_gumgye_salsu_donquixote` | 적 전용 일반 | enemy-only normal (POISE); z18 pack |
| LCB 수감자 돈키호테 | `lcb_donquixote` | `lcb_donquixote` | 플레이어 | player unit (existing lcb_donquixote, BLEED); pack has AF_2025 duplicates and Old_Idle_Sprite (ignored) |
| N사 중간 망치 돈키호테 | `n_hammer_donquixote` | `monster_n_hammer_donquixote` | 적 전용 일반 | enemy-only normal (TREMOR); skill files Skill1.gif (no underscore); no Evade sprite |
| T사 3등급 징수직 직원 돈키호테 | `t_collector_donquixote` | `monster_t_collector_donquixote` | 적 전용 일반 | enemy-only normal (CHARGE); Masked_ set used at star 2+; Special_Guard gif |
| W사 3등급 정리 요원 돈키호테 | `w_cleaner_donquixote` | `w_donquixote` | 플레이어 | player unit (existing w_donquixote, CHARGE) |
| 라만차랜드 실장 돈키호테 | `lamancha_jangsil_donquixote` | `monster_lamancha_jangsil_donquixote` | 적 전용 엘리트 | enemy-only elite (BLEED, strongest); Enhanced skill gifs; Clashable counter |
| 검지 대행자 - 개화 E.G.O 대행 돈키호테 | `gumji_proxy_donquixote` | `monster_gumji_proxy_donquixote` | 적 전용 엘리트 | enemy-only elite (SINKING); plain set lacks Skill_3, default is the Procuration_ set |
| 남부 섕크 협회 5과 부장 돈키호테 | `south_shank5_donquixote` | `monster_south_shank5_donquixote` | 적 전용 엘리트 | enemy-only elite (RUPTURE) |
| 남부 시 협회 5과 부장 돈키호테 | `south_si5_donquixote` | `monster_south_si5_donquixote` | 적 전용 엘리트 | enemy-only elite (BURN) |
| 동부 섕크 협회 3과 돈키호테 | `east_shank3_donquixote` | `monster_east_shank3_donquixote` | 적 전용 일반 | enemy-only normal (SINKING) |
| 오트쿠튀르 르누아르 브랜드 매니저 돈키호테 | `couture_renoir_donquixote` | `monster_couture_renoir_donquixote` | 적 전용 엘리트 | enemy-only elite (BLEED); plain full set |
| 중지 작은 아우 돈키호테 | `middle_finger_donquixote` | `monster_middle_finger_donquixote` | 적 전용 일반 | enemy-only normal (BURN); plain full set |
| 로보토미 E.G.O 사랑과 증오의 이름으로 돈키호테 | `lobotomy_love_hate_donquixote` | `monster_lobotomy_love_hate_donquixote` | 적 전용 엘리트 | enemy-only elite (RUPTURE, strongest); Skill_3-2 part; Reversed_ alternate set |
| 로보토미 E.G.O 초롱 돈키호테 | `lobotomy_lantern_donquixote` | `monster_lobotomy_lantern_donquixote` | 적 전용 엘리트 | enemy-only elite (TREMOR); plain full set |
| 쐐기 사무소 해결사 돈키호테 | `wedge_office_donquixote` | `monster_wedge_office_donquixote` | 적 전용 일반 | enemy-only normal (POISE); no Skill_3 (falls back to skill_2); Idle_2_Sprite pose |
| 흑수 - 미 돈키호테 | `heuksu_mi_donquixote` | `monster_heuksu_mi_donquixote` | 적 전용 일반 | enemy-only normal (RUPTURE, HEUKSU flavour); plain full set |
| N사 중간 망치 로쟈 | `n_hammer_rodion` | `monster_n_hammer_rodion` | 적 전용 일반 | enemy-only normal (TREMOR); no Evade sprite |
| R사 제 4무리 순록팀 로쟈 | `reindeer4_rodion` | `monster_reindeer4_rodion` | 적 전용 엘리트 | enemy-only elite (CHARGE); Helmet_ set at star 2+ |
| T사 2등급 징수직 직원 로쟈 | `t_collector2_rodion` | `monster_t_collector2_rodion` | 적 전용 일반 | enemy-only normal (BLEED) |
| 거미집 엄지 아비 로쟈 | `spider_thumb_rodion` | `monster_spider_thumb_rodion` | 적 전용 엘리트 | enemy-only elite (SINKING); every file has the same long English prefix (stripped by the importer) |
| LCCB 대리 로쟈 | `lccb_deputy_rodion` | `monster_lccb_deputy_rodion` | 적 전용 일반 | enemy-only normal (RUPTURE); no Evade sprite |
| 남부 리우 협회 4과 부장 로쟈 | `liu4_rodion` | `liu_roja` | 플레이어 | player unit (existing liu_roja) |
| 남부 츠바이 협회 5과 로쟈 | `zwei5_rodion` | `monster_zwei5_rodion` | 적 전용 엘리트 | enemy-only elite (TREMOR) |
| 라만차랜드 공주 로쟈 | `lamancha_princess_rodion` | `roja_princess` | 플레이어 | player unit (existing roja_princess); SPLIT PACK z41 + z42 (merged by the importer); 3 forms |
| 남부 디에치 협회 4과 로쟈 | `dh4_rodion` | `monster_dh4_rodion` | 적 전용 일반 | enemy-only normal (SINKING) |
| 오트쿠튀르 수선실 로쟈 | `couture_repair_rodion` | `monster_couture_repair_rodion` | 적 전용 일반 | enemy-only normal (POISE) |
| 로보토미 E.G.O 눈물로 벼려낸 검 로쟈 | `lobotomy_tears_sword_rodion` | `monster_lobotomy_tears_sword_rodion` | 적 전용 엘리트 | enemy-only elite (RUPTURE); despair variant = alternate idle only (Idle_Animation_Despair / Idle_Sprite_Despair) |
| 북부 제뱌찌 협회 3과 로쟈 | `zebazzi3_rodion` | `monster_zebazzi3_rodion` | 적 전용 일반 | enemy-only normal (BURN) |
| 약지 야수파 도슨트 로쟈 | `yakji_docent_rodion` | `monster_yakji_docent_rodion` | 적 전용 엘리트 | enemy-only elite (BLEED); SPLIT PACK z47 + z48 (merged); Masked_ set; Critique gifs; Mask_on |
| 흑운회 와카슈 로쟈 | `wakashu_rodion` | `monster_wakashu_rodion` | 적 전용 일반 | enemy-only normal (BLEED, HEUKSU flavour) |
| 장미스패너 공방 대표 로쟈 | `rose_spanner_head_rodion` | `monster_rose_spanner_head_rodion` | 적 전용 엘리트 | enemy-only elite (CHARGE); no Evade sprite |
| 흑수 - 사 로쟈 | `heuksu_sa_rodion` | `monster_heuksu_sa_rodion` | 적 전용 일반 | enemy-only normal (BLEED, HEUKSU flavour) |
| LCB 수감자 료슈 | `lcb_ryoshu` | `monster_lcb_ryoshu` | 적 전용 일반 | enemy-only normal (SINKING); pack has AF_2025 and C9_ duplicates (ignored) |
| N사 E.G.O 경멸, 경외 료슈 | `n_ego_ryoshu` | `monster_n_ego_ryoshu` | 적 전용 엘리트 | enemy-only elite (POISE); Gaze_ variant set (no skills, plain skills used) |
| LCCB 대리 료슈 | `lccb_deputy_ryoshu` | `monster_lccb_deputy_ryoshu` | 적 전용 일반 | enemy-only normal (CHARGE) |
| 20구 유로지비 료슈 | `district20_eurojibi_ryoshu` | `monster_district20_eurojibi_ryoshu` | 적 전용 일반 | enemy-only normal (BLEED) |
| 로보토미 E.G.O 잔향 · 외로움 료슈 | `lobotomy_loneliness_ego_ryoshu` | `monster_lobotomy_loneliness_ego_ryoshu` | 적 전용 엘리트 | enemy-only elite (TREMOR); has Skill_1_-_2 gif (ignored) |
| 남부 세븐 협회 6과 료슈 | `south_seven6_ryoshu` | `monster_south_seven6_ryoshu` | 적 전용 일반 | enemy-only normal (BURN) |
| 거미집의 검 료슈 | `spider_sword_ryoshu` | `monster_spider_sword_ryoshu` | 적 전용 일반 | enemy-only normal (BLEED); Skill_2_-_2 gif (ignored) |
| W사 3등급 정리 요원 료슈 | `w_cleaner_ryoshu` | `w_ryoshu` | 플레이어 | player unit (existing w_ryoshu, CHARGE) |
| 남부 리우 협회 4과 료슈 | `liu4_ryoshu` | `monster_liu4_ryoshu` | 적 전용 일반 | enemy-only normal (BURN) |
| 에드가 가문 치프 버틀러 료슈 | `edgar_butler_ryoshu` | `monster_edgar_butler_ryoshu` | 적 전용 엘리트 | enemy-only elite (SINKING) |
| 오트쿠튀르 르누아르 신발관 료슈 | `couture_renoir_shoe_ryoshu` | `monster_couture_renoir_shoe_ryoshu` | 적 전용 일반 | enemy-only normal (POISE) |
| 로보토미 E.G.O 적안 · 참회 료슈 | `lobotomy_red_eyes_ego_ryoshu` | `monster_lobotomy_red_eyes_ego_ryoshu` | 적 전용 엘리트 | enemy-only elite (RUPTURE); Alert_ and Devouring_ variant sets (long E.G.O prefixed names) |
| 료.고.파. 주방장 료슈 | `ryogopa_chef_ryoshu` | `monster_ryogopa_chef_ryoshu` | 적 전용 일반 | enemy-only normal (POISE); no Evade gif |
| 흑수 - 묘 료슈 | `heuksu_mao_ryoshu` | `monster_heuksu_mao_ryoshu` | 적 전용 일반 | enemy-only normal (RUPTURE, HEUKSU flavour); Heishou_Pack Counter file ignored |
| 흑운회 와카슈 료슈 | `heukunhoe_wakashu_ryoshu` | `monster_heukunhoe_wakashu_ryoshu` | 적 전용 일반 | enemy-only normal (BLEED, HEUKSU flavour) |
| 홍원 방랑무사 료슈 | `hongwon_wanderer_ryoshu` | `monster_hongwon_wanderer_ryoshu` | 적 전용 일반 | enemy-only normal (RUPTURE, HONGWON flavour) |
| R사 제 4무리 코뿔소팀 뫼르소 | `r4_rhino_meursault` | `monster_r4_rhino_meursault` | 적 전용 일반 | enemy-only normal (CHARGE); generated by gen_persona_rows.py |
| N사 큰 망치 뫼르소 | `n_big_hammer_meursault` | `monster_n_big_hammer_meursault` | 적 전용 일반 | enemy-only normal (BURN); generated by gen_persona_rows.py |
| W사 2등급 정리 요원 뫼르소 | `w2_meursault` | `monster_w2_meursault` | 적 전용 일반 | enemy-only normal (CHARGE); generated by gen_persona_rows.py |
| LCB 수감자 뫼르소 | `lcb_meursault` | `lcb_meursault` | 플레이어 | player unit (explicit mapping, generated) |
| 라만차랜드 왕자 뫼르소 | `lamancha_prince_meursault` | `monster_lamancha_prince_meursault` | 적 전용 엘리트 | enemy-only elite (BLEED); generated by gen_persona_rows.py |
| 동부 엄지 카포 IIII 뫼르소 | `east_thumb_capo_meursault` | `monster_east_thumb_capo_meursault` | 적 전용 엘리트 | enemy-only elite (BURN); generated by gen_persona_rows.py |
| LCB 수감자 이스마엘 | `lcb_ishmael` | `monster_lcb_ishmael` | 적 전용 일반 | enemy-only normal (BURN); generated by gen_persona_rows.py |
| LCD 현장추리팀 이스마엘 | `lcd_detective_ishmael` | `monster_lcd_detective_ishmael` | 적 전용 일반 | enemy-only normal (BURN); generated by gen_persona_rows.py |
| LCCB 대리 이스마엘 | `lccb_deputy_ishmael` | `monster_lccb_deputy_ishmael` | 적 전용 일반 | enemy-only normal (BURN); generated by gen_persona_rows.py |
| R사 제 4무리 순록팀 이스마엘 | `r4_reindeer_ishmael` | `monster_r4_reindeer_ishmael` | 적 전용 일반 | enemy-only normal (CHARGE); generated by gen_persona_rows.py |
| 오트쿠튀르 르루주 부티크 이스마엘 | `couture_rouge_boutique_ishmael` | `monster_couture_rouge_boutique_ishmael` | 적 전용 일반 | enemy-only normal (BURN); generated by gen_persona_rows.py |
| 피쿼드호 선장 이스마엘 | `pequod_captain_ishmael` | `monster_pequod_captain_ishmael` | 적 전용 엘리트 | enemy-only elite (BURN); generated by gen_persona_rows.py |
| 정사무소 대표 이스마엘 | `jeong_head_ishmael` | `monster_jeong_head_ishmael` | 적 전용 엘리트 | enemy-only elite (BURN); generated by gen_persona_rows.py |
| 피쿼드호 작살잡이 히스클리프 | `pequod_harpooner_heathcliff` | `monster_pequod_harpooner_heathcliff` | 적 전용 엘리트 | enemy-only elite (CHARGE); generated by gen_persona_rows.py |
| 중지 작은 형님 히스클리프 | `middle_finger_little_heathcliff` | `monster_middle_finger_little_heathcliff` | 적 전용 일반 | enemy-only normal (CHARGE); generated by gen_persona_rows.py |
| 홍원 군주 홍루 | `hongwon_lord_hong_lu` | `monster_hongwon_lord_hong_lu` | 적 전용 엘리트 | enemy-only elite (RUPTURE); generated by gen_persona_rows.py |
| 흑운회 와카슈 홍루 | `heukunhoe_wakashu_hong_lu` | `monster_heukunhoe_wakashu_hong_lu` | 적 전용 일반 | enemy-only normal (RUPTURE); generated by gen_persona_rows.py |
| 남부 시 협회 5과 히스클리프 | `south_si5_heathcliff` | `monster_south_si5_heathcliff` | 적 전용 일반 | enemy-only normal (BURN); generated by gen_persona_rows.py |
| 남부 세븐 협회 4과 히스클리프 | `south_seven4_heathcliff` | `monster_south_seven4_heathcliff` | 적 전용 일반 | enemy-only normal (BURN); generated by gen_persona_rows.py |
| 남부 외우피 협회 3과 히스클리프 | `south_ouphi3_heathcliff` | `monster_south_ouphi3_heathcliff` | 적 전용 일반 | enemy-only normal (CHARGE); generated by gen_persona_rows.py |
| 로보토미 E.G.O 여우비 히스클리프 | `lobotomy_ego_foxrain_heathcliff` | `monster_lobotomy_ego_foxrain_heathcliff` | 적 전용 엘리트 | enemy-only elite (CHARGE); generated by gen_persona_rows.py |
| W사 4등급 정리 요원 - CCA 히스클리프 | `w4_heathcliff` | `monster_w4_heathcliff` | 적 전용 일반 | enemy-only normal (CHARGE); generated by gen_persona_rows.py |
| 거미집 엄지 제자 히스클리프 | `spider_thumb_disciple_heathcliff` | `monster_spider_thumb_disciple_heathcliff` | 적 전용 일반 | enemy-only normal (BLEED); generated by gen_persona_rows.py |
| 남부 리우 협회 4과 이스마엘 | `liu_ishmael` | `liu_ishmael` | 플레이어 | player unit (explicit mapping, generated) |
| 가주 후보 이스마엘 | `heir_candidate_ishmael` | `monster_heir_candidate_ishmael` | 적 전용 일반 | enemy-only normal (BURN); generated by gen_persona_rows.py |
| 거미집 중지 제자 이스마엘 | `spider_middle_finger_disciple_ishmael` | `monster_spider_middle_finger_disciple_ishmael` | 적 전용 일반 | enemy-only normal (BLEED); generated by gen_persona_rows.py |
| 남부 시 협회 5과 이스마엘 | `south_si5_ishmael` | `monster_south_si5_ishmael` | 적 전용 일반 | enemy-only normal (BURN); generated by gen_persona_rows.py |
| G사 부장 오티스 | `g_otis` | `monster_g_otis` | 적 전용 엘리트 | enemy-only elite (BLEED); generated by gen_persona_rows.py |
| T사 3등급 강력징수직 직원 오티스 | `t_otis` | `monster_t_otis` | 적 전용 일반 | enemy-only normal (CHARGE); generated by gen_persona_rows.py |
| W사 3등급 정리 요원 팀장 오티스 | `w_otis` | `monster_w_otis` | 적 전용 일반 | enemy-only normal (CHARGE); generated by gen_persona_rows.py |
| LCB 수감자 오티스 | `lcb_otis` | `monster_lcb_otis` | 적 전용 일반 | enemy-only normal (BLEED); generated by gen_persona_rows.py |
| LCA 우제트 선봉 3팀 팀장 오티스 | `lca_uzette_vanguard3_otis` | `monster_lca_uzette_vanguard3_otis` | 적 전용 일반 | enemy-only normal (BLEED); generated by gen_persona_rows.py |
| 거미집 약지 제자 파우스트 | `spider_ring_finger_disciple_faust` | `monster_spider_ring_finger_disciple_faust` | 적 전용 일반 | enemy-only normal (BLEED); generated by gen_persona_rows.py |
| 검지 수행자 【쪽지】 파우스트 | `index_finger_ascetic_faust` | `monster_index_finger_ascetic_faust` | 적 전용 일반 | enemy-only normal (CHARGE); generated by gen_persona_rows.py |
| 검계 살수 파우스트 | `gumgye_salsu_faust` | `monster_gumgye_salsu_faust` | 적 전용 일반 | enemy-only normal (POISE); generated by gen_persona_rows.py |
| 남부 세븐 협회 4과 파우스트 | `south_seven4_faust` | `monster_south_seven4_faust` | 적 전용 일반 | enemy-only normal (BURN); generated by gen_persona_rows.py |
| 서부 츠바이 협회 3과 싱클레어 | `west_zwei3_sinclair` | `monster_west_zwei3_sinclair` | 적 전용 일반 | enemy-only normal (TREMOR); generated by gen_persona_rows.py |
| 쐐기 사무소 해결사 싱클레어 | `wedge_fixer_sinclair` | `monster_wedge_fixer_sinclair` | 적 전용 일반 | enemy-only normal (TREMOR); generated by gen_persona_rows.py |
| 북부 제뱌찌 협회 3과 싱클레어 | `north_zebazzi3_sinclair` | `monster_north_zebazzi3_sinclair` | 적 전용 일반 | enemy-only normal (TREMOR); generated by gen_persona_rows.py |
| 마리아치 보스 싱클레어 | `mariachi_boss_sinclair` | `monster_mariachi_boss_sinclair` | 적 전용 엘리트 | enemy-only elite (TREMOR); generated by gen_persona_rows.py |
| 새벽 사무소 해결사 싱클레어 | `dawn_fixer_sinclair` | `monster_dawn_fixer_sinclair` | 적 전용 일반 | enemy-only normal (TREMOR); generated by gen_persona_rows.py |
| 로보토미 E.G.O 후회 파우스트 | `lobotomy_ego_regret_faust` | `monster_lobotomy_ego_regret_faust` | 적 전용 엘리트 | enemy-only elite (CHARGE); generated by gen_persona_rows.py |
| 남부 츠바이 협회 4과 파우스트 | `south_zwei4_faust` | `monster_south_zwei4_faust` | 적 전용 일반 | enemy-only normal (TREMOR); generated by gen_persona_rows.py |
| 멀티크랙 사무소 대표 파우스트 | `multicrack_head_faust` | `monster_multicrack_head_faust` | 적 전용 엘리트 | enemy-only elite (CHARGE); generated by gen_persona_rows.py |
| 동부 시 협회 3과 파우스트 | `east_si3_faust` | `monster_east_si3_faust` | 적 전용 일반 | enemy-only normal (BURN); generated by gen_persona_rows.py |
| 20구 유로지비 홍루 | `district20_eurojibi_hong_lu` | `monster_district20_eurojibi_hong_lu` | 적 전용 일반 | enemy-only normal (RUPTURE); generated by gen_persona_rows.py |
| K사 3등급 적출직 직원 홍루 | `k_extractor_hong_lu` | `monster_k_extractor_hong_lu` | 적 전용 일반 | enemy-only normal (RUPTURE); generated by gen_persona_rows.py |
| LCB 수감자 홍루 | `lcb_hong_lu` | `monster_lcb_hong_lu` | 적 전용 일반 | enemy-only normal (RUPTURE); generated by gen_persona_rows.py |
| R사 제 4무리 순록팀 홍루 | `r4_reindeer_hong_lu` | `monster_r4_reindeer_hong_lu` | 적 전용 일반 | enemy-only normal (CHARGE); generated by gen_persona_rows.py |
| 데드레빗츠 보스 뫼르소 | `deadrabbits_boss_meursault` | `monster_deadrabbits_boss_meursault` | 적 전용 엘리트 | enemy-only elite (BURN); generated by gen_persona_rows.py |
| 남부 리우 협회 6과 뫼르소 | `south_liu6_meursault` | `monster_south_liu6_meursault` | 적 전용 일반 | enemy-only normal (BURN); generated by gen_persona_rows.py |
| 남부 디에치 협회 4과 부장 뫼르소 | `south_dieci4_meursault` | `monster_south_dieci4_meursault` | 적 전용 엘리트 | enemy-only elite (BURN); generated by gen_persona_rows.py |
| 검계 우두머리 뫼르소 | `gumgye_boss_meursault` | `monster_gumgye_boss_meursault` | 적 전용 엘리트 | enemy-only elite (POISE); generated by gen_persona_rows.py |
| 워더링하이츠 버틀러 파우스트 | `wuthering_butler_faust` | `monster_wuthering_butler_faust` | 적 전용 일반 | enemy-only normal (SINKING); generated by gen_persona_rows.py |
| 새벽 사무소 해결사 파우스트 | `dawn_fixer_faust` | `monster_dawn_fixer_faust` | 적 전용 일반 | enemy-only normal (CHARGE); generated by gen_persona_rows.py |
| 쥐는 자 파우스트 | `grasp_faust` | `monster_grasp_faust` | 적 전용 일반 | enemy-only normal (CHARGE); generated by gen_persona_rows.py |
| 흑수 - 묘 필두 파우스트 | `heuksu_mao_chief_faust` | `monster_heuksu_mao_chief_faust` | 적 전용 엘리트 | enemy-only elite (RUPTURE); generated by gen_persona_rows.py |
| 살아남은 로보토미 직원 파우스트 | `survivor_lobotomy_faust` | `monster_survivor_lobotomy_faust` | 적 전용 일반 | enemy-only normal (CHARGE); generated by gen_persona_rows.py |
| 거미집 중지 아비 오티스 | `spider_middle_finger_abi_otis` | `monster_spider_middle_finger_abi_otis` | 적 전용 엘리트 | enemy-only elite (BLEED); generated by gen_persona_rows.py |
| 검계 살수 오티스 | `gumgye_salsu_otis` | `monster_gumgye_salsu_otis` | 적 전용 일반 | enemy-only normal (POISE); generated by gen_persona_rows.py |
| 남부 섕크 협회 4과 오티스 | `south_shank4_otis` | `monster_south_shank4_otis` | 적 전용 일반 | enemy-only normal (TREMOR); generated by gen_persona_rows.py |
| 와일드헌트 히스클리프 | `wildhunt_heathcliff` | `monster_wildhunt_heathcliff` | 적 전용 엘리트 | enemy-only elite (CHARGE); generated by gen_persona_rows.py |
| 에드가 가문 버틀러 이스마엘 | `edgar_butler_ishmael` | `monster_edgar_butler_ishmael` | 적 전용 일반 | enemy-only normal (SINKING); generated by gen_persona_rows.py |
| 서부 츠바이 협회 3과 이스마엘 | `west_zwei3_ishmael` | `monster_west_zwei3_ishmael` | 적 전용 일반 | enemy-only normal (TREMOR); generated by gen_persona_rows.py |
| 어금니 보트 센터 해결사 이스마엘 | `fang_fixer_ishmael` | `monster_fang_fixer_ishmael` | 적 전용 일반 | enemy-only normal (BURN); generated by gen_persona_rows.py |
| 로보토미 E.G.O 출렁임 이스마엘 | `lobotomy_ego_wobble_ishmael` | `monster_lobotomy_ego_wobble_ishmael` | 적 전용 엘리트 | enemy-only elite (BURN); generated by gen_persona_rows.py |
| S사 추노꾼 홍루 | `s_bounty_hong_lu` | `monster_s_bounty_hong_lu` | 적 전용 일반 | enemy-only normal (RUPTURE); generated by gen_persona_rows.py |
| W사 2등급 정리 요원 홍루 | `w2_hong_lu` | `monster_w2_hong_lu` | 적 전용 일반 | enemy-only normal (CHARGE); generated by gen_persona_rows.py |
| 갈고리 사무소 해결사 홍루 | `hook_fixer_hong_lu` | `monster_hook_fixer_hong_lu` | 적 전용 일반 | enemy-only normal (RUPTURE); generated by gen_persona_rows.py |
| 서부 섕크 협회 3과 뫼르소 | `west_shank3_meursault` | `monster_west_shank3_meursault` | 적 전용 일반 | enemy-only normal (TREMOR); generated by gen_persona_rows.py |
| 약지 야수파 스튜던트 뫼르소 | `ring_finger_fauve_student_meursault` | `monster_ring_finger_fauve_student_meursault` | 적 전용 일반 | enemy-only normal (BURN); generated by gen_persona_rows.py |
| 로보토미 E.G.O 호넷【변조】 뫼르소 | `lobotomy_ego_hornet_meursault` | `monster_lobotomy_ego_hornet_meursault` | 적 전용 엘리트 | enemy-only elite (BURN); generated by gen_persona_rows.py |
| 장미스패너 공방 해결사 뫼르소 | `rose_spanner_workshop_fixer_meursault` | `monster_rose_spanner_workshop_fixer_meursault` | 적 전용 일반 | enemy-only normal (BURN); generated by gen_persona_rows.py |
| 어금니 보트 센터 해결사 싱클레어 | `fang_fixer_sinclair` | `monster_fang_fixer_sinclair` | 적 전용 일반 | enemy-only normal (TREMOR); generated by gen_persona_rows.py |
| 오트쿠튀르 르루주 붉은 신 싱클레어 | `couture_rouge_sinclair` | `monster_couture_rouge_sinclair` | 적 전용 일반 | enemy-only normal (TREMOR); generated by gen_persona_rows.py |
| 워더링하이츠 치프 버틀러 오티스 | `wuthering_chief_butler_otis` | `monster_wuthering_chief_butler_otis` | 적 전용 일반 | enemy-only normal (SINKING); generated by gen_persona_rows.py |
| 흑수 - 묘 오티스 | `heuksu_mao_otis` | `monster_heuksu_mao_otis` | 적 전용 일반 | enemy-only normal (RUPTURE); generated by gen_persona_rows.py |
| 어금니 사무소 해결사 오티스 | `fang_fixer_otis` | `monster_fang_fixer_otis` | 적 전용 일반 | enemy-only normal (BLEED); generated by gen_persona_rows.py |
| 라만차랜드 이발사 오티스 | `otis_barber` | `otis_barber` | 플레이어 | player unit (explicit mapping, generated) |
| 약지 점묘파 스튜던트 오티스 | `ring_finger_pointillist_student_otis` | `monster_ring_finger_pointillist_student_otis` | 적 전용 일반 | enemy-only normal (BLEED); generated by gen_persona_rows.py |
| 쐐기 사무소 대표 오티스 | `wedge_head_otis` | `monster_wedge_head_otis` | 적 전용 엘리트 | enemy-only elite (BLEED); generated by gen_persona_rows.py |
| 로보토미 E.G.O 마탄 오티스 | `lobotomy_ego_matan_otis` | `monster_lobotomy_ego_matan_otis` | 적 전용 엘리트 | enemy-only elite (BLEED); generated by gen_persona_rows.py |
| 남부 세븐 협회 6과 부장 오티스 | `south_seven6_otis` | `monster_south_seven6_otis` | 적 전용 엘리트 | enemy-only elite (BURN); generated by gen_persona_rows.py |
| LCB 수감자 히스클리프 | `lcb_heathcliff` | `lcb_heathcliff` | 플레이어 | player unit (explicit mapping, generated) |
| N사 작은 망치 히스클리프 | `n_little_hammer_heathcliff` | `monster_n_little_hammer_heathcliff` | 적 전용 일반 | enemy-only normal (CHARGE); generated by gen_persona_rows.py |
| R사 제 4무리 토끼팀 히스클리프 | `r4_rabbit_heathcliff` | `monster_r4_rabbit_heathcliff` | 적 전용 엘리트 | enemy-only elite (CHARGE); generated by gen_persona_rows.py |
| LCB 수감자 로쟈 | `lcb_rodion` | `monster_lcb_rodion` | 적 전용 일반 | enemy-only normal (BURN); generated by gen_persona_rows.py |
| LCE E.G.O 홍염살 파우스트 | `lce_ego_hongyeomsal_faust` | `monster_lce_ego_hongyeomsal_faust` | 적 전용 엘리트 | enemy-only elite (CHARGE); generated by gen_persona_rows.py |
| LCB 수감자 파우스트 | `lcb_faust` | `monster_lcb_faust` | 적 전용 일반 | enemy-only normal (CHARGE); generated by gen_persona_rows.py |
| W사 2등급 정리 요원 파우스트 | `w_faust` | `w_faust` | 플레이어 | player unit (explicit mapping, generated) |
| 중지 작은 아우 싱클레어 | `middle_finger_little_sinclair` | `monster_middle_finger_little_sinclair` | 적 전용 일반 | enemy-only normal (TREMOR); generated by gen_persona_rows.py |
| 흑수 - 유 싱클레어 | `heuksu_yu_sinclair` | `monster_heuksu_yu_sinclair` | 적 전용 일반 | enemy-only normal (RUPTURE); generated by gen_persona_rows.py |
| 쥐어들 자 싱클레어 | `grasp_sinclair` | `monster_grasp_sinclair` | 적 전용 일반 | enemy-only normal (TREMOR); generated by gen_persona_rows.py |
| 흑운회 와카슈 히스클리프 | `heukunhoe_wakashu_heathcliff` | `monster_heukunhoe_wakashu_heathcliff` | 적 전용 일반 | enemy-only normal (RUPTURE); generated by gen_persona_rows.py |
| 흑수 - 유 필두 히스클리프 | `heuksu_yu_chief_heathcliff` | `monster_heuksu_yu_chief_heathcliff` | 적 전용 엘리트 | enemy-only elite (RUPTURE); generated by gen_persona_rows.py |
| 마침표 사무소 해결사 히스클리프 | `period_fixer_heathcliff` | `monster_period_fixer_heathcliff` | 적 전용 일반 | enemy-only normal (CHARGE); generated by gen_persona_rows.py |
| 오트쿠튀르 르루주 바느질의 왕 히스클리프 | `couture_rouge_sewing_king_heathcliff` | `monster_couture_rouge_sewing_king_heathcliff` | 적 전용 엘리트 | enemy-only elite (CHARGE); generated by gen_persona_rows.py |
| 멀티크랙 사무소 해결사 히스클리프 | `multicrack_fixer_heathcliff` | `monster_multicrack_fixer_heathcliff` | 적 전용 일반 | enemy-only normal (CHARGE); generated by gen_persona_rows.py |
| 동부 섕크 협회 3과 홍루 | `east_shank3_hong_lu` | `monster_east_shank3_hong_lu` | 적 전용 일반 | enemy-only normal (TREMOR); generated by gen_persona_rows.py |
| 남부 디에치 협회 4과 홍루 | `south_dieci4_hong_lu` | `monster_south_dieci4_hong_lu` | 적 전용 일반 | enemy-only normal (RUPTURE); generated by gen_persona_rows.py |
| 남부 리우 협회 5과 홍루 | `south_liu5_hong_lu` | `monster_south_liu5_hong_lu` | 적 전용 일반 | enemy-only normal (BURN); generated by gen_persona_rows.py |
| 거미집 약지 아비 홍루 | `spider_ring_finger_abi_hong_lu` | `monster_spider_ring_finger_abi_hong_lu` | 적 전용 일반 | enemy-only normal (BLEED); generated by gen_persona_rows.py |
| 남부 츠바이 협회 6과 싱클레어 | `south_zwei6_sinclair` | `monster_south_zwei6_sinclair` | 적 전용 일반 | enemy-only normal (TREMOR); generated by gen_persona_rows.py |
| 거미집 소지 제자 싱클레어 | `spider_sojae_disciple_sinclair` | `monster_spider_sojae_disciple_sinclair` | 적 전용 일반 | enemy-only normal (BLEED); generated by gen_persona_rows.py |
| LCB 수감자 싱클레어 | `lcb_sinclair` | `monster_lcb_sinclair` | 적 전용 일반 | enemy-only normal (TREMOR); generated by gen_persona_rows.py |
| 동부 엄지 솔다토 II 싱클레어 | `east_thumb_soldato_sinclair` | `monster_east_thumb_soldato_sinclair` | 적 전용 일반 | enemy-only normal (TREMOR); generated by gen_persona_rows.py |
| 검계 살수 싱클레어 | `gumgye_salsu_sinclair` | `monster_gumgye_salsu_sinclair` | 적 전용 일반 | enemy-only normal (POISE); generated by gen_persona_rows.py |
| 로보토미 E.G.O 홍적 싱클레어 | `lobotomy_ego_hongjeok_sinclair` | `monster_lobotomy_ego_hongjeok_sinclair` | 적 전용 엘리트 | enemy-only elite (TREMOR); generated by gen_persona_rows.py |
| 남부 섕크 협회 4과 부장 싱클레어 | `south_shank4_sinclair` | `monster_south_shank4_sinclair` | 적 전용 엘리트 | enemy-only elite (TREMOR); generated by gen_persona_rows.py |
| 중지 작은 아우 뫼르소 | `middle_finger_little_meursault` | `monster_middle_finger_little_meursault` | 적 전용 일반 | enemy-only normal (BURN); generated by gen_persona_rows.py |
| 흑운회 부조장 이스마엘 | `heukunhoe_vice_ishmael` | `monster_heukunhoe_vice_ishmael` | 적 전용 일반 | enemy-only normal (RUPTURE); generated by gen_persona_rows.py |
| 오트쿠튀르 르누아르 3F 방송실 홍루 | `couture_renoir_broadcast_hong_lu` | `monster_couture_renoir_broadcast_hong_lu` | 적 전용 일반 | enemy-only normal (RUPTURE); generated by gen_persona_rows.py |
| 마침표 사무소 대표 홍루 | `period_head_hong_lu` | `monster_period_head_hong_lu` | 적 전용 엘리트 | enemy-only elite (RUPTURE); generated by gen_persona_rows.py |
| 송곳니 사냥 사무소 해결사 홍루 | `fangs_hunt_fixer_hong_lu` | `monster_fangs_hunt_fixer_hong_lu` | 적 전용 일반 | enemy-only normal (RUPTURE); generated by gen_persona_rows.py |
| 콩콩이파 두목 홍루 | `kongkong_boss_hong_lu` | `monster_kongkong_boss_hong_lu` | 적 전용 엘리트 | enemy-only elite (RUPTURE); generated by gen_persona_rows.py |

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

### Godot에서 실행과 빌드

- 에디터와 `godot --path .` 실행: `SpriteLibrary._root_dir()`가 `res://assets/sprites`를 읽습니다. 임포트하지 않으므로 PNG 파일을 그대로 `Image.load_from_file`로 엽니다.
- 데스크톱 빌드: 비에디터 실행에서는 실행 파일 옆의 `assets/sprites/`를 먼저 찾고, 없으면 `res://assets/sprites`로 되돌아갑니다. 스프라이트 PNG는 Godot 기본 설정상 리소스가 아니므로 PCK에 들어가지 않는 것이 기본 동작입니다 (실제 익스포트로 확인하지는 않았습니다). 따라서 배포 빌드에는 실행 파일 옆에 `assets/sprites/`를 복사해야 스킨이 나옵니다. 없으면 플레이트 드로잉으로 동작합니다.
- 익스포트 프리셋(`export_presets.cfg`)은 저장소에 없습니다.
- 웹 빌드: 로컬 파일 시스템 접근이 없어 이 로더로는 스프라이트를 읽을 수 없습니다 (검증하지 않음). 웹용 스프라이트는 별도 방식이 필요합니다.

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
- `state_scale_by_form`: `{"1": {...}, "2": {...}, "3": {...}}` 처럼 폼(I/II/III)별로 상태 배율을 곱합니다. 폼마다 원본 캔버스·이펙트 크기가 달라 persona 전체 배율로는 맞지 않을 때 씁니다 (예: 라만차랜드 이발사 오티스). persona 전체 `state_scale`을 먼저 곱하고, 그 위에 해당 폼 값을 곱합니다.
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

- `lcb_heathcliff`: 기본 세트에는 스킬 gif가 없어서 `default_variant: "remember"`로 `lcb_heathcliff__remember`를 기본 외형으로 씁니다. 이 변형에는 `dead`가 없어 기본 세트의 `dead`를 씁니다 (폴백). skill_2/skill_3는 몸 높이 맞춤용으로 `state_scale` 1.16/1.19가 들어 있습니다.
- 오티스(이발사): 폼별 `state_scale_by_form`으로 스킬 1~3의 발·몸 높이를 idle과 맞춥니다. 세 폼 모두 스킬 그림의 캐릭터 높이 비가 idle의 1.00입니다. 폼 III의 skill_3는 배율이 약 5.2라 원본 이펙트(붉은 칼날)도 같이 커 보입니다 (원본 그림의 이펙트 크기).
- `w_faust`: skill_3 배율 1.28 (`state_scale`). skill_1 중간 프레임의 흐림·휘두름 이펙트는 원본 그림입니다.
- 독립 측정 도구(`sprite_size_measure.py`)는 스킬 프레임의 알파 픽셀에 이펙트가 섞여 스킬 몸 높이를 크게 잡습니다 (오티스 스킬 약 215 px, 실제 캐릭터 약 120 px). 위의 캐릭터 높이 비(`figure` 기준)와 시트 육안 확인을 기준으로 합니다.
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
