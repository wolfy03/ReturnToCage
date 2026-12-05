# STEP 3-4 결과 — 파생 사건과 STEP 2.1 dispatch 통합, 성능

작성 2026-12-05 KST. 지시문: [step3-4_derived_events_and_dispatch.md](step3-4_derived_events_and_dispatch.md).

## 1. 기준

| 항목 | 값 |
|---|---|
| 시작 | `63e2c39` (3-3 결과 기록) |
| 코드 커밋 | `07c1587` 파생 사실·dispatch 단계 → `a563d11` 업적 후보 조회 성능 → `a07a039` 통합 테스트·벤치마크 |
| 저장 / 통신 | Save v5, Protocol v20 (변경 없음) |

처음에 4개로 나눈 커밋 중 dispatcher 커밋이 다음 커밋의 `QuestSystem.take_derived_events()` 를 호출해 단독으로 컴파일되지 않았다.
push 전에 soft reset 으로 풀어 위 3개로 다시 묶었다(각 커밋이 단독 컴파일).

## 2. dispatch 계약 확장 (원본 TASK M-1, M-2)

실제 계약을 먼저 확인했다: `submit()` 루프는 APPLYING(QuestSystem → 상태 소비자) → PUBLISHING(퀘스트 게시) → OBSERVING,
소비자 등록은 IDLE 에서만, `GameSession.register_gameplay_state_consumer()` 는 권위가 열려 있을 때만 등록한다. 이 구조를 바꾸지 않고
다음만 더했다.

- `register_state_consumer(apply, publish := Callable())`: `apply` 의 반환값을 같은 사건의 PUBLISHING 에서 `publish` 가 받는다
  (퀘스트 게시 직후). 기존 단일 Callable 등록은 그대로 동작한다(STEP 2.1 거래 테스트 32개 무수정 통과).
- `unregister_state_consumer(apply)`, `state_consumer_count()`: 사건 사이(IDLE)에서만 해제된다.
- 소비자·게시자 목록은 사건을 꺼낼 때 스냅샷한다(등록이 IDLE 에서만 가능하므로 기존과 동치).
- `peak_pending`: 측정용 최대 대기 깊이.
- AchievementSystem 은 `apply_gameplay_event` / `publish_changes` 쌍으로 등록한다. APPLYING 에서는 신호를 내지 않는다.

## 3. 파생 사실 (원본 TASK K)

| 사실 | 만드는 곳·조건 | 범위 |
|---|---|---|
| `COMPLETE_QUEST` | `QuestSystem.apply_gameplay_event()` 의 완료 전이(회차당 1회 → owner-domain + quest + run 당 1건). 수령 시점과 분리 | PERSONAL: owner(=기여자) 의 개인 도메인만. 공유: 공유 사실 1건, actor = 마지막 목표를 채운 플레이어(개인 통계는 그 사람만), ownerless 이면 actor 없음 → 개인 통계 없음. 수령자에게 옮기지 않는다 |
| `DEFEAT_BOSS` | 기여자가 있는 `KILL_ENEMY` 이고 대상 `EnemyDefinition.is_boss` | 처치 사실 1건 + 보스 사실 1건. 일반 적 0건, 환경 사망 0건(facade 에서 KILL 자체가 거절) |

- **경로**: QuestSystem 은 `GameSession.report_gameplay_event()` 를 다시 부르지 않는다. 적용 중 `_derived` 에 모으고, dispatcher 가 그
  사건의 상태 소비자까지 끝난 뒤 `take_derived_events()` 로 받아 같은 FIFO 뒤에 넣는다. 재귀 적용 없음.
- **문맥**: 기존 4필드(type, actor, target, amount)만으로는 공유/개인 완료와 회차를 구별할 수 없어 `GameplayEvent` 에 런타임 전용
  `domain_scope`, `domain_owner`, `run_id`, `derived`, `origin_source_id` 를 더했다. 전달 사본도 복사한다. Save·RPC 에는 없다.
- `GameplayEvent.derived_from()` 은 원본의 기여자·세션 세대·attachment·world revision 을 물려받고 자기 source 를 가진다. 같은 원본을 다시
  제출하면 원본이 거절되므로 파생도 다시 생기지 않고, 파생 사본을 다시 제출해도 거절된다(테스트).
- **운영 격리**: 파생은 `extended_rules` 에서만 만든다. 운영 GameSession(legacy, 소비자 0)에서는 생기지 않는다(테스트).
- COMPLETE_QUEST 는 3-1 allowlist 로 퀘스트 목표가 될 수 없어 다른 퀘스트를 진행시키거나 재완료시키지 않는다.

## 4. 거래 검증 (원본 TASK M-3) — `tests/integration/test_quest_achievement_dispatch.gd`

오프라인 GameSession 의 실제 dispatcher 에서 QuestSystem 만 extended 로 바꾸고 도전과제 소비자를 테스트가 등록했다. 각 사례는
`start_new_game()` 으로 legacy 규칙·소비자 0 상태로 돌아간다.

| 검증 | 결과 |
|---|---|
| 마지막 원본 처리 중(pending 0) export 차단 | APPLYING 에서 `export_persistent_state()` 빈 값 |
| 퀘스트만 반영된 중간 시점 | 앞 소비자: 퀘스트 completed, 업적 통계 0, `can_read_committed` false |
| 두 상태 모두 반영된 경계 | 뒤 소비자에서 통계 1; 마지막 관찰자에서 pending 0·committed true, `can_save` 는 v5 업적 경계 사유만 |
| 파생 사실 대기 중 | PUBLISHING·OBSERVING 에서 pending true, 저장 거절 |
| 한 사건이 복수 퀘스트·업적 완료 | 시나리오 9: 사실 2건, 통계 1/1/전체 2 |
| 보상 가방 콜백 재진입 | PUBLISHING 중 수령 → 가방 신호 안의 재요청 거절, 지급 1회, 사건 0 |
| 등록 변경 | 처리 중 등록·해제 거절, 사건 사이 해제·재등록 정상 |
| 세션 교체 | 처리 중 `start_new_game`/`can_load` 거절; 새 게임 후 소비자 0, 이전 세대 사건·이전 기록 미반영 |
| 재제출·무변경 revision·FIFO | 원본·사본 재제출 거절, 포화 사건의 업적·퀘스트 신호 0, 원본 → 파생 → 관찰자 재진입 순서 |
| 시나리오 5 통합 | 수락 전 7처치 → 수락 → 3처치: 퀘스트 3, 통계 10, 10처치 업적 |

## 5. 성능 (원본 TASK Q)

`--event-benchmark-only`. Windows 11, Ryzen 7 5800H, Godot headless. 각 값은 한 번 실행의 elapsed 이며 분포 추정이 아니다.
로그 `validation/quest-step3-4/benchmark.log`(최적화 전), `benchmark-optimized.log`(후).

**STEP 2.1 기준선 재측정**(같은 벤치마크, 같은 PC, 이번 세션): 1,024건 observer 1/4 = 33.6 / 46.6 ms, 10,000건 = 336 / 437 ms,
burst 10,000건 peak 9,999·종료 후 pending 0. STEP 2.1 보고서의 같은 행(27.5 / 38.4 ms, 269 / 353 ms)보다 15~25% 느리다 —
코드 경로는 같으므로 측정 시점의 PC 상태 차이로 보고, 아래 업적 수치는 이번 세션 기준선과 비교한다.

**업적 소비자**(격리 dispatcher, 업적 N 개가 모두 `KILL_ENEMY(sewer_beetle)` 한 키에 걸린 최악의 fan-out):

| 업적 / 소유자 / 사건 | 모드 | 최적화 전 µs/사건 | 최적화 후 µs/사건 | 확인한 후보 | 신규 달성 |
|---|---|---:|---:|---:|---:|
| 1 / 1·2·4 / 1,024 | 관련 | 33.8 / 33.3 / 34.6 | 32.3 / 31.8 / 31.8 | 1,024 | 1 / 2 / 4 |
| 50 / 1·2·4 / 1,024 | 관련 | 100.5 / 104.4 / 110.9 | 54.4 / 55.2 / 58.1 | 51,200 | 50 / 100 / 200 |
| 100 / 1·2·4 / 1,024 | 관련 | 206.4 / 232.6 / 241.2 | 78.3 / 83.9 / 95.9 | 102,400 | 100 / 200 / 400 |
| 500 / 1·2·4 / 1,024 | 관련 | 2,670 / 2,882 / 3,150 | 375 / 511 / 655 | 512,000 | 500 / 1,000 / 1,024 |
| 100 / 4 / 10,000 | 관련 | 201.9 | 78.5 | 1,000,000 | 400 |
| 500 / 4 / 10,000 | 관련 | 2,490 (총 24.9 s) | 303.8 (총 3.04 s) | 5,000,000 | 2,000 |
| 500 / 4 / 1,024 | 무관(water_drop) | 29.7 | 28.9 | 0 | 0 |
| 500 / 4 / 1,024 | 포화 통계 | 28.0 | 25.3 | 0 | 0 (revision·신호 0) |
| 500 / 4 / 1,024 | 이미 전부 달성 | — | 249.7 | 512,000 | 0 (통계 revision 1,024) |

- **발견한 결함과 수정**: 후보 중복 제거가 `Array.has`(키당 업적 수의 제곱)였고, 평가마다 조건 key 문자열을 다시 만들었다.
  Dictionary 중복 제거와 인덱스 생성 시 key 캐시로 500개 기준 7배 빨라졌다(`a563d11`).
- **남은 비용**: 이미 달성한 업적도 같은 키의 후보로 남아 매 사건 O(키당 업적 수)다(500개 전부 달성 시 250 µs). 실제 콘텐츠는 키당
  업적이 수 개 수준이라 지시문의 "작은 규모에 맞는 단순한 구조" 범위로 판단해 더 줄이지 않았다. 소유자별 미달성 목록이 필요해지면
  그때 도입한다.
- 파생 사실 큐 최대 깊이: 업적 경로 1(파생 없음), 통합 테스트에서 원본+파생+재진입 동시 2 이상. 모든 측정 종료 후 pending 0,
  표본 이벤트 WeakRef 해제(업적 측정 17행 모두 assert), 새 게임 65회 전후 객체 2,201 → 2,199·Resource 516 → 516
  (`EVENT BENCH reset_count` 행). 통합 테스트 첫 실행에서 람다가 자기를 연결한 객체를 붙잡는 순환으로 객체 22개·Resource 10개가
  종료 시 남았고, 연결 해제로 고쳤다(Project Check 는 이를 실패로 본다).
- 임의 상한으로 사건을 버리지 않는다. 무한 연쇄는 콘텐츠 그래프(3-1)와 COMPLETE_QUEST 목표 금지로 막는다.

## 6. STEP 5 운영 연결 계획

- AchievementSystem 은 `GameSession._create_quest_system()`(서비스 구성 함수로 넓힐 수 있음)에서 QuestSystem 과 함께 만들고,
  **새 dispatcher 에 직접** `register_state_consumer(apply, publish)` 한다. 이 함수는 `_ready` 를 뺀 모든 세션 설치 경로에서
  `_clear_player_state_registry()`(dispatcher 교체) 직후에 불리므로 세대마다 정확히 한 번 연결된다.
- 이 방식은 `GameSession.register_gameplay_state_consumer()` 의 권위 가드 때문에 Host Saved Game 복원 중(`HOSTING_RESTORING`) 등록이
  실패하는 문제를 피한다. STEP 2.1 보고서 I 절의 "`hosting_started` 에서 따로 등록" 안은 등록 진입점이 둘로 나뉘므로 채택하지 않는다.
- 그 시점에 QuestSystem 규칙을 extended 로 바꾸고(Save v6·Protocol v21 전제), 파생 사실과 업적 기록의 복제·저장을 함께 켠다.

## 7. 검증 결과

로그: `D:/Godot_Project/ReturnToCage/validation/quest-step3-4/summary.txt` (대상 `a07a039`). 공식
`4.7.2.stable.official.ed1daf0bf`, Windows 11, 하네스 순차 실행. 모든 항목 최초 실행에서 exit 0.

| 검증 | 결과 |
|---|---|
| Content validation | PASS, 37 resources |
| 전체 Project Check | PASS, Test Runner **7,735** assertions (3-3 의 7,684 + 신규 51), restart 1/25 |
| `--quest-dispatch-only` / `--achievement-only` / `--quest-domain-only` / `--quest-content-only` | 51 / 76 / 150 / 204 |
| `--quest-events-only` / `--event-transactions-only` / `--quest-journey-only` | 30 / 32 / 68 (이전과 동일) |
| `--event-benchmark-only` (선택 실행) | 101 assertions, 5 절 |
| Python `tools/tests` | 62 tests OK |
| ENet local 2·3·4, world_runtime 2·3, forest 2·3, worlds 2·3 | PASS |
| ENet authority 2 / **authority 3 × 10** | PASS / **10/10 PASS** (3-3 에서 관측한 간헐 실패 미재현 — 해결로 기록하지 않음) |
| ENet restart 2 valid · 2 invalid · 3 valid | PASS |

원격 CI: [47490345390](https://github.com/wolfy03/ReturnToCage/actions/runs/47490345390) Godot validation(`43ab3de`) **success**,
attempt 1, 7 job(headless, windows-build, windows-editor-e2e, windows-exe-content-enet, windows-exe-lifecycle-headless/rendered,
windows-demo). Python 편집기 workflow 는 경로 조건에 걸리지 않아 실행되지 않았다.

판정: **PASS**. 3-5(이관 준비·최종 회귀·통합 보고서) 진행 가능.
