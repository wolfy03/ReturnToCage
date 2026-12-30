# Return to Cage 3D

Godot 4.8 기반의 3인칭 공원 탐험 게임이다. 햄스터로 나무를 오르고, 재료를 모아 도구와 집을 만들고, 여섯 종류의 적과 싸운다. 한 공원에서 최대 4명이 함께 플레이할 수 있다.

## 실행

Godot 4.8에서 `project.godot`을 열고 F5를 누른다. 시작 씬은 `game/app/game_app.tscn`이다.
WASD로 이동하고 마우스로 시점을 조절한다. Space로 점프하거나 활공하고 E로 채집·대화한다. I는 제작, B는 건축, 왼쪽 클릭은 공격, 오른쪽 클릭은 구르기다.

[조작과 진행, 협동 플레이, 저장 형식, 모델 제작 방법](docs/park3d.md)

## 프로젝트 구조

[맵 추가 방법과 기능별 코드 위치](docs/maps.md)

| 경로 | 역할 |
|---|---|
| `game/` | 시작 씬과 플레이어, 전투, 월드, 건축, 진행 상태, 저장, 네트워크, UI |
| `game/maps/<id>/` | 맵별 지형과 콘텐츠. 기본 맵은 `park` |
| `assets/game/` | 모델, 텍스처, 제목 이미지, 재료 아이콘, 음악과 효과음 |
| `core/`, `autoload/`, `ui/settings/` | 명령 결과, 로컬 설정, 입력 차단과 키 배치, 설정 화면 |
| `localization/translations.csv` | 한국어·영어 원문 |
| `tools/art3d/` | Blender 모델 제작과 텍스처 처리 |

## 크레딧 관리

시작 화면의 **크레딧**에서 제작자, 출처, 라이브러리 저작권과 라이선스 전문을 확인한다. [크레딧 파일](credits/credits.json)의 `entries`에 항목을 추가하면 화면에 표시된다. `title`, `author`, `license`, `source`, `ko`, `en`을 작성하고 파일 경로는 `files`에 기록한다. 라이선스 링크는 `license_url`, 배포 시 포함해야 할 고지 전문은 `notice`에 넣는다.

`inventory`는 프로젝트 에셋의 출처와 확인 상태를 기록하는 내부 목록이다. 기존 기록에서 별도 저작자를 확인하지 못한 자료는 여기에 남긴다. Godot와 내장 라이브러리 고지는 실행 중인 엔진의 라이선스 정보에서 읽는다.

## 검증

Python 3.12 이상과 Godot 4.8 실행 파일을 사용한다. 아래 명령은 리소스를 가져오고 시작 씬, 단위 검사, 플레이 시나리오, 로컬 4인 협동을 순서대로 검증한다. 사용자 설정과 저장은 임시 폴더로 분리한다.

```powershell
python tools/check_project.py --godot "C:\Godot\Godot_v4.8-stable_win64_console.exe"
```

Windows 빌드에는 같은 버전의 내보내기 템플릿이 필요하다. 기본 프리셋은 `Windows Desktop`이다.
