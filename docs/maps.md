# 맵 추가와 공통 코드 구조

시작 씬은 `game/app/game_app.tscn`이다. 루트 `GameApp`의 **Map Script**가 현재 맵을 결정한다. 기본값은 `game/maps/park/park_layout.gd`다. 시작 시 배치를 한 번 만들고 새 게임, 이어하기, 방 생성, 참가에 같은 배치를 사용한다. 플레이 중 바뀌는 값은 `GameState`가 관리한다.

## 새 맵을 실행하는 방법

1. `game/maps/<id>/`에 `MapLayout`을 상속한 스크립트를 만든다. 아래 예제는 평지와 시작 위치만 구성한다.
2. Godot에서 시작 씬을 열고 루트의 **Map Script**에 새 스크립트를 지정한다. 임시로 확인할 때는 시작 씬을 복제하고 복제본에서 F6으로 실행한다.
3. 지형을 바꾸려면 `_shape(point: Vector2) -> float`를 재정의한다. X/Z 좌표에서 지면 높이를 반환한다. 지형 설정을 마치면 `build_heights()`를 호출하고, 이어서 `on_ground()`로 오브젝트 위치를 계산한다.
4. `tests/fixtures/plateau.gd`와 `tests/unit/test_map_layout.gd`를 참고해 시작 위치, 부활, 저장, 협동 검사를 추가한다. 공원 전용 플레이 시나리오는 공원 맵을 명시적으로 사용한다.

```gdscript
extends MapLayout

func _init() -> void:
    map_id = &"meadow"
    half_extent = 64
    play_limit = 56.0
    spawn = Vector2(3, 8)
    build_heights()
```

`map_id`는 고유한 소문자 영문 식별자를 사용한다. 저장 파일과 번역 키를 결정하므로 출시 후에는 유지한다. 맵마다 시작 씬을 새로 작성할 필요는 없다. 현재 버전에서는 에디터에서 시작 맵을 지정하며 플레이 중 맵 전환은 지원하지 않는다.

## 데이터와 처리 위치

| 경로 | 변경할 내용 |
|---|---|
| `game/maps/<id>/` | 지형 함수, 길, 수면, 생성 위치, 나무·소품·자원·적 배치, NPC, 의뢰, 명소, 배경음 |
| `game/world/map_layout.gd` | 공통 맵 데이터, 높이 표본과 보간, 맵 식별과 배치 검증 |
| `game/world/game_world.gd` | 배치로 씬 생성, 플레이어 관리, 상호작용 대상과 요청 검증 |
| `game/world/terrain.gd`, `tree_canopy.gd`, `world_ambience.gd` | 지면과 충돌, 나뭇잎과 가지 위치, 낮과 밤·조명·배경음 |
| `game/player/`, `game/enemies/` | 이동, 입력 명령, 카메라, 적 행동, 캐릭터 애니메이션 |
| `game/combat/`, `game/building/` | 공격·구르기·피격, 투사체, 건축 조준과 미리보기 |
| `game/rules/`, `game/state/` | 공통 아이템·도구·전투 규칙, 진행 상태와 명령, 저장 및 복제 데이터 변환 |
| `game/persistence/`, `game/network/` | 파일 저장·백업 복구, ENet 접속 및 호스트 판정 동기화 |
| `game/ui/`, `game/visuals/` | HUD, 이름표, 공통 테마, 모델·재질과 동물 리그 |

## 맵별 콘텐츠

- `half_extent`는 높이 표본의 반경이고 `play_limit`은 사각형 플레이 영역의 반경이다. 시작 위치는 경계 안에 둔다. 건축 가능한 높이 범위는 `build_height`로 설정한다. 물이 없으면 기본값을 유지한다. 연못이 있으면 `pond_center`, `water_level`, `water_size`를 함께 지정한다. 수면 메시와 수영 판정은 같은 X/Z 범위를 쓴다. 위치별 수위는 `water_at(x, z)`로 조회하며 수면 밖에서는 `-INF`를 반환한다.
- `trees`, `props`는 충돌이 있는 배치다. `scenery`는 장식용 모델과 변환을 담는다. 도토리는 `add_acorn({"at": 위치})` 또는 나무 인덱스와 가지 번호로 등록한다. 저장 데이터는 도토리 등록 순서로 ID를 부여한다.
- `nodes`와 `foes`의 종류는 `GameRules.NODES`, `GameRules.FOES`에 등록한다. `npcs`, `quest_defs`, `landmarks`는 맵에서 제공한다. 배치는 같은 입력으로 항상 같은 결과를 내야 한다.
- 맵별 문구는 `localization/translations.csv`에 `MAP_<ID>_NPC_*`, `MAP_<ID>_QUEST_*`, `MAP_<ID>_MARK_*` 형태로 추가한다. `title_image`, `subtitle_key`, `soundtrack`도 맵에서 정한다.
- 새 맵은 `user://map_<id>.json`에 저장한다. 공원만 기존 `user://park3d_save.json`과 맵 ID가 없는 이전 저장을 읽는다. 저장과 협동 데이터에서 다른 맵 ID는 거부한다. 접속 시 네트워크 버전과 맵 배치도 비교한다.
