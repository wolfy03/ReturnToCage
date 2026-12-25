# 2.5D 화면 구성

Godot 4.8에서 이 브랜치의 `project.godot`을 열고 F5를 누른다. 새 게임에서 정착지가 보인다. 기존 프로필을 건드리지 않도록 프로젝트 이름에 따라 `user://` 경로가 분리된다. 저장 형식은 그대로다.

## 편집과 실행

[맵 편집기](python_map_editor.md)의 **2.5D 깊이**와 [Godot 플러그인](field_editor.md)의 **2.5D Ground Depth**로 바닥과 발판의 Z 범위를 확인한다.
몬스터 편집기의 **2.5D 전투 거리** 탭은 대상의 상대 위치에 따라 공격 시작과 타격 범위를 따로 표시한다.

- 맵 편집기의 배치 Z로 몬스터, 채집물, 장식과 얇은 발판의 앞뒤 위치를 설정한다. A/D로 X축, W/S로 Z축을 따라 걸으며 대각선 속도는 직선과 같다. 점프와 등반은 기존 높이 축을 사용한다.
- `gameplay/components/ground_space.gd`에서 앞뒤 이동 범위, 집과 작업대 등의 통행 제한, 발판 깊이를 정의한다. 플레이어와 몬스터 모두 각자의 깊이에 따라 발판을 돌아가거나 위에 설 수 있다.
- 딱정벌레는 걸어서, 개구리는 도약으로 X·Z 평면을 순찰하며 플레이어를 추적한다. 개구리는 공격 준비 시 도약 방향을 정한다. 피격 시점에 거리를 다시 확인하므로 준비 동작 중 앞뒤로 피할 수 있다.
- 근접 공격과 화염구는 대상과의 앞뒤 간격이 34픽셀 이내여야 맞는다. 근접 공격이 유효한 동안 적이 앞뒤로만 접근해도 범위에 들어오는 순간 한 번 맞는다. 처치 보상은 적이 쓰러진 깊이에, 인벤토리에서 버린 아이템은 플레이어가 서 있던 깊이에 떨어진다. 지형에 가려진 부분은 플레이어의 경우 금색, 몬스터의 경우 붉은색 실루엣으로 표시된다. 같은 지역에서 다시 생성된 로컬 플레이어도 금색 실루엣을 유지한다.
- 멀티플레이에서는 호스트가 플레이어와 적의 위치 및 속도, 전리품 위치를 참가자에게 전송한다. 프로토콜 33을 사용하므로 참가자 모두 같은 버전을 실행해야 한다. 앞뒤 위치는 새 지역 입장 또는 재생성 시 기본값으로 돌아간다.
- `world/settlement/settlement.gd`와 `world/adventure/adventure_region.gd`는 화면에 표시할 지역에만 `presentation/diorama/diorama.tscn`을 추가한다. 서버 시뮬레이션은 이 장면을 생성하지 않는다.
- 실행 중 원격 장면 트리에서 `Diorama/Stage/Set`을 펼치면 지형과 빌보드를 볼 수 있다. 기존 패럴랙스 배경 위에 투명한 3D 뷰포트를 합성하고 HUD와 상호작용 안내를 그 위에 그린다.
- `GroundSpace.PITCH`와 `diorama.gd`의 `ZOOM`으로 카메라 각도와 확대율을 조절한다. 2D 화면의 한 픽셀을 X축으로 0.01단위, Y축으로 0.01 / cos(경사각)단위로 변환한다. 카메라가 내려다볼 때 생기는 높이 차이를 보정한다.
- `terrain.gd`는 지역이 열릴 때 축에 정렬된 직사각형 충돌 영역에서 지형을 만든다. `ground.gdshader`에서 산길과 풀, 나무, 석재 색을 조절한다. `scenery.gd`는 정착지의 목조 집과 울타리, 기록 기둥, 풀, 등반 시설을 만든다.
- `billboard.gd`는 기존 애니메이션의 현재 텍스처, 방향, 크기, 색을 Y축 고정 빌보드로 전달한다. 신규 캐릭터도 기존 애니메이션 프레젠터를 사용하면 같은 경로로 표시된다. 배경과 캐릭터, 나무는 저장소의 기존 리소스를 사용한다.

## 화면 검증

별도의 테스트용 사용자 경로에서 아래 장면을 렌더링한다. 테스트 중 새 게임과 임시 프로필이 생성될 수 있다. 캡처는 `user://validation`에 저장된다.

```powershell
& $Godot --path . res://tests/diorama_smoke.tscn
& $Godot --path . --rendering-method gl_compatibility --rendering-driver opengl3 res://tests/diorama_smoke.tscn
& $Godot --path . res://tests/visual_smoke.tscn
& $Godot --path . --fixed-fps 60 res://tests/enemy_depth_smoke.tscn
& $Godot --path . res://tests/editor/forest_visual_probe.tscn -- --screenshots "$env:TEMP/rtc-forest"
```

첫 두 실행은 WASD 앞뒤·좌우·대각선 이동, 울타리와 집 충돌, 발판 우회, NPC 대화 거리와 방향 전환, 점프 및 착지, 카메라와 캐릭터 좌표 정렬, 화면 크기 변경, 숲 진입과 적 생성을 확인한다. 이후 장면은 차례로 하수도 사다리 탈출, 나무 우회와 앞뒤 추적·공격·회피 및 전리품 획득, 숲 전투 애니메이션을 확인한다. 기존 2D 버전은 원래 작업 폴더의 `project.godot`에서 실행할 수 있다.
