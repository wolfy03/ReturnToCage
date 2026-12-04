# STEP 3-2 — 퀘스트 도메인 모델: 운영 격리, 단계 진행, 회차·보고·수령 이력

공통 규칙은 [README.md](README.md). 선행 조건: 3-1 완료(정의 필드·enum·overlay registry 존재).

## 목표

기존 `QuestState` / `QuestSystem` / `ProgressionService` 를 **복제하지 않고 확장**해 stage 진행, 회차,
보고, expected_run, 이력 기반 선행, 해금 보상을 구현한다. 신규 동작은 격리된 fixture 에서만 켜지고
운영 플레이는 STEP 2.1 과 동일하게 유지된다.

## 1. 운영 격리 (원본 TASK A) — 먼저 구현

### 1-1. 확장 규칙 스위치

- `QuestSystem` 생성자에 확장 규칙 옵션(예: `QuestRules` 값 객체 또는 `extended_rules: bool`)을 추가한다.
  `GameSession._create_quest_system()` 은 **legacy(false)** 로 만들고, 테스트 fixture 는 extended(true)로 만든다.
- legacy 에서 유지할 기존 동작:
  - 선행은 현재 `completed`, 후속 부모는 현재 `reward_claimed` 로 판정
    (`tests/stability_tests.gd` 의 "재수락 후 시설 선행 차단" assert 유지 — 이 assert 를 바꾸지 않는다).
  - 보고 단계 없음, start_policy 무시(명시 호출만), expected_run 미요구.
- extended 에서만: stage 진행 규칙(정의에 stage>0 가 있을 때), 보고, start_policy, expected_run,
  이력 기반 선행·시설 선행, 해금 보상.
- 이유: D-6(이력 기반 선행)을 운영에 켜면 v5 에 완료 누계가 없어 save/load 후 자격이 사라진다.

### 1-2. v5 표현 가능성 (fail-closed)

- `QuestState.is_v5_representable(definition) -> bool`: v5→v6 이관 규칙의 역으로 정의한다.
  `run_id == 1`, `completion_count == (1 if completed else 0)`, `claimed_count == (1 if reward_claimed else 0)`,
  `reported` 가 정의에서 유도 가능(report_required == false 이면 completed 와 같음), stage>0 진행 없음.
- `ProgressionState.to_save_dict()` / `personal_to_save_dict()` 와 `QuestStateSnapshot` 생성 경로는
  표현 불가 레코드를 만나면 조용히 축약하지 않고 실패를 반환한다. `GameSession.export_persistent_state()`
  는 빈 dictionary(기존 차단 계약과 동일)를 돌려주고 `SaveManager.can_save()` 는 사유와 함께 거절한다.
- legacy 운영 경로에서는 이 상태가 만들어지지 않음을 테스트로 고정한다(반복 퀘스트 재수락을 legacy 에서
  수행해도 v5 저장 가능 — 기존과 동일하게 이력은 보존되지 않음을 문서화).
- fixture(extended)에서 run 2 상태를 만든 뒤 export 가 거절됨을 테스트한다.

## 2. 진행 표현과 stage (원본 TASK C 의 진행 부분)

- canonical: `progress_by_objective_id: Dictionary[StringName, int]`.
- `progress: PackedInt32Array` 는 정의 순서로 만든 **읽기 전용 뷰**. v5 save, v20 `QuestStateSnapshot`,
  HUD 는 이 뷰를 읽는다. 복원·mirror 적용은 index 배열을 정의 순서로 ID 맵에 쓰는 어댑터 하나로만 한다.
  두 표현을 독립 수정하는 코드를 남기지 않는다(기존 `state.progress[index] = ...` 쓰기 경로를 전부 전환).
- 활성 stage = 모든 목표를 충족하지 않은 가장 낮은 stage. 사건 적용 **전에** 계산하고 그 stage 목표에만
  적용한다 → 전환 사건이 다음 stage 를 소급 진행하지 않는다.
- `apply_event` 는 실제 진행 변화가 있을 때만 true. 현재의 `return updated or completed` 처럼 무관한 사건이
  완료 전이를 만드는 경로를 없앤다(완료 판정은 진행 변화가 있을 때만).
- 모든 목표가 stage 0 인 기존 콘텐츠는 기존 병렬 동작과 동일해야 한다.

## 3. 회차·이력 (원본 TASK D)

- 신규 필드: `run_id`, `completion_count`, `claimed_count`, `reported`. 기존 `completed`, `reward_claimed`,
  `_reward_claiming` 의미 유지.
- 불변식 검사 함수: `run_id >= 1`, `0 <= claimed_count <= completion_count <= run_id`,
  `reward_claimed ⇒ completed ∧ 보고 충족`, 한 회차씩 진행 시 현재 플래그와 누계 관계.
- 전이: NOT_ACCEPTED → ACTIVE → OBJECTIVES_COMPLETED → REPORTED → REWARD_CLAIMED → NEXT_RUN(repeatable).
  보고 불필요 정의는 완료와 동시에 보고 충족. "수락 가능" 은 계산값이며 저장하지 않는다.
- 재수락은 **같은 QuestState 객체를 in-place 초기화**한다(현재 `_start_quest` 는 새 객체로 교체 —
  CLAUDE.md 7절 "State 객체를 교체하지 말고" 와 mirror 참조 보존을 위해 바꾼다. legacy 에서도 교체 대신
  in-place 로 바꾸되 legacy 의미(이력 비보존)는 유지할 수 있다).
- 이력 질의: `completed_this_run`, `ever_completed`(completion_count>0), `claimed_this_run`, `ever_claimed`.
  extended 의 선행·후속 부모·시설 선행이 ever_* 를 쓴다.

## 4. QuestSystem 계약 (원본 TASK E)

- 수락: 정의, owner, start_policy, 승인된 NPC 문맥(제공 NPC 일치), 선행, 모든 후속 부모 수령, 반복 여부,
  현재 회차 상태, `expected_previous_run`(최초 0)을 검사. 실패 시 상태 무변경.
  NPC 문맥은 도메인 값 객체(예: `QuestInteractionContext{npc_id, actor_player_id}`)로 받는다 — 거리·life·
  ready·sender 검증은 STEP 5 어댑터 책임.
- 진행: 대상 상태 집합은 사건 처리 시작 시 확정(기존 동작). 실제 변화만 revision 예약. 완료 전이는 회차당 1회.
- 보고: `report_quest(quest_id, actor, context, expected_run)` — 현재 회차, completed, report_required,
  보고 NPC 일치, owner/scope, 중복 보고 거절.
- 보상: `claim_reward(quest_id, actor, expected_run)` 확장. 기존 InventoryModel `begin_update` →
  `exchange` → (상태 확정·해금·후속) → `end_update` 순서와 STEP 2.1 의 동기 저장 일관성을 유지한다.
  PERSONAL=개인 일반 가방, PARTY/WORLD=공용 창고. owner-domain+quest+run 당 최대 1회, expected_run 불일치·
  완료 전·보고 전 거절, 공간 부족 시 미수령 유지, 성공 교환만 claimed_count 증가, 보상으로 COLLECT_ITEM 없음.
- 해금: 수령 성공 시 unlock_region/exit/flag 를 `ProgressionState` 의 기존 API 로 한 번 반영하고
  `mark_shared_changed` 1회. PERSONAL 의 공유 해금은 3-1 검증기가 이미 거절한다.
  **기록만 할 것**: `SharedProgressionSnapshot._known_flags()` 가 퀘스트를 flag 출처로 인정하지 않는다.
  운영 활성화(STEP 5) 전에 출처 목록에 QuestDefinition.unlock_flags 를 추가해야 한다(이번 단계에서는
  fixture 로 공유 snapshot 을 만들지 않거나, 추가하더라도 wire 형식은 바꾸지 않는다 — 결정과 근거를 보고).
- 후속·AUTO: 평가 시점은 새 게임 초기 구성, 신규 개인 상태 구성, 선행 완료 변화, 부모 수령 변화, 해금 변화.
  로드·재접속·snapshot 재적용·사건 재전달에서는 기존 회차를 재시작하지 않는다. 여러 부모 전부 충족.
  공유 부모의 개인 후속은 수령자에게만(전원 복사 금지). AUTO 는 폴링 없이 위 계기에서만 평가.

## 비범위

AchievementState/System, COMPLETE_QUEST 파생(3-4), dispatch 변경, Save writer·마이그레이션, RPC, GUI.

## 테스트

`test_quest_objective_stages.gd`, `test_quest_run_history.gd`, `test_quest_report_and_reward.gd`,
`test_quest_production_isolation.gd`(이름 조정 가능). 원본 TASK C-4 의 15개 케이스, 원본 시나리오 1~4
(병렬+보고+공용 창고 1회, 단계형, 반복 누계 2/2와 이전 회차 거절, 이력 기반 선행 유지), 불변식 위반 검출,
legacy 경로 회귀(기존 stability/quest/HUD 테스트 그대로 통과), v5 fail-closed, PERSONAL/PARTY/WORLD 지급처,
가방 부족 후 재시도, 동기 저장 관찰자에서 지급·수령 플래그·후속이 함께 보이는지.

## 검증 게이트

전체 Project Check, `--quest-events-only`, `--event-transactions-only`, `--quest-journey-only`(headless),
`test_multiplayer_local.py --players 2` 와 `test_multiplayer_restart.py --players 2 --scenario valid`
(QuestState/ProgressionState 를 바꿨으므로 v20 snapshot·v5 save 회귀).

## 산출물

`docs/quest_achievement_step3/step3-2_report.md`: 운영 모델과 신규 모델의 관계, 확장 규칙이 켜지는 조건,
v5 유실 방지 방식, STEP 4 저장 연결 지점(to_save_dict/restore, SessionSnapshot), STEP 5 활성화 지점
(`_create_quest_system`, Milo 어댑터, QuestReplicationService). `docs/session_architecture.md` 갱신.

## 종료

보고 후 멈춘다.
