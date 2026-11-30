# Limbus Mirror Board (MVP)

림버스 컴퍼니 세계관을 차용한 팬 메이드 오토배틀러 프로토타입입니다. Godot 4.3 (GDScript)로 작성되었고, 1개 층 · 12종 유닛 · 시너지 · 상점 · 사건 · 정비소 · 보스로 구성된 MVP 범위를 다룹니다. 구현 규칙과 파일 소유권은 `docs/MVP_CONTRACT.md`를 기준으로 합니다.

## 실행 방법 (Godot 4.3)

1. Godot 4.3 이상(표준 버전, GL Compatibility 렌더러 사용)을 설치합니다.
2. Godot Project Manager에서 **Import**를 누르고 이 저장소 루트의 `project.godot`을 선택합니다.
3. 에디터를 열고 **F5(Run Project)** 를 누릅니다. 메인 씬은 `res://scenes/main/Main.tscn`입니다.
4. 스크립트 파싱 오류 확인만 하려면 헤드리스로 실행할 수 있습니다.

   ```
   godot --headless --path . --quit
   ```

창 크기는 1280×720, 스트레치 모드는 `canvas_items`입니다. 모든 UI는 코드로 생성하며 `.tscn`은 `scenes/main/Main.tscn` 하나뿐입니다.

## 폴더 구조

```
project.godot                  프로젝트 설정 · 오토로드 등록
autoload/                      전역 싱글톤 (이름으로 바로 접근)
  event_bus.gd                 EventBus: 시그널 허브
  game_state.gd                GameState: 런 상태, 보드/벤치/상점, 합성, 수입, XP
  data_registry.gd             DataRegistry: 데이터 캐시 및 조회 API
resources/
  definitions/                 Resource 타입 정의 (class_name)
    enums.gd                   Enums: Keyword / Theme / NodeType / Sinner
    skill_data.gd, unit_data.gd, synergy_data.gd,
    event_data.gd, event_choice_data.gd, gift_data.gd
  data/                        데이터 테이블 (static 함수가 리소스를 생성)
    unit_table.gd, skill_table.gd, synergy_table.gd,
    event_table.gd, gift_table.gd
scenes/
  main/Main.tscn, main.gd      진입점 · 화면 전환
  battle/                      전투 보드, 유닛 뷰, 준비 화면
  map/                         거울 맵
  ui/                          상점 패널, 시너지 HUD, 사건/정비소 모달
scripts/
  combat/, fsm/                전투 로직 · 유닛 상태 머신
  economy/                     상점 롤, 적 구성
  map/                         맵 생성, 사건 결과 처리
  ui/                          limbus_theme.gd (스타일/폰트), limbus_widgets.gd (위젯)
docs/MVP_CONTRACT.md           구현 계약서
```

새 유닛/시너지/기프트/사건을 추가하려면 `resources/data/*_table.gd`에 항목을 넣으면 됩니다. 유닛 id는 snake_case 규칙을 따릅니다(예: `lcb_meursault`, `liu_gregor`, `w_faust`).

## 한글 폰트

기본 Godot 폰트는 한글을 지원하지 않습니다. 다음 중 하나로 설정하세요.

- **권장:** Noto Sans KR 또는 Pretendard 같은 라이선스가 허용하는 한글 폰트를 `assets/fonts/NotoSansKR-Regular.ttf`로 넣습니다. 경로를 바꾸려면 `scripts/ui/limbus_theme.gd`의 `FONT_PATH` 상수를 수정하세요.
- **대체:** 파일이 없으면 시스템 폰트(`Noto Sans CJK KR`, `Malgun Gothic`, `Apple SD Gothic Neo` 순)를 `SystemFont`로 사용합니다. 시스템에 한글 폰트가 없으면 글자가 깨질 수 있습니다.

## 팬 콘텐츠 · 리소스 정책

- 이 프로젝트는 팬이 만든 비영리 학습/프로토타입 작업입니다. Project Moon 및 림버스 컴퍼니와 공식적인 관계가 없습니다.
- 원작의 이미지, 음악, 음성, 대사 원문, 폰트 파일은 저장소에 포함하지 않습니다.
- 모든 비주얼(유닛 플레이트, 노드 아이콘, 패널, 버튼)은 코드(`_draw`, `StyleBoxFlat`, `Label`)로 그립니다. 죄인 색 등은 식별을 위한 색 참조입니다.
- 인물과 단체의 이름은 게임 내 식별 목적으로만 사용합니다. 외부에 배포하거나 상업적으로 쓰려면 원작 권리자의 가이드라인과 폰트 라이선스를 별도로 확인하세요.
