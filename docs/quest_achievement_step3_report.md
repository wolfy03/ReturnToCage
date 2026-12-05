# Quest & Achievement STEP 3 통합 보고서 — 콘텐츠 정의와 도메인 상태 모델

작성 2026-12-05 KST. 원본 지시문은 6개 하위 단계로 나눠 수행했다([분할 계획](quest_achievement_step3/README.md)).
이 문서는 원본 24절의 24개 항목과 23절 완료 매트릭스를 한곳에 모은다. 세부 근거는 각 하위 단계 보고서에 있다.

| 단계 | 지시문 | 결과 보고서 | 판정 |
|---|---|---|---|
| 3-0 통합 기준선 | [step3-0_integration_baseline.md](quest_achievement_step3/step3-0_integration_baseline.md) | [step3-0_report.md](quest_achievement_step3/step3-0_report.md) | PASS_WITH_KNOWN_ENGINE_ISSUES |
| 3-1 정의·이벤트 계약·그래프 | [step3-1_content_and_event_contracts.md](quest_achievement_step3/step3-1_content_and_event_contracts.md) | [step3-1_report.md](quest_achievement_step3/step3-1_report.md) | PASS |
| 3-2 퀘스트 도메인 | [step3-2_quest_domain_model.md](quest_achievement_step3/step3-2_quest_domain_model.md) | [step3-2_report.md](quest_achievement_step3/step3-2_report.md) | PASS |
| 3-3 도전과제 도메인 | [step3-3_achievement_domain_model.md](quest_achievement_step3/step3-3_achievement_domain_model.md) | [step3-3_report.md](quest_achievement_step3/step3-3_report.md) | PASS_WITH_KNOWN_ENGINE_ISSUES |
| 3-4 파생 사건·dispatch·성능 | [step3-4_derived_events_and_dispatch.md](quest_achievement_step3/step3-4_derived_events_and_dispatch.md) | [step3-4_report.md](quest_achievement_step3/step3-4_report.md) | PASS |
| 3-5 이관 준비·최종 검증 | [step3-5_migration_prep_and_final_validation.md](quest_achievement_step3/step3-5_migration_prep_and_final_validation.md) | 이 문서 3·16·20절 | 이 문서의 최종 판정 |

## 1. STEP 2.1 병합 및 통합 기준선

- origin/master `3599938` 과 STEP 2.1(`2d82aa3`)을 `integration/quest-step3-baseline` 에서 `--no-ff` 병합(`6ec047b`). 양쪽이 함께 바꾼
  파일 0개, 충돌 0개. 기본 Test Runner 는 공통 조상 7,055 → master +63, STEP 2.1 +136 → 통합 **7,254** 로 정확히 합산됐다.
- 통합으로 드러난 Monster Editor provenance 해시 불일치(STEP 2 의 `enemy_agent.gd` 변경)를 값 비교 통과 후 해시만 갱신(`27f0fde`).
- 사용자 승인 후 origin/master 를 `3599938..3f97971` fast-forward, 이어서 3-0 보고서 `5a200d7` 를 master 에 push. force 없음.
- master `3f97971` 의 원격 Godot validation 은 `windows-build` 의 `--editor --quit` UNKNOWN_NATIVE_CRASH 로 두 attempt 모두 실패해
  **원격 게이트 PASS 로 기록하지 않았다**. 기준선 판정은 통합 브랜치 CI 와 로컬 검증에 근거한다([3-0 §5](quest_achievement_step3/step3-0_report.md)).
- 사용자 master 작업 폴더(`D:/Godot_Project/ReturnToCage/return-to-cage`, 로컬 master `6a4979d`)의 `export_presets.cfg`, 테스트 지역,
  미추적 파일은 읽기만 했고 모든 단계에서 건드리지 않았다.

## 2. 시작 SHA 와 최종 코드 SHA

| 항목 | SHA |
|---|---|
| STEP 3 기준 master (3-1 시작) | `5a200d7` (통합 기준선 `3f97971` + 3-0 보고서) |
| 작업 브랜치 | `feature/quest-achievement-step3-domain-models` |
| 최종 코드 SHA | `ae07b72` — 테스트 probe 수정(21.1). 운영 코드의 마지막 변경은 `204a81b`, 이후 커밋은 문서 전용 |
| 저장 / 통신 버전 | `SaveManager.CURRENT_VERSION = 5`, `NetworkProtocol.VERSION = 20` — 전 단계 변경 없음 |

커밋은 원본 25절 권장 순서를 따랐다: 3-1 `a92a450`…`5b6941c`(+probe `30dbde6`), 3-2 `1a2cfa8`·`d18ca5e`·`3d26709`,
3-3 `40a299e`·`c8f6e7b`·`b6c546e`, 3-4 `07c1587`·`a563d11`·`a07a039`, 3-5 `2e9cac8`·`204a81b`, 원인 규명 `ae07b72`. 각 코드 커밋은 단독으로 컴파일된다
(3-4 에서 한 번 어긋난 묶음을 push 전에 다시 나눔).

## 3. 신규 클래스와 실제 경로

| 경로 | 역할 |
|---|---|
| `data/definitions/achievement_definition.gd` | `AchievementDefinition`(ContentDefinition): 제목·카테고리 7종·숨김·AND 조건·선택 보상 |
| `data/definitions/achievement_condition_definition.gd` | `AchievementConditionDefinition`: STAT_THRESHOLD / EVENT_OCCURRED, 통계 키 `"<type>:<target>"`·`"<type>:*"` |
| `core/models/session/achievement_state.gd` | `AchievementState`: player_id 소유 통계·사실·달성 기록·보상 상태·revision |
| `core/services/achievement_system.gd` | `AchievementSystem`: 키 인덱스 집계, AND 평가, 재평가, 보상 거래, 숨김 표시 계약 |
| `core/models/quest_interaction_context.gd` | `QuestInteractionContext`: 승인된 NPC 문맥(npc_id, actor) |
| `core/validation/content_overlay_registry.gd` | `ContentOverlayRegistry`: 기존 Registry 위 읽기 전용 후보 겹침(배치 검증·테스트 fixture) |
| `core/validation/quest_achievement_graph_validator.gd` | `QuestAchievementGraphValidator`: 선행·후속·완료 목표 순환과 관계 오류 |

확장한 기존 클래스: `QuestDefinition`, `QuestObjectiveDefinition`, `EnemyDefinition`(`is_boss`), `QuestState`, `QuestSystem`,
`ProgressionState`, `PersonalProgressionState`, `ProgressionService`, `GameplayEvent`, `GameplayEventDispatch`, `QuestStateSnapshot`,
`GameSession`, `SaveManager`, `ContentRegistry`. 새 autoload 없음.

테스트·fixture: `tests/fixtures/quest_achievement_fixtures.gd`, `quest_domain_harness.gd`, `save_v6_quest_migration.gd`,
`save_v5_objective_map.json`, `save_v6_migration_cases.json`; unit 11개, integration 2개(19절 표).

## 4. 확정된 QuestDefinition 계약

- 신규 필드와 기본값: `category` MAIN/SIDE(SIDE), `start_policy` EXPLICIT/NPC/AUTO(EXPLICIT), `offer_npc_id`, `report_required`(false),
  `report_npc_id`, `unlock_region_ids`/`unlock_exit_ids`/`unlock_flags`(빈 배열). 기본값만으로 기존 동작과 같다.
- 검증: NPC 정책은 제공 NPC 필수, AUTO 는 반복 불가, `report_required ⇔ report_npc_id`, NPC 는 `GameStartDefinition.residents` 의
  `resident_id`, PERSONAL 퀘스트는 공유 해금 불가, 보상 수량 0..9999(0 은 기존 허용 유지), ID 형식 `[a-z_][a-z0-9_]*`.
- 배포 `sewer_supplies.tres` 는 objective_id 2개만 추가. Milo 제공·보고 변형은 fixture(`sewer_supplies_extended()`)에만 있다.
- 세부: [3-1 §2.2](quest_achievement_step3/step3-1_report.md).

## 5. 안정 목표 ID 와 단계 모델

- 목표마다 퀘스트 안에서 유일한 `objective_id`(필수)와 `stage`(0..99, 0부터 연속). 같은 stage 는 AND 묶음.
- 진행의 canonical 은 `QuestState.progress_by_objective_id`. `progress` 는 정의 순서의 읽기 전용 view 이고 쓰기는 index 어댑터
  (`set_index_progress`/`load_index_progress`)를 거친다 — Save v5·v20 snapshot·HUD 는 그대로 index 배열을 쓴다.
- 활성 stage 는 사건 적용 **전에** 계산한다. stage n 을 끝낸 사건은 stage n+1 에 넘치지 않고, 다른 stage 의 같은 대상 사건도 소급되지
  않는다. `apply_event` 는 실제 진행 변화가 있을 때만 true.

## 6. 퀘스트 회차와 누계

- 소유 도메인(PERSONAL 은 player, PARTY/WORLD 는 공유)마다 퀘스트 상태 객체 하나가 전 이력을 가진다: `run_id`(1부터),
  `completion_count`, `claimed_count`. 반복 재수락은 같은 객체에서 run+1, 누계 유지, 현재 회차만 초기화(`begin_next_run`).
- 불변식(`invariant_errors`): `claimed ≤ completed ≤ run`, 이전 회차는 모두 완료·수령, 수령은 완료·보고 후, completed 는 진행과 일치.
- legacy 규칙은 재수락 시 run 1 로 다시 시작해 v5 로 표현 가능한 상태만 만든다(기존 동작 그대로).

## 7. 수락·보고·수령 상태 전이

| 전이 | 확장 규칙 |
|---|---|
| 미수락 → 진행 | `start_quest(quest, actor, context, expected_previous_run)`: 선행(이력)·모든 부모 수령(이력)·반복·현재 회차·예상 이전 회차. NPC 정책은 승인된 문맥 필수, AUTO 는 명령으로 시작 불가 |
| 진행 → 완료 | 마지막 진행 변화에서 `completed`, `completion_count+1`. 보고 불필요면 `reported` 도 충족 |
| 완료 → 보고 | `report_quest(quest, actor, context, expected_run)`: 보고 NPC·actor 일치, 중복 거절 |
| 보고 → 수령 | `claim_reward(quest, actor, expected_run)`(확장은 run 필수): 다른 회차·재수령 거절, 공간 부족이면 미수령 유지, 성공 교환만 누계+1, 해금 1회 |
| 수령 → 다음 회차 | 반복 퀘스트만, 같은 객체 run+1 |

NPC 정책 후속 퀘스트는 확장 규칙에서 자동 시작하지 않고 NPC 에서 수락 가능 상태가 된다. AUTO 는 상태가 없는 owner 도메인에만 시작한다.
세부: [3-2 §4](quest_achievement_step3/step3-2_report.md).

## 8. 도전과제 정의와 조건

- `AchievementDefinition`: title 필수, category 0~6 고정, hidden, conditions 1개 이상(AND), 보상 수량 1..9999(선택).
- `AchievementConditionDefinition`: STAT_THRESHOLD(통계 ≥ threshold) / EVENT_OCCURRED(사실 존재, threshold 1). 빈 target 은
  `all_targets` 일 때만, 고정 키 타입(PLAYER_DEATH=`player_death`, SURVIVE_DURATION=`survive_seconds`)은 all_targets 금지.
- production `data/content` 에 도전과제는 없다. 검증용 10종은 fixture.

## 9. 개인 통계와 달성 기록

- 소유: `PersonalProgressionState.achievements`(영속 player_id). peer_id 등 런타임 값을 키로 쓰지 않는다. 운영 경로에서는 null.
- 승인된 사건은 퀘스트 유무·완료·포화와 무관하게 기여자의 통계로 집계된다. 기여자 없는 사건은 개인 기록을 만들지 않는다.
- 통계는 대상 키와 전체 버킷을 같은 호출에서 함께 올리고 2,147,483,647 에서 포화한다. 변화 없으면 revision 을 올리지 않는다.
- 달성 기록은 최초 1회(`unlocked_at_utc`, `reward_status`, `cause` LIVE_EVENT/REEVALUATION), 취소되지 않는다. 재평가는 기존 달성을 반복하지
  않고 아무것도 지급하지 않는다.

## 10. 보상 거래와 중복 방지

- 퀘스트: `begin_reward_claim` 잠금 → 교환 → 성공 시 `end_update` 전에 수령·누계·해금 확정. 가방 관찰자는 지급과 상태를 함께 보고,
  관찰자 안의 재요청은 거절된다. 이전 회차 요청은 run 불일치로 거절.
- 도전과제: owner 만, 지급처는 owner 의 일반 가방뿐. NONE / PENDING / CLAIMED. 공간 부족이면 PENDING 유지 후 재수령 가능, CLAIMED 후 거절.
- 어떤 보상 지급도 GameplayEvent(COLLECT_ITEM 포함)를 만들지 않는다(테스트로 구독자 0건 확인).

## 11. 파생 이벤트 범위

| 사실 | 생성 | 범위 |
|---|---|---|
| COMPLETE_QUEST | 완료 전이마다 owner 도메인·퀘스트·회차당 1건(수령과 분리) | PERSONAL: 그 owner. 공유: 공유 사실 1건, 개인 통계는 마지막 목표를 채운 기여자만, ownerless 면 개인 통계 없음 |
| DEFEAT_BOSS | 기여자 있는 KILL_ENEMY 이고 `is_boss` | 처치 사실 + 보스 사실. 일반 적·환경 사망은 0건 |

파생은 확장 규칙에서만 만든다. COMPLETE_QUEST 는 퀘스트 목표 allowlist 밖이라 연쇄 완료를 만들 수 없다. 원본·파생의 재제출은 거절된다.

## 12. 콘텐츠 그래프 검증

`QuestAchievementGraphValidator` 가 선행(완료)·후속(수령)·완료 목표를 "A 다음 B" 간선으로 정규화해 자기 참조, 목록 내 중복, 모든 순환
(경로·간선 종류 포함, 텍스트 정렬로 결정적 출력), 시설의 PERSONAL 퀘스트 선행, 아무것도 요구하지 않는 퀘스트 flag 를 오류로 보고한다.
`validate_all()` 과 `validate_batch()`(overlay 위에서 후보끼리 참조 허용, 실패해도 Registry 불변)가 함께 실행한다. 배포 37개 무오류.

## 13. STEP 2.1 dispatch 연결

`register_state_consumer(apply, publish)` 로 소비자별 게시 단계를 더했다. 사건마다 APPLYING(퀘스트 → 소비자 apply) → 파생 사실을 같은 FIFO 뒤에
enqueue → PUBLISHING(퀘스트 게시 → 소비자 publish) → OBSERVING. 처리 중·대기 중 저장·export·세션 교체 차단, 원본·사본 재제출 차단, 무변경
revision 금지, 세대 정리는 그대로다. 실제 GameSession dispatcher 위 51개 assertion([3-4 §4](quest_achievement_step3/step3-4_report.md))과
3-5 통합 여정 48개 assertion 으로 검증.

## 14. 신규 모델의 운영 격리 방식

- `GameSession._create_quest_system()` 은 `extended_rules = false` 를 명시한다. 시작 정책·NPC 문맥·보고·expected run·해금 보상·이력 기반
  선행·파생 사실은 운영에서 동작하지 않는다.
- 운영 세션은 AchievementSystem 을 만들지 않고 상태 소비자를 등록하지 않는다. `PersonalProgressionState.achievements` 는 null.
- 안전망(fail-closed): v5 로 표현할 수 없는 퀘스트 상태나 비어 있지 않은 도전과제 기록이 생기면 `can_save()` 거절, 두 export 빈 값,
  `to_save_dict` `push_error`, v20 snapshot 거절. 신규 상태가 v5 저장 과정에서 조용히 사라지는 경로가 없다.
- 테스트: `test_quest_production_isolation.gd`, `test_achievement_system.gd`(운영 세션 기록 부재), `test_quest_achievement_dispatch.gd`
  (`shipped path derives nothing`), 각 테스트는 끝에서 legacy·소비자 0 상태로 복귀.

## 15. 기존 저장 및 네트워크 유지 결과

- Save v5 형식·마이그레이션(v1→v5)·SaveManager 경로 무변경. 읽기는 index 어댑터 + `adopt_v5_flags` 로 같은 결과를 만든다.
  v1/v2 fixture, PERSONAL/PARTY/WORLD, ItemInstance ID, backup/identity 복구, detached, Host Saved Game, 실패 Load 시 live 유지 테스트는
  기본 Test Runner 와 restart write/read 에 포함되어 매 단계 통과(`test_save_migration`, `test_save_v4`, `test_save_identity_recovery`, `test_save_backup_recovery`, `test_host_saved_game`, `test_reward_save_boundary`, `test_inventory_persistence`).
- Protocol v20 payload·validator 무변경. 클라이언트 mirror 는 `load_index_progress` + `adopt_v5_flags` 로 객체 교체 없이 값만 갱신.
  ENet restart(v5 저장·v20 snapshot)와 protocol mismatch 하네스 통과.
- 신규 상태가 v5 세이브에 섞이지 않음: 운영 경로에서 생성되지 않고(14절), 생성되면 저장이 거절된다. 이관 fixture 테스트는 v5 로드가
  도전과제 기록을 만들지 않음을 사례마다 확인한다.

## 16. v5 목표 순서 이관표

조사: `git log -p -- data/content/quests/`, 각 시점의 `SaveManager.CURRENT_VERSION`. 저장소에 존재한 퀘스트 정의는 `sewer_supplies` 하나뿐이고
최초 커밋 이후 목표 순서가 바뀐 적이 없다. 따라서 v2~v5 의 어떤 저장에도 아래 순서가 적용된다.

| quest_id | v5 index | 이벤트 | target_id | 요구량 | 신규 objective_id |
|---|---:|---|---|---:|---|
| sewer_supplies | 0 | COLLECT_ITEM (0) | rusty_scrap | 3 | `collect_rusty_scrap` |
| sewer_supplies | 1 | UPGRADE_FACILITY (3) | workbench | 1 | `upgrade_workbench` |

| 커밋 | 날짜 | 저장 버전 | 변경 |
|---|---|---|---|
| `e3c9b00` | 2026-09-04 | v2 | 퀘스트 추가 [Collect, Upgrade], scope 필드 없음 |
| `f94eafb` | 2026-09-09 | v3 | scope = PARTY, 순서 불변 |
| `23a3eb7` | 2026-09-10 | v4 | 퀘스트 정의 불변 |
| `6b4c85d` | 2026-11-07 | v5 | 퀘스트 정의 불변 |
| `6ef4113` | 2026-12-04 | v5 | objective_id 추가(STEP 3-1), 순서 불변 |

- 데이터: `tests/fixtures/save_v5_objective_map.json`. 테스트(`test_save_v6_migration_fixtures.gd`)가 배포 정의와 index·타입·대상·요구량·ID 를
  대조하고, Save 가 v5 인 동안 배포 퀘스트가 모두 표에 있는지 확인한다(새 퀘스트를 추가하면 표에도 넣어야 실패하지 않는다).
- **이관 fixture**(원본 N-2, N-3): `tests/fixtures/save_v6_migration_cases.json` 16사례 — 미완료 공유, 완료·미수령, 완료·수령, 개인, 서로 다른
  owner, 목표 재정렬·제거·추가(미수령/수령), 삭제된 정의·잘못된 레코드, 길이가 다른 진행 배열, `claimed ∧ ¬completed`, 완료 플래그 불일치,
  비정수·범위 밖 진행, scope 불일치, 중복 레코드. 순수 계산 `save_v6_quest_migration.gd`(운영 미연결)가 기대 결과를 그대로 재현하고,
  모든 결과가 QuestState 불변식과 v5 표현 가능성을 만족하며, v5 → 이관 → v5 → 이관이 고정점이고(무손실 5사례는 원본 레코드로 정확히
  복귀), 사례마다 실제 v5 로더와 같은지/다른지를 확인한다. 165 assertions. 기대값을 일부러 바꾸면 실패하는 것도 확인했다.
- 이관 정책은 [save_format.md](save_format.md) "v6 이관 준비 자료" 와 설계 문서 10절에 요약했다.

## 17. STEP 4 저장 모델 연결 계획

1. Save v6 퀘스트 레코드: `{quest_id, run_id, completion_count, claimed_count, completed, reported, reward_claimed, progress_by_objective_id}`.
   개인 레코드에 `achievements: {stats, seen, unlocked{id: {unlocked_at_utc, reward_status, cause}}, revision 은 저장하지 않음}`.
2. v5 → v6 이관: 이관표로 index → ID, 정책은 `save_v6_migration_cases.json` 의 16사례를 그대로 통과해야 한다. `differs` 4사례(재정렬, 수령 회차
   진행 채움, `claimed ∧ ¬completed` 보정, 중복 레코드 보존 순위)는 현재 v5 로더 동작을 의도적으로 바꾸는 것이므로 STEP 4 에서 결정을 확인한다.
3. 연결 지점: `QuestState.to_dict()`(v6 직렬화 추가), `ProgressionState.restore()/restore_personal()`, `SessionSnapshot` 검증,
   `adopt_v5_flags()` 는 이관 함수의 퀘스트 부분으로 재사용.
4. v6 저장이 가능해지면 `has_v5_export_blockers()` 차단을 v6 writer 에서 해제하고, 그 후에야 `_create_quest_system()` 의 확장 규칙을 켤 수 있다.
5. 회귀: v1→v6 체인, v5 fixture 16사례, 실패 Load 시 live 유지, Host Saved Game, 백업 복구.

## 18. STEP 5 이벤트 및 네트워크 연결 계획

1. AchievementSystem 을 `_create_quest_system()` 에서 만들고 **새 dispatcher 에 직접** `register_state_consumer(apply, publish)`
   (Host Saved Game 복원 중 권위 가드 회피, 세대당 1회).
2. 확장 규칙 활성화(Save v6 전제)와 Protocol v21: 퀘스트 snapshot 에 회차·누계·보고, 보상·보고 명령에 expected run, Milo 어댑터의
   `QuestInteractionContext`.
3. 도전과제 복제: owner 전용 DTO(숨김 업적·다른 플레이어 기록 미송신), 변화 시에만, revision 기반.
4. `SharedProgressionSnapshot._known_flags()` 에 `QuestDefinition.unlock_flags` 를 출처로 추가(wire 형식 불변).
5. 신규 이벤트 5~11 의 권위 생산자(제작, 원정 완료, 사망, 생존 시간, 아이템 사용) 연결. COMPLETE_QUEST·DEFEAT_BOSS 는 이미 파생된다.
6. 새 게임·신규 개인 attach 에서 `evaluate_auto_starts()`.

## 19. 성능 및 메모리 결과

[3-4 §5](quest_achievement_step3/step3-4_report.md). 한 키에 업적 N 개가 몰린 최악 fan-out 에서 사건당 비용: 1개 32 µs, 50개 54~58 µs,
100개 78~96 µs, 500개 303~655 µs(최적화 전 2.7~3.2 ms). 10,000 사건 × 500 업적 × 4 소유자 = 3.04 s(전 24.9 s). 무관·포화 사건 25~29 µs.
남은 비용은 이미 달성한 업적도 후보로 확인하는 O(키당 업적 수)이며 실제 콘텐츠 규모에서는 받아들였다. 모든 측정 후 pending 0, 표본 사건
WeakRef 해제, 새 게임 65회 전후 객체·Resource 수 안정. 3-5 최종 회귀의 벤치마크 재실행: 10,000 사건 × 100 업적 × 4 소유자 76.4 µs/사건, × 500 업적 307.5 µs/사건(총 3.08 s), 기준 경로 10,000 사건 327 ms, 새 게임 65회 전후 객체 2,204 → 2,202·Resource 519 → 519 — 3-4 측정과 같은 수준.

테스트 파일과 assertion 수:

| 파일 | 옵션 | assertions |
|---|---|---:|
| `test_quest_definition_extended`, `test_achievement_definition`, `test_quest_achievement_graph` | `--quest-content-only` | 204 |
| `test_quest_objective_stages`, `test_quest_run_history`, `test_quest_report_and_reward`, `test_quest_production_isolation` | `--quest-domain-only` | 150 |
| `test_achievement_state`, `test_achievement_system`, `test_achievement_reward` | `--achievement-only` | 76 |
| `integration/test_quest_achievement_dispatch`, `integration/test_quest_achievement_domain_journey` | `--quest-dispatch-only` | 51 + 48 |
| `test_save_v6_migration_fixtures` | `--quest-migration-only` | 165 |

## 20. 로컬·Windows·ENet·CI 검증 결과

### 20.1 단계별 (각 단계 보고서)

| 단계 | 대상 | Test Runner | ENet | 원격 Godot validation |
|---|---|---:|---|---|
| 3-0 | `19d1914` / `27f0fde` | 7,254 | 전체 목록 PASS(authority 3 최초 FAIL·재실행 PASS) | `19d1914` success; `27f0fde` attempt 1 FAIL(`input_authority`) → attempt 2 success |
| 3-1 | `5b6941c`/`30dbde6` | 7,458 | probe 수정 후 전체 PASS | [47351586948](https://github.com/wolfy03/ReturnToCage/actions/runs/47351586948) success |
| 3-2 | `3d26709` | 7,608 | PASS(authority 2 만) | [47366914149](https://github.com/wolfy03/ReturnToCage/actions/runs/47366914149) success |
| 3-3 | `b6c546e` | 7,684 | PASS(authority 2 만) | [47484174086](https://github.com/wolfy03/ReturnToCage/actions/runs/47484174086) attempt 1 FAIL(authority 3) → attempt 2 success |
| 3-4 | `a07a039` | 7,735 | PASS, authority 3 × 10 = 10/10 | [47490345390](https://github.com/wolfy03/ReturnToCage/actions/runs/47490345390) success |

### 20.2 3-5 최종 회귀 (대상 `204a81b`)

로그: `D:/Godot_Project/ReturnToCage/validation/quest-step3-5/` (`summary.txt`). 공식 `4.7.2.stable.official.ed1daf0bf`, Windows 11,
하네스 순차 실행, 직접 실행한 Test Runner 는 단계별 격리 APPDATA.

| 검증 | 결과 | 근거 |
|---|---|---|
| Content validation | PASS | `CONTENT VALIDATION PASS (37 resources)` |
| 전체 Project Check(editor import, content, sprite pipeline, Test Runner, restart write/read, boot smoke) | PASS | `ALL PROJECT CHECKS PASS`, Test Runner **7,948**, restart 1/25 |
| 집중 옵션 | PASS | content 204, domain 150, achievement 76, dispatch 99, migration 165, quest-events 30, event-transactions 32, quest-journey 68 |
| `--event-benchmark-only` | PASS | 101 assertions, 19절 |
| Quest Journey 실제 창 | PASS | Compatibility(OpenGL 3.3, RTX 3070 Laptop) 68, Forward+ D3D12 68 |
| Inventory UI 실제 창 | PASS | Compatibility 169, Forward+ D3D12 169 |
| Save / Host Saved Game / 신원·백업 복구 | PASS | Test Runner 의 `test_save_migration`, `test_save_v4`, `test_save_identity_recovery`, `test_save_backup_recovery`, `test_identity_recovery_gate`, `test_host_saved_game`, `test_reward_save_boundary`, `test_inventory_persistence` + restart write/read |
| Python `tools/tests` | PASS | 62 tests OK |
| Monster Editor 계약 | PASS | `MONSTER CONTRACT CHECK PASS (205 checks, 3 not evaluated)` |
| Monster Editor 확장성 | 최초 FAIL → 재실행 PASS | 21절. 재실행 `CONTRACT EXTENSIBILITY PASS` |
| Map/Monster Editor pytest·GUI | 로컬 NOT_RUN | 이 PC 에 pytest·PySide6 없음. STEP 3 이 편집기 경로를 바꾼 3-1(`enemy_definition.gd`)의 원격 Python Monster Editor 4 job success 로 대체. 3-5 는 경로 조건 미해당 |
| ENet local 2·3·4, worlds 2·3, world_runtime 2·3, forest 2·3 | PASS | 각 exit 0 |
| ENet authority 2 × 3 | PASS | 3/3 |
| ENet authority 3 × 10 (본 묶음) | **7/10** | 21절. run1·run9 채널 완료 실패, run2 성공 marker 후 종료 실패 |
| ENet authority 3 비교(기준선 `5a200d7` ↔ HEAD 교대, 각 10) | 기준선 10/10, HEAD 10/10 | 21절 |
| 원인 규명 후(`ae07b72`, D: worktree) | Project Check PASS(7,948), authority 3 **50/50**, authority 2 3/3 | 21.1, `quest-step3-6/summary-fixed.txt`·`summary-verify.txt` |
| ENet restart 2 valid · 2 invalid · 3 valid | PASS | v5 저장·v20 snapshot |
| ENet protocol 2, disconnect `--ipv6 require` | PASS | 각 exit 0 |

assertion 수: 3-0 기준선 7,254 → 최종 **7,948**. 증가분 694 = 3-1 204 + 3-2 150 + 3-3 76 + 3-4 51 + 3-5 213(이관 165 + 여정 48).
기존 테스트의 assertion 삭제·변경 0줄(`git diff origin/master -- tests/` 의 제거된 assert 줄 0). 기존 fixture 10여 개 파일과 probe 3개에는
objective_id 만 추가했다(기대값 변경 없음).

### 20.3 원격 CI (최종)

| run | SHA | attempt | 결과 |
|---|---|---|---|
| [47532844211](https://github.com/wolfy03/ReturnToCage/actions/runs/47532844211) Godot validation | `204a81b` | 1 | **failure**: `windows-build` 의 `--export-release` 가 savepack `DONE` 출력 후 0xC0000005(정의된 성공 marker 없음 → UNKNOWN_NATIVE_CRASH), `windows-editor-e2e` roster3 의 client C 가 `PLAYER ROSTER PROBE PASS C` 후 0xC0000005(프로세스 KNOWN_ENGINE_CRASH, 단계 FAIL). 후속 Windows job skip, windows-demo 실패 |
| 〃 | `204a81b` | 2 (실패 job 재실행) | **failure**: build·editor-e2e·lifecycle-headless·content-enet success, `windows-exe-lifecycle-rendered` 가 `FIXTURE_FAIL`(관찰자 프레임의 수평 속도 snapshot 0, 최대 간격 61 ms — STEP 2.1 부터의 원인 미확정 이슈), windows-demo 실패 |
| 〃 | `204a81b` | 3 (실패 job 재실행) | **success**, 7 job(headless, windows-build, windows-editor-e2e, windows-exe-content-enet, windows-exe-lifecycle-headless/rendered, windows-demo) |

Python Map/Monster Editor workflow 는 3-5 변경이 경로 조건(`tools/python_*`, `data/definitions/enemy_definition.gd` 등)에 걸리지 않아 실행되지
않았다. 마지막으로 걸린 것은 3-1 의 `47351587096`(success). 원격 게이트는 최신 attempt 의 7 job 전체 성공으로 PASS 로 기록하되,
attempt 1·2 의 실패는 해결이 아니라 재현되지 않은 기존 이슈로 남긴다(세 실패 모두 STEP 3 이 바꾸지 않은 경로: 엔진 종료 단계, rendered
lifecycle 관찰).

### 20.4 원인 규명 커밋의 원격 CI

| run | SHA | attempt | 결과 |
|---|---|---|---|
| [47557896094](https://github.com/wolfy03/ReturnToCage/actions/runs/47557896094) Godot validation | `00f0f4a`(`ae07b72` 포함) | 1 | **failure**: `windows-build` 의 `--export-release` 가 savepack `DONE` 출력 후 0xC0000005(20.3 attempt 1 과 같은 UNKNOWN_NATIVE_CRASH). headless·windows-editor-e2e success, 후속 Windows job skip, windows-demo 실패 |
| 〃 | 〃 | 2 (실패 job 재실행) | **success**, 7 job 전체 |

attempt 1 의 export 종료 crash 는 해결이 아니라 재현되지 않은 기존 엔진 이슈로 남긴다(21절 표의 원격 행과 같은 계열).

## 21. 초기 실패 및 재실행 결과

최초 실패는 모두 보존했고 재실행 성공을 해결로 기록하지 않았다.

| 단계 | 최초 실패 | 분류 | 처리 |
|---|---|---|---|
| STEP 1 | 설계 문서 추가 후 `--editor --quit` 0xC0000005 | UNKNOWN_NATIVE_CRASH | 재실행 PASS, 원인 미확정 |
| 3-0 | ENet authority 3, client-2 성공 marker 후 0xC0000005 | KNOWN_ENGINE_CRASH(프로세스), 하네스 FAIL | 재실행 PASS |
| 3-0 | Monster contract probe 성공 marker 후 0xC0000005 | KNOWN_ENGINE_CRASH | 재실행 PASS |
| 3-0 | Python Monster Editor CI 4 job — provenance 해시 | 통합 회귀 | 해시 갱신 `27f0fde` 로 해소 |
| 3-0 | `27f0fde` lifecycle-headless `input_authority` | 기존 미해결 간헐(`runtime_stabilization.md` 1.5) | job 재실행 success |
| 3-0 | master `3f97971` windows-build `--editor --quit` 0xC0000005 ×2 | UNKNOWN_NATIVE_CRASH | master 원격 게이트 PASS 미기록 |
| 3-0 | Python `tools/tests` 첫 실행 | 내 명령 인자 오류(테스트 미실행) | CI 와 같은 인자로 재실행 |
| 3-1 | ENet local 2·3·4, restart 2 valid: probe 퀘스트에 objective_id 없음 | 테스트 fixture 가 새 규칙 미준수 | 규칙 완화 없이 probe 수정 `30dbde6` |
| 3-1 | master `5a200d7` lifecycle-headless `input_authority` | 기존 간헐 | 기록만 |
| 3-2 | 개발 중 `push_error`(objective_id 없는 fixture) | 테스트 fixture | 수정 후 전수 스캔 |
| 3-3 | 원격 authority 3 채널 완료 실패, 로컬 첫 묶음 3/15 실패(1회 host UNKNOWN_NATIVE_CRASH) | 당시 원인 미확정 간헐 → 21.1 에서 probe 경합으로 규명 | 기준선 0/20, 3-2 0/15, 재측정 0/15, 3-4 0/10. 21.1 수정으로 해소 |
| 3-4 | 통합 테스트 종료 시 객체 22·Resource 10 누수 | 테스트의 람다 순환 | 연결 해제로 수정 |
| 3-4 | 업적 후보 중복 제거 O(N²) | 성능 결함 | `a563d11` 로 수정 |
| 3-5 | Monster Editor 확장성: 손상 정의 사례의 contract probe 가 `MONSTER CONTRACT PROBE PASS (3 enemies)` 후 0xC0000005 → 구조화 보고서 미생성(나머지 8개 기대 PASS) | KNOWN_ENGINE_CRASH(프로세스; 그 사례의 `ERROR` 는 의도한 손상 콘텐츠), 도구 실행 FAIL | 재실행 PASS(`monster-extensibility-rerun1.log`) |
| 3-5 | ENet authority 3 run1·run9: 3-3 과 같은 `server channel completion did not consume exactly once` / 클라이언트 `COMPLETE_ITEM` 전환 미완료 | 최초: 원인 미확정 → 21.1 에서 probe 경합으로 규명(기준선 코드도 재현) | probe 수정 후 50/50 |
| 3-5 | ENet authority 3 run2: 세 프로세스 PASS marker 후 client-1 종료 timeout, client-2 0xC0000005 | client-2 KNOWN_ENGINE_CRASH, client-1 종료 지연(원인 미확정), 하네스 FAIL | 같은 계열 재실행 PASS |
| 3-5 | 원격 `47532844211` attempt 1: export 후 종료 0xC0000005, roster3 client 성공 marker 후 0xC0000005 | UNKNOWN_NATIVE_CRASH / KNOWN_ENGINE_CRASH | attempt 2 에서 두 job success |
| 3-5 | 원격 attempt 2: lifecycle-rendered `FIXTURE_FAIL` 이동 snapshot 0 | 기존 원인 미확정 이슈 | attempt 3 success |

**authority 3인 채널 완료 실패 — 3-5 최초 판단(보존).** 3-5 최종 회귀 묶음에서는 원인을 확정하지 못했다. 기준선 `5a200d7` ↔ HEAD 교대
10회씩은 양쪽 10/10, 인위 CPU 부하(`load-*`, `load6-*`)는 실패 지점이 앞 단계로 옮겨가 구별 불가였고, 누적 관측(STEP 3 계열 60회 중 채널 완료
실패 4회, 기준선 계열 31회 중 0회)만 남아 "회귀라는 증거도, 아니라는 증명도 없다" 로 S3-54 를 FAIL 처리했다. 이 판단 이후 사용자 지시로 원인
규명을 진행했다(21.1).

### 21.1 authority 3인 채널 완료 실패 원인 규명 (2026-12-06)

로그: `D:/Godot_Project/ReturnToCage/validation/quest-step3-6/`. probe 의 `COMPLETE_ITEM` 앞뒤에 호스트 actor 의 채널·위치·속도·입력·전환
상태를 기록하는 진단을 넣고(실패 시에만 출력) 반복 실행했다.

**원인 — probe 의 reliable 확인과 unreliable 이동 입력 사이 경합.** 세 번의 재현(HEAD run6·22·25) 모두 같은 서명이다.

1. `CANCEL_ITEM_MOVE` 에서 클라이언트는 `move_right` 를 누르고, 채널 취소 이벤트를 받으면 놓은 뒤 reliable `_confirm` 을 보낸다.
2. 호스트는 확인·`return_channel == 0`·`movement.enabled` 만 보고 곧바로 `COMPLETE_ITEM` 을 보낸다. 이때 호스트 actor 는 아직
   `move=(1.0, 0.0)`, 취소 직후 한 tick 가속(`vel.x=21.67`) 상태다. neutral 이동 packet(`unreliable_ordered`)이 확인보다 늦게 도착했다.
3. 클라이언트의 첫 `request_use_return_item` 으로 채널이 시작되고, 두 번째 요청은 `Return channel already active` 로 정상 거절된다.
4. 다음 물리 tick 에 `player.gd:218` 이 남은 이동 축(`input.move_vector.length() > 0.01`)으로 채널을 **정당하게** 취소한다
   (`signal active=false`, `move=(1.0, 0.0)`). 남은 요청이 없으므로 전환은 오지 않고 5초 뒤 양쪽이 timeout 한다.

즉 게임 규칙(이동하면 귀환 채널 취소)은 설계대로 동작했고, 실패는 테스트가 "호스트가 입력 해제를 반영했는가" 를 기다리지 않은 데서 온다.
이 경로에는 STEP 3 코드가 없다.

**STEP 3 와 무관함의 확인 — 같은 코드, 다른 실행 위치.** 빈도 차이가 코드가 아니라 실행 환경에서 온다는 것을 2×2 로 확인했다. 기존 기준선
측정은 모두 C: 임시 폴더 사본에서, HEAD 측정은 D: worktree 에서 돌았다.

| 코드 | 실행 위치 | 채널 완료 실패 | 1회 소요 |
|---|---|---|---|
| HEAD `204a81b` | D: worktree | 3/25 (`diag-*`) | 8–9 s |
| HEAD `204a81b` 사본 | C: 임시 폴더 | 0/40 (`diag-headcopy-*`) | 10–12 s |
| 기준선 `5a200d7` 사본 | C: 임시 폴더 | 0/60 (`diag-base-*`) | 10–11 s |
| 기준선 `5a200d7` 사본 | D: | **3/29** (`diag-baseD-*`, 같은 서명) | 8–11 s |

STEP 3 이전 코드도 D: 에서는 같은 서명으로 실패한다. 실행이 빠른 위치에서는 확인 응답의 왕복이 neutral packet 보다 먼저 끝나는 경우가
생기고, 느린 위치에서는 그 사이에 packet 이 도착한다. 3-5 의 "기준선 0회" 는 C: 사본에서만 측정한 결과였다.

**수정 — 테스트만, 규칙 완화 없음.** `multiplayer_authority_probe.gd` 는 `CANCEL_ITEM_MOVE` 확인 뒤 호스트 actor 의
`input.move_vector` 가 0 이고 `velocity.x` 가 0 이며 접지할 때까지 기다린 뒤 `COMPLETE_ITEM` 을 보낸다(대기 실패는 별도 메시지).
기존 단언은 그대로이고, 실패 시 `CHANNEL TRACE` 를 출력한다. 수정 후 D: worktree 에서 authority 3 **50/50**(`fixed-*`, 종료 crash 0),
authority 2 3/3, Project Check PASS. 운영 코드는 바꾸지 않았다.

제품 관찰(결함 아님): 실제 네트워크에서도 키를 놓자마자 귀환 아이템을 쓰면 서버에 남은 이동 입력 때문에 채널이 취소될 수 있다.
서버 권위 규칙상 올바른 결과이며 UX 조정 여부는 별도 판단 대상이다(22절).

## 22. 미확정 제품 정책

- `sewer_supplies` 를 MAIN 으로 분류할지(배포 파일은 기본 SIDE 유지).
- 재평가로 달성한 업적의 보상 수령 허용 여부(현재 PENDING 으로 두어 수령 가능).
- 기존 완료·미수령 레코드의 정의에 목표가 추가된 경우 완료를 되돌릴지(현재 v5 로더·이관 fixture 모두 되돌림).
- 숨김 업적 개수 표시, 추적 슬롯 수, 보스 편집 도구(Monster Editor 는 `is_boss` 를 편집하지 않음).
- 공유 완료의 개인 귀속(현재 최종 기여자 1명), assist·참여 보상, 생존 시간의 정착지 포함 여부 등 STEP 1 9절 항목.
- 이동 키를 놓은 직후의 귀환 아이템 사용: 서버에 남은 이동 입력이 채널을 취소할 수 있다(21.1). 현재 규칙은 올바르며, 완화 여부는 UX 판단.

## 23. 기술적 위험

| 위험 | 현재 상태 / 대응 |
|---|---|
| 확장 규칙을 Save v6 보다 먼저 켜면 저장이 거절됨 | fail-closed 로 데이터 유실은 없지만 플레이가 저장 불가가 된다. STEP 4 → 5 순서를 지킨다 |
| v5 로더의 기존 허점(`claimed ∧ ¬completed` 를 그대로 수용, 공유 중복 레코드는 마지막이 조용히 이김) | 이관 fixture 의 `differs` 사례로 문서화. STEP 4 가 의도적으로 보정 |
| 퀘스트 flag 출처가 복제 검증에 없음 | STEP 5 활성화 전 `_known_flags()` 갱신 |
| 업적 후보 평가 O(키당 업적 수) | 실제 규모에서 무시 가능. 업적이 한 키에 수백 개가 되면 owner 별 미달성 목록 도입 |
| authority 3인 채널 완료 간헐 실패 | 해소(21.1): probe 의 reliable 확인 ↔ unreliable 이동 입력 경합. 테스트가 호스트 입력 정착을 기다리도록 수정, 50/50 |
| 다른 probe 단계의 같은 유형 경합 | 이동 직후 정지 조건을 요구하는 단계는 같은 대기가 필요하다(`docs/testing.md`). 현재 이 유형은 `COMPLETE_ITEM` 하나 |
| Windows editor import `--editor --quit` 간헐 native crash, `input_authority` 간헐 실패 | 기존 엔진/런타임 이슈, 코드 회귀 증거 없음 |
| 테스트가 ContentRegistry `_definitions` 를 직접 쓰는 기존 방식 | 신규 테스트는 overlay registry 를 쓰고, dispatch 통합 테스트만 실제 세션 때문에 직접 등록 후 정리 |

## 24. 완료 매트릭스

| ID | 검증 항목 | 결과 | 근거 |
|---|---|---|---|
| S3-01 | STEP 2.1 통합 기준선 | PASS | [3-0](quest_achievement_step3/step3-0_report.md) §1·§3·§5, 1절 |
| S3-02 | 최신 master 변경 보존 | PASS | 충돌 0, assertion 합산 일치 [3-0](quest_achievement_step3/step3-0_report.md) §3.2 |
| S3-03 | 기존 QuestDefinition 호환 | PASS | 기본값 = 기존 동작, 배포 퀘스트 검증 [3-1](quest_achievement_step3/step3-1_report.md) §2.2, `test_quest_definition_extended` |
| S3-04 | MAIN/SIDE 및 반복 속성 | PASS | [3-1](quest_achievement_step3/step3-1_report.md) §2.2, `test_quest_definition_extended`, `test_quest_run_history` |
| S3-05 | 시작 정책 | PASS | EXPLICIT/NPC/AUTO 검증·전이 [3-2](quest_achievement_step3/step3-2_report.md) §4, `test_quest_report_and_reward` |
| S3-06 | 제공 및 보고 NPC 정의 | PASS | resident_id 출처 [3-1](quest_achievement_step3/step3-1_report.md) §2.2 |
| S3-07 | 안정 objective_id | PASS | 5절, `test_quest_definition_extended`, `test_quest_objective_stages` |
| S3-08 | 동일 단계 AND | PASS | `test_quest_objective_stages`, 여정 S1 |
| S3-09 | 순차 단계 전환 | PASS | `test_quest_objective_stages`, 여정 S2 |
| S3-10 | 동일 사건의 다음 단계 소급 금지 | PASS | `test_quest_objective_stages`, 여정 S2 |
| S3-11 | run_id 계약 | PASS | 6절, `test_quest_run_history` |
| S3-12 | completion_count | PASS | `test_quest_run_history`, 여정 S3 |
| S3-13 | claimed_count | PASS | `test_quest_run_history`, 여정 S3 |
| S3-14 | 보고 상태 | PASS | 7절, `test_quest_report_and_reward`, 여정 S1 |
| S3-15 | 반복 수락 및 이력 보존 | PASS | `test_quest_run_history`, 여정 S3 |
| S3-16 | 이전 회차 보상 요청 거절 | PASS | `test_quest_run_history`, 여정 S3 |
| S3-17 | 선행 완료 이력 유지 | PASS | 확장 규칙 한정(14절), `test_quest_run_history`, 여정 S4 |
| S3-18 | 후속 부모 수령 조건 | PASS | `test_quest_report_and_reward`, `test_quest_run_history` |
| S3-19 | 개인 및 공유 퀘스트 보상 | PASS | 10절, `test_quest_report_and_reward` |
| S3-20 | 지역·출구·flag 해금 | PASS | 도메인 1회 지급 `test_quest_report_and_reward`. 복제 출처는 STEP 5(18절 4) |
| S3-21 | AchievementDefinition | PASS | [3-1](quest_achievement_step3/step3-1_report.md) §2.4, `test_achievement_definition` |
| S3-22 | AchievementConditionDefinition | PASS | [3-1](quest_achievement_step3/step3-1_report.md) §2.4, `test_achievement_definition` |
| S3-23 | AchievementState 소유권 | PASS | [3-3](quest_achievement_step3/step3-3_report.md) §2, `test_achievement_state` |
| S3-24 | Quest 미수락 누적 통계 | PASS | `test_achievement_system`, dispatch 시나리오 5, 여정 S5 |
| S3-25 | 단발 사건 조건 | PASS | `test_achievement_state`, `test_achievement_system` |
| S3-26 | 복수 조건 AND | PASS | `test_achievement_system`, 여정 S6 |
| S3-27 | 통계 포화 및 overflow 방지 | PASS | `test_achievement_state`, 벤치마크 saturated |
| S3-28 | 자동 달성 및 최초 달성 시각 | PASS | `test_achievement_state`, `test_achievement_system` |
| S3-29 | 중복 달성 방지 | PASS | `test_achievement_system`, 벤치마크 unlocked, 여정 S5 |
| S3-30 | 숨김 상태 계약 | PASS | `presentation_for` `test_achievement_system`. 표시 GUI 는 STEP 6 |
| S3-31 | 기존 통계 기반 신규 정의 평가 | PASS | `test_achievement_system`, 여정 S10 |
| S3-32 | 선택적 업적 보상 | PASS | `test_achievement_reward` |
| S3-33 | 가방 부족 및 재수령 | PASS | `test_achievement_reward`, 여정 S8 |
| S3-34 | 업적 보상 중복 지급 차단 | PASS | `test_achievement_reward`(재진입 포함), dispatch 재진입 |
| S3-35 | 보상에 의한 COLLECT_ITEM 미발생 | PASS | `test_achievement_reward`, 여정 S8 |
| S3-36 | 기존 이벤트 enum 0~4 유지 | PASS | [3-1](quest_achievement_step3/step3-1_report.md) §2.1, `test_quest_definition_extended` |
| S3-37 | 신규 이벤트 7종 계약 | PASS | [3-1](quest_achievement_step3/step3-1_report.md) §2.1 |
| S3-38 | COMPLETE_QUEST 회차별 일회성 | PASS | [3-4](quest_achievement_step3/step3-4_report.md) §3, 여정 S3·S9 |
| S3-39 | 개인·공유 완료 사실 범위 | PASS | dispatch 시나리오 9, 여정 S1(공유 기여자 1명) |
| S3-40 | 보스 파생 사실 | PASS | `test_quest_achievement_dispatch` boss facts |
| S3-41 | 콘텐츠 검증 | PASS | `CONTENT VALIDATION PASS (37 resources)`, `test_quest_definition_extended` |
| S3-42 | 의존성 순환 검증 | PASS | 12절, `test_quest_achievement_graph` |
| S3-43 | 배치 콘텐츠 검증 | PASS | `test_quest_achievement_graph` batch |
| S3-44 | STEP 2.1 APPLYING/PUBLISHING 계약 | PASS | [3-4](quest_achievement_step3/step3-4_report.md) §4, STEP 2.1 거래 테스트 32 무수정 |
| S3-45 | 파생 사건 FIFO | PASS | `test_quest_achievement_dispatch` FIFO |
| S3-46 | 세션 및 서비스 수명주기 | PASS | `test_quest_achievement_dispatch` registration·reset |
| S3-47 | v5 목표 순서 이관표 | PASS | 16절, `save_v5_objective_map.json`, `test_save_v6_migration_fixtures` |
| S3-48 | v6 마이그레이션 fixture 준비 | PASS | 16절, 16사례 165 assertions |
| S3-49 | 신규 모델의 production 격리 | PASS | 14절 |
| S3-50 | Save v1~v5 호환 | PASS | 15절, 20.2 Save 행 |
| S3-51 | Protocol v20 유지 | PASS | VERSION 20, restart·protocol mismatch 하네스 PASS |
| S3-52 | 성능 및 메모리 | PASS | 19절, [3-4](quest_achievement_step3/step3-4_report.md) §5 |
| S3-53 | Windows 실제 기존 GUI | PASS | 20.2 Journey·Inventory 실제 창 Compatibility/D3D12 |
| S3-54 | 실제 ENet 2·3·4인 회귀 | PASS | 20.2 전체 목록. 최초 판정 FAIL(authority 3 본 묶음 3/10)은 21.1 에서 STEP 3 이전 코드도 재현하는 probe 경합으로 규명, 테스트 수정 후 authority 3 50/50·authority 2 3/3 |
| S3-55 | 전체 Project Check | PASS | `ALL PROJECT CHECKS PASS`, 7,948 |
| S3-56 | 필수 원격 CI | PASS | 20.3: `47532844211` attempt 3 에서 7 job success. 20.4: 최종 코드 `ae07b72` 포함 `47557896094` attempt 2 에서 7 job success. 앞선 attempt 실패 보존 |
| S3-57 | 후속 STEP 기능 미도입 | PASS | Save v6·Protocol v21·업적 복제·GUI·운영 업적 콘텐츠·신규 이벤트 생산자 없음(14·17·18절) |
| S3-58 | 최종 자체 코드 리뷰 | PASS | 아래 '자체 코드 리뷰' |

PASS 58, FAIL 0, NOT_RUN 0, N/A 0. (3-5 최초 집계는 PASS 57·FAIL 1(S3-54); 21.1 이후 갱신)

### 자체 코드 리뷰 (S3-58)

`git diff origin/master..HEAD` 의 운영 코드 31개 파일을 다시 읽었다. 운영 경로에서 동작이 달라지는 곳은 다음뿐이며 모두 legacy 규칙에서
결과가 같다: 진행 표현(map + view), `apply_event` 의 "변화 없이 완료" 경로 제거, `GameplayEvent.is_valid` 의 타입 계약 일원화,
`validate_all/validate_batch` 의 그래프 검증, v5 표현 불가 상태의 저장·export·snapshot 거절(운영에서 생기지 않음). `make_quest_snapshot` 이
null 을 돌려줄 수 있게 된 점은 호출부 3곳(`quest_snapshots_for_player` 2, `QuestReplicationService`) 모두 null 을 처리함을 확인했다.
리뷰와 이관 fixture 에서 찾은 **기존(STEP 3 이전) v5 로더의 허점** 두 가지 — `reward_claimed ∧ ¬completed` 레코드를 그대로 받아들여
불변식이 깨진 상태를 만들고, 공유 퀘스트 중복 레코드는 마지막 것이 경고 없이 이긴다 — 은 Save 동작을 바꾸지 말라는 지시에 따라 고치지
않고 `differs` 사례와 23절 위험으로 STEP 4 에 넘긴다. 테스트에서 기존 assertion 의 삭제·변경은 0줄이다.

## 최종 판정

**3-5 최초 판정(보존): FAIL** — S3-54 하나. authority 3인 채널 완료 간헐 실패의 원인을 확정하지 못해 STEP 3 회귀를 배제할 수 없었다.
STEP 4 준비 상태는 READY_WITH_CONDITIONS 였다.

**최종 판정(21.1 반영): PASS_WITH_KNOWN_ENGINE_ISSUES** — 58개 항목 전부 PASS. S3-54 의 실패는 재실행 성공이 아니라 원인 규명으로
닫았다: STEP 3 이전 기준선 코드도 같은 서명으로 재현하는 probe 경합이었고, 테스트가 호스트 입력 정착을 기다리도록 고친 뒤 50/50 이다.
남은 것은 STEP 3 와 무관한 기존 엔진/런타임 이슈뿐이다 — 성공 marker 후 종료 0xC0000005(Monster 확장성, authority run2, 원격 attempt 1),
`--export-release` 종료 UNKNOWN_NATIVE_CRASH, rendered lifecycle `FIXTURE_FAIL`(21절).

**STEP 4 준비 상태: READY**

| 원본 READY 조건 | 상태 |
|---|---|
| 신규 퀘스트 도메인 모델 정상 | 충족 (S3-03~S3-20) |
| 신규 도전과제 도메인 모델 정상 | 충족 (S3-21~S3-35) |
| 기존 상태와 신규 상태의 소유권 명확 | 충족 (6·9·14절) |
| 모든 보상 거래의 일회성 검증 | 충족 (10절, S3-16·S3-34) |
| 파생 사건 및 거래 일관성 검증 | 충족 (11·13절) |
| 콘텐츠 순환 검증 | 충족 (S3-42) |
| v5 목표 순서 이관표 준비 | 충족 (16절) |
| 기존 v1~v5 호환 유지 | 충족 (S3-50) |
| 기존 Protocol v20 유지 | 충족 (S3-51) |
| 신규 기능의 production 격리 | 충족 (S3-49). 신규 상태가 배포 플레이에서 생겨 v5 저장에서 사라지는 경로 없음 |
| 최종 필수 테스트 및 CI 통과 | 충족 — Project Check, ENet 전체 목록(authority 3 원인 규명·수정 후 50/50), 원격 CI(20.3, 20.4) |

STEP 4 의 첫 작업 입력: `save_v6_migration_cases.json` 의 `differs` 4사례(목표 순서 변경, 수령 회차 진행 채움, `claimed ∧ ¬completed`
보정, 중복 레코드 우선순위)를 의도한 정책으로 확인한 뒤 구현한다. 이는 READY 조건이 아니라 STEP 4 범위의 정책 결정이다.

STEP 3 은 여기서 종료한다. STEP 4(저장·복구)로 진행하지 않았고 feature 브랜치를 master 에 병합하지 않았다.
