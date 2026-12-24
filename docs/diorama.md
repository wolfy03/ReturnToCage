# 2.5D 화면 구성

Godot 4.8에서 이 브랜치의 `project.godot`을 열고 F5를 누른다. 새 게임에서 정착지가 보인다. 기존 프로필을 건드리지 않도록 프로젝트 이름에 따라 `user://` 경로가 분리된다. 저장 형식은 그대로다.

## 편집과 실행

- 맵의 발판과 상호작용 지점은 기존 2D 에디터에서 편집한다. A/D 이동, Space 점프, W/S 등반과 공격 판정은 2D 물리 좌표에서 처리한다. 앞뒤 거리는 연출에 사용한다.
- `world/settlement/settlement.gd`와 `world/adventure/adventure_region.gd`는 화면에 표시할 지역에만 `presentation/diorama/diorama.tscn`을 추가한다. 서버 시뮬레이션은 이 장면을 생성하지 않는다.
- 실행 중 원격 장면 트리에서 `Diorama/Stage/Set`을 펼치면 지형과 빌보드를 볼 수 있다. 기존 패럴랙스 배경 위에 투명한 3D 뷰포트를 합성하고 HUD와 상호작용 안내를 그 위에 그린다.
- `diorama.gd`의 `PITCH`와 `ZOOM`으로 카메라 각도와 확대율을 조절한다. 2D 화면의 한 픽셀을 X축으로 0.01단위, Y축으로 0.01 / cos(경사각)단위로 변환한다. 카메라가 내려다볼 때 생기는 높이 차이를 보정한다.
- `terrain.gd`는 지역이 열릴 때 축에 정렬된 직사각형 충돌 영역에서 지형을 만든다. `ground.gdshader`에서 산길과 풀, 나무, 석재 색을 조절한다. `scenery.gd`는 정착지의 목조 집과 울타리, 기록 기둥, 풀, 등반 시설을 만든다. 장식에는 별도 충돌을 추가하지 않는다.
- `billboard.gd`는 기존 애니메이션의 현재 텍스처, 방향, 크기, 색을 Y축 고정 빌보드로 전달한다. 신규 캐릭터도 기존 애니메이션 프레젠터를 사용하면 같은 경로로 표시된다. 배경과 캐릭터, 나무는 저장소의 기존 리소스를 사용한다.

## 화면 검증

별도의 테스트용 사용자 경로에서 아래 장면을 렌더링한다. 테스트 중 새 게임과 임시 프로필이 생성될 수 있다. 캡처는 `user://validation`에 저장된다.

```powershell
& $Godot --path . res://tests/diorama_smoke.tscn
& $Godot --path . --rendering-method gl_compatibility --rendering-driver opengl3 res://tests/diorama_smoke.tscn
& $Godot --path . res://tests/visual_smoke.tscn
& $Godot --path . res://tests/editor/forest_visual_probe.tscn -- --screenshots "$env:TEMP/rtc-forest"
```

첫 두 실행은 이동과 방향 전환, 점프 및 착지, 카메라와 캐릭터 좌표 정렬, 화면 크기 변경, 숲 진입과 적 생성을 확인한다. 다음 두 장면은 하수도 사다리 탈출과 숲 전투를 확인한다. 기존 2D 버전은 원래 작업 폴더의 `project.godot`에서 실행할 수 있다.
