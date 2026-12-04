# STEP 3-1 — 콘텐츠 정의 확장, 이벤트 타입 계약, 콘텐츠 그래프 검증

공통 규칙은 [README.md](README.md). 선행 조건: 3-0 통합 기준선이 master 에 병합·원격 검증 완료.
작업 브랜치: `feature/quest-achievement-step3-domain-models` (통합 master 에서 생성).

## 목표

정적 콘텐츠 계약(Resource 필드·enum·검증기)만 확정한다. 런타임 상태 모델과 서비스 동작은 바꾸지 않는다.
이 단계가 끝나도 운영 플레이 동작은 STEP 2.1 과 동일해야 한다.

## 범위

### A. QuestDefinition 확장 (원본 TASK B)

`data/definitions/quest_definition.gd` 에 다음을 추가한다. 기존 필드(id, title, description, scope,
prerequisite_quest_ids, objectives, reward_item_ids, reward_amounts, follow_up_quest_ids, repeatable)와
`Scope` enum 값은 그대로 둔다.

- `category`: `enum Category { MAIN, SIDE }`. 반복은 기존 `repeatable` 로 독립 표현(단일 enum 금지).
- `start_policy`: `enum StartPolicy { EXPLICIT, NPC, AUTO }`. **기본값 EXPLICIT** — 기존 .tres 는 기존 동작.
- `offer_npc_id`, `report_npc_id`: `StringName`. 보고 필요 여부 `report_required: bool = false`.
- 해금 보상: `unlock_region_ids`, `unlock_exit_ids`, `unlock_flags` (`Array[StringName]`).
- 기본값만으로 기존 `sewer_supplies.tres` 의 의미가 변하지 않음을 테스트로 고정한다.

NPC ID 의 출처: 별도 NPC ContentDefinition 은 없다. 안정 ID 는
`GameStartDefinition.residents[*].resident_id`(`StartingResidentDefinition`, 예: `milo`)다.
`QuestObjectiveDefinition.valid_target(TALK_TO_NPC, ...)` 가 이미 이 목록을 조회하므로 같은 조회를
helper 로 추출해 offer/report NPC 검증에도 쓴다. NodePath·표시명 비교 금지.

### B. QuestObjectiveDefinition 안정 ID·stage (원본 TASK C 의 정의·검증 부분)

- `objective_id: StringName`, `stage: int = 0` 추가.
- 기존 배포 .tres 의 목표에 objective_id 를 채운다: `sewer_supplies` index 0 → `collect_rusty_scrap`,
  index 1 → `upgrade_workbench`. (값을 채우는 것은 콘텐츠 수정이며 진행 의미는 바뀌지 않는다.)
- 검증: 빈 objective_id, 퀘스트 내 중복, stage 음수, stage 가 0부터 연속이 아님, 빈 목표 목록,
  요구량 범위(1~9999 기존 export_range 유지), 대상 Resource 종류.
- 진행 로직(stage 적용)은 3-2 에서 구현한다.

### C. 이벤트 타입 계약 (원본 TASK G)

`QuestObjectiveDefinition.ObjectiveType` 뒤에 추가한다. 기존 0~4 값과 .tres 정수 의미 유지.

| 값 | 이름 | target | amount |
|---|---|---|---|
| 5 | CRAFT_ITEM | ItemDefinition(실제 출력) | 1..2^31-1 |
| 6 | COMPLETE_ADVENTURE | RegionDefinition | 1 |
| 7 | COMPLETE_QUEST | QuestDefinition | 1 |
| 8 | DEFEAT_BOSS | 보스 분류 EnemyDefinition | 1 |
| 9 | PLAYER_DEATH | 고정 키 `&"player_death"` | 1 |
| 10 | SURVIVE_DURATION | 고정 키 `&"survive_seconds"` | 초 단위 1..2^31-1 |
| 11 | USE_ITEM | 사용 가능 ItemDefinition | 1..2^31-1 |

- 기존 코드에 5 이상 예약값이 있는지 먼저 grep 으로 확인하고 결과를 보고한다.
- `valid_target()` 을 확장한다. 고정 키는 콘텐츠 ID 조회와 구별된 상수 집합으로 검사한다.
- 타입별 amount 범위를 한 곳(정적 함수)에 정의하고 `GameplayEvent.is_valid()` 가 사용한다.
  KILL_ENEMY/COLLECT_ITEM 의 owner 필수 규칙은 유지한다. 신규 타입의 owner 필수 여부도 표에 명시한다
  (PLAYER_DEATH/SURVIVE_DURATION/USE_ITEM/CRAFT_ITEM 은 owner 필수 권장).
- **퀘스트 목표 허용 타입 allowlist**: 초기값은 기존 0~4. QuestDefinition 검증이 allowlist 밖 타입을 거절한다.
  COMPLETE_QUEST 를 퀘스트 목표로 허용하지 않아 연쇄 완료를 원천 차단한다(허용은 후속 제품 결정).
- 신규 운영 생산자 연결 금지(STEP 5). `GameplayEvent` 의 type 필드 타입과 생성자 시그니처는 유지한다.

### D. 보스 분류 (원본 TASK K-6 의 정의 부분)

`EnemyDefinition` 에 명시적 정적 속성(예: `is_boss: bool = false`)을 추가한다. 기존 몬스터 .tres 는
기본값으로 일반 적이며 동작 변화 없음. Monster Editor 가 이 Resource 를 직렬화하므로
`tools/python_monster_editor`·`tools/monster_bridge` 쪽 스키마·호환 테스트 영향 여부를 확인하고, 영향이 있으면 같은 커밋에서
호환(필드 무시 또는 기본값 보존)을 보장한다. DEFEAT_BOSS 의 target 검증은 이 필드를 본다.

### E. AchievementDefinition / AchievementConditionDefinition (원본 TASK F)

- `data/definitions/achievement_definition.gd` (`extends ContentDefinition`): title, description,
  `category`(EXPLORATION, COMBAT, COLLECTION, SURVIVAL, SETTLEMENT, QUEST, SPECIAL — 뒤에만 추가),
  hidden, `conditions: Array[AchievementConditionDefinition]`, reward_item_ids, reward_amounts.
- `data/definitions/achievement_condition_definition.gd` (`extends Resource`): condition_id,
  `kind`(STAT_THRESHOLD, EVENT_OCCURRED), event_type(ObjectiveType), target_id, `all_targets: bool`, threshold.
- 규칙: 빈 target_id 는 전체 대상이 아니다(`all_targets=true` 일 때만 target_id 가 비어야 하고, 그 외엔
  비어 있으면 오류). EVENT_OCCURRED 의 threshold 는 1 고정. condition_id 정의 내 유일. 빈 조건 목록 거절.
- 보상: 빈 배열 = 보상 없음. 길이 불일치·비아이템·음수 거절. 기존 QuestDefinition 의 0 보상량 허용 규칙은
  배포 데이터 호환을 먼저 확인하고 신규 정의에는 1 이상을 요구할지 결정해 기록한다.
- production `data/content` 에 업적을 추가하지 않는다(37 resources 유지).

### F. 콘텐츠 그래프·배치 검증 (원본 TASK L)

- `core/validation/` 아래 정적 클래스(예: `QuestAchievementGraphValidator`)가 **정의 집합 전체**를 받아
  검사한다. `ContentRegistry.validate_all()` 에서 호출하고, 테스트는 overlay 집합으로 호출한다.
- 간선 정규화: prerequisite → quest, parent → follow_up(양쪽 선언 중복은 한 간선), COMPLETE_QUEST 조건
  (업적에서만 허용되므로 업적→퀘스트 의존), AUTO 시작 후보, flag 출처(GameStart.unlocked_flags,
  Region/Recipe unlock_flags, Exit required_flags, Facility level unlock_flags, Quest unlock_flags).
- 검출: 자기 참조, 중복 관계, 선행 순환, 후속 순환, 혼합 순환, AUTO+repeatable 동일 사건 재시작 조합,
  충족 불가능한 scope 관계, PERSONAL 퀘스트가 공유 region/exit/flag 를 해금하는 정의,
  `FacilityDefinition.prerequisite_quest_ids` 에 PERSONAL 퀘스트(현재 `facility_check` 가 공유 사전만
  보므로 영원히 열리지 않음). 오류 메시지에 콘텐츠 ID 와 순환 경로를 포함한다.
- 실제 완료 불가능/무한 재진입 순환과 단순 표시용 관계를 구분한다.
- 배치: `validate_batch()` 는 정의를 하나씩만 검사한다. 기존+후보를 합친 임시 조회 문맥에서 검증하는
  경로를 추가하고, 실패해도 실제 Registry 를 변경하지 않음을 테스트한다.

### G. 테스트용 overlay registry

`tests/fixtures/overlay_content_registry.gd`(Node): `get_definition`, `get_item`, `has_id`,
`all_definitions` 를 제공하고 실제 ContentRegistry 위에 fixture 정의를 겹친다. 이후 단계의 QuestSystem/
AchievementSystem 테스트가 주입해서 쓴다. fixture 의 목표 대상은 실제 ID(`rusty_scrap`, `workbench`,
실제 적·탈출 지점 ID 를 ContentRegistry 에서 조회)를 쓴다 — `GameplayEvent.is_valid()` 는 전역
ContentRegistry 를 보기 때문이다. 테스트 종료 시 overlay 노드를 free 한다.

## 비범위

QuestState/QuestSystem/ProgressionService 동작 변경, AchievementState/System, dispatch 변경,
Save/Protocol 변경, 운영 생산자 연결, GUI.

## 테스트

`tests/unit/test_quest_definition_extended.gd`, `tests/unit/test_achievement_definition.gd`,
`tests/unit/test_quest_achievement_graph.gd` (이름은 조정 가능):
기본값 호환, enum 0~4 정수 고정과 5~11 신규 값, valid_target 전 타입, amount 범위, allowlist,
NPC 존재 검증, 해금 참조, scope 모순, objective_id/stage 검증 전 항목, 조건 정의 규칙,
순환 6종과 경로 메시지, 배치 검증의 비변경, 기존 37 resources 통과.

## 검증 게이트

- `godot --headless --path . res://core/validation/validate_content.tscn` → `CONTENT VALIDATION PASS (37 resources)`
- 전체 Project Check PASS, `--quest-events-only` PASS
- Monster Editor Python 테스트(EnemyDefinition 변경 영향)

## 커밋 (권장)

1. 이벤트 타입·target·amount 계약  2. QuestDefinition/Objective 필드·검증·sewer_supplies objective_id
3. EnemyDefinition 보스 분류  4. Achievement 정의  5. 그래프·배치 검증 + overlay fixture  6. 단계 보고서

## 산출물

`docs/quest_achievement_step3/step3-1_report.md`: 확정한 필드·enum·allowlist·고정 키 표, 검증 규칙 목록,
기존 콘텐츠 호환 결과, 미결정 사항. `docs/content_authoring_guide.md` 에 신규 필드 작성 규칙 추가.

## 종료

보고 후 멈춘다. 3-2 로 자동 진행하지 않는다.
