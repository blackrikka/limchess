# 스프라이트 임포트 가이드

팬 제작 게임용으로 받은 스프라이트 팩을 `assets/sprites/`에 변환해 두고, 런타임에 `SpriteLibrary`가 읽어 유닛 뷰에 씁니다. 에셋이 없으면 모든 호출이 `false`/`null`/빈 값을 돌려주고, 게임은 기존 플레이스홀더 드로잉으로 동작합니다.

## 라이선스 / 배포 주의

- 원본 스프라이트는 공식 자산(림버스 컴퍼니)입니다. 설계 문서상 재배포가 금지되어 있으므로 **`assets/sprites/`는 `.gitignore`에 있어 커밋되지 않습니다.** 로컬에서만 쓰세요.
- 공개 배포 전에는 반드시 팬 제작 아트로 교체하세요. 이 디렉터리를 그대로 포함한 빌드나 저장소를 공개하면 안 됩니다.
- 원본 zip과 임포트 결과물을 저장소 밖(스크래치패드 등)에 두세요.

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
- `note`: 사람이 읽는 메모 (JSON 주석 대용). 임포트는 무시합니다.
- 맵에 없는 폴더는 ASCII 슬러그 키(영문/숫자가 없으면 폴더 이름의 해시)로 `unit_id: null`이 되어 임포트되고 경고가 출력됩니다. 이 경우 맵에 추가하세요.
- 유닛 연결: `unit_id`를 바꾸고 다시 임포트하면 `skins.json`이 갱신됩니다. 한 유닛에 여러 폼이 있으면 같은 `unit_id`를 가진 persona 하나만 두고 폼은 폴더 안에서 처리합니다.

`skins.json`은 `{ "unit_id": "persona_key" }` 형태이며, `unit_id`가 있는 항목으로만 만들어집니다.

## 현재 매핑 (persona 17종)

| 폴더 이름 | persona_key | unit_id | 구분 |
|---|---|---|---|
| 에드가 가문 승계자 그레고르 | `edgar_heir_gregor` | `edgar_heir_gregor` | 플레이어 |
| 라만차랜드 신부 그레고르 | `lamancha_priest_gregor` | `gregor_priest` | 플레이어 |
| LCB 수감자 그레고르 | `lcb_gregor` | `lcb_gregor` | 플레이어 |
| 남부 리우 협회 6과 그레고르 | `liu6_gregor` | `liu_gregor` | 플레이어 |
| 새벽 사무소 대표 그레고르 | `dawn_office_head_gregor` | `monster_dawn_office_head_gregor` | 적 전용 |
| 불주먹 사무소 생존자 그레고르 | `firefist_survivor_gregor` | `monster_firefist_survivor_gregor` | 적 전용 |
| G사 일등대리 그레고르 | `g_chief_gregor` | `monster_g_chief_gregor` | 적 전용 |
| 흑수 - 사 그레고르 | `heuksu_sa_gregor` | `monster_heuksu_sa_gregor` | 적 전용 |
| 흑운회 부조장 그레고르 | `heukunhoe_vice_gregor` | `monster_heukunhoe_vice_gregor` | 적 전용 |
| LCE E.G.O AEDD 그레고르 | `lce_ego_aedd_gregor` | `monster_lce_ego_aedd_gregor` | 적 전용 |
| 로보토미 E.G.O 램프 그레고르 | `lobotomy_lamp_ego_gregor` | `monster_lobotomy_lamp_ego_gregor` | 적 전용 |
| 밤의 송곳 카피타노 그레고르 | `night_awl_capitano_gregor` | `monster_night_awl_capitano_gregor` | 적 전용 |
| 장미스패너 공방 해결사 그레고르 | `rose_spanner_fixer_gregor` | `monster_rose_spanner_fixer_gregor` | 적 전용 |
| 료.고.파. 조수 그레고르 | `ryogopa_assistant_gregor` | `monster_ryogopa_assistant_gregor` | 적 전용 |
| 오트쿠튀르 르루주 B2F 타래둥지 그레고르 | `tarae_nest_b2f_gregor` | `monster_tarae_nest_b2f_gregor` | 적 전용 |
| 쌍갈고리 해적단 부선장 그레고르 | `twin_hook_pirate_vice_gregor` | `monster_twin_hook_pirate_vice_gregor` | 적 전용 |
| 남부 츠바이 협회 4과 그레고르 | `zwei4_gregor` | `zwei_gregor` | 플레이어 |

- 플레이어 유닛 3종(`lcb_gregor`, `zwei_gregor`, `edgar_heir_gregor`)은 로스터에 추가된 신규 유닛입니다. 나머지 `liu_gregor`, `gregor_priest`는 기존 유닛입니다.
- `monster_*`는 적 전용 유닛(상점 제외)입니다. 유닛 ID와 persona 매핑은 `tools/persona_map.json`이 기준입니다.
- 한 유닛에는 persona 하나만 연결합니다. 폼(II/III)은 같은 폴더 안에서 처리합니다.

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

- `has_skin(unit_id, star=1) -> bool`
- `get_frames(unit_id, star=1) -> SpriteFrames` (캐시됨, 이미지는 `Image.load_from_file` + `ImageTexture`, 없으면 `null`)
- `get_unit_meta(unit_id, star=1) -> Dictionary` (`get_meta`는 Godot `Object.get_meta`와 충돌하므로 사용 불가)
- `get_offset(unit_id, anim, star=1) -> Vector2`
- `get_scale_for_height(unit_id, target_px, star=1) -> float` (idle이 `target_px`가 되는 배율)
- `skill_hit_times(unit_id, skill_idx, star=1) -> Array[float]`
- `has_real_state(unit_id, anim, star=1) -> bool` (폴백이 아닌 실제 상태인지)
- `get_missing_states(unit_id, star=1) -> Array`
- `resolve_state(states, anim) -> String`: 폴백 체인을 따라 실제 상태 이름을 찾습니다.

애니메이션 이름: `idle`, `move`, `hurt`, `guard`, `evade`, `dead`, `skill_1`, `skill_2`, `skill_3`, `skill3_pose`, `counter`.
- 루프: `idle`, `move`. 나머지는 1회 재생.
- 폴백: `move`/`hurt`/`guard` -> idle, `evade` -> guard -> idle, `dead` -> hurt -> idle, `skill_1..3`/`skill3_pose` -> idle, `counter` -> skill_1 -> idle. 스킬이 없을 때 절차적 돌진 등은 `has_real_state`로 판단하세요.
- 프레임 시간은 `durations_ms`를 쓰며, 애니메이션 속도 1000fps에 프레임 배율로 넣어 재생 시간이 ms와 같게 맞춰져 있습니다.

## 검증

개발용 체크 씬(헤드리스):

```bash
godot --headless --path . --import
godot --headless --path . res://scripts/dev/sprite_library_check.tscn
```

`liu_gregor` 애니메이션 목록과 `gregor_priest`의 star 1~3 폼 정보를 출력하고 종료합니다.

참고: 프로젝트에 다른 autoload 오류가 있으면 씬이 멈출 수 있습니다. 그때는 `sprite_library.gd`와 체크 스크립트만 복사한 최소 프로젝트에서 실행해 보세요.
