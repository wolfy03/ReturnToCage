# Integration & Runtime Stabilization (2026-11)

master `6e35d51`(Forest, Map Editor Schema V6, Monster Editor STEP 1, 새 햄스터 sprite·착지 clip, 하수구
`FieldPlatform` 지형이 합쳐진 시점)에서 드러난 문제를 원인별로 정리한 기록이다. 브랜치는
`fix/integration-runtime-stabilization`. 결과 상태의 정의는 [known_issues.md](known_issues.md)를 본다.

환경: Windows 11, Godot 4.7.2-stable(official), Python 3.14.5, PySide6 6.11.3, Forward+ / headless,
NetworkProtocol 20, Save v5. 엔진 버전과 프로토콜은 바꾸지 않았다.

## 1. 문제별 원인과 수정

| 문제 | 근본 원인 | 수정 | 상태 |
|---|---|---|---|
| 3인 probe 점프 단계 timeout | 점프가 unreliable 이동 packet **하나**에만 실렸고 그 packet이 전송 중 유실됐다 | 클라이언트가 0.15초 동안 플래그 유지, 호스트는 상승 에지에서 1회 실행 | 해결 |
| 릴리스 lifecycle Role D `host`의 `command timeout` | probe watchdog의 idle 제한이 "busy를 관측한 프레임"에서만 갱신됐다 | `CommandWatchdog`: 명령 수락 시 두 제한 모두 재시작 | 해결 |
| 브리지가 저장한 플랫폼의 Visual 불일치 | Visual 갱신이 "충돌체 크기가 다를 때" 분기 안에 있었다 | 충돌체·Visual·one-way 독립 검사 | 해결 |
| 원격 플레이어의 가짜 착지 | 첫 snapshot 전 기본 AIR를 낙하로 봤다 (`1e0adab`에서 수정) | 회귀 테스트 보강만 | 해결(기존 수정 유지) |
| 릴리스 lifecycle의 "run animation missing" | **미확정.** 클라이언트가 자기 actor의 transform snapshot을 이동 구간 내내 적용하지 못했다 | 진단 추가만 | **미해결** |
| 릴리스 lifecycle의 `input_authority` (dodge 뒤 `ready_action`) | **미확정** | 진단 추가만 | **미해결** |
| 종료 시 `0xC0000005` | Godot 엔진 종료 use-after-free | 대상 아님. 분류·기록 체계만 | Known issue |

### 1.1 점프 유실

추적(임시 로그, 커밋하지 않음)으로 확인한 사실:

- 실패한 실행에서 클라이언트는 점프가 실린 이동 명령을 **보냈다**(`send jump seq=124`).
- 호스트의 RPC 핸들러 `_request_player_move_input`은 그 sequence로 **호출되지 않았다.**
- 점프가 도착한 실행에서는 호스트가 바닥 위에서 수락했고 actor는 6 tick 동안 34 px 올라갔다. 즉 서버의 점프
  처리·접지 판정·snapshot은 정상이고, probe의 관측 조건(`y < start − 10`)도 정상이다.

따라서 게임 입력 유실이며 테스트 관측 실패가 아니다. 이동 명령은 매 프레임 `unreliable_ordered`로 나가고 점프는
한 번의 키 입력이라, packet 하나가 사라지면 입력이 사라진다. ENet packet throttle은 계측 결과 32(drop 없음)에
머물렀으므로 throttle이 원인이라는 근거는 없다 — 유실이 전송 계층의 어디서 나는지는 확정하지 못했고, 수정은
"packet 하나의 유실을 견딘다"는 계약에 맞췄다.

수정은 [multiplayer.md](multiplayer.md)의 "Jump delivery"에 있다. wire 형식과 프로토콜 버전은 그대로다.
같은 유실이 릴리스 lifecycle의 `input_authority`(jump 횟수 비교) 실패 중 하나의 원인이었다.

**프로토콜을 바꾸지 않은 이유.** 전달 보장에는 dodge처럼 별도 reliable 명령이 필요하고, 그것은 새 RPC이므로
v21이다. 영향 범위는 handshake(구버전 peer 거절), release EXE와 editor의 혼합 실행, `NetworkProtocol.VERSION`을
고정값으로 확인하는 테스트 5곳·`build_windows_demo.py` manifest·Monster Editor 계약(`EXPECTED_NETWORK_PROTOCOL`)
이다. 이번 문제는 기존 payload 안에서 해결되므로 올리지 않았다. 남는 한계(0.15초 동안의 연속 유실)는
multiplayer.md에 적었다.

### 1.2 Role D host timeout

CI 실패 로그([run 45662356879](https://github.com/wolfy03/ReturnToCage/actions/runs/45662356879))의 D `engine.log`:

```text
SESSION STEP 36 check_menu ...
SESSION FAILURE STATE ...
ERROR: PLAYER ROSTER PROBE FAIL D: command timeout
```

`SESSION STEP 37 host`는 없다. D는 host 명령을 **받기 전에** 스스로 실패했고, 컨트롤러는 host 명령을 보낸 직후
그 실패 결과를 읽었다(실패 보고의 `sequence`가 36). 제품의 host 시작·세션 정리·ENet·포트와는 무관하다.

원인은 probe의 watchdog이다. idle 제한(300초)은 `_process`가 `_busy == true`를 본 프레임에서만 갱신됐는데, D의
명령(`check_menu`, `inspect`)은 수락한 프레임 안에서 끝나 busy로 관측되지 않는다. 그래서 D의 idle 제한은 시작
시각 + 300초에 고정됐고, rendered release lifecycle처럼 5분을 넘는 실행에서 D가 대기 중에 끝났다. 로컬 실행은
더 짧아서 재현되지 않았다. (이 idle 제한은 `3cc7416`에서 60초 단일 제한을 나누면서 들어간 결함이다.)

수정: 제한을 `core/validation/command_watchdog.gd`로 옮기고 명령을 수락할 때 두 제한을 모두 다시 시작한다.
실패 메시지는 어느 제한이 지났는지와 마지막 sequence를 말한다. `tests/unit/test_command_watchdog.gd`가
"한 프레임 안에 끝나는 명령만 받는 역할"을 재현한다.

제품 쪽 세션 lifecycle은 고치지 않았다 — 고칠 결함을 찾지 못했다(§3).

### 1.3 Scene Bridge 플랫폼 동기화

[python_map_editor_bridge.md](python_map_editor_bridge.md)의 "Scene에 직접 저장된 FieldPlatform의 자식" 참조.
외곽선 계산은 `FieldPlatform.rectangle_polygon()` 하나로 모았다(런타임과 브리지가 같은 식을 따로 갖고 있었다).

### 1.4 미해결: "run animation missing" (릴리스 2/10, 소스 rendered 1/22)

`B move` 뒤 **B가 자기 actor를 볼 때** 실패한다(같은 순간 호스트 A는 B의 달리기를 본다). 추가한 관찰 기록:

```text
observed=["fall/AIR/facing=1", "idle/GROUND/facing=1"]  motion=true run=false
```

watch를 시작할 때 B의 자기 actor는 snapshot을 한 번도 적용하지 않은 기본 자세(AIR)였고, 이동이 끝난 뒤에야
위치가 한 번에 바뀌었다. 20 Hz snapshot이 0.6~1.1초 동안 하나도 적용되지 않은 것이다. 가설(오래된 sequence로
거절, world revision 불일치, 렌더 프레임 정지)은 코드 검토로 뒷받침하지 못했고 14회 추가 반복에서 재현되지 않았다.
다음 발생 때 원인이 드러나도록 실패 메시지에 관찰 기록과 snapshot 카운터(`applied`/`stale`/`has`)를 넣었다.
플레이어에게는 "월드에 들어온 직후 잠깐 자기 캐릭터가 멈춰 보인다"로 나타날 수 있다.

### 1.5 미해결: `input_authority` (릴리스 1/10)

dodge 실행 뒤 `ready_action`(action IDLE + 접지)을 10초 안에 만족하지 못했다. 보고된 값(dodge 1회 실행, 속도 0,
축 0)은 전부 조건을 만족해 어느 부분이 빠졌는지 알 수 없었다. 표본에 `action_idle`/`on_floor`/`movement_mode`를
추가했다.

## 2. 반복 검증

같은 장비, 순차 실행, 실행마다 새 프로세스. "기능"은 성공 marker가 있고 기능 실패 표시가 없다는 뜻이다.

| 검사 | commit | 실행 | 기능 PASS | 기능 FAIL | Timeout | Known engine crash | Unknown native crash | 완전 PASS |
|---|---|---|---|---|---|---|---|---|
| 3인 local probe, 수정 전 | `3cc7416` | 12 | 8 | 0 | 4 (JUMPING 3, CLEANUP 1) | 미분류 | 미분류 | 8 |
| 3인 local probe, 수정 전 | `6e35d51` 계열 | 13 | 9 | 0 | 4 (JUMPING 3, WAITING 1) | 미분류 | 미분류 | 9 |
| 3인 local probe, 수정 후 | `6e35d51` + 점프 수정(미커밋) | 30 | 30 | 0 | 0 | 4 | 0 | 26 |
| Headless lifecycle | `495fafb` | 10 | 10 | 0 | 0 | 0 | 0 | 10 |
| Windows release lifecycle (`--rendered`) | `495fafb` | 10 | 6 | 3 | 0 | 0 | 1 | 6 |
| Rendered lifecycle (소스) | `495fafb` + 진단 | 22 | 21 | 1 | 0 | 0 | 0 | 21 |

- 점프 관련 기능 실패·관측 timeout은 수정 후 30회 중 0이다. 30회 통과가 간헐 문제의 완전한 제거를 증명하지는 않는다.
- 수정 전 표의 timeout에는 종료 crash가 섞여 있을 수 있다(그때는 두 답을 나눠 기록하지 않았다).
- 릴리스 10회의 기능 FAIL 3건은 §1.4가 2건, §1.5가 1건이다. Unknown 1건은 export 전 `--editor --quit` import
  프로세스의 `0xC0000005`(성공 marker 이전)다. Role D timeout은 0건이다.
- 첫 lifecycle·release 반복은 도구 결함(산출물 폴더 재사용, marker 지정 오류)과 실행 중 문서 수정으로 인한
  "source dirty" 때문에 전부 무효였다. 그 결과는 통과·실패 어느 쪽으로도 세지 않았고 도구를 고친 뒤 다시 돌렸다.

로그와 `results.json`: `build/validation/runtime-stabilization/{jump-after-fix,lifecycle,release}/`(로컬).

## 3. 세션 lifecycle 계약

`NetworkManager`의 상태는 `OFFLINE → HOSTING` / `OFFLINE → CONNECTING → CONNECTED` /
`OFFLINE → HOSTING_RESTORING → HOSTING`이고, 모든 종료는 `OFFLINE`으로 돌아온다.

| 동작 | 경로 | 보장 |
|---|---|---|
| Host 시작 | `host_game()` → `_reset_transport()` → `_open_host_transport()` → `_finalize_host_session()` | 이전 transport를 먼저 닫는다. 실패하면 다시 reset하고 오류를 반환한다 |
| Client 연결 | `join_game()` → `_reset_transport()` → `create_client` → `CONNECTING` | handshake·session snapshot·spawn/world 배정을 받기 전에는 `_session_entered`가 false다 |
| 연결 해제 | `leave_game()` / `_on_server_disconnected()` / `_on_connection_failed()` → `_finish_network_session(reason)` | 세션에 들어온 적이 있을 때만 `multiplayer_session_ended`를 한 번 낸다 |
| 세션 정리 | `_reset_transport_only()` | peer close, `OfflineMultiplayerPeer` 교체, `_local_peer_id = 1`, 수신 플래그·pending 초기화 |
| 상태 정리 | `GameSession.reset_to_offline_local_player()` | 참가자 registry·runtime(sequence 포함)·알림·원정을 버리고 로컬 `PlayerState`·Save·Profile은 유지 |
| 재시작 / Client→Host | 위 정리 뒤 `host_game()` | 같은 프로세스에서 가능. lifecycle E2E의 D가 join → 서버 종료 → menu → host를 실제로 수행한다 |
| 이전 callback 무효화 | `_transport_generation` | transport를 닫을 때마다 증가. 지연 callback은 캡처한 generation이 다르면 버린다 |
| 오류 | `last_error` + `Error` 반환 | 잘못된 port·player 수·미활성 identity는 transport를 건드리기 전에 거절한다 |

`leave_game()`은 `OFFLINE`에서 호출해도 안전하다(이미 닫힌 transport를 다시 reset할 뿐 `multiplayer_session_ended`를 내지 않는다).
`begin_host_restore()`만 `OFFLINE`이 아니면 `ERR_ALREADY_IN_USE`로 거절한다. Role D 실패를 조사하면서 이 경로에서
이전 세션 상태가 새 세션으로 넘어가는 사례는 찾지 못했고, headless lifecycle 10/10이 이를 뒷받침한다.

## 4. CI

`e043314`(중간 커밋): Python Map Editor 성공, Python Monster Editor 성공, Godot validation — `headless` 성공,
`windows-demo` 실패([run 45730419503](https://github.com/wolfy03/ReturnToCage/actions/runs/45730419503)).
`windows-demo`의 실패 지점은 release 빌드 전 단계인 "Disconnect menu input and session recovery E2E"이고,
`DISCONNECT RECOVERY PROBE PASS` 뒤 `process exit=3221225477`이다 — Functional PASS / Process
KNOWN_ENGINE_CRASH. 이 job은 여러 프로세스를 띄우는 단계를 연속으로 실행하므로 엔진 종료 crash가 있는 한
안정적으로 녹색이 될 수 없다. job의 실패 판정은 바꾸지 않았다.

### 통합 후보 `88251c5` 전체 검증 (로컬, 한 SHA)

36개 단계 중 35개 PASS, 1개 `Functional PASS / Process KNOWN_ENGINE_CRASH`.

| 묶음 | 결과 |
|---|---|
| `check_project.py` (7,020 assertions), release-boundary unittest | PASS |
| ENet E2E 20종 (local 2·3·host-disconnect, restart 3, worlds 2, world_runtime 2, forest 2, authority 2, protocol, disconnect, roster 2) | PASS |
| `test_session_recovery.py` (headless lifecycle) | 전 역할 `PROBE PASS` 뒤 A가 `0xC0000005`로 종료 — Known engine crash. 같은 검사의 10회 반복은 10/10 |
| Forest playtest | PASS_WITH_WARNINGS (스폰 캡슐 겹침, [known_issues.md](known_issues.md)) |
| Forest rendered probe | PASS |
| Map Editor pytest (184 passed, 3 skipped), V6 집중 테스트, Qt smoke | PASS |
| Scene / V4 / Forest V6 / Terrain 브리지, V6 Enemy 스폰 데이터 안전 + 10회 왕복 | PASS |
| Monster Editor pytest (569 passed, 3 skipped), Godot 계약 (205 checks, 3 not evaluated) | PASS |
| Map Editor OneDir EXE 빌드, 패키징 EXE 검증 | PASS |
| Windows release 빌드 + EXE 검증 (`--rendered`, 1회) | PASS |

이 문서 표를 추가한 커밋은 문서만 바꾼다. 위 결과는 `88251c5`의 것이며 그 뒤 코드·리소스 변경은 없다.
최종 커밋의 CI 결과는 이 브랜치의 보고에 적는다.

## 5. 다른 작업에 주는 영향

- **NetworkProtocol·Save:** 변경 없음(20 / v5).
- **Monster Editor:** `texture_filter` 호환성 메모만 추가했다([monster_editor_compatibility.md](monster_editor_compatibility.md)).
  예제·schema·코드는 건드리지 않았다. `network_player_component.gd`와 `field_platform.gd`는 예제의
  `source_binding` 대상이 아니다.
- **Map Editor:** `tools/map_bridge/scene_contract.gd`가 바뀌었으므로 EXE를 다시 빌드해야 배포본에 반영된다.
  브리지는 이제 프로젝트의 `FieldPlatform.rectangle_polygon()`을 호출하므로, 이 커밋 이전의 프로젝트 사본에는
  새 EXE를 쓸 수 없다.
- **사용자 제작 아트·지형:** 변경 없음. 스폰 위치·지형 데이터를 옮기지 않았다.

## 6. `windows-demo` 실패의 재분류 (2026-11-28, `feature/runtime-stability-input-snapshot`)

master `98fd8b3` 기준. 게임 런타임과 프로토콜은 바꾸지 않았다 — 고칠 런타임 결함을 확인하지 못했다. 바뀐 것은 검증
도구(`core/validation/session_recovery_probe.gd`, `tools/test_session_recovery.py`)와 단위 테스트뿐이다.

### 6.1 `input_authority` — 버프가 멈춘 것이 아니라 끝난 것

마지막 `A input_authority PASS` 뒤에 실패한 것은 probe가 아니라 제어기의 비교였다(`verify_input_isolation(third=True)`).
실패한 실행의 `steps.json`에서 두 표본(B의 권위 actor, B의 UI가 입력을 막고 있는 동안):

| | sequence | snapshot | hunger | thirst | quick_paws 남은 시간 |
|---|---|---|---|---|---|
| 이전 (104번째 단계) | 1329 | 1658 | 91.319 | 84.998 | 20.57 |
| 이후 (129번째 단계) | 1538 | 2186 | 88.152 | 80.246 | −1 (효과 없음) |

snapshot·허기·갈증은 전부 진행했다. 허기가 준 양(3.168)을 같은 실행의 다른 구간에서 잰 속도(0.12/s)로 나누면 두 표본
사이는 약 26.4초이고, 버프는 20.57초 남아 있었다. 즉 **버프는 약 6초 전에 정상 만료**됐다. 조건식
`0 < 이후 < 이전`은 "만료"를 "정지"로 읽었다. 로컬에서는 같은 구간이 2.7초라 드러나지 않는다.

수정(`ce0ea5f`):

- `blocked_tick_problem(before, after)`가 snapshot, 생존 수치, 버프를 따로 판정한다. 버프가 없어진 경우는 Host의
  **게임 시간**(physics tick 수 ÷ tick rate)으로 잰 경과가 남은 시간보다 길 때만 통과한다(정상 만료). 일찍 사라지거나,
  줄지 않거나, 다른 속도로 줄면 실패다(허용 오차 0.5초) — 이전보다 엄격하다. 생존 수치가 이미 최소값이면 "멈춤"이
  아니라 "이 구간으로는 알 수 없음"으로 보고한다.
- **시계는 벽시계가 아니다.** 처음에는 Host의 벽시계(`ticks_msec`)와 비교했고, 그 판정이 `536d950`의 CI에서 실패했다
  ([run 46112525461](https://github.com/wolfy03/ReturnToCage/actions/runs/46112525461)): "버프가 22.19초 동안 16.70초
  줄었다". 같은 표본의 physics tick은 1002개(60Hz에서 16.70초)였다 — 버프는 게임 시간과 **정확히** 같이 갔다. 엔진은
  긴 프레임 하나가 진행시킬 수 있는 시간을 제한하므로(`max_physics_steps_per_frame`), 굶는 장비에서는 게임 시간이
  벽시계보다 느리다(이 실행에서 75%). 버프·생존·물리가 모두 같은 시간으로 가므로 게임 안에서는 일관된다. 이것은
  판정의 오류였고, 동시에 그 runner가 얼마나 느린지를 처음으로 잰 수치다: 0.6초짜리 이동이나 1초 안의 관측을 벽시계로
  기다리는 검사는 이 장비에서 게임 시간 기준으로 그만큼 짧아진다.
- 버프 fixture를 비교할 표본 바로 앞에서 건다(`input_effect`). 그 사이 단계가 얼마나 걸리는지에 기대지 않는다.
- 표본에 peer, player id, actor instance id, world id·revision, physics tick, Host 시계, 차단 상태
  (`host_ui_blocked`, `controls_locked`), 효과의 존재·지속 시간, 생존 수치의 최소값 여부를 더했다. 두 표본이 같은
  actor·같은 world의 것이 아니면 비교하지 않는다. 결과는 `tick_checks.json`에 남는다.
- `tools/tests/test_lifecycle_tick_check.py`: 위 두 CI 표본(옛 조건의 실패, 벽시계와 게임 시간의 차이)을 그대로
  쓰고(13개 경우), 정지·조기 소멸·속도 이상·physics 정지는 여전히 실패임을 확인한다.

### 6.2 제어된 재현 (`--inject`)

| 주입 | 무엇을 흉내 내는가 | 결과 |
|---|---|---|
| `buff-delay=62` | 차단 구간이 버프(60초)보다 길다 | 경과 64.6초, 버프 59.79 → 없음, 판정 통과. 359단계 전부 PASS (그 실행은 끝에서 D가 `PROBE PASS` 뒤 `0xC0000005` — 엔진 종료 crash) |
| `stall-observer=1500` (rendered) | 관찰 프로세스가 1.5초 동안 프레임을 못 돈다 | `d30baab`와 같은 실패: `observed=["idle/GROUND/facing=1", "idle/GROUND/facing=-1"]`, `motion=true run=false`, `max_frame_gap_msec=1515` |
| `hold-result=4` | 결과 파일이 4초 동안 열려 있다 | `publication failed after 290 attempts in 3000 ms` — `43ea113`과 같은 메시지 |

둘째와 셋째는 "그런 일이 있으면 그 모양이 된다"를 보일 뿐, CI에서 실제로 그랬다는 증거가 아니다. 그래서 판정은
바꾸지 않았다: 달리기 관측 조건도, 게시 제한 3초도 그대로다. 달라진 것은 기록(관찰자의 프레임 수와 최대 간격, 게시
시도 횟수)과, 게시 재시도가 프레임 수가 아니라 시계에 맞춰진다는 점이다(한 프레임이 몇 초인 장면 전환 중에도 3초를
다 쓴다).

### 6.3 `slot_ui`

12개 조건이 한 메시지였으므로 단계마다 이름을 붙였다. 로컬 rendered 27회 중 2회 재발했고 둘 다 같은 자리다:

```text
stage=bag window open (visible=true) and its consumable tab clickable
click=before: dragging=false hovered=.../GameHUD/.../@HBoxContainer@21 ... disabled=false visible=true
      after:  dragging=false hovered=.../InventoryWindow/Content/Tabs/@Button@67 ... received=false
```

probe가 만든 mouse motion·press·release가 탭 버튼의 `pressed`가 되지 않았다. 슬롯 요청을 보내기 **전**이므로 owner
snapshot과 result의 순서, 복제와는 무관하다(Host는 같은 reliable 채널로 snapshot을 result보다 먼저 보낸다 —
`PlayerItemReplicationService._execute_slot`). 합성 입력 쪽 문제로 분류하되 기전은 확인하지 못했고, 재시도로 덮지 않았다.
`0513b42`의 실패가 같은 것이었는지는 그 실행의 기록으로는 알 수 없다.

### 6.4 UI 입력 차단 범위 — 기존 lifecycle이 보는 것

`verify_input_isolation`(2인·3인 각각)이 실제 키 입력으로 본다. 새 검사를 더하지는 않았다.

| 항목 | 어디서 |
|---|---|
| 차단: 이동 | Host: 장비창을 연 채 왼쪽 키 → 권위 축 0·정지. Client: 가방을 열면 누르고 있던 오른쪽 키가 0이 됨 |
| 차단: 점프·공격·회피 | `input_blocked_edges` + 권위 쪽 jump/attack/dodge 횟수 불변 |
| 키를 누른 채 UI를 열고 닫기 | 누른 채 열기(위), ESC로 닫은 뒤 입력 재개, 세션을 나갔다 들어온 뒤 누르고 있던 키(`held_right`) |
| 유지: 다른 플레이어 조작 | A가 막힌 동안 B·D 이동 |
| 유지: 권위 물리, snapshot | 막힌 플레이어의 snapshot sequence 증가 |
| 유지: 생존 수치, 버프 시간 | `blocked_tick_problem` (§6.1) |
| 유지: Enemy AI | `input_world_tick`: Host UI가 막힌 동안 Sewer 적의 이동과 복제 |
| 유지: 네트워크 메시지 | 막힌 owner의 장착(`item_ui`), 창고 왕복(`input_storage`) |

Host UI와 Client UI는 따로 본다(A의 장비창·ESC, B의 가방·장비창·ESC). 보지 않는 것: 메뉴(ESC) 상태에서의 버프 시간,
막힌 Client에서의 Enemy AI.

### 6.5 Snapshot·Slot UI 경계 — 이번에 한 것과 하지 않은 것

메시지 순서를 제어하는 새 테스트는 만들지 않았다. 지연 주입(§6.2)이 전부다. 오래된 snapshot의 거절
(`snapshots_stale`), world revision 불일치, sequence 초기화는 기존 unit test와 lifecycle의 `slot_rpc reject=...` /
`slot_check`(중도 참가·지역 이동·재접속 뒤)가 본다. 이번 분석에서 그 경로의 결함은 찾지 못했다.

### 6.6 반복 검증

Windows 11, Godot 4.7.2-stable, 같은 PC, 순차 실행, 실행마다 새 프로세스. 성공할 때까지 돌린 것이 아니라 정한 횟수를
전부 적는다.

| 검사 | commit | 실행 | 완전 PASS | 기능 FAIL | Known engine crash | Unknown native crash |
|---|---|---|---|---|---|---|
| Headless lifecycle (`repeat_stability --case lifecycle`) | `ce0ea5f` | 10 | 10 | 0 | 0 | 0 |
| Rendered lifecycle (소스) | `ce0ea5f` | 10 | 9 | 1 (`slot_ui`, §6.3) | 0 | 0 |
| Rendered lifecycle (소스) | `508f529` | 15 | 14 | 0 | 1 (전 역할 `PROBE PASS` 뒤 B 종료) | 0 |
| Rendered lifecycle (소스), 진단 추가 뒤 확인 | 작업 트리 | 1 | 0 | 1 (`slot_ui`, §6.3) | 0 | 0 |
| Headless lifecycle, 진단 추가 뒤 확인 | 작업 트리 | 1 | 1 | 0 | 0 | 0 |
| ENet world runtime 2인 / 3인 | `ce0ea5f` | 3 / 3 | 3 / 3 | 0 | 0 | 0 |
| Local multiplayer probe 2인 / 3인 | `ce0ea5f` | 3 / 3 | 3 / 3 | 0 | 0 | 0 |
| Disconnect recovery | `ce0ea5f` | 3 | 3 | 0 | 0 | 0 |
| Windows release 빌드 + EXE 검증 (`--rendered`) | `508f529` | 3 | 1 | 1 (D의 입력, 아래) | 0 | 1 (`editor-exe-client`) |

- 수정한 판정(버프)에 의한 실패는 수정 뒤 39회의 lifecycle 실행에서 0이다. 수정 전의 실패는 로컬에서 자연 발생하지
  않으므로(구간이 2.7초) CI의 실제 표본과 `buff-delay` 주입으로 재현했다.
- 릴리스 3회 중 기능 실패 1건은 새 증상이다: D가 오른쪽 키를 눌렀는데 Host의 D actor가 10초 동안 움직이지 않았다
  (`axes=(0,0)`, 명령은 도착). **원인 미확정**이고 실제 기능 실패일 수 있다 — [known_issues.md](known_issues.md).
- 릴리스 EXE 반복은 3회뿐이다. 10회를 채우지 않았다.

로그: 로컬 scratch 폴더(커밋하지 않음). CI 결과는 이 브랜치의 보고에 적는다.

## 7. RUNTIME-STABILITY STEP 2 (2026-11-28, `feature/runtime-stability-step2`, master `709356e` 기준)

게임 Runtime의 동작과 네트워크 프로토콜(20), Save(5)는 바뀌지 않았다. 바뀐 것은 검증 fixture, 검증 전용 seam 하나,
CI 구조다. 아래의 "확정"은 재현과 기록으로 확인한 것이고, 기록이 없는 과거 실행에 대해서는 그렇게 적었다.

### 7.1 `709356e`의 `kill` 실패 — 전체 polling 중단이 ENet 연결을 끊는다 (확정)

`item_ui(hold_response)` / `delay_response`는 "아이템 응답이 늦는 상황"을 만들려고 `SceneTree.multiplayer_poll = false`를
썼다. 이 설정은 응답 하나가 아니라 **ENet 자체**를 멈춘다: 보내지도, 받지도, 상대의 reliable packet에 ack를 돌려주지도
않는다.

진단을 먼저 넣고(`network.hold`, `network.events` — 보류 시작·종료의 벽시계/게임 시간/physics tick/프레임 수/최대 프레임
간격, ENet 상태·RTT, peer·player·world revision·아이템 sequence, Host의 `peer_left`와 actor 제거 시각, 세션 종료 사유)
보류 시간을 제어해(`--inject hold-item=<초>`) 기존 방식을 돌렸다(headless, 에디터 바이너리, 로컬):

| 보류(주입) | B가 polling을 멈춘 실제 시간 | 결과 |
|---|---|---|
| 3.0 s | 3.4 s | PASS |
| 4.5 s | 4.9 s | PASS |
| 5.5 s | 5.9 s | PASS |
| 8.0 s | (재개 전에 끊김) | **FAIL** — Role D `kill`, `missing lethal damage target` (CI와 같은 문구) |

8초 실행의 기록: B의 `hold_begin` 918.333 → Host D의 `peer_left`(B) 923.457 — **5.12초 뒤**. 그 사이 B에는
`session_ended`가 없다(polling을 하지 않으니 끊긴 줄도 모른다). 보류 시작 시점의 B는 `enet_state=CONNECTED`, RTT 6–13 ms.

- **ENet timeout인가, 명시적 종료인가.** Host가 peer를 스스로 끊는 코드는 handshake 거절 경로
  (`_disconnect_rejected_peer`) 하나뿐이고, B는 한참 전에 handshake를 마친 peer다. B 쪽의 `leave_game`도 불리지 않았다
  (`manual_leave` 기록 없음). 남는 것은 전송 계층이다: `NetworkManager`는 ENet timeout을 설정하지 않으므로 엔진
  기본값(limit 32, minimum 5000 ms, maximum 30000 ms)이 적용되고, Host가 보낸 reliable packet(ping 포함)이 ack 없이
  5초를 넘기면 peer를 끊는다. 관측된 5.12초와 "5.9초는 통과, 8초는 실패"가 이것과 맞는다(기준 시각은 polling을 멈춘
  때가 아니라 Host의 첫 미확인 packet이 나간 때라서 5초보다 조금 뒤다).
- **CI 실행(46142693035).** 같은 문구, 같은 순서(`[NET] Disconnected peer` → `kill` 실패)다. 그 실행의 B는 27.4초 동안
  190프레임(약 7 fps)을 그렸고 `item_ui` 한 단계가 27–48초 걸렸다. 보류가 5초를 넘기에 충분하다. 다만 그 실행에는
  보류 시간 기록이 없다(진단이 없던 때다). 기전은 재현으로 확정했고, 그 실행이 그 기전이었다는 것은 정황이다.
- timeout을 늘려 피하지 않았다. `set_timeout`을 건드리지 않았다.

기존 방식에는 또 하나의 문제가 있었다: polling이 꺼져 있으면 **요청도 나가지 않는다.** 즉 그 테스트가 본 것은
"응답이 늦게 온 상황"이 아니라 "요청이 늦게 나간 상황"이었다.

### 7.2 대체: 도착한 응답의 적용만 보류한다

`PlayerItemReplicationService`에 검증 전용 inbound hold를 넣었다.

- hold가 열려 있으면 Host가 보낸 owner 메시지(`item_snapshot`, `command_result`, `slot_result`)는 도착한 자리에서
  **도착 순서대로** 대기한다. 그 밖의 모든 것 — ENet polling, 연결 유지, 다른 플레이어의 snapshot, 서버 물리·전투,
  월드 전환·사망·부활 메시지 — 은 평소대로 처리된다.
- `release_inbound_for_validation()`이 대기 중인 메시지를 오래된 것부터 적용한다. 다른 세션이나 다른 연결(local peer id)에서
  받은 것은 적용하지 않고 버린다.
- **세션이 끝나면 hold는 닫히고 대기 중인 메시지는 버려진다**(`multiplayer_session_ended`). 새 세션으로 넘어가지 않는다.
- **열 수 있는 것은 프로세스 안의 코드뿐이다.** 어떤 네트워크 메시지도 hold를 열지 못하고(RPC가 없다), debug build이거나
  `--export-validation=` 인자로 시작한 실행이 아니면 거절한다 — 일반 릴리스 세션에서는 켜지지 않는다. 릴리스 EXE 검증은
  그 인자로 시작하므로 쓸 수 있다. 프로토콜에 테스트 전용 패킷은 추가하지 않았다.

**응답 보류와 적용 보류의 차이.** Host가 응답을 늦게 보내게 하면 Host 쪽에 테스트 코드와 테스트 패킷이 필요하고 서버
시뮬레이션의 순서가 바뀐다. 클라이언트에서 적용을 보류하면 Host는 실제와 똑같이 즉시 처리·응답하고, 클라이언트가 그
응답을 늦게 본다 — 느린 네트워크에서 실제로 일어나는 일과 같은 모양이고 변경 범위가 수신 함수 세 개다. 이쪽을 골랐다.
이제 요청은 즉시 Host에 도착해 실행되고, **응답이 손에 들어온 것을 확인한 뒤** "아직 pending"을 단언한다
(이전에는 응답이 아직 오지 않았을 뿐이었다).

세 시나리오와 유지·추가한 검증:

| 시나리오 | 유지한 기대 | 추가로 확인하는 것 |
|---|---|---|
| 응답 대기 중 지역 이동 (`hold` → `enter`) | 중복 전송 없음, pending UI 유지, 재개 뒤 잠금 해제 | 새 단계: **월드 revision이 바뀐 뒤에** 놓은 응답이 정확히 한 번 반영된다(`late_item_reply`, 열매 수 −1) |
| 응답 대기 중 수동 연결 해제 | 메뉴가 깨끗해짐(pending 없음) | hold가 닫히고 보류 메시지가 버려졌는지(`discarded_at_session_end`). 보류 메시지가 남아 있으면 메뉴 정리 판정이 실패한다 |
| 응답 대기 중 사망·actor 교체 | 재개 뒤 pending 해제, 표현 actor 교체 | Host는 사망 전에 요청을 실행했고, 클라이언트는 actor가 바뀐 뒤 그 응답을 적용한다 |
| `delay_response` (장착) | 잠금, 탭 전환 중에도 pending, 해제 뒤 결과 반영 | 응답 도착 확인 |

검사 실패·예외 시에는 probe가 hold를 버리고 닫는다(`_fail`). 단위 테스트 `tests/unit/test_item_inbound_hold.gd`:
허용 조건(일반 릴리스 거절), 도착 순서 유지, 다수 메시지와 뒤바뀐 도착 순서(12개), 세션 종료 시 폐기, 다른 세션·다른
연결의 메시지 폐기, 폐기 뒤 정상 동작.

수정 후(headless): 보류 0초 PASS, **12초 보류 PASS** — 네 번의 보류가 각각 12.35–12.40초였고 끝날 때 ENet 상태는
CONNECTED, 연결 해제 시나리오는 `discarded=1`이었다.

### 7.3 D의 이동 입력 — 앱이 포커스를 잃으면 엔진이 누른 키를 놓는다

기존 표본(로컬 릴리스 EXE 3회 중 1회): D가 오른쪽 키를 눌렀는데 Host의 D actor가 `axes=(0,0)`, `x=180.36`(시작 180.0),
sequence는 계속 증가.

입력 경로를 단계별로 기록하게 했다. 식별자는 move sequence다(클라이언트가 붙이고 Host가 그대로 받는다).

| 단계 | 기록 (`input_trace`, 프로세스별) |
|---|---|
| 1–3 키 이벤트 생성·전달·action 상태 | `action_pressed` / `action_released` — 누가 했는지(`by`: probe의 키 이벤트 id 또는 `not the probe`) |
| 4 `LocalInputContext` 차단 | 각 이벤트의 `gameplay_blocked`, 결과의 `local_input` |
| 5–6 이동 벡터, 송신 직전 데이터 | `sent_axis` — 축 값과 그 값이 시작된 `move_sequence` |
| 7–9 Host 수신·검증·권위 actor 적용 | Host의 `received_axis` — 축 값과 `move_sequence`(`_last_received_sequence`), `controls_locked` |
| 10–12 물리·snapshot·replica | 기존 `input_sample`(위치·속도·snapshot sequence)과 `assert_motion`의 관찰 기록 |
| 창·앱 상태 | `application_focus_out/in`, `window_focus_out/in`, `window_mouse_enter/exit` |

실패하면 제어기가 살아 있는 역할에 한 번 더 물어 실패 순간까지의 trace를 받고(`reports_after_failure`),
`input_verdict()`가 분류한다: 포커스 변화 뒤 probe의 key-up 없이 action이 풀렸으면 `FIXTURE_FAIL`, 키가 눌린 채로
축이 전송됐는데 Host에서 움직이지 않았으면 `FUNCTIONAL_FAIL`, trace가 보여주지 못하면 `UNKNOWN`.

**재현.** `--inject focus-out=1`은 D가 키를 누른 직후 엔진이 "다른 앱이 foreground를 가져갔다"고 통지받는 것과 같은 알림
(`NOTIFICATION_APPLICATION_FOCUS_OUT`)을 보낸다. 결과는 기존 표본과 같은 모양이다: Host 표본 `axes=(0,0)`,
`x=182.92`(시작 180.0), sequence 증가, `velocity=0`. D의 trace: press 71.069 → `sent_axis 1.0`(seq 82) →
`application_focus_out` 71.108 → `action_released`(by `not the probe`) 71.117 → `sent_axis 0.0`(seq 85).
엔진(`SceneTree`)은 앱 포커스 상실 때 눌린 키와 action을 전부 놓는다. 이것은 엔진의 정상 동작이고 실제 키보드에서도
같다(§7.4).

**자연 발생하는 포커스 상실.** 같은 trace에서, 다른 게임 프로세스가 **새로 뜰 때** 먼저 떠 있던 프로세스가
`application_focus_out`을 받는 것이 보인다(D가 뜰 때 B). lifecycle 순서에서 키를 누른 채 다른 프로세스를 띄우는 곳은
없다. 그 뒤의 포커스 변화는 바깥에서 온다(같은 데스크톱의 다른 창).

**기존 표본의 원인.** 그 실행에는 trace가 없었다. 모양(잠깐 움직였다가 축 0, 명령은 계속 도착, 잠금 없음)은 포커스
상실과 일치하고, 사람이 쓰는 데스크톱에서 돈 실행이었다. **가장 유력한 원인이지만 그 실행에 대해서는 확정이 아니다.**
이번 변경 뒤로는 같은 일이 생기면 실패 기록이 스스로 답한다. Host가 정상 축을 버린 흔적(클라이언트는 1을 보냈는데
Host가 0을 받음)은 어떤 실행에서도 관측되지 않았다.

### 7.4 실제 OS 입력과 합성 입력 (`tools/test_os_input.py`)

probe의 입력은 엔진 안에서 시작한다(`Input.parse_input_event`, `Viewport.push_input`). 같은 것을 Windows 입력 큐
(`SendInput`)로 밖에서 보내 비교한다. 게임 창이 foreground가 아니면 아무것도 보내지 않고 `NOT_EVALUATED`(exit 3)로 끝난다.

1. 실제 D 키 → actor가 움직인다(action을 누른 것은 probe가 아니다).
2. 키가 물리적으로 눌린 채 foreground를 다른 창으로 옮긴다 → 엔진이 action을 놓고 actor가 멈춘다.
3. 키가 눌린 채 foreground가 돌아온다 → 저절로 다시 움직이지 않는다.
4. 실제 마우스 클릭 → 가방 탭이 바뀐다.

결과는 §7.11.

### 7.5 `slot_ui` 합성 클릭 — 실제 마우스 커서가 끼어든다 (확정)

진단에 창 이벤트와 클릭 전후의 hover를 넣은 뒤, 느린 프레임 조건(`--inject max-fps=6`)의 rendered 실행에서 자연 발생한
실패를 기록으로 잡았다: 클릭 전 hover가 probe가 보낸 곳이 아니라 HUD의 다른 컨테이너(데스크톱의 **실제 커서**가 있던
곳)였고, press와 release 사이에 `window_mouse_exit` → `window_mouse_enter`가 들어왔으며, 끝난 뒤 hover는 버튼이 아니라
그 부모였다(`received=false`). 게임 창 셋은 같은 자리(320,156, 1280×720)에 겹쳐 뜨고 화면 가운데의 실제 커서는 그 안에
있다. 창이 뜨거나 가려지거나 프레임이 길어질 때 OS는 커서 아래의 창에 실제 마우스 이벤트를 보내고, 그것이 합성 press와
release 사이에 끼면 버튼은 눌림을 취소한다. 프레임이 느릴수록 press와 release 사이가 길어 잘 걸린다 — CI의 약 7 fps와
맞는다.

- 실제 마우스를 받는 기존 상태(`real-mouse=1`) + `max-fps=6`: 2회 중 2회 실패(자연 발생, 서로 다른 클릭).
- **수정**: probe 실행에서는 게임 창이 실제 마우스를 뒤의 창으로 통과시킨다(`Window.mouse_passthrough`,
  `--real-mouse`를 주면 끈다). 합성 이벤트는 전과 같은 GUI 경로(`Viewport.push_input`)를 탄다 — `pressed` 직접 호출이나
  내부 함수 호출로 우회하지 않는다.
- 수정 후 `real-cursor=1`(실제 커서를 A의 창 안팎으로 242번 움직임) + `max-fps=6`: PASS, 세 프로세스의 trace에
  `window_mouse_*` 이벤트 0건.
- `_click`은 이제 포인터를 먼저 보내고, 컨트롤의 사각형이 멈추고 viewport가 그 컨트롤(또는 자식)을 hover로 보고할 때까지
  (최대 30프레임) 기다린 뒤 누른다. 닿지 못하면 클릭을 보내지 않고 그 사실을 보고한다.
- 창 포커스 상실도 press와 release 사이에 오면 클릭을 취소한다: 새로 뜬 릴리스 EXE 60개 중 1개에서, 시작 4초 뒤에
  자연 발생했다(컨트롤은 press를 봤고 release는 못 봤으며 그 사이에 `window_focus_out`). 그래서 press와 release를
  **같은 프레임에** 보낸다 — 그 사이에 창이 통지받을 틈이 없다. 컨트롤은 여전히 viewport를 통해 실제 press와
  release를 받는다. `click-interrupt=1`은 예전 간격으로 그 실패를 재현한다(`FIXTURE_FAIL`로 분류).
  드래그(`slot_ui`의 이동)는 여러 프레임에 걸칠 수밖에 없어 같은 노출이 남는다.

`0513b42`의 CI 실패는 그 실행의 기록으로는 여전히 식별할 수 없다. 로컬 재발과 이번에 잡은 실패는 이 두 기전이다.
수정 뒤 새 릴리스 EXE 프로세스 30개의 첫 GUI 단계(New Game, 아이템 창, 슬롯 드래그)는 30/30 통과했다.

### 7.6 `assert_motion`

판정은 그대로다(이동 거리와 run 애니메이션 둘 다). 관찰 준비와 이동 시작의 동기화를 검토했다:

- "모든 관찰자가 볼 때까지 키를 누르고 있기"를 구현해 돌려 보았고 **버렸다.** 관찰자가 1.5초 멈춘 동안 mover가
  정착지 바닥(x −50…1450, 벽 없음)의 왼쪽 끝을 지나 떨어졌고, 관찰자는 run이 아니라 fall을 봤다. 이동 시간을 늘리는
  방식은 이 월드에서 안전하지 않다.
- 그래서 0.6초 이동을 유지하고, 재현 시나리오(`stall-observer`)도 그대로 둔다. 관찰자가 0.6초보다 긴 프레임 공백을
  기록했으면(`max_frame_gap_msec`) 그 실패는 `FIXTURE_FAIL`(관찰 수단의 실패)로, 프레임이 있었는데 run을 못 봤으면
  `FUNCTIONAL_FAIL`로 분류한다.
- 부수 관찰: 정착지 왼쪽 끝에는 벽도 낙사 처리도 없어 actor가 끝없이 떨어진다(`y=58022`). 기존 임시 지형의 성질이고
  이번 범위(기존 게임플레이 유지)가 아니라서 고치지 않았다. [known_issues.md](known_issues.md)에 적었다.

### 7.7 결과 파일 게시

3초 제한은 그대로다. 실패하면 probe가 `result.json.publication_failure.json`에 rename의 Godot 오류 코드, 임시 파일의 존재와
크기, 대상 파일을 읽기/읽기-쓰기로 열 수 있는지, 재시도 횟수, 실제 경과 시간을 남기고, 제어기가 `failure.json`의
`publication`에 OS 쪽(파일 존재·크기·JSON 유효성·`winerror`)을 남긴다. 부분 JSON이나 이전 sequence의 결과는 여전히
결과로 인정하지 않는다(`sequence`와 `status`가 맞아야 한다). 이 기록이 CI에서 실패의 모양을 드러냈고
게시 방식 자체를 바꿨다(§7.9 d).

### 7.8 CI 구조

하나였던 `windows-demo` job(20분)을 빌드 1개와 독립 검증 4개, 게시 1개로 나눴다 — 표와 규칙은
[windows_demo.md](windows_demo.md). 검증 범위는 줄지 않았다: content parity, Editor/EXE ENet 3쌍(headless·rendered),
EXE lifecycle(headless·rendered), Inventory GUI, Disconnect recovery, Roster 2/3인이 전부 남아 있고, 게시 단계가
"이 바이너리·이 commit에 대한 여섯 검증(headless·rendered × content·enet·lifecycle)이 모두 통과했는가"를 다시 확인한다.
각 검증 명령은 `tools/run_validation_step.py`로 싸여 job 제한보다 짧은 자체 제한을 갖고, 끝나든 죽든
`<step>.evidence.json`(종료 코드, commit, Godot 버전, EXE SHA-256)과 controller log를 남긴다. 실패한 job의
`build/validation` 전체가 업로드된다. `continue-on-error`는 쓰지 않는다.

`windows-stability.yml`은 push CI와 별개의 반복 검증이다: EXE를 한 번 빌드하고 rendered lifecycle을 독립 runner
N개(기본 10)에서 한 번씩 돌린 뒤 결과를 분류별로 센다. 결과가 없는 run은 `NOT_EVALUATED`로 세어 실패로 본다.

### 7.9 CI에서 처음 드러난 것 넷

새 구조를 CI에 올린 뒤 세 번 고쳤다. 실패한 실행도 그대로 적는다.

**(a) 단계 기록을 매번 통째로 다시 썼다 — 실행이 12–22분으로 늘었다.** 제어기는 단계가 끝날 때마다 `steps.json`
전체(모든 단계의 결과)를 다시 썼다. 진단을 넣으면서 결과 하나가 4–9 KB에서 26–33 KB가 됐고, 350단계 실행의 끝에서는
매 단계 8 MB를 쓰게 됐다. `80970d4`의 독립 runner 10회([run 46149673342](https://github.com/wolfy03/ReturnToCage/actions/runs/46149673342))는
이렇게 끝났다:

| 결과 | 횟수 | 내용 |
|---|---|---|
| PASS | 0 | |
| TIMEOUT | 8 | 한 역할이 300초 동안 명령을 못 받음(`idle timeout`) 6건, 그 여파의 roster 불일치 1건, 실행 전체가 30분 제한을 넘김 1건. 실행 하나가 12–30분 |
| FIXTURE_FAIL | 1 | 결과 파일 게시 실패 |
| FUNCTIONAL_FAIL | 1 | `slot_check`(22분 걸린 실행). 원인 미확인 — 아래 |

같은 push의 `windows-exe-lifecycle-rendered`도 20분 뒤 `join failed`로 실패했다. 단계마다 한 줄을 `steps.jsonl`에
덧붙이고 `steps.json`은 20단계마다, 그리고 끝에서(성공·실패 모두) 쓰도록 고친 뒤(`0d1ee46`) 같은 워크플로는
**10회 전부 PASS**, 실행 하나가 3–7분이었다([run 46151824784](https://github.com/wolfy03/ReturnToCage/actions/runs/46151824784)).
runner 자체는 여전히 느리다(가려진 창은 약 7 fps, 게임 시간은 벽시계의 약 75%).

22분짜리 실행의 `slot_check` 실패는 그 뒤로 재발하지 않았다. 그 실행에서 B의 갈증은 150초 시점에 79였고 초당 약
0.14씩 줄고 있었으므로 실행 중간에 0에 닿았을 것이다(탈수 피해 → 사망 → 소지품 변화). 다만 그 실행의 기록에는
사망 여부가 없어 **확인하지 못했다.** lifecycle은 한 세션이 10분 넘게 이어지는 상황을 전제로 만들어지지 않았다.

**(b) 월드에 들어간 직후의 이동.** `0d1ee46`의 Linux `headless`가 `assert_motion`에서 실패했다: 관찰 기록이
`fall/AIR → idle/GROUND`, 관찰자의 최대 프레임 공백 8 ms. 월드에 막 들어간 actor는 바닥으로 떨어지는 중이고, 그동안
0.6초 눌린 키는 fall 애니메이션으로 옆으로 움직일 뿐 run이 아니다. 지금까지는 그 앞 단계들이 충분히 느려서 actor가
먼저 착지했다 — (a)를 고치자 드러났다. mover가 **바닥에 선 뒤에** 키를 누르도록 했다(`cc444a9`). 관찰자가 봐야 하는
것은 그대로다.

**(c) 나뉜 job의 import.** 하나였던 job에서는 빌드가 import를 겸했다. 나눈 뒤 에디터 바이너리를 쓰는 두 job
(`windows-exe-content-enet`, `windows-editor-e2e`)이 import 없는 checkout에서 시작해 모든 단계가 실패했다(`80970d4`).
두 job에 import 단계를 넣었다.

**(d) 결과 파일을 덮어쓰지 않는다.** `cc444a9`의 독립 runner 10회 중 2회가 게시 실패였고, 이번에는 기록이 남았다:
3초 동안 283–288번의 rename이 전부 실패했는데(Godot 오류 `FAILED`), 그 순간 임시 파일과 대상 파일은 둘 다 완전한
JSON이었고 probe 자신이 읽기·읽기쓰기로 열 수 있었다. 실패한 것은 **기존 `result.json`을 교체하는 동작**뿐이다 —
다른 프로세스가 그 파일을 읽고 있으면 교체할 수 없다. 3초 제한은 그대로 두고 프로토콜을 바꿨다: 결과는
`result.<sequence>.<status>.json`이라는 새 이름으로 게시되고 어떤 파일도 교체하지 않는다. 제어기는 자기가 기다리는
sequence와 status의 파일만 결과로 읽으므로 부분 JSON이나 이전 결과를 결과로 받아들일 길이 없다. `result.json`은
사람과 artifact를 위한 최신 사본으로 남는다(아무도 기다리지 않는다). `result.json`을 4초 동안 열어 두는 주입
(`hold-result=4`)은 전에는 "290번 시도 뒤 게시 실패"였고 지금은 통과한다. 이후 CI 30회에서 게시 실패는 없다.

### 7.10 남은 것 — 원인을 확정하지 못한 실패

최종 구조에서 관측됐고 재현하지 못한 실패다. 서로 같은 원인이라고 가정하지 않는다.

| 실패 | 관측 | 기록이 말하는 것 | 분류 | 상태 |
|---|---|---|---|---|
| "정지" 확인 뒤 actor가 움직임 (`input_authority`, `axis=0`) | 로컬 릴리스 EXE `cc444a9` 10회 중 1회(dodge 직후), CI `bb375d6` 10회 중 1회 | Host의 actor가 IDLE·접지·속도 0으로 판정된 뒤 0.1초 안에 x가 달라졌다. CI 표본: 29 ms(physics 3 tick) 사이 −0.32 px, 앞뒤 표본 모두 속도 0·IDLE·GROUND·dodge 아님 | `FUNCTIONAL_FAIL` (fixture 탓이라는 근거 없음) | **미확정.** 릴리스 EXE에서 공격+dodge 200쌍, 정지 확인 360회를 돌려 재현하지 못했다. 두 가설을 시험해 기각했다: 정착지 주민 NPC가 경로 위의 플레이어를 민다(경로 위 두 자리에 45초씩), 겹친 플레이어 body가 서로 밀어낸다(6 px 간격). 이후로는 정지로 판정한 표본, 0.1초 뒤 표본, 같은 월드의 다른 플레이어 위치가 남는다 |
| 점프가 Host에서 일어나지 않음 (`input_authority`, `jump=1`) | CI `cc444a9` 10회 중 1회 | 클라이언트가 점프 키를 눌렀지만 Host의 jump 횟수가 그대로였다. 그 runner의 클라이언트는 7–15 fps | `FUNCTIONAL_FAIL` | **미확정.** 점프 flag는 unreliable 이동 명령에 0.15초 동안 실린다 — 7 fps에서는 packet 1–2개다. 전달되지 않았는지, 전달됐는데 Host가 받아들이지 않았는지 그 실행의 기록으로는 가를 수 없다. 이후로는 Host가 받은 jump flag 수가 남는다. 전달 손실로 확인되면 재전송 구간을 packet 수로도 보장하는 것이 최소 수정 후보다(wire 형식 불변). **근거 없이 고치지 않았다** |
| 관찰자가 run을 못 봄 — 프레임은 있었다 (`assert_motion`) | CI `cc444a9`·`d47098d`·`bb375d6` 각 10회 중 1회, **로컬 릴리스 EXE `727b152` 10회 중 2회** | 관찰자의 최대 프레임 공백은 39–350 ms였다(굶지 않았다). 적용한 snapshot 중 수평 속도를 실은 것이 **0개**였다: 한 번은 11.5초에 14개만 적용(와야 할 것은 약 230개), 한 번은 204개를 적용했는데 전부 속도 0 | 뒤 두 건은 `FIXTURE_FAIL`("움직이는 snapshot이 관찰자에 없었다"), 첫 건은 진단이 없던 때라 `FUNCTIONAL_FAIL` | **미확정.** "느리고 불규칙한 Host에서 ENet의 packet throttle이 unreliable packet을 버린다"는 가설을 CI runner에서 직접 쟀다(`--unreliable-delivery`, runner 6대): throttle은 거의 항상 최대(32, 한 번 26)였고 전달률은 85–100%였다 — **가설을 지지하지 않는다.** 로컬 2회는 같은 자리다: Sewer에서 B가 0.6초 움직였고, Host A는 B의 run을 봤는데(A의 `assert_motion` 통과) B 자신의 표현 actor는 관찰 구간 약 11초 동안 snapshot 187개를 적용하고도 속도가 실린 것은 하나도 받지 못했다(프레임 공백 23 ms, Host 쪽 ENet throttle 32·손실 0). 즉 Host는 움직이는 snapshot을 만들었고, 움직이는 동안의 것만 B에 적용되지 않았다. **어디서 빠졌는지는 아직 모른다** — 전송, 월드 revision 검사, snapshot 유효성 검사 가운데 하나다. 이제 로컬에서 10회에 2회꼴로 재현되므로 다음 작업의 첫 대상이다 |
| `editor-exe-client exit=0xC0000005` | 이전 기록(`508f529`) | 성공 marker 이전 | Unknown native crash | 재발 없음, 미해결 |

분류 이름에 대해: 뒤 두 건의 `FIXTURE_FAIL`은 "presenter가 보여줄 것이 없었다"는 뜻이지 게임에 문제가 없다는 뜻이
아니다. 움직이는 snapshot이 왜 없었는지가 답해지기 전에는 Runtime 쪽 원인을 배제할 수 없다.

`0513b42`(`slot_ui`), `d30baab`(`assert_motion`), `43ea113`(게시 실패), 로컬 릴리스 EXE의 "D 입력"의 그 실행들은 기록이
없어 그 실행에 대해서는 끝내 확정할 수 없다. 같은 모양을 만드는 기전은 각각 확인했고(§7.3, §7.5, §7.6, §7.9 d)
고쳤거나 스스로 분류되게 했다.

### 7.11 검증 결과

코드는 `727b152`에서 끝났고 그 뒤의 commit은 문서뿐이다. 아래는 전부 **`727b152` 하나**에서 돌린 것이다(Windows 11,
Godot 4.7.2-stable, 순차 실행, 다른 검증과 겹치지 않게). 성공할 때까지 돌린 것이 아니라 정한 횟수를 전부 적는다.

| 검사 | 실행 | PASS | 그 밖 |
|---|---|---|---|
| **Windows 릴리스 EXE rendered lifecycle, 로컬** (`repeat_stability --case exe-lifecycle`) | 10 | **8** | `FIXTURE_FAIL` 2 — 둘 다 같은 자리(Sewer에서 B가 움직이고 B 자신이 관찰), "움직이는 snapshot이 관찰자에 없었다". §7.10 |
| **Windows 릴리스 EXE rendered lifecycle, CI 독립 runner** ([run 46158899303](https://github.com/wolfy03/ReturnToCage/actions/runs/46158899303)) | 10 | **10** | |
| Godot Project Check | 5 | 5 | |
| Python 도구 단위 테스트 (`tools/tests`) | 58개 | 전부 | |
| Monster Editor 전체 pytest, 네이티브 / offscreen | 1 / 1 | 992 passed·8 skipped / 990 passed·10 skipped | |
| ENet E2E: restart 2인 valid·invalid·3인, worlds 2·3인, world runtime 2·3인, forest 2·3인, local 2·3인, authority 2·3인 | 13 | 13 | |
| Disconnect recovery, Roster 2인·3인 | 3 | 3 | |
| Headless lifecycle, Rendered lifecycle(에디터 바이너리), EXE headless lifecycle | 3 | 3 | |
| 아이템 응답 지연: 12초 보류(headless), 7초 보류 + 6 fps(rendered) | 2 | 2 | 연결 유지 |
| D 이동 입력: 포커스 상실 주입 | 1 | — | 의도한 재현. `FIXTURE_FAIL`, 키가 0.04초 뒤 풀림 |
| Slot UI: 클릭 중단 주입 | 1 | — | 의도한 재현. `FIXTURE_FAIL` |
| Slot UI: 실제 커서를 창 위에서 움직임 + 6 fps | 1 | 1 | |
| Slot UI: 새 릴리스 EXE 프로세스의 첫 GUI 단계 | 30 | 30 | |
| 공격+dodge 25쌍 (릴리스 EXE) | 1 | 1 | |
| Unreliable 전달률 (릴리스 EXE, rendered) | 1 | 1 | 최악 구간 99% |
| 실제 OS 입력 (`test_os_input.py`) | 1 | 1 | 키 이동, 포커스 상실 시 해제, 복귀 후 자동 재개 없음, 실제 클릭 |

CI([Godot validation, run 46158895829](https://github.com/wolfy03/ReturnToCage/actions/runs/46158895829)): `headless`,
`windows-build`, `windows-exe-content-enet`, `windows-exe-lifecycle-headless`, `windows-exe-lifecycle-rendered`,
`windows-editor-e2e`, `windows-demo` 전부 성공. 같은 commit의 stability 워크플로는 lifecycle 10/10, 실제 OS 입력 성공,
전달률 측정 3/3 성공.

**CI 독립 runner의 rendered EXE lifecycle, commit별** (각 10회. 서로 다른 commit의 결과를 합쳐 최종 결과라고 하지 않는다):

| commit | PASS | 그 밖 |
|---|---|---|
| `80970d4` | 0 | TIMEOUT 8, FIXTURE_FAIL 1, FUNCTIONAL_FAIL 1 — 단계 기록을 매번 다시 쓰던 때(§7.9 a) |
| `0d1ee46` | 10 | |
| `cc444a9` | 6 | FIXTURE_FAIL 2(게시 실패, §7.9 d), FUNCTIONAL_FAIL 2(점프, run 미관찰 — §7.10) |
| `d47098d` | 9 | FIXTURE_FAIL 1(run 미관찰). 같은 실행의 OS 입력 job은 모든 단계 통과 뒤 종료 코드 `0xC0000005` — 알려진 엔진 종료 crash 유형, PASS로 세지 않음 |
| `bb375d6` | 8 | FIXTURE_FAIL 1(run 미관찰), FUNCTIONAL_FAIL 1(정지 확인) |
| `727b152` | 10 | |

로컬 릴리스 EXE rendered lifecycle 10회: `80970d4` 9(클릭 1), `cc444a9` 9(정지 확인 1), `d47098d` 10, `727b152` 8.

**알려진 엔진 종료 crash** (성공 marker 뒤의 `0xC0000005`, PASS로 세지 않음): 작업 중 Project Check에서 4회
(`--editor --quit` 1, `test_runner --restart-read/write` 3 — 각각 `TEST PASS` 뒤), roster 3인 1회, CI OS 입력 job 1회.
최종 commit의 Project Check 5회에서는 0회.

문서만 바꾼 다음 commit `6a7201d`의 CI([run 46221934960](https://github.com/wolfy03/ReturnToCage/actions/runs/46221934960))는
`windows-exe-content-enet`에서 실패했다: 에디터 바이너리의 content 검사가 `EXPORT VALIDATION PASS content`를 출력한 뒤
종료 코드 `0xC0000005`로 끝났다(같은 유형, 1회 더). 그래서 `windows-demo`도 실패로 끝났고 EXE는 게시되지 않았다 —
나눈 구조가 의도대로 동작한 것이다. 같은 실행의 lifecycle(headless·rendered), editor E2E는 성공했다. 재실행해서
덮지 않았다.

그 다음 문서 commit `93f0d1f`의 CI([run 46222730366](https://github.com/wolfy03/ReturnToCage/actions/runs/46222730366))는
다른 자리에서 실패했다: `windows-editor-e2e`의 Disconnect recovery(에디터 바이너리, headless). 모든 probe가
`DISCONNECT RECOVERY PROBE PASS`를 냈고 프로세스 종료 코드도 0이었지만, 엔진이 플레이어 표현을 만들 때
`ERROR: Parameter "t" is null`(`servers/rendering/dummy/storage/texture_storage.h:85`)을 내고 종료 때 dummy texture
RID 1개가 샜다고 보고했다 — 이 저장소는 그런 출력을 실패로 본다. headless dummy renderer 안의 오류이고 이번
작업에서 처음 기록됐다. 원인 미확인, 1회 관찰. content·ENet, lifecycle(headless·rendered), inventory GUI, roster는
성공했다. 이 두 문서 commit은 코드를 바꾸지 않았다.

**MONSTER-STEP 4-B.** 시작하지 않는다. §7.10의 세 가지(정지 뒤 이동, 점프 미도달, 움직이는 snapshot이 관찰자에게 오지
않음)는 실제 Runtime 쪽 원인을 배제하지 못한 채 남아 있고, 마지막 것은 최종 commit의 로컬 릴리스 EXE에서 10회 중 2회
같은 자리에서 났다. MONSTER-STEP 4-A는 이 문제와 독립이다.

## 후속: packet throttle 확인 (STEP 6.1, 2026-12-13)

위 표의 "관찰자가 run을 못 봄" 가운데 **snapshot 수 자체가 적은 유형**(11.5초에 14개, 초당 약 1개)과 같은 증상을 로컬 호스트 교체 probe에서 잡았다. 그때 Host 쪽 ENet throttle이 0/32였고 두 프로세스의 최대 프레임 공백은 21 ms 이하였다. 한 peer가 900 ms 늦게 응답하면 매번 0/32가 된다. 감속을 0으로 설정해 고쳤다([multiplayer.md](multiplayer.md)). 과거 CI 실행 당시의 throttle 값은 남아 있지 않으므로 그 실행의 원인이라고 단정하지는 않는다. **snapshot은 왔지만 속도가 없던 유형**은 당시 throttle이 32였으므로 이 수정과 무관하며 여전히 미확정이다.
