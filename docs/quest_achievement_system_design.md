# 퀘스트·도전과제 시스템 설계 — STEP 1

2026-12-02 KST 기준. `git ls-remote origin refs/heads/master`로 확인한 분석 기준은 **`6a4979dc058f7826299ac63c444cb3e0b6388ab2`**이다. 원격 저장소는 `wolfy03/ReturnToCage`, 작업 시작 시 로컬 master의 HEAD는 `8a24f91650d5a9dd7edd983694dcea1cdc7b27ca`였다. origin/master를 fetch하고 60커밋 fast-forward하여 로컬 master와 원격 SHA가 일치함을 확인했다. 아래 경로와 심볼은 이 SHA 기준이다. 엔진 핀은 `.godot-version`의 4.7.2, 프로젝트 기능 수준은 4.7, 대상은 Windows GDScript 싱글 및 호스트 포함 최대 4인이다.

**결론.** 기존 퀘스트에는 선후행, 복수 목표, 자동 완료, 수동 수령, 수령 후 반복 수락, 소유자별 저장·복제가 있다. 필요한 작업은 이 경로를 NPC와 저널에 연결하고 회차 이력을 보강하는 것이다. 도전과제에는 별도의 개인 상태와 판정 서비스가 필요하다. 두 서비스의 유일한 입력 경계는 호스트 또는 오프라인 권위가 실제 결과를 확정한 뒤 호출하는 `GameSession.report_gameplay_event()`로 정한다. 아래에서 ‘현재’는 기준 커밋의 동작, ‘설계’와 STEP 2 이후는 구현 제안이다.

## 1. 현재 코드와 의존성

### 수락에서 표시까지

| 경계와 실제 파일 | 현재 호출·책임 | 보존하거나 보완할 계약 |
|---|---|---|
| 등록 — `autoload/content_registry.gd`, `data/definitions/quest_definition.gd`, `data/definitions/quest_objective_definition.gd` | `reload_all → _scan_directory → _register_resource → validate_all → validate_definition`. `res://data/content`의 Resource를 정렬·재귀 검색해 전역 ID로 조회한다. 목표는 중첩 Resource다. | ID 중복·빈 ID, 목표 수/타입·대상, 선후행 종류·scope, 보상 배열 길이·아이템·음수를 기존 검증기가 검사한다. 목표별 영속 ID와 그래프 검증이 없다. |
| NPC — `gameplay/components/interaction_component.gd`, `gameplay/components/interaction_target.gd`, `world/settlement/settlement.gd` | `try_interact → interact → activated → _create_npc`의 Milo 콜백. 공유 사전에 `sewer_supplies`가 없으면 시작, 있으면 수령을 시도한다. 인자 `_actor`를 사용하지 않는다. | NPC 제공 목록, 대상 플레이어 식별, 수락과 보고를 구분하는 선택 UI가 없다. 클라이언트의 직접 facade 호출은 권위 검사에서 거부된다. |
| 서비스 구성 — `autoload/game_session.gd` | `_create_quest_system`이 `ProgressionState`, `SettlementState`, registry, `get_player_state_by_player_id`를 주입한다. `SettlementCommandService`에도 `report_gameplay_event`를 주입한다. `start_quest`, `report_quest_event`, `report_gameplay_event`, `claim_quest_reward_result`가 권위 facade다. | 서비스 자체는 네트워크를 모른다. 로컬 actor 기본값은 싱글 호환용이다. 원격 요청 경로에는 해석이 끝난 신원을 명시한다. |
| 조건 — `core/services/progression_service.gd`, `core/services/quest_system.gd` | `start_quest → check_quest_start → QuestState.initialize → set_quest_state → _notify`. 일반 선행은 완료, follow-up의 모든 부모는 수령까지 요구한다. 부모 수령 후 자식 시작을 시도한다. | PERSONAL은 세 scope를, PARTY는 PARTY/WORLD를, WORLD는 WORLD만 선행으로 가질 수 있다. 후속 시작 실패는 부모 지급을 되돌리지 않는다. 이후 eligibility 재평가 경로가 필요하다. |
| 목표 — `core/models/events/gameplay_event.gd`, `core/models/quest_state.gd` | `QuestSystem.report → QuestState.apply_event`. 공유 활성 레코드와 actor 개인 레코드를 순회한다. 같은 type·target의 모든 목표를 한 번에 올려 상한을 적용하고 전체 AND를 만족하면 `completed`가 된다. 완료 상태는 추가 이벤트를 무시한다. | 현행 목표는 병렬이며 진행 배열은 정의 순서에 종속된다. 일부 목표만 포화된 경우 같은 이벤트에도 `updated=true`여서 값 변화 없이 revision/표시 갱신이 발생한다. |
| 수령 — `QuestSystem.claim_reward` | `begin_reward_claim → destination.begin_update → InventoryModel.exchange → finish_reward_claim → end_update → _notify → start_quest(follow_up)`. 공간과 아이템 인스턴스 발급을 포함한다. 실패는 잠금을 풀고 재시도할 수 있다. | PERSONAL은 해당 플레이어 일반 가방, PARTY/WORLD는 정착지 공용 창고 1회. 공유 보상을 누가 눌렀는지와 지급처는 별개다. 저장 관찰자가 동기 호출돼도 지급과 수령 플래그가 함께 보여야 한다. |
| 상태 — `core/models/session/progression_state.gd`, `core/models/session/personal_progression_state.gd` | `get_quest_state/set_quest_state`가 scope로 사전 선택. `quest_states`는 `shared_quest_states`의 별칭. `personal_progression[player_id].quest_states`는 개인 사전. `bump_quest_revision/accept_quest_revision` 키는 owner와 quest ID 조합. | PARTY와 WORLD 모두 이 저장 세계 전체의 단일 레코드다. 현재 원정 인원·맵·파티별 인스턴스 분리는 없다. `shared_revision`은 해금용으로 퀘스트 revision과 독립이다. |
| 복제 — `core/boot.tscn`, `world/multiplayer/quest_replication_service.gd`, `core/models/network/quest_state_snapshot.gd` | `quest_mutated → GameSession._on_quest_mutated → quest_state_changed → _on_quest_state_changed → _receive_snapshot → from_payload → apply_quest_network_snapshot`. 부트의 `NetworkServices/QuestReplicationService`는 월드 씬과 독립이다. | owner 개인 또는 모든 ready 원격 peer에 reliable 전송. ready 시 `quest_snapshots_for_player`가 공유+본인 전체를 재전송한다. DTO는 정의/scope/owner/진행 범위/완료 일관성, mirror는 revision을 검사한다. |
| 저장 — `autoload/save_manager.gd`, `core/serialization/session_snapshot.gd`, `autoload/game_session.gd` | `export_persistent_state → progression.to_save_dict/personal_to_save_dict → QuestState.to_dict`. 실제 파일 로드는 `migrate → prepare_persistent_restore → SessionSnapshot.build_persistent → restore/restore_personal → apply_persistent_snapshot`. | 현재 quest ID, 위치 기반 progress, completed, reward_claimed만 저장한다. staging에서 shared와 모든 owner를 검증한 뒤 세션 모델을 설치하고 서비스를 다시 연결한다. |
| 표현 — `ui/game_hud.gd`, `core/services/gameplay_notification_service.gd` | `quest_changed → refresh_all`과 0.2초 갱신. 공유 목록의 목표별 현재/필요 수를 보여 준다. `notify_player/notify_shared`는 한 줄 status 및 대상 전달을 담당한다. | PERSONAL이 HUD에 빠져 있고 수령한 퀘스트도 완료 시 Milo 안내가 남는다. 현재 추적 선택·저널·달성 이력 없음. |

**실제 예.** 배포된 `data/content/quests/sewer_supplies.tres`는 PARTY, `rusty_scrap` 3개와 `workbench` 업그레이드 1회가 필요하고 `mushroom_stew` 1개를 창고에 지급한다. 설명에 “Secure”가 있지만 카운트는 원정 귀환이 아니라 획득 시점이다. `repeatable=true`이면 완료 **그리고** 수령한 경우에만 같은 ID로 새 상태를 만들어 0부터 시작한다. 엔진 테스트가 이를 실제 호출한다. 배포 샘플은 비반복이며 Milo 분기는 이미 존재하는 완료 레코드에 대해 다시 시작을 요청하지 않는다. 과거 회차와 횟수는 새 상태로 교체될 때 사라진다.

### 게임플레이 결과의 출처

현재 `GameplayEvent`는 RefCounted이며 `QuestObjectiveDefinition.ObjectiveType`과 `actor_player_id, target_id, amount`를 가진다. 기존 수치 0~4는 차례로 COLLECT_ITEM, KILL_ENEMY, DISCOVER_POINT, UPGRADE_FACILITY, TALK_TO_NPC다. `kill_enemy`와 `collect_item`은 생성 헬퍼다. 다음 표에서 신규는 **이벤트가 없는 경우**를 뜻한다. 기존 게임플레이 자체는 그대로 활용한다.

| 입력 | 실제 파일·성공 지점 | 집계 설계 및 현재의 예외 |
|---|---|---|
| KILL_ENEMY | `gameplay/actors/enemies/enemy_agent.gd`의 `_on_damaged/_on_died` → `dead_state.gd` → `drop_loot_and_remove → finished` → `world/multiplayer/enemy_spawn_manager.gd::_on_enemy_finished` → `GameSession.record_enemy_kill_for_world` | 기존 death guard와 등록된 엔티티 확인을 재사용한다. 원정 `record_kill`은 환경 사망도 기록할 수 있으나 빈 actor는 퀘스트 처치로 인정하지 않는다. 현재 귀속은 마지막으로 확인한 플레이어 피해다. 이후 환경 피해가 와도 이전 ID가 남을 수 있어 ‘마지막 일격’과 의미가 다르다. |
| COLLECT_ITEM | `world/multiplayer/loot_spawn_manager.gd::server_try_pickup`은 권위·월드·거리·생명·소유 엔티티·claim 상태 확인 후 exchange/despawn하고 실제 수량을 보고한다. `world/adventure/adventure_region.gd::_try_gather → GameSession.collect_adventure_loot_for_peer`와 호환 `collect_adventure_loot`는 `result.changed`만 보고한다. | 미확보 전리품으로 들어간 시점도 수집이다. 플레이어가 버린 loot의 재습득은 `dropped_from_inventory`로 이미 제외한다. 채집 요청·수신 표시·보상·제작 출력·창고 이동·귀환 정산에는 수집을 추가하지 않는다. 채집 일부만 들어간 경우 현 코드는 양수이면 노드를 소모한다. |
| DISCOVER_POINT | `world/adventure/escape_point_2d.gd::_process`가 같은 부모의 살아 있는 권위 actor 근접을 검사 → `GameSession.discover_escape[_for_peer] → AdventureSession.discover_escape`가 처음 true일 때 보고 | 지점 목록은 해당 원정 인스턴스 공유다. 최초 발견자만 개인 기여, 공유는 1회. 두 번째 방문자에게 개인 방문 업적이 필요하면 별도 방문 결과가 필요하다. 오프라인 `finish_adventure`는 영속 발견 목록에 병합하지만 `finish_player_adventure`에는 대응 병합이 보이지 않는다. |
| UPGRADE_FACILITY | `world/multiplayer/settlement_replication_service.gd::_server_receive/_server_execute → GameSession.execute_facility_upgrade_command → core/services/settlement_command_service.gd::try_upgrade_facility` | `ProgressionService.facility_check`, 비용 지불, 레벨 변경, unlock flag 반영 후 actor에게 업그레이드 1회. 목표량은 변경 횟수다. “레벨 N 도달” 조건은 레벨 조회와 구별한다. |
| TALK_TO_NPC | 목표와 주민 ID 검사만 존재. `world/settlement/settlement.gd::_create_npc`에는 대화 성공 이벤트 없음 | 새 호스트 대화 승인 1회당 1. 같은 대화에서 창 갱신·수락·보고 버튼마다 재발행하지 않는다. 오프라인도 동일한 검증 함수를 사용한다. |
| CRAFT_ITEM (신규) | `SettlementCommandService.try_craft → core/services/crafting_service.gd::craft`의 storage exchange 또는 owner 가방 transfer 성공 | 실제 출력 item ID별 확정 수량. 하나의 recipe가 여러 종류를 출력하면 종류별 합산. 실패·preview는 0. 제작 횟수가 필요하면 별도 recipe 단위 조건을 정의한다. |
| COMPLETE_ADVENTURE (신규) | `autoload/game_session.gd::finish_adventure`(싱글)와 `finish_player_adventure`(멀티 개별 귀환) | NORMAL_ESCAPE/RETURN_ITEM_ESCAPE 결과가 확정된 참가자만 region당 1회. 정상적으로 pending storage에 보존한 경우도 성공. DEATH/ABORTED/접속 종료는 0. 기존 `adventure_finished(result, summary)`에는 actor가 없고 사망에도 쓰이므로 직접 구독해 집계할 수 없다. |
| COMPLETE_QUEST (신규) | `QuestState.apply_event` 전후 완료 전이 → `QuestSystem.report` | 소유자·quest·회차당 한 번. 목표 완료 시 발행하여 수령 재시도와 독립시킨다. 공유 완료 사실은 하나, 개인 통계 귀속은 3절 규칙. |
| DEFEAT_BOSS (신규 파생) | 위 KILL_ENEMY 확정점과 `EnemyDefinition`. 현재 보스 판정용 정식 필드 없음 | 안정된 적 정의의 명시적 보스 분류가 있을 때만 동일 처치 키에서 파생한다. 보스 1마리는 처치 1, 보스 처치 1. 표시명이나 씬 이름으로 판정하지 않는다. |
| PLAYER_DEATH (신규) | `GameSession.handle_player_death → DeathResolutionService.resolve` | 성공한 최초 death resolution에서만 본인에게 1. `is_current_life`, 캐시된 `death_result` 재반환, 부활·health mirror·이전 actor의 callback을 구별한다. |
| SURVIVE_DURATION (신규) | `GameSession._process`의 authority/ALIVE tick과 per-peer world/participation | 원정에 참여 중인 생존 플레이어의 시뮬레이션 시간만 누적. 개인별 부분초 이월 후 정수 초 단위 배치, 종료/사망/이탈 전 flush. 메뉴·일시정지·정착지·연결 끊긴 시간 제외. 기존 session 전체 `play_time_seconds`나 월드 경과시간으로 대체할 수 없다. |
| USE_ITEM (신규) | `core/services/player_item_command_service.gd::try_use_item`, `gameplay/actors/player/player.gd::consume_item` → `core/models/item_use_service.gd::use_item`. 귀환 씨앗은 `NetworkManager.complete_return_item` 및 `finish_player_adventure`의 별도 소비 경로 | 소모 및 효과 적용 성공분, 귀환 씨앗은 귀환까지 성공한 최종 소비만 집계한다. rollback·장비 장착·채널 시작은 0. 공통 소비 경계 한 곳에서 actor를 전달하고 상·하위 호출자가 이중 보고하지 않게 한다. |

**별도 확인할 싱글 채집 결함.** 오프라인 `AdventureRegion`은 일반 `configure`로 만들어진다. 활성화가 `NetworkManager.request_gather`로 가지만 이 함수는 server 또는 connected 분기만 있고, `_try_gather`는 server_runtime_mode만 허용한다. 서버 런타임도 ready host에서만 생긴다. 정적 호출 경로상 순수 싱글에서 채집 성공까지 연결되지 않는다. 수집 이벤트를 흉내내지 말고 오프라인 실제 액터·마커 검증과 획득 경로를 통합 테스트로 먼저 확인한다.

### 문서와 실행 코드의 차이

필수 문서 `CLAUDE.md`, `docs/codebase_map.md`, `docs/architecture.md`, `docs/session_architecture.md`, `docs/save_format.md`, `docs/multiplayer.md`를 대조했다. 종료 판정은 `docs/known_issues.md`를 따랐다.

- codebase map의 저장 절과 session architecture의 본문 일부는 여전히 v4·dense layout을 설명한다. 현재 `SaveManager.CURRENT_VERSION = 5`, 인벤토리는 인덱스 슬롯이다. 후자의 v5 추가 절 및 save format 문서와 일치한다.
- session architecture에서 후속 과제로 언급한 quest event decoupling은 부분적으로 이미 구현됐다. 실제 입력 객체와 facade가 있고 소비자는 QuestSystem 하나이며 이벤트 타입은 아직 퀘스트 enum에 묶여 있다.
- multiplayer 문서의 identity recovery 설명 중 game-save backup을 신원 출처에서 제외한 문장은 현재 `resolve_save_candidate`와 다르다. 유효한 primary가 우선이며 무효이면 검증된 backup의 v4/v5 player도 후보가 된다. 프로필 자체의 redundant backup과 구별한다.
- `CLAUDE.md`의 같은 월드 ready 규칙은 월드 액터/상호작용 결과에 적용한다. 실제 공유 퀘스트는 `all_ready_remote_peer_ids()`를 사용하여 **서로 다른 월드에도** 보낸다. `NetworkProtocol.VERSION`은 20이다.

## 2. 상태 소유권과 퀘스트 모델

한 호스트 저장 세계를 진행의 경계로 사용한다. 같은 프로필로 다른 저장 세계에서 시작하면 별개의 기록이다. 호스트는 모든 레코드를 디스크에 보관해야 하므로 ‘자기 기록만 조회’는 클라이언트로 전송하는 데이터와 호스트 자신이 보는 게임 UI에 적용된다. 운영체제에서 호스트의 로컬 저장 파일까지 숨긴다는 뜻은 아니다.

| 대상 | 소유 및 키 | 유일한 운영 중 쓰기 경계 | 저장 / 표시 |
|---|---|---|---|
| 공유 퀘스트, 해금 | `ProgressionState.shared_quest_states[quest_id]`, 기존 unlocked 목록 | 권위 QuestSystem, 해금은 기존 progression API로 일괄 갱신 | `shared.progression`, 모든 ready peer |
| 개인 퀘스트 | `ProgressionState.personal_progression[player_id] → PersonalProgressionState.quest_states` | 권위 QuestSystem이 확정된 actor에 적용 | `players[id].personal_progression.quests`, 본인만 |
| 개인 통계·달성 | 위 개인 모델이 소유하는 신규 `AchievementState` 한 개 | 신규 `AchievementSystem`이 사건을 평가하고 동일 거래 안에서 갱신 | `players[id].personal_progression.achievements`, 본인만 |
| 아이템·지급 | 기존 canonical PlayerState 가방 또는 SettlementState 창고 | 기존 InventoryModel 거래. 보상 출처가 각 도메인의 수령 영수증을 소유 | 기존 player/settlement 저장 및 복제 |
| 연결·순서·표현 | GameSession은 State/Service 구성과 세션 수명, NetworkManager는 peer ↔ player·월드·준비 상태, 저널은 로컬 선택과 focus를 소유 | 호스트의 신원 조회 / client의 mirror 적용 / UI의 로컬 설정 | peer_id, 중복 명령 캐시, network revision, Toast 큐는 런타임 한정 |

**정의.** `QuestDefinition`에 표시 분류 MAIN/SIDE, 시작 정책 NPC/AUTO/기존 명시 호출, 제공 NPC와 보고 NPC의 안정 ID, 보고 필요 여부, 명시적 해금 region/exit/flag 목록을 추가한다. 반복 여부는 독립적인 기존 `repeatable`로 표현한다. 선후행 ID 배열, 아이템 보상 배열과 scope를 그대로 사용한다. `QuestObjectiveDefinition`에 퀘스트 내 안정 `objective_id`, 기본 0의 `stage`를 더한다. 같은 stage는 AND, 다음 stage는 직전 stage 충족 뒤의 **다음 사건**부터 열린다. 모든 stage가 0인 기존 콘텐츠는 병렬 목표 동작을 유지한다. `sewer_supplies`는 Milo 수락·Milo 보고, 기존 목표·보상 그대로 매핑한다.

**런타임.** `QuestState`의 `progress/completed/reward_claimed` 및 거래 잠금을 사용한다. 제안 영속 필드는 `run_id`(퀘스트·소유자 내 양의 단조 정수), `completion_count`, `claimed_count`, `reported`, `progress_by_objective_id`다. 진행 배열은 정의 순서의 런타임 뷰로 생성하며 ID 맵과 독립 수정하지 않는다. stage는 목표 진행으로 계산한다. 완료 이력은 횟수와 현재 회차로 충분하며 모든 과거 이벤트를 저장하지 않는다.

| 전이 | 조건과 관찰 가능한 결과 |
|---|---|
| 미수락 → 진행 중 | 수락 정책·선행·부모 수령·owner 검사 후 기존 start 경로 한 번. 최초 run=1. UI의 ‘수락 가능’은 조건에서 계산한다. |
| 진행 중 → 목표 완료 | 마지막 stage 충족 시 completed=true, completion_count 증가, COMPLETE_QUEST 발행. 자동 완료는 여기까지다. 이전 수집이나 퀘스트 시작을 유발한 사건을 새 목표에 소급 적용하지 않는다. |
| 목표 완료 → 보고됨 | NPC 보고형은 승인된 NPC·거리·현재 run 확인 후 reported=true. 보고가 필요 없는 유형은 완료와 동시에 보고 조건 충족. 보고를 수령과 같은 대화에서 수행할 수 있다. |
| 보고 조건 충족 → 수령 | 수동 요청의 expected_run이 일치할 때 기존 잠금·거래로 지급. 보상 없는 정의도 명시적으로 마감 가능. 실패하면 완료/보고 상태를 유지한다. 성공하면 reward_claimed, claimed_count와 해당 회차 해금을 확정하고 후속을 평가한다. |
| 수령 → 다음 회차 | repeatable인 경우 **새 수락**으로 run 증가, 현재 진행/보고/수령만 초기화. 완료·수령 누계는 유지. AUTO 반복형은 명시적인 다음 시작 계기에서만 허용하고 같은 사건에서 재시작하는 조합은 등록 시 거부한다. |

현재 회차에 대해 `claimed_count ≤ completion_count ≤ run_id`, `reward_claimed ⇒ completed` 및 보고 조건 충족을 강제한다. 반복 재수락 뒤 선행 자격이나 이미 지불한 시설 해금이 사라지지 않도록 ‘과거 1회 이상 완료/수령’ 질의로 선행·부모·시설 검사를 통일한다. 공유 퀘스트에서 개인 후속을 즉시 시작하는 현재 동작은 수령자에게 적용된다. 전원 배포는 명시적 콘텐츠 정책이 결정되기 전까지 도입하지 않는다. 여러 부모는 모두 충족해야 한다. auto 시작은 새 게임, 신규 개인 attach, 관련 선행/해금 변화 직후에만 해당 후보를 재평가한다. 로드·재접속은 복원된 같은 회차를 다시 시작하지 않는다.

**지역·시설 해금.** 퀘스트 수령 성공에 결합한 공유 해금은 집합에 한 번만 반영하고 `mark_shared_changed`를 한 번 호출한다. `core/services/exit_service.gd::check`의 unlocked_exits/regions, required_flags, 시설 레벨과 지역 진입점 검사를 그대로 통과해야 통행할 수 있다. 시설은 `FacilityDefinition.prerequisite_quest_ids → ProgressionService.facility_check`를 재사용한다. 현재 검증은 퀘스트 타입만 확인하는데 런타임은 공유 사전만 조회하므로 PERSONAL 선행 시설은 열리지 않는다. 공유 시설·지역을 개인 완료 하나로 여는 정의는 거부한다. 개발 잠금은 유지한다.

## 3. 도전과제 모델과 이벤트 집계

**콘텐츠.** 신규 `AchievementDefinition extends ContentDefinition`은 id, title, description, category, hidden, `conditions: Array[AchievementConditionDefinition]`, 선택 아이템 보상을 갖는다. 조건 Resource는 고유 condition_id, 종류(누적 통계 임계값 / 특정 성공 사건 1회), event type, target 또는 명시적 전체 대상, 양의 threshold를 갖는다. 예를 들어 “하수도 생환자”는 `COMPLETE_ADVENTURE(sewer_region) ≥ 1`과 `COLLECT_ITEM(rusty_scrap) ≥ 3`을 모두 요구한다. 조건 간 기본 연산은 AND다. 1회 사건도 정규화한 키로 기억하므로 서로 다른 날 충족한 두 조건을 함께 인정한다.

**상태.** `AchievementState`에는 개인별 누적 `stats`(타입·대상별 정수), 승인된 단발 사건을 기억하는 `seen` 키, `unlocked[achievement_id]`(최초 달성 시각 UTC, 보상 상태 없음/대기/지급)을 둔다. schema에서 지원하는 키와 수치 범위를 고정하고 합계는 동일 정의에서 유도한다. 수집이 수락에 종속되지 않도록 안정된 통계 키는 해당 퀘스트나 업적이 없어도 집계한다. 목표 수치만 바뀌거나 새 업적이 추가되면 알려진 개인 통계에서 평가할 수 있다. 저장 전에 존재하지 않았던 통계는 추측하지 않는다.

**해금과 보상.** `AchievementSystem`은 사건별 관련 정의를 조회하고 미해금 정의만 평가한다. 최초 충족 때 owner+achievement_id 레코드를 먼저 확정하고 새 알림을 예약한다. 해금은 영구이며 조건 하향·정의 삭제·보상 실패로 취소하지 않는다. 선택 보상은 개인 일반 가방에 기존 exchange로 지급한다. 공간 부족이면 해금 완료와 보상 대기를 함께 남기고, 본인 저널에서 재시도한다. 성공한 영수증은 다시 지급할 수 없다. 보상 아이템은 COLLECT_ITEM을 만들지 않는다. 다른 개인이나 공용 창고로 우회 지급하지 않는다.

### 권위 이벤트 처리 순서

1. **원본 검증과 확정.** 생산자는 게임 행동 intent를 받고 호스트가 신원·월드·대상·생명·비용을 검증한다. 결과를 적용할 수 있을 때만 해당 성공 키를 소비한다. loot entity, 적 death, 채집점은 같은 원정 인스턴스에서 한 번, 반복 가능한 제작/대화는 승인된 실행마다 새 키다. 월드 재생성 시 ID가 재사용되므로 세션 실행 세대·월드 인스턴스 세대를 포함한다. client가 성공 종류·actor·수량·기여자 명단을 제출하는 RPC는 만들지 않는다.
2. **공통 입력.** 기존 facade/GameplayEvent를 확장한다. type·actor·target·amount를 유지하고 서비스 내부에서 source 키, 필요한 world/run/owner 문맥을 받는다. 기존 다섯 enum 수치와 .tres 해석은 고정하고 신규 종류만 뒤에 추가한다. 도전과제 전용 type을 퀘스트 목표에서 쓸 수 있는지는 검증기로 제한한다. 대상·양수·범위·actor 사전 검증 후 한 번만 dispatch한다. 테스트·개발용 직접 호출과 운영 producer를 구분한다.
3. **도메인 적용.** 사건 시작 시 활성 회차들을 대상으로 QuestSystem을 갱신하고 AchievementSystem에는 해당 owner 통계를 독립적으로 전달한다. 하나의 공유 quest fact를 개인별로 fan-out해 공유 퀘스트를 여러 번 증가시키지 않는다. COMPLETE_QUEST와 보스 파생 사건은 원본 적용 후 내부 큐로 전달한다. 생산자의 처리 중 표시 signal이 재진입해도 같은 사건은 두 번 소비될 수 없다. 완료가 다른 완료를 유발하는 의존 관계도 콘텐츠 검증 대상이다.
4. **거래와 표시.** 원인 상태, 목표/통계, 완료·보상 영수증, 필요한 후속 상태가 일관된 상태에서만 외부 관찰자에게 변경을 게시한다. `end_update`나 동기 signal에서 즉시 저장될 수 있으므로 단순히 기존 메서드 반환 뒤에 통계 콜백을 붙이면 안 된다. 필요한 범위에서 기존 begin/end batch를 확장하거나 거래 중 저장을 일관된 경계까지 지연한다. 먼저 canonical 결과를 commit하고 revision별 snapshot, 마지막으로 표시 알림을 보낸다. 실시간 사건 로그를 디스크에 축적하지 않는다.

개인 완료에서 파생된 사건은 그 owner의 개인 도메인에만 전달한다. 공유 완료는 공유 도메인에 한 번 전달하고 개인 기여는 별도 owner 통계로 적용한다. 일반 KILL_ENEMY/COLLECT_ITEM이 공유와 본인 활성 목표를 함께 진행시키는 기존 규칙과 구별한다. 시간의 부분초는 같은 접속의 tick 경계에서 이월하고 마지막 미만 1초는 참가 종료 시 버린다. 저장할 정수 통계는 `SaveData.is_integer`가 받는 비음수 범위(최대 2,147,483,647)에서 포화시키며 포화로 인한 추가 알림은 없다.

### 집계 경계 사례

| 상황 | 개인, 공유, 영속 기록의 결과 |
|---|---|
| 한 적의 중복 사망/늦은 despawn | 호스트에서 world 인스턴스+entity 생애별 최초 처리 1회. 원정 집계와 개인/공유 처치가 같은 원본을 소비한다. client mirror, 애니메이션 및 패킷 재수신은 0. 엔티티 제거 전에 원본을 선점해 signal 재진입도 차단한다. |
| 개인 처치와 협동 | 기존 마지막 유효 플레이어 피해 제공자만 개인 처치 +1, 활성 공유 목표 +1. 같은 맵의 동료나 다른 맵 호스트에게 개인 처치를 복사하지 않는다. actor가 처음부터 없는 환경사는 개인·공유 퀘스트/업적 0. 지원 기여 통계는 별도 명세 전까지 생성하지 않는다. |
| 실제 수집과 소유 변화 | 획득 뒤 버리거나 사망으로 잃어도 이미 집계한 양은 유지한다. 남이 버린 물건 재습득도 제외. 장착, 슬롯 이동, 보호칸 이동, 입출고, pending 수령, 복원은 0. 동시 pickup은 성공한 1인만 증가한다. |
| 수락 전 기록 | 통계/업적은 첫 권위 사건부터 누적하고 퀘스트는 수락 후 진행한다. 이전 진행률을 보여 주려면 별도 ‘누적 통계’ 조건으로 명시해야 하며 기존 수집 목표를 바꾸지 않는다. |
| 반복 / 공유 완료 | COMPLETE_QUEST 유일 키는 owner-domain+quest+run. 개인 퀘스트는 본인, 공유 퀘스트는 공유 완료 1건과 **마지막 목표를 충족한 유효 actor**에게만 개인 완료 기여 1건. ownerless 시스템 완료는 공유만. 보상 버튼을 누른 사람에게 이 기여를 옮기지 않는다. 기존 owner가 다른 파생 사건을 적용할 때 scope 필터를 검사한다. |
| 사망·실패·이탈 | 확정한 처치·수집·생존시간은 host 메모리에 유지. 실패에 성공 귀환을 주지 않는다. detach는 unsecured loot/참가를 기존 정책대로 정리하고 개인 통계와 달성은 canonical player_id에 남긴다. 재접속은 새 peer로 같은 기록에 attach한다. |
| 저장 이전 프로세스 종료 | 안전 경계에서 마지막으로 저장한 기록까지만 복구한다. 원정 자동 저장이나 접속 종료 보상은 추가하지 않는다. 호스트 재시작과 같은 호스트 세션 내 재접속은 구분한다. |
| 동기화 | 권위 사건 → 상태 commit → 소유권별 최신 절대값 mirror → 표시. 처음 받은 baseline, backup restore, world-ready 재전송은 달성 연출을 재생하지 않는다. |

## 4. 멀티플레이 설계

**명령.** `core/boot.tscn`의 기존 NetworkServices 경로를 유지한다. 현재 `QuestReplicationService.request_reward/_request_reward`는 sender → player_id 및 활성 attachment를 확인하지만 NPC·거리·ready·life·요청 sequence·회차 검사는 없다. 같은 회차의 중복 지급은 모델이 막는다. 반복형 다음 회차까지 늦어진 이전 수령 요청은 quest_id만으로 구별할 수 없다.

NPC 대화/수락/보고/수령 intent는 기존 QuestReplicationService에서 처리하고, 업적 보상 재시도는 owner 전용 서비스로 보낸다. payload는 필요한 동작·대상 ID·expected_run(해당 시)·sequence 및 월드 상호작용의 world_id/revision에 한정한다. 시작은 예상 이전 회차(최초 0)를 비교한다. 서버는 실제 sender 매핑과 승인 세션, ready 월드의 authoritative actor, 대상 NPC/거리, 생명/HURT/DODGE, 콘텐츠 자격·정확한 현재 상태를 재검사한다. 오프라인은 같은 도메인 검사를 직접 호출한다. NPC를 요구하지 않는 수령 방식은 정의 정책으로 허용한다. sequence는 현재 attachment에서 유효한 송신자를 확인한 후 게임 규칙보다 먼저 소비한다. 끊김 때 캐시 폐기, 신원 선택 입력은 받지 않는다.

**복제.** 진행 상태는 reliable 절대값 DTO다. 기존 QuestStateSnapshot에 필요한 회차/보고/이력을 붙이고, 개인 통계/달성은 별도 owner-private snapshot으로 `rpc_id(owner_peer_id)`에만 보낸다. 세션 공용 handshake/roster와 shared unlock DTO에 사적 기록을 넣지 않는다. 기준선은 `session_synchronized`를 위한 기존 identity/assignment 처리 후 `peer_world_ready` 경로로 공유+본인 전체를 보낸다. 초기 수신 완료 전 저널은 로딩 표시, 빈 상태를 실제 미달성으로 출력하지 않는다. ready를 여러 번 받은 peer에는 최신 기준선을 재전송할 수 있다.

**순서와 권한.** quest는 owner+quest별, 업적은 owner별 revision으로 동일/역행 payload를 폐기한다. 신규 DTO는 현재 session과 연결 세대에 결합하고 owner/type/범위/회차 일관성을 검증한 뒤 mirror만 갱신한다. 월드 한정 명령은 월드 revision도 확인한다. 공유 진행은 월드 이동을 넘어 유효하다. 이전 월드의 늦은 상호작용이 새 회차를 바꿀 수 없다. 개인/공유/아이템 revision 간에는 전체 순서를 가정하지 않는다. 인벤토리 UI는 해당 아이템 snapshot 도착 때 갱신한다.

**알림.** 스냅샷은 복구 가능한 사실, 알림은 일회성 표현이다. baseline/재동기화와 live 갱신을 구분한다. live 알림에는 owner-domain, 사실 ID, run, 상태 revision을 결합하고 도달 전이면 잠시 보류, 중복이면 폐기, 세션 종료 시 큐를 비운다. 누락된 알림을 join 때 소급 재생하지 않는다. 개인 알림은 owner에게만, 공유 퀘스트 알림은 공유 대상에게만 전송한다. 기존 `GameplayNotificationService`와 reward-result는 명령 응답에 유지하고 동일 사실의 toast를 두 경로에서 만들지 않는다. 생존 초는 호스트에서 누적하고 저널 수치 복제는 합쳐서 전송한다. 프레임마다 RPC를 추가하지 않는다.

**프로토콜 결정.** 기존 이벤트 fan-out과 오프라인 모델 작업은 v20에서 가능하다. 원격 NPC intent, 회차 DTO 및 owner 업적 동기화의 wire 변경을 한 릴리스 경계로 묶어 그때의 `NetworkProtocol.VERSION`을 한 번 올린다(기준 v20의 다음 값은 v21). 필드 없는 v20과 새 payload의 혼용은 handshake에서 거절한다. Save schema 버전과 독립이다. 기존 클라이언트도 아는 필드에 추가 데이터를 숨기거나 파일 저장 dictionary를 그대로 전송하지 않는다.

ready 시 기준선 배치에는 시작/종료 또는 동등한 완료 표시를 두어 퀘스트 0건도 수신 완료와 구별한다. 호스트는 같은 배치를 만드는 동안 발생한 live 변경을 그 뒤에 게시한다. 수신자는 배치가 완성된 뒤 목록을 교체하고 도메인별 최신 revision부터 live 변경을 적용한다. 다른 world-ready 또는 연결 세대에서 뒤늦게 끝난 과거 배치는 폐기한다. 업적 수령 결과와 가방 갱신 순서가 엇갈려도 두 번 지급되거나 가방을 UI에서 미리 채우는 일이 없어야 한다.

## 5. 저장·마이그레이션

**현행 계약.** `shared` 아래 session, settlement, progression, difficulty, adventure가 있고 `players[player_id]` 아래 player_state와 personal_progression이 있다. active/detached 모든 canonical player가 대상이다. 공유에는 PARTY/WORLD, 해금 및 영속 death drop이 들어간다. `SaveManager.can_save`는 정착지이면서 어느 플레이어도 원정 중이 아닐 때만 허용한다. 클라이언트와 복원 중 호스트는 쓸 수 없다. `can_load`는 identity 활성화, offline 또는 remote 없는 host, 메뉴/정착지 경계를 확인한다. 진행 중 원정·생명 세대·미확보 전리품·peer·복제 revision은 재개하지 않는다.

**버전 결정.** 최초 영속 기능 배포 때 **v6 writer와 v1~v5 reader**를 함께 도입한다. 단순 선택 필드 한 개라면 v5 확장이 가능하지만, 이번에는 목표 식별과 반복 회차의 지급 영수증 및 개인 기록이 달라진다. 기존 v5 writer로 열어 다시 쓰면 알 수 없는 기록을 버리고 보상을 다시 받을 수 있다. v6 봉투는 구버전이 안전하게 거부한다. 실제 파일 변경은 해당 구현 STEP에서만 한다. 다음은 제안 저장 구조 중 추가·변경되는 부분이다.

```text
shared.progression.quests[]                         # PARTY/WORLD
  quest_id, run_id, progress_by_objective_id,
  completed, reported, reward_claimed, completion_count, claimed_count
players[player_id].personal_progression
  quests[]                                         # 동일 레코드, PERSONAL만
  achievements
    stats[]          {type, target_id, total}       # 키 중복 금지
    seen[]           {type, target_id}
    unlocked[]       {id, unlocked_at_utc, reward_status}
```

- **v1 → v2 → v3.** 기존 difficulty overrides/보호칸, effects/death drops/pending loot 기본값을 유지한다. **v3 → v4**는 유효한 로컬 프로필 ID 아래 단일 player를 배치하고 personal quests를 빈 배열로 만든다. 신원이 없으면 실패한다. **v4 → v5**는 기존 순서와 개별 instance ID를 보존하며 capacity/indexed slots로 변환한다. 기존 migration과 fixture를 유지한다.
- **v5 → v6.** 레코드가 있으면 첫 관측 회차 1, completed이면 완료 누계 1, claimed이면 수령 누계 1을 최소 증명값으로 설정한다. 이를 초과하는 과거 반복 횟수나 개인 기여자는 복원할 수 없다. 기존 완료·미수령 레코드는 종전 조건으로 수령할 수 있게 보고 요건을 충족한 것으로 이관한다. 수령 완료 레코드는 계속 지급 완료다. 새 기록은 empty stats/seen/unlocked에서 시작한다. 이관 자체는 업적 해금·COMPLETE_QUEST·보상·알림을 발생시키지 않는다.
- v5에 목표 ID가 없으므로 배포했던 quest ID별 **v5 목표 순서표**로 매핑한다. `sewer_supplies`는 index 0=고철 수집, 1=공방 개량이다. 순서 변경·동형 목표를 현재 정의의 인덱스만으로 추측하지 않는다. 새 목표는 0, 제거된 목표/정의는 해당 save의 비활성 보존 레코드로 격리하고 경고한다. 지급된 과거 기록은 정의가 바뀌어도 닫힌 상태로 표시한다. 기존 v20 DTO는 현재 목표 충족과 completed가 일치해야 하므로 보존 기록은 활성 DTO로 보내지 않는다. 복원 가능한 이관표 또는 명시적 정의 개정이 있을 때만 활성화한다.
- 현행 `ProgressionState.restore/restore_personal`은 잘못된 진행 길이 보정, clamp 및 미수령 완료 재계산을 수행한다. shared 중복 quest ID는 뒤 레코드가 덮고, 개인 중복은 경고 후 건너뛴다. 수령 플래그가 true면 완료 일관성 재계산을 건너뛰므로 저장이 허용된 상태를 네트워크 DTO가 거절할 수 있다. v6 staging은 금액/수령 소유권의 모순, 중복 owner 내 ID, 잘못된 scope, 중복 통계 키·영수증, 범위 초과/비정수, 알려지지 않은 필수 버전을 명시적으로 실패시킨다. 매핑 불가 콘텐츠와 구조 손상을 구별한다. 유효한 기존 슬롯/전역 instance 중복 검증도 그대로 적용한다.
- `SaveManager._validate_save_file`의 `original_version < CURRENT_VERSION`은 현재 legacy repair 스위치다. v6 추가 때문에 정상 v5의 엄격한 슬롯 검사를 완화하지 않도록 원본 슬롯 도입 버전(5)을 기준으로 삼는다. `SessionSnapshot.build_persistent` 내부의 `format_version == 5` 조건도 v6 indexed 형식을 검사해야 한다. `_identity_version_error`의 `[4, CURRENT_VERSION]`은 그대로 두면 v5를 빠뜨린다. 원본 버전 4~6만 신원 후보를 제공하게 명시한다.
- **설치와 복구.** 새 게임은 `start_new_game/_reset_states`에서 전부 초기화한다. 로드는 입력 복사본을 migrate한 후 모든 owner를 detached staging하고 성공한 경우에만 `apply_persistent_snapshot`으로 설치한다. 새 서비스가 이전 progression을 붙들지 않게 재구성한다. 재접속은 초기화와 다르다. 영속 기록에는 접속하지 않은 사람도 포함한다.
- **파일 거래.** `resolve_save_candidate`의 primary 우선, 실패 시에만 검증된 `.bak` 선택을 재사용한다. 정상 primary에 로컬 ID가 없으면 신원 오류다. 다른 ID가 담긴 backup으로 자동 교체하지 않는다. primary/backup 모두 무효이면 live 상태를 보존한다. load/recovery 중 파일 rewrite 금지, 다음 명시적 save에서만 v6 작성. 기존 `_write_save_transaction`의 tmp 검증/교체·rollback·backup 보호를 그대로 사용한다.
- **Host Saved Game / 신원.** `core/app_root.gd::_host_saved_game → SaveManager.prepare_load → NetworkManager.begin_host_restore → GameSession.apply_persistent_snapshot → finalize_host_restore`. staging 실패 시 transport를 열지 않고 bind 실패 시 live 상태를 보존한다. post-open 실패는 abort 및 offline identity 재활성화. host만 peer 1에 attach하고 remote는 이후 같은 영속 ID로 합류한다. `inspect_identity_candidates/validate_identity_candidate/recover_identity_from_save`는 선택한 파일의 fingerprint와 모든 owner를 재검사한다. 복구는 프로필의 신원만 확정하고 메뉴 상태를 만든다. 저장 게임 적용은 이후 명시적 Load/Host Saved Game에서 수행한다.

## 6. GUI와 입력

| 화면 | 표시와 조작 | 읽기·쓰기 경계 |
|---|---|---|
| Quest Journal | 메인/서브, 반복 표시, PERSONAL/공유, 진행/보고 가능/수령 완료, 선행 사유, 단계별 목표와 다음 보상. 목표는 현재/필요와 백분율을 함께 표시한다. | `get_shared_quest_states/get_local_personal_quest_states`의 읽기 전용 표시 모델. 원본 Dictionary/Resource를 UI에서 수정하지 않는다. 추적은 현재 로컬 사용자 선택이다. |
| 추적 HUD | 선택한 퀘스트와 활성 단계의 목표만 간략히 표시. 달성률은 각 목표의 `min(current, required)/required` 평균으로 정하고, 개별 분모를 함께 보인다. | `ui/game_hud.gd`의 기존 퀘스트 영역 교체. 초기 1회 render 후 변경된 행만 갱신하고 타이머마다 알림을 생성하지 않는다. |
| Achievement Journal | 카테고리별 본인 기록, 조건별 진행, 달성 시각, 대기 보상 수령. 숨김 미달성은 익명 자리 또는 집계 수만 표시하고 제목·설명·조건을 숨긴다. | 정적 콘텐츠와 본인 mirror만 읽는다. 숨김은 UI 정책이다. 모든 클라이언트에 설치된 정적 Resource의 비밀성을 전제하지 않는다. |
| NPC 대화 | 호스트가 승인한 대화에 제공/진행/보고/수령/재수락 선택지를 표시. 공간 부족 시 완료 상태와 재시도 방법을 유지한다. 중복 클릭 중 요청 표시. | 명령 서비스로 intent를 보내고 서버 결과와 mirror로 갱신. UI에서 start/claim/통계 변경을 직접 호출하지 않는다. |
| 알림 | 신규 퀘스트, 목표 진행(같은 목표는 묶음 표시), 퀘스트 완료, 개인 도전과제 달성을 구별. 최종 목표 달성과 완료가 한 사건이면 완료를 우선한다. | 로컬 UI 큐가 revision·사실 키로 중복 억제. 재접속·로드·씬 전환 시 전체 목록 갱신으로 예전 toast를 재생하지 않는다. |

`ui/inventory/inventory_presenter.gd::_unhandled_key_input` 및 `autoload/local_input_context.gd::acquire/release`와 같은 창 소유권을 사용한다. 키는 `project.godot`에 선언하고 기존 I/P, 상호작용, 퀵아이템, 디버그, pause와 충돌 여부를 확인한다. 우선순위는 identity/접속 modal → 열린 최상단 창의 Esc/포커스 → HUD pause → 게임 입력이다. 처리한 키는 `set_input_as_handled()`로 소비한다. inventory/equipment와 전환해도 남은 창의 입력 잠금은 유지하고 닫힘/씬 교체/연결 종료 시 자신이 획득한 것만 해제한다. 누르고 있던 액션은 키를 뗀 뒤 재활성화한다. 멀티에서는 창을 열어도 시뮬레이션이 계속된다. 호스트 서버 월드에는 저널이나 toast 노드를 만들지 않는다.

## 7. 콘텐츠 검증과 변경 범위

1. **재사용.** `ContentDefinition`의 전역 ID 공간, `ContentRegistry.reload_all/validate_all`, `QuestDefinition.validate_definition/_allows_dependency`, 기존 Item/Enemy/Facility/Region/GameStart 참조 검사를 공통으로 쓴다. Resource에는 정적 정의만 둔다. `res://core/validation/validate_content.tscn`가 headless와 exported 콘텐츠에서 같은 정의를 찾아야 한다.
2. **추가 검사.** quest/achievement/조건 ID 문법·유일성, 목표 ID의 정의 내 유일성, 연속 stage, 유한하고 양의 요구량, enum 범위, 배열 길이, 보상 아이템 타입·양수, 실제 제공/보고 주민, exit/region/flag 해금 참조를 확인한다. 기존 0 보상량은 허용되며 거래 생성 시 무시되므로 새 규칙을 적용하기 전 기존 데이터를 검사한다. 보상 없음은 빈 배열로 표현한다. DISCOVER_POINT는 region의 escape IDs, CRAFT_ITEM은 출력 item, COMPLETE_ADVENTURE는 region, COMPLETE_QUEST는 quest, DEFEAT_BOSS는 분류된 enemy, USE_ITEM은 사용 가능한 item을 검사한다. PLAYER_DEATH/SURVIVE_DURATION의 고정 대상 키는 콘텐츠 ID 조회와 구별한다.
3. **그래프.** 전체 등록 뒤 prerequisite → quest, parent → follow_up로 방향을 정규화한 뒤 DFS 방문 중 재방문 또는 위상 정렬로 순환을 검출한다. 같은 선후행 관계가 양쪽에 적혔으면 한 간선이다. 자기 참조·중복·혼합 순환·불가능한 scope·완료 사건으로 자기 자신을 요구하는 목표와 자동 시작/완료 순환도 경로와 함께 보고한다. flag의 출처는 시작 정의/시설 레벨/퀘스트 지급을 합쳐 검증한다. `validate_batch`는 기존 registry에서 참조를 조회하므로 동시 추가 batch는 기존+후보의 일관된 임시 registry로 검사한다.
4. **수정/신규 경계.** 기존 GameSession은 서비스 구성/권위 dispatch/reset/복원, QuestSystem은 회차·보고·후속/해금, QuestState와 ProgressionState는 이력/매핑, SaveManager/SessionSnapshot은 staging과 migration, 기존 quest 복제·HUD·Milo는 명령/표시 어댑터를 맡는다. 신규는 AchievementDefinition/Condition, AchievementState/System, owner DTO/NetworkServices 자식, 두 저널·NPC 패널·추적/알림 presenter와 해당 테스트다. 인벤토리 거래, 전투 판정, 월드 배정, 데이터 등록기, 사용자 신원과 입력 잠금 시스템은 재사용한다. 새 autoload는 필요 없다.
5. **콘텐츠 개정.** 배포한 ID는 불변이다. rename은 명시적 alias/이관표와 충돌 검사를 거치고 진행량을 임의의 다른 목표에 붙이지 않는다. 보존된 unknown 업적·퀘스트의 수령 영수증을 지우지 않는다. 콘텐츠를 다시 도입해도 이중 지급되지 않는 fixture를 둔다. 표시명이나 목표 나열 순서는 호환성의 근거로 쓰지 않는다.

## 8. 테스트 기준과 구현 순서

### 현재 있는 검증

| 영역 | 기준 커밋에서 확인한 테스트와 보장 범위 | 추가해야 할 사례 |
|---|---|---|
| 퀘스트·보상 | `tests/test_runner.gd::test_quest_and_facility`, `tests/stability_tests.gd`의 후속/반복 재시작·창고 부족 재시도·목표 배열 길이 보정, `tests/unit/test_reward_save_boundary.gd`의 수령 중 동기 저장→로드→재수령 차단 | NPC를 거친 실제 재수락, 다음 회차에 도착한 이전 claim, 후속 시작 전 저장 관찰, WORLD·교차 scope 선행, 순환 |
| 권위·복제 | `tests/unit/test_multiplayer_quest_scope.gd`의 개인/공유 처치·수집·보상 목적지·owner DTO·revision, `test_multiplayer_settlement.gd`, `tests/integration/multiplayer_probe.gd`의 owner snapshot과 실제 획득, `multiplayer_restart_probe.gd`의 재접속 | 원격 NPC의 수락/보고/거리/ready 검사, 업적 본인 전송, 세대가 다른 패킷, baseline과 live 연출 구분 |
| 실제 게임 결과 | `tests/integration/test_inventory_drop.gd`의 버린 아이템 재습득 0/필드 loot +1, `multiplayer_world_runtime_probe.gd`의 월드별 실행, `tests/test_runner.gd`의 기존 게임 흐름 | 싱글의 실제 마커 채집, 부분 획득, 환경 마무리 피해, 멀티 각자 귀환·발견 보존, 소모/제작/시간 중복 |
| 저장·신원 | `tests/unit/test_save_migration.gd`, `test_save_v4.gd`, `test_save_backup_recovery.gd`, `test_host_saved_game.gd`, `test_save_identity_recovery.gd`, `tests/fixtures/legacy_v2_*.json` | v5 실제 배포 배열→안정 ID, 개인별 업적·회차·과거 보상, 손상된 detached player, v5 신원 복구를 v6 도입 후에도 유지 |
| UI·수명 | `tests/unit/test_local_input_context.gd`, `test_gameplay_notifications.gd`, `test_signal_lifecycle.gd`, `tests/integration/test_inventory_windows.gd` | 저널/대화 modal 중첩, 본인 기록만 표시, 닫기·키 재무장, Windows 렌더링과 원격 toast |
| 도전과제 | 기준 소스에 독립적인 AchievementDefinition/System/State 및 전용 테스트가 없다. | 수락 전 집계, 단발/누적/다중 조건, 숨김, 중복 해금, 가방 부족/지급 재시도, 프로필별·저장 세계별 분리 |

### 단계별 게이트

각 구현 단계에서 새 unit/integration은 `tests/test_runner.gd`에 등록한다. 아래의 **공통 게이트 G**는 해당 단계 전후의 `python tools/check_project.py --godot <4.7.2 실행 파일>`, 관련 fixture/실제 entry point 재현, PR의 기존 `.github/workflows/godot.yml` 검사다. CI에는 Linux headless와 별도의 Windows 빌드·검증 작업이 있다. 다음 표의 GUI 검증은 Windows에서 실제 창·입력으로 수행한다. UI가 추가되기 전에는 기존 HUD·인벤토리·Milo 동작을 기준선으로 쓴다. 각 단계가 완료 조건을 충족한 뒤 다음 단계로 넘어간다.

| 단계 / 범위 | 단위·저장 검증 | 멀티·통합 검증 | UI·Windows·CI 검증 / 완료 조건 |
|---|---|---|---|
| **STEP 1 분석·설계** | 원격 SHA와 실제 심볼, v5 양식, scope·수령 잠금·migration 분기 대조 | 실제 생산자, owner 대상 전송과 ready 재전송을 소스에서 추적 | 기존 게이트 기준선과 문서 자체 검토. 산출물은 이 문서 하나. |
| **STEP 2 기존 계약 고정과 공통 입력 경계** | 기존 5종 enum/.tres 호환, owner 없는 kill/collect 거부, 포화된 목표의 불필요한 변경 제거, 한 사건이 공유 1회·본인 1회만 전달됨을 시험. 기존 v1~v5 round trip·보상 동기 저장 유지 | 수집/처치/시설/발견 producer를 기존 facade로 연결하고 검사용 두 번째 소비자로 전달 확인. 오프라인 채집 결함을 실제 마커로 재현 후 동일한 검증·획득 경로로 수정. 원격 요청은 여전히 intent뿐임을 확인 | 싱글에서 Milo 수락→실제 채집→공방→보상, Windows 기존 HUD/열린 인벤토리 입력 smoke, G. 완료 조건은 한 성공 결과에 한 사건, 거절 결과 0, Save v5/wire v20 동일. **도전과제 영속화와 새 UI는 이후 단계**. |
| **STEP 3 콘텐츠·도메인 상태 모델** | 안정 목표 ID, 병렬/단계 AND, 반복/보고/수령·누계, 선후행, 해금, 도전과제 통계/단발/AND/hidden/보상을 메모리 모델에서 검증. v5 순서 이관표 fixture 준비 | 오프라인/호스트 모델에서 동일 사건열과 기대 상태 비교, PARTY/WORLD 각각 1회, 여러 부모·개인 후속 대상 검증. 새 모델은 영속/복제 경계 완성까지 기존 배포 플레이 경로에서 활성화하지 않음 | 콘텐츠 validator 및 G. 기존 Windows HUD·NPC 흐름 smoke. 동일 입력→동일 owner 상태, 잘못된 그래프·보상 정의는 경로를 명시해 거절. |
| **STEP 4 저장과 복구** | v1/v2/v3/v4/v5 각각 실파일 → v6 → 재로드, 다시 migrate해 동일 결과. 빈/완료/수령/반복 상태, 목표 재정렬, 삭제된 정의, 손상된 수치·소유권·중복 영수증·중복 instance. 실패 시 live 및 원본 bytes 보존 | SP 새 게임/정착지 저장/원정 저장 거절, host+detached B/C, Host Saved Game restore gate/bind 실패, profile primary/backup/선택적 신원 복구, backup load 뒤 다음 save 검증 | Windows 메뉴의 New/Load/Host Saved Game 및 신원 dialog smoke, G. 모든 예전 지원 버전에서 보상 수량·소유자·슬롯을 보존하고 구버전이 v6 열기를 거절. |
| **STEP 5 실제 결과 연결과 네트워크** | 표의 12종에 성공/거절/중복/부분 성공 fixture. 지연된 expected_run, session·owner·world·revision 오류, 일괄 commit 중 동기 저장을 확인 | 권위 dispatch와 typed owner DTO를 함께 활성화한다. 2인 경합·서로 다른 월드, 3인 B/C 사생활, 4인 동시 진행, 새 peer reconnect, 늦은 ready, host 재시작 및 protocol mismatch. 매 단계 절대값과 디스크 기록 대조 | Windows host/client에서 상대 개인 정보·toast 부재, 기존 HUD smoke, G 및 아래 ENet gate. 프로토콜은 이 단계에서 한 번 전환. 클라이언트 성공 통지로는 canonical 진행이 변하지 않아야 한다. |
| **STEP 6 저널·HUD·NPC** | 읽기 전용 뷰, 진행률·visibility·영수증에 따른 CTA, toast 중복 억제. UI를 열고 닫기 전후 저장 상태 동일, 명령 성공 시에만 상태 변화 | 실제 Milo 수락→복수/단계 목표→보고→창고 부족→재시도→재수락. 업적은 퀘스트 미수락 상태에서 먼저 달성. reconnect baseline 무연출, 본인 live 달성만 연출 | Windows 창모드/전체화면·작은 해상도, 키보드/마우스, I/P·Esc·interact·공격·퀵아이템 간섭, pause/메뉴/host disconnect 검사. G와 Windows GUI 화면·입력 로그가 기대 결과와 일치. |
| **STEP 7 출시 회귀** | 모든 fixture 및 이전 저장 보존, 같은 사건 재생/두 번 로드/보상 재시도 후 동일 수량. 장시간 반복에서 카운터 범위·스냅샷 크기·시간 이벤트 빈도 측정 | 1~4인 실제 시나리오와 엔진 재시작 검증. 실패한 저장·신원 복구·퇴장 뒤 새 세션으로 개인 기록이 누출되지 않는지 확인 | G, Linux CI, Windows export EXE에서 저널/폰트/입력/양쪽 화면 검증. 기준 SHA·버전·프로세스별 로그/종료 코드·스크린샷 및 잔여 이슈 기록 후 승인. |

**ENet 실행 기준.** 역할별 독립 프로필·user 경로에서 실제 프로세스를 사용한다. `tools/test_multiplayer_local.py --players 2/3/4`는 각 숫자를 별도 실행한다. `tools/test_multiplayer_restart.py`는 2인 valid/invalid, 3인 valid, `test_multiplayer_worlds.py`, `test_multiplayer_world_runtime.py`, `test_multiplayer_forest.py`, `test_multiplayer_authority.py`는 기존 2/3인 조합을 순차 실행한다. `test_multiplayer_protocol.py`와 disconnect probe도 유지한다. 기존 restart/world 도구에 지원하지 않는 4를 넘기지 않는다. 신규 4인 저널/사생활 단언은 local probe를 확장한다. 정상 상태뿐 아니라 잘못된 owner, 멀리 있는 NPC, 이전 world/회차, 중복명령 거절 후 양측 상태 불변을 검증한다.

**Windows 종료 판정.** `docs/known_issues.md` 기준으로 종료 코드 `0xC0000005`(3221225477), **그 프로세스의 성공 marker가 먼저 출력됨**, 오류·assertion·timeout·leak 등 기능 실패 없음의 세 조건을 모두 만족할 때만 `KNOWN_ENGINE_CRASH`로 기록한다. marker 이전 또는 기능 실패와 함께 발생한 AV는 `UNKNOWN_NATIVE_CRASH`로 분리해 신규 회귀로 조사한다. CI의 nonzero 실패를 성공 처리하지 않는다. 재실행 시 최초 로그, Godot 버전, SHA, 재실행 횟수와 모든 종료 코드를 함께 보존한다.

## 9. 기술 위험과 남은 제품 결정

| 위험 | 우선 조치 / 판정 기준 |
|---|---|
| 아이템 지급 signal에서 즉시 저장하면 나중에 발생한 후속 시작·업적이 빠지는 경계 | 지급 직후 save observer를 부착해 로드 후 아이템/영수증/후속 상태가 모두 맞는지 검증. 동기 관찰의 원자성을 확보한 뒤 기능 활성화. |
| 마지막 피해자와 실제 막타 불일치, 원정 공유 발견으로 PERSONAL 발견 기회가 제한됨 | 기존 귀속을 명문화하고 각각 실제 이벤트 fixture 고정. 막타·assist·개인 방문은 별도 사실로 결정해야 한다. |
| 반복 수락 뒤 과거 선행 완료가 사라짐, 기존 보상 요청에 회차 정보 없음 | 영속 완료/수령 누계와 expected_run을 함께 도입. 과거 요청이 다음 회차 지급을 실행하지 못해야 한다. |
| 정의 순서 변경, 삭제, claimed와 completed의 모순 | v5 이관표, ID 기반 저장, staging 보존/거절 정책 및 DTO 검사를 함께 시험. 검증 실패를 보상 재지급으로 복구하지 않는다. |
| 각자 다른 원정인데 전역 phase 또는 adventure_finished를 개인 성공으로 해석 | actor의 실제 world/participation과 commit 결과를 사용. 멀티 발견 목록의 귀환 병합 정책을 분리 시험. |
| 숨김 업적·다른 사람의 기록이 공용 DTO/로그/호스트 HUD로 유출 | owner allowlist DTO의 실제 송신 수신자와 UI를 각각 검사. 공유 진행/공유 통지에는 개인 카운터와 숨김 달성 ID가 없어야 한다. |
| 플러그인/프로브가 부트 씬을 대체, 세션 재생성 때 서비스 이중 연결 | 실제 `core/boot.tscn` 및 별도 `tests/integration/multiplayer_probe.tscn` 양쪽에서 노드 경로 검증. reset/exit 뒤 신호·창 잠금·대기 알림 정리. |

**제품 결정이 필요한 항목.** 설계 기본값은 진행 기록을 ‘한 저장 세계의 player_id’에 한정한다. 여러 저장 슬롯에 걸친 계정 업적, disconnect 중 진행, 별도 파티 구성, 시즌/일일 반복 제한은 제품 정책과 저장 모델을 따로 정해야 한다. 공유 달성에 대한 개인 assist/참여 보상, 보스 목록 및 분류 편집자, 생존시간의 정착지 포함 여부, 개인별 방문 업적, 추적 슬롯 수·단축키·숨김 미달성 자리 표시도 콘텐츠 제작 전에 확정한다. 그전의 검증 기준은 각각 최종 기여자 1명, 명시된 보스만, 원정 ALIVE 시간, 최초 발견자, 로컬 추적 1개다. 멀티 발견을 영속 세계 발견으로 병합할 시점과 ‘일부만 채집되었을 때 잔여량 처리’는 기존 플레이 결과가 달라질 수 있어 별도 변경으로 판단한다.

**STEP 1 검토 범위.** 구현 단계 진입 전 점검 대상은 (1) 같은 회차의 목표 완료/보고/지급 분리, (2) 공유 상태 한 건과 개인 기록의 수신자 분리, (3) 구버전에서 실제로 알 수 있는 이력 한계, (4) 원정 도중 파일 저장 제한, (5) 계획한 테스트와 실제 실행한 검사의 구분이다. 다음 작업 단위는 위 표의 STEP 2다.

### 이번 단계에서 실제로 수행한 검증

기준 SHA를 `git archive`로 추출한 별도 디렉터리와 격리된 사용자 데이터에서 공식 Windows Godot `4.7.2.stable.official.ed1daf0bf`로 검사했다. 사용자의 기존 테스트 지역이나 변경된 export preset은 기준선에 포함하지 않았다.

| 실행 | 기능 결과 | 프로세스 결과 |
|---|---|---|
| 문서 작성 전 `tools/check_project.py` | 콘텐츠 37개, sprite pipeline, test runner 7,055 assertions, 재시작 write/read 1/25 assertions, 부트 smoke 통과 | `ALL PROJECT CHECKS PASS`, exit 0 |
| 설계 문서 추가 후 첫 실행 | `--editor --quit`에서 에디터 레이아웃 로딩 완료를 출력. 기능 검사 성공 marker에 도달하지 못함 | exit 3221225477. `UNKNOWN_NATIVE_CRASH`로 기록. 원인 미확정 |
| 같은 소스·엔진에서 1회 재실행 | 콘텐츠·sprite·7,055 assertions·재시작 1/25·부트 smoke 통과 | `ALL PROJECT CHECKS PASS`, exit 0 |

문서 자체 검토에서는 요청한 파일과 12가지 후보 이벤트의 실제/신규 구분, 개인·공유 보상 목적지, v5 신원 복구 조건 및 단계별 게이트를 다시 대조했다. 이번 실행 범위는 위 로컬 headless 검사까지다. 실제 Windows 저널 GUI, 신규 4인 시나리오, 원격 CI는 후속 구현의 완료 조건이다.

## 10. 변경 이력

위 1~9절은 STEP 1 당시의 분석이며 수정하지 않는다. 이후 단계에서 확정하거나 바꾼 결정만 여기에 덧붙인다.

### 2026-12-05 STEP 3 — 콘텐츠 정의와 도메인 상태 모델

근거와 검증: [STEP 3 통합 보고서](quest_achievement_step3_report.md), 하위 단계 보고서 `docs/quest_achievement_step3/`.

| 주제 | 결정 | STEP 1 설계 대비 |
|---|---|---|
| 신규 규칙의 운영 격리 | `QuestSystem(extended_rules)` 플래그 하나. 운영 `GameSession` 은 legacy(false), 확장 규칙은 테스트 fixture 만 | 별도 모델 복제 대신 같은 클래스에 규칙 플래그. STEP 4·5 에서 Save v6·Protocol v21 과 함께 켠다 |
| 이력 기반 선행(D-6) | `ever_completed()`/`ever_claimed()` 를 확장 규칙에서만 사용 | v5 에 누계가 없어 운영에서 켜면 로드 후 자격이 사라지므로 STEP 4 로 미룸 |
| v5 표현 가능성 | `is_v5_representable()` = `adopt_v5_flags()` 의 정확한 역. 벗어나는 퀘스트 상태나 비어 있지 않은 도전과제 기록은 저장·export·v20 snapshot 을 거절(fail-closed) | 5절의 "구버전에서 알 수 있는 이력 한계" 를 저장 경계 규칙으로 고정. stage 는 정의에서 유도되므로 조건에서 제외 |
| 진행 표현 | canonical = `progress_by_objective_id`, `progress` 는 정의 순서 읽기 전용 view | v5 index 배열과 v20 payload 는 그대로 |
| 이벤트 타입 | `ObjectiveType` 0~4 유지, 5~11 신규 7종 추가. 퀘스트 목표 allowlist 는 0~4 | COMPLETE_QUEST 를 목표에서 막아 한 dispatch 안의 연쇄 완료를 차단 |
| 보스 분류 | `EnemyDefinition.is_boss` 명시 필드(기본 false) | 9절 "명시된 보스만" 을 데이터로 고정. Monster Editor 는 아직 편집하지 않음 |
| 파생 사실 | QuestSystem 이 COMPLETE_QUEST(회차당 1회)·DEFEAT_BOSS 를 버퍼에 모으고 dispatcher 가 같은 FIFO 뒤에 넣음. facade 재호출 없음 | 3절 처리 순서에 "파생 사실은 원본의 상태 소비자 뒤, 같은 큐" 를 추가 |
| 공유 완료의 개인 귀속 | 마지막 목표를 채운 기여자 1명만 개인 COMPLETE_QUEST 통계를 받는다. 수령자에게 옮기지 않음 | 9절 기본값(최종 기여자 1명) 그대로 |
| 도전과제 상태 | `PersonalProgressionState.achievements`(player_id 소유). 통계는 대상 키와 `"<type>:*"` 버킷을 같은 호출에서 함께 올리고 2^31-1 에서 포화 | 조회 시 합산 대신 저장 시 이중 기록 |
| dispatch 연결 | `register_state_consumer(apply, publish)`. apply 는 APPLYING, publish 는 PUBLISHING | STEP 2.1 계약 유지, 게시 단계만 소비자별로 확장 |
| 운영 연결 위치(STEP 5) | `_create_quest_system()` 에서 새 dispatcher 에 직접 등록 | STEP 2.1 보고서의 `hosting_started` 등록안은 Host Saved Game 복원 중 권위 가드에 걸려 채택하지 않음 |
| NPC 정책 후속 퀘스트 | 확장 규칙은 부모 수령 시 자동 시작하지 않고 NPC 에서 수락 가능 상태로 둠 | 기존 `claim_reward` 즉시 시작은 legacy 에 유지 |
| 퀘스트 해금 flag 복제 | `SharedProgressionSnapshot._known_flags()` 에 퀘스트 출처 추가가 STEP 5 활성화 전제 | 신규 |
| v6 이관 정책 | v5 가 증명하는 것만(run 1, 누계 = 플래그, 완료 = 보고 충족, 업적 빈 상태). 진행은 이관표의 v5 index 순서로. 수령 완료 회차는 진행을 채워 재지급 불가, 중복 레코드는 가장 앞선 상태 보존 | 5절 이관 원칙을 fixture(`tests/fixtures/save_v6_migration_cases.json`)로 고정. 실제 마이그레이션은 STEP 4 |

남은 제품 결정: `sewer_supplies` 의 MAIN/SIDE 분류, 재평가로 달성한 업적의 보상 수령 허용 여부, 기존 완료·미수령 레코드에 목표가 추가된 경우 완료를 되돌릴지(현재 v5 로더와 fixture 는 되돌림), 숨김 업적 개수 표시, 보스 편집 도구.

### 2026-12-06 STEP 4 — Save v6 저장과 복구

근거와 검증: [STEP 4 보고서](quest_achievement_step4_report.md), 지시문 [quest_achievement_step4_instructions.md](quest_achievement_step4_instructions.md).

| 주제 | 결정 | 이전 설계 대비 |
|---|---|---|
| 저장 형식 | Save v6. v5 envelope 유지, 도메인별 `quests[]`(회차·누계·완료·보고·수령·`progress_by_objective_id`), `archived_quests[]`, 개인 `achievements{stats,seen,unlocked}` | 5절의 "v6 에 이력 필드 추가" 를 확정. 업적 통계 키는 문자열이 아니라 `{event_type, target_id, all_targets}` 부분으로 |
| 엄격성 | 손상(타입·범위·모순·중복·소유 도메인·미지 필드)은 save 전체 거절, 콘텐츠 변화(정의·목표 삭제/추가, 요구량 감소)는 이관 규칙으로 활성화하고 원본 보존 | v6 를 구버전 호환 보정으로 정상화하지 않는다 |
| 비활성 보존 | 정의 삭제·v5 순서 없음·목표 삭제·v5 중복 패자를 원본 그대로 도메인별 보존 영역에. 진행·복제·지급에 쓰지 않음 | STEP 3 fixture 는 버렸던 기록. 상위 설계의 "삭제 콘텐츠 이력 보존" 을 따름. 형식 불명·잘못된 스코프는 여전히 버림 |
| v5 → v6 | 동결된 `SaveV5ObjectiveMap` 으로 index → objective_id. run 1, 누계 = 플래그, 완료 = 보고, 업적 빈 상태. 네 가지 의도된 차이(순서, 수령 회차 채움, `claimed ∧ ¬completed` 보정, 중복은 가장 앞선 상태) | STEP 3 fixture 정책 그대로 |
| 목표 추가된 완료·미수령 | 새 목표 0 에서 시작, 완료 재판단 → 새 목표를 채울 때까지 수령 자격 상실 | 7절 미확정 항목을 fixture 기준으로 확정 |
| v20 경계 | v20 으로 표현 불가한 활성 퀘스트가 있으면 Host Saved Game 은 transport 전 거절, serving host 의 Load 도 거절. 보존 기록·개인 업적은 막지 않음 | 신규 |
| legacy 규칙 보호 | `QuestSystem.is_protected()`: legacy 규칙은 표현 불가 상태에 진행·시작·수령을 하지 않음 | 새 규칙을 켜서 우회하지 않음 |
| 리뷰 보강 | 업적 게시는 `_announce()` 하나로 revision 단조 증가. `validate_batch()` 는 종류 교체 거절, 같은 종류 교체 시 등록 정의 재검증 | 신규 |

남은 STEP 5 정책: 공유 완료 후 개인 AUTO 의 평가 대상(현재 완료 기여자만, 무기여 완료는 건너뜀 — load·재접속이 소급 발화하지 않음), 보호된 상태를 extended 규칙에서 재개하는 시점, 보존 기록을 명시적으로 다시 활성화하는 매핑 형식, v21 에서 회차 이력·보고·업적을 복제하는 방식.
