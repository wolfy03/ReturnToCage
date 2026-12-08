# STEP 5-2 보고서 — 배포 세션 활성화

작성 2026-12-08 KST. 지시문 [초안](../quest_achievement_step5_instructions.md) 4절. Protocol v20·Save v6 그대로.

## 1. 변경

| 항목 | 구현 |
|---|---|
| 확장 규칙 | `GameSession._create_quest_system()` 이 `QuestSystem(extended_rules = true)`. legacy 보호는 배포 세션에서 풀리고 v6 의 2회차·보고 대기 상태가 재개된다 |
| 업적 소비자 | 같은 함수가 세대마다 `AchievementSystem` 하나를 현재 dispatcher 에 **직접** 등록(`_install_achievement_system`). 권위 없는 HOSTING_RESTORING 중에도 등록되고, 같은 dispatcher 의 이전 인스턴스는 먼저 해제. `get_achievement_system()` |
| AUTO 평가 | `start_new_game()`(로컬 플레이어)과 `attach_player()` 에서 이 저장 세계의 **첫** 개인 상태가 생길 때만. load·재접속·재 attach·backup 복구는 평가하지 않음. 업적 재평가도 load 에서 하지 않음 |
| 현재 회차 수령 | facade `claim_quest_reward` 는 회차 없는 호출자(Milo 콜백, v20 수령 요청)에 현재 회차를 expected run 으로 넘긴다. 명시적 값은 5-4 |
| 해금 flag 출처 | `SharedProgressionSnapshot._known_flags()` 가 `QuestDefinition.unlock_flags` 를 안다 |

배포 콘텐츠 `sewer_supplies`(명시 시작, 보고 없음, 비반복)는 v20 으로 표현 가능한 상태만 만든다. 업적은 5-3 전까지 호스트와 그 Save v6 에만 있다.

## 2. 테스트 변경 (의도된 동작 변경)

| 테스트 | 변경 |
|---|---|
| `test_shipped_activation` (신규, 27) | 세대마다 소비자 1개(새 게임·같은 dispatcher 재구성·load·Host 복원), AUTO 지점, load·재 attach 무시작, live 달성, load 무재평가 |
| `test_quest_production_isolation` | STEP 3 의 "배포 = legacy" 대신 배포 확장 규칙: NPC 시작 거절, 보고 전 수령 거절, 해금 flag, 회차 이력, v20 snapshot·Host 경계 거절 |
| `test_achievement_system` 배포 경로 | "기록 없음" 대신 배포 소비자의 기록·소유·v6 저장·v5 flat 거절·새 게임 초기화 |
| `test_save_v6` legacy 보호 | legacy `QuestSystem` 을 직접 만들어 보호를 확인하고, 배포 확장 규칙이 같은 상태를 정상 재개(3회차 완료·누계 유지, 보고 후 수령 1회)함을 확인 |
| `test_quest_achievement_dispatch` | 자체 업적 시스템 등록 전 배포 소비자 해제(한 사실에 쓰는 주체 1개). "새 게임은 소비자 0" → "배포 소비자 1", "배포 경로 파생 없음" → "COMPLETE_QUEST 1회 파생·기록" |
| `test_gameplay_event_transactions`, `test_quest_event_contract` | 확장 규칙이 파생하는 COMPLETE_QUEST 를 원본과 분리해 1회 단언. 원본 관찰 시점에 파생 사실이 대기 중이므로 저장은 기다림(STEP 3-4 계약) |
| `test_reward_save_boundary` | 저장 관찰자의 상태 확인을 v5 flat 대신 v6 영속 export 로 |
| **전후 비교의 무력화 방지** | `export_state()`(v5 flat)는 업적 기록이 생기면 빈 값을 내므로, 그 전후 비교는 `{} == {}` 로 조용히 통과하게 된다. `test_session_stability`, `stability_tests`(3곳), `test_runner`(2곳), `test_save_migration` 의 전후 비교를 `export_persistent_state()` 로 바꿔 업적까지 포함해 실제로 비교한다 |

## 3. 검증

로그: `D:/Godot_Project/ReturnToCage/validation/quest-step5-2/`.

| 항목 | 결과 |
|---|---|
| Project Check | 최종 PASS: content 37, Test Runner **8,499**(5-1 8,461 + 38), restart 1/25 (`project-check-rerun2.log`). 최초 실패 2건은 4절 |
| 집중 옵션 | shipped-activation 27, event-producers 38, save-v6 455, save-windows 879, quest-domain 154, quest-content 215, quest-events 31, event-transactions 33, quest-dispatch 101, achievement 89, quest-journey 68, event-benchmark 101 |
| Python `tools/tests` | OK |
| ENet | local 2·3·4, restart 2 valid·invalid·3 valid, protocol 2, worlds 2·3, world_runtime 2·3, forest 2·3, authority 3 ×3, disconnect `--ipv6 require`, roster 2·3, session lifecycle headless — exit 0. authority 2: 회귀 묶음 2/3(4절) + 재실행 3/3 |

## 4. 최초 실패

| 실패 | 분류 | 처리 |
|---|---|---|
| 첫 전체 실행 25건 | 의도된 동작 변경(2절의 테스트) | 테스트를 새 계약으로 갱신 |
| Project Check: `test_reward_save_boundary.gd:47` 스크립트 오류 — 저장 관찰자가 v5 flat export 를 읽는데 업적 기록 때문에 빈 값 | 테스트가 v5 flat 에 의존 | v6 영속 export 로. 같은 원인으로 전후 비교가 무력화되는 테스트 6곳을 함께 수정(2절) |
| Project Check 부트 smoke `--quit-after 60` 이 `0xC0000005`(성공 marker 없음) | UNKNOWN_NATIVE_CRASH 분류. 빈도 비교: STEP 4 이전 `3482a2e` 2/80, HEAD 1/80 — 코드 차이 없음(`boot-compare/summary.txt`) | 재실행 PASS |
| 회귀 묶음 authority 2 run2: 호스트가 `WORLD RUNTIME PROBE PASS players=2` 뒤 `0xC0000005`, client-1 은 그 여파로 timeout | 호스트 KNOWN_ENGINE_CRASH, 하네스 FAIL | 재실행 3/3 PASS |

## 5. 판정

5-2 PASS_WITH_KNOWN_ENGINE_ISSUES. 다음은 5-3(Protocol v21).

## 6. 원격 CI (`e1e5399`, run 48082782364)

| 시도 | 결과 |
|---|---|
| 1 | headless·windows-build·editor-e2e·exe-lifecycle-headless·exe-lifecycle-rendered 성공. **windows-exe-content-enet 실패**: `Content parity and Editor/EXE ENet, rendered` 단계의 `editor-exe-host exit=3221225477`(0xC0000005). windows-demo 는 "모든 검증 통과" 게이트 단계에서 그 실패를 이어받아 실패 |
| 2 (실패 job 재실행) | 전체 성공 |

최초 실패를 보존한다: content-enet 의 editor 호스트 0xC0000005 는 STEP 4 부터 기록된 known engine crash 와 같은 형태이고 코드 변경 없이 재실행이 통과했다. 재실행 성공을 수정으로 기록하지 않는다.
