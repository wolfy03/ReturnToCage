# ReturnToCage STEP 2.1 GameplayEvent 안정화 결과

최종 판정은 **`PASS_WITH_KNOWN_ENGINE_ISSUES`**, STEP 3 준비 상태는 **`READY`**다. 필수 기능 검증과 최종 코드의 전체 CI 통과를 확인했다. 과거 실패와 재실행 결과는 각각 보존했다.

## A. 작업 기준

| 항목 | 확인 결과 |
|---|---|
| 브랜치 | `feature/quest-achievement-step2-event-foundation`, 기존 전용 worktree |
| 작업 시작 시 origin/master | `3599938fbc6da0724c5397c9aa463cb4d2918a90` |
| 원격 STEP 2 기준 | `a22d21c70e86df97c55d61da96fb3126ae718f46` |
| STEP 2 최종 코드 | `9b1f773d175fd81903196e24b994c47b0f20c028`. 기준과의 차이는 STEP 2 결과 문서 한 개 |
| STEP 2.1 최종 코드 | `91909326721d64f02f81e039ec95f3aedf21f9e3` (게임 거래 `b4dbd87`, CI 증거 선택 `9190932`) |
| 도구와 호환 | 공식 `4.7.2.stable.official.ed1daf0bf`, Save v5, Protocol v20, 등록 Resource 37개 |

master의 이후 3개 커밋은 정착지 공원 아트·연출과 스프라이트 변경이다. 요청한 STEP 2 브랜치를 기준으로 적용했다. master 작업 폴더의 export preset과 미추적 테스트 지역·설계 문서는 보존했다. 분석에는 STEP 1 설계·STEP 2 보고서, `CLAUDE.md`, `architecture.md`, `session_architecture.md`, `save_format.md`, `multiplayer.md`, `testing.md`, `known_issues.md`를 사용했다.

시작 시 STEP 2 최종 [Godot validation](https://github.com/wolfy03/ReturnToCage/actions/runs/47105804375)은 정확히 `a22d21c`를 대상으로 Linux·Windows 7개 job 모두 성공했다. 게시 artifact `15721436121`을 내려받아 manifest와 실제 EXE의 SHA-256이 모두 `79191b3ca79395b4a842de26a09958ca73a63d8d2f6442ff1f304faf3992bd7b`임을 확인했다. STEP 2 최초 [Godot validation](https://github.com/wolfy03/ReturnToCage/actions/runs/47102951220)의 attempt 1과 2는 여전히 실패다. 별도 STEP 2 단계의 [Python Monster Editor run](https://github.com/wolfy03/ReturnToCage/actions/runs/47102951600)은 frog·sewer_beetle 소스 provenance fixture 실패를 기록했다. STEP 2.1 변경은 몬스터 편집기 작업 경로를 건드리지 않으며 그 별도 workflow의 과거 상태도 그대로다.

확인한 master `3599938`의 별도 [Godot validation](https://github.com/wolfy03/ReturnToCage/actions/runs/47122769212)도 Windows editor import 및 disconnect 프로세스 접근 위반으로 실패했다. 이 run은 STEP 2.1 검증 대상이 아니다.

## B. 재현된 결함과 판단

| 관찰한 현상 | 수정 전 근거 | 수정 경계 |
|---|---|---|
| 마지막 사건이 처리 중인데 저장 허용 | `transaction-red.log`. `QuestState.changed`에서 [퀘스트 완료 true, 추가 상태 0, 저장 허용 true] | dispatcher phase와 대기 수를 독립 판정하고, 모든 상태 적용과 revision 예약을 끝낸 후 알림 |
| 보상 수령 직후 저장에서 후속 퀘스트 누락 | 같은 테스트에서 [수령 true, 후속 없음, 저장 true]. 로드는 성공했으나 후속이 없었음. 3 실패, 3 통과 | 가방·창고 `end_update()` 이전에 후속을 기존 정책으로 시작하고 parent·child revision을 예약 |
| 재진입한 실제 시설 업그레이드의 이른 신호 | 주 거래 수정 후 `transaction-nested-red2.log`에서 대기 중인 시설 성공이 창고·시설 관찰자에게 먼저 보이는 테스트 1 실패, 23 통과 | 성공 사실이 대기 중이면 기존 가방·창고 batch 해제, 시설 알림 및 인벤토리·시설 복제를 완료 경계까지 보류 |
| CI 증거 선택 | run `47102951220`에서 다른 실행의 동명 rendered evidence가 합쳐짐 | 실제 최신 작업의 실행 시간과 attempt에 맞는 artifact ID만 다운로드하고 파일의 동일성·범위를 별도 검증 |

실제 Save v5에는 업적이 없다. 첫 결함은 미래의 영속 소비자를 모사한 메모리 집계로 재현했다. 현재의 실제 영속 결함은 후속 퀘스트 저장 누락이다. 원래 퀘스트·업적 설계에는 프로세스 간 사건 영수증과 반복 회차 로그가 없으며, 이번 변경은 해당 정책에 손대지 않았다.

## C. 공통 이벤트, 저장, 수명주기

1. 권위 생산자가 행동 성공을 확정하고 실행당 원본 하나를 `GameSession.report_gameplay_event()`로 제출한다. 기존 콘텐츠, owner, session generation, attachment 및 world revision 검증을 거친다. 제출 다중화는 원본 `_submitted`로 막는다.
2. `GameplayEventDispatch.submit()`이 제출 영수증 사본을 보관한다. `APPLYING`에서 `QuestSystem.apply_gameplay_event()`가 수락된 퀘스트와 revision을 먼저 갱신하고 등록된 상태 소비자가 독립 상태를 동기로 갱신한다. 소비자는 자기 모델에만 쓰고 외부 신호를 내지 않는다. 새로운 유효 결과는 FIFO 뒤에 들어간다.
3. `PUBLISHING`에서 `QuestSystem.publish_event_changes()`가 모델·facade 변경 신호를 낸다. 콜백이 이후 revision으로 진행하면 이전 revision을 다시 발행하지 않는다. 같은 사건에 새로 수락한 퀘스트는 소급되지 않는다. 진행량 변화가 없거나 수락된 퀘스트가 없는 사건도 등록된 다른 소비자로 전달된다.
4. `OBSERVING`에서 각 일반 구독자가 자기 사본을 받는다. 상태 소비자도 각각 사본을 받는다. 원본과 각 사본을 런타임 소유권의 신뢰 경계로 사용하며 GDScript 필드가 보안 경계 역할을 하지는 않는다. 승인된 상태 소비자의 필드 수정은 다음 소비자의 데이터에 영향을 주지 않는다.
5. 대기 중인 게임플레이 결과가 있었다면 `publish_after_gameplay_events()`가 가방·창고·시설의 일괄 변경을 동기적으로 해제한다. 해당 producer가 호출 순서에 남아 있는 동안 활성 거래는 하나의 동기 drain으로 종료된다.

| 호출 시점 | 현재 사건 | 대기 | Save·직접 export | 게임 상태 교체 |
|---|---|---|---|---|
| 마지막 사건의 `APPLYING` | 적용 중 | 0 가능 | 거절. export는 빈 dictionary | 거절 |
| 퀘스트 모델·facade 신호 | 적용 완료 | 0 | 기존 원정 등 저장 조건을 만족하면 허용 | 거절 |
| 추가 observer, 안전한 생산자 신호 | 적용 완료 | 0 | 기존 안전 경계에서 허용 | dispatch 도중 거절 |
| 재진입으로 다음 확정 결과가 대기 | 현재 완료 또는 적용 중 | 1 이상 | 부분 저장 거절 | 거절 |
| drain 후 `IDLE` | 없음 | 0 | 원래 저장 조건 | 기존 권위·로드 조건 적용 |

동기 저장을 전부 막거나 다음 프레임으로 연기하는 대안도 검토했다. 상태 확정 뒤 게시를 기본으로 하고, 확정하지 않은 현재 사건 또는 대기 사건에만 읽기 차단을 둔다. 저장 실패 통지는 새 GameplayEvent를 만들지 않는다. `export_state()`, `export_persistent_state()` 직접 호출자는 반환값이 비어 있으면 직렬화하지 않아야 한다. 진행 중 원정과 원격 클라이언트의 파일 저장 제한은 기존 정책을 함께 적용한다.

메모리 집계의 최초 write 콜백은 APPLYING, 대기 0, 퀘스트 완료 true, 집계 0, 저장 false를 관찰했다. 직후 모델·두 facade 신호는 PUBLISHING, 일반 콜백은 OBSERVING이었으며 네 곳 모두 대기 0, 완료 true, 집계 1, 저장 true였다. 시설 재진입은 두 번째 사건이 대기하는 동안 저장과 초기화를 거절했다. 가방·창고·시설의 외부 신호에서는 관련 퀘스트와 상태 집계 또는 보상 아래 후속 상태가 반영된 뒤 저장할 수 있었다.

`GameSession.start_new_game()`, `apply_snapshot()`, `apply_persistent_snapshot()`, `apply_network_snapshot()` 등의 모델 교체는 drain 밖에서만 한다. `SaveManager.can_load()`, 호스트·참가·종료의 네트워크 공개 진입점도 재진입을 확인한다. 이벤트 적용 직전 단계에는 등록 콜백이 없고 phase를 먼저 `APPLYING`으로 바꾼다. 테스트는 검증용 상태 변경 콜백, 퀘스트 모델과 두 facade 신호, observer, 대기 사건이 있는 재진입에서 교체 요청을 실행했다. 정상 Load·New Game·종료의 `_clear_player_state_registry()`는 구 세대 구독·대기 사건·게시물 참조를 정리한다. 같은 세션의 재접속은 player_id 상태를 유지한다.

관찰자 목록은 사건을 큐에서 꺼낼 때 확정한다. 현재 사건 중 등록된 observer는 다음 사건부터 호출한다. 해제되거나 객체가 free된 콜백은 건너뛰고, 해제 후 같은 Callable로 재등록해도 이전 등록 번호는 살아나지 않는다. 상태 소비자 등록은 권위 세션의 idle setup에서만 허용한다. 서로가 다음 사건을 생성하는 유한 콜백은 큐가 받는다. 무한한 실제 성공을 만들어내는 도메인 코드의 순환은 producer 의존 관계와 진행 조건에서 차단해야 하며 정상 사건을 잘라내는 임의 제한을 두지 않았다.

## D. 생산자와 보상

| 생산자 | 일회성 경계와 검증 |
|---|---|
| 적 사망 | 권위 `EnemyAgent`의 사망 상태, `EnemySpawnManager`의 동일 인스턴스 검사와 신호 전 registry claim. 실제 사망의 `drop_loot_and_remove`와 `finished`를 재호출하고, 폐기된 월드 사망을 재전송한다. 교차 월드에서 동일 entity ID의 두 실제 처치는 별개다. 치명 피해 뒤 테스트가 runtime attachment를 교체한 경우 기존 원정 처치 기록만 증가하고 이벤트 귀속은 발생하지 않았다. |
| 전리품 | `LootSpawnManager.server_try_pickup()`의 권위 claim과 인벤토리 transaction. 실제 키로 습득하는 동안 가방 콜백에서 재요청하고 원본 1건 및 저장을 검증한다. 기존 경합, despawn mirror, 드롭 재습득 테스트를 유지한다. `NetworkEntityRegistry.register_loot_entity()`는 활성 프로세스 동안 전리품 ID 재사용을 금지한다. authority probe가 Sewer runtime 재생성에서 폐기된 전리품 ID 미재사용을 확인했다. |
| 채집 | 마커를 먼저 비활성화하고 `InventoryResult.changed` 양수만 발행한다. 0획득 뒤 재시도, 부분 획득 소비, 재진입, 실제 3인 경합, 새 원정과 다른 인스턴스를 확인한다. |
| 발견 | `AdventureSession.discover_escape()`가 최초 발견을 먼저 기록한다. 실제 새 원정·재접근, 동일 사건 콜백에서 재발견, 같은 월드 두 실제 참가자가 동시에 발견 범위에 있는 경우를 검증한다. Save 복원은 새 발견 생산자가 아니다. |
| 시설 | 기존 `SettlementReplicationService._accept_sequence()`는 같은 명령을 재사용하지 못하게 한다. 자원·레벨·해금이 있던 경우만 승인된다. 실제 2단계 시설의 연속 성공, 최대 레벨 거절, 신호 도중 발생한 별개 유효 명령과 두 실제 비용을 확인한다. |

`QuestSystem.claim_reward()`는 목적지와 교환이 모두 유효하면 아이템과 수령 플래그를 확정하고 후속 퀘스트를 기존 전제·스코프 정책으로 시작한다. 그 뒤 기존 가방·창고 변경을 게시한다. 실제 저장을 다시 로드해 후속 시작과 parent의 재지급 거절을 확인했다. 기존 `test_reward_save_boundary.gd`는 유지했다. 실패 후 재시도와 후속 정책은 STEP 3 회차 모델을 전제로 바뀌지 않았다.

## E. Windows lifecycle과 CI 증거

최초 실패에서 A 세션은 종료되고 D가 새 호스트로 시작했다. D의 로컬 `move`와 `assert_motion`이 통과했고, B는 새 세션의 Settlement에서 상대 위치 변경을 봤다. B의 관찰은 77프레임과 최대 간격 284ms, 적용 snapshot 10개였으며 수평 속도가 있는 snapshot은 0개였다. 당시 리포트는 world ready·mirror 존재를 확인하지만 D가 이동 속도를 포함해 B용으로 생성·전송했는지, 전송 중 손실·정렬이 있었는지, B가 받아 world revision 검사에서 폐기했는지를 가를 per-packet counter가 없다. 연결 종료와 신규 접속은 기록되어 있고 새 세션 ID와 peer/attachment의 유효성은 기존 handshake와 ready가 소유한다.

`NetworkPlayerComponent`가 권위 이동 snapshot을 만들고, `NetworkManager.broadcast_player_transform()`이 현재 world id와 ready 대상 목록으로 전송한다. `_receive_player_transform()`은 현재 world revision·ready를 검사한 뒤 mirror signal을 낸다. 이 경로는 `GameplayEventDispatch`를 호출하지 않는다. 이번 변경의 NetworkManager 차이는 동기 이벤트 처리 중 명시적 세션 교체 요청을 거절하는 진입점에 있다. 이전 Runtime Stabilization의 증상과 같지만 원인은 미확정이다. 이동 빈도·판정·시간 제한은 기존 값을 사용했다. [이전 Runtime Stabilization](runtime_stabilization.md#710-남은-것--원인을-확정하지-못한-실패)

최종 코드의 로컬 Windows rendered lifecycle은 소스와 원격 빌드 EXE 모두에서 호스트 교체, 세 프로세스 유지, IPv4와 필수 IPv6를 포함해 통과했다. `local-rendered-lifecycle.log`, `release-rendered-lifecycle.log`에 같은 `SESSION LIFECYCLE RECOVERY PASS`와 세 종료 완료가 있다. 원격 후보 artifact `15743404989`의 manifest 대상은 `9190932`이고 실제 SHA-256은 manifest와 같은 `9547c1b994a4296cf1f1e3a788058b36b059b9bc86a212642ed49dda6f94290b`이다.

| 기존 run `47102951220` | Job ID | Artifact ID · 생성 UTC |
|---|---|---|
| build 1 | `144243616606` | `15716367444`, 12:15:09 |
| rendered 1 · 실패 | `144244124315` | `15718695020`, 12:19:16 |
| rendered 2 · 성공 | `144246939876` | `15718068664`, 12:25:39 |
| windows-demo 2 · 실패 | `144250114419` | 두 실행의 같은 이름을 받아 이전 실패 `validation.json`을 읽음 |

`select_windows_ci_evidence.py`가 GitHub의 논리 job별 최신 상태와 실제 시작·완료 시각을 대조한다. 이전 성공 job이 새 attempt 목록에 복사될 때 job ID는 달라져도 실행 시각은 같았다. 이름에 실행 attempt를 포함하고 정확한 artifact ID를 다운로드한다. stage validate의 `validation.json`에는 run ID, 실행 attempt, logical job을 기록한다. stage publish는 실행에서 선택한 파일만 읽고 SHA·EXE SHA-256·job·attempt·mode·검증 목록을 모두 확인한다. 필수 증거가 없거나 깨졌거나 최신 job이 실패하면 종합 검증은 실패한다. 과거 run의 실제 API 응답을 새 이름 형식으로 투영한 로컬 검증은 attempt 1 build·content·headless와 attempt 2 rendered의 정확한 ID를 선택했다(`actual-attempt-projection.log`). 과거 artifact는 수정하지 않았다. [GitHub workflow jobs API](https://docs.github.com/en/rest/actions/workflow-jobs) · [download-artifact v4 설정](https://raw.githubusercontent.com/actions/download-artifact/v4/action.yml)

## F. 성능과 메모리

Windows, Ryzen 7 5800H, Godot headless, 활성 퀘스트 한 개에서 생산되지 않는 수집 타깃으로 timing을 측정했다. baseline은 동일 benchmark를 복사한 `a22d21c` source다. 각 표본은 한 실행의 elapsed로, frame time이나 분포 추정치는 아니다.

| 사건 수와 소비자 | STEP 2 | STEP 2.1 |
|---|---:|---:|
| 1건, observer 1 / 4 | 0.066 / 0.067 ms | 0.069 / 0.068 ms |
| 256건, observer 1 / 4 | 7.55 / 14.77 ms | 7.32 / 10.40 ms |
| 1,024건, observer 1 / 4 | 33.38 / 49.64 ms | 27.52 / 38.40 ms |
| 10,000건, observer 1 / 4 | 285.23 / 476.81 ms | 268.72 / 353.36 ms |
| 재진입 burst 10,000건, observer 1 / 4 | 331.67 / 515.06 ms | 280.24 / 404.03 ms |
| 10,000건, 상태 소비자 1, observer 0 / 3 | 해당 없음 | 291.82 / 408.46 ms |

burst 최대 pending은 9,999, 완료 후 모든 행 pending 0이며 전달 사본 WeakRef가 해제됐다. STEP 2.1 1만 구독·해제 쌍은 11.95ms, STEP 2는 10.53ms였다. 65회 초기화에서 Godot static 메모리는 STEP 2.1 135,805,652 → 135,801,772 bytes, 객체 2,162 → 2,160, Resource 484 → 484였다. 단일 burst에서 static 메모리 약 197 kB 증분이 관찰됐지만 객체 추가는 샘플 WeakRef 1개였고 반복 사건 영수증은 0개였다. 이는 일부 allocator 용량이나 전역 모니터 차이를 포함한다. OS 프로세스 메모리와 분리해 살아 있는 객체 누수라고 판정하지 않았다.

현재 `Array.pop_front()`를 유지했다. 사본 생성의 중복 world·attachment 조회를 제거했고, 10,000건을 한 동기 경계에 인위적으로 쌓으면 수백 ms가 걸리는 위험은 남는다. 실제 저작 규칙에서 긴 feedback chain을 만들지 않는 것이 필요하다. 테스트 로그는 `baseline-benchmark-final.log`, `benchmark-final.log`다.

## G. 변경 파일과 대응 테스트

| 변경 지점 | 대응 근거 |
|---|---|
| `core/services/gameplay_event_dispatch.gd`, `core/models/events/gameplay_event.gd` | phase, pending, 사본, 구독 번호와 FIFO 검증 |
| `core/services/quest_system.gd`, `autoload/game_session.gd`, `autoload/save_manager.gd`, `autoload/network_manager.gd` | 변경 게시 전 canonical 반영, 저장·복원·세션 진입점, 보상/후속 동기 저장 |
| `core/services/settlement_command_service.gd`, `world/multiplayer/settlement_replication_service.gd`, `world/multiplayer/loot_spawn_manager.gd` | 시설 재진입 commit·창고 관찰, 실습득·개인 가방·ENet 증거 |
| `tests/unit/test_gameplay_event_transactions.gd`, `tests/unit/benchmark_gameplay_events.gd` 및 UID, `tests/test_runner.gd` | transaction suite 기본 등록, 선택 benchmark |
| `tests/integration/test_offline_quest_journey.gd`, `tests/integration/multiplayer_world_runtime_probe.gd` | 실제 actor·사망, 실제 키 습득, 발견과 채집 경합 |
| `.github/workflows/godot.yml`, `tools/select_windows_ci_evidence.py`, `tools/build_windows_demo.py`, `tools/tests/test_windows_ci_evidence.py` | 최신 job·artifact·후보 SHA 고정, 성공·실패·누락·파싱 fixture |
| `docs/architecture.md`, `docs/session_architecture.md`, `docs/save_format.md`, `docs/multiplayer.md`, `docs/testing.md`, `docs/quest_achievement_step2_report.md`, 이 문서 | 실제 순서, 저장·복제 계약, 테스트 명령과 STEP 2 최종 CI 상태 |

## H. 통합 검증과 종료 오류

로그 위치는 `D:/Godot_Project/ReturnToCage/validation/quest-event-step21-a22d21c`다. 아래 매트릭스는 실행을 마친 근거만 PASS로 기록한다.

### 전체 Project Check

| 검사 | STEP 2 기준 `baseline.log` | STEP 2.1 재실행 `project-verified-final.log` |
|---|---|---|
| Editor import | 종료 0 | 종료 0 |
| Content validation | 종료 0, 37개 | 종료 0, 37개 |
| Sprite Pipeline | 종료 0, PASS | 종료 0, PASS |
| 전체 Test Runner | 종료 0, 7,150 assertions | 종료 0, 7,191 assertions (+41) |
| 저장 restart write/read | 종료 0/0, 1/25 assertions | 종료 0/0, 1/25 assertions |
| Boot smoke | 종료 0 | 종료 0 |

전체 재실행은 `ALL PROJECT CHECKS PASS`였다. 기본 suite는 새 transaction 테스트를 포함한다. Python 릴리스 경계·attempt 테스트 62개, 별도 benchmark 48개도 통과했다.

### Windows 실제 창, ENet, 저장 재시작

공식 Windows 엔진과 RTX 3070 실제 창에서 Compatibility OpenGL 3.3 및 Forward+ D3D12를 각각 실행했다. 각 렌더러에서 `--quest-events-only` 30개, `--inventory-ui-only` 169개, 최종 `--quest-journey-only` 68개를 검증했다. 새 GameplayEvent fixture의 실제 습득, 발견 재진입, 폐기 월드와 이전 attachment 검사를 포함한다. 이동은 테스트가 위치를 놓고 기존 상호작용 입력과 물리 타깃 선택을 사용했다. headless 전체 검증은 별도다.

| 로컬 프로세스 하네스 | 사용자 수 / 결과 |
|---|---|
| `test_multiplayer_local.py` | 호스트 포함 2·3·4인 PASS |
| `test_multiplayer_worlds.py`, `test_multiplayer_world_runtime.py`, `test_multiplayer_forest.py`, `test_multiplayer_authority.py` | 각 2·3인 PASS. world runtime 3인 재검증에서 `CONTESTED ESCAPE DISCOVERY PASS` |
| `test_multiplayer_protocol.py`, `test_multiplayer_disconnect.py` | 2인 Protocol 불일치 거절 및 IPv6 필수 reconnect PASS |
| `test_multiplayer_restart.py` | 2인 valid/invalid, 3인 valid 전부 PASS. 같은 PC에서 STEP 2 기준 3인 valid 2회, STEP 2.1에서 추가 2회 모두 정상 종료 |

하네스는 직렬로 실행했고 role별 사용자 데이터를 격리했다. STEP 2 보고서의 3인 valid seed-client-B 종료와 별도 ENet 채널 종료 오류는 기존 로그 그대로 보존한다. STEP 2.1에서는 그런 조합이 재현되지 않았다. `enet-summary.txt`, `enet-comparison-summary.txt`.

### 원격 GitHub Actions

최초 run `47143773979` attempt 1의 `windows-exe-content-enet` job `144390260897`은 공식 Godot 4.7.2의 `--headless --path . --editor --quit`에서 `3221225477`(`0xC0000005`)로 실패했다. 필수 성공 marker가 없어 `UNKNOWN_NATIVE_CRASH`로 분류한다. 같은 job의 후속 rendered content/ENet은 종료 0이었지만 전체 job 실패는 유지한다. 최초 직렬 로그와 증거는 `ci-content-attempt1/import.controller.log`, `import.evidence.json`에 보존했다. [실패한 최초 import](https://github.com/wolfy03/ReturnToCage/actions/runs/47143773979/job/144390260897)

실패 작업을 같은 SHA `91909326721d64f02f81e039ec95f3aedf21f9e3`에서 한 차례 재실행했다. attempt 2의 editor import와 content·ENet은 정상 종료했다. 최종 workflow conclusion은 **success**다. [STEP 2.1 최종 코드 CI](https://github.com/wolfy03/ReturnToCage/actions/runs/47143773979/attempts/2)

| 필수 검사 | 실제 유효 attempt / 원래 실행 job | 결과 또는 선택 증거 |
|---|---|---|
| Linux headless·ENet | 1 / `144386076241` | success |
| Windows build | 1 / `144389481588` | success, 후보 `15743404989` |
| Windows editor E2E | 1 / `144389481603` | success |
| Windows EXE content·ENet | 2 / `144392947898` | success, `15747865313` |
| Windows headless lifecycle | 1 / `144390260887` | success, `15746435356` |
| Windows rendered lifecycle | 1 / `144390260860` | success, `15747010492` |
| 종합 windows-demo | 2 / `144394494395` | success, 게시 `15746891166` |

종합 job 로그의 생성된 선택 목록으로 이전 실패 content·ENet artifact `15746365467`이 제외되고, 이번에 실행하지 않은 두 lifecycle job의 원래 승인 증거가 남았음을 확인했다. 게시 EXE를 다시 내려받아 대상 SHA·manifest·실제 EXE SHA-256이 후보와 일치함을 확인했다. [종합 job 및 증거 선택](https://github.com/wolfy03/ReturnToCage/actions/runs/47143773979/job/144394494395) · [게시 Windows EXE](https://github.com/wolfy03/ReturnToCage/actions/runs/47143773979/artifacts/15746891166)

### 초기 실패 보존

거래 red 결과는 B에 있다. 새 discovery fixture는 첫 검사에서 현장 진입 위치가 발견 반경에 포함된다는 가정이 틀려 실패했다. 실제 대상에 actor를 배치한 뒤 확인하도록 고쳤다. 첫 ENet 3인 world runtime은 테스트 helper 삽입 때 `@rpc`가 원래 `_command`에서 벗어나 실패했다. 원래 주석 위치로 되돌렸다. 검증 실패와 엔진 종료 문제는 별도로 기록한다.

로컬 전체 검사 `project-verified.log`와 첫 재실행 `project-verified-retry.log`에서 스프라이트 검사 프로세스가 `SPRITE PIPELINE VALIDATION PASS` 출력 뒤 `3221225477`로 종료했다. Godot `4.7.2.stable.official.ed1daf0bf`, 명령은 `python tools/check_project.py --godot <godot>`이었다. 해당 하위 프로세스에 별도 기능 실패·경고·leak·timeout이 없어 각 종료를 `KNOWN_ENGINE_CRASH`로 분류한다. 두 하네스 실행은 실패다. 두 번째 재실행인 `project-verified-final.log`는 7개 정상 종료와 전체 PASS를 확인했다.

## I. STEP 3 준비와 남은 위험

- 도전과제 상태는 새 게임/로드의 세션 모델 구성과 함께 만들고 `GameSession._create_quest_system()`에서 QuestSystem이 다시 연결되는 시점을 서비스 재구성 기준으로 삼는다. 정상 오프라인과 새 게임·Load는 모델 설치 뒤 `session_reset`에서 상태 소비자를 등록할 수 있다. Host Saved Game은 `apply_persistent_snapshot()`으로 모델을 먼저 설치하고, 권위가 열린 `NetworkManager.hosting_started`에서 소비자를 등록한다. 세션 generation별 한 번 연결하고 될 때까지 이전 구독 참조를 유지하지 않는다. 재접속은 새 설치를 하지 않는다.
- 테스트 상태 소비자처럼 동기 `APPLYING`에서 canonical 통계를 쓰고 같은 이벤트의 UI는 완료된 상태를 observer에서 읽는다. 업적 자체의 변경 신호가 필요하면 반영과 게시를 분리해 `publish_after_gameplay_events()`를 사용한다. 업적 영속화와 복제 시점, 중복 보상 및 파생 사건의 영수증은 STEP 3 설계에 맡긴다.
- GDScript 내부에서 소비자가 계약 밖의 도메인 동작을 직접 일으키는 것과 원격 입력은 서로 다른 신뢰 수준이다. 악성 서버 스크립트에 대한 보안 장치나 비동기 rollback은 범위 밖이다. 간헐 rendered snapshot 관찰 실패의 wire 손실 위치는 현재 근거로 알 수 없다.

## J. 최종 완료 매트릭스

| ID | 검증 | 상태 | 근거 |
|---|---|---|---|
| S2.1-01 | 현재 처리와 대기 구분 | PASS | 마지막 사건 APPLYING에서 큐 0과 export 차단 |
| S2.1-02 | 모든 상태의 canonical 반영 | PASS | 모델·두 facade·observer에서 퀘스트 및 메모리 상태 일치 |
| S2.1-03 | 부분 저장 방지 | PASS | 현재 적용과 다음 대기의 저장·export 거절 |
| S2.1-04 | 완료 뒤 정상 저장 | PASS | 동기 창고·가방, 정상 파일 저장과 round trip |
| S2.1-05 | 기존 동기 저장 | PASS | 기존 reward test 및 새 후속 quest 저장 |
| S2.1-06 | 상태 소비자와 관찰자 | PASS | 단계, 유일 등록, 사본 및 별개 상태 변경 |
| S2.1-07 | 포화·미수락 사건 | PASS | 기존 포화 반복과 새 미수락 상태 집계 |
| S2.1-08 | 실제 적의 일회성 | PASS | Journey 실제 죽음·재호출·폐기 월드, Forest 교차 월드 |
| S2.1-09 | 습득·채집 일회성 | PASS | Journey와 실제 ENet 경합, 중복·드롭 회귀 |
| S2.1-10 | 발견·시설 일회성 | PASS | Journey 발견, 3인 동일 발견과 시설 2단계 |
| S2.1-11 | 독립적인 정상 사건 | PASS | 교차 월드, 2단계 시설, 연속·burst 벤치 |
| S2.1-12 | 사본·문맥 | PASS | 큐에 들어간 원본의 8개 필드를 변경한 뒤 전달값 비교 |
| S2.1-13 | 재진입 FIFO | PASS | nested 제출과 8건 상호 콜백 순서 |
| S2.1-14 | 처리 중 reset | PASS | 상태 콜백, 모델·facade, 일반 observer 및 대기 상태에서 거절 |
| S2.1-15 | 이전 서비스·콜백 정리 | PASS | 복원 WeakRef, reset, 이전 generation과 reconnect |
| S2.1-16 | 구독 변경 재진입 | PASS | 동시 해제·재등록·추가·free·자기 해제 |
| S2.1-17 | 보상과 후속 거래 | PASS | 실제 창고 save와 후속 quest round trip |
| S2.1-18 | 장시간 처리와 메모리 | PASS | 48개 benchmark assertion, peak 9,999, drained 0 |
| S2.1-19 | Save v1~v5 | PASS | 전체 suite migration과 저장 재시작 |
| S2.1-20 | Protocol v20 | PASS | 버전 핀과 ENet 불일치 거절 |
| S2.1-21 | Windows Journey | PASS | 실제 창 Compatibility·D3D12 각 68개 |
| S2.1-22 | Windows Inventory UI | PASS | 실제 창 Compatibility·D3D12 각 169개 |
| S2.1-23 | 실제 2·3·4인 ENet | PASS | local·world 관련 하네스 |
| S2.1-24 | Restart/reconnect | PASS | 2·3인 valid, 2인 invalid, 3인 기준 대비 반복 |
| S2.1-25 | 이동 lifecycle | PASS | Windows 실제 창, 호스트 교체·IPv4/IPv6 성공 및 최초 실패 E의 별도 기록 |
| S2.1-26 | CI 증거 선택 | PASS | 동일 run partial update, 최신 fail·누락·외부·파싱 거절 fixture |
| S2.1-27 | Project Check | PASS | 최종 pinned Godot, 일곱 프로세스 종료 0 |
| S2.1-28 | 원격 GitHub Actions | PASS | 최종 코드 `9190932` run `47143773979` attempt 2 전체 success |
| S2.1-29 | 후속 기능 제한 | PASS | Save v5, Protocol v20과 변경 범위 리뷰 |
| S2.1-30 | 자체 코드 리뷰 | PASS | 생산자 claim, 저장/교체 phase, 변경·revision 순서, CI 최신 실패 차단 및 파일 diff를 다시 검토 |
