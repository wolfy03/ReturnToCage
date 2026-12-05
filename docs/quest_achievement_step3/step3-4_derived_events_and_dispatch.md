# STEP 3-4 — 파생 사건(COMPLETE_QUEST·DEFEAT_BOSS)과 STEP 2.1 dispatch 통합, 성능

공통 규칙은 [README.md](README.md). 선행 조건: 3-2, 3-3 완료.

## 목표

확장 QuestSystem 과 AchievementSystem 을 STEP 2.1 `GameplayEventDispatch` 의 상태 소비자 계약 위에서
격리된 테스트 세션으로 연결하고, 파생 사실을 FIFO 로 처리하며, 거래 경계·수명주기·성능을 검증한다.
운영 세션(GameSession 기본 구성, boot 씬)에는 연결하지 않는다.

## 1. 실제 dispatch 계약 (변경 전 확인)

`core/services/gameplay_event_dispatch.gd`:

- `submit(event, quests)` 루프: `APPLYING` 에서 `quests.apply_gameplay_event()` → 등록된 상태 소비자
  (`register_state_consumer`, IDLE 에서만 등록) 호출 → `PUBLISHING` 에서 `quests.publish_event_changes()`
  → `OBSERVING` 에서 일반 구독자. 큐가 비면 `publish_after_events` 로 미뤄둔 게시를 실행.
- `GameSession.register_gameplay_state_consumer()` 는 `can_mutate_authoritative_state()` 가 true 일 때만 등록.
- `_clear_player_state_registry()` 가 dispatcher 를 새로 만들고(소비자 초기화), `_ready` 를 제외한 모든
  세션 설치 경로가 그 직후 `_create_quest_system()` 을 호출한다.

이 구조를 재설계하지 않는다. 필요한 최소 확장만 한다.

## 2. 상태 소비자 연결 (원본 TASK M-1, M-2)

- AchievementSystem 은 일반 observer 가 아니라 상태 소비자다. APPLYING 에서 canonical 갱신만 하고
  외부 signal 을 내지 않는다. 변경 게시는 PUBLISHING 에서 한다.
- 현재 상태 소비자 Callable 은 반환값·게시 단계를 갖지 않는다. 필요하면 "적용 Callable + 게시 Callable"
  쌍을 등록하는 최소 확장(예: `register_state_consumer(apply, publish := Callable())`)을 하고, 게시 Callable 은
  `quests.publish_event_changes()` 직후 같은 PUBLISHING 단계에서 호출한다. 기존 단일 Callable 등록은 그대로 동작해야 한다.
- 이번 단계의 연결: 격리 fixture 세션(테스트용 ProgressionState, overlay registry, 테스트 dispatcher 또는
  권위가 열린 오프라인 GameSession 에 테스트가 명시 등록)에서만. 테스트 종료 시 등록 해제·세션 초기화.
- STEP 5 운영 연결 계획을 보고서에 적는다: `_create_quest_system()`(이름을 서비스 구성 함수로 넓힐 수 있음)에서
  AchievementSystem 을 만들고 **새 dispatcher 에 직접 등록**한다. `register_gameplay_state_consumer()` 의 권위
  가드 때문에 Host Saved Game 복원 중(`HOSTING_RESTORING`) 등록이 실패하는 문제를, STEP 2.1 보고서 I 절의
  `hosting_started` 별도 등록안 대신 이 방식으로 해소한다는 근거 포함.

## 3. 파생 사실 (원본 TASK K)

- **경로**: `QuestSystem.apply_gameplay_event()` 가 완료 전이 목록(파생 사실)을 반환값에 포함하고,
  dispatcher 가 원본 처리의 APPLYING 이 끝난 뒤 그 사실로 만든 GameplayEvent 를 `_pending` 뒤에 넣는다.
  QuestSystem 이 `GameSession.report_gameplay_event()` 를 재호출하지 않는다(attachment/world 재검증과
  재귀를 피함). 파생 사건이 대기 중이면 기존 저장·export·교체 차단 계약이 그대로 적용된다.
- **식별자**: owner-domain + quest_id + run_id. 같은 회차 완료 사실은 한 번만 생성(완료 전이 자체가 회차당 1회).
- **문맥**: 기존 4필드(type, actor, target, amount)만으로는 공유/개인 완료와 run 을 구별할 수 없다.
  GameplayEvent 에 **런타임 전용** 필드(예: `domain_scope`, `domain_owner`, `run_id`, `derived: bool`)를
  추가한다. Save·RPC 형식에는 넣지 않는다. 기존 KILL/COLLECT 의 공유+본인 적용 규칙은 바꾸지 않는다.
- **적용 범위**:
  - 개인 완료 → 해당 owner 의 개인 도메인(그 owner 의 AchievementState)에만.
  - 공유 완료 → 공유 완료 사실 1건. 개인 통계 기여는 **마지막 목표를 충족시킨 유효 actor** 1명에게만.
    수령자에게 옮기지 않는다. ownerless 완료는 공유 사실만, 개인 통계 없음.
  - 파생 COMPLETE_QUEST 가 QuestSystem 목표를 진행시키지 않음(3-1 allowlist 로 이미 차단)을 테스트로 확인.
- **DEFEAT_BOSS**: 원본 KILL_ENEMY 적용 후, 대상 EnemyDefinition 이 보스 분류면 같은 actor 로 DEFEAT_BOSS
  파생 1건. 일반 적 0건. 같은 원본(같은 source)에서 중복 파생 금지. ownerless 환경 사망은 KILL 과 동일하게
  0건. 실제 EnemyAgent 연결은 STEP 5.
- 파생 사건은 원본의 attachment/world 문맥을 상속하며 새 source 를 갖되 원본 receipt 와 연결해
  재제출 차단 계약을 유지한다.

## 4. 거래 검증 (원본 TASK M-3)

테스트 `tests/integration/test_quest_achievement_dispatch.gd`:

- 마지막 원본 처리 중 pending=0 인데 export 차단
- 퀘스트만 반영되고 업적 미반영인 중간 시점에서 저장·export 거절
- 두 상태 모두 반영된 게시 경계에서 저장 허용(기존 안전 조건 하에서)
- 파생 사건 대기 중 저장·교체 거절
- 한 사건이 복수 퀘스트·복수 업적을 완료
- 업적·퀘스트 보상 가방 콜백 재진입(중복 지급 없음)
- 소비자 해제·재등록, 처리 중 등록 시도 거절
- 새 세션 교체 시도 거절(drain 중) / 정상 초기화 후 이전 소비자·대기 사건·이전 세대 사건 미반영
- 같은 사건 재제출 거절, 변경 없는 사건의 revision·signal 0, 전체 FIFO 순서
- 원본 시나리오 5 통합판(퀘스트 수락 전 7처치 → 수락 → 3처치: 퀘스트 3, 통계 10, 10처치 업적 달성),
  시나리오 9(개인·공유 퀘스트 동시 완료의 파생 사실과 기여 범위)

## 5. 성능·메모리 (원본 TASK Q)

`tests/unit/benchmark_gameplay_events.gd` 를 확장(선택 실행 `--event-benchmark-only` 유지).
STEP 2.1 기준선(활성 퀘스트 1, observer 1/4)을 같은 조건으로 먼저 재측정해 하드웨어 차이를 분리한다.
추가 조건: 업적 정의 1/50/100/500, owner 1/2/4, 무관 사건, 단일 정의 사건, 다중 달성 사건, 포화 통계,
이미 달성된 정의. 측정: 사건당 시간, 1,024·10,000건 총시간, 조회한 관련 정의 수, 신규 달성 수,
revision·signal 수, 파생 큐 최대 깊이, 종료 후 pending, WeakRef 해제, 새 게임 후 이전 상태 잔존 여부.
측정하지 않은 속도 목표를 통과했다고 쓰지 않는다. 정상 사건을 임의 상한으로 버리지 않는다.

## 검증 게이트

전체 Project Check, `--quest-events-only`, `--event-transactions-only`, `--quest-journey-only`(headless),
ENet `test_multiplayer_local.py` 2·3·4, `test_multiplayer_world_runtime.py` 2·3, `test_multiplayer_forest.py` 2,
`test_multiplayer_authority.py` **2·3**(3-3 에서 3인이 CI 에서만 간헐 실패했다 — 3-3 보고서 6.1), restart 2 valid
(dispatch·GameplayEvent 를 바꿨으므로). authority 3인은 최소 10회 반복해 실패율을 기록한다.

## 산출물

`docs/quest_achievement_step3/step3-4_report.md`: 파생 경로, 런타임 문맥 필드, 범위 규칙, dispatch 확장 내역,
STEP 5 운영 연결 계획, 벤치마크 표(환경 명시). `docs/architecture.md` 의 이벤트 절 갱신.

## 종료

보고 후 멈춘다.
