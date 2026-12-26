# 세션 상태의 소유권

`GameSession`은 기존 autoload와 시그널을 유지하는 facade다. 세션 ID, 플레이 시간,
안내 메시지와 아래 다섯 State를 소유하고, 새 게임·복원 및 여러 도메인에 걸친 명령을 조정한다.
새로운 autoload는 없다.

시골쥐 상점에서 조약돌과 구매한 물품은 요청자의 `PlayerState.inventory`에 들어간다.
전리품 판매 시 해당 참가자의 `PlayerAdventureState.unsecured_loot`에서만 물건을 꺼낸다.
일반 판매는 개인 가방에만 적용한다. 창고와 보호 가방은 거래에 사용하지 않는다.
일괄 구매는 개인 가방의 조약돌만 사용한다. 한 품목이라도 담을 수 없으면 조약돌과 가방의 물건을 모두 그대로 둔다.
일괄 판매는 같은 아이템 ID라도 가방과 원정 전리품을 별도 항목으로 처리하고 합산 대금을 개인 가방에 한 번만 지급한다.
선택 항목과 수량 입력은 화면에서만 유지한다. 호스트는 확정된 수량 전체에 대해 보유량과 공간을 다시 확인한 뒤 한 번에 처리한다.
보리의 두 의뢰는 개인 퀘스트로 기록한다.

| 모델 | 추가할 데이터와 책임 |
| --- | --- |
| `PlayerState` (`GameSession.player`) | `stats`, `inventory`, `equipment`, `protected_inventory`, `survival`, `health`, `last_safe_position`, `effects`, `skills`, `hotbar`. 초기화와 플레이어 저장 필드 복원 |
| `SettlementState` (`settlement`) | `storage`, `facility_levels`, `resident_states`, `pending_loot`. 주민 값은 `ResidentState`이며 정착지 저장을 담당 |
| `ProgressionState` (`progression`) | `shared_quest_states`, `PersonalProgressionState[player_id]`, 지역·출구·플래그 해금, 발견한 탈출 지점. `QuestDefinition` 자체는 복제하지 않음 |
| `AdventureState` (`adventure`) | `active_session`, `death_drops`. 활성 원정은 runtime-only이며 death drop은 stable owner player ID와 함께 복원 |
| `DifficultyState` (`difficulty`) | `id`, `overrides`, 프리셋 복제 후 effective difficulty 생성. 허용 속성 목록은 `OVERRIDABLE_PROPERTIES` 한 곳에 정의 |

### 퀘스트 상태 (STEP 3-2)

`QuestState` 하나가 한 owner 도메인(PERSONAL 이면 플레이어, PARTY/WORLD 이면 공유 세계)의 한 퀘스트 이력 전체를
소유한다. 반복 퀘스트의 다음 회차도 같은 객체를 제자리에서 초기화한다(객체를 교체하지 않으므로 mirror·listener 참조가 유지된다).

- 현재 회차: `progress_by_objective_id`(canonical), `completed`, `reported`, `reward_claimed`.
  `progress` 배열은 정의 순서의 **읽기 전용 view** 이며 v5 형태 export·HUD 가 읽는다(Save v6 과 protocol v21 snapshot 은 map 을 쓴다). 쓰기는
  `set_index_progress()`/`load_index_progress()` 어댑터를 거쳐 canonical map 에만 한다. 활성 stage 는 진행에서 계산하며 저장하지 않는다.
- 이력: `run_id`, `completion_count`, `claimed_count`. 불변식은 `QuestState.invariant_errors()`.
- `QuestSystem` 은 하나이며 생성 시 규칙을 받는다. `GameSession._create_quest_system()` 은 **legacy 규칙**으로 만든다:
  시작 정책·보고·expected run·해금 보상·이력 기반 선행을 쓰지 않고, 반복 재수락은 run 1 로 다시 시작해 v5 크기를 넘지 않는다.
  **extended 규칙**(NPC 문맥, 보고, expected run, 이력 유지, 이력 기반 선행·시설 조건, 수령 시 공유 해금, NPC 후속 대기,
  AUTO 시작 평가)은 STEP 3 에서는 격리 fixture(`tests/fixtures/quest_domain_harness.gd`)에서만 켠다.
- 영속화(STEP 4): Save v6 이 회차·이력·보고·수령·`progress_by_objective_id` 를 그대로 쓰고 읽는다(`QuestSaveCodec`).
  `QuestState.is_v5_representable()` 은 `adopt_v5_flags()`(v5 레코드가 증명하는 최소 이력)의 역이며, 이제 v6 저장을
  막지 않고 **v5 형태 출력**의 경계로만 쓴다: `export_state()` 와 `ProgressionState.to_save_dict()` 계열은 표현할 수
  없는 상태가 있으면 빈 값을 낸다. protocol v21(STEP 5-3) 의 `make_quest_snapshot()` 은 v6 레코드를 그대로 실으므로 어떤 상태도
  거절하지 않고, STEP 4 의 Host 경계(`SaveManager.host_compatibility_error()`)는 제거됐다.
- legacy 규칙의 보호: v6 에서 읽은 상태 중 legacy 규칙이 만들 수 없는 것(2회차 이상, 보고 대기 등)은
  `QuestSystem.is_protected()` 가 참이다. legacy `QuestSystem` 은 그 상태에 진행을 주지 않고 시작·수령을 거절하므로
  회차 이력과 보고·수령 플래그를 덮지 못한다. 새 규칙을 켜서 우회하지 않는다.
- 비활성 보존: 현재 콘텐츠로 활성화할 수 없는 과거 기록은 `ProgressionState.archived_shared_quests` 와
  `PersonalProgressionState.archived_quests` 에 원본 그대로 남는다. 저장할 때 다시 쓰일 뿐 진행·복제·지급에 쓰이지 않는다.
  단 하나의 예외는 **지급 증거**다(STEP 5.1): 같은 퀘스트 ID·같은 소유 도메인(PERSONAL 은 그 `player_id`, PARTY/WORLD 는
  공유)의 보존 기록이 지급을 증명하면(`QuestSaveCodec.archive_shows_payment`: v6 는 구조가 유효하고 `reward_claimed` 또는
  `claimed_count > 0`, v5 는 `reward_claimed == true`) 활성 상태가 없는 **비반복** 퀘스트의 새 수락을
  `ProgressionService.check_quest_start()` 가 거절한다("Quest reward already claimed"). 수동·AUTO·후속 시작과 읽기 전용
  `can_start_quest()` 가 모두 이 검사를 거친다. 활성 회차가 있으면 보존 사본은 그 회차의 진행·수령을 막지 않는다. 반복 퀘스트는
  기존 정책대로 1회차부터 다시 시작하며 보존된 회차를 추정하지 않는다. 보존 기록 자동 활성화, 다른 ID·도메인으로의 이력 이동,
  이미 중복 지급된 아이템 회수는 하지 않는다. 보존 기록은 복제되지 않으므로 클라이언트 mirror 의 수락 가능 표시는 서버 거절과
  다를 수 있다(서버가 최종 판정).
- 도전과제 상태 `PersonalProgressionState.achievements`(소유자 `player_id`)도 Save v6 이 보존한다(`AchievementSaveCodec`).
  운영 세션은 STEP 5-2 부터 도전과제 소비자를 등록해 live 사건으로 만든다. `revision` 과 `published_revision` 은 런타임 값이며
  load 후 0 에서 다시 시작한다. 게시는 `AchievementSystem._announce()` 하나를 거쳐 revision 이 거꾸로 가지 않는다.
  STEP 5.1 부터 한 revision 은 모든 구독자에게 전달된 뒤에야 다음 revision 이 나간다: 전달 중에 구독자가 보상을 수령해
  생긴 새 revision 은 대기열에 들어가 현재 전달이 끝난 뒤 최신 값으로 한 번 게시된다. 세션 교체 때 이전 시스템은
  `retire()` 되어 대기 게시를 버리고, `GameSession` 의 relay 는 현재 시스템의 신호만 전달한다.
- STEP 5 활성화 지점: `_create_quest_system()` 의 규칙 인자, Milo 상호작용 어댑터(`QuestInteractionContext`),
  `QuestReplicationService` 의 expected run payload, 새 게임·신규 개인 상태의 `evaluate_auto_starts()`, 도전과제 소비자 등록.
  5-4 에서 모두 연결됐다(아래 "원격 의도").

### 실제 결과 생산자 (STEP 5-1)

권위 결과는 `GameSession.report_gameplay_event()` 한 곳으로 들어온다. 각 생산자는 결과가 확정된 실행 안에서, 관련 모델 batch 가
열려 있는 동안 보고하고 batch 종료는 `publish_after_gameplay_events()` 로 사건 적용 뒤로 미룬다(저장 관찰자가 결과와 통계를 함께 본다).

**한 거래의 여러 사실은 함께 보고한다(STEP 5.1).** 한 명령이 사실을 둘 이상 만들면 `GameSession.report_gameplay_events(events)`
로 한 번에 넘긴다. dispatcher(`GameplayEventDispatch.submit_all`)는 첫 사실을 적용하기 전에 전부 대기열에 넣으므로, 첫 사실의
관찰자가 요청한 저장·export 는 `has_pending()` 때문에 "Gameplay results are still being applied" 로 거절되고 마지막 사실의
관찰자부터 같은 호출 스택에서 저장할 수 있다. 각 사실은 여전히 하나씩 적용·게시·관찰되며 검증도 사실마다 한다. 다음 프레임으로
미루지 않는다. 현재 묶음 보고자: 제작의 출력별 `CRAFT_ITEM`(같은 ID 는 합산), 귀환의 `COMPLETE_ADVENTURE` + 귀환 씨앗
`USE_ITEM`(`_report_return_facts`).

**오프라인 귀환 씨앗.** 씨앗 소비는 `GameSession.finish_adventure(RETURN_ITEM_ESCAPE, consume_return_item = true)` 안에서
모든 실패 가능한 검사 뒤에 일어나고, 두 사실과 함께 커밋된다. `RETURN_ITEM_ESCAPE` 는 씨앗 소비 없이 끝나지 않고, 정상 탈출은
씨앗을 쓰지 않는다. 가방 신호는 사실 뒤에(원정 phase 라 저장은 거절), `phase_changed`·`adventure_finished` 는 그 뒤에 나가며 거기서
한 저장은 씨앗과 두 통계를 함께 담는다. 모델 전환이 거절되면 아무것도 바뀌지 않는다. 모델 전환 뒤 Settlement 장면만 실패하면
(`NetworkManager._finish_offline_return`) 그 실패를 따로 보고하고 씨앗은 환불하지 않는다 — 저장 데이터가 말하는 것과 같게 둔다.

| 종류 | 생산 지점 |
|---|---|
| CRAFT_ITEM | `SettlementCommandService.try_craft` — 출력 item ID 별 수량, 창고·owner 가방 batch |
| USE_ITEM | `GameSession.execute_use_item_command`(명령 서비스 경로), `PlayerActor.consume_item`(서비스 없는 fallback), 귀환 씨앗은 성공한 귀환에서만 COMPLETE_ADVENTURE 와 함께(`finish_player_adventure`, 오프라인 `finish_adventure`) |
| COMPLETE_ADVENTURE | `finish_adventure`(오프라인), `finish_player_adventure`(멀티 개별) — 정상·귀환 아이템 탈출만, 정착지 world 로 커밋한 뒤 |
| PLAYER_DEATH | `handle_player_death` 의 최초 해석. 캐시된 결과 재반환·은퇴한 생명은 도달하지 않음 |
| SURVIVE_DURATION | `GameSession._accumulate_survival`(권위 `_process`): 원정 world·ALIVE·attach 된 플레이어만, `_survival_carry` 에 world revision 과 함께 이월, 10초마다 정수 초 배치, 귀환·사망·detach 직전 flush 후 소수 버림 |
| COLLECT/KILL/DISCOVER/UPGRADE | 기존 생산자 그대로(STEP 2) |

TALK_TO_NPC 는 승인된 대화 1회마다 `GameSession.report_npc_conversation()` 이 보고한다(STEP 5-4, 아래 "원격 의도").

### 배포 세션 활성화 (STEP 5-2)

- `GameSession._create_quest_system()` 은 **확장 규칙**(`extended_rules = true`)으로 만든다: 시작 정책·NPC 문맥, 보고, expected run, 회차
  이력, 이력 기반 선행, 수령 시 공유 해금, AUTO 시작, COMPLETE_QUEST/DEFEAT_BOSS 파생. legacy 보호(`is_protected`)는 더 이상 적용되지
  않으며 v6 에서 읽은 2회차·보고 대기 상태는 정상 재개된다.
- 같은 함수가 세대마다 하나의 `AchievementSystem`(`get_achievement_system()`)을 **현재 dispatcher 에 직접** 상태 소비자로 등록한다.
  Host Saved Game 은 권위가 없는 HOSTING_RESTORING 중에 세션을 설치하므로 공개 `register_gameplay_state_consumer()` 의 권위 가드를
  쓰지 않는다. 같은 dispatcher 에 이전 인스턴스가 남아 있으면 먼저 해제한다(한 사실을 두 번 세지 않음).
- AUTO 평가는 새 게임(`start_new_game`)과 이 저장 세계에서 처음 생기는 개인 상태(`attach_player`)에서만. load·재접속·재 attach·backup
  복구는 평가하지 않는다.
- 업적 재평가 지점은 하나다(STEP 6.2): `apply_persistent_snapshot()`이 검증된 저장으로 세션을 교체한 직후, `session_reset` 전에
  저장된 플레이어마다 `reevaluate_owner()`를 한 번 부른다. 통계가 있는 기록만 대상이고 사건·신호·지급이 없다. 거절된 load,
  staging, 신원 검사, 재접속은 부르지 않는다.
- facade `start_quest`/`claim_quest_reward` 는 신뢰된 로컬 호출자(테스트·도구)용이며 `claim_quest_reward` 는 **현재 회차**를 expected run 으로
  넘긴다. 플레이어 요청은 STEP 5-4 intent 가 명시적 expected run 을 가져온다.
- 퀘스트 수령 해금 flag 는 `SharedProgressionSnapshot._known_flags()` 의 출처다.
- protocol v21(STEP 5-3): 업적은 호스트가 소유하고, 각 client 는 **자기** 업적만 읽기 전용 mirror 로 받는다
  (`AchievementStateSnapshot`, owner peer 전용). mirror 적용은 `AchievementState.mirror_values()` 로 객체를 교체하지 않고 값만
  바꾸며, owner 별 revision(`ProgressionState.accept_achievement_revision`)이 역행을 막는다. 퀘스트 mirror 도
  `QuestState.apply_record()` 로 제자리에서 갱신한다. ready baseline 이 끝나면 batch 에 없던 퀘스트 mirror 를 버린다
  (`GameSession.retain_quest_mirrors`). protocol v22 부터 baseline 은 연결·세션당 한 번이다. 월드 이동은 mirror 와 동기화
  상태를 건드리지 않고(세션 snapshot 은 접속 때만 적용된다), 이동 중의 변경도 live 로 받는다. 퀘스트 요청만 월드에 묶인다.

### 원격 의도 (STEP 5-4)

- 플레이어의 퀘스트·업적 요청은 `QuestReplicationService.execute_intent()` 한 경로로 들어온다(원격 peer, 호스트 플레이어, 오프라인 공통).
  순서: 전송자·attachment → sequence 소비 → payload → world/revision → 살아 있는 권위 actor(HURT·DODGE 아님) → 주민 거리·승인된 대화 → 규칙.
- 규칙 적용은 `GameSession` 의 알림 없는 명령(`report_npc_conversation`, `start_quest_command`, `report_quest_command`,
  `claim_quest_reward_command`, `claim_achievement_reward_command`)이 하고, 결과 알림은 서비스가 `GameplayNotificationService` 로 한 번 보낸다.
- 승인된 대화는 peer 별 런타임 값(npc, player, world, revision, attachment)이며 저장·복제하지 않는다. 같은 attachment·world·revision 에서
  주민이 닿는 동안만 `QuestInteractionContext` 가 되고, 새 TALK 가 이전 대화를 대신한다. peer 이탈 시 sequence 와 함께 버린다.

`ResidentState`는 주민 ID, `unlocked`, `current_state: StringName`을 가진다.
ID는 기존 JSON의 바깥 키이며 값은 계속 `{"unlocked": true, "state": "idle"}`이다.
주민 정의 Registry와 새 주민 AI는 도입하지 않았다.

`SurvivalState`는 허기·갈증·진행도 감소율을 소유한다. `SurvivalComponent.configure()`에
`GameSession.player.survival`을 전달하면 동일 객체를 공유한다. 컴포넌트는 기존 계산과
시그널을 담당하고, PlayerActor는 이동·전투·피해 처리를 계속 담당한다.
씬에서 생존 Dictionary를 만들어 세션에 복사하는 경로는 제거했다.

## 새 게임 콘텐츠

`data/content/game_start/default_game_start.tres`가 현재 시작 설정이다.
`GameStartDefinition`은 `ContentDefinition`이므로 기존 ContentRegistry의 재귀 검색과
`validate_all()`에 자동 참여한다. Registry 코드는 바꿀 필요가 없다.

초기 아이템은 `StartingItemDefinition` 배열이며 ID·수량·내구도를 가진다.
초기 주민은 `StartingResidentDefinition` 배열이다. 시설 레벨과 능력치는 typed Dictionary,
해금 목록은 typed Array다. 설정은 실제 상태로 복사하며 런타임에서 Resource를 변경하지 않는다.
시작 수량·장비·시설·주민·난이도·생존 수치·체력·위치를 바꿀 때 GameSession 수정은 필요 없다.

시작 설정 타입, 콘텐츠 참조, 수량, 용량, 장비 슬롯·내구도, 주민 ID 중복, 능력치와
위치를 검증한다. 잘못된 설정이면 GameSession은 `push_error`를 기록하고
`start_new_game()`이 `false`를 반환한다. 메뉴는 씬에 진입하지 않고 오류를 표시한다.

## 저장 경계

영속 상태를 쓰는 추가 이벤트 소비자는 현재 모델을 설치한 뒤 `GameSession.register_gameplay_state_consumer()`에 등록한다. 이 콜백은 자신의 세션 상태만 동기 변경한다. 외부 신호는 상태 적용이 끝난 뒤에 게시한다. 일반 관찰자에는 `subscribe_gameplay_events()`를 쓴다. dispatcher와 소비자는 New Game·Load·호스트 종료에서 교체하고, 동일 세션 재접속은 설치된 모델과 소비자를 유지한다.

production 저장은 `GameSession.export_persistent_state()`가 Save v6의 `shared`와
`players[player_id]`(v4 envelope 그대로)를 만들고, 로드는 v1–v5 migration 뒤 `prepare_persistent_restore()`와
`apply_persistent_snapshot()`을 거친다. 새 게임(`progression.reset`)은 보존 영역까지 비우고, load 는 staged 모델로
교체하며, 같은 세션 재접속은 설치된 개인 진행(퀘스트·보존 기록·도전과제) 객체를 그대로 다시 연결한다. 어느 경로도
AUTO 시작·완료 사건·지급을 만들지 않는다. 도전과제는 load 확정 직후에만 저장된 통계로 한 번 재평가한다. 각 State의 `to_save_dict()`와 `restore()`는 자기
도메인만 직렬화·검증한다. v1–v3 flat snapshot builder는 migration regression test 전용으로
유지하며 live load 경로에서 직접 적용하지 않는다.

`PlayerRuntimeState`(peer 단위, transient)는 `life_id`/`life_phase`/`death_result`와 함께
`combat: CombatRuntimeState`(`stamina`, `max_stamina`)를 소유한다. 스태미나의 canonical
owner는 이 runtime state 하나뿐이며 `CombatComponent`는 참조만 갖고 소비·재생 로직을
수행한다. `_add_player_state()`에서 `max_stamina` stat으로 초기화하고, respawn으로 새 life를
arm할 때(`arm_player_life`, 완료된 death result가 있을 때)만 다시 가득 채운다. 사망 없는
월드 전환은 현재 값을 유지한다.

`PlayerState`(영속, Save v4 대상: stats·inventory·equipment·survival·effects)와
`PlayerRuntimeState`(transient, 저장하지 않음: life_id·life_phase·death_result·combat)는
서로 다른 영역이다. **스태미나는 Save v4의 persistent field가 아니다.** 대신 Protocol v13부터
서버가 authoritative 값을 클라이언트에 복제하며, client의 `PlayerRuntimeState.combat`은 그
값을 담는 runtime mirror다. 클라이언트는 스태미나를 스스로 재생하지 않고 HUD도 이 mirror를
읽는다. 복제 경로는 [멀티플레이](multiplayer.md)의 "Authoritative stamina replication
(Protocol v13)"을 따른다.

전투 action 상태는 어느 쪽에도 들어가지 않는다. `CombatActionController` 의 상태(HURT, DODGE
포함), `PlayerHurtComponent` 의 hit-stun timer, `PlayerDodgeComponent` 의 dodge timeline 과
i-frame 창, `CombatComponent` 의 combo index 와 step elapsed, `CombatInputBufferComponent` 의
pending intent 와 만료 시간은 전부 **scene-local** 이라 월드를 전환하거나 부활하면 새 액터가
`IDLE` 에 빈 buffer 로 시작한다.
따라서 Save v4 에도, 복제 payload 에도 들어가지 않는다. 반대로 dodge 가 소비한 스태미나는
위의 `CombatRuntimeState` 가 소유하므로 월드 전환 뒤에도 그대로 남는다.

save format은 **4**이다. `peer_id`와 network/runtime revision은 저장하지 않으며, Host의
attached/detached canonical PlayerState와 personal progression은 persistent `player_id`로
저장한다. v1 → v2 → v3 → v4 migration을 거치며 진행 중 원정은 재개하지 않는다.
[저장 형식](save_format.md)을 따른다.

누락된 inventory/진행/주민 데이터는 빈 상태로 복원한다. 생존 수치·위치·난이도와
능력치의 누락/오류는 검증된 시작 설정을 사용하며, 체력 누락 시 복원한 max_health를 사용한다.
이전 세션의 생존 수치나 임시 능력치 Modifier가 새 로드에 섞이지 않는다.
알 수 없는 item/quest/equipment/facility는 경고와 함께 제외한다. 지역·출구·플래그 문자열은
기존처럼 보존한다. 잘못된 envelope는 현재 세션을 건드리지 않고 로드 실패한다.

## 알림 소유권

`GameSession.notifications`(`GameplayNotificationService`)가 HUD status text의 소유자다. `last_message`는 이 프로세스의 local 메시지(일반 변수)이며 저장·복제 상태가 아니다. HUD refresh signal(`remote_message_received`)은 host에서 notification을 받았을 때만 발생하고, local 쓰기와 session 정리는 UI callback을 동기 실행하지 않는다. 다른 플레이어를 위해 실행되는 권위 코드는 `notify_player`/`notify_shared`로 대상 `player_id`를 지정한다. 세부 정책은 [multiplayer.md](multiplayer.md)의 Per-player gameplay notifications를 따른다.

## 호환 API와 시그널

과거 `player_inventory`, `player_stats`, `settlement_storage`, `quest_states` 등의 state-property
facade는 production과 tests가 typed owner API로 이동한 뒤 제거했다. `GameSession.player`만
local-player 호환 view로 유지하며 active peer와 persistent registry가 참조하는 동일한
canonical PlayerState를 반환한다. 새 코드는 `GameSession.player`, `settlement`, `progression`,
`adventure`, `difficulty`의 typed API를 사용한다.

새 게임은 모델 내용을 초기화한다. restore는 독립 SessionSnapshot을 검증한 뒤 모델을 교체한다. `_create_models()`와
relay 연결은 반복 호출에 안전하다. 외부 객체 교체용 compatibility setter는 제거했다.
새 코드는 모델 객체를 교체하지 말고 InventoryModel API로 내용을 변경한다.
기존 여덟 GameSession 시그널은 유지한다.

## 플레이어 스킬 쿨다운 (S2)

`PlayerState.skills`(`SkillState`, `RefCounted`)가 플레이어별 스킬 쿨다운의 잔여 초를 `StringName` 스킬 ID별로
소유한다. 쿨다운 길이는 `SkillDefinition.cooldown_seconds`에서 읽어 `start(id, seconds)`에 넘기며 공유 `.tres`에는
잔여 시간을 쓰지 않는다. `PlayerRuntimeState`는 연결마다 다시 만들어지므로 쿨다운을 두지 않는다. 액터 타이머·새 autoload도 없다.

- **진행 조건.** `GameSession._process(delta)`가 효과와 같은 게이트를 플레이어마다 한 번 평가해 같은 `delta`로
  `effects.tick()`과 `skills.tick()`을 한 번씩 호출한다. 게이트는 권위 시뮬레이션, 비어 있지 않은 세션 ID,
  `SETTLEMENT`/`ADVENTURE`, 연결된 `players`, `LifePhase.ALIVE`, `effects.paused == false`다. `paused`는
  `EffectRuntimeModel.tick()`만 내부에서 읽으므로 게이트에서 명시적으로 확인한다.
- **멈추는 경우.** 분리(`detach_player`)된 플레이어는 `players`에 없고, 사망·부활 대기는 `ALIVE`가 아니다. 오프라인
  `complete_respawn()`은 효과 정지를 풀어도 생명이 `RESPAWNING`이므로 `arm_player_life()` 뒤에만 다시 흐른다.
  메뉴 단계와 비권위 미러에서도 흐르지 않는다.
- **유지되는 경우.** 같은 `player_id`의 재연결은 `_player_states_by_id`의 같은 `PlayerState`를 붙이므로 잔여 시간이
  이어진다. 월드 이동과 액터 교체는 `PlayerState`를 바꾸지 않는다.
- **비우는 경우.** `PlayerState.reset()`과 `restore()`는 쿨다운을 비운다. 새 게임과 세션 종료는 레지스트리를 비우고 새
  `PlayerState`를 만들며, 은퇴한 상태는 더 이상 tick 되지 않는다. `restore()` 자체는 쿨다운을 읽지 않는다.
  Save v7은 효과 복원 뒤 `SkillCooldownSaveCodec`이 `SkillState.restore()`로 채운다(S3, [저장 형식](save_format.md)).
- **신호와 재시작.** `cooldown_started`는 수락된 `start()`마다, `cooldown_finished`는 0에 도달한 tick에서 한 번
  나간다. 항목은 신호 전에 지운다. 쿨다운 중인 스킬의 `start()`는 거절하며 시간을 늘리거나 줄이지 않는다.
  0 이하·NaN·무한대 입력은 무시한다. `reset()`은 만료가 아니므로 `cooldown_finished`를 보내지 않는다.
- **권위.** `SkillState`는 `PlayerState`의 변경 guard(`GameSession.can_mutate_authoritative_state`)를 공유한다.
  guard가 거짓인 미러에서는 `start()`와 `tick()`이 아무것도 바꾸지 않으므로 클라이언트가 스스로 만료를
  선언하지 못한다. 소유자 동기화 경로는 S7·S8에서 만든다.

## 단축키 배치와 현재 마나

`PlayerState.hotbar`(`SkillHotbar`, `RefCounted`)가 1~8번 키에 놓인 스킬·소비 아이템 ID를 소유한다. 표시용 선호값이며
게임플레이 권한이 아니다. 키를 누르면 그 자리의 정의가 가진 기존 명령(스킬의 고정 `slot`, 아이템 ID)을 보낼 뿐이고, 잠긴
스킬을 놓아도 사용 권한은 생기지 않는다.

- **유지와 초기화.** `reset()`은 기본 배치로, `restore()`는 저장 기록으로 채운다. 같은 `player_id`의 재연결과 월드 이동은
  같은 `PlayerState`를 쓰므로 배치가 그대로다.
- **소유자.** 호스트·싱글플레이의 배치는 세션 저장에 들어간다. 클라이언트는 호스트 저장에 쓰지 않으므로
  `GameSession.apply_network_snapshot()`이 로컬 플레이어를 붙인 뒤 `client_preferences()`로 자기 파일에서 읽고, 배치를 바꿀
  때마다 같은 파일에 쓴다.
- **현재 마나.** `PlayerState.mana`·`max_mana`는 `stats`의 `mana`·`max_mana` 기본값에서 계산한다. 키가 없으면 가득 찬
  100이다. 권위 쪽에서는 마나 포션만 이 값을 바꾸고, 클라이언트는 소유자 아이템 스냅샷의 `mana`를 미러한다.

## 플레이어 스킬 발동 (S4)

`GameSession`이 `SkillService`(`core/services/skill_service.gd`, `RefCounted`)를 하나 둔다. 입력·HUD·RPC는 없다.

- `resolve_skill_access(player_id, skill_id) -> SkillAccess`: `valid`, `granted`, 최종 `stamina_cost`. 지금은 정의의
  `granted_by_default`와 `stamina_cost`를 그대로 쓰며 상태를 바꾸지 않는다. P5 퍽은 같은 조회에 합친다. 테스트는
  `set_skill_access_override_for_tests(Callable)`로만 권한을 바꾼다(운영 콘텐츠 불변).
- `try_use_skill(actor, slot) -> SkillUseResult`: 슬롯 → 진행 중 커밋 → 액터 유효성 → 시뮬레이션 권위 → 액터가 그
  플레이어의 `PlayerState`·현재 권위 액터(`NetworkManager.authoritative_actor`)인지 → 생명(`ALIVE`, `has_current_life()`)
  → 세션 ID·`SETTLEMENT`/`ADVENTURE`·플레이어 월드 → 월드 대조(멀티플레이는 항상, 오프라인은 액터에 `world_id`가 있을 때)
  → `IDLE`이고 피격·회피·등반·귀환 채널·예약 입력 없음 → 사용권 → 쿨다운 → 효과·비용·쿨다운 콘텐츠 → 스태미나 순으로
  검사한다. 공중 사용은 허용한다. 코드는 `INVALID_SLOT / INVALID_CONTENT / NO_AUTHORITY / INVALID_ACTOR /
  INVALID_SESSION / NOT_ALIVE / BUSY / LOCKED / COOLDOWN / NO_STAMINA / OK`이며 결과에 슬롯·스킬 ID·최종 비용이 있다.
- **한 번의 커밋.** 검사가 끝난 뒤 `StatBlock.begin_update()` 안에서 `CombatComponent.spend_stamina()` → 쿨다운 시작 →
  `apply_effect(definition, NONE, "skill:<skill_id>", false, skill_id)`를 한 번씩 하고 `end_update()`로 스탯 통지를
  모아 보낸다. 커밋 중에는 `can_read_committed_gameplay_state()`/`can_replace_gameplay_state()`가 거짓이라 저장·로드가
  거절되고, 다시 들어온 발동은 `BUSY`다. 성공한 뒤에만 `GameSession.player_skill_used(peer_id, result)`가 한 번 나간다.
  거절은 스태미나·쿨다운·효과·예약 입력·행동 상태를 바꾸지 않는다. 스태미나 재생은 기존 물리 tick이 맡는다.

## 별자리 퍽 포인트와 등급 (P3)

`PersonalProgressionState.perks`(`PerkState`)가 플레이어(`player_id`)별 투자 등급만 소유한다. 0등급은 기록하지 않는다. 총점·사용점·
잔여점은 저장하지 않고 매번 계산한다: 총점은 `PerkPointPolicy`(시작 1점 + `first_collection`·`first_hunt`·`first_craft`·
`first_quest`·`safe_return` 중 해금한 업적마다 1점, 최대 6점, 업적 기록이 없으면 1점), 사용점은 보유 등급까지의 비용 합이다. 업적
보상 수령·재평가·같은 사건 재통지는 해금 기록을 바꾸지 않으므로 점수를 더 주지 않는다. 정책 ID는 콘텐츠 검증에서 확인하고 최대
6점이 그래프 검증의 예산이다.

- `PerkService.quote(progression, perk_id)`는 상태를 바꾸지 않고 현재·최대·다음 등급, 다음 비용, 총·사용·잔여점, 미충족 선행
  (현재·필요 등급)과 `PerkQuote.Code`(OK, UNKNOWN_PERK, MAX_RANK, PREREQUISITE, NO_POINTS)를 돌려준다.
- `try_rank_up(progression, perk_id, expected_rank, expected_revision)`은 같은 규칙을 다시 평가하고, 요청이 본 등급·revision과
  다르면 STALE_RANK / STALE_REVISION으로 거절한다. 성공하면 정확히 한 등급만 올리고 revision을 1 올린다. 실패는 아무것도 바꾸지 않는다.
- `PerkState.revision`은 런타임 값(저장하지 않음)이고 등급 변경과 실제 예산 변경 때 오른다. `GameSession`은 `achievement_state_changed`
  뒤 총점이 바뀐 경우에만 한 번 `perk_state_changed(player_id, revision)`을 내보낸다. 새 세션·플레이어 등록 때 현재 총점을 조용히
  기록해 둔다. 구매 진입점과 권위 검사는 P6, 저장은 P4다.

## 별자리 퍽 효과 적용 (P5)

`PerkEffectResolver`가 검증된 등급에서 효과를 한 번에 계산한다: 별마다 `perk:<perk_id>` 출처의 가산 스탯 보정, 해금 스킬,
스킬별 비용 감소 합계. `apply_to_stats()`는 `StatBlock.begin_update()/end_update()` 안에서 별의 출처를 `replace_source()`로 바꾸고
등급이 사라진 별의 출처만 지운다. 기본값과 공유 정의는 쓰지 않고, 같은 등급으로 다시 적용해도 값·출처 수가 같다. 퍽은 시간 효과
목록에 넣지 않는다. 장비 재구성(`sync_equipment()`)은 장비 출처만 바꾸고 `preview_equipment_stats()`의 복사본은 퍽 출처를 포함한다.

`GameSession.apply_perks(player_id)`가 적용 지점이다. 연결된 플레이어면 `CombatRuntimeState.set_max_stamina()`로 상한만 바꾸고
현재 기력은 유지한다(긴 호흡 구매 직후 40/100 → 40/115). 호출 시점:

- 구매·예산 변경(`perk_state_changed`), `attach_player()`(새 상태는 런타임이 기력을 채우기 전에), 저장 복원(각 플레이어를
  `_add_player_state()` 전에), 클라이언트 개인 상태 미러가 `StatBlock`을 바꿀 때(`private_state_changed`), 멀티플레이 세션 종료 후 남는
  로컬 상태(그 세션의 퍽 제거). 새 게임은 새 `StatBlock`에 퍽이 없다. 부활은 `StatBlock`을 바꾸지 않고 기존 충전 규칙(최종 최대치)을 따른다.

`SkillService.resolve_access()`(= `GameSession.resolve_skill_access()`)는 사용권을 정의 기본값 ∪ 퍽 해금으로, 비용을
`max(0, 정의 비용 - 감소량 합계)`로 계산한다. HUD·발동 검증·실제 지불이 같은 조회를 쓰고, 수치가 바뀌어도 진행 중인 쿨다운은
그대로다. 멀티플레이에서는 퍽 변경 때 `PlayerSkillReplicationService`가 소유자 스킬 상태를 다시 보낸다(사용권·비용 서명 변경).

## 별자리 퍽 구매 확정 (P6)

`GameSession.quote_perk(player_id, perk_id)`는 순수 조회이고, `rank_up_perk_command(peer_id, perk_id, expected_rank,
expected_revision, expected_session_id)`가 호스트 쪽 유일한 구매 진입점이다. 검사 순서와 `CommandResult.code`:

| 코드 | 조건 |
|---|---|
| `no_authority` | `can_mutate_authoritative_state()`가 거짓(클라이언트·복원 중 호스트) |
| `busy` | 다른 퍽·스킬 커밋 또는 이벤트 처리 중, 회피·귀환 채널 중 |
| `invalid_player` | 연결되지 않았거나 개인 기록이 없는 플레이어 |
| `stale` | 다른 세션의 요청, 또는 요청의 기대 등급·revision이 현재와 다름 |
| `dead` | 생명 단계가 `ALIVE`가 아님 |
| `transition` | 멀티플레이에서 그 피어의 월드가 아직 준비되지 않음 |
| `expedition` | 그 피어가 정착지에 있지 않음(다른 파티원의 원정은 막지 않음) |
| `no_actor` | 현재 생명의 권위 액터가 없음 |
| `hurt` | 피격 경직 중 |
| `no_points` / `prerequisite` / `max_rank` / `unknown_perk` | `PerkService` 규칙 |
| `ok` | 한 등급 구매 |

`PerkService`가 후보를 먼저 평가한 뒤 등급·파생 효과(`apply_perks`, 사용권·비용은 그 결과에서 계산)·revision을 한 묶음으로
확정한다. 그동안 `_perk_committing`이 `can_read_committed_gameplay_state()`/`can_replace_gameplay_state()`를 거짓으로 만들어 동기
신호 안의 저장·로드·재구매를 막는다. 완료 후 `perk_state_changed(player_id, revision)`를 한 번 내보내고, 실패는 아무 신호도 내지
않는다. 같은 등급으로 다시 적용할 때는 스탯 출처를 바꾸지 않아 스탯 신호가 나가지 않는다(`StatBlock.source_matches()`).
테스트 전용 지급 버튼은 없다. UI(P9)와 네트워크(P7)는 같은 코드를 쓴다.

## 명령의 확장 지점

사망 손실·부활은 DeathResolutionService, 출입구는 ExitService, 선행 조건은
ProgressionService, 제작 거래는 CraftingService에 둔다. GameSession은 결과를 적용하고
시그널을 발행한다. PlayerState.effects는 장면에 독립적인 EffectRuntimeModel이다.
AdventureSession.rules는 원정 시작 때 확정한 AdventureRulesSnapshot이다.
더 자세한 흐름은 [아키텍처](architecture.md)를 참고한다.

권위 GameplayEvent의 추가 소비자는 GameSession에서 세션 단위로 연결한다. 귀환 아이템 효과 데이터화와 제작 대기열은 후속 확장 대상이다.
Inventory 슬롯/ItemInstance 구조와 기존 컴포넌트의 플레이 책임은 유지했다.

## 안정화 기준점

Persistent registry는 `_player_states_by_id[player_id]`, active attachment는
`players[peer_id]`와 `_attached_player_ids[peer_id]`가 담당한다. `attach_player`는 같은
canonical 객체를 연결하고, `detach_player`는 연결만 해제하며, `remove_player_state`만
persistent state를 삭제한다. Client의 remote placeholder는 disconnect 때 제거한다.

프로세스 재시작 뒤에도 Save v4는 canonical registry를 `player_id`로 복원하고 runtime
`peer_id`는 복원하지 않는다. Host Saved Game 직후 local profile만 peer 1에 attach되며
remote records는 detached canonical state다. 새 ENet peer의 handshake가 같은 inactive
`player_id`를 제출하면 그 객체를 재사용한다. NetworkManager의 peer/player mapping,
world-ready, private/session receive flags, spawn assignment는 현재 transport/session 전용
cache이며 disconnect와 transport reset에서 제거된다. `validate_runtime_invariants()`는 active
mapping의 양방향 대칭과 GameSession attachment, owner/session-bound spawn cache를 점검하되
detached canonical player 자체는 오류로 취급하지 않는다.

현재 world 참여는 별도의 `_player_world_states[player_id]` canonical registry가 담당한다.
`PlayerState`는 stats/items/effects 등 개인 상태이고 `PlayerWorldState`는 Settlement 또는
`adventure:<region_id>` 참여만 나타낸다. Active peer 조회는 기존 양방향 identity mapping을
통해 player world를 해석한다. 외부 query는 복사본을 반환하며, host/offline mutation만
revision을 증가시킨다. `GameSession.phase`와 `AdventureState.active_session`은 offline/기존 UI
호환 facade로 남지만 multiplayer player 위치의 source of truth가 아니다. World assignment,
pending transition, `(world_id, revision)` ready state는 Save에 포함되지 않는 runtime cache다.

멀티플레이 Host의 presentation scene은 authoritative simulation owner가 아니다.
`ServerWorldRoot`가 현재 active `PlayerWorldState`에서 필요한 world 집합을 파생하고, occupied
world마다 하나의 `ServerWorldRuntime`을 유지한다. 각 runtime은 별도 `SubViewport.World2D`에
player/enemy/loot/interaction simulation을 두므로 좌표나 collision layer가 같아도 다른
world와 물리 query가 교차하지 않는다. 참가자 registry를 복제하지 않고
`GameSession.peer_ids_in_world()`를 source of truth로 사용한다.

Network entity cache는 `(world_id, entity_id)`로 scoped되고 movement/enemy/loot/combat/gather
replication은 same-world ready peers만 대상으로 한다. 모든 world payload는 current assignment
revision과 결합되어 전환 전 delayed packet을 무시한다. owner-private state는 identity owner
경계, shared progression은 기존 session-wide 경계를 유지한다. Save v4에는 runtime world,
runtime entity, ready revision을 기록하지 않으며 active Adventure save/resume도 계속 지원하지
않는다.

PlayerState는 reset/restore 시 이전 EffectRuntimeModel의 periodic과 이전 StatBlock의
stat_changed 연결을 명시적으로 해제한다. 외부에서 이전 RefCounted를 보관해도 현재
PlayerState에 콜백하지 않는다. 이전 효과 모델은 paused 상태로 폐기된다.

Actor마다 생명 세대 번호를 부여한다. 사망·체력 콜백은 현재 세대인지 검사한다.
새 게임과 로드도 세대를 무효화한다. complete_respawn은 효과 pause를 해제하고,
새 Actor의 arm_player_life가 사망 결과 캐시를 지운다. 잘못된 전이는 false를 반환한다.
신규 세션 생성은 기존 플레이 전이와 구분하여 상태를 재설정한다.

자세한 복원 순서와 한계는 [안정화 보고](stability_baseline.md)를 참고한다.

## Inventory layout ownership

Fixed slot indices, holes and transient expansion belong to each InventoryModel. PlayerState/SettlementState bulk reset, restore and mirror application replace contents/capacity together without replacing model objects. Capacity changes participate in existing owner revisions. Save v4 and v16 owner mirrors still use dense item records; exact layout persistence/replication is deferred to Stage 3. See [inventory_slots.md](inventory_slots.md).

## Stage 3 indexed persistence

PlayerState and SettlementState now serialize fixed layouts in Save v5. v17 owner/shared snapshots preserve those layouts; actor life, world state and replication revision remain transient. See [inventory_persistence.md](inventory_persistence.md).
