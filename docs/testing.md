# 테스트와 실행 검증

창고는 `test_status_menu.gd`에서 원거리 요청 거부, 실제 상호작용, 수량 선택, 지정 슬롯으로 양방향 드래그, 더블클릭으로 묶음 입출고, Shift 드래그 수량 확인·취소·초과 입력과 대상 변경, 창고 안 묶음 분할과 정렬, 빈 창고와 보관 중인 종류만 자동 보관하는 버튼, 새 종류까지 전체 보관한 뒤 빈 가방 안내 표시, 이탈 시 창 닫기를 확인한다. `test_multiplayer_local.py`는 공용 창고 입출고와 동시 출고 경쟁을 검증한다. `test_multiplayer_world_runtime.py`는 참가자가 지정한 창고 칸에 물건을 넣고 다시 꺼내거나 묶음을 나누고 정렬한 뒤 자동 보관과 전체 보관을 차례로 실행했을 때 호스트와 참가자의 슬롯이 일치하는지 확인한다.

작업대는 `test_status_menu.gd`에서 Tab 메뉴의 제작 탭 제거, 상호작용 키로 제작 창 열기, Z축 범위를 벗어나면 창 닫기와 제작 거부, 물약 제작을 확인한다. `test_offline_quest_journey.gd`에서는 작업대 열기만으로 고철이 소모되지 않는지, 강화 버튼으로 퀘스트를 완료한 뒤 최고 레벨에서도 제작 창이 다시 열리는지 확인한다.

횡단보도 전투는 격리된 사용자 경로에서 `--fixed-fps 60 res://tests/pigeon_smoke.tscn`으로 확인한다. 차량을 정지시키고 비둘기의 양방향 선회, 급강하 명중과 조준 후 회피, 지상 추적 및 부리와 날개의 개별 피해를 검사한다. 이어서 파란불 첫 점멸에 맞춘 대피와 땀 표시, 빨간불 동안 양쪽 인도 순찰과 공격, 차도로 나간 플레이어 추격 중단, 양쪽 연석에서 공격으로 밀려난 비둘기의 차량 명중과 빈 차로 복귀, 차량 사망 시 밀어낸 플레이어에게만 처치 1회와 무단횡단의 대가 업적 지급, 소유자 스냅샷 복원 및 복귀 후 기록 해제, 동일 차량의 개별 충돌, 2초 스턴과 별·병아리 표시, 스턴 해제 후 대피 재개를 확인한다.

도로변 검증은 격리된 사용자 경로에서 `--fixed-fps 60 res://tests/roadside_smoke.tscn`으로 실행한다. 신호 전환 초읽기와 파란불 마지막 5초 점멸, 횡단보도 양방향 차량의 파란불 정지와 빨간불 통과, 차량별 피해 및 밀려남, 공사 구간과 빗물받이 내부를 포함한 왕복 이동, 배수구 거리 제한, 하수도 입구와 빗물받이 왕복, 전리품과 채집·처치 기록 유지, 비상 사다리 및 도로변 귀환을 확인한다.

게임의 공식 검증 대상은 Windows x86-64의 공식 Godot Windows 엔진, Compatibility와 Forward+, 오프라인 및 호스트 포함 2~4인 ENet, Windows 배포 EXE다. Linux와 WSL 게임 실행은 지원 범위 밖이다. 과거 Linux 검증 실패의 기록과 독립 Python 편집 도구 테스트는 유지한다. Godot CI는 Windows 소스 검증을 출시 체인의 선행 조건으로 사용한다.

## 날카로운 나뭇가지

`res://tests/spear_smoke.tscn`은 새 게임의 기본 무기로 좌우 J 3연타를 실행하고 창으로 교체한다.
`user://twig_combo.png`에서 대기와 세 공격의 준비·타격 자세를, `user://validation/twig_bag.png`에서
교체 후 장비 아이콘을 확인한다.

## 창과 창병자리

- `test_attack_timeline.gd`에서 작업대 레벨, 두 창의 제작과 장착, 좌우 사거리, 한 번의 명중,
  창 전용 퍽의 피해량·기력·밀치기와 기존 검에 미치는 영향을 검사한다.
- 격리한 사용자 경로에서 `res://tests/spear_smoke.tscn`을 렌더링과 함께 실행한다.
  창병자리에서 창술 수련을 구매하고 제작 메뉴에서 두 창을 만든다. 가방의 장비 탭에서 각각 장착한 뒤 J로 좌우를 찌른다.
  `user://spears.png`에서 대기와 찌르기 8프레임을, `user://validation/lancer.png`에서 퍽 화면을 확인한다.

### 멀티플레이 창 전투

`python tools/test_multiplayer_skills.py --godot <Godot> --players 2 --spears --render`로
호스트와 참가자의 하수도 전투를 확인한다. 기본 렌더러는 Forward+이며 `--render gl_compatibility`로
Compatibility에서도 확인할 수 있다. `--players 4 --spears`로 실행하면 관전자 두 명을 포함해
렌더링 없이 같은 판정을 검사한다. 각 프로세스는 별도 프로필을 쓰며 출력의 `SKILL LOGS` 폴더에
로그를 남긴다. 렌더링 모드에서는 각 프로세스의 `user://`에 명중 프레임 PNG도 저장한다.

- 호스트는 퍽 없이, 참가자 한 명은 정착지에서 퍽 3개를 구매한 뒤 하수도로 입장한다.
  검사에서 장비와 업적 포인트를 지급하고 기력 재생과 표적 이동을 멈춘다.
- 두 플레이어가 J로 나뭇가지 창과 포크를 한 번씩 찌른다. 서버는 전방 표적의 단일 명중과 밀치기,
  기력 소모를 확인하고 뒤쪽, 사거리 밖, 다른 깊이에 있는 세 표적은 피해를 받지 않는지 검사한다.
- 모든 화면에서 공격 이벤트가 한 번만 도착하고, 창의 종류와 방향, 찌르기와 대기 동작,
  표적 체력과 공격자 기력이 일치해야 통과한다.

## 활과 화살

- `test_attack_timeline.gd`에서 제작, 장착, 탄약 부족과 선딜 취소, 좌우 발사, 조준 권한과 궤적, 활 퍽 보너스, 소모 및 명중을 검사한다.
- `tools/test_multiplayer_skills.py`의 2인·4인 검사에서 원격 플레이어의 활 장착과 정밀 조준 구매, 조준 사격,
  소유자 수량 갱신 및 표현용 화살의 피해 정보 부재를 확인한다.
- 별도 사용자 경로에서 렌더링을 켜고 `res://tests/bow_smoke.tscn`을 실행한다.
  좌우 두 활의 대기와 사격, 이동 동작의 손 픽셀과 3D 투영 오차(0.5px 미만)를 확인한다.
  `user://bow.png`와 `user://bow_motion.png`에서 프레임별로 손과 활을 검토한다.
  `user://validation/archer.png`에서 탭과 퍽 설명을, `user://bow_aim.png`에서 대각선과 수직에 가까운
  조준을 확인한다. 앞손과 손잡이, 뒷손과 시위의 투영 오차를 각각 측정한다.
- `user://bow_depth.png`에서 나무 활과 옷핀 활로 동일한 XY에 있는 시궁쥐 두 마리 중 하나를
  겨냥해 Z −115, +105에서 대상만 피해를 받는지 확인한다. 노란 표시는 선택한 대상이다.
  단위 검사에서는 높이 차이가 있는 대각선과 X 차이가 없는 앞뒤 사격도 확인한다.
- `user://bow_reticle.png`에서 빈 곳, 겹친 뒤쪽 적, 앞쪽 적 순으로 조준점 색과 외곽선을 확인한다.
  UI 전환과 장비 해제 시 포인터가 복원되는지, 두 피해 판정이 동시에 닿으면 선택한 적만 피해를 받는지 검사한다.

## 2.5D 회귀 검사

- `tools/python_map_editor/check_v4_region_bridge.py --only publish`에 `--godot`과 `--artifacts`를 지정한다.
  격리 사본에서 적·장식·채집물·발판의 깊이를 게시하고 재임포트한다. 런타임에서 적의 첫 스냅샷과 순찰 기준,
  채집 지점의 Z, 멀리 떨어진 요청 거부와 반복 수확 방지를 확인한다.

- 두 Python 편집기 폴더에서 각각 `python -m pytest -q`를 실행한다. 맵은 기본 바닥 두께와 깊이 표시, 몬스터는 공격 시작과 타격의 경계 및 편집 취소를 검사한다.
- `python tools/python_monster_editor/check_godot_contract.py --godot <Godot>`로 엔진에서 읽은 근접 깊이, 프로토콜과 예제의 원본 파일을 확인한다.

- `tools/check_project.py`는 근접 공격 도중 앞뒤 거리만 바뀔 때 한 번만 맞는지, 전경에 버린 아이템을 같은 깊이에서만 회수할 수 있는지, 플레이어 재생성 후 실루엣이 복구되는지 검사한다.
- 화염구는 표시 캐릭터의 깊이가 발사 위치와 다른 상황을 재현한다. 이벤트 직렬화와 잘못된 깊이 거절도 검사한다. `tools/test_multiplayer_skills.py`는 호스트가 지정한 발사 깊이를 참가자가 받는지 확인한다. `tools/test_multiplayer_protocol.py`는 직전 버전의 접속이 거절되는지 확인한다.
- 월드 분리, 월드 런타임, 숲, 스킬의 분리 프로세스 검사에서는 호스트와 참가자가 각각 월드를 해제하고 종료한다. 게임 내 성공 메시지 이후에도 Godot이 리소스 해제 오류를 남기면 검사 실패다.

## 플레이어 액티브 스킬 정의 (S1)

Windows에서 `$Godot`을 Godot 4.8 콘솔 실행 파일 경로로 지정한다. 테스트 전용 PowerShell에서 사용자 경로를 분리해 실행한다.

```powershell
$root = Join-Path $env:TEMP ("rtc-s1-" + [guid]::NewGuid().ToString("N"))
$env:APPDATA = Join-Path $root "appdata"
$env:LOCALAPPDATA = Join-Path $root "local"
New-Item -ItemType Directory -Path $env:APPDATA,$env:LOCALAPPDATA | Out-Null
& $Godot --version
python tools/check_project.py --godot $Godot
& $Godot --headless --path . res://tests/test_runner.tscn -- --skill-definitions-only
git diff --check
```

`tests/unit/test_skill_definition.gd`는 실제 두 슬롯의 ID·기본 사용권·비용·시간·효과를 검사한다.
복제한 리소스와 별도 레지스트리로 슬롯 중복·범위 오류·누락, 효과 누락·다른 타입·잘못된 스탯과 정책,
비유한 수·0·음수, 영구 효과와 재사용 대기 시간을 넘는 효과를 검사한다. 효과만 교체한 배치도
기존 스킬을 다시 검사하며, 지속 시간과 재사용 대기 시간이 같으면 허용한다. 배치 검증 전후의 등록 목록과 원본 값을 비교한다.

Godot `4.8.stable.official.6b1d9928d`의 헤드리스 검증 결과는 다음과 같다.

| 검사 | 변경 전 `78a9986` | S1 |
|---|---:|---:|
| 콘텐츠 | 56개 | 60개 |
| 한영 번역 키 | 400개 | 408개, 미사용 0개 |
| 스킬 단독 검사 | 미등록 | 40개 단언 통과 |
| 전체 검사 | 9,306개 단언 | 9,350개 단언 통과 |
| 재시작 쓰기 / 읽기 | 1개 / 25개 | 1개 / 25개 통과 |
| 스프라이트 검증, 60프레임 부팅, `git diff --check` | 통과 | 통과 |

S1은 정적 정의만 검증한다. 실제 입력·발동·쿨다운 진행·저장 복원·HUD·별도 프로세스 간 스킬 동기화는 후속 단계에서 검증한다.
수치와 설명 문구의 일치 여부는 자동 검사하지 않으므로 밸런스 변경 시 한영 설명도 함께 검토한다.

## 포션·8칸 단축키 이후 안정화 (Protocol v25)

```powershell
& $Godot --headless --path . res://tests/test_runner.tscn -- --status-menu-only
python tools/test_quest_v21_compat.py --godot $Godot                   # v21·v22·v23·v24 세대 거절
```

- 포션과 8칸 단축키(`fa96fd8`~`b38bd5f`)는 새 아이템·레시피와 소유자 아이템 스냅샷의 `mana`를 더했지만 v24에 머물러, 접속 때
  콘텐츠를 비교하지 않는 탓에 직전 v24 빌드(`307f861`) 클라이언트가 그대로 접속했다 → `NetworkProtocol.VERSION` 25,
  `mana`는 필수 필드. 호환 도구에 `v24base` 양방향 쌍을 더했다.
- `tests/unit/test_multiplayer_player_items.gd`: `mana`가 없는 v25 소유자 스냅샷 거절. `test_inventory_slots.gd`: 스냅샷 키에 `mana`.
- `tests/integration/test_status_menu.gd`: v8 저장의 `skill_hotbar`가 문자열 8칸이 아니거나 같은 ID가 두 번 나오면 그 후보 전체를
  거절하고, 콘텐츠에 없는 ID는 그 키만 비운다. 필드가 없는 v8 파일은 기본 배치(기존 검사).

| 검사 | 변경 전 `b38bd5f` | v25 |
|---|---:|---:|
| 전체 검사 | 통과 | 10,536개 단언 통과 |
| 재시작·월드·월드 런타임·숲 E2E 9종 | — | 통과 |
| 스킬·퍽 ENet 2·3·4인 | 2·4인 통과 | 통과 |
| 세대 호환 | 9쌍(v24 빌드 끼리는 거절 안 됨) | 11쌍 통과(`v24base` 양방향 거절) |

마나를 쓰는 스킬이 아직 없어 실제 플레이에서 마나 포션은 항상 가득 참으로 거절된다. 마나 설계는 후속 작업이다.

## 별자리 퍽 플레이 여정과 최종 회귀 (P10)

```powershell
& $Godot --headless --path . res://tests/test_runner.tscn -- --perk-journey-only
python tools/check_project.py --godot $Godot
# CLAUDE.md 0절의 프로세스 분리 검사 11종(스킬·퍽 ENet 2·4인 포함), 역할별 독립 user://, 순차 실행
```

`tests/integration/test_perk_journey.gd`(48개 단언, 실제 정착지·하수구 씬):

| 시나리오 | 확인한 결과 |
|---|---|
| 첫 원정(실제 업적 획득) | 창으로 A 구매(0점) → 하수구 채집으로 `first_collection`(1점), 원정 중 투자 불가 → 생환으로 `safe_return`(2점) → C 1 → E(0점). 방어 +1 → 수비 태세로 +5 → 종료 후 +1 |
| 다른 성장 경로 | A → B 2 → D(업적 기록 직접 입력, 실제 획득은 첫 원정으로 검증). 공격력 +2, 질주 15 한 번 지불, 수비 태세 잠김 |
| 합류 조건 | A → B 1 → F 거절(C 미충족 명시) → C 1 → F, 4점 사용, 최대 기력 +15 |
| 세션 복원 | 조끼·음식·질주 효과가 겹친 상태로 정착지 저장 → 새 게임 → 로드: 등급·비용·쿨다운·음식·스킬 효과 유지, 효과 종료 후 퍽·장비만 유지 |
| 오류 복구 | P4 `test_save_v8_perks.gd`: 손상 후보 건너뛰고 정상 백업, 둘 다 실패하면 기존 세션 유지 |
| 분리 월드 | 실제 ENet 4인: 호스트·B 정착지, C·D 하수구. B가 창으로 투자, 다른 피어 등급 없음, 표현은 같은 월드만 |
| 화면·입력 | P9 창 테스트(키 유지 무시, 확인 1회 요청)와 실제 앱 두 해상도·한영 캡처 |

| 검사 | 변경 전 `44116f0`(P9) | P10 |
|---|---:|---:|
| P10 단독 검사 | 미등록 | 48개 단언 통과 |
| 전체 검사 | 10,322개 단언 | 10,370개 단언 통과 |
| 콘텐츠 / 번역 | 67개 / 460개 | 67개 / 460개, 미사용 0개 |
| 재시작 쓰기 / 읽기, 스프라이트, 60프레임 부팅, `git diff --check` | 통과 | 통과 |
| 멀티플레이 E2E 9종 + 스킬·퍽 ENet 2·3·4인 | 통과 | 순차 실행 전부 통과 |

인수 결과: 포인트의 출처(시작점 + 정책 업적)·소비·잔액이 항상 맞고, 서버가 잠긴 스킬을 거절하며, 장비 미리보기와 실제 수치가
같고, 저장·재접속 후에도 같은 별과 스킬이 열려 있다.

미실행·위험: 실제 ENet에서 **재접속자(C)와 신규 입장자(D)의 퍽 복원**은 돌리지 않았다. 단위 검사(연결 serial, 준비 시 전체 상태)와
재시작 E2E의 Save v8 보존으로 대신했다. 배포 EXE 쌍 검증은 하지 않았다. 원격 화면은 실제 창 대신 헤드리스 프로브의 창 객체로 확인했다.
향후 별 ID 삭제·비용·선행 변경에는 기존 투자자용 변환·환급 규칙이 필요하다.

## 별자리 창과 투자 (P9)

```powershell
& $Godot --headless --path . res://tests/test_runner.tscn -- --constellation-window-only
& $Godot --path . --resolution 1280x720  res://tests/integration/constellation_capture_probe.tscn -- --shots <dir> --app
& $Godot --path . --resolution 1920x1080 res://tests/integration/constellation_capture_probe.tscn -- --shots <dir> --app
```

- `tests/integration/test_constellation_window.gd`(21개 단언, 오프라인 실제 액터): `open_perks`=U, U로 열고 게임 입력 차단, 첫 선택 A,
  투자… → 확인창(되돌릴 수 없음·투자 후 잔액), Esc는 확인창 먼저 닫기, 취소는 1점 유지, 확인 두 번 눌러도 요청 1회(0점, A 1),
  최대 등급·포인트 부족은 버튼 꺼짐과 이유, Esc로 창 닫고 입력 반환. 업적 2개 뒤 C·E를 창으로 구매, 창에서 누른 2를 누른 채 닫으면
  발동하지 않고 뗀 뒤 다시 누르면 수비 태세 사용. 원정 중에는 열람만("Invest in the Settlement"), 사망하면 창이 닫히고 입력 반환.
- 실제 앱(`--app`, 두 해상도 `CONSTELLATION CAPTURE PASS`): 부팅 화면 → 새 게임 → U → 투자… → 확인창 → 취소(1점 유지) → 투자 → 확인
  (A 1, 0점) → 한국어 → Esc로 닫기. 첫 캡처에서 성공 안내가 언어 변경 뒤에도 영어로 남고 최대 등급 문구가 두 번 보여, 안내를 코드로
  저장해 다시 번역하고 최대 등급 줄을 하나로 줄였다.
- 실제 ENet(`test_multiplayer_skills.py` 2·4인): 원격 B가 `ConstellationWindow`로 첫숨을 산다. 확인 직후 대기 상태, 호스트 확정 후
  잔액 "0 / 1"(언어와 무관하게 숫자로 비교 — 프로브는 OS 언어로 실행된다).

| 검사 | 변경 전 `e51e23e`(P8) | P9 |
|---|---:|---:|
| P9 단독 검사 | 미등록 | 21개 단언 통과 |
| 전체 검사 | 10,301개 단언 | 10,322개 단언 통과 |
| 번역 키 | 448개 | 460개, 미사용 0개 |
| 재시작 쓰기 / 읽기, 콘텐츠, 스프라이트, 60프레임 부팅, `git diff --check` | 통과 | 통과 |
| 멀티플레이 E2E 9종 + 스킬·퍽 ENet 2·3·4인 | 통과 | 순차 실행 전부 통과 |
| 실제 앱 화면 1280×720 / 1920×1080 | — | 통과 |

## 별자리 지도 읽기 전용 (P8)

```powershell
& $Godot --headless --path . res://tests/test_runner.tscn -- --constellation-view-only
& $Godot --path . --resolution 1280x720  res://tests/integration/constellation_capture_probe.tscn -- --shots <dir>
& $Godot --path . --resolution 1920x1080 res://tests/integration/constellation_capture_probe.tscn -- --shots <dir>
```

- `tests/integration/test_constellation_view.gd`(37개 단언, 분리된 데이터 A 1·B 1·C 0, 3점 중 1점 남음): 별 6개와 선 6개, 지도가 폭·높이의
  대부분, 버튼 중심 = 같은 변환의 좌표, 방향키 이웃으로 A에서 여섯 별 모두 도달. 선 달성도: B→F 1/1, B→D 1/2, C→F 0/1. 별 모양:
  A 최대, B 투자+가능, C 가능, F 잠김. 첫 열람은 A, 같은 플레이어 재열람은 마지막 선택(F), 다른 플레이어는 A. F 선택 시
  "Needs Plumage rank 1 (now 0)", B의 현재·다음 효과와 비용. 선택·클릭은 등급·revision·포인트를 바꾸지 않는다. 한국어 이름 전환.
- 실제 화면(`ui/perks/constellation_preview.tscn` 미리보기, 두 해상도 `CONSTELLATION CAPTURE PASS`): 한영 × 첫숨·긴 호흡·가벼운 발·
  수비 태세 선택 화면 저장. 별·선 개수, 별이 지도 안, 화면이 창 안, 상세 글자 잘림 없음, 헤더 한 줄, 지도 높이 60% 이상을 검사한다.
  첫 캡처에서 포인트 줄이 글자마다 줄바꿈되어 지도가 밀린 것을 발견해 헤더 줄바꿈을 껐다. 사람이 확인한 결과: 배경 하늘과 새 실루엣
  위에 별·연결선(충족 실선, 부분 충족은 실선+점선, 미충족 점선)이 정렬되고, 잠금·구매 가능 링·투자 등급·선택 링이 구분된다.

| 검사 | 변경 전 `1387d10`(P7) | P8 |
|---|---:|---:|
| P8 단독 검사 | 미등록 | 37개 단언 통과 |
| 전체 검사 | 10,264개 단언 | 10,301개 단언 통과 |
| 번역 키 | 435개 | 448개, 미사용 0개 |
| 재시작 쓰기 / 읽기, 콘텐츠, 스프라이트, 60프레임 부팅, `git diff --check` | 통과 | 통과 |
| 실제 화면 1280×720 / 1920×1080 (한영) | — | 통과 |

화면만 추가했으므로 멀티플레이 E2E는 실행하지 않았다. 창 열기·구매는 P9.

## 별자리 퍽 동기화 (P7, Protocol v24)

```powershell
& $Godot --headless --path . res://tests/test_runner.tscn -- --perk-replication-only
python tools/test_multiplayer_skills.py --godot $Godot --players 2     # 3, 4도 같은 방식(퍽 구매 단계 포함)
python tools/test_quest_v21_compat.py --godot $Godot                   # v21·v22·v23 세대 거절
```

- `tests/unit/test_perk_protocol.gd`: 의도·결과·소유자 퍽 상태의 왕복과 거절(형식·길이·범위·추가 필드·다른 소유자·없는/중복 별·
  등급 범위·선행 누락·점수 불일치·초과 지출·최대 점수 초과), 형식이 틀린 의도의 sequence 반환, 스킬 소유자 상태의 `perk_revision`
  (없으면 v23 형태로 거절).
- `tests/integration/test_perk_replication.gd`(실제 로컬 호스트 + 서버 월드 런타임, 전송 기록 seam): 연결 전 요청 무시, 준비된
  피어마다 자기 상태(빈 등급도 완료), 구매 응답·상태는 요청자에게만, 다른 플레이어 불변, 같은 sequence 무시, 오래된 화면 `stale`,
  거절된 번호 재사용 불가, C·E 구매로 B만 2번 개방, 형식 오류 `invalid`·번호 소비, 이전 세션·연결·월드 revision `invalid`, 월드
  로딩 중 `transition`, 로딩 중 변경 보류 후 준비 시 최신 전체 상태, 재접속 시 새 연결·revision 1. 클라이언트 처리: 오래된 상태
  무시, 다른 소유자 무시, 대기 중이 아닌 응답 무시, 새 연결 시 revision·대기 초기화.
- 실제 ENet(`test_multiplayer_skills.py` 2·3·4인): B가 첫숨을 사서 호스트 확정·B 미러(잔여 0, 기력 회복 20)·다른 피어 등급 없음.
  처음 실행에서 첫숨처럼 스킬에 영향 없는 퍽은 스킬 소유자 상태를 다시 보내지 않아 B의 두 미러 revision이 어긋났다 → 스킬 상태
  재전송 서명에 `perk_revision`을 넣어 고쳤다.
- 세대 호환 9쌍(현재 쌍, v21 plain·structured, v22base·v23base 양방향) 통과. `NetworkManager` RPC는 41개 그대로(`PerkChannel`).

| 검사 | 변경 전 `be16c96`(P6) | P7 |
|---|---:|---:|
| P7 단독 검사 | 미등록 | 92개 단언 통과 |
| 전체 검사 | 10,172개 단언 | 10,264개 단언 통과 |
| 재시작 쓰기 / 읽기, 콘텐츠, 번역, 스프라이트, 60프레임 부팅, `git diff --check` | 통과 | 통과 |
| 멀티플레이 E2E 9종 + 스킬·퍽 ENet 2·3·4인 + 세대 호환 9쌍 | 통과 | 순차 실행 전부 통과 |

미검증: 원격 구매 UI는 P9에서 연다(이 단계는 서비스 API만). 실제 소켓 재접속은 단위 수준과 최초 동기화로 확인했다.

## 별자리 퍽 구매 확정 (P6)

```powershell
& $Godot --headless --path . res://tests/test_runner.tscn -- --perk-purchase-only
```

`tests/integration/test_perk_purchase.gd`(33개 단언):

- 오프라인 실제 액터: 조회는 3점에 A 가능, 정착지에서 A 구매(ok)와 알림 1회. 같은 C 요청 두 번(더블 클릭)은 한 번만(두 번째 `stale`),
  E 구매 직후 같은 액터가 2번 사용. 점수 부족 `no_points`는 알림 없음, 새 업적 뒤 현재 revision으로 재시도 성공. 다른 세션의 콜백은 `stale`.
- 재진입: 커밋 중 스탯 신호 콜백의 재구매는 `busy`, 저장 불가. 재진입으로 늘어난 등급 없음, 커밋 뒤 저장 가능.
- 거절: 피격 `hurt`, 귀환 채널 `busy`, 원정 `expedition`(조회는 가능), 사망 `dead`, 클라이언트 `no_authority`. 어느 거절도 등급 불변.
- 실제 로컬 호스트 + 서버 월드 런타임: 호스트 A는 정착지에서 투자(ok), 원정 중인 B는 `expedition`(B의 조회는 가능), 등급은 플레이어별.
- 수정한 결함: 커밋 뒤 `perk_state_changed` 처리에서 같은 값으로 다시 적용해도 스탯 신호가 나가 리스너가 새 구매를 일으킬 수 있었다.
  이제 같은 출처·값이면 바꾸지 않아 신호가 없다(`StatBlock.source_matches()`).

| 검사 | 변경 전 `f6f0a6e`(P5) | P6 |
|---|---:|---:|
| P6 단독 검사 | 미등록 | 33개 단언 통과 |
| 전체 검사 | 10,139개 단언 | 10,172개 단언 통과 |
| 재시작 쓰기 / 읽기, 콘텐츠, 번역, 스프라이트, 60프레임 부팅, `git diff --check` | 통과 | 통과 |
| 멀티플레이 E2E 9종 + 스킬 ENet 2·3·4인 | 통과 | 순차 실행 전부 통과 |

미검증: 원격 클라이언트의 구매 요청과 소유자 동기화는 P7.

## 별자리 퍽 효과 (P5)

```powershell
& $Godot --headless --path . res://tests/test_runner.tscn -- --perk-effects-only
```

`tests/integration/test_perk_effects.gd`(36개 단언, 실제 액터·물리 정지·고정 delta):

- 날갯짓 2는 공격력 +2(무기 피해 = 무기 기본 + 공격력), 첫숨은 기력 회복 +2. 등급이 사라진 별의 출처는 제거된다.
- 깃털 갑옷 1 + 수비 태세 해금: 2번 슬롯 사용, 방어 +5, 수비 태세 종료 후 +1. 퍽은 시간 효과 목록에 없다.
- 가벼운 발: 질주 비용 15(한 번만 지불), 수비 태세 해금 없이는 2번 잠김, 공유 정의는 20 유지, 비용이 바뀌어도 진행 중인 쿨다운 유지.
- 긴 호흡: 40/100에서 구매 직후 40/115, 전투 tick도 115 유지, 부활은 115로 충전.
- 조끼(방어 2) + 깃털 갑옷 2 = 4, 장비 재구성 후에도 4, 모자 미리보기 5. 3회 재적용 후 값·출처 수 동일.
- 저장·로드 후 최대 기력 115, 첫 기력 충전부터 115. 두 번째 플레이어의 퍽은 그 플레이어에게만, 재접속 후에도 출처 1개.
- 개인 상태 미러가 `StatBlock`을 교체하면 퍽을 한 번 다시 적용한다.

| 검사 | 변경 전 `36d3bfe`(P4) | P5 |
|---|---:|---:|
| P5 단독 검사 | 미등록 | 36개 단언 통과 |
| 전체 검사 | 10,103개 단언 | 10,139개 단언 통과 |
| 재시작 쓰기 / 읽기, 콘텐츠, 번역, 스프라이트, 60프레임 부팅, `git diff --check` | 통과 | 통과 |
| 멀티플레이 E2E 9종 + 스킬 ENet 2·3·4인 | 통과 | 순차 실행 전부 통과 |

미검증: 클라이언트는 아직 자기 퍽 등급을 받지 않는다(P7). 스킬 소유자 상태는 퍽 변경 때 다시 전송되지만 원격 등급 동기화는 P7에서 검증한다.

## 별자리 퍽 저장 (P4, Save v8)

```powershell
& $Godot --headless --path . res://tests/test_runner.tscn -- --perk-save-only
```

`tests/integration/test_save_v8_perks.gd`(99개 단언, 실제 `user://` 파일, 끝나면 primary·백업·임시 파일 삭제):

- 새 플레이어 1점, 업적 2개로 A·C·E 구매 → 저장 파일에 ID 순 등급만(파생 잔액·총점·revision·스탯 없음) → 새 게임(빈 등급) →
  로드 후 A·C·E와 0점, 업적 유지.
- v7 파일(업적 2개)은 경고 없이 v8로 이관되고 모든 플레이어가 빈 퍽으로 시작, 입력 불변, 로드 후 투자 0·잔액 3. v6 파일은 v7(쿨다운)
  → v8(퍽) 순서로 바뀌고 업적이 그대로 지나가며, 로드·재저장 뒤 v8로 다시 읽어도 3점.
- 접속하지 않은(분리된) 두 번째 플레이어의 등급 저장·복원과 로컬 플레이어와의 분리.
- 거절 18종(없는·별이 아닌·중복 ID, 소수·0·음수·최대 초과·문자열 등급, 필드 누락·추가, 배열 아님, `perks` 섹션 누락, 개인 섹션
  추가 필드, `achievements` 누락, 선행 누락, 초과 지출, 업적이 줄어 생긴 초과 지출): 로드 실패, live 세션·파일 불변.
- 두 번째 플레이어만 손상된 파일은 전체가 거절되어 첫 플레이어만 적용되는 일이 없다.
- 손상(초과 지출) primary + 정상 백업은 백업으로 복구, 둘 다 깨지면 로드 실패·세션 유지.
- 수정한 결함: v8 개인 섹션에서 `achievements`가 빠진 파일이 스크립트 오류를 냈다. 이제 v6 읽기가 형식 오류로 거절한다(기존 v6 거절
  테스트가 발견).

현재 버전 기대값 7 → 8: `tests/test_runner.gd`, `tests/stability_tests.gd`, `tests/unit/test_save_v4.gd`·`test_save_v6.gd`·
`test_save_v6_recovery.gd`·`test_save_v6_migration_fixtures.gd`·`test_save_migration.gd`·`test_inventory_persistence.gd`·
`test_inventory_slots.gd`·`test_player_animation_presentation.gd`, `tests/integration/multiplayer_probe.gd`, `tools/test_multiplayer_restart.py`.
S3 테스트는 `CURRENT_VERSION`을 읽도록 바꿨다.

| 검사 | 변경 전 `9ed0c92`(P3) | P4 |
|---|---:|---:|
| P4 단독 검사 | 미등록 | 99개 단언 통과 |
| 전체 검사 | 10,004개 단언 | 10,103개 단언 통과 |
| 재시작 쓰기 / 읽기 | 1개 / 25개 | 1개 / 25개 통과 |
| 콘텐츠·번역·스프라이트·60프레임 부팅·`git diff --check` | 통과 | 통과 |
| 멀티플레이 E2E 9종 + 스킬 ENet 2·3·4인 | 통과 | 순차 실행 전부 통과(재시작 probe는 Save v8 확인) |

미검증: 퍽 효과(스탯·스킬)는 아직 적용되지 않는다(P5). 구버전 빌드는 v8 파일을 미래 버전으로 거절한다.

## 별자리 퍽 포인트와 구매 규칙 (P3)

`tests/unit/test_perk_service.gd`(42개 단언, `--perk-only`에 포함, 분리된 모델):

- 업적 기록 없음 1점, 정책 업적 2개 + 정책 밖 업적 1개는 3점, 정책 업적 전부 6점(콘텐츠 검증 예산과 같음).
- 3점에서 A·C·E 구매 → 0점. F는 B 0/1 미달(C 1 충족)로 PREREQUISITE, B는 NO_POINTS.
- 같은 요청 두 번은 한 번만 오르고(두 번째 STALE_RANK), 이전 화면의 B 1 요청은 B 2가 되지 않는다(STALE_REVISION). 4점이면 A·B 2·D.
- MAX_RANK, NO_POINTS, PREREQUISITE, 없는 별·스킬 ID(UNKNOWN_PERK)는 등급·revision·신호를 바꾸지 않는다. 조회는 상태 불변.
- 두 플레이어의 업적·구매·revision이 독립.
- 예산 revision: 첫 기록은 조용히, 정책 업적 해금은 1회, 같은 예산·재평가·보상 수령·정책 밖 업적은 0회. 예산 변경 전 화면의 구매는 STALE_REVISION.
- 정책 검증: 중복·없는 ID·업적이 아닌 ID·음수 시작점 거절.

| 검사 | 변경 전 `b70ba75`(P2) | P3 |
|---|---:|---:|
| 퍽 단독 검사(P1~P3) | 96개 단언 | 138개 단언 통과 |
| 전체 검사 | 9,962개 단언 | 10,004개 단언 통과 |
| 재시작 쓰기 / 읽기, 콘텐츠, 번역, 스프라이트, 60프레임 부팅, `git diff --check` | 통과 | 통과 |

저장·통신 변경이 없어 멀티플레이 E2E는 실행하지 않았다. 퍽 기록은 아직 저장되지 않는다(P4).

## 별자리 퍽 그래프 (P2)

`tests/unit/test_perk_graph.gd`(36개 단언, `--perk-only`에 포함):

- 최소 도달 비용 A 1·B 2·C 2·D 4·E 3·F 4, F 경로는 A를 한 번만 포함(A 1·B 1·C 1·F 1), D 경로는 B 2, 없는 별은 -1.
- 6점 예산에서 미투자 포함 28가지 배분, 6점을 모두 쓰는 배분 7가지, 여섯 별 모두 어떤 배분에 등장, F 단독은 불가.
- 임시 배치로 순환 A→B→A(두 ID와 루트 부재 보고), 불가능한 선행 등급, 지도 밖 좌표, 같은 좌표, 소속 없는 별, 두 별자리 소속,
  다른 별자리의 선행과 루트 없는 별자리를 거절한다. 예산 3을 주입하면 D·F가 경로와 함께 오류, E는 통과. 전체 완성 8점이 예산 4를
  넘는 것은 허용된다. 배치 전후 등록 목록 불변, 운영 데이터는 예산 6으로 오류 없음.

| 검사 | 변경 전 `4864395`(P1) | P2 |
|---|---:|---:|
| 퍽 단독 검사(P1+P2) | 60개 단언 | 96개 단언 통과 |
| 전체 검사 | 9,926개 단언 | 9,962개 단언 통과 |
| 콘텐츠 / 번역 | 67개 / 435개 | 67개 / 435개 |
| 재시작 쓰기 / 읽기, 스프라이트, 60프레임 부팅, `git diff --check` | 통과 | 통과 |

콘텐츠 검증 로직만 바뀌어 멀티플레이 E2E는 실행하지 않았다. 운영 검증의 예산 검사는 P3의 포인트 정책에서 켠다(지금은 -1로 생략).

## 별자리 퍽 정의 (P1)

```powershell
& $Godot --headless --path . res://tests/test_runner.tscn -- --perk-only
```

`tests/unit/test_perk_definition.gd`(60개 단언): 여섯 별의 최대 등급·등급당 1점·선행·효과(종류·스탯·스킬·수치)와 귀환새자리의
여섯 좌표, 총 8등급, 번역 키를 확인한다. 등록된 리소스는 하위 Resource까지 직접 복제해 바꾸고 `validate_batch()`로 0점 비용, 등급 수
불일치, 최대 등급 0, NaN·무한 수치, 알 수 없는 스탯, `max_health`, 0 스탯 수치, 효과 ID를 가리키는 스킬, 없는 스킬, 수치가 있는 해금,
음수 감소, 스킬 효과의 스탯, 효과 없음, 자기 참조, 별이 아닌 선행, 선행 등급 초과, 중복 선행, 빈 이름, 범위 밖 좌표, 별이 아닌
별자리 항목을 각각 거절하는지 본다. 배치 전후 등록 목록과 원본 값(하위 Resource 포함)이 같다. 콘텐츠 수 고정 검사는 60 → 67.

| 검사 | 변경 전 `f2b842f`(S9) | P1 |
|---|---:|---:|
| 콘텐츠 / 번역 키 | 60개 / 421개 | 67개 / 435개, 미사용 0개 |
| P1 단독 검사 | 미등록 | 60개 단언 통과 |
| 전체 검사 | 9,866개 단언 | 9,926개 단언 통과 |
| 재시작 쓰기 / 읽기, 스프라이트, 60프레임 부팅, `git diff --check` | 통과 | 통과 |

정적 데이터만 추가했으므로 멀티플레이 E2E는 이 단계에서 실행하지 않았다(통신·저장 변경 없음). 그래프 검증은 P2, 구매·저장·적용은 P3 이후.

## 플레이어 스킬 최종 인수 검증 (S9)

재현 명령(각각 새 임시 `APPDATA`/`LOCALAPPDATA`, 순차 실행):

```powershell
python tools/check_project.py --godot $Godot
& $Godot --headless --path . res://tests/test_runner.tscn -- --skill-playthrough-only
# CLAUDE.md 0절의 재시작·월드·서버 런타임·숲 검사 9종
python tools/test_multiplayer_skills.py --godot $Godot --players 2
python tools/test_multiplayer_skills.py --godot $Godot --players 3
python tools/test_multiplayer_skills.py --godot $Godot --players 4
& $Godot --path . --resolution 1280x720  res://tests/integration/skill_hud_capture_probe.tscn -- --shots <dir>
& $Godot --path . --resolution 1920x1080 res://tests/integration/skill_hud_capture_probe.tscn -- --shots <dir>
```

- `tests/integration/test_skill_playthrough.gd`(36개 단언, 실제 정착지·하수구 씬, 액터 물리는 실제 clock, 세션 시간은 고정 delta):
  음식(이동 속도 ×1.15)과 조끼(방어 +2)를 둔 채 공격 중 질주 BUSY → 공격 종료 후 질주(음식 속도 위에 더해지고 음식 유지) →
  장비창 미리보기가 질주 속도와 모자 방어를 함께 계산 → 하수구 진입 후 쿨다운 11초·새 액터 질주 속도 → 효과 종료 후 음식 속도 복귀 →
  회피 중 BUSY → 12초 뒤 재사용(1회 지불) → 사망 중 쿨다운 정지 → 정착지 부활(라우터 경로)에서 이어짐 → 정착지 저장 → 새 게임(빈
  쿨다운) → 로드 후 쿨다운·효과·음식·조끼 복원. 운영 콘텐츠의 수비 태세는 잠김이고 부활 뒤에도 LOCKED.
- 실제 ENet(`test_multiplayer_skills.py`): 호스트·원격 모두 퍽 없이 질주, 요청자만 1회 지불, 중복·재사용 번호 무시, 효과 종료 교정.
  4인은 호스트·B가 정착지, C·D가 하수구로 나뉘어 C·D가 동시에 사용하고 각 월드 안에서만 표현을 받는다. 각 클라이언트가 자기
  HUD(`SkillSlotBar`)를 만들어 소유자 상태로 질주 진행 중(대기 11~12초)·수비 태세 잠김을 표시하는지 확인한다. 개인 비용·쿨다운은
  소유자 상태로만 가고(단위 검사에서 수신 범위 확인) 표현 이벤트에는 없다.
- 실제 화면(Windows 창, 두 해상도 `SKILL HUD CAPTURE PASS`): S6 화면에 더해 하수구 귀환 채널(Q) 화면과 퀘스트 일지(K) 화면을
  저장했다. 귀환 막대는 상단 가운데라 슬롯 줄과 겹치지 않고(검사), 퀘스트 일지는 모달로 슬롯을 덮는다. 숫자 키·잠금·남은 시간·
  한영 표시는 S6 캡처와 같이 확인했다.
- 테스트 전용 권한: `GameSession.set_skill_access_override_for_tests()`는 테스트에서만 호출되고 운영 콘텐츠는
  `skill_sprint` 허용·`skill_guard` 잠김 그대로다.

| 검사 | 변경 전 `2ff6c91`(S8) | S9 |
|---|---:|---:|
| S9 단독 검사 | 미등록 | 36개 단언 통과 |
| 전체 검사 | 9,830개 단언 | 9,866개 단언 통과(러너 약 76초) |
| 콘텐츠 / 번역 | 60개 / 421개 | 60개 / 421개, 미사용 0개 |
| 재시작 쓰기 / 읽기 | 1개 / 25개 | 1개 / 25개 통과 |
| 스프라이트·60프레임 부팅·`git diff --check` | 통과 | 통과 |
| 멀티플레이 E2E 9종 | 통과 | 순차 실행 전부 통과 |
| 스킬 ENet 2·3·4인(클라이언트 HUD 포함) | 통과 | 전부 통과 |
| 실제 화면 1280×720 / 1920×1080 | 통과 | 통과(원정·일지 화면 추가) |

미실행·위험(인수 보류 항목 없음): 실제 소켓 재접속·중간 합류의 교정은 단위 검사와 최초 동기화로 확인했다. 원격 화면의 실제 창
캡처는 하지 않았고 헤드리스 프로브의 HUD 상태로 대신했다. 배포 EXE 쌍 검증(`build_windows_demo.py`)은 돌리지 않았다.
**인계:** 별자리 퍽 P5에서 수비 태세 사용권과 질주 비용 감소를 `resolve_skill_access()`에 연결한 뒤 두 스킬(싱글·호스트·원격,
HUD 비용·잠금 표시, 소유자 상태의 granted/cost 갱신)을 다시 검증해야 한다.

## 플레이어 스킬 멀티플레이 (S8)

```powershell
& $Godot --headless --path . res://tests/test_runner.tscn -- --skill-replication-only
python tools/test_multiplayer_skills.py --godot $Godot --players 2   # 3, 4도 같은 방식, 역할별 독립 user://
```

`tests/integration/test_skill_replication.gd`(49개 단언, 실제 로컬 호스트 + 서버 월드 런타임, 가짜 피어 42·43의 전송은 기록 seam):

- 연결 전 요청 무시, 준비된 피어마다 다른 connection serial과 자기 소유자 상태(소유자 검증 통과), 재입장 시 전체 상태 재전송·revision 증가.
- 사용: 응답은 요청자에게만, 요청자 스태미나만 20 감소, 같은 월드 표현 1회, 새 소유자 상태는 소유자에게만(쿨다운 12·효과·잠긴 2번).
- sequence: 같은·이전 번호 무응답, 잠김 거절 뒤 같은 번호로 슬롯 1 재시도 무시, 형식 오류는 INVALID_SLOT으로 답하고 번호 소비.
- 문맥: 이전 세션·연결은 INVALID_SESSION, 다른 월드 revision은 INVALID_ACTOR, 다른 생명·사망 전 패킷·부활 후 옛 생명은 NOT_ALIVE,
  월드 미준비는 INVALID_ACTOR. 거절은 표현도 쿨다운도 만들지 않는다.
- 이벤트: 시간 경과만으로는 전송 없음, 효과 종료 때 1회(효과 0·쿨다운 8), 쿨다운 종료 때 1회.
- 재접속: 떠나면 연결을 잊고, 다시 준비되면 더 큰 serial·revision 1부터, 이전 연결의 요청은 INVALID_SESSION.
- 클라이언트 미러: 같은 `EffectRuntimeModel`·`StatBlock`에 쿨다운과 질주 효과를 반영, 음식 효과 유지, 효과 종료 반영, 스킬이 아닌
  ID의 스냅샷은 전체 거절하고 아무것도 바꾸지 않는다.

`tools/test_multiplayer_skills.py`(실제 ENet, 호스트 + 클라이언트 1~3):

- 호스트 자신의 키(호스트 표현 액터 → 같은 서버 경로)와 B의 키(키 반복 5회 포함)가 각각 1회만 확정되고, 프레임 간 스태미나 하락
  횟수가 피어별 사용 횟수와 정확히 같다(요청자만 지불).
- B는 자기 쿨다운(10~12초)과 효과를 미러링하고, 호스트(같은 월드)는 B의 표현을 받는다.
- 중복 패킷 재전송과 거절된 번호의 슬롯 1 재사용은 결과 1회(LOCKED)·확정 0회.
- 호스트에서 효과가 끝나면 폴링 없이 B의 미러에서 효과가 사라진다.
- 3·4인: C(와 D)가 하수구로 이동해 동시에 사용. 정착지 호스트·B는 하수구 표현을 받지 않고, 하수구의 C·D는 서로의 표현만 받는다.

| 검사 | 변경 전 `5da3744`(S7) | S8 |
|---|---:|---:|
| S8 단독 검사 | 미등록 | 49개 단언 통과 |
| 전체 검사 | 9,781개 단언 | 9,830개 단언 통과 |
| 재시작 쓰기 / 읽기 | 1개 / 25개 | 1개 / 25개 통과 |
| 콘텐츠·번역·스프라이트·60프레임 부팅·`git diff --check` | 통과 | 통과 |
| 멀티플레이 E2E 9종 | 통과 | 순차 실행 전부 통과 |
| 스킬 ENet 2·3·4인 | — | 전부 통과 |

미검증: 실제 소켓 재접속과 중간 합류의 소유자 교정은 단위 수준(연결 serial)과 각 클라이언트의 최초 동기화로만 확인했다. 클라이언트
HUD 표시는 S9에서 프로브로 확인한다.

## 플레이어 스킬 프로토콜 (S7, Protocol v23)

```powershell
& $Godot --headless --path . res://tests/test_runner.tscn -- --skill-protocol-only
python tools/test_quest_v21_compat.py --godot $Godot     # v21·v22 세대와 혼합 쌍 거절, 현재 쌍의 퀘스트 여정
```

`tests/unit/test_player_skill_protocol.gd`(80개 단언):

- 명령: 왕복, 슬롯 0·3·실수, 문자열·0·범위 초과 sequence, 빈·긴·숫자 세션, connection 0, 음수 revision·생명, 빈·대문자·긴 월드,
  비용·퍽 같은 추가 필드, 생명 누락을 거절한다. 형식이 틀린 명령도 sequence를 돌려줘 호스트가 먼저 소비할 수 있다.
- 결과: 왕복과 코드 복원, INVALID_SLOT 형태, 미지·음수·문자열 코드, 슬롯과 다른 스킬, NaN·음수·무한 비용, sequence 0, 추가 필드 거절.
- 소유자 상태: 완전한 상태 수락·왕복, 다른 소유자·빈 소유자 거절, 슬롯 누락·중복·초과·범위 밖, 콘텐츠와 다른 스킬, 음수·NaN·무한,
  정의 초과 쿨다운·지속 초과 효과·쿨다운보다 긴 효과, 음수 비용, 숫자 granted, 형식 오류, revision·connection 0, 빈 세션, 추가
  필드 거절. `capture()`는 세션을 바꾸지 않고 유효한 상태를 만든다.
- 표현: 왕복, 키 5개뿐이고 비용·쿨다운·효과·player_id·권한이 없음, 스킬이 아닌 ID·peer 0·sequence 0·음수 revision·잘못된
  월드·비공개 필드 거절.
- 수신 측: 클라이언트 세션이 아니면 유효한 패킷도 신호를 내지 않고, 오프라인 요청·비호스트 결과 전송은 거절된다.

구버전 연결: 처음에는 RPC를 `NetworkManager`에 추가했는데 v22 쌍에서 "rpc node checksum failed"로 거절 메시지(`_reject_handshake`)
조차 전달되지 않았다. RPC를 `PlayerSkillChannel` 자식 노드로 옮겨 `NetworkManager` RPC 수를 41개로 유지한 뒤 v22↔v23 양방향이
버전으로 거절됐다. 호환 도구에 v22base 혼합 쌍을 추가하고 프로브가 v22base 세대를 알아보게 했다(같은 콘텐츠 모드는 현재 쌍만 남음).

| 검사 | 변경 전 `45f4b15`(S6) | S7 |
|---|---:|---:|
| S7 단독 검사 | 미등록 | 80개 단언 통과 |
| 전체 검사 | 9,701개 단언 | 9,781개 단언 통과 |
| 재시작 쓰기 / 읽기 | 1개 / 25개 | 1개 / 25개 통과 |
| 콘텐츠·번역·스프라이트·60프레임 부팅·`git diff --check` | 통과 | 통과 |
| 멀티플레이 E2E 9종 | 통과 | 순차 실행 전부 통과 |
| 세대 호환(현재 쌍, v21 plain·structured, v22base 양방향) | — | 7쌍 전부 통과 |

미검증: 이 단계는 메시지를 선언·검증만 한다. 호스트 전송·클라이언트 적용·원격 입력은 S8.

## 플레이어 스킬 HUD (S6)

```powershell
& $Godot --headless --path . res://tests/test_runner.tscn -- --skill-hud-only
# 실제 창(헤드리스 아님). 해상도마다 새 임시 사용자 경로에서 실행한다.
& $Godot --path . --resolution 1280x720 res://tests/integration/skill_hud_capture_probe.tscn -- --shots <dir>
& $Godot --path . --resolution 1920x1080 res://tests/integration/skill_hud_capture_probe.tscn -- --shots <dir>
```

헤드리스 `tests/integration/test_skill_hud.gd`(30개 단언):

- HUD가 `SkillSlotBar`를 만들고 `_bind_player()`로 함께 바인딩한다. 새 게임 1은 사용 가능, 2는 잠김(영문 줄 전체 비교), 기력 10은
  기력 부족 상태.
- 1 사용 직후 지속 4초·대기 12초가 함께 보이고, 4초 뒤 효과 표시가 사라지고 대기 8초. 읽기 전후 세션 불변.
- 같은 표시값이면 다시 쓰지 않는다(`text_writes` 불변, 0.25초 경과도 불변), 바뀌면 다시 쓴다.
- 거절 사유(잠김·대기 중)와 성공 확인(`Sprint!`)을 다른 종류로 표시하고 1.6초 뒤 지운다. 모든 거절 코드에 문구가 있다.
- 한국어 전환 시 `[2] 수비 태세 · 기력 25 · 잠김`, 다시 영어로 복귀.
- 바인딩 해제 후 이전 액터 이벤트 무시, 세션 종료 시 해제.
- 질주 2초 뒤 정착지 저장 → 새 게임 → 로드 → 새 액터 바인딩 시 HUD 지속 2초·대기 10초가 모델과 일치.

실제 화면 `tests/integration/skill_hud_capture_probe.tscn`(Godot 4.8, Windows 창, 각 해상도 `SKILL HUD CAPTURE PASS`):
`core/boot.tscn`을 띄워 메뉴 버튼으로 새 게임을 시작하고 뷰포트에 실제 키 이벤트(2, 1, I)를 넣는다. 슬롯 상태·모델 일치·화면 안
배치·HUD 버튼과 겹치지 않음을 검사하고, 새 게임, 잠금 거절, 질주 중, 인벤토리 열림, 한국어 질주 중·대기 화면을 저장했다.
사람이 확인한 결과: 슬롯 줄은 조작 패널 바로 위 왼쪽에 있고 HUD 버튼·체력 줄·멀티플레이 패널과 겹치지 않는다. 인벤토리
창은 열릴 때 그 위를 덮는다(창이 우선). 첫 캡처에서 밝은 배경 위 글자가 잘 안 읽혀 외곽선을 추가한 뒤 다시 확인했다.
1920×1080 창은 이 PC에서 뷰포트 1302×720(내용 스케일)으로 보고된다. 상단 상태줄이 멀티플레이 패널에 가리는 것은 기존 화면이다.

| 검사 | 변경 전 `371c947`(S5) | S6 |
|---|---:|---:|
| S6 단독 검사 | 미등록 | 30개 단언 통과 |
| 전체 검사 | 9,671개 단언 | 9,701개 단언 통과 |
| 한영 번역 키 | 408개 | 421개, 미사용 0개 |
| 재시작 쓰기 / 읽기 | 1개 / 25개 | 1개 / 25개 통과 |
| 콘텐츠·스프라이트·60프레임 부팅·`git diff --check` | 통과 | 통과 |
| 멀티플레이 E2E 9종 | 통과 | 순차 실행 전부 통과 |
| 실제 화면 1280×720 / 1920×1080 | — | 통과 |

미검증: 원정의 귀환 진행 막대와 퀘스트 추적 위젯이 동시에 떠 있는 화면은 캡처하지 않았다(S9). 멀티플레이 HUD는 S8 이후.

## 플레이어 스킬 키 입력 (S5)

`tests/unit/test_local_input_context.gd`에 추가했다(전체 러너에서 실행).

- `use_skill_1`/`use_skill_2`가 `project.godot`에 숫자 행 1·2(physical keycode)로 있고 `GAMEPLAY_ACTIONS`에 포함되며
  J·Shift·Q·E·I·P와 겹치지 않는다.
- 새로 누른 1은 슬롯 1을 한 번 요청하고 키 반복(echo) 5회는 무시, 떼었다 누르면 재요청, 2는 슬롯 2.
- 창 소유자 둘: 둘 다 닫힐 때까지 막히고, 누른 채 닫으면 기존·교체 입력 컴포넌트 모두 발동하지 않으며 뗀 뒤 한 번만 된다.
- 포커스 상실로 키가 풀린 경우 아무것도 요청하지 않고 다시 누르면 한 번 요청한다(플랫폼 해제를 `Input.action_release`로 모사).
- 실제 오프라인 `player.tscn`: 1을 누르고 키 반복 10회 → OK 한 번, 비용 20·쿨다운 12 한 번. 재입력은 COOLDOWN. 2는 LOCKED.
  공격 중 회피 예약이 있을 때 2를 눌러도 행동 상태·예약 sequence·스태미나·쿨다운·효과가 그대로다. 창이 열려 있으면 발동하지 않는다.
- 소켓을 연 실제 호스트의 서버 런타임 액터(호스트·원격 모두)는 `accepts_local_requests()`가 거짓이고 키 신호가 아무것도 바꾸지 않는다.
- 변형 확인: 슬롯 1을 키 반복 허용으로 바꾸면 6건 실패.

| 검사 | 변경 전 `8fc9ece`(S4) | S5 |
|---|---:|---:|
| 전체 검사 | 9,638개 단언 | 9,671개 단언 통과(S5 +33) |
| 재시작 쓰기 / 읽기 | 1개 / 25개 | 1개 / 25개 통과 |
| 콘텐츠·번역·스프라이트·60프레임 부팅·`git diff --check` | 통과 | 통과 |
| 멀티플레이 E2E 9종 | 통과 | 순차 실행 전부 통과 |

미검증: 실제 창에서 OS 키 입력과 포커스 전환(S6·S9 화면 검증에서 확인), HUD 표시(S6), 멀티플레이 입력(S8).

## 플레이어 스킬 발동 (S4)

```powershell
& $Godot --headless --path . res://tests/test_runner.tscn -- --skill-service-only
```

`tests/integration/test_skill_service.gd`는 실제 `player.tscn` 액터를 띄우고 물리 처리를 멈춘 뒤 정해진 `delta`만 쓴다.

- 조회: 질주 허용·20, 수비 태세 잠김·25, 스킬이 아닌 ID·빈 플레이어 무효, 조회 전후 세션 불변.
- 스태미나 100·속도 190에서 질주 → 결과(OK·슬롯 1·비용 20), 80·235, 쿨다운 12, `skill:skill_sprint` 효과, 실행 이벤트 1회.
  즉시 재사용은 COOLDOWN. 4초 뒤 190·8초, 세션 시간은 스태미나를 채우지 않고 물리 tick만 재생(+18/초). 11.5초는 COOLDOWN,
  12초 뒤 재사용 성공(60).
- 거절: 잠긴 2번(LOCKED·25), 슬롯 0·3·-1(INVALID_SLOT), 스태미나 19(NO_STAMINA), 정확히 20은 성공. 거절은 스태미나·쿨다운·
  효과·예약·행동 상태를 바꾸지 않는다.
- BUSY: 피격, 회피, 공격 선딜·후딜, 등반, 귀환 채널, 공격 중 예약된 회피, 그리고 IDLE이지만 예약이 남은 상태. 예약 sequence 보존.
- 재진입: 스탯·쿨다운 신호 콜백 안의 재발동은 BUSY, 저장·로드는 거절. 비용·쿨다운·효과·이벤트는 한 번.
- 격리된 테스트 권한의 수비 태세: 스태미나 75, 방어 +4, 3 피해는 최소 1, 10 피해는 6, 5초 뒤 방어 복귀, 권한 제거 후 다시 LOCKED.
- 공중 사용 허용. 비권위(NO_AUTHORITY), 액터 없음·다른 월드(INVALID_ACTOR), 메뉴(INVALID_SESSION), 사망·부활 대기·은퇴한
  액터(NOT_ALIVE), 교체 액터 성공.
- 실제 발동 2초 뒤 내보낸 상태가 Save v7 staging을 통과하고 효과 2초·쿨다운 10초를 가진다(S3 후속 확인).
- 변형 확인: 커밋 중 저장 차단 제거 시 2건, IDLE 예약 검사 제거 시 3건 실패.

| 검사 | 변경 전 `c0354c9`(S3) | S4 |
|---|---:|---:|
| S4 단독 검사 | 미등록 | 82개 단언 통과 |
| 전체 검사 | 9,556개 단언 | 9,638개 단언 통과 |
| 재시작 쓰기 / 읽기 | 1개 / 25개 | 1개 / 25개 통과 |
| 콘텐츠·번역·스프라이트·60프레임 부팅·`git diff --check` | 통과 | 통과 |
| 멀티플레이 E2E 9종 | 통과 | 순차 실행 전부 통과 |

미검증: 키 입력(S5), HUD(S6), 멀티플레이 요청(S7·S8)은 아직 없다.

## 플레이어 스킬 저장 (S3, Save v7)

```powershell
& $Godot --headless --path . res://tests/test_runner.tscn -- --skill-save-only
```

`tests/integration/test_save_v7_skill_cooldowns.gd`는 실제 `user://` 파일로 검사한다(임시 사용자 경로, 끝나면 primary·
`.bak`·`.tmp`·`.corrupt`를 지운다). S4 발동이 아직 없으므로 `skill:<id>` 출처 효과와 쿨다운을 직접 걸어 사용을 모사한다.

- 코덱: NaN·무한대·음수·배열 아님·텍스트가 아닌 ID를 거절하고 거절 시 상태를 바꾸지 않는다. ID 순으로 쓴다.
- 새 게임은 빈 `skill_cooldowns`를 쓴다. 쿨다운이 없을 때만 v5 형태 flat export를 허용한다.
- 질주 2초 뒤 정착지 저장 → 파일에 효과 2초·쿨다운 10초, 스태미나·peer·sequence 없음 → 새 게임 → 로드 → 효과 2초·
  쿨다운 10초·이동 속도 +45, 조기 재사용 불가 → 2초 뒤 효과 종료·쿨다운 8초.
- 분리된 두 번째 플레이어의 쿨다운·효과 저장과 복원, 로컬 플레이어와의 분리.
- v6 파일: 경고 없이 v7로 이관되고 모든 플레이어가 빈 쿨다운으로 시작, 이관 입력 불변, 로드 후 v7로 재저장.
  `skill:` 효과를 가진 v6 파일은 거절.
- 거절 18종(필드 누락·배열 아님·레코드 형식·키 누락·미지 필드·빈/중복/미등록/비스킬 ID·텍스트·0·음수·상한 초과 시간,
  효과보다 짧은 쿨다운, 쿨다운 없는 스킬 효과, 다른 스킬의 효과 ID, 미등록 스킬 출처): 로드 실패, live 세션·파일 불변.
- 손상된 primary(범위 밖 쿨다운, 읽을 수 없는 JSON) + 정상 backup → backup 복구와 그 쿨다운·효과 복원.
- 원정 중 저장 거부와 파일 미생성.
- 쿨다운 reader를 건너뛰는 변형에서 46건이 실패해 검출을 확인했다.

기존 현재 버전 기대값(`CURRENT_VERSION`·`format_version` 6)은 7로 갱신했다: `tests/test_runner.gd`,
`tests/stability_tests.gd`, `tests/unit/test_save_v4.gd`·`test_save_v6.gd`·`test_save_v6_recovery.gd`·
`test_save_v6_migration_fixtures.gd`·`test_save_migration.gd`·`test_inventory_persistence.gd`·`test_inventory_slots.gd`·
`test_player_animation_presentation.gd`, `tests/integration/multiplayer_probe.gd`, `tools/test_multiplayer_restart.py`.
미래 버전 거절 사례는 `CURRENT_VERSION + 1`로 바꿨다. v1–v6 fixture는 그대로다.

| 검사 | 변경 전 `ccb9846`(S2) | S3 |
|---|---:|---:|
| S3 단독 검사 | 미등록 | 116개 단언 통과 |
| 전체 검사 | 9,440개 단언 | 9,556개 단언 통과 |
| 재시작 쓰기 / 읽기 | 1개 / 25개 | 1개 / 25개 통과 |
| 콘텐츠·번역·스프라이트·60프레임 부팅·`git diff --check` | 통과 | 통과 |
| 멀티플레이 E2E 9종 | 통과 | 순차 실행 전부 통과(재시작 probe는 Save v7 확인) |

미검증·위험: 실제 발동(S4)으로 만든 상태의 저장은 S4 이후 다시 확인한다. 구버전 빌드는 v7 파일을 미래 버전으로 거절한다.

## 플레이어 스킬 쿨다운 (S2)

S1과 같은 임시 사용자 경로에서 실행한다. S2 단독 검사는 단위·통합 두 파일을 함께 돌린다.

```powershell
& $Godot --headless --path . res://tests/test_runner.tscn -- --skill-cooldowns-only
```

- `tests/unit/test_skill_state.gd`: 시작·감소·ID별 독립, 쿨다운 중 재시작 거절(시간 불변·신호 없음), 0 도달과 큰
  `delta`의 만료 1회, 0·음수·NaN·±무한대 시작 시간과 `delta` 무시, `reset()`의 무신호 초기화, 거짓 guard의
  시작·진행·만료 차단, `PlayerState`의 guard 공유와 `reset()`/`restore()` 초기화, 같은 tick에 만료된 스킬을 앞선
  리스너가 다시 시작한 경우 만료 알림 생략을 검사한다.
- `tests/integration/test_skill_cooldown_session.gd`: 소켓 없이 호스트를 모사해 A 질주 12초 → 4초 뒤 A 8초·B 0초,
  A의 수비 태세 독립 진행, B의 월드 이동, 분리 중 5초 경과 후 다른 peer로 재접속해 8초 → 1초 뒤 7초, B 사망·
  `complete_respawn()`·`arm_player_life()` 사이 정지, 효과 일시정지, 비권위 미러의 진행·시작·만료 차단, 큰 `delta`의
  플레이어별 만료 1회를 검사한다. 오프라인에서는 메뉴 단계 정지, 정착지 액터 교체, 원정 진입, 사망·부활 대기,
  새 세션의 빈 상태와 은퇴한 상태의 정지를 확인한다. 검사 동안 `GameSession`의 프레임 처리를 멈추고 정해진
  `delta`만 쓴다. 공유 스킬 리소스의 값은 전후 비교한다.
- 일시정지 게이트를 제거한 변형에서는 S2 단독 검사가 2건 실패해 게이트가 실제로 검출됨을 확인했다.

Godot `4.8.stable.official.6b1d9928d`, 새 임시 `APPDATA`/`LOCALAPPDATA`에서 변경 전(`dbc3fb9` 사본)과 후에 실행했다.

| 검사 | 변경 전 `dbc3fb9` | S2 |
|---|---:|---:|
| 콘텐츠 / 한영 번역 키 | 60개 / 408개 | 60개 / 408개, 미사용 0개 |
| S2 단독 검사 | 미등록 | 90개 단언 통과 |
| 전체 검사 | 9,350개 단언 | 9,440개 단언 통과 |
| 재시작 쓰기 / 읽기 | 1개 / 25개 | 1개 / 25개 통과 |
| 스프라이트 검증, 60프레임 부팅, `git diff --check` | 통과 | 통과 |
| 멀티플레이 E2E 9종(재시작 2인 정상·비정상·3인, 월드·서버 런타임·숲 2·3인) | — | 순차 실행 전부 통과 |

미검증·위험: 쿨다운은 아직 저장되지 않으므로 로드하면 비어 있다(S3). 발동·입력·HUD·소유자 복제가 없어 실제
게임 화면과 원격 클라이언트에서의 표시는 확인하지 않았다(S4~S8). 비권위 미러는 guard로 진행을 막을 뿐 값을
받지 않는다.

## 퀘스트 이벤트 회귀

`--event-transactions-only`는 현재 처리 중인 마지막 사건의 저장 차단, 상태 소비자와 관찰자 순서, 재진입 FIFO, 모델 교체, 보상·후속 퀘스트 저장을 검증한다. `--event-benchmark-only`는 선택 실행이며 사건별 처리 시간, 최대 대기 깊이, WeakRef 해제 및 Godot 메모리·객체 지표를 출력한다.

전체 test runner가 공통 이벤트 계약과 오프라인 채집 여정을 포함한다. 단독 재현은 `res://tests/test_runner.tscn -- --quest-events-only` 또는 `--quest-journey-only`를 사용한다. Windows 창에서는 후자를 `--rendering-method gl_compatibility`로 실행할 수 있다. 실제 사용자 데이터와 분리한 테스트용 APPDATA에서 실행한다. 기존 인벤토리 입력 검사는 `--inventory-ui-only`다.

## 퀘스트·도전과제 도메인 (STEP 3)

신규 모델은 운영 세션에 연결되지 않았으므로 격리 fixture(`tests/fixtures/quest_domain_harness.gd`, `ContentOverlayRegistry`)에서 검증한다. 모두 기본 runner 에 포함되며 단독 실행 옵션은 다음과 같다.

| 옵션 | 범위 |
|---|---|
| `--quest-content-only` | 확장 퀘스트·도전과제 정의, 이벤트 타입 계약, 콘텐츠 그래프·배치 검증, 등록 ID 를 교체하는 배치의 재검증(`test_content_batch_replacement`) |
| `--quest-domain-only` | 단계 진행, 회차·누계·보고·수령, 확장/legacy 규칙 격리와 v5 형태 출력 경계 |
| `--achievement-only` | 도전과제 상태·집계·재평가·보상 거래, 게시 revision 순서(`test_achievement_publish_order`) |
| `--quest-dispatch-only` | 실제 GameSession dispatcher 위의 파생 사실·거래 경계, 시나리오 1~10 통합 여정 |
| `--quest-migration-only` | v5 목표 순서 이관표, v5 → v6 이관 fixture 의 자기 일관성과 v5 로더 대조 |

도전과제 성능 측정은 `--event-benchmark-only` 의 `ACH BENCH` 행이다.

## 실제 결과 생산자 (STEP 5-1)

`--event-producers-only`(`tests/integration/test_gameplay_event_producers.gd`)는 오프라인 권위에서 각 생산자가 확정된 실행마다 사건을
정확히 한 번 보고하는지 본다: UPGRADE_FACILITY·COLLECT_ITEM·KILL_ENEMY·DISCOVER_POINT(거절·반복·기여자 없음 0), CRAFT_ITEM(출력
item 별 수량, owner 가방 변경 게시는 사실 뒤 1회, 거절 0), USE_ITEM(성공 1, 장비·귀환 씨앗·없는 아이템 0), SURVIVE_DURATION(정착지 0,
10초 배치, 귀환·사망 시 정수 초 flush·소수 버림), COMPLETE_ADVENTURE(성공 귀환 1, 사망 0), PLAYER_DEATH(최초 해석 1, 반복·은퇴한
생명 0). `start_new_game()` 이 dispatcher 를 새로 만들므로 관찰자는 새 게임마다 다시 구독한다. 멀티플레이 개별 귀환의
COMPLETE_ADVENTURE·USE_ITEM(return_seed)는 `tools/test_multiplayer_authority.py` 의 `COMPLETE_ITEM` 단계가 호스트에서 확인한다.

## 배포 세션 활성화 (STEP 5-2)

`--shipped-activation-only`(`tests/integration/test_shipped_activation.gd`): 새 게임·load·같은 dispatcher 재구성·Host Saved Game 복원(권위
없음)마다 업적 소비자가 정확히 1개, AUTO 가 새 게임과 첫 개인 상태에서만 시작되고 load·재 attach 는 아무것도 시작하지 않음, 실제
dispatcher 의 live 달성, load 확정 뒤 한 번의 업적 재평가(STEP 6.2: 사건·지급·신호 없음). `test_quest_production_isolation` 은 STEP 3 의 "배포 = legacy" 단언 대신 배포
세션의 확장 규칙(NPC 시작 거절, 보고 전 수령 거절, 해금 flag, 회차 이력, v21 snapshot 이 보고 대기·회차 이력을 그대로 싣는 것)을 단언한다. GameSession dispatcher 에 자체
업적 시스템을 등록하는 테스트(`test_quest_achievement_dispatch`)는 배포 소비자를 먼저 해제해 한 사실에 쓰는 주체를 하나로 둔다.

## 배포 퀘스트·도전과제 (STEP 6.2)

`--production-progression-only`는 fixture가 아닌 배포 `.tres`를 검사한다. 기본 runner에 포함된다.

| 파일 | 범위 |
|---|---|
| `test_production_quest_content` | 저장이 의존하는 계약(ID·범위·목표·보상), 목표마다 실제 씬의 출처, 단계, 선행·후속, 소유권, 반복 3회차, 가방 부족, 최대 레벨 작업대 |
| `test_production_achievement_content` | 12개 업적의 계약과 각 달성 조건, 복합 진행률, 숨김, PENDING·CLAIMED |
| `test_content_upgrade_compatibility` | 실제 STEP 6.1 빌드가 쓴 저장 5종(`tests/fixtures/step6_1_saves`, 생성기 `write_step6_1_saves.gd`) |
| `test_production_progression_journey` | 실제 화면의 대화 순서·수락·보고·수령, 버렸다 줍기, 12개 업적 목록과 숨김 |

별도 프로세스 도구:

- `tools/test_production_playthrough.py`: 새 게임부터 키와 클릭만으로 전체 콘텐츠를 진행한다. headless는 `--fixed-fps 60`으로 같은
  60Hz 시뮬레이션을 빠르게 돌린다. `--rendered --shots <폴더>`는 실제 창(약 12분)과 화면 저장이다.
- `tools/test_quest_gui_enet.py --production --players 2|3|4`: 독립 프로세스가 각자 걷고 싸우며 배포 퀘스트를 진행한다.
- `tools/test_quest_v21_compat.py --content`: 이 빌드와 STEP 6.2 콘텐츠 이전의 마지막 v22 빌드(`73df441`)의 콘텐츠 불일치
  (STEP 6.1 은 v21 이라 이제 handshake 에서 거절된다). 이 도구는 구버전 checkout의 import가 실패하면
  종료 코드·로그·사유를 `import-<kind>.*`에 남기고 그 조합을 실행하지 않은 실패로 처리한다.

정확한 달성 개수를 세는 fixture 테스트는 `QuestAchievementFixtures.set_aside_achievements()`로 배포 업적을 잠시 빼고 실행한다.

## STEP 5.1 안정화 회귀

`--step5-stabilization-only`(`tests/integration/test_step5_stabilization.gd`, 전체 runner 포함): 리뷰에서 재현한 6건을 운영 경로로
다시 재현하고 경계 사례를 확인한다.

| ID | 검사 |
|---|---|
| S5.1-01 | 실제 `field_gear_recipe` 제작: 첫 출력 관찰자의 저장은 "Gameplay results are still being applied" 로 거절되고 파일을 쓰지 않음, 마지막 출력 관찰자와 가방 신호에서 같은 호출 스택 저장 → 재로드 시 아이템·통계 `[1,1,1]`, 출력별 사실 1개, 실패 제작 0건, 단일 출력, 반복 ID 합산, 관찰자 안의 재진입 제작(FIFO, 내부 저장 거절, 마지막에 `[2,2,2]`) |
| S5.1-02 | 실제 Save 파일: 지급 → 정의 없이 load·save → 정의 복원 → 재수락 거절·수량 불변·보존 기록 왕복 불변. 도메인: 다른 개인 소유자, 미지급 보존, 보존만 있는 반복(1회차), AUTO·후속 시작, 활성 회차 + 보존 사본, v5 증거 표, 모순된 v6 원본 |
| S5.1-03 | 실제 오프라인 귀환 채널: 사실 관찰자 저장 거절, 가방 신호에서 씨앗·통계 동시 관찰(원정 phase 라 저장 거절), `phase_changed`·`adventure_finished` 저장 → 씨앗 −1·USE_ITEM 1·COMPLETE_ADVENTURE 1, 중복 완료·채널 없는 결과·소모 실패·취소 0건, 장면 실패 시 모델 유지·씨앗과 통계 일치, 정상 탈출 |
| S5.1-04 | 도메인과 `GameSession` 신호에서 두 구독자가 `[2, 3]` 같은 증가 순서, 1회 지급, 마지막 revision = 현재, 여러 owner·여러 게시, `retire()` 후 대기 게시 없음, 교체된 시스템의 신호 비전달 |
| S5.1-05 | 보고 요건만 제거한 정의로 load: 경고, 보고 충족, 1회 수령, 원본 파일 bytes 불변, 사실 재보고 없음, save→reload·v21 snapshot 왕복, 여전히 필요한 보고·미완료 회차 유지 |
| S5.1-06 | `QuestBaselineBatch` 중복 키 거절·고유 개수, 0건·누락·다른 세션·늦은 배치·새 세대·후속 정상 배치. 실제 ENet 수신 경로는 `tools/test_multiplayer_authority.py`(중복 기준선은 1회 적용·미완료·mirror 유지, 다음 정상 기준선 완료) |

## Protocol v21 (STEP 5-3)

`--protocol-v21-only`(`tests/unit/test_protocol_v21_snapshots.gd` + `test_multiplayer_quest_scope`): 업적 snapshot 의 왕복·빈 기록,
다른 owner·음수/문자열 revision·추가 필드·record 누락·중복 통계·사실 없는 통계·알 수 없는 원인 거절, owner 별 revision 순서, 업적·퀘스트
mirror 의 제자리 갱신, ready 기준선 배치(`QuestBaselineBatch`: 0건 완료와 미수신 구분, 끝 없는 배치, 개수 불일치, 다른 세션, 같은 연결의 늦은 배치, 새 연결 세대), v6 레코드 퀘스트 snapshot 의 목표 키·불변식 거절과 이후 회차 수용. ENet 쪽은 `tools/test_multiplayer_local.py`
가 ready baseline 완료, 처치한 플레이어 자신의 통계, 남의 업적 부재를, `tools/test_multiplayer_restart.py` 가 Save v6·호스트 재시작 뒤
자기 통계 유지와 남의 업적 부재를, `tools/test_multiplayer_protocol.py` 가 v20 peer 거절을 확인한다.

## 원격 의도 (STEP 5-4)

`--quest-intents-only`(`tests/integration/test_quest_intents.gd`): 실제 GameSession·PlayerActor·주민 target 위에서 intent payload 거절표(추가·누락
필드, 타입, 알 수 없는 동작, 음수·잘못된 run, ID 형식, 빈 world, 음수 revision, sequence 범위), 잘못된 payload 도 sequence 를 소비, 알 수 없는
peer, 대화 없는 수락, 먼 주민, 주민이 아닌 대상, 다른 world·revision, HURT·DODGE·사망, 지연된 expected run, 중복 sequence, 미완료 보고, 보고
전 수령, 다음 회차 보고, 멀어진 대화, 수령 1회, 업적 보상(모르는 업적, 지급 1회, 재수령 거절), 대화 1회 = TALK_TO_NPC 1, 요청자 흐름
(`request_npc_conversation`, `next_quest_step`). 거절은 퀘스트·가방·사건을 바꾸지 않는다. 실제 ENet 은
`tools/test_multiplayer_authority.py` 의 `QUEST INTENTS PASS` 단계(먼 대화, 대화 없는 수락(3인), HURT, 승인된 대화와 요청자 mirror, 재전송·이전
revision·잘못된 동작).

## 최종 검증 보강 (STEP 5-5)

- `tools/test_multiplayer_local.py`(2·3·4인): 호스트가 한 프레임에 모든 플레이어의 TALK_TO_NPC 사실을 보고(`PROBE CONCURRENT PROGRESS N PLAYERS`).
  각 PERSONAL 퀘스트는 owner 만 완료, PARTY 퀘스트는 N, 각 업적 통계는 자기 사실 1. client 는 자기 run·통계·PARTY N 과 남의 PERSONAL
  퀘스트·업적 부재를 확인한 뒤에야 확인을 보낸다.
- `tools/test_session_recovery.py`(headless 와 `--rendered`): 3인 입력 격리 뒤 `quest conversation privacy` — B 가 Milo 와 대화하면 B 의
  업적 통계·상태줄이 갱신되고, D 와 호스트 창에는 B 의 결과 알림("Talking to milo"/"Quest started")이 상태줄·수신 로그 어디에도 없으며 D 의
  통계는 0, D 에는 남의 PERSONAL 퀘스트·업적 기록이 없다.
- lifecycle probe 가 아이템 창을 연 채 HUD 하단 패널 버튼(Save, `Craft: field_gear_recipe`)을 누를 때는 `_click_hud()` 를 쓴다.
  1280×720 뷰포트에서는 Inventory 창(Save 위)과 Equipment 창(Craft 위)이 이 패널까지 내려와 버튼을 덮으므로, 플레이어처럼
  덮은 창만 단축키(I/P)로 닫고 누른 뒤 다시 연다. 남은 창이 입력 차단을 유지하며, 닫은 창은 click note 의
  `covering_windows_closed` 에 남는다. CI runner 는 1024×768 화면이라 창이 1028×720 으로 줄고 `canvas_items`/`expand` 가
  뷰포트를 1280×896 으로 늘려 패널이 두 창 아래로 내려가므로, 이전에는 CI 에서만 이 버튼에 닿았다(로컬 1280×720 창에서는
  `FIXTURE_FAIL - the synthetic pointer never reached the control`).

## 퀘스트·도전과제 GUI (STEP 6)

- `--quest-achievement-ui-only`(`tests/integration/test_quest_achievement_ui.gd`, 기본 runner 포함): 비동기 명령 controller 계약,
  저널·대화 입력, 숨김 업적 가림, 동기 완료 중복 방지와 함께 Toast 이력 경계를 확인한다. 같은 소유자의 월드 변경 뒤
  SYNCHRONIZING 동안 일어난 수락·목표 완료·업적 달성은 READY baseline에서 각각 정확히 1회 Toast가 되고, 같은 baseline이 다시 와도
  재생되지 않으며, 새 세션은 Toast 없이 이력을 다시 읽는다. `--quest-ui-benchmark`는 행 생성 비용 측정용 flag다.
- `tools/test_quest_gui_enet.py --players 2|3|4`(`--rendered` 선택): AppRoot와 실제 ENet 위에서 원격 대화·수락·보고·수령, 개인 업적
  보상 격리, 공유 보상 1회 지급을 확인한다. 역할 1은 실제 Sewer 원정을 다녀온다. 호스트가 귀환 사실을 월드 변경 뒤에 게시하므로
  live 복제가 없고, Settlement baseline 뒤 귀환 업적 Toast가 정확히 1회인지 검사한다. 이어지는 재접속 baseline은 Toast와 Tracker를
  재생하지 않아야 한다.

## 퀘스트·도전과제 GUI 안정화 (STEP 6.1)

- `--quest-ui-stabilization-only`(`tests/integration/test_quest_ui_stabilization.gd`, 기본 runner 포함): 시작 정책별 수락 버튼과 권위 결과,
  단계 순서, archive 표시와 권위 일치, 재평가 달성, 공백 중 반복 회차, 인벤토리·저널·수량 입력·포커스, 실제 원정 왕복 중 Toast 유지,
  화면·월드·세션 반복. 렌더링 실행에서 `--quest-ui-evidence=<폴더>`를 주면 화면을 저장한다.
- `--quest-ui-layout-only`(`tests/integration/test_quest_ui_layout.gd`, **렌더링 창 전용**, 기본 runner 제외): 연결된 모든 화면에서 지원 해상도,
  전체화면 전환, Control 위치·스크롤·클릭·HUD 겹침. 결과 줄의 `OFFSCREEN`은 실제 크기로 배치를 검사했지만 모니터에 다 보이지 않은 경우,
  `NOT_RUN`은 Windows가 그 크기를 거부한 경우다. `--layout-evidence=<폴더>`로 화면을 저장한다.
- `tools/test_quest_gui_enet.py`: 모든 원격 참가자가 barrier에서 같은 수락·수령 명령을 보내고, 보낸 sequence의 구조화 결과로 성공 1건과
  나머지 거절을 센다(`QUEST GUI RACE` 줄). `--host-change --players 3`은 호스트를 두 번 바꾼다(새 세션, 저장 복원 세션). `--artifacts`로
  증거 폴더를, `--rendering-method`로 렌더러를 정한다.
- `tools/measure_multiplayer_traffic.py --godot <godot> [--players 4] [--phase-seconds 5] [--output <json>]`: 측정 도구(합격 판정
  아님). 호스트 포함 4인이 숲에서 idle·moving·combat 단계를 거치고, scope 단계에서 마지막 클라이언트가 정착지로 돌아간다. 단계마다
  호스트 ENet 송신 바이트·패킷(`HOST_TOTAL_SENT_DATA/PACKETS`), 클라이언트별 NetworkManager 신호 수신 횟수(RPC 호출 수), 이동 중
  생성된 transform 수, 적의 정지 비율, recipient 목록 생성 비용을 JSON 으로 남긴다. 게임 코드에 측정 hook 은 없다.
- `unit/test_stationary_snapshot_gate.gd`: 정지 transform 생략(첫 전송, heartbeat 0.5 s, 이동 시 전체 rate, 정지·회전·mode 변경
  즉시 전송, 새 수신자 즉시 전송, 유실된 정지의 heartbeat 복구, 0.1 px 양자화).
- `tools/test_quest_v21_compat.py`: 구조화 결과 이전(`8c458c9`)과 STEP 5.2(`06bfb8e`)의 v21 소스를 임시 worktree에 내려받아 현재
  코드(v22)와 다섯 조합을 실행한다. 현재-현재 조합은 퀘스트 여정 전체를, v21 이 섞인 네 조합은 양쪽 역할 모두에서 handshake 거절
  ("Incompatible multiplayer protocol version", 미부착, 퀘스트 mirror 없음)을 확인한다. 전체 git 이력이 필요하므로 CI에는 넣지
  않았다. 배포 EXE 조합은 별도 릴리스 검증이다.
- `quest_gui_enet_probe` 의 정착지 → 하수구 → 정착지 왕복은 protocol v22 의 연결당 baseline 을 확인한다: 왕복 전후 완료 batch 1개,
  동기화 상태 변화 없음, 정착지 로딩 중 호스트가 낸 귀환 업적이 live 로 도착해 토스트 1회.

## Save v6 (STEP 4)

실제 `user://` 파일과 `SaveManager` 를 거친다. 모두 기본 runner 에 포함된다.

| 옵션 | 범위 |
|---|---|
| `--save-v6-only` | `test_save_v6`(PERSONAL·PARTY·WORLD, 다단계·반복 회차, 보고 대기, 복수 owner·detached, 업적 통계·사실·시각·원인·보상 상태, 보존 기록의 write→read→write 와 byte 안정성, load 부작용 0, legacy 규칙 보호, 손상 v6 거절표, 실제 v1–v5 파일의 load→v6 save→reload 와 원본 bytes 의 backup), `test_save_v6_migration_production`(STEP 3 fixture 16사례를 실제 v5 파일로, 배포 목표 순서표, 보존/버림 구분, 재이관 불변), `test_save_v6_recovery`(회차 이력 save 의 Host Saved Game 과 detached 재연결, serving host 의 Load 거절, 원정 중 저장·로드 거절, 실패한 v6 저장의 원본 보존, v6 신원 후보·fingerprint·primary 우선) |
| `--save-windows-only` | 신원 복구, backup 복구, 신원 게이트, Host Saved Game, Save v6 테스트를 실제 AppRoot 로. 렌더링 창(`--rendering-method gl_compatibility` 또는 `forward_plus --rendering-driver d3d12`)에서 실행하는 Windows 확인용 |

손상된 v6 파일 거절을 추가할 때는 `test_save_v6._test_rejections()` 표에 한 줄을 더하고, 거절 뒤 live export·파일 bytes·backup 부재가 함께 검사된다.

## 환경과 공통 명령

Godot 4.8을 사용한다. `.godot-version`과 project.godot의 4.8 feature가 일치하는지 실행 스크립트가 확인한다. Python 3.10 이상이 있으면 전체 검증을 한 번에 실행할 수 있다.

```sh
python tools/check_project.py --godot godot
```

Windows PowerShell 예시(설치 위치에 맞춰 변경):

```powershell
$godotExe = 'C:\Tools\Godot\Godot_v4.8-stable_win64_console.exe'
python tools/check_project.py --godot $godotExe
```

개별 명령:

```sh
godot --headless --path . --editor --quit
godot --headless --path . res://core/validation/validate_content.tscn
godot --headless --path . res://tests/test_runner.tscn
godot --headless --path . res://tests/test_runner.tscn -- --restart-write
godot --headless --path . res://tests/test_runner.tscn -- --restart-read
godot --headless --path . --quit-after 60
```

실제 localhost ENet 연결은 기본 CI에서 socket 대기로 인한 hang을 피하기 위해 별도 timeout helper로 검증한다. 상세 범위와 명령은 `docs/multiplayer.md`를 참고한다.

프로세스 재시작 회귀는 각 역할에 독립된 native `user://` root를 할당하고 phase 1과 phase 2에서 같은 역할의 root만 재사용한다. Host와 client는 서로 다른 Godot OS process이며 phase 1의 ENet 객체나 singleton을 공유하지 않는다. 정상 종료 시 임시 파일을 지우고, 실패/timeout/process crash 시 JSON status와 각 process log를 보존한다.

```powershell
python tools/test_multiplayer_restart.py --godot $godotExe --players 2 --scenario valid
python tools/test_multiplayer_restart.py --godot $godotExe --players 2 --scenario invalid
python tools/test_multiplayer_restart.py --godot $godotExe --players 3 --scenario valid
python tools/test_multiplayer_worlds.py --godot $godotExe --players 2
python tools/test_multiplayer_worlds.py --godot $godotExe --players 3
python tools/test_multiplayer_world_runtime.py --godot $godotExe --players 2
python tools/test_multiplayer_world_runtime.py --godot $godotExe --players 3
python tools/test_multiplayer_forest.py --godot $godotExe --players 2
python tools/test_multiplayer_forest.py --godot $godotExe --players 3
```

`valid`는 Save v4의 returning safe position과 owner-private/item/quest 상태를 재시작 전후 비교한다. `invalid`는 finite이지만 Settlement bounds 밖인 위치가 deterministic fallback으로 치유되고, 같은 세션의 다음 reconnect와 후속 Save에서 그 위치가 유지되는지 검사한다. 3-player mode는 B/C의 protected inventory, PERSONAL quest, effects, survival, spawn assignment가 서로 교차 노출되지 않는지 함께 확인한다. 고정 sleep 대신 atomic JSON sentinel을 사용하며, 기본 port는 실행마다 사용 가능한 UDP port를 선택한다. 성공 아티팩트가 필요하면 `--keep-artifacts`를 추가한다.

`test_multiplayer_worlds.py`는 역할별 profile 파일을 분리한 실제 ENet process로 individual
world routing을 검사한다. 두 월드 검사에서 `roadside_crossing.gd`가 각 도로에 진입한 캐릭터를 다음 통로 앞에 놓고 플레이어의 일반 이동 요청으로 하수구에 들어간다. 디버그 순간이동은 사용하지 않는다. 2-player mode는 host A가 Settlement에 남는 동안 B만 Sewer로
이동하고 다시 혼자 돌아오는지 확인한다. 3-player mode는 C가 Settlement에 남는 split과
B/C가 함께 Sewer roster를 구성하는 경우를 모두 확인하며, 각 전환에서 old-world actor와
다른-world roster가 남지 않는지 검사한다.

`test_multiplayer_world_runtime.py`는 동일한 독립 process 경계에서 Host presentation이
Settlement인 동안 별도 Sewer server runtime을 실행하고, 2-player에서는 반대로 Host만
Sewer에 들어가도 Settlement client가 유지되는 경우까지 검사한다. 실제 movement command와
20 Hz snapshot, enemy AI/health/combat, 실제 enemy attack knockback의 서버 위치 변화와 원격
presentation 방향 동기화, loot claim/despawn, shared gather consumption, world clock,
same-world roster를 검증한다. Sewer player의 Settlement command와 Host의 cross-world
attack/pickup은 실패해야 한다. remote presentation actor가 HURT를 모르는 상태에서도 escape
요청은 서버 authoritative HURT로 거절되고, HURT 종료 후 같은 return은 성공해야 한다. B의
실제 combat presentation event도 함께 검증한다: enemy direct hit의 HURT event와 duration,
buffered `attack_1 → attack_2`의 sequence/combo step/key/timing, Dodge direction/duration이
원격 actor에 도착하지만 그 actor의 CombatAction/health/stamina/position을 직접 변경하지 않는다.
이 이벤트는 기존 reliable world/revision routing을 사용한다. B의
개별 복귀 동안 C runtime은 유지되고, 마지막 참가자 퇴장
뒤 runtime 정리와 fresh 재생성을 확인한다.

### Autoload signal 생명주기 (unit)

재생성 가능한 UI(`AppRoot`, `GameHUD`, `MultiplayerPanel`, `DebugPanel`)는 autoload signal 연결을 `SignalBindings`에 기록해 `_exit_tree`에서 정확히 그 연결만 끊고, tree에 다시 들어오면(`_enter_tree` + `is_node_ready()`) 복원한다. Godot는 target이 free될 때 연결(bound method와 lambda 모두)을 자동 정리하므로 free 이후 누수는 없지만, tree에서 빠졌으나 아직 free되지 않은 구간에는 autoload 이벤트가 그대로 전달된다(예: `AppRoot._return_to_menu`의 `get_tree() == null`). `tests/unit/test_signal_lifecycle.gd`는 AppRoot 생성→detach→재부착→free를 3회, 단독 HUD/MultiplayerPanel 생성·삭제를 3회 반복하며 모든 autoload signal의 연결 수가 기준값으로 돌아오는지, 같은 callback 중복 연결이 없는지, detach된 subtree가 어떤 autoload signal도 받지 않는지, Host/leave 반복이 연결을 늘리지 않는지 확인한다. ObjectDB/orphan 경고는 `check_project.py`의 출력 검사가 실패로 처리한다.

### 플레이어별 알림 격리

`tests/unit/test_gameplay_notifications.gd`는 offline/host local routing, host 자신의 gather 알림, 원격 private 알림이 host HUD에 나타나지 않는지, shared upgrade 중복 방지, 수신 RPC guard와 `valid_notification`, session 종료 시 정리, Load 결과 표시를 검사한다. 실제 ENet에서는 `test_multiplayer_world_runtime.py`가 host status를 sentinel로 고정한 채 gather(2인 B / 3인 C), B return, B death 알림이 소유자에게 정확히 1회 가고 host와 다른 client에는 가지 않는지(`NOTIFICATION ... ISOLATION OK`), client B의 workbench upgrade가 B에게 1회(command result), host와 C에게 shared로 1회 가는지(`NOTIFICATION SHARED UPGRADE OK`) 확인한다. `test_multiplayer_local.py`는 disconnect 전 personal notice가 자기 client에만 도착하는지, session 종료 후 메시지가 비는지, reconnect 후 새 peer mapping으로 자기 identity의 notice만 받는지 확인한다.

### Save primary/backup 복구 (unit)

`tests/unit/test_save_backup_recovery.gd`는 실제 `SaveManager.save_game()`으로 만든 고유 `user://` 파일만 사용한다(production Save·profile 미사용). Primary/backup 조합표(둘 다 유효, backup 손상, primary 없음/JSON 손상/구조 손상/full staging 실패 + 유효 backup, backup 없음, 둘 다 손상, 둘 다 없음, legacy v2 primary + 유효 backup, 다른 identity의 유효 primary + 다른 backup)를 검사하고 load가 파일을 쓰지 않는지 확인한다. `SaveManager.set_failure_hook_for_tests()`로 temporary open/write/validate, backup preserve/create, primary install, rollback 실패를 주입해 이전 primary/backup bytes와 load 결과가 보존되는지, 무효 primary가 `.bak`을 덮지 않는지, rollback까지 실패해도 backup으로 복구되는지 확인한다. `test_host_saved_game.gd`는 primary 없이 유효 backup만 있을 때 Saved Host가 backup을 호스팅하고 primary를 쓰지 않는지 확인한다.

### 전리품 지급 위치 (PICKUP E2E)

전리품 지급 위치는 **world kind가 결정한다**: Settlement는 main inventory, Adventure의 일반
field loot는 `unsecured_loot`, Adventure에서 기존 가방에서 드롭한 아이템의 재습득은 main
inventory(instance_id·수량 보존)다. E2E는 각 경로를 실제 world 설정에 맞춰 검증한다.

- `tools/test_multiplayer_local.py`(`multiplayer_probe.gd`)는 Sewer 씬을 **Settlement world로**
  묶는 legacy fixture다. 따라서 PICKUP은 main inventory 증가를 기대한다. 서버 승인 후 정확한
  수량, `unsecured_loot`·다른 player의 inventory/unsecured 불변, 서버·client 각각 LootActor
  retire 정확히 1회, collector client의 개인 inventory snapshot 갱신, PERSONAL collect quest
  credit 1회를 확인한다. 이어서 서버 직접 재claim, 같은 entity의 client 재요청, 위조 entity
  ID 요청이 모두 거절되고 상태가 그대로인지 `PICKUP_REPLAY`에서 다시 검사한다.
- `tools/test_multiplayer_world_runtime.py`는 실제 `adventure:sewer_region` runtime에서 enemy
  loot가 B의 `unsecured_loot`에만 정확히 추가되고 main inventory와 C의 inventory/unsecured는
  변하지 않는지, 범위 밖 C의 claim·중복·위조 요청이 거절되는지 확인한다
  (`ADVENTURE UNSECURED LOOT PICKUP OK`). Host의 cross-world pickup 거절도 같은 probe가 본다.
- `tools/test_multiplayer_authority.py`는 Adventure에서 드롭한 carried item을 다시 주웠을 때
  `unsecured_loot`가 아니라 owner-private main bag으로 돌아오는지 확인한다. 단위 수준의
  instance_id·수량 보존은 `tests/integration/test_inventory_drop.gd`가 검사한다.
- session recovery probe의 `join`은 세션·owner-private·월드·스폰 수신에 더해 그 플레이어의 item snapshot(`item_state_revision >= 0`)까지
  기다린다. 인벤토리·보호 가방·장비는 owner-private snapshot이 아니라 호스트가 그 peer의 world ready를 받은 뒤 보내는 item
  snapshot으로 오므로, 로컬 world ready 직후의 새 mirror는 비어 있다(revision -1). 이를 기다리지 않으면 RTT가 큰 rendered 실행에서
  `slot_check`/`slot_rpc`가 빈 가방을 비교한다(STEP 4 보고서 7.1).
- probe의 확인 응답(`_confirm`)은 reliable이고 이동 입력은 `unreliable_ordered`라서, 확인이 클라이언트의
  neutral 이동 packet을 앞지를 수 있다. 그 틈에 "정지해 있어야 하는" 서버 요청(귀환 채널 등)을 보내면
  호스트는 아직 남은 이동 축으로 정당하게 채널을 취소한다. 그래서 authority probe는 `CANCEL_ITEM_MOVE` 뒤
  호스트 actor의 `input.move_vector`가 0이고 수평 속도가 멈출 때까지 기다린 다음 `COMPLETE_ITEM`을 보내고,
  실패하면 `CHANNEL TRACE` 줄로 채널 시작·취소 시점의 위치·속도·입력을 남긴다. 이동 직후 정지 조건을
  요구하는 새 probe 단계도 같은 대기를 둔다.

`test_multiplayer_disconnect.py`와 `test_session_recovery.py`의 loopback 정책은
`tools/loopback_policy.py`가 정한다. 기본 Host/Join 주소는 IPv4 `127.0.0.1`(`--address`로 변경 가능,
loopback IP literal만 허용)이고, 두 번째 Host에 다른 주소 형식으로 접속하는 단계만 IPv6 `::1`을
쓴다. `--ipv6 auto`(기본)는 `::1`을 bind할 수 있을 때만 그 단계를 IPv6로 실행하고, 아니면 IPv4로
실행한 뒤 `IPv6 SKIPPED (사유)`를 출력한다. `--ipv6 require`는 IPv6를 쓸 수 없으면 실패하고,
`--ipv6 skip`은 IPv4로 고정한다. 결과는 PASS 줄과 lifecycle `summary.json`의 `loopback`에
IPv4/IPv6로 구분해 기록된다. CI(Linux/Windows)는 `--ipv6 require`로 실행하고, Windows release
EXE lifecycle도 `ipv6_mode="require"`를 쓰므로 기존 IPv6 검증은 약화되지 않는다. 정책 자체는
`tools/tests/test_loopback_policy.py`가 검사한다. lifecycle 입력 검사에서 dodge 이후 정지 판정은 attack과 같이
`ready_action`(CombatAction IDLE + 접지)을 기다린다. dodge 실행 tick에는 속도가 아직 적용되지
않아, 그 전에 정지를 판정하면 이어지는 dodge 이동을 위반으로 오판한다.

`test_session_recovery.py --inject NAME=VALUE`는 재현용이다(판정은 바꾸지 않는다): `buff-delay=<초>`는 막힌 UI의
둘째 표본 전에 기다리고, `stall-observer=<ms>`는 관찰 프로세스가 그동안 프레임을 돌지 않게 하며, `hold-result=<초>`는
B의 결과 파일을 열어 둔다. "막힌 UI 동안 시뮬레이션이 계속됐는가"의 판정(`blocked_tick_problem`)은
`tools/tests/test_lifecycle_tick_check.py`가 검사한다 — 버프의 정상 만료와 정지를 Host 시계로 구분한다. lifecycle 실패
메시지는 `slot_ui`의 단계 이름과 합성 클릭의 viewport 상태, `assert_motion`의 관찰자 프레임 수·최대 간격을 포함하고,
모든 결과에 그 프로세스의 `local_input`이 들어간다. 근거는 [runtime_stabilization.md](runtime_stabilization.md) §6.

**늦은 아이템 응답은 전체 polling을 멈춰서 만들지 않는다.** `item_ui(hold_response / delay_response)`는
`PlayerItemReplicationService`의 검증 전용 inbound hold를 연다: Host의 응답은 도착한 자리에서 도착 순서대로 대기하고
ENet polling·연결 유지·다른 메시지는 평소대로 간다. `SceneTree.multiplayer_poll = false`는 ENet 자체를 멈춰 약 5초 뒤
Host가 그 peer를 끊는다 — fixture에서 쓰지 않는다. hold는 debug build나 `--export-validation=` 실행에서만 열리고,
세션이 끝나면 닫히며 보류된 메시지는 버려진다(`tests/unit/test_item_inbound_hold.gd`).

**probe의 포인터는 실제 커서와 분리돼 있다.** probe 실행의 게임 창은 실제 마우스를 뒤의 창으로 통과시킨다
(`Window.mouse_passthrough`). 데스크톱의 실제 커서가 게임 창 위에 있으면 OS가 보내는 enter/exit/motion이 합성 press와
release 사이에 끼어 클릭을 취소한다. 합성 이벤트는 그대로 `Viewport.push_input`으로 들어가므로 GUI 경로는 같다.
실제 마우스가 필요한 검사는 `--real-mouse`로 끈다.

**실패는 근거로 분류한다.** 실패하면 제어기가 `LIFECYCLE FAILURE CLASS: <분류> - <근거>` 한 줄과 `failure.json`의
`verdict`를 남긴다. `FIXTURE_FAIL`은 trace가 보여줄 때만이다: 앱 포커스 상실 뒤 probe의 key-up 없이 풀린 키
(`input_verdict`), 창 이벤트에 끊긴 클릭, 이동 시간(0.6초)보다 긴 관찰자 프레임 공백, 게시되지 못한 결과 파일.
근거가 없으면 `FUNCTIONAL_FAIL`이다. 결과마다 `network`(보류·연결 이벤트), `input_trace`(키·포커스·축 값과 move
sequence), `window`, `click_note`가 들어가고, `failure.json`에는 실패 뒤에 다시 받은 `reports_after_failure`와 역할별
종료 코드, 결과 파일의 OS 상태(`publication`)가 들어간다.

추가된 재현 주입: `hold-item=<초>`(보류한 응답을 그만큼 더 붙잡는다), `max-fps=<n>`(느린 렌더링), `focus-out=1`
(D가 키를 누른 직후 앱 포커스 상실), `steal-focus=1`, `click-interrupt=1`(B의 탭 클릭이 press와 release 사이에 끊김),
`real-cursor=1`(실제 커서를 A의 창 위에서 움직임), `real-mouse=1`(창이 실제 마우스를 받는 이전 상태).

`tools/test_os_input.py --godot <godot> [--exe <EXE>]`는 실제 Windows 키보드·마우스 입력(`SendInput`)을 rendered 게임에
보낸다: 실제 키가 actor를 움직이는지, 키가 눌린 채 foreground를 잃으면 엔진이 키를 놓는지, foreground가 돌아와도
저절로 움직이지 않는지, 실제 클릭이 탭을 바꾸는지. 게임 창이 foreground가 아니면 아무것도 보내지 않고 exit 3
(`NOT_EVALUATED`)이다 — 사람이 쓰고 있는 데스크톱에서는 그렇게 끝날 수 있고, 그것은 통과가 아니다.
근거는 [runtime_stabilization.md](runtime_stabilization.md) §7.

lifecycle probe(`core/validation/session_recovery_probe.gd`)의 watchdog은 둘이다. 실행 중인 명령은
60초(`COMMAND_TIMEOUT_MSEC`) 안에 끝나야 하고, 다음 명령을 기다리기만 하는 역할은 300초
(`IDLE_TIMEOUT_MSEC`)까지 허용한다. controller가 다른 역할을 구동하는 동안 한 역할이 쉬는 시간은 느린
rendered runner에서 1분을 넘는다 — 하나의 60초 watchdog이 이 대기까지 재던 것이 `windows-demo`의
간헐적 `command timeout`(D `field_gear_ready`) 원인이었다. 명령 자체의 제한은 그대로다.

release build(`tools/build_windows_demo.py`)는 검증 전후로 `git status`가 깨끗해야 한다. Godot import가
만드는 `.gd.uid`가 커밋돼 있지 않으면 import 뒤에 untracked 파일이 생겨 "Release source is dirty"로
실패하므로, 새 GDScript의 `.uid`는 반드시 같이 커밋한다(`tools/map_bridge/` 포함).

러너는 실패 시 1을 반환한다. tools/check_project.py는 각 실행을 120초로 제한하고 종료 코드 외에도 SCRIPT ERROR, ERROR/WARNING, orphan/leak 경고와 성공 마커를 검사한다. GitHub Actions는 공식 Godot 4.8 Linux 바이너리로 같은 project check, 2-player valid/invalid 및 3-player valid process-restart E2E, 2/3-player individual-world E2E, 2/3-player world-runtime E2E를 실행한다. CI 원격 실행 결과는 실제 push 이후 별도로 확인해야 한다.

환경음이 있는 월드(하수도·숲길)에서 프로세스를 끝내는 probe는 `get_tree().quit()` 전에
`SceneRouter.clear_presented_world()`를 부르고 기존 종료 대기(0.15~0.35초)를 둔다. Godot 4.8은 정지된
playback을 오디오 스레드의 다음 mix에서만 `AudioServer` 목록에서 지우는데, `quit()`은 트리를 해제한 뒤 그 mix를
기다리지 않고 드라이버를 닫는다. 그래서 재생 중에 끝난 프로세스는 노드를 전부 해제했어도
`ObjectDB instances were leaked` / `resources still in use`(`--verbose`에서 `AudioStreamPlaybackOggVorbis`,
`sewer_flow.ogg` 등)를 출력하고, E2E 도구는 이를 실패로 본다. 빈 `AudioStreamPlayer` 하나로도 재현되는 엔진 종료
순서 문제라 프로젝트 쪽 소유권으로는 없앨 수 없고, 메시지를 필터링하지 않고 종료 전에 재생을 끝내는 것으로 피한다.
`multiplayer_skill_probe`, `multiplayer_forest_probe`, `multiplayer_world_probe`,
`multiplayer_world_runtime_probe`(상속하는 `multiplayer_authority_probe` 포함), `multiplayer_traffic_probe`가 이
순서를 따른다. 종료 전에 월드를 이미 해제하는 probe(`multiplayer_probe`, `multiplayer_disconnect_probe`,
`quest_gui_enet_probe`, `quest_gui_host_change_probe`, `production_playthrough_probe`,
`production_quest_enet_probe`)는 해제 뒤 0.15초 대기만 둔다. `--fixed-fps`로 도는 production probe는 시뮬레이션
시간이 실제 시간보다 빨라 SceneTree timer가 mix 주기를 보장하지 못하므로 `_settle_audio()`가 실제 시계로 기다린다.
새 probe가 환경음 월드에서 끝나면 같은 순서를 쓴다.

## 시스템 설정 검증

`tests/integration/test_status_menu.gd`는 다섯 탭의 전환과 화면 배치, HUD 표시, 음소거와 환경음 버스,
화면 모드 세 가지의 전환과 이전 설정 호환, 모드별 크기 복원과 해상도 목록(16:9·울트라와이드), FPS 제한, 키 충돌 및 취소·재지정·복원, 언어와 개인 설정의 동시 저장 및 재적용을 검사한다.
`-- --status-menu-only`로 실행할 수 있다. 멀티플레이 숲 검사는 참가자의 디버그 메뉴 및 이동 차단과 호스트 단독 이동 시 각자의 원정 상태 보존을 확인한다. 지도 검사는 M과 탭으로 열기, 새 출구 자동 연결, 디버그 비활성 우클릭 차단 및 F10 활성화 후 필드 간 이동과 정착지 귀환을 확인한다. 테스트 러너는 개인 설정을 기본값으로 초기화하고
이 테스트는 별도 임시 설정 파일을 사용한다. 재시작 검사에서는 다른 프로세스가 저장한 HUD·음향·화면 설정과 퀵슬롯 키를 복원한다.
UI 크기는 80%와 120%에서 메뉴와 HUD의 화면 경계, 가방·스킬 창과 퀵슬롯 사이 간격,
스킬 드래그, 창 크기와 카메라 줌 유지, 기본 배율 복귀를 확인한다.

## 다국어 검증

`check_project.py`는 테스트 러너 전에 `res://core/validation/validate_localization.tscn`을 실행한다
(`LOCALIZATION VALIDATION PASS`). 인코딩·중복 키·빈 번역·복수형·자리표시자·등록·import 정합성·콘텐츠 키·
코드가 쓰는 키를 검사하고 미사용 키는 보고만 한다. 테스트 러너는 OS 언어나 저장된 선택과 무관하게 시작 시
영어로 고정한다(저장하지 않음). `tests/unit/test_localization_manager.gd`(정규화·OS 감지·fallback·저장/재시작
복원·콘텐츠 번역·검사기 음성 사례)와 `tests/integration/test_localization_ui.gd`(설정 창에서 언어 변경 시 열린
화면 즉시 갱신, 게임 상태 불변)가 `run_all()`에 있고 `-- --localization-only`로 따로 실행할 수 있다.
UI 테스트와 E2E probe는 고정 문구를 영어 문장이 아니라 번역 키(`button.text == "DIALOGUE_ACCEPT"`)나
`LocalizationManager.text()` 결과와 비교한다 — E2E는 실제 부팅 경로라 OS 언어로 시작할 수 있기 때문이다.

## 테스트 구성

기존 test_runner.gd를 유지하고 StabilityTests를 추가했다. v2 fixture를 변경하지 않고 기존 저장 필드와 결과를 비교한다. 새 테스트는 사망/부활/중복 손실, 원정 persistence 차단, 난이도 스냅샷, 효과/장비/주기 tick, 사망 드롭 부분·전체 회수와 재사망, 저장 복원, 전리품 보존, 보상 거래, 선행 조건/제작, 손상 snapshot, Validator 타입/진입점, 실제 근접·투사체, HUD 난이도 동기화를 검증한다.

등반 통합 테스트는 실제 플레이어·하수구 씬과 Input Action을 사용한다. 영역 밖 입력, 진입·정렬·정지·하강·점프·피격·귀환 차단, 사다리 상단 플랫폼 착지와 E 탈출, 밧줄 속도와 하단 이탈을 확인한다. 테스트용 변경 Resource는 복제하거나 임시 등록하고 종료 시 제거한다.

단일-process 저장 writer/reader 검증은 첫 프로세스에서 테스트 전용 `user://return_to_cage_restart_test.json`을 기록하고 다음 프로세스에서 읽는다. 위 multiplayer restart probe는 이 테스트와 별도로 production local profile, production Save v4, Host Saved Game, Join 경로를 실제 child process에서 사용한다.

## 렌더링 자동 점검

GPU/디스플레이가 있는 환경에서 실행한다. headless 물리 테스트와 별개다.

```sh
godot --path . --rendering-method gl_compatibility res://tests/visual_smoke.tscn
```

Visual smoke는 Settlement의 비동기 EnvironmentPresenter 로드 완료를 기다린 뒤 이미지를
캡처하므로 단색 loading fallback이 아니라 실제 sky/cloud 레이어를 검증한다.

메인 씬의 New Game, 정착지, 실제 등반 후 상단 화면, HUD 경계를 확인하며 스크린샷은 user://validation에 저장한다. 자동 입력 테스트이며 사람의 수동 플레이를 대체했다고 표시하지 않는다.

## 수동 플레이 절차

1. F5 → New Game. A/D와 Space 이동, Milo E로 퀘스트 시작.
2. 하수구 문 E로 진입. HUD Save/Load/난이도가 잠기고 이유가 나오는지 확인.
3. 자원 채집, J 전투, 음식 효과 적용 후 입구 탈출. 버프와 시간이 이어지는지 확인.
4. 다시 진입해 오른쪽 사다리에서 W로 올라가기, 멈추기, S 하강, Space 이탈. 바닥 E 탈출 불가, 상단 착지 후 E 탈출 가능 확인.
5. Survival 사망 후 정착지에서 양수 HP와 손실 메시지 확인. 재진입해 같은 위치 드롭을 회수.
6. 창고를 채운 뒤 탈출하고 pending 표시 및 공간 확보 후 수령 확인. 퀘스트 보상도 공간 부족 뒤 재시도.
7. 정착지에서 Save → 프로그램 종료 → Load. 난이도/Override, 효과, 드롭, 보관함 복원 확인.
8. F10 개발 패널은 Debug 빌드 전용 우회 기능이며 일반 플레이 경로와 구분한다.

## 안정화 경계 테스트

기존 runner가 dispatch하는 파일 중 안정화·전투 관련 항목은 다음과 같다. 외부 프레임워크를 추가하지 않는다.

- unit/test_inventory_stability.gd: 인스턴스 수량·중복, 내구도, signal 횟수, 정확한 instance 입력과 거래 rollback.
- unit/test_player_state_restore.gd: reset/restore 3회, 보관한 이전 객체의 콜백 차단, 체력·생존·좌표 보정, getter 및 시작 콘텐츠 검증.
- unit/test_settlement_state_restore.gd: unknown pending, storage overflow 합병, 세션 전체 중복, 보상·pending 재진입/원자성.
- unit/test_save_migration.gd: 실제 v1/v2/v3 파일 로드, 잘못된 버전과 필드, 사용자 경고, fatal rollback.
- integration/test_session_stability.gd: null 사망 설정, 전이 거부, duplicate death, 늦은 Actor 시그널, 씬 실패 후 respawn 재시도.
- unit/test_world_runtime.gd: 씬당 `NetworkEntityRegistry`(두 인스턴스의 같은 일반 ID 독립, 한 인스턴스의 중복 거절과
  적·전리품·사망 드롭 공용 ID, 발급 ID 가 원격 등록 ID 를 덮지 않음, 회수·다른 월드·재생성 런타임에서 전리품 ID 미재사용,
  해제된 노드 조회 null), world runtime lifecycle/물리 격리와 함께 authoritative HURT 중
  enter-region/return-to-Settlement가 world/revision, Adventure participation, pending transition,
  spawn assignment를 보존하며 거절되고 HURT 종료 직후 정상 성공하는지 검증한다.
- unit/test_combat_runtime_state.gd: `CombatRuntimeState` reset/spend/regenerate/max 클램프, 실제 Settlement actor의 `CombatComponent`가 `PlayerRuntimeState.combat`을 참조하는지, 공격 성공 시 stamina_cost 차감·부족 시 거절과 값 유지·cooldown 미시작, `_process` 재생과 survival multiplier, stat modifier에 따른 max 변화, unbound component의 null 안전성, 월드 전환 시 유지와 respawn 시 max로 refill.
- unit/test_attack_timeline.gd: `AttackDefinition` timing/spatial 검증(양수 finite range/size,
  finite offset/knockback, zero·음수 knockback 허용, owner id 접두사, ContentDefinition 아님),
  `WeaponDefinition`의 null·중첩 검증, `attack_range` 제거와 shipped `twig_sword`의 0.55초 cadence,
  STARTUP 동안 히트박스 비활성·commit 없음, ACTIVE 진입 시 1회 commit과
  `active_seconds` 만큼의 히트박스 window·스태미나 1회 차감, RECOVERY 중 재공격 거절,
  전체 사이클 후 IDLE과 재공격 허용, 전체 timeline보다 큰 delta에서도 4회 전이·1회 commit,
  phase 경계를 걸친 delta의 잉여 이월. 히트박스 lifecycle(IDLE/STARTUP/RECOVERY에서 비활성,
  ACTIVE에서만 활성, 자체 타이머 없음)과 STARTUP/ACTIVE/RECOVERY 각각에서의 `abort_attack()`
  정리(ACTIVE 이후 abort는 스태미나를 환불하지 않음, 반복 호출 안전). 실제 적을 사거리에 두고
  전체 timeline을 삼키는 큰 delta에서도 melee 판정이 정확히 1회 발생하는지, ACTIVE 도중 사망 시
  즉시 히트박스가 꺼지고 추가 피해가 없는지. projectile은 strategy 직접 호출이 아니라 실제
  `CombatComponent` timeline을 통해 ACTIVE 진입에서 정확히 1개만 spawn되고
  `AttackDefinition.range` 및 동일한 context knockback snapshot을 쓰는지 검증한다.
- unit/test_combat_hit_geometry.gd: twig/custom rectangle size와 right/left offset x mirror(y 유지),
  runtime non-finite geometry 거절, Player/Enemy additive impulse와 zero/non-finite 안전성. 실제
  right/left melee가 Enemy HURT를 유지하면서 authored velocity와 위치 이동을 만드는지,
  Player damage가 velocity/위치에 반영되는지, zero knockback no-op, CLIMB 이탈 후 impulse,
  `causes_hurt=false` impulse가 공격 timeline과 독립인지, presentation actor no-op.
- unit/test_combat_action_controller.gd: combat action 상태 머신의 초기 IDLE, 정상 전이
  (`IDLE → STARTUP → ACTIVE → RECOVERY → IDLE`)와 취소, 불법 전이 거절 및 거절 후 상태 유지,
  IDLE/각 attack phase→HURT와 HURT→IDLE, HURT에서 attack phase/HURT 직접 전이 거절,
  `is_hurt=true`/`is_attacking=false`, 실제 변경 시에만 발생하는 signal과 reset 정책. 실제 PlayerActor 통합으로 wiring,
  `IDLE → STARTUP → ACTIVE → RECOVERY → IDLE` 전체 phase 진행, 각 공격 phase에서 재공격 거절,
  별도 cooldown 없이 IDLE에서만 재공격 허용, 모든 실패 경로에서 IDLE 유지,
  월드 전환·사망·부활 후 IDLE을 검증한다.
- unit/test_attack_combo.gd: `CombatActionWindowDefinition`(half-open `[start, end)`,
  disabled 기본값, 비유한/역전/길이 0 거절, startup·active 안의 window 거절, action 길이를
  넘는 window 거절), `AttackComboDefinition`(빈 combo·null step 거절, step 오류 전파와 step
  번호가 붙은 메시지, 1-step/3-step), `WeaponDefinition` 마이그레이션(`attack_definition`
  부재, `attack_combo` 가 단일 source), 배포된 twig_sword 3-step 의 타이밍·geometry·knockback·
  window 값 고정, `CombatInputBufferDefinition` 검증과 배포 리소스, combo 진행(1→2→3 직접
  전이·transient IDLE 부재·step 별 elapsed·step 별 `DamageContext`·step 당 1회 stamina commit·
  마지막 step 은 chain 불가·종료 시 index 0), buffer 타이밍(startup/active/창 이전에는 대기,
  창이 열리는 순간 실행, 만료된 intent 는 실행하지 않음, 창이 닫힌 뒤의 입력은 이전 combo 를
  잇지 않고 새 combo 를 염, 마지막 step 뒤에도 새 combo, 입력 시점 facing snapshot),
  dodge cancel(startup/active 직접 취소 불가, recovery 창에서 `ATTACK_RECOVERY → DODGE` 직접
  전이, pending/phase/hitbox/combo 정리, attack stamina 환불 없음, 창 밖 거절), buffer 수명
  (latest input wins 양방향, IDLE 거절은 buffer 하지 않음, HURT 진입이 기존 intent 제거,
  HURT 중 새 입력은 살아남아 종료 후 실행, DODGE 는 direct cancel 없이 종료 후 실행,
  실행 가능 시점의 실패는 1회 시도 후 폐기, death 가 buffer 를 비움), presentation timing
  (수신 시 0회, 실행 시 정확히 1회, 교체된 intent 는 영영 0회, buffer 된 sequence 재전송 거절),
  그리고 실제 적을 상대로 한 3타 전부 명중·step 당 1회 타격을 검증한다.
- presentation/tools/validate_player_sprite_pipeline.tscn: `check_project.py`가 content
  validation 직후 실행하는 저장소 상태 검사(`SPRITE PIPELINE VALIDATION PASS`). manifest·생성
  `SpriteFrames`·shipped profile 셋이 서로 맞는지 본다. **art 없음 + placeholder는 PASS**,
  **partial manifest 작업 중도 PASS**, 그러나 preview 산출물이 production 경로에 올라왔거나
  manifest 없이 frames만 있거나 완성 manifest인데 굽지 않았거나 활성화가 반쯤 된 상태는 FAIL이다.
  production state에서는 manifest를 메모리에서 다시 구워 `production_signature`(clip·speed·loop·
  region·**source texture resource_path**·atlas 크기·**frame별 duration**)로 committed resource와
  비교하므로 stale generated resource가 조용히 통과하지 않는다.
- unit/test_player_sprite_pipeline.gd: sprite asset pipeline 회귀. `PlayerSpriteAnimationEntry`
  검증(grid가 texture를 나누지 못하면 거절, frame_count가 grid 초과 시 거절, texture/semantic 누락,
  비유한·0·음수 fps 거절, frame_count < cell 수는 정상), 1024×512/4×2/256×256 규격은 통과하고
  다른 canvas는 error가 아니라 warning이라는 것, `PlayerSpriteManifest`의 중복 semantic·null
  entry 검증과 **구조적 유효성 vs 출시 준비 상태 분리**(일부 clip만 있는
  manifest는 빌드되지만 production ready가 아니고 누락 clip을 이름으로 보고), builder의 row-major
  slicing을 cell마다 다른 색으로 칠한 synthetic sheet로 frame별 region과 실제 픽셀까지 확인,
  fps/loop/clip 이름/frame 수 전파, 같은 manifest 두 번 빌드 시 완전 동일(그리고 manifest가 바뀌면
  달라짐), 생성 resource의 저장·재로드 round trip, frame region이 양수이고 atlas 안에 있으며 한
  canvas를 공유하는지, shipped production manifest/profile 상태 검증(정확한 12 semantic mapping,
  grid/frame count/fps/loop, generated frames 연결, `allow_placeholder=false`, attack partition이 실제
  frame 수 안), 그리고
  presentation transform(art 유무에 따른 sprite↔placeholder 전환, visual scale은 presenter에
  offset은 sprite에만 적용되고 actor root·collision·hitbox·hurtbox는 불변, facing이 authored
  scale의 부호만 뒤집고 reconfigure해도 현재 facing을 유지)을 검증한다. 10A 안정화로 다음이
  추가됐다: manifest가 `faces_right_by_default`/`visual_scale`/`visual_position`을 더 이상 갖지
  않고 `CharacterAnimationProfile`이 단독 소유라는 source-of-truth 고정, build policy 행렬
  (manifest 없음 → skip, 기본 manifest + production 경로 → 허용, 불완전 manifest + production →
  거절, 불완전 + preview + 비production 출력 → 허용, preview flag + production 경로 → 완성
  여부와 무관하게 거절, 구조적으로 깨진 manifest → 항상 거절), `production_signature`가
  `describe()`와 달리 같은 크기의 다른 source sheet 교체를 잡아낸다는 것, 그리고 pipeline
  state A~G 전부를 synthetic resource로 재현한 검증(profile이 다른 SpriteFrames를 가리키는 경우와
  manifest가 앞서 나가 committed resource가 stale해진 경우 포함, 실제 저장소 상태도 PASS 확인).
  10B 최종 hardening 으로 두 가지가 더 붙었다: canonical path 비교
  (`./`·`foo/../`·중복 `/` 로 쓴 production 경로를 전부 같은 파일로 인식하고, custom manifest 가
  그 철자로 shipped 경로에 쓰려는 시도를 거절하며, `res://`/`user://` 밖의 경로와 빈 경로는
  아예 거절 — 이 판단은 manifest 존재 여부보다 **먼저** 하므로 art 가 없는 상태에서도 오타
  argument 가 skip 으로 새지 않고, 반대로 equivalent 철자의 유효한 기본 경로는 계속 SKIP 이다),
  그리고 error aggregation(duplicate semantic·null texture·invalid fps 를 한 번에
  보고, 누락 clip 전부 나열, profile 의 여러 binding 오류도 함께 보고). 앞선 사전 안정화에서는
  두 가지가 붙었다: `production_signature`가 frame별 duration까지 담아
  editor에서 한 frame만 손으로 retime한 generated resource를 stale로 잡아내고(`describe()`는
  같은 편집을 보지 못한다), build policy가 manifest 출처까지 본다는 것 — 기본이 아닌 manifest는
  완성돼 있어도 production 경로에 쓰지 못하고(preview flag 유무와 무관), 자기 출력 경로에는
  완성/불완전 모두 정상적으로 쓴다.
- unit/test_player_animation_presentation.gd: presentation-disabled actor의 visual 미생성,
  presentation-enabled actor의 단일 lazy production visual/placeholder fallback, shipped profile 및 synthetic
  SpriteFrames profile 검증, idle/run/jump/fall/climb/climb_idle resolver, 권위 actor의
  Death/HURT/Dodge/Attack 우선순위와 remote latest-valid-event ordering, root transform과
  분리된 facing flip, committed attack/dodge facing, combo clip 직접 전환, authoritative
  `attack_elapsed()` seek와 8-frame phase partition, HURT refresh frame-0 restart, malformed/stale
  payload 무시, HURT→Attack/Dodge 및 Dodge↔Attack 전환, death absolute override,
  left-canonical climb facing과 remote gameplay isolation, Protocol 15/Save v4를 검증한다.
- 8차 안정화 회귀는 위 두 파일에 들어 있다. `test_attack_combo.gd` 는 `CombatComponent` 가
  `_process` 를 선언하지 않고 `physics_tick` 만 가진다는 것(단일 clock 고정), 실제 권위 tick
  순서(`hurt → dodge → combat → input_buffer`)를 모사한 helper 로 chain window 가 열리는
  프레임에 같은 프레임 chain 이 성립하는지, 같은 조건에서 buffer 를 combat 보다 먼저 tick 하면
  한 프레임 늦는지(순서가 계약인 이유), dodge cancel window 도 같은 프레임에 열리고 쓰이는지,
  만료 경계 두 경우(잔여 0.020 은 살아 chain, 0.010 은 만료되어 window 가 열려도 chain 없음),
  그리고 손으로 tick 하지 않고 실제 physics frame 만으로 buffered intent 가 chain 되는지를
  검증한다. `test_player_hurt.gd` 는 재피격 refresh 시 timer 갱신·`HURT → HURT` signal 부재·
  기존 buffer 폐기·폐기 후 새 입력의 재buffer 와 HURT 종료 후 실행, 그리고
  `causes_hurt = false` 피해와 회피된 공격이 buffer 를 건드리지 않음을 검증한다.
- unit/test_player_dodge.gd: `DodgeDefinition` 검증(양수 유한 duration/speed/cost, half-open
  i-frame 창의 시작<끝과 duration 내부 포함, 비-ContentDefinition, 배포 리소스 유효성),
  `DODGE` 전이표(IDLE→DODGE만 허용, attack/HURT에서 DODGE 진입 거절, DODGE→IDLE/HURT),
  소유자별 control lock(누적·소유자별 해제·빈 source 거절), `PlayerDodgeCommand`의
  sequence/±1 direction 분리 검증과 `dodge` 입력 액션 존재, dodge 타임라인(시작 시 스태미나
  1회 commit·환불 없음·중간 입력으로 방향 변경 불가·oversized delta·스태미나 부족 거절),
  i-frame(창 안 evadable 피해 무효화·periodic/starvation/`can_be_evaded=false`는 관통·창 종료
  후 정상 피격·god mode 미사용), HURT interrupt(직접 DODGE→HURT·넉백 velocity 보존·환불 없음·
  dodge lock만 해제·dodge로 hit-stun 탈출 불가·dodge로 attack 캔슬 불가), locomotion 경계
  (지상 시작 전용·위치 직접 조작 없음·낭떠러지 AIR 낙하 유지·벽 통과 불가·입력/점프 잠금),
  권위 guard(interaction/quick item/consumable/world transition 거절과 종료 후 재허용),
  network intent(sequence 소비 순서·중복/역행 거절·malformed direction 거절·presentation 경로가
  시뮬레이션하지 않음), death/world transition 정리를 검증한다. 7차 안정화로 다음이 추가됐다:
  dodge 입력 edge 가 그 시점 `Input.get_axis` 를 스냅샷해 `dodge_requested(±1/0)` 를 emit하고
  stale cached axis 를 무시하는지, 정상 종료가 `velocity.x` 만 0 으로 되돌리고 낭떠러지에서
  끝난 dodge 의 수직 속도는 보존하는지, HURT interrupt 는 넉백 velocity 를 그대로 두는지,
  현재 입력 방향이 facing 보다 우선하고 입력이 없을 때만 facing 으로 fallback 하는지, 비정규
  direction(0.5 / 0.999999 / NaN / INF)을 반올림하지 않고 거절하는지, `mode == GROUND` 라도
  실제 `is_on_floor()` 가 false 면 dodge 를 거절하고 스태미나·lock 을 건드리지 않는지, 그리고
  Return Channel 정책 A(유효한 dodge 는 채널을 정확히 한 번 취소하고 `movement.enabled` 를
  복구, 거절된 dodge 는 stamina/AIR/HURT/malformed 어느 경우에도 채널과 `movement.enabled` 를
  그대로 둔다)를 검증한다. dodge fixture 는 `movement.mode` 를 강제로 쓰지 않고 실제 physics
  frame 을 돌려 접지시킨다.
- unit/test_player_hurt.gd: 0.25초 HURT lifecycle/control lock과 re-hit timer refresh(signal 없음),
  STARTUP/ACTIVE/RECOVERY 직접 interruption, phase별 stamina 소비·비환불, melee hitbox cleanup,
  projectile commit 전 spawn 차단과 commit 후 projectile 생존, HURT 중 attack/network command·수평
  입력·jump·climb·interaction·quick item 거절, gravity/knockback displacement 유지, zero-knockback
  HURT와 non-reaction impulse의 독립성, periodic/starvation no-HURT, lethal/death/respawn reset,
  IDLE lethal hit의 transient HURT 부재, HURT 종료 후 interaction/item 재허용, world transition의
  scene-local reset과 locomotion enum 비오염, 실제 server item command의 HURT 거절을 검증한다.
- world-runtime process E2E 는 8차 경계도 확인한다: 호스트가 remote B 를 hit-stun 으로 묶은
  상태에서 B 의 attack intent 를 받아 buffer 하고(실행되지 않고 sequence 는 유지), 그 동안
  클라이언트에 presentation 이 가지 않으며, hit-stun 해제 후 intent 가 실행되고 그때 정확히
  한 번 presentation 이 도착하는지 본다. 정확한 chain/cancel 타이밍은 왕복 지연에 민감하므로
  unit/integration 이 맡고 E2E 에 넣지 않는다.
- world-runtime process E2E(`tools/test_multiplayer_world_runtime.py`)는 remote client의 dodge
  intent가 호스트에서만 실행되는지도 확인한다: 클라이언트 intent → 권위 dodge 시작과 i-frame/
  스태미나/control lock, 창 안 evadable 피해 무효화, presentation actor가 DODGE도 i-frame도
  갖지 않음, dodge 중 return/escape 거절(world/revision·spawn assignment·adventure 참여 보존),
  dodge 종료 후 lock/i-frame 해제, ±1이 아닌 direction의 거절을 검증한다.
- integration/test_multiplayer_combat_loot.gd: 기존 전투/사망/loot claim 외에 권위 HURT actor의
  gather와 loot pickup이 mutation 없이 거절되는지 검증한다.
- unit/test_combat_runtime_replication.gd: `CombatRuntimeState.apply_values` 검증,
  `PlayerRuntimeSnapshot`/`PlayerCombatRuntimeSnapshot`의 payload 왕복과 누락·타입·음수·
  초과·NaN/INF 거절, sequence 최신/중복/역행 처리, 값이 변하지 않을 때의 패킷 억제,
  스냅샷 적용 후 `CombatRuntimeState` 객체 identity 유지, 플레이어 간 격리(B 갱신이 C를
  건드리지 않음), HUD가 scene component가 아니라 runtime mirror를 읽는지.
- 정착지에서 `test_environment_presentation.gd`는 공원 재질, Music 버스의 반복 재생, 화면 재배치 후 단일 재생, 맵 전환 시 제거와 서버 분리를 확인한다. `test_status_menu.gd`는 음악 음량의 독립 조절과 로컬 설정 복원을 검사한다.
- 하수도 조명은 30초 동안 관찰해 5~13초 간격으로 잠깐 어두워졌다가 부드럽게 밝아지는지 확인한다. 빛줄기와 먼지는 조명에 맞춰 밝기가 변하고, 빛이 닿지 않는 벽과 발판의 밝기는 유지돼야 한다.
- 하수도 배경 검사에서 `test_environment_presentation.gd`는 셰이더 연결, 물 흐름 반복 재생, 세 물방울의 착수 순서, 안개와 바닥의 정렬 및 그리기 순서, 정착지 전환 후 기본 재질 복귀와 음원·안개 제거, 서버의 환경음 제외를 확인한다. 화면에서는 원형 배수구와 양쪽 물길의 반사광, 착수 시 파문과 소리의 일치, 화면 크기 변경 후 벽과 수면 경계의 정렬을 살핀다. 위쪽 발판에 오르면 먼지는 조명 안에 남고 안개는 아래층 바닥을 따라가야 한다.
- unit/test_environment_presentation.gd: EnvironmentDefinition/BackgroundLayerDefinition 저장·필터, presenter의 cover fit·parallax·autoscroll·repeat·z 클램프, 4:3·16:10·21:9 viewport coverage, 빈/누락/잘못된 타입 경로의 안전한 fallback, 로딩 중 즉시 fallback 색, 비동기 Preset 로드와 scene 제거 후 non-blocking token 회수, Settlement/Adventure visible presentation에는 EnvironmentPresenter가 생성되고 `server_runtime_mode` 및 ServerWorldRuntime scene에는 생성되지 않는 경계.

Resource.duplicate(true) 이후에도 외부 Resource는 공유될 수 있다. 테스트가 변경할
SurvivalConfig 같은 외부 Resource는 명시적으로 복제해 원본 콘텐츠를 오염시키지 않는다.

`tests/unit/test_reward_save_boundary.gd` saves synchronously from the storage
notification during pending/quest reward claims, then loads and retries the claim
to check quantity conservation. It also exercises fractional, oversized,
non-finite, negative and mistyped quest progress. These regressions failed on the
previous implementation.

전체 실행은 `TEST PASS: <n> assertions` 를 출력하고 러너가 실패 시 1을 반환한다.
assertion 총계는 테스트가 늘 때마다 바뀌므로 이 문서에 고정 숫자를 적지 않는다.
판단 기준은 `tools/check_project.py` 의 `ALL PROJECT CHECKS PASS` 와 각 멀티플레이
하네스의 종료 코드다.

## Disconnect menu recovery

Audited baseline: `14c3eac23a4cbfb4a2746dcb141daa1457e876e6` (master).
`integration/test_disconnect_recovery.gd` reproduced ten failing assertions before
the fix. In particular, a baseline New Game mouse click worked, but the same
enabled button received no click after Disconnect: the still-visible full-screen
HUD intercepted GUI input. Additional failures identified the retained Adventure
facade (blocking `SaveManager.can_load()`), stale SceneRouter assignment cache,
reentrant menu starts, retired transport callbacks and old actor HUD signals.
Identity activation and basic transport cache clearing already worked.

The focused test now checks 38 assertions. It injects mouse motion/down/up through
`Viewport.push_input`, including normal GUI hit testing; checking `disabled` alone
does not count as input verification. Run it alone or with the full suite:

```sh
godot --headless --path . res://tests/test_runner.tscn -- --disconnect-only
python tools/check_project.py --godot <godot-4.8>
python tools/test_multiplayer_disconnect.py --godot <godot-4.8>
python tools/test_multiplayer_disconnect.py --godot <godot-4.8> --rendered
```

The process harness keeps A, B and a replacement Host D alive throughout their
scenarios. Production Boot buttons receive real Godot GUI mouse events. Only the
port is supplied to the same production Host/Join handlers. Isolated user-data
directories and newly created test profiles keep production identities/Saves out
of the test. It covers Host Disconnect → New/Load/Host/Host Save, explicit Client
Disconnect → New Game, automatic server loss → New Game/rejoin, and joining the
replacement Host at `::1` (the IPv6 step; IPv4 fallback only under `--ipv6 auto` without IPv6)
after the first Host at `127.0.0.1`. Host Save is repeated
with the same saved session ID after an Adventure increased the old revision.

Every menu checkpoint verifies offline transport, empty attachment/ready/roster
caches, no pending transition/spawn, one unchanged local identity, empty session
ID, no Adventure sessions/runtimes/presentation actors, hidden/unbound HUD and
enabled menu actions. Profile and Save hashes must remain unchanged, offline
simulation authority must recover, and retired transport/timer events must not
close a new game. A process must exit zero with no engine errors or leak warnings;
the harness waits for scene cleanup and background resource loads before quitting.

`--rendered` defaults to `gl_compatibility` and rejects a headless display server;
`--rendering-method forward_plus` is available for machines that can run multiple
Forward+ contexts. The local rendered regression used Compatibility, not Forward+.
These are local ENet tests, not a two-physical-PC/LAN certification. CI runs the
headless process harness on Linux and Windows and uploads its logs/step results.
No player-roster display synchronization is added by this stage.

## Player presentation roster recovery (Stage 2)

See [player_roster_recovery.md](player_roster_recovery.md) for the reproduced
failure paths, actor replacement ordering, and headless/rendered 2/3-player ENet
commands. These tests inspect the actual Host presentation roster separately
from the authoritative runtime roster. Full checks include
`integration/test_player_presentation_roster.gd`; the focused runner flag is
`--roster-only`. Existing world-runtime E2E now also verifies that every returned
same-world player is visible and processing in the Host presentation.

## Integrated recovery / Windows release (Stage 3)

[release_recovery_validation.md](release_recovery_validation.md) documents the
same-process GUI sequence, the shared Editor/EXE assertions, state diagnostics,
full regression commands and clean-commit/SHA-256 publication boundary. The
original Editor/content/Host-Join checks remain and are extended by real release
EXE New/Load/rehost/rejoin/map roster tests, in both headless and GUI modes.


## Inventory / equipment GUI

See [inventory_ui.md](inventory_ui.md) for the UI/model boundary and controls.
The full runner includes `test_inventory_windows.gd`; use `--inventory-ui-only`
for focused checks. `tools/test_inventory_ui.py --rendered` uses isolated profiles
and real Godot GUI input, validates read-only snapshots, and captures a viewport
PNG. Windows release lifecycle checks also exercise these windows in the actual
EXE; existing content/ENet/roster/recovery assertions remain in place.

Stage 4-A adds hit-tested drags, split confirmation/cancel, hidden slot and bag
guards, second-page indices, whole-bag sort and Shift/dodge routing. The shared
Editor/EXE lifecycle checks real client drag approval, pending immutability,
duplicate input, old results, server rejection, world travel and reconnect.

Stage 4-B exercises double-click equip, replacement, unequip and consumption,
both drag directions, wrong equipment slot, legacy IDs, full-bag rollback,
derived stats and effects, and Save v5 load. The Editor/EXE lifecycle also uses
real Host and Client GUI commands, checks transition rejection, attempts to equip
the Host's instance from a Client, and verifies equipped state across rejoin.

Stage 5 covers the new slots, crafted output rollback, Save v5 reload, owner-only
mirrors and wrong-slot rejection. Projection tests compare live results under
temporary and gear multipliers, including broken equipment, and check that
previewing never changes health, signals or effect timers. The GUI and ENet
probes check slot layout, live stats, comparison and private remote crafting.

## Fixed inventory slot model (Stage 2)

The full runner includes tests/unit/test_inventory_slots.gd; --inventory-slots-only selects it. Tests cover sparse moves/swaps/merges/splits/sort/resize, failed-command layout rollback, instance conservation, real crafting/storage/equip/death paths, Save v4/v16 dense-format limitations and seeded mixed-operation invariants. Read-only GUI regressions check holes at actual model indices. See [inventory_slots.md](inventory_slots.md).

## Slot persistence and server intents (Stage 3)

The full runner includes `test_inventory_persistence.gd`; `--inventory-persistence-only` runs its Save v5/v17 boundaries. The source/release lifecycle adds real positive and forged slot RPCs, reconnect/world/privacy checks. Restart probes validate expanded sparse bags/storage, and mismatch uses the previous protocol (`VERSION - 1`, now v20) against v21. See [inventory_persistence.md](inventory_persistence.md).

## Item data stability (Stage 6-A)

Run the focused suite with `--item-boundaries-only`. It covers legacy and
identified equipment in one sparse storage layout, duplicate transfer
rollback, authority-issued IDs, timed and stacked effects, death-drop
identity, broken or lost gear at respawn, invalid Save v5 and sparse crafting.
The shared lifecycle probe sends two ENet crafting requests against the same
materials, checks duplicate and stale sequences while materials are available,
then saves and rehosts with the exact crafted owner layout and identities.

## Scene 기반 필드 검증

표준 `tools/check_project.py`의 `test_field_scene.gd`가 하수구 지형과 마커의
이관 값, 잘못된 마커 ID, 필수 매니저, PackedScene 저장 및 캐시 없는 재로드를
검사한다. `tools/test_multiplayer_world_runtime.py --godot <godot> --players 2`
및 `--players 3`은 실제 ENet 스폰, 전투와 전리품, 지역 전환, 채집 지급과 중복
방지를 검증한다. 3인 테스트에서는 한 참가자가 기존 지역에 남은 상태에서
다른 참가자가 재진입해 이미 소모된 채집 상태를 받는지 검사한다.

에디터 배치와 저장·재열기 검증은 [Field Editor 테스트](field_editor.md#검증)를 참고한다.

STEP 3 Field Editor 프로브는 반대 방향 사각형, 음수·비균일 부모 변환,
줌·팬 좌표 변환과 Alt 우회, 잠긴 레이어, 스트로크 단위 Undo/Redo를 검사한다.
렌더링 모드는 실제 에디터 입력 경로로 Rectangle·Paint·Erase를 실행하고,
레이어 숨김 중 저장한 씬의 충돌 및 가시성을 재로드해 비교한다.

STEP 4 에디터 프로브는 Erase 복원의 순서와 owner, 큰 플랫폼과 Paint의 교차,
레이어가 다른 중첩 부모 거절을 검사한다. 크기 핸들의 고정점, 브러시 시드·간격·Undo,
중복 ID 재발급, 참조된 ENTRY 제거 거절과 RegionDefinition 저장·Undo·Redo를
검사한다. 렌더링 프로브는 핸들과 브러시에 실제 에디터 마우스 이벤트를 주입한다.

STEP 4 안정화 프로브는 격리된 씬의 부분 저장 실패, 읽기 전용·누락 리소스, 씬
저장 후 리소스 교체 실패를 재현한다. 파일 해시, 메모리의 선언, Undo/Redo 커서를
비교하고 씬 탭을 전환한 뒤에도 이력이 실제 파일에 반영되는지 검사한다. 장식
브러시는 중복 3,000개를 지나는 단일 이동에서 배치 상한 2,048개를 검사하고,
최소 간격에서 입력 이벤트를 여러 번 나눠도 같은 시드의 결과가 유지되는지 확인한다.

STEP 5 에디터 프로브는 템플릿 3종, 게시 실패 복구, 프리셋 배치와 외부 파일
충돌을 검사한다. 이어 별도 게임 프로세스에서 생성된 콘텐츠를 자동 등록하고,
테스트 전용 출구를 연결한 후 신규 필드의 플레이어 스폰, 적, 채집, 충돌과
표시 전용 장식을 검증한다.

STEP 6 extends the Field Editor probe with shared ENTRY validation, resource
save/reload and undo conflicts, region marker selection, authored spawn
diagnostics and environment selection. The same harness runs the saved new
region through the isolated playtest probe. To run that probe for a saved region:

```sh
python tools/playtest_region.py --godot godot --region sewer_region
```


STEP 6 stabilization adds a sewer clearance regression that identifies an
attached player's capsule as the post-spawn blocker and checks RID exclusion,
disabled/layer filters, support, singular transforms and detached prefab Size.
Editor probes check Collision Source selection. Runtime report fixtures require
PASS_WITH_WARNINGS for limited capacity, FAIL for a blocked ENTRY and FAIL for
duplicate slots. The rendered harness also opens an interactive game and
injects move, jump, climb and escape input. Climb/escape fixture positioning is
synthetic. This is separate from a physical mouse/keyboard manual playthrough.


During STEP 6 stabilization on Windows, Godot 4.7.2 sometimes terminated after
a success marker with native exception 0xC0000005 (3221225477). The same shutdown
failure reproduced in an isolated checkout of the unmodified 4c39e64 baseline
after FIELD EDITOR PROBE PASS. Windows Application events named the Godot module
at offset 0x547f2c. A sprite-pipeline process also printed PASS before a failed
shutdown. Functional success and process success must be recorded separately.
The editor runner now prints each child return code and continues to fail on
abnormal exits. An editor shutdown also reported CowData modified during destruction with exit 0, which the runner correctly rejects because of the engine error. The native root cause remains unconfirmed.

## Field Editor traversal verification

STEP 7의 단위/격리 물리/렌더링 입력 검증은 기존 `tools/test_field_editor.py`에 포함된다.
실제 PlayerActor 입력, 연속 경로 재생, 제한된 분석 범위와 네이티브 종료 코드 판정은
[traversal_analysis.md](traversal_analysis.md)의 테스트·제한사항을 참고한다.

STEP 7 안정화의 반복 실행, Windows dump 조사와 프로세스 소유권/취소 검사는
[step7_stability.md](step7_stability.md)를 참고한다. `tools/repeat_stability.py`는 성공 마커와
정상 종료를 따로 기록하고 실패 로그도 보존한다. 네이티브 종료 문제는 미해결이다.

2차 조사에서 확인한 엔진 종료 iterator 수명 결함, 일치 소스/PDB 덤프,
GUI native mouse-enter 입력 수정 및 공식 바이너리의 최종 반복 결과는
[step7_stability_round2.md](step7_stability_round2.md)에 기록한다.
작업 보관 안전성은 `python tools/test_traversal_jobs.py`, worker 생명주기는
`python tools/test_traversal_process.py`로 별도 검사한다. 커스텀 엔진 패치의
검증과 공식 엔진의 반복 안정성은 동일한 결과로 취급하지 않는다.

## Forest Trail · Enemy 애니메이션 · 개구리

| 검사 | 위치 | 확인하는 것 |
|---|---|---|
| 숲과 오솔길 채집 | `godot --headless --path . --fixed-fps 60 res://tests/editor/forest_gather_probe.tscn` | 첫 숲과 오솔길 1–3에서 E키 채집, 수량, 중복 방지, 오솔길의 주간·야간 몬스터 구성을 검사한다. |
| 발판과 그림자 | `godot --path . --fixed-fps 60 res://tests/diorama_smoke.tscn` | [화면 검증](diorama.md#화면-검증)과 같이 별도 사용자 경로에서 실행한다. 숲 서쪽 발판의 앞쪽 경계에서 그림자에 고리가 나타나고 착지 후 사라지는지 확인한다. |
| 참나무 애벌레와 낙하 피해 | `godot --headless --path . --fixed-fps 60 res://tests/test_runner.tscn -- --branch-hazards-only` | 네 마리의 순찰, 점프 회피, 다음 공격으로 인한 추락과 착지 피해, 104·208·416px 낙하 시 체력 변화를 확인한다. |
| 오솔길과 나무꼭대기 | `godot --headless --path . --fixed-fps 60 res://tests/editor/treetop_probe.tscn` | 산딸기 숲에서 갈림길로 진입하고, 개울을 건너며, 이동과 점프 입력으로 26개 발판에 차례로 착지한다. 네 칸마다 E키로 채집해 전리품 증가를 확인한 뒤 나무꼭대기로 이동한다. 화면을 저장하려면 `--headless`를 빼고 `-- --screenshots <dir>`을 붙인다. `--village-only`는 E키 왕복과 잘못된 목적지 거절을, 숲 ENet 검사는 원격 참가자의 왕복을 검증한다. |
| 숲길 횡단과 마을 | `godot --headless --path . --fixed-fps 60 res://tests/editor/village_probe.tscn` | 숲 관문 진입, 무적 상태에서 이동·점프 입력으로 5구간 횡단, 수레 앞 상호작용 대상과 귀환 검사. 화면 확인은 `--headless`를 빼고 끝에 `-- --screenshots <dir>`를 붙여 주요 지점으로 이동해 캡처한다. |
| 마을 보상 재접속 | `tools/test_multiplayer_restart.py` | B만 보리에게서 조약돌을 받은 상태로 저장한다. 호스트 재시작과 재접속 후 B의 지급 기록과 조약돌 여섯 개, 다른 참가자에게 개인 기록이 노출되지 않는지 검사한다. 복원 호스트의 테스트 액터만 허기·갈증 자연 소모를 멈춰 두 번의 접속에서 같은 저장값을 비교한다. |
| 마을 거래와 의뢰 | `godot --path . res://tests/test_runner.tscn -- --village-only --village-evidence=<dir>` | 실제 대화 입력, 두 의뢰, 수량 직접 입력과 증감·최대·취소, 여러 품목 일괄 구매와 판매, 잔액 부족 및 결제로 생긴 빈칸 재사용, 출처별 다중 선택과 부분 수량, 잘못된 수량 또는 공간 부족 시 전체 거래 취소, 잔액과 거리, 중복 수령 거절, 재수락과 저장 복원을 확인한다. 화면 검증은 임시 사용자 경로에서 진행한다. 같은 품목을 가방과 원정 칸에 넣고 채집물 판매, 주운 조약돌 이동, 가방 공간 부족, 미판매분 귀환 정산을 검사한다. `test_multiplayer_forest.py`는 원격 참가자가 적을 처치해 얻은 전리품을 판매하고 가방의 베리 두 개와 물방울 한 개를 한 번에 판 뒤, 베리와 물방울을 한 개씩 한 번에 구매해 가방과 잔액이 동기화되는지 확인한다. |
| 시골쥐 활동 | `godot --path . --fixed-fps 60 res://tests/editor/village_probe.tscn -- --residents <dir>` | 다섯 주민의 작업 소품, 텃밭 사이 이동, 대화 세 쌍의 발화 순서와 다음 주기 대사 변경을 검사하고 일곱 장면을 캡처한다. 헤드리스 횡단 검사에서도 같은 동작을 검증한다. |
| 숲 씬·콘텐츠 | `tests/unit/test_forest_region.gd` | 정의·씬 검증, scaffold 그룹, 9-Slice 테마 4종, 스폰 슬롯, `forest_gate`, 새 게임 해금, 배경 3레이어 순서 |
| 숲 배경과 소리 | `tests/unit/test_environment_presentation.gd` | 환경음 씬 한 개, 나무와 덤불의 바람 재질, 바람 반복, 첫 새소리와 잎 스치는 소리의 순서, 다른 프리셋으로 바꿀 때 이전 노드 제거 |
| 동굴거미 | `tests/unit/test_cave_spider.gd` | 하수도 중앙 발판 순찰, 추격과 공격 준비, 돌진당 한 번 타격, 깊이 이동 회피, 피격 중단, 사망과 전리품 확인 |
| Enemy 애니메이션 | `tests/unit/test_enemy_animation.gd` | 딱정벌레·동굴거미·시궁쥐 4종·개구리 profile 검증, clip 존재, frame이 서로 다른 sheet cell인지, 타격 frame과 공격 상태 시간의 정합, 상태→clip, 매 frame 재시작 방지, 좌우 반전이 visual child에만 적용되는지, death 1회 재생, 복제 actor의 표현, 서버 런타임 actor에 visual이 없는지 |
| 개구리 AI | `tests/unit/test_frog_enemy.gd` | 실제 숲에서 실제 PlayerActor로: hop 순찰과 반경·지형 유지, 접지 상태에서만 발사, 탐지→alert→chase→attack, 도약당 최대 1회 피해, 쿨다운, 대상 상실 후 복귀, 가장자리 감지, hurt, death와 제거 |
| 지역 런타임 | `python tools/playtest_region.py --godot <godot> --region forest_region` | 스폰·ENTRY·ESCAPE·채집·첫 숲 Enemy 4/4·정착지 복귀 |
| ENet | `python tools/test_multiplayer_forest.py --godot <godot> --players 2`(3) | 서버 전용 스폰, client roster, 서버 개구리의 타깃·도약 피해(도약당 1회), replica의 jump_start/공중/attack clip, replica가 물리·hurtbox를 갖지 않는지, leash 복귀, 늦게 들어온 client(3인)와 host의 roster 복원, 가까운 플레이어로 재타깃, 마을 수레 귀환 거리 검사, 딱정벌레·개구리의 death 표현과 제거 복제 |
| 렌더링(GUI) | `python tools/test_forest_visual.py --godot <godot> --artifacts <dir>` | **창을 띄워** 숲에 들어가 실제 입력 action으로 걷고 공격한다. 첫 숲 Enemy 4마리의 presenter가 켜지고 placeholder polygon이 숨는지, 딱정벌레 5개·개구리 8개 clip이 실제로 재생됐는지, 네 마리가 실제 공격 입력으로 제거되는지 확인하고 screenshot을 남긴다. headless에서는 실패한다. Enemy 옆 배치만 합성이며, 아트 품질은 사람이 screenshot으로 본다. CI에는 넣지 않았다(로컬 검증용) |
| Python Map Editor | `python tools/python_map_editor/check_forest_region_bridge.py --godot <godot> --artifacts <dir>` | 숲 import, Schema V6 왕복, 무변경 저장의 바이트 동일성, V6 이전 문서의 Enemy marker 보존, 편집 후 재로드, Enemy 스폰 이동·종류 변경·끄기·삭제·추가, 잘못된 Enemy 목록 거절 |
| Python Map Editor 문서·UI | `python -m pytest tools/python_map_editor/tests/test_enemy_spawns.py` | V6 왕복, Enemy 없는 문서가 이전 버전 그대로 쓰이는지, V4/V5의 Enemy 필드와 목록 없는 V6 거절, 필드 검증, 64자 Enemy ID의 스폰 ID 생성(번호 보존·삭제 후 재사용·같은 prefix), 깨진 리소스가 섞인 Enemy 카탈로그, 꺼진 스폰의 잘못된 참조, 브리지 재로드 비교, **실제 마우스·키보드 입력**으로 배치 종류 선택·연속 배치·수정·삭제·Undo, V6 이전 연결 문서의 재가져오기 안내와 미저장 편집 보존 |
| V6 데이터 안전 | `python tools/python_map_editor/check_enemy_spawn_bridge.py --godot <godot> --artifacts <dir> --round-trips 10` | 일회용 프로젝트 사본에 실제 게시 후 재로드: V5 연결 문서의 Enemy 보존, 빈 목록의 전체 삭제와 `enemy_ids`, 재추가, 꺼진 스폰, Enemy가 있는 새 지역, 잘못된 목록 거절, 바뀐 원본 거절, 게시 취소, UID 보존, 반복 왕복 |
| 패키징 EXE | `python tools/python_map_editor/verify_windows_package.py <zip> --artifacts <dir> --bridge-project . --godot <godot> --include-design` | OneDir EXE에서 실제 입력으로 개구리 배치 → Sewer 쌍 게시 → 재가져오기 → `.rtcmap` 재열기, 모든 Godot 자식 프로세스의 종료 코드·native crash·누수 감사 |

숲 지형을 고치면 실제 입력으로 입구→전망대 경로와 움푹한 구간 탈출을 다시 확인한다. 자동화된
경로 검증은 Field Editor의 Traversal 분석을 쓴다.

## Monster Editor 안정화 (MONSTER-STEP 3 stabilization)

기록은 [monster_editor_step3_stabilization.md](monster_editor_step3_stabilization.md).

| 검사 | 명령 | 범위 |
|---|---|---|
| 참조 무결성 (`tests/test_reference_integrity.py`) | core와 같은 pytest 명령 | frame 이동·삭제·삽입·복제 뒤 Hurtbox override와 `attack_hit_frame`이 원래 frame을 가리키는지(같은 그림의 frame 포함, frame마다 다른 duration을 꼬리표로), **수정 전 동작(배열만 이동)이 결함임을 보이는 테스트**, 고정 seed의 무작위 편집 25회 × 12단계 뒤 Undo로 원본 복원, Clip·이미지·Hitbox 삭제의 거절과 대체, ID 변경, 세션이 참조 필드만 통과시키는지 |
| Staging (`tests/test_staging.py`) | 〃 | 링크·junction이 있는 프로젝트의 복사 거절(Windows junction은 실제로 만들어 검사), 한도·여유 공간·취소·복사 실패·복사 중 원본 변경, 표식 복제·다른 세션·표식 없음·잘못된 위치·링크로 바꿔치기된 폴더의 삭제 거절, 삭제 실패 보고와 재시도, 예외 4종·취소·잘못된 응답 19종 뒤 사본이 남지 않는지, 디스크 재읽기 불일치, 이미지 해시 불일치, texture filter(inherit 포함), crash 재시도 기록 |
| 렌더 비교 로직 (`tests/test_rendering.py`) | 〃 | 기대 좌표가 `geometry`와 같은지, 위치·반전·region·역할·필터·재생 시간의 불일치가 각각 보고되는지, 렌더 응답 검사, 이미지 비교(위치·면적·색) |
| 재생·cache (`tests/test_playback_cache.py`) | 〃 | frame 경계, 일시정지 후 이어 재생, one-shot 종료, loop 횟수, 바이트 예산·LRU·큰 frame·key 분리·실패 디코딩·명시적 갱신·시트 1회 디코딩 |
| 안정화 GUI (`tests/test_gui_stabilization.py`) | 〃 | 버튼으로 frame 이동(세트·타격 frame·선택·Undo·저장), 삭제 확인 흐름, Clip·Hitbox 대체, 반전 상태의 핸들, 확대·pan·scale 분리, 드래그 취소 10가지, 재생 버튼, 선택 계약 |
| 실제 Godot Staging | `python tools/python_monster_editor/check_godot_stage.py --godot <godot> --artifacts <dir>` | 세 문서 staging: 두 번째 프로세스의 재읽기가 문서와 같음, 영역별 상태, texture filter(1·2·0), 이미지 해시 불일치 보고, 실제 프로젝트와 다른 세션의 거절, 잘못된 요청 13종이 `INVALID_REQUEST`, 이전 시도의 출력 교체, 사본이 남지 않음, **`.godot`을 제외한 프로젝트 전체 파일**의 해시가 전후 같음 |
| **실제 렌더링** | `python tools/python_monster_editor/check_godot_render.py --godot <godot> --artifacts <dir> [--rendering-method gl_compatibility] [--allow-no-renderer]` | 창과 렌더러로 딱정벌레·개구리·새 초안을 그려 편집기 미리보기와 비교(위치, 픽셀, region, 필터, 역할, 실제 재생 시간). 증거 PNG와 `render_report.json`. 렌더러가 없으면 실패하거나 `--allow-no-renderer`로 NOT_EVALUATED — headless로 대체하지 않는다 |
| S2 회귀 (`tests/test_step3_s2.py`) | core와 같은 pytest 명령 | FIX-20~27 각각: 읽기 전용 구역을 고치는 rename과 묶음 edit의 거절, 선언되지 않은 구역, 링크인 프로젝트 root·작업 폴더, 조사 뒤 링크로 바뀐 폴더와 사라진·바뀐 파일, 표식이 지워진 뒤의 cleanup 재시도와 그 우회 방지, 의존 파일 manifest와 "오래됨" 표시(크기·시각이 같은 변경 포함), crash 분류와 재시도 한도·기록, frame + 시트 합산 예산, `docs/`의 증거 이미지에 `.import`가 없고 `.gdignore` 아래에 있는지 |
| Closure 회귀 (`tests/test_step3_closure.py`) | core와 같은 pytest 명령 | 상위 폴더가 같은 바이트의 파일을 가진 외부 링크로 바뀐 의존 파일이 quick·deep 모두에서 "바뀜"인지, 기록된 경로가 프로젝트 밖을 가리킬 때, 선택 의존 파일(`.png.import`)의 여섯 상태, 삭제 첫 시도가 실패한 뒤 같은 이름의 다른 폴더가 지워지지 않는지, 정상적인 부분 삭제 뒤의 재시도가 여전히 끝나는지 |
| 최종 패치 회귀 (`tests/test_step3_final.py`) | core와 같은 pytest 명령 | 필수 의존 파일의 누락·읽기 실패·잘못된 경로·링크 경유가 manifest에서 빠지지 않고 오류가 되는지, 선택 의존 파일(`.png.import`), 결과의 판정 6가지와 `confirmed`, 복사 중 바뀐 사본을 편집기가 "확정 아님"으로 표시하는지, 생성에 실패한 사본의 삭제 실패가 원인·경로·세션과 함께 보고되고 다시 지울 수 있는지, 그때도 남의 폴더는 지우지 않는지 |
| Frame cache 실측 | `python tools/python_monster_editor/check_frame_cache.py --output <json>` | cache 추정치가 예산 안인지, 프로세스 working set(cache 추정치와 다른 양으로 따로 기록), 장시간 재생, 프로젝트 전환 |

CI(`python-monster-editor.yml`): `core`가 안정화 테스트 묶음과 frame cache 실측을 Ubuntu·Windows에서, `gui-windows`가
스모크(Animation / Collision 흐름 포함)·Import·Staging·렌더링을, `godot-contract`가 Linux의 계약·Import·Staging을 돌린다.
렌더링 step은 runner에 렌더러가 없으면 NOT_EVALUATED를 job summary에 적는다.

**개발 증거 이미지.** `docs/` 아래의 PNG(스크린샷, 비교 시트)는 다음을 지킨다. `tests/test_step3_s2.py`가 검사한다.

- 그 폴더(또는 상위 폴더)에 빈 `.gdignore`를 둔다. 없으면 Godot이 문서용 이미지를 import해 `.png.import` 파일을
  만들고, CI의 "작업 트리 미변경" 확인이 실패한다. `.import` 파일은 커밋하지 않는다.
- 한 장 1 MiB 이하. 저장소에는 대표 몇 장과 요약 JSON만 두고, 전체 스크린샷과 shot별 수치는 CI artifact
  (`Monster-Editor-gui-evidence`)에 남긴다.
- 보고서 JSON에서 사용자 홈 경로는 `<home>`으로 바꾼다.
- staging 사본은 `docs/`를 복사하지 않으므로 증거 이미지는 게임에도 staging에도 들어가지 않는다.

`check_godot_stage.py`와 `check_godot_render.py`는 실행 전후 프로젝트 전체의 해시를 비교한다. 그 사이에 프로젝트의
파일을(문서 포함) 고치면 "프로젝트가 바뀌었다"로 실패한다 — 검사가 도는 동안 저장소를 편집하지 않는다.

## Monster Editor GUI · Bridge · Import (MONSTER-STEP 2)

편집기와 읽기 전용 Bridge의 검사다. 기록은 [monster_editor_step2.md](monster_editor_step2.md).
의존성: `python -m pip install -r tools/python_monster_editor/requirements.txt` (PySide6-Essentials 6.11.3).

| 검사 | 명령 | 범위 |
|---|---|---|
| Application (`tests/test_application.py`) | core와 같은 pytest 명령 | 문서 세션(dirty = fingerprint 비교, Undo/Redo, 저장·충돌·다시 열기), 프로젝트 설정의 전부-또는-전무 적용, ID 상태 3종, 초안끼리 ID 충돌, 링크로 프로젝트 밖을 가리키는 폴더, 설정 손상 복구, 검증 결과의 오래됨, 늦게 온 작업 결과 폐기, **하위 계층이 Qt를 import하지 않는지** |
| Bridge (`tests/test_bridge.py`) | 〃 | 대역 실행 파일로 응답 대조(다른 요청·protocol·명령·프로젝트), crash·제한 시간·취소·손상 JSON·스크립트 오류의 오류 코드, 임시 파일 정리, 기록된 probe에서 Import한 문서가 예제와 같은지, profile 등록 |
| GUI (`tests/test_gui.py`) | 〃 (Linux는 `QT_QPA_PLATFORM=offscreen`) | 실제 `QApplication`과 위젯. `test_input_…`은 `QTest` 키·마우스 입력이고 나머지는 창의 공개 메서드다. 창·메뉴·단축키, 새 몬스터 대화상자의 ID 상태, 열기 실패 5종, 필드 확정과 Undo 단계, 잘못된 입력, 저장·다른 이름 저장·충돌 4갈래·저장 실패, 닫기 보호, 복제, 초안 삭제, 스키마에서 생성된 Inspector, 읽기 전용 영역, 전리품, 검증 칩·오래됨·finding 이동, 카탈로그 검색·필터·선택 유지, 레이아웃·설정 복원, 썸네일(구조/디코딩 실패), 대역 Godot으로 Import·실패·늦은 결과 폐기·취소. 창 단위 단축키 테스트 2개는 offscreen에서 건너뛴다 |
| GUI 스모크 | `python tools/python_monster_editor/main.py --smoke-report <json> --smoke-shots <dir> [--project . --godot <godot>]` | 네이티브 창에서 실제 입력으로 한 흐름 전체: 새 몬스터 → 편집 → 단축키 Undo/Redo → 전리품 → 검증과 finding 이동 → Ctrl+S → (Godot이 있으면) registry 확인과 두 몬스터 Import → 복제 → 닫기 보호 → 새 창에서 설정 복원과 재열기 → Small·Medium·Large 문서 응답 시간. 화면 9장과 시간을 남긴다. `--project/--godot`이 없으면 Import는 `NOT_EVALUATED`로 기록된다. 배율은 `QT_SCALE_FACTOR=1 / 1.5 / 2` |
| Godot Import | `python tools/python_monster_editor/check_godot_import.py --godot <godot> --artifacts <dir>` | 실제 Godot. **game**: 두 기준 몬스터의 Import가 예제와 같고, 저장·재열기가 같고, 프로젝트 파일 해시가 전후 같다. **isolated**: 프로젝트 사본에 몬스터 둘을 추가 — 기존 actor의 새 몬스터는 자기 ID·값으로 완전 Import, 모르는 actor는 미지원으로 보고. **failures**: 실행 파일 없음·다른 버전·없는 몬스터·제한 시간·취소 |

새 Godot 파일을 추가했으면 `git add` 한 뒤 `check_contract_extensibility.py`를 돌린다 — 이 검사는 추적되는 파일만
복사하므로 스테이징 전에는 probe가 멈춘다. Windows의 Godot은 Bridge·probe 실행 뒤 종료 도중 드물게 crash한다
(`0xC0000005`, 수 % 수준). Bridge client는 읽기 전용 호출을 최대 3회 다시 실행한다
([monster_editor_bridge.md](monster_editor_bridge.md)).

확인하지 않는 것: OS 네이티브 파일 대화상자(테스트는 `ScriptedPrompts`로 대체), 사람이 직접 조작하는 검사, macOS.
GUI 테스트에서 `QTest.keyClicks`는 ASCII만 보낼 수 있다(그 밖의 문자는 프로세스가 중단된다). 한글 입력은
`QInputMethodEvent`의 commit string으로 보낸다.

## Monster Editor core (MONSTER-STEP 1)

`.rtcmonster` 문서 core와 실제 Godot 리소스의 계약 검사다. 설계는 [monster_editor_architecture.md](monster_editor_architecture.md).

| 검사 | 명령 | 확인하는 것 |
|---|---|---|
| Python core | `python -m pytest tools/python_monster_editor/tests -q -rs -p no:cacheprovider` | 문서 생성·기본값, 정규 직렬화와 무변경 왕복, 손상 JSON·미지원 버전·NaN·모르는 필드 거절, **문서 불변성과 Undo/Redo 스냅샷 독립성, 원자적 편집과 ID 이름 변경**, 원자 저장과 외부 변경 감지, **저장 장애 주입 7종과 스레드·프로세스 동시 저장**, 영역별 검증 규칙, **레지스트리 확장(테스트 전용 모듈·조건·이벤트)과 범용 코드에 이름이 없는지, finding 코드 선언, 결과 무효화**, **카탈로그 중복·부분 실패, PNG 손상 19종**, tick 양자화(30/60/120 Hz)와 좌표 변환 조합, **기록된 probe에 대한 계약 평가(신규 몬스터 추가 포함)**, 스키마 문서의 표가 코드와 같은지 |
| 예제 정적 검증 | `python tools/python_monster_editor/validate.py tools/python_monster_editor/examples/*.rtcmonster --project .` | 세 예제의 영역별 상태. `runtime`·`network`는 항상 `NOT_EVALUATED` |
| Godot 계약 | `python tools/python_monster_editor/check_godot_contract.py --godot <godot> --artifacts <dir>` | `tools/monster_bridge/contract_probe.tscn`을 실제 엔진에서 실행하고 다섯 계약으로 나눠 판정한다. **environment**: 엔진 버전, physics tick(60), 프로토콜(42), 깨끗한 엔진 로그. **registry**: 등록된 **모든** 몬스터의 정의 유효성, actor scene, 필수 컴포넌트, shape, loot, profile, headless 실행, 서버 모드 presenter 없음 — 예제 문서 없이. **legacy**: 기준 몬스터(딱정벌레·개구리)의 예제를 실제 값과 대조. **data_driven**·**behavior**: 런타임이 없어 `NOT_EVALUATED`. Godot 종료 코드 0만으로는 통과가 아니다(완료 표시와 유효한 결과 필요). `contract_report.json`에 commit·버전·영역별 상태·개별 결과를 남긴다 |
| 계약 확장성 | `python tools/python_monster_editor/check_contract_extensibility.py --godot <godot>` | 추적 파일만 복사한 격리 프로젝트에 새 `EnemyDefinition`을 추가해 실제 Godot으로 확인한다: 예제 없이도 통과하고 registry가 새 몬스터를 검사한다 / 정의를 깨뜨리면 registry에서 실패하고 legacy는 영향받지 않는다 |
| 측정 | `python tools/python_monster_editor/benchmark.py --output <json>` | Small·Medium·Large 문서의 생성·편집·직렬화·검증·저장 시간과 Undo 스냅샷 메모리. 통과/실패 기준이 아니라 기록이다 |

이 검사들이 **확인하지 않는 것**: 데이터 기반 몬스터의 실행. 그런 런타임은 아직 없고, 해당 항목은
`NOT_EVALUATED`로 출력된다. 게임에 몬스터를 추가해도 예제 문서는 필요 없다(registry 계약이 검사한다). 기준 몬스터의
스크립트·scene·리소스를 고치면 legacy 계약의 "source files" 항목이 실패한다 — 예제가 여전히 게임과 같은지 확인한 뒤
`--refresh-bindings`로 해시를 갱신하고, `probe.json`을 `tests/fixtures/contract_probe.json`에 복사한다.
CI는 `.github/workflows/python-monster-editor.yml`이다: Ubuntu·Windows의 pytest(core·application·bridge·GUI)·예제
검증·스키마 문서 최신성·측정, Ubuntu의 Godot 계약 검사·확장성 검사·Import 검사, Windows의 GUI 스모크(3개 배율,
실제 Godot)와 Import 검사. JUnit XML, 계약 JSON, Godot 로그, 측정 결과, 스모크 화면과 보고서를 artifact로 남긴다.
Godot을 실행하는 검사는 순차로 돌린다. 실행 중에는 `.godot` 캐시나 `.uid` 파일을 지우지 않는다 — 지우면 다음 실행이
"Missing .uid" 경고로 실패한다(코드 문제가 아니며 한 번 더 실행하면 사라진다).

## 결과 상태와 반복 검증 (통합 안정화)

검증 실행 하나는 서로 독립인 두 답을 갖는다. 정의와 분류 기준은 [known_issues.md](known_issues.md)에 있다.

| 상태 | 뜻 |
|---|---|
| 기능 통과 (`functional_result = PASS`) | 성공 marker가 있고 기능 실패 표시가 없다 |
| 프로세스 정상 종료 (`process_result = PASS`) | 종료 코드 0, 남은 자식 프로세스 없음 |
| `KNOWN_ENGINE_CRASH` | 기능 통과 **뒤** `0xC0000005`로 종료. 문서화된 엔진 종료 버그 |
| `UNKNOWN_NATIVE_CRASH` | 성공 marker 없이 `0xC0000005`. 기존 버그로 분류하지 않는다 |
| `FAIL` | 실제 기능 실패 또는 0이 아닌 종료 |
| `TIMEOUT` | 제한 시간 안에 끝나지 않음 |
| `NOT_EVALUATED` | 실행하지 않음. 통과로 세지 않는다 |

실행 하나가 PASS인 것은 두 답이 모두 PASS일 때뿐이다. 재실행해서 통과했더라도 앞의 실패 기록은 남긴다.

```sh
python tools/repeat_stability.py --godot <godot> --case local3 --repeat 30 --output <dir>
python tools/repeat_stability.py --godot <godot> --case lifecycle --repeat 10 --output <dir>
python tools/repeat_stability.py --godot <godot> --case release --repeat 10 --output <dir>
```

| case | 실행하는 것 | 성공 marker |
|---|---|---|
| `local2` / `local3` | `test_multiplayer_local.py` (이동·점프·사다리·전투·전리품·재접속) | `MULTIPLAYER PROBE PASS` |
| `lifecycle` | `test_session_recovery.py` (headless, 같은 프로세스의 host/client/menu 전환) | `SESSION LIFECYCLE PROBE PASS` |
| `release` | `build_windows_demo.py --rendered` (release EXE 빌드, content, editor↔EXE ENet, headless·rendered lifecycle) | `SESSION LIFECYCLE RECOVERY PASS` |
| `exe-lifecycle` / `exe-lifecycle-headless` | 이미 빌드한 EXE(`--exe`)로 rendered / headless lifecycle만. 실행마다 독립된 artifact 폴더, 역할마다 독립된 user data 폴더와 프로세스 | `SESSION LIFECYCLE RECOVERY PASS` |

각 실행의 stdout/stderr와 `results.json`(`functional_result`, `process_result`, `result`, `exit_code`, `commit`, 소요 시간,
남은 자식 프로세스)이 `--output` 아래 남고, 마지막에 case별 `STABILITY SUMMARY` 한 줄이 나온다. `result`는 실행 하나의
한 단어 결론이다: `PASS` / `FUNCTIONAL_FAIL` / `FIXTURE_FAIL`(제어기의 근거 줄이 있을 때만) / `TIMEOUT` /
`KNOWN_ENGINE_CRASH`(성공 marker 뒤의 종료 crash — PASS로 세지 않는다) / `UNKNOWN_NATIVE_CRASH` / `NOT_EVALUATED`.
`--summarize <dir> --expect <n>`은 여러 runner의 `results.json`을 모아 같은 요약을 내고, 결과를 남기지 못한 run을
`NOT_EVALUATED`로 센다(`.github/workflows/windows-stability.yml`). 이 도구는 자기가
띄운 프로세스 트리만 정리한다(`ProcessScope`) — 이름이 같은 다른 Godot 프로세스는 건드리지 않는다. 각 runner는
역할별로 독립된 `user://` root와 포트를 쓴다.

**통합 후보는 하나의 SHA로 검증한다.** 병합 전 필수 검증(프로젝트 체크, ENet E2E, 에디터 pytest·브리지, EXE
빌드)은 전부 같은 commit에서 돌리고 보고에 그 SHA를 적는다. 검증 도중 master가 바뀌어 다시 통합했다면 바뀐
파일이 영향을 주는 검증을 새 SHA에서 다시 돌리고, 재사용한 결과는 어느 SHA의 것인지와 재사용 근거를 함께 적는다.

### 새 회귀 테스트

| 테스트 | 막는 것 |
|---|---|
| `tests/unit/test_network_input_validation.gd` (`_test_jump_survives_packet_loss`) | 점프가 packet 하나에만 실려 유실되는 것. 선두 packet 0·1·4개 유실에서 press당 jump 요청 1회, UI 차단 시 취소 |
| `tests/unit/test_command_watchdog.gd` | lifecycle probe의 idle 제한이 시작 시각에 묶여, 명령이 한 프레임 안에 끝나는 역할(D)을 300초 뒤 끝내는 것 |
| `tests/unit/test_map_bridge_platform_sync.gd` | 브리지가 충돌체가 맞으면 Visual을 건너뛰는 것, 공유 Shape 변형, 인스턴스 자식 변경. `ResourceSaver` 저장 후 `_ready()` 없이 재로드해 확인 |
| `tests/unit/test_player_animation_presentation.gd` (착지) | 첫 snapshot 전 원격 actor의 가짜 착지, 최고점에서 공중 이력 소실, 재구성 후 이전 착지·공중 이력 잔존 |
