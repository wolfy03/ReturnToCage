# STEP 3-1 결과 — 콘텐츠 정의 확장, 이벤트 타입 계약, 콘텐츠 그래프 검증

작성 2026-12-04 KST. 지시문: [step3-1_content_and_event_contracts.md](step3-1_content_and_event_contracts.md).

## 1. 기준

| 항목 | 값 |
|---|---|
| 기준 master | `5a200d7` (3-0 통합 기준선 + 보고서, fast-forward 로 반영) |
| 작업 브랜치 | `feature/quest-achievement-step3-domain-models` |
| 코드 커밋 | `a92a450` 보스 분류 → `5280078` 이벤트 계약 → `6ef4113` 퀘스트 정의 → `67cb804` 도전과제 정의 → `14ac429` 그래프·배치 검증 → `5b6941c` 테스트 |
| 저장 / 통신 | `SaveManager.CURRENT_VERSION = 5`, `NetworkProtocol.VERSION = 20` (변경 없음) |
| production 콘텐츠 | 37 resources (변경 없음. `sewer_supplies.tres` 에 objective_id 2개만 추가) |

## 2. 확정한 계약

### 2.1 이벤트 타입 (`QuestObjectiveDefinition.ObjectiveType`)

- 기존 0~4 정수값 유지. 신규 5~11 을 뒤에 추가: CRAFT_ITEM, COMPLETE_ADVENTURE, COMPLETE_QUEST, DEFEAT_BOSS,
  PLAYER_DEATH, SURVIVE_DURATION, USE_ITEM. 착수 전 grep 으로 5 이상의 예약값이 코드·콘텐츠에 없음을 확인했다.
- 타입별 target 의미·수량 범위·기여자 필수 여부를 `QuestObjectiveDefinition` 의 상수/정적 함수 한 곳에 두고
  (`valid_target`, `max_event_amount`, `requires_actor`, `fixed_target`, `is_known_type`) `GameplayEvent.is_valid()` 가
  그대로 사용한다. 표는 `docs/content_authoring_guide.md` "퀘스트·도전과제 정의 규칙" 절.
- 0~4 의 수량(1..2^31-1)·기여자 규칙은 기존 그대로다. 기존 테스트의 KILL_ENEMY amount 5 같은 호출도 계속 유효하다.
- 단일 사실 타입(COMPLETE_ADVENTURE, COMPLETE_QUEST, DEFEAT_BOSS, PLAYER_DEATH)은 amount 1 고정.
- 고정 통계 키: PLAYER_DEATH=`player_death`, SURVIVE_DURATION=`survive_seconds`. 콘텐츠 ID 조회와 분리.
- 퀘스트 목표 allowlist = 기존 0~4. COMPLETE_QUEST 를 퀘스트 목표에서 막아 한 dispatch 안의 연쇄 완료를 원천 차단.
- USE_ITEM 대상 = `ItemDefinition.is_consumable()` 또는 RETURN_ITEM 분류, 장비 제외(기존 `try_use_item` 규칙과 같다).
  CRAFT_ITEM 대상 = 어떤 레시피의 출력인 아이템.
- 신규 타입의 운영 생산자는 연결하지 않았다(STEP 5).

### 2.2 QuestDefinition / QuestObjectiveDefinition

| 필드 | 기본값 | 검증 |
|---|---|---|
| `category` MAIN/SIDE | SIDE | 범위. `repeatable` 과 독립 |
| `start_policy` EXPLICIT/NPC/AUTO | EXPLICIT (기존 동작) | NPC 는 `offer_npc_id` 필수, `offer_npc_id` 는 NPC 에서만, AUTO+repeatable 금지 |
| `offer_npc_id`, `report_npc_id`, `report_required` | 빈 값 / false | 주민 ID(`StartingResidentDefinition.resident_id`) 존재, `report_required` ⇔ `report_npc_id` |
| `unlock_region_ids`, `unlock_exit_ids`, `unlock_flags` | 빈 배열 | Resource 종류, flag 형식, 중복, PERSONAL 퀘스트 금지 |
| 목표 `objective_id` | — | 비어 있지 않음, snake_case, 퀘스트 내 유일 |
| 목표 `stage` | 0 | 0..99, 0부터 연속 |

- NPC 의 안정 ID 출처: 별도 NPC ContentDefinition 이 없으므로 `GameStartDefinition.residents[*].resident_id`.
  TALK_TO_NPC 와 같은 조회(`QuestObjectiveDefinition.is_resident`)를 쓴다.
- ID 형식(`[a-z_][a-z0-9_]*`)은 퀘스트·도전과제·목표·조건·퀘스트 flag 에만 적용했다. 다른 콘텐츠 종류는 바꾸지 않았다.
  기존 테스트의 `_test_*` 임시 퀘스트도 이 형식을 만족한다.
- 기존 0 보상량 허용은 유지(새 상한 9999 만 추가). 배포 데이터에 0 보상은 없다.
- `sewer_supplies.tres`: index 0 → `collect_rusty_scrap`, index 1 → `upgrade_workbench`. 목표·보상·scope·정책 의미 불변.
  Milo 제공/보고 변형은 fixture(`QuestAchievementFixtures.sewer_supplies_extended()`)로만 존재한다.

### 2.3 보스 분류

`EnemyDefinition.is_boss: bool = false`. 배포 적(sewer_beetle, frog)은 일반 적. DEFEAT_BOSS 대상 검증이 이 필드만 본다.
Monster Editor 예제의 `enemy_definition.gd` 해시는 `check_godot_contract.py --refresh-bindings` 로 갱신했다
(값 비교 205개 통과 후, 두 예제 각 1줄).

### 2.4 Achievement 정의

- `AchievementDefinition`(ContentDefinition): title(필수), description, category(EXPLORATION…SPECIAL, 0~6 고정),
  hidden, conditions(AND, 1개 이상), reward_item_ids/amounts(선택, 신규 콘텐츠라 수량 1~9999).
- `AchievementConditionDefinition`(Resource): condition_id, kind(STAT_THRESHOLD / EVENT_OCCURRED), event_type,
  target_id, all_targets, threshold. 빈 target 은 `all_targets = true` 일 때만 허용. EVENT_OCCURRED threshold = 1.
  고정 키 타입은 all_targets 금지. 통계/사실 키는 `"<type>:<target>"`, 전체 대상은 `"<type>:*"` (`stat_key()`).
- production `data/content` 에는 도전과제를 추가하지 않았다. F-4 검증용 10종은 `tests/fixtures/quest_achievement_fixtures.gd`.

### 2.5 그래프·배치 검증

- `QuestAchievementGraphValidator.validate(definitions)`: 선행(완료)·후속(수령)·완료 목표를 "A 다음 B" 간선으로
  정규화. 같은 쌍의 양쪽 선언은 한 간선. 자기 참조, 한 목록 안의 중복 관계, 모든 순환(선행·후속·완료 목표·혼합)을
  경로와 간선 종류와 함께 오류로 보고한다(순환 위의 퀘스트는 시작·완료가 불가능하므로 전부 오류).
  시설 선행의 PERSONAL 퀘스트(현재 `facility_check` 가 공유 사전만 읽음), 아무것도 요구하지 않는 퀘스트 flag 도 오류.
- 경로 출력은 텍스트 정렬을 쓴다. Godot 의 `StringName` 정렬은 알파벳 순이 아니어서(내부 포인터 기준) 처음 구현에서는
  순환 시작점이 실행마다 달라질 수 있었다 — 테스트가 이를 잡아 수정했다.
- "공급원 없는 요구 flag" 는 검사하지 않는다: 배포 `field_gate` 가 공급원 없는 `field_route_unlocked` 를 요구하고 있어
  기존 콘텐츠를 깨뜨리기 때문이다. 반대 방향(퀘스트가 주는 flag 는 무언가 요구해야 함)만 검사한다.
- `ContentRegistry.validate_all()` 이 그래프 검증을 함께 실행한다. `validate_batch()` 는 `ContentOverlayRegistry`
  (기존 Registry 위에 후보를 겹친 읽기 전용 Node)에서 각 후보와 그래프를 검증하므로 함께 추가하는 정의끼리
  참조할 수 있고, 실패해도 Registry 는 바뀌지 않는다. 기존 `validate_batch` 의 batch 내 중복 ID 검사는 유지.
- 같은 `ContentOverlayRegistry` 를 이후 단계 테스트의 fixture registry 로 쓴다(새 autoload 없음).

## 3. 테스트

| 파일 | 내용 |
|---|---|
| `tests/unit/test_quest_definition_extended.gd` | enum 0~11 고정, 배포 퀘스트·적 호환, 12종 target·amount·기여자 규칙, 목표 ID/stage 검증 전 항목, 시작·보고 정책, 해금·보상 범위 |
| `tests/unit/test_achievement_definition.gd` | 카테고리·kind 값, F-4 10종 batch 검증, 조건 규칙 11종 + 유효 조건 9종, 정의·보상 규칙, 키 정규화 |
| `tests/unit/test_quest_achievement_graph.gd` | 배포 콘텐츠 무오류, 자기 참조·중복·양방향 정규화, 선행/후속/혼합/완료 목표 순환과 경로, 다이아몬드 정상, 시설 PERSONAL 선행, flag, overlay, batch 상호 참조·비변경 |
| `tests/fixtures/quest_achievement_fixtures.gd` | 이후 단계가 쓸 퀘스트·도전과제 builder (`sewer_supplies_extended`, `sewer_cleanup`, F-4 10종) |

기본 `run_all()` 에 등록, 집중 실행은 `--quest-content-only`.

## 4. 검증 결과

로그: `D:/Godot_Project/ReturnToCage/validation/quest-step3-1/` (`summary.txt`, `summary-rerun.txt`). 공식
`4.7.2.stable.official.ed1daf0bf`, Windows 11, 하네스 순차 실행.

| 검증 | 결과 | 근거 |
|---|---|---|
| Content validation | PASS | `CONTENT VALIDATION PASS (37 resources)` |
| 전체 Project Check | PASS | `ALL PROJECT CHECKS PASS`, Test Runner **7,458** assertions (3-0 기준선 7,254 + 신규 204), restart 1/25 |
| `--quest-content-only` | PASS | 204 assertions |
| `--quest-events-only` / `--event-transactions-only` / `--quest-journey-only` | PASS | 30 / 32 / 68 (3-0 과 동일) |
| Python `tools/tests` | PASS | 62 tests |
| Monster Editor 계약 / 확장성 | PASS | `MONSTER CONTRACT CHECK PASS (205 checks)`, `CONTRACT EXTENSIBILITY PASS` |
| ENet local 2·3·4 | 최초 FAIL → probe 수정 후 PASS | 아래 4.1 |
| ENet restart 2 valid | 최초 FAIL → 수정 후 PASS. 2 invalid·3 valid 도 PASS | 아래 4.1 |
| ENet world_runtime 2·3, forest 2·3, authority 2 | PASS | 최초 실행 |
| ENet worlds 2·3, protocol 2, disconnect `--ipv6 require`, forest 2·3(수정 probe) | PASS | 재실행 묶음 |

### 4.1 최초 ENet 실패와 수정

`test_multiplayer_local.py` 2·3·4 와 `test_multiplayer_restart.py --players 2 --scenario valid` 가 접속 단계에서 실패했다.
클라이언트 로그: `Session snapshot rejected: Content validation failed: _probe_personal_kill: quest objective has an empty
objective_id; ...`. 클라이언트는 세션 snapshot 을 받을 때 등록된 콘텐츠 전체를 검증하는데, `multiplayer_probe.gd`·
`multiplayer_restart_probe.gd` 가 코드로 등록하는 테스트 퀘스트에 새 필수 필드 `objective_id` 가 없었다.
게임플레이 회귀가 아니라 새 콘텐츠 규칙을 테스트 fixture 가 따르지 않은 것이며, 검증 규칙은 완화하지 않고 세 probe
(`multiplayer_probe`, `multiplayer_restart_probe`, 같은 형태의 `multiplayer_forest_probe`)의 목표에 ID 를 채웠다.
이 경로는 "런타임에 등록되는 모든 퀘스트 정의도 새 규칙을 만족해야 한다" 는 점을 보여 준다 — 3-2 이후 fixture 도
`QuestAchievementFixtures` builder 를 쓰거나 objective_id 를 반드시 채운다. 단일 프로세스 테스트가 코드로 만든 퀘스트
(`stability_tests`, `test_quest_event_contract` 등)는 등록 중 `validate_all()` 을 거치지 않아 영향이 없었다.

### 4.2 원격 CI (`02f5455`)

| run | 결과 |
|---|---|
| [47351586948](https://github.com/wolfy03/ReturnToCage/actions/runs/47351586948) Godot validation | **success** attempt 1, 7 job(headless, windows-build, windows-editor-e2e, windows-exe-content-enet, windows-exe-lifecycle-headless/rendered, windows-demo) |
| [47351587096](https://github.com/wolfy03/ReturnToCage/actions/runs/47351587096) Python Monster Editor | **success**, 4 job(core ubuntu/windows, godot-contract, gui-windows) |

Python Map Editor workflow 는 경로 조건에 걸리지 않아 실행되지 않았다.

판정: **PASS**. 3-2 시작 조건(정의 필드·enum·overlay registry·fixture builder) 충족.

### 4.3 기존 이슈 관측 (이번 변경과 무관)

master `5a200d7`(3-0 보고서 커밋)의 Godot validation [47346256757](https://github.com/wolfy03/ReturnToCage/actions/runs/47346256757):
windows-build 는 이번에는 통과(`--editor --quit` crash 미재현), `windows-exe-lifecycle-headless` 가
`FUNCTIONAL_FAIL / input_authority`(dodge 후 `ready_action`)로 실패. 같은 코드 트리에서 `27f0fde` attempt 1 에 이어
두 번째다(`runtime_stabilization.md` 1.5 미해결 이슈, 문서 기록상 릴리스 1/10 보다 잦게 관측). 재실행하지 않았다.

## 5. 남은 사항·후속 단계 전달

- Monster Editor 는 `is_boss` 를 편집하지 않는다. 보스를 만들 때 정의 파일에서 직접 설정해야 하며, 편집기가 같은 적을
  다시 게시할 때 이 값이 보존되는지는 보스 콘텐츠를 만들기 전에 확인해야 한다(현재 보스 없음).
- `category` 기본값 SIDE 는 표시 정책이며 `sewer_supplies` 를 MAIN 으로 둘지는 제품 결정이다(배포 파일은 바꾸지 않았다).
- 3-2 로 넘길 것: 기존 `claim_reward` 는 정책과 무관하게 후속 퀘스트를 즉시 시작한다. NPC 정책 후속 퀘스트를
  어떻게 다룰지(수락 가능 상태로만 둘지) 3-2 에서 정해야 한다. `SharedProgressionSnapshot._known_flags()` 는 아직
  퀘스트 flag 를 출처로 인정하지 않는다(3-2 기록, STEP 5 활성화 전 처리).
