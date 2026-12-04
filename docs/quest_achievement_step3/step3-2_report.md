# STEP 3-2 결과 — 퀘스트 도메인 모델: 운영 격리, 단계 진행, 회차·보고·수령 이력

작성 2026-12-05 KST. 지시문: [step3-2_quest_domain_model.md](step3-2_quest_domain_model.md).

## 1. 기준

| 항목 | 값 |
|---|---|
| 시작 | `53e5825` (3-1 결과 + CI 기록), origin/master `5a200d7` |
| 코드 커밋 | `1a2cfa8` 진행 모델·회차·v5 차단 → `d18ca5e` 확장 규칙 QuestSystem → `3d26709` 테스트 |
| 저장 / 통신 | Save v5, Protocol v20 (변경 없음) |

## 2. 운영 모델과 신규 모델의 관계 (원본 TASK A)

- **복제본을 만들지 않았다.** `QuestState`/`QuestSystem`/`ProgressionService` 를 확장했고 규칙 차이는 생성자 인자
  `QuestSystem.extended_rules` 와 `ProgressionService.check_quest_start/facility_check(history)` 인자 하나씩이다.
- `GameSession._create_quest_system()` 은 `extended_rules = false`(legacy). 운영 플레이는 STEP 2.1 과 같게 동작한다:
  시작 정책·NPC 문맥·보고·expected run·해금 보상·이력 기반 선행을 쓰지 않는다.
- 신규 필드가 활성화되는 조건: `extended_rules = true` 로 만든 QuestSystem(현재 `QuestDomainHarness` fixture 뿐).
  진행 표현(ID 기반 map + index view)과 stage 적용, 회차 필드 자체는 두 규칙 모두에서 같은 코드다 — 배포 콘텐츠는
  모두 stage 0 이므로 결과가 기존과 같다.
- **v5 유실 방지**: `QuestState.is_v5_representable()` = `adopt_v5_flags()` 의 역
  (`run_id == 1`, `completion_count == completed`, `claimed_count == reward_claimed`, `reported == completed`).
  하나라도 어긋난 레코드가 있으면 `SaveManager.can_save()` 가 퀘스트 이름과 함께 거절, 두 export 는 빈 값,
  `ProgressionState.to_save_dict()`/`personal_to_save_dict()` 는 `push_error` 후 빈 값, `QuestStateSnapshot.from_state()` 는
  error_message, `make_quest_snapshot()` 은 null. 조용히 v5 크기로 줄여 쓰는 경로가 없다.
- legacy 반복 재수락은 `begin_next_run(keep_history = false)` 로 run 1 에서 다시 시작하므로 운영 경로에서 위 상태가 생기지 않는다
  (테스트로 고정). 이전처럼 과거 회차 이력은 legacy 에서 보존되지 않는다 — 이것이 기존 동작이며 STEP 4 의 대상이다.
- 지시문 대비 변경: 3-2 지시문 초안은 "stage>0 진행 없음" 도 v5 표현 조건에 넣었으나, stage 는 정의에서 유도되고 index 배열로
  손실 없이 저장되므로 조건에서 뺐다. 표현 조건은 이관 규칙의 정확한 역으로 한정했다.
- STEP 4 저장 연결 지점: `QuestState.to_dict()`, `ProgressionState.restore()/restore_personal()`, `SessionSnapshot` 검증,
  `adopt_v5_flags()` 를 v5→v6 이관 함수로 사용. STEP 5 활성화 지점: `_create_quest_system()` 의 규칙 인자, Milo 어댑터가 만드는
  `QuestInteractionContext`, `QuestReplicationService` 의 expected run payload, 새 게임·신규 개인 attach 의 `evaluate_auto_starts()`.

## 3. 진행과 stage (원본 TASK C 진행 부분)

- canonical = `progress_by_objective_id`. `progress` 는 정의 순서의 읽기 전용 view(setter 는 `push_error`).
  쓰기 경로 4곳(저장 복원 2, 네트워크 mirror, `test_save_v4` fixture)을 index 어댑터로 바꿨다.
- 활성 stage = 아직 충족하지 않은 목표가 있는 가장 낮은 stage. 사건 적용 **전에** 계산하므로 stage 를 끝낸 사건이 다음 stage 로
  넘치지 않는다. 같은 stage 의 같은 type/target 목표는 모두 진행한다(기존 병렬 규칙).
- `apply_event` 는 실제 진행 변화가 있을 때만 true 이며 완료 전이도 그때만 일어난다. 기존의 `return updated or completed`
  (변화 없이 완료로 바뀔 수 있던 경로)를 없앴다.
- objective_id 가 비었거나 중복된 정의로 `initialize()` 하면 `push_error` 한다. 이 때문에 코드로 퀘스트를 만드는 기존 테스트
  fixture 10개 파일에 objective_id 를 채웠다(기대값 변경 없음).

## 4. 회차·이력·전이 (원본 TASK D, E)

| 전이 | 구현 |
|---|---|
| 미수락 → 진행 | `start_quest(quest, actor, context, expected_previous_run)`. 정의·소유·선행·모든 부모 수령·반복·현재 회차·예상 이전 회차(최초 0) 검사. NPC 정책은 승인된 `QuestInteractionContext(npc, actor)` 필수, AUTO 는 명령으로 시작 불가. 실패는 상태를 바꾸지 않는다 |
| 진행 → 목표 완료 | 마지막 변화에서 `completed`, `completion_count += 1`. 보고 불필요 정의는 `reported` 도 함께 충족 |
| 완료 → 보고 | `report_quest(quest, actor, context, expected_run)`: 현재 회차, completed, report_required, 보고 NPC·actor 일치, 중복 거절 |
| 보고 → 수령 | `claim_reward(quest, actor, expected_run)`. extended 는 expected_run 필수. 완료·보고 전, 다른 회차, 같은 회차 재수령 거절. 공간 부족이면 미수령 유지·잠금 해제. 성공 교환만 `claimed_count += 1` |
| 수령 → 다음 회차 | repeatable 재수락: 같은 객체에서 run+1, 누계 유지, 현재 진행·완료·보고·수령 초기화 |

- 이력 질의 `ever_completed()`/`ever_claimed()` 를 extended 선행·후속 부모·시설 조건이 쓴다(D-6). legacy 는 현재 회차를 그대로 읽는다.
- 보상 지급처는 기존 그대로(PERSONAL → 개인 일반 가방, PARTY/WORLD → 공용 창고). 지급은 GameplayEvent 를 만들지 않는다.
- 해금: extended 수령 성공 시 `ProgressionState.grant_unlocks()` 로 region/exit/flag 를 한 번씩 추가하고 `mark_shared_changed()`
  1회. 순서는 기존 시설 업그레이드와 같다(배열 반영 → 게시 시점에 revision → `end_update`). 동기 인벤토리 관찰자는 지급 아이템과
  수령 플래그·누계·후속 상태를 함께 본다(STEP 2.1 계약 유지).
- 후속: 여러 부모는 모두 수령되어야 시작. 공유 부모의 PERSONAL 후속은 수령자에게만. extended 에서 NPC 정책 후속은 자동 시작하지 않고
  NPC 에서 수락 가능한 상태로 둔다(3-1 에서 넘긴 쟁점의 결정).
- AUTO: `evaluate_auto_starts(actor)` 는 그 owner 도메인에 상태가 없는 AUTO 퀘스트만 시작한다(기존 회차를 절대 초기화하지 않으므로
  로드·재접속·재평가·사건 재전달에서 아무 일도 없다). 완료 전이가 있던 사건과 수령 직후에는 QuestSystem 이 스스로 평가한다.
  공유 퀘스트 완료로 열리는 PERSONAL AUTO 퀘스트는 완료시킨 actor 에게만 시작되고, 다른 플레이어는 자신의 평가 시점에 받는다.
- `SharedProgressionSnapshot._known_flags()` 는 아직 퀘스트를 flag 출처로 인정하지 않는다. 이번 단계는 extended 해금이
  복제되지 않으므로 바꾸지 않았다. STEP 5 운영 활성화 전에 `QuestDefinition.unlock_flags` 를 출처에 추가해야 한다(wire 형식 불변).

## 5. 테스트

| 파일 | 범위 |
|---|---|
| `tests/unit/test_quest_objective_stages.gd` | 병렬 stage 0, 3단계 순차, 다른 stage 의 같은 target 소급 금지, 같은 stage 의 같은 target, 포화 no-op, 무관 사건 무신호, index view/어댑터 |
| `tests/unit/test_quest_run_history.gd` | 시나리오 3(반복 2회, 누계 2/2, 이전 회차 수령 거절), 시나리오 4(이력 기반 선행·부모·시설), legacy 재시작, 불변식·v5 표현 조건 |
| `tests/unit/test_quest_report_and_reward.gd` | 시나리오 1(Milo 수락·보고·공용 창고 1회), 보고 규칙, 개인 가방·공간 부족 재시도·동기 관찰, 해금 1회, 다중 부모·수령자 후속, AUTO |
| `tests/unit/test_quest_production_isolation.gd` | GameSession legacy 규칙, legacy 반복의 v5 저장 가능, 표현 불가 상태의 저장·export·snapshot 거절, 개인 owner 표기 |
| `tests/fixtures/quest_domain_harness.gd` | 격리 도메인(자체 progression·창고·가방, overlay registry, 확장 규칙 QuestSystem) — 3-4 에서도 사용 |

기본 `run_all()` 등록, 집중 실행 `--quest-domain-only`. C-4 의 정의 측 항목(빈/중복 objective_id, 음수·누락 stage, 빈 목록,
요구량, 대상)은 3-1 의 `test_quest_definition_extended.gd` 에 있다.

## 6. 검증 결과

로그: `D:/Godot_Project/ReturnToCage/validation/quest-step3-2/summary.txt` (대상 `3d26709`). 공식
`4.7.2.stable.official.ed1daf0bf`, Windows 11, 하네스 순차 실행. 모든 항목 최초 실행에서 exit 0.

| 검증 | 결과 |
|---|---|
| Content validation | PASS, 37 resources |
| 전체 Project Check | PASS, Test Runner **7,608** assertions (3-1 의 7,458 + 신규 150), restart 1/25 |
| `--quest-domain-only` / `--quest-content-only` | 150 / 204 |
| `--quest-events-only` / `--event-transactions-only` / `--quest-journey-only` | 30 / 32 / 68 (이전과 동일) |
| Python `tools/tests` | 62 tests OK |
| ENet local 2·3·4, world_runtime 2·3, forest 2·3, authority 2, worlds 2·3 | PASS |
| ENet restart 2 valid, 2 invalid, 3 valid (v5 저장·v20 snapshot 회귀) | PASS |

개발 중 첫 전체 실행에서 `test_settlement_state_restore.gd` 의 코드 생성 퀘스트가 objective_id 없이 `initialize()` 되어
`push_error` 가 1건 출력됐다(assertion 은 전부 통과했으나 Project Check 기준으로는 실패). fixture 에 ID 를 채운 뒤 전 테스트
파일을 스캔해 같은 누락이 없음을 확인했다.

원격 CI: 사용자 요청으로 push 직후 PC 를 종료했으므로 이 세션에서 결과를 확인하지 못했다. 다음 세션에서
`feature/quest-achievement-step3-domain-models` 브랜치의 최신 Godot validation / Python Monster Editor run 을 확인한다
(`gh run list --repo wolfy03/ReturnToCage --branch feature/quest-achievement-step3-domain-models`). 확인 전까지 원격 게이트는
NOT_RUN 으로 기록한다.

판정(로컬): **PASS**. 원격 게이트 확인 후 3-3 진행.
