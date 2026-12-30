# Return to Cage

## 3D 공원 버전

`project.godot`을 열고 F5를 누르면 3인칭 3D 공원이 시작된다. 작은 햄스터로 공원을 달리고, 나무를 타고,
나뭇잎 글라이더로 활공하며, 재료를 모아 나무 위에도 집을 짓는다. 여섯 종류의 적과 싸우고, 최대 네 명이 한 공원에서 함께 논다. [조작, 구조, 검증 방법](docs/park3d.md)을 참고한다.
기존 2.5D 게임의 코드와 데이터는 그대로 남아 있으며 제목 화면의 **기존 2.5D 버전 플레이**로 열 수 있다.

## 2.5D 버전

Godot **4.8** 기반 2.5D 자유 이동 생존 RPG다. 정착지 준비 → 하수구 원정 → 전투·채집·등반 → 탈출 또는 사망 → 정착지 복귀 흐름을 플레이할 수 있다.

이 브랜치는 프로젝트 이름을 `ReturnToCage 3D`로 지정해 다른 버전과 저장 파일 및 설정을 분리한다. 에디터에서 맵은 기존 2D 좌표로 편집하고, 실행하면 정착지와 원정 지역에 3D 지형과 캐릭터 빌보드가 나타난다. [화면 구성과 검증 방법](docs/diorama.md)을 참고한다.

제목 화면에서 **기존 2.5D 버전 플레이**를 고르거나 `core/boot.tscn`을 F6으로 실행한다. W/S로 화면 안쪽과 바깥쪽, A/D로 좌우로 걷는다. 두 방향을 함께 누르면 대각선으로 걷는다. 사다리·밧줄에서는 W/S로 오르내린다. Space는 점프, E는 상호작용, J는 공격, Q는 귀환 아이템이다. 비상 사다리는 꼭대기까지 올라간 뒤 E로 탈출한다.

원정 중 저장·불러오기와 난이도 UI는 잠긴다. 원정 규칙은 시작할 때 고정되며, 음식 효과와 사망 드롭은 세션에 유지된다. 창고 초과 전리품은 pending 보관함에서 다시 수령할 수 있다. 세이브 v4는 v1/v2/v3를 단계별로 이관한다.

```sh
python tools/check_project.py --godot godot
```

엔진 버전은 `.godot-version`에 고정되어 있다. 실행 파일 지정, CI 및 수동 점검 절차는 [테스트](docs/testing.md)를 참고한다.

- [작업 규칙(CLAUDE.md)](CLAUDE.md) · [코드베이스 지도](docs/codebase_map.md)
- [아키텍처](docs/architecture.md) · [상태 소유권](docs/session_architecture.md)
- [콘텐츠 제작](docs/content_authoring_guide.md) · [저장 형식](docs/save_format.md)
- [조작](docs/controls.md) · [전투 개편 사전 분석](docs/combat_rework_prep.md)

- [Field Editor 사용법](docs/field_editor.md)
