# Quest & Achievement STEP 3 — 하위 단계 분할

원본 STEP 3 지시문(콘텐츠 정의 및 퀘스트·도전과제 도메인 상태 모델 구현)은 한 번에 수행하기에
범위가 크다. 같은 요구사항을 아래 6개 하위 단계로 나눈다. 각 파일은 그 단계만 수행하기 위한
독립 지시문이다. **한 단계가 끝나면 결과를 보고하고 멈춘다. 다음 단계로 자동 진행하지 않는다.**

| 단계 | 파일 | 원본 TASK | 완료 매트릭스 |
|---|---|---|---|
| 3-0 | [step3-0_integration_baseline.md](step3-0_integration_baseline.md) | PHASE 0 | S3-01, S3-02 |
| 3-1 | [step3-1_content_and_event_contracts.md](step3-1_content_and_event_contracts.md) | B, C(정의·검증), F, G, K-6(정의), L | S3-03~S3-07, S3-21, S3-22, S3-36, S3-37, S3-41~S3-43 |
| 3-2 | [step3-2_quest_domain_model.md](step3-2_quest_domain_model.md) | A, C(진행), D, E | S3-08~S3-20, S3-49(퀘스트) |
| 3-3 | [step3-3_achievement_domain_model.md](step3-3_achievement_domain_model.md) | H, I, J | S3-23~S3-35 |
| 3-4 | [step3-4_derived_events_and_dispatch.md](step3-4_derived_events_and_dispatch.md) | K, M, Q | S3-38~S3-40, S3-44~S3-46, S3-52 |
| 3-5 | [step3-5_migration_prep_and_final_validation.md](step3-5_migration_prep_and_final_validation.md) | N, O(통합 시나리오), P, R, 보고서 | S3-47~S3-51, S3-53~S3-58 및 전체 매트릭스 |

## 공통 규칙 (모든 하위 단계)

- `CLAUDE.md` 의 절대 규칙, `docs/quest_achievement_system_design.md`, STEP 2/2.1 보고서를 먼저 읽는다.
- 변경하지 않는 값: `SaveManager.CURRENT_VERSION = 5`, `NetworkProtocol.VERSION = 20`.
- STEP 2.1 dispatch 계약(APPLYING → PUBLISHING → OBSERVING, 미반영 사건 중 저장·export·모델 교체 차단,
  원본·사본 재제출 차단, 변경 없는 revision 금지, 세대 정리)을 되돌리거나 재설계하지 않는다.
- 새 autoload 금지. Resource 는 정적 정의, 런타임 상태는 RefCounted.
- 새 테스트는 `tests/unit` 또는 `tests/integration` 에 두고 `tests/test_runner.gd` 의 기본 `run_all()` 에
  등록한다. 기존 assertion 을 지우거나 기대값을 완화해 통과시키지 않는다. 기존 기대값이 의도적으로
  바뀌어야 하면 이유와 함께 보고서에 기록한다.
- 새 `.gd` 의 `.uid` 를 함께 커밋한다.
- 각 단계 시작 시 `git fetch` 후 기준 SHA(직전 단계 결과 커밋)와 `origin/master` 를 확인한다.
- 단계 종료 게이트: `python tools/check_project.py --godot <Godot 4.7.2>` 전체 PASS.
  해당 단계에서 GameSession/dispatch/저장 경계를 만졌으면 그 단계 파일에 적힌 추가 검증도 수행한다.
- 엔진 종료 판정은 `docs/known_issues.md` 기준(KNOWN_ENGINE_CRASH / UNKNOWN_NATIVE_CRASH). 최초 실패와
  재실행 결과를 모두 보존한다. 재실행 성공을 최초 실패의 해결로 기록하지 않는다.
- 각 단계는 `docs/quest_achievement_step3/step3-N_report.md` 로 결과를 남기고, 마지막 3-5 에서
  `docs/quest_achievement_step3_report.md` 로 통합한다.
- master 에 병합·push 하지 않는다(3-0 의 병합 승인 경계 참조).

## 브랜치

- 3-0: `integration/quest-step3-baseline` (origin/master + STEP 2.1). 사용자가 master 병합을 승인하고
  원격 검증이 끝나면 통합된 master 가 3-1 의 기준이 된다.
- 3-1 ~ 3-5: `feature/quest-achievement-step3-domain-models` 를 통합 master 에서 만들어 단계별 커밋을 쌓는다.

## 단계 간 의존

```
3-0 통합 기준선 ──(사용자 병합 승인)──▶ 3-1 정의·검증
3-1 ──▶ 3-2 퀘스트 도메인 ──▶ 3-4 파생 사건·dispatch
3-1 ──▶ 3-3 도전과제 도메인 ─┘
3-4 ──▶ 3-5 이관 준비·최종 검증·보고
```

3-2 와 3-3 은 서로의 결과를 쓰지 않으므로 순서를 바꿔도 되지만, 같은 파일(`tests/test_runner.gd`,
`quest_objective_definition.gd`)을 건드리므로 동시에 진행하지 않는다.

## 설계 검토에서 확정할 결정 (원본 지시문과 실제 코드의 차이)

아래는 STEP 2.1 코드 검토에서 나온 결정 후보다. 각 단계 파일이 해당 항목을 구체적으로 다룬다.
사용자가 다르게 지시하면 그 지시를 따른다.

1. **D-6(과거 이력 선행)과 TASK A(운영 격리)의 충돌.** v5 에는 완료 누계가 없으므로 이력 기반 선행을
   운영 경로에서 켜면 save/load 후 자격이 사라진다. `tests/stability_tests.gd` 도 현재의 "재수락 후
   시설 선행 차단" 동작을 assert 한다. → QuestSystem 생성 시 확장 규칙 플래그를 주입한다.
   운영(GameSession)은 false, fixture 는 true. STEP 4 에서 v6 와 함께 켠다. (3-2)
2. **v5 표현 가능성 술어.** v5→v6 이관 규칙의 역(run_id == 1, 누계 == 현재 플래그, 보고 상태 유도 가능)을
   "v5 로 표현 가능" 으로 정의하고, 표현 불가 상태가 있으면 export/save 가 실패한다(fail-closed). (3-2)
3. **이벤트 enum 결합.** `GameplayEvent.type` 이 `QuestObjectiveDefinition.ObjectiveType` 이다. 신규 7종은
   이 enum 뒤에 5~11 로 추가하고, 퀘스트 목표 허용 타입은 별도 allowlist 로 제한한다(초기: 기존 0~4). (3-1)
4. **보스 분류.** `EnemyDefinition` 에 보스 필드가 없다. 기본값 일반 적인 명시 필드를 추가한다. (3-1)
5. **파생 사건 경로.** QuestSystem 이 `GameSession.report_gameplay_event()` 를 재호출하지 않는다.
   `apply_gameplay_event()` 가 파생 사실을 반환하고 dispatcher 가 `_pending` 에 넣는다. (3-4)
6. **AchievementSystem 연결 위치.** `register_gameplay_state_consumer()` 는 권위가 열린 뒤에만 등록되므로
   Host Saved Game 복원 중에는 쓸 수 없다. 운영 연결(STEP 5)은 `_create_quest_system()` 한 곳에서
   새 dispatcher 에 직접 등록하는 방식으로 계획한다. STEP 3 에서는 격리 fixture 만 연결한다. (3-4)
7. **퀘스트 지급 flag 의 복제 검증.** `SharedProgressionSnapshot._known_flags()` 가 퀘스트를 flag 출처로
   인정하지 않는다. 퀘스트 해금 flag 를 운영에 켜기 전(STEP 5)에 출처 목록에 추가해야 한다. (3-2 에서 기록)
8. **테스트 콘텐츠 격리.** ContentRegistry 에 임시 등록 API 가 없고 기존 테스트는 `_definitions[...]`
   를 직접 쓴다. 신규 테스트는 overlay registry fixture 를 주입한다. (3-1)
