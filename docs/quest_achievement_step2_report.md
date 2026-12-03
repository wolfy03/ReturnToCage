# ReturnToCage 퀘스트 및 도전과제 시스템 STEP 2 결과

## A. 작업 기준

| 항목 | 확인 결과 |
|---|---|
| 저장소, 시작 브랜치 | `wolfy03/ReturnToCage`, `master` |
| 기준 커밋 | `6a4979dc058f7826299ac63c444cb3e0b6388ab2`. 시작 시점과 최종 검증 시점의 `origin/master` 일치 |
| 작업 브랜치 | `feature/quest-achievement-step2-event-foundation` |
| 최종 코드 커밋 | `9b1f773d175fd81903196e24b994c47b0f20c028` |
| 공식 엔진 | `.godot-version` 4.7.2, `4.7.2.stable.official.ed1daf0bf` |
| 저장, 통신 | `SaveManager.CURRENT_VERSION = 5`, `NetworkProtocol.VERSION = 20` |
| 대상 | Windows 오프라인과 호스트 권위 ENet 2·3·4인 |

원래 master 작업 폴더에 있던 export preset 수정, 미추적 테스트 지역, STEP 1 설계 원본을 그대로 두고 전용 worktree에서 작업했다. STEP 1 문서 원본을 별도 커밋 `577d5b9`로 포함했다. 분석에 사용한 문서는 `CLAUDE.md`, `docs/codebase_map.md`, `docs/architecture.md`, `docs/session_architecture.md`, `docs/save_format.md`, `docs/multiplayer.md`, `docs/known_issues.md`, `docs/testing.md`, `docs/quest_achievement_system_design.md`다.

## B. 결함과 재현

- **오프라인 채집.** `InteractionComponent`가 선택한 `InteractionTarget.activated`가 기존 `AdventureRegion._create_gather`에서 전부 `NetworkManager.request_gather`로 갔다. 이 함수의 서버·접속 클라이언트 경로 밖에서는 성공 처리가 없었다. 기존 `_try_gather`도 서버 runtime 구성에 종속되어 있었다. 원래 코드에 통합 테스트만 적용해 실제 `AppRoot` 새 게임 버튼, Milo, 하수구 게이트, 물리 범위 상호작용과 기존 입력을 실행했다. 첫 캐시 고철 수량과 퀘스트 목표가 각각 기대 2에서 0이었고 마커도 비활성화되지 않았다. 연쇄 실패를 합쳐 9개 실패, 18개 통과였다. 같은 초기 시나리오는 수정 후 27개를 통과했다. `red-gather.log`, `green-gather.log`.
- **목표 포화.** `QuestState.apply_event`가 일치하는 목표를 발견하면 덧셈을 한 뒤 값이 같아도 변경을 보고했다. 고철 3/3, 처치 0/5에서 추가 고철을 넣었을 때 모델·facade 변경 신호가 각각 한 번 더 발생했고 revision이 2에서 3으로 증가했다. 수정 전 2개 실패와 11개 통과, 수정 후 13개 통과를 확인했다. `red-saturated.log`, `green-saturated.log`.
- **동기 관찰 순서.** 이전 현장 습득과 시설 비용 지불은 가방·창고 신호를 퀘스트 반영보다 먼저 내보낼 수 있었다. 아이템, 시설 레벨 또는 퀘스트 완료가 엇갈린 저장을 허용할 수 있는 순서였다. 기존 모델의 변경 일괄 처리 안에서 성공 이벤트를 반영한다. 후속으로 발생해 대기 중인 성공이 있으면 그 동기 처리 경계 안에서 저장을 거절한다.
- **출처 수명.** 입력 경계에 활성 actor, 세션, 연결, 월드 검증이 없어 이전 연결의 이벤트를 구별할 수 없었다. 적 사망 관리자가 외부 콜백 전에 엔티티를 제거하고 마지막 유효 피해의 연결도 확인한다. 테스트 검토 중 임의 문자열 신원으로 월드 이동을 요청한 fixture가 거절된 사실을 확인했다. 유효한 저장 신원을 사용하고 테스트가 전환 성공과 재부착 성공을 먼저 검증하도록 고쳤다.

## C. 권위 입력, 생산자 및 소비자

```text
실제 권위 명령 또는 Scene 콜백
  → 성공 결과 확정과 생산자별 일회성 처리
  → GameSession.report_gameplay_event()
  → authority, registry, actor, 세대 검사
  → GameplayEventDispatch 동기 FIFO
  → QuestSystem 진행 일괄 반영과 변경 신호
  → 등록된 소비자 각각에 전달 사본
```

- `type`, `actor_player_id`, `target_id`, `amount`를 유지한다. 기존 enum 0~4와 Resource의 숫자 매핑을 유지하고 목표·입력 검증의 대상 목록은 `QuestObjectiveDefinition.valid_target`을 공유한다. null, 미등록 타입이나 대상, 빈 대상, 0·음수·signed int32 초과 수량, 존재하지 않거나 연결이 끝난 actor를 거절한다. 처치와 수집의 유효 기여자는 필수다. 나머지 기존 유형에서 허용하던 ownerless 입력은 유지한다.
- 성공 하나가 생성하는 `GameplayEvent` 참조가 그 실행의 출처다. `source_id`는 Godot 객체 인스턴스 ID다. 세션 `generation`, actor runtime `attachment_id`, 플레이어 월드 배정 `world_revision`을 함께 기록해 제출 시 검증한다. 적·아이템의 네트워크 entity 번호와 콘텐츠 ID는 중복 키로 쓰지 않는다. 원본의 제출 표시는 큐와 신호보다 먼저 설정하고 모든 전달 사본에도 제출 표시가 설정된다. 두 독립 실행은 actor·target·수량이나 entity 번호가 같아도 각각 정상 반영된다.
- `GameSession.subscribe_gameplay_events`와 `unsubscribe_gameplay_events`를 사용한다. 동일 Callable 중복 등록을 무시하며 연결 목록은 세션 신원 레지스트리 초기화 때 비운다. 등록자는 활성 퀘스트가 없거나 모두 완료·포화된 경우에도 유효 사건을 받는다. 처리 시작 시 진행 중인 개인·공유 모델 목록을 정해 한 번씩 반영하고, 변경 콜백 중 수락한 퀘스트는 원래 사건의 진행량을 받지 않는다. 다른 유효 사건의 동기 재진입은 FIFO로 이어지며 소비자는 별도 사본으로 다른 소비자의 데이터에 영향을 주지 않는다.
- PERSONAL은 해당 영속 `player_id`에 한 번 반영하고 개인 일반 가방으로 지급한다. PARTY/WORLD는 기존 공용 모델에 한 번 반영하고 공용 창고로 지급한다. 선행은 기존 완료 조건, 후속은 부모 보상 수령 조건을 사용한다. 반복은 완료와 보상 수령 후 새 목표로 초기화한다. 동기 보상 경계와 공간 부족 후 재시도, 중복 지급 차단을 유지한다.
- `SaveManager.can_save`는 아직 반영할 이벤트가 큐에 있는 동기 재진입만 막는다. 기존 원정 중 제한, v5의 `shared`와 `players` 구조, 스냅샷 형식과 revision, 호스트 sender 인증을 유지한다. 클라이언트는 기존 intent만 보내며 스냅샷·despawn·폴백 복원은 성공 사건을 만들지 않는다.

| 이벤트 | 실제 성공 경계 | 권위와 검증 |
|---|---|---|
| `COLLECT_ITEM` | `AdventureRegion._try_gather` → `GameSession.collect_adventure_loot_for_peer` / `_grant_adventure_loot`, 또는 `LootSpawnManager.server_try_pickup` | 오프라인과 호스트는 현재 세대의 생존 actor, 실제 월드, HURT/DODGE, 거리, 활성 마커를 같은 함수로 확인한다. 마커 또는 전리품을 먼저 예약하고 `InventoryResult.changed`의 양수만 발행한다. 0이면 기존 상태로 돌리고 부분 획득도 양수면 마커를 소비한다. 버린 아이템, 내부 이동·정산, 보상·제작·복원·mirror는 기존 비수집 경로를 유지한다. |
| `KILL_ENEMY` | `EnemyAgent.drop_loot_and_remove` → `EnemySpawnManager._on_enemy_finished` → `GameSession.record_enemy_kill_for_world` | 마지막 유효한 플레이어 피해의 활성 연결에 귀속한다. 원정은 환경 사망도 기존 처치 기록으로 처리한다. 환경 사망은 개인·공유 퀘스트 및 추가 소비자의 처치 사건을 만들지 않는다. |
| `DISCOVER_POINT` | `EscapePoint2D` → `GameSession.discover_escape[_for_peer]` → `AdventureSession.discover_escape` | 실제 범위에서 원정 최초 발견만 기록한다. 첫 actor만 개인 기여를 받고 공유 진행량은 한 번 변경된다. 재접근과 복제는 새 사건을 생성하지 않는다. |
| `UPGRADE_FACILITY` | `SettlementReplicationService` → `GameSession.execute_facility_upgrade_command` → `SettlementCommandService.try_upgrade_facility` | 권위 actor, 시설 조건, 비용, 레벨, 해금이 확정된 경우 `amount=1`을 창고 관찰자 이전에 발행한다. 실패 요청과 복원은 기존대로 사건이 없다. |
| `TALK_TO_NPC` | 목표 코드 4와 타깃 정의 검증 유지 | 실제 대화 생산자 연결은 후속 범위다. 기존 Milo 수락·보상 경로를 사용한다. |

## D. 변경 파일

경로는 저장소 루트 기준이다. 검증 열의 번호는 아래 매트릭스의 ID다.

| 파일 | 함수 또는 변경 지점 | 목적과 기존 계약 | 검증 |
|---|---|---|---|
| `autoload/game_session.gd` | `report_gameplay_event`, `report_quest_event`, 구독 API, `_clear_player_state_registry`, `_grant_adventure_loot`, `execute_facility_upgrade_command` | 권위 및 문맥 검사, 구독·획득 거래 경계. 호환 facade 및 player_id 매핑 유지 | 14–18, 22–26, 34 |
| `autoload/save_manager.gd` | `can_save` | 성공 사실 대기 중 부분 저장 방지. 버전·원정 정책 유지 | 26–28 |
| `core/models/events/gameplay_event.gd` | `_init`, `is_valid`, `take_for_dispatch`, `delivery_copy` | 런타임 출처·검증·사본. 이벤트 필드와 enum 유지 | 07, 14–18, 23–25 |
| `core/models/quest_state.gd` | `QuestState.apply_event` | 실제 진행 변경만 집계. 포화와 산술 초과 차단 | 09–13 |
| `core/services/gameplay_event_dispatch.gd`, `core/services/gameplay_event_dispatch.gd.uid` | `GameplayEventDispatch`와 Godot UID | 동기 FIFO와 구독 수명 관리 | 14–15, 23–25, 39 |
| `core/services/quest_system.gd` | `QuestSystem.report` | 기존 수신 대상의 모든 변경을 완료하고 신호·revision 발행 | 09–15, 23, 26 |
| `core/services/settlement_command_service.gd` | `try_upgrade_facility` | 비용·레벨·해금·퀘스트를 함께 관찰하도록 기존 inventory update 사용 | 22, 26 |
| `data/definitions/quest_definition.gd` | `QuestDefinition.validate_definition` | 대상 검사를 공유하고 기존 Resource 검증 메시지·정책 유지 | 07–08 |
| `data/definitions/quest_objective_definition.gd` | `QuestObjectiveDefinition.valid_target` | 기존 타입별 참조 규칙 공유 | 07–08, 16 |
| `gameplay/actors/enemies/enemy_agent.gd` | `_on_damaged`, `drop_loot_and_remove` | 유효 피해의 연결과 사망 처리 여부 추적 | 19, 23–24, 33–34 |
| `gameplay/actors/player/player.gd` | `PlayerActor.has_current_life` | 채집 시 actor와 runtime 생명 확인 | 03, 05 |
| `world/adventure/adventure_region.gd` | `_ready`, `_create_gather`, `_try_gather` | 오프라인 실입력 연결과 공통 권위 처리, 기존 소비 방송 재사용 | 01–06 |
| `world/multiplayer/enemy_spawn_manager.gd` | `_spawn_definition`, `_on_enemy_finished` | 콜백 세대와 연결 확인, 호출자에게 알리기 전 엔티티 회수 | 19, 23–24, 33 |
| `world/multiplayer/loot_spawn_manager.gd` | `server_try_pickup` | 귀속·성공 확인 후 가방 변경 관찰보다 먼저 진행 반영 | 20, 23, 26 |
| `tests/integration/test_offline_quest_journey.gd`, `tests/integration/test_offline_quest_journey.gd.uid` | `run`, `_press_target`, `_verify_next_field`, `_check_death_sources`, `_verify_pickup_save`와 UID | 실제 씬·입력·성공 이벤트·저장 경계를 회귀 검사 | 01–06, 19, 21–23, 26, 35 |
| `tests/unit/test_quest_event_contract.gd`, `tests/unit/test_quest_event_contract.gd.uid` | `run`, `_test_dispatch`와 UID | 반복·포화, 출처·순서·정리 검사 | 07, 09–18, 23–25, 39 |
| `tests/test_runner.gd` | `_ready`, `run_all` | 두 테스트 기본 등록과 좁은 재실행 옵션 제공 | 35, 37–38 |
| `tests/unit/test_gameplay_notifications.gd` | `_test_host_routing` | 기존 원격 알림 fixture에 실제 연결 신원 설정 | 17, 22 |
| `tests/unit/test_multiplayer_quest_scope.gd` | `_test_snapshot_validation` | 잘못된 범위·진행·플래그·개인/공유 owner 검사 보강 | 11, 29, 34 |
| `tests/integration/multiplayer_probe.gd` | `_ready`, `_process`, `_on_session_synchronized`, `_pickup_server_state_ok` | 실제 처치 귀속, 습득 경합, 클라이언트 양 facade와 재접속 검증 | 17, 19, 30–32, 34 |
| `tests/integration/multiplayer_world_runtime_probe.gd` | `_run_host_scenario`, `_command` | 동일 마커 다중 요청과 원본 수량 비교 | 03–06 |
| `tests/integration/multiplayer_forest_probe.gd` | `_run_host_scenario`와 후속 교차 월드 검사 | 현실의 두 월드에서 같은 종류와 같은 entity ID로 각각 처치 | 24, 33 |
| `tools/test_multiplayer_forest.py` | 역할별 프로세스 시작 | 기존 `user_environment`로 사용자 데이터 격리 | 33 |
| `tools/test_multiplayer_local.py` | 역할별 프로세스 시작 | 같은 방식으로 호스트·클라이언트 데이터 분리 | 30–32 |
| `tools/test_multiplayer_world_runtime.py` | 역할별 프로세스 시작 | 같은 방식으로 runtime probe 데이터 분리 | 03, 06 |
| `tools/test_multiplayer_worlds.py` | 역할별 프로세스 시작 | 같은 방식으로 world probe 데이터 분리 | 24, 34 |
| `docs/architecture.md` | 이벤트 구조 | 권위·runtime 출처 기록 | 14, 23 |
| `docs/session_architecture.md` | GameSession 지도 | 이벤트 검증·구독 책임 기록 | 24–25 |
| `docs/testing.md` | 제한 테스트 옵션 | 실제 채집 여정과 입력 계약 실행 방법 기록 | 35, 37 |
| `docs/quest_achievement_system_design.md` | STEP 1 설계 | 기준 분석 원본 포함 | A |
| `docs/quest_achievement_step2_report.md` | 이 문서 | 결과, 근거, 준비 상태 기록 | 01–40 |

## E. 검증 결과

### 로컬 Windows 전체 검사와 저장

고정 Godot 실행 파일을 넘긴 `python tools/check_project.py --godot <godot>`의 기준선(`baseline.log`)과 최종(`release-final.log`) 결과다.

| 프로세스 | 기준 종료 코드 / marker | 최종 종료 코드 / marker |
|---|---|---|
| Editor import | 0 / import 종료, 별도 필수 marker 없음 | 0 / 동일 |
| Content validator | 0 / `CONTENT VALIDATION PASS (37 resources)` | 0 / 동일 |
| Sprite validator | 0 / `SPRITE PIPELINE VALIDATION PASS` | 0 / 동일 |
| Test Runner | 0 / `TEST PASS: 7055 assertions` | 0 / `TEST PASS: 7150 assertions` (+95) |
| Restart write | 0 / `TEST PASS: 1 assertions` | 0 / 동일 |
| Restart read | 0 / `TEST PASS: 25 assertions` | 0 / 동일 |
| Boot smoke | 0 / 60프레임 종료, 별도 필수 marker 없음 | 0 / 동일 |

두 실행 모두 `ALL PROJECT CHECKS PASS`로 끝났다. 오류 경로를 검사하는 기존 fixture는 프로필 백업 쓰기 실패, 잘못된 접속·스냅샷을 의도적으로 기록한다. 최종 GDScript·리소스 오류, 신규 엔진 경고, leak, timeout은 확인되지 않았다. 새 Test Runner 항목은 단위·facade 1개와 실제 Scene 통합 1개다. 기존 snapshot 검증, 알림 fixture, 실제 멀티플레이 probe 3개를 보강했다. `--quest-events-only`로 30개 집중 검사가 통과했다.

릴리스 경계 Python 단위 테스트는 58개가 통과했다(`release-python-final.log`). 초기 로컬 실행에서는 작업 환경이 주입한 Git 설정과 임시 저장소 fixture가 충돌해 8개가 준비 단계에서 실패했다. 이 테스트 프로세스에서만 `GIT_CONFIG_COUNT`를 제거한 뒤 전부 재실행했다. 저장소 설정과 기존 테스트는 수정하지 않았다.

저장 회귀에는 기존 v1–v4 마이그레이션 fixture, v5 쓰기·복원, 개인·공유 완료와 보상 수령, 슬롯 및 ItemInstance ID, detached 플레이어, Host Saved Game, 백업·프로필 복구, load 실패의 live 세션 유지가 포함된다. `test_save_migration.gd`, `test_save_v4.gd`, `test_save_backup_recovery.gd`, `test_save_identity_recovery.gd`, `test_host_saved_game.gd`, `test_inventory_persistence.gd`와 프로세스 재시작 검사를 사용했다. `test_reward_save_boundary.gd`는 그대로 실행했고, 신규 여정은 시설 창고 신호와 현장 습득 가방 신호에서 이어지는 동기 저장을 검증했다.

### Windows 실제 창

- `--quest-journey-only`에서 59개 통과. 공식 Windows 엔진, 실제 OpenGL 3.3과 RTX 3070을 사용한 게임 창에서 Godot viewport에 마우스·키 입력을 넣었다. 이동 시간 제어를 위해 actor 위치를 테스트가 설정하고, 해당 위치의 물리 타깃 선택과 입력 경로를 사용했다.
- 새 게임 → Milo → `sewer_supplies` → 하수구 → 배포된 채집 마커 두 곳에서 고철 각각 2개 → HUD 수집 3/3 → 탈출 지점으로 귀환 → Workbench 레벨 1 → 완료 → Milo에서 두 번 상호작용해 `mushroom_stew` 1개 → 저장·불러오기 후 완료·수령 유지까지 확인했다. 두 번째 원정에서 0획득·부분 획득·소비 차단과 실제 적 사망도 확인했다.
- 같은 렌더러에서 `--inventory-ui-only` 169개 통과. 인벤토리 입력 점유와 닫은 뒤 게임 입력 복구, 공격·회피, ESC 취소·pause·재개, 기존 상태 메시지, 실제 아이템 취급을 검증했다. 습득 저장 경계는 실제 월드의 `LootSpawnManager`에서 검증했다. 로그는 `windows-journey-final.log`, `windows-input.log`, 화면 증거는 `inventory.png`다.
- 최종 코드 커밋에서 D3D12 Forward+ 실제 창으로 두 검사를 다시 실행해 각각 59개와 169개, 종료 0을 확인했다. `final-render-journey.log`, `final-render-inventory.log`.

### ENet 실제 프로세스

단일 PC에서 독립 Godot 호스트와 1·2·3개 클라이언트를 실행했다. 각 role에 격리된 사용자 데이터와 프로필을 사용했다. 성공한 하네스는 요구 역할 marker와 프로세스 정상 종료를 모두 확인했다.

| 로컬 하네스 | 인원 / 역할과 결과 |
|---|---|
| `test_multiplayer_local.py` | 2·3·4인, 호스트 및 각 클라이언트 성공. B 실제 처치 1건, B의 PERSONAL과 공용만 증가, 전리품 경합의 실제 수령자 1명과 공용 집계 1건, 양 클라이언트 facade 거절, 동일 영속 신원 재접속 |
| `test_multiplayer_worlds.py` | 2·3인, 호스트 및 각 클라이언트 성공. 월드별 인원·진입·복귀·disconnect와 관찰 범위 |
| `test_multiplayer_world_runtime.py` | 2·3인, 호스트 및 각 클라이언트 성공. 동시 채집 요청 중 실제 지급과 같은 owner·amount 원본 1건, 나머지 요청은 수량 증가 없음 |
| `test_multiplayer_forest.py` | 2·3인, 호스트 및 각 클라이언트 성공. Forest/Sewer의 `entity=3` 두 사망, PERSONAL 각 +1 및 공유 +2 |
| `test_multiplayer_authority.py` | 2·3인, 호스트 및 각 클라이언트 성공. 서버 sender와 월드 범위, 참가자별 실행 검증 |
| `test_multiplayer_restart.py` | 2인 valid·invalid, 3인 valid. seed host와 각 seed client, 새 restore host와 각 reconnect client에서 저장·소유권·복원 검증 성공. 2인과 3인 valid의 초기 종료 예외는 F에 기록 |
| `test_multiplayer_protocol.py` | 2인, 호스트와 클라이언트에서 다른 프로토콜 거절 |
| `test_multiplayer_disconnect.py --ipv6 require` | 호스트 종료·클라이언트 복귀와 메뉴 입력 검증 성공 |

### 원격 GitHub Actions

코드 커밋의 첫 실행에서 Linux `headless`, Windows `windows-build`, `windows-editor-e2e`, EXE content·ENet 및 headless lifecycle이 통과했다. Windows rendered lifecycle의 B `assert_motion`에서 새 호스트 D의 로컬 이동은 통과했지만, B의 관찰 프레임 77개에 이동 snapshot이 한 번도 적용되지 않았다. 관찰 최대 프레임 간격은 284 ms였다. 하네스는 `FIXTURE_FAIL`, 종료 1을 반환했고, 종합 `windows-demo`도 실패했다. STEP 2 이전에도 같은 형태의 관찰 실패가 기록되어 있다. 둘의 원인이 같은지는 확정하지 않았다. 스냅샷 빈도, 테스트 판정, 시간 제한을 바꾸지 않고 같은 코드 커밋의 실패 작업을 다시 실행했다. [첫 실행의 실패 작업](https://github.com/wolfy03/ReturnToCage/actions/runs/47102951220/job/144244124315) · [기존 런타임 안정화 기록](runtime_stabilization.md#710-남은-것--원인을-확정하지-못한-실패)

첫 실행에서 받은 EXE의 SHA-256 `43fc45ea9951ec733821883aace78556a8cf9aabfd28aeeec94aaa9aa2521276`이 CI 증거와 일치했다. 그 EXE는 Windows 로컬 실제 창에서 기본 렌더러와 Compatibility 렌더러 모두 호스트 교체·이동 관찰 단계를 완료했다. 두 실행 모두 세 프로세스 유지 및 IPv4·IPv6 검사를 포함해 `SESSION LIFECYCLE RECOVERY PASS`로 정상 종료했다. `ci-candidate-local-default.log`, `ci-candidate-local-rendered.log`.

같은 run의 attempt 2에서는 rendered lifecycle이 `PASS exit=0`으로 통과했다. 하지만 동일 이름의 최초 실패 증거와 새 통과 증거가 함께 남아 `windows-demo`가 이전 `validation.json`의 실패를 보고 종료 1을 반환했다. 해당 run 전체 결과는 실패다. 보고서 커밋을 포함한 새 push의 검증은 아래 브랜치 링크에서 추적한다. [성공한 rendered 재실행](https://github.com/wolfy03/ReturnToCage/actions/runs/47102951220/job/144246939876) · [실패한 종합 job](https://github.com/wolfy03/ReturnToCage/actions/runs/47102951220/job/144250114419) · [브랜치의 Godot validation](https://github.com/wolfy03/ReturnToCage/actions/workflows/godot.yml?query=branch%3Afeature%2Fquest-achievement-step2-event-foundation)

STEP 2.1에서 새 push의 결과를 재확인했다. `a22d21c70e86df97c55d61da96fb3126ae718f46`의 run `47105804375`는 Linux와 Windows 7개 job이 모두 성공했다. 게시 EXE의 manifest 대상과 실제 SHA-256도 일치했다. [최종 STEP 2 Godot validation](https://github.com/wolfy03/ReturnToCage/actions/runs/47105804375)

## F. 수명주기, 비용 및 엔진 종료 오류

- 목표 포화 상태의 서로 다른 128건에서 추가 소비자 128회, 모델 변경 0회, facade 변경 0회, revision 증가 0을 확인했다. 동일 사건이 목표 두 개를 바꾸는 경우의 변경 통지는 한 번이다.
- 새 세대에서 별개 출처 256건이 누락 없이 통과했고 세션 재생성과 소비자 정리를 32회 검사했다. 재진입한 동일 원본과 전달 사본, 이전 세션·연결·월드의 미제출 결과는 0건이다. 새 원정의 마커, 다른 월드의 같은 entity ID는 별개로 반영됐다.
- 처리 후 대기 큐는 비어 있고 완료 출처 목록은 0개다. WeakRef 확인으로 마지막 외부 참조 해제 후 원본이 유지되지 않는 것을 확인했다. 실행 비용은 현재 활성 퀘스트와 구독자 수, 동기 재진입으로 쌓인 대기량에 비례한다. 자동 프레임 처리, 신규 RPC, 장기 사건 로그가 없다. 힙 바이트는 계측하지 않았다. 이후 상태가 더 큰 소비자를 붙일 때는 콜백 지연과 큐 최대 깊이를 측정할 가치가 있다.
- 최초 로컬 2인 valid 멀티플레이 재시작에서 `seed-host`는 `RESTART PROBE SEED SAVED 2 PLAYERS` 이후 `3221225477`(`0xC0000005`)로 종료됐다. Godot은 `4.7.2.stable.official.ed1daf0bf`, 명령은 `python tools/test_multiplayer_restart.py --godot <godot> --players 2 --scenario valid`였다. 다른 seed client의 완료 marker가 있었고 assertion·기능·timeout·leak 실패가 없었다. 해당 **seed-host 종료**를 `KNOWN_ENGINE_CRASH`로 분류한다. 하네스는 최초 실행을 실패(1)로 기록했고 그 실행의 복원 단계는 시작되지 않았다. 한 차례 동일 명령을 재실행해 종료 0과 seed·restore·client 성공을 확인했다. 최초 `enet1-restart--players-2-scenario-valid.log`, 재실행 `enet2-restart--players-2-scenario-valid.log`. 이 기록으로 코드와 native 종료의 인과는 확정할 수 없다.
- 최종 코드의 로컬 `python tools/test_multiplayer_restart.py --godot <godot> --players 3 --scenario valid`에서 같은 엔진 버전의 `seed-client-B`가 자신의 `RESTART PROBE CLIENT B SEED COMPLETE` 뒤 `3221225477`로 종료됐다. B의 프로세스·엔진 로그에 별도 기능 실패 표시는 없어 이 프로세스 종료를 `KNOWN_ENGINE_CRASH`로 분류했다. **하네스 실행은 실패(1)** 했고, 호스트 로그에 seed 저장과 두 클라이언트 완료 이후의 별도 ENet 채널 종료 오류(`Unable to send packet on channel 0, max channels: 0`)가 있었다. 최초 `final-enet-restart--players-3--scenario-valid.log`, 동일 명령 1회 재실행 `final-enet-restart-3-retry.log`는 정상 종료 0과 복원 통과다. 기준 master를 독립 아카이브로 가져와 같은 명령을 3회 실행한 결과는 모두 정상 종결이었다. 현재 변경과의 인과는 확인되지 않았으며 해당 관측을 보존한다.
- STEP 1의 `--editor --quit`에서 성공 marker 전에 발생했던 접근 위반은 기존 `UNKNOWN_NATIVE_CRASH` 기록으로 남는다. 이번 로컬 기준선과 최종 Editor import는 모두 종료 0이었다. 중간의 HUD fixture와 신원 fixture 테스트 오류는 각각 올바른 teardown과 유효한 월드 이동으로 수정 후 최종 suite에 남겨 검증했다.

## G. STEP 3 준비와 범위

공통 이벤트 등록 위치는 `GameSession.subscribe_gameplay_events`다. 향후 AchievementSystem은 세션 구성 시 구독을 연결하고 초기화·로드 후 다시 연결할 수 있다. 퀘스트 활성 상태와 관계없이 승인된 성공을 받아 플레이어의 영속 `player_id`에 귀속시키고, 퀘스트 상태에서 분리된 통계·달성을 소유하는 것이 설계 방향이다. STEP 3의 모델·콘텐츠 변경 후보는 업적 정의 Resource와 조건·카테고리·비공개 규칙, 레지스트리 검증, 개인 플레이 통계 및 달성 모델, 저장·동기화와 선택 보상 거래다.

부분 획득 잔량, 파티 처치 기여, 개인 발견 방문, 반복 회차 이력과 후속 보상 거래, 업적 보상 정책과 소유 범위는 제품 결정으로 남아 있다. 목표 ID 저장, 단계형 목표, 회차·수령 누계, 대화 이벤트와 추가 7종 운영 생산자, 실제 업적 상태·영속 통계, 신규 UI·Python 에디터, Save v6 및 Protocol v21을 도입하지 않았다.

## H. 필수 완료 매트릭스

로그 이름은 Windows 검증 폴더 `D:/Godot_Project/ReturnToCage/validation/quest-event-step2-6a4979d`를 기준으로 표기했다. 일부 원래 하네스는 마커를 각 프로세스 로그에 남기며 실행기 종료 코드로 전체 성공을 확인한다.

| ID | 검증 | 판정 | 근거 |
|---|---|---|---|
| S2-01 | 수정 전 오프라인 채집 결함 | PASS | 실제 상호작용에서 아이템·목표가 각각 기대 2, 관측 0. `red-gather.log` |
| S2-02 | 오프라인 실제 채집 | PASS | 동일 경로 수정 후 27개, 최종 여정 59개 통과 |
| S2-03 | 오프라인·호스트 공통 검증 | PASS | 공통 `_try_gather`, Windows 여정 및 world runtime 2·3인 |
| S2-04 | 실제 획득량 | PASS | 마커별 양수 2, 부분 획득 1, ENet 수령자 수량 일치 |
| S2-05 | 실패 시 이벤트 0건 | PASS | 0용량, 거리·사망·타 월드·권위 거절, 경쟁 실패 |
| S2-06 | 중복 채집 방지 | PASS | inventory 신호 재진입·거듭 활성화·멀티 경합 |
| S2-07 | enum 숫자 호환 | PASS | `test_quest_event_contract.gd`가 0~4 검증 |
| S2-08 | 기존 .tres 호환 | PASS | 기존 등록 37개, 배포 퀘스트 Windows 실행 |
| S2-09 | 퀘스트 시작 및 선후행 | PASS | Test Runner의 기존 Quest/Facility·범위 검사와 새 반복 회귀 |
| S2-10 | 반복 퀘스트 | PASS | 완료·수령 이후 재수락, 초기화 및 실제 재완료 필요 |
| S2-11 | 개인·공유 소유권 | PASS | scope·보상 경계와 ENet 개인 양성/음성 대조 |
| S2-12 | 보상과 재시도 | PASS | `test_reward_save_boundary.gd`, 범위 검사, Milo 중복 수령 거절 |
| S2-13 | 포화 목표 변경 방지 | PASS | red/green 포화 재현, 128건의 revision 증가 0 |
| S2-14 | 복수 소비자 | PASS | 공용·개인과 추가 소비자 및 사본 데이터 격리 |
| S2-15 | 퀘스트 미수락 사건 | PASS | facade 단위 검사, 현재 진행량의 소급 적용 없음 |
| S2-16 | 잘못된 입력 | PASS | null, enum, ID, 대상 종류, 수량 범위, 신원·세대 검사 |
| S2-17 | 권위 없는 입력 거절 | PASS | 실제 ENet 클라이언트의 신규·기존 facade 0건 |
| S2-18 | owner 없는 처치·수집 거절 | PASS | facade 단위 검사와 오프라인 환경 사망 |
| S2-19 | 실제 적 사망 1회 | PASS | Actor 죽음·재진입과 ENet 개인/공유 귀속 |
| S2-20 | 버린 아이템 재습득 제외 | PASS | `test_inventory_drop.gd`에서 실제 드롭 습득 대 일반 현장 습득 |
| S2-21 | 최초 탈출 지점 발견 | PASS | 하수구 입장과 동일 지점 재접근 후 `DISCOVER_POINT` 1건 |
| S2-22 | 시설 실제 업그레이드 | PASS | Workbench 레벨 1과 성공 사건 1건, 권위·알림 테스트 |
| S2-23 | 재진입·중복 차단 | PASS | 채집·습득·사망 재진입, 원본 재제출과 별개 FIFO |
| S2-24 | 월드·세션별 사건 구분 | PASS | 월드 이동·연결·세션 세대 검사, 재진입 채집과 교차 월드 |
| S2-25 | 세션 reset·signal 수명 | PASS | 32회 초기화·재구독, 기존 lifecycle·Host Saved Game |
| S2-26 | 동기 저장·보상 일관성 | PASS | 창고·가방 observer save, 보상 ledger 복원 및 중복 차단 |
| S2-27 | v1–v5 호환 | PASS | 기존 마이그레이션·복구 fixture, 신원 및 프로세스 재시작 |
| S2-28 | Save v5 구조 유지 | PASS | v5 공유·개인 저장과 round trip, 새 필드 없음 |
| S2-29 | Protocol v20 유지 | PASS | v20 양단 성공, 버전 불일치 거절, snapshot 유효성 |
| S2-30 | 실제 2인 ENet | PASS | `test_multiplayer_local.py --players 2` |
| S2-31 | 실제 3인 ENet | PASS | `test_multiplayer_local.py --players 3` |
| S2-32 | 실제 4인 ENet | PASS | `test_multiplayer_local.py --players 4` |
| S2-33 | 별개 월드 권위 사건 | PASS | Forest/Sewer 같은 entity 번호의 두 정상 사건 |
| S2-34 | 재접속·snapshot 재전송 | PASS | owner-private reconnect, fresh reconnect, stale attachment 거절 및 프로세스 복원 |
| S2-35 | Windows 기존 퀘스트 E2E | PASS | 렌더링 창 59개, 기존 고철·시설·보상·저장 여정 |
| S2-36 | Windows HUD·인벤토리 입력 | PASS | 기존 HUD 3/3·1/1과 실제 창 UI 169개 |
| S2-37 | Project Check | PASS | 최종 7개 프로세스 정상 종료, 전체 7,150 assertions |
| S2-38 | GitHub Actions | PASS | 최종 STEP 2 커밋의 run `47105804375`가 종합 job까지 통과했다. 최초 run `47102951220`의 attempt 1·2는 FAIL로 보존한다. |
| S2-39 | dedup 상태·메모리 관리 | PASS | WeakRef 회수, 큐 비움, 과거 출처 보관 0개 |
| S2-40 | 후속 STEP 범위 제외 | PASS | 코드·리소스 diff, Save 5 및 Protocol 20 유지 |

STEP 2 결과는 `PASS_WITH_KNOWN_ENGINE_ISSUES`다. 원격 게이트는 후속 push에서 통과했다. STEP 3의 기존 준비 판정은 `READY_WITH_CONDITIONS`이며 G의 제품 결정과 영속 소비자 거래 경계는 STEP 2.1에서 이어서 검토한다.
