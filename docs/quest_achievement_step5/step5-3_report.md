# STEP 5-3 보고서 — Protocol v21

작성 2026-12-09 KST. 지시문 [초안](../quest_achievement_step5_instructions.md) 5절. **`NetworkProtocol.VERSION = 21`**, Save v6 그대로.

## 1. 변경

| 항목 | 구현 |
|---|---|
| 퀘스트 DTO | `QuestStateSnapshot` = `{quest_id, scope, owner_player_id, revision, record}`. `record` 는 Save v6 퀘스트 레코드(`QuestSaveCodec.to_v6`: run_id·completion_count·claimed_count·completed·reported·reward_claimed·`progress_by_objective_id`). validator 는 v6 reader 와 같은 구조 규칙(`QuestSaveCodec.structure_error`, 공개로 전환) + 목표 키가 현재 정의와 정확히 같음 + 재구성한 상태의 `invariant_errors()` 가 비어 있음. PERSONAL 은 수신자 본인만, shared 는 owner 없음 |
| 퀘스트 mirror | `QuestState.apply_record()` 로 제자리 갱신(객체 교체 없음, 다음 회차도 같은 객체) |
| 업적 DTO (신규) | `AchievementStateSnapshot` = `{owner_player_id, revision, record}`, 엄격한 `AchievementSaveCodec.read_v6` 로 검증. 기록이 아직 없는 owner 는 빈 record |
| 업적 mirror | 본인 `player_id` 만, owner 별 revision 이 더 새로울 때만(`ProgressionState.accept_achievement_revision`), `AchievementState.mirror_values()` 로 값만 교체. `GameSession.achievement_state_changed` 신호 |
| 송신 | `QuestReplicationService` 하나. 업적 live 갱신은 owner 의 ready peer 에게만(`rpc_id`). shared payload·handshake·roster 에는 사적 기록 없음 |
| ready 기준선 배치 | peer 가 world-ready 가 되면 `begin(batch, session_id)` → 공유+본인 퀘스트 → 본인 업적 → `end(batch, quest_count)`. 판단은 RefCounted `QuestBaselineBatch`: 0건도 완료(미수신과 구분), 끝이 없거나 개수가 다르면 미완료, 다른 세션 begin 무시, 같은 연결 세대의 같거나 낮은 batch 무시, 새 연결 세대(`NetworkManager._transport_generation`)는 처음부터. 완료 시 batch 에 없던 퀘스트 mirror 를 버림(`GameSession.retain_quest_mirrors`) |
| Host 경계 | STEP 4 의 `SaveManager.host_compatibility_error()`·`SessionSnapshot.protocol_v20_blockers()`·AppRoot 검사 제거. v21 은 v6 의 모든 활성 퀘스트 상태를 싣으므로 "v21 로 표현 가능" 경계는 항상 참이다. 보존 기록(`archived_quests`)은 여전히 wire 에 없음 |
| 버전 | `NetworkProtocol.VERSION = 21`. release 도구(`build_windows_demo.py`, export·lifecycle·roster·disconnect 하네스, `tools/tests`) 의 `(21, 6, 1)`. Python Monster Editor contract(`EXPECTED_NETWORK_PROTOCOL`, fixture) 21 |

## 2. 테스트

| 테스트 | 내용 |
|---|---|
| `test_protocol_v21_snapshots` (신규, `--protocol-v21-only`) | 업적 snapshot 왕복·빈 기록, 거절표(다른 owner, 빈 owner, 음수·문자열 revision, 추가 필드, record 누락, 중복 통계, 사실 없는 통계, 알 수 없는 원인), owner 별 revision 역행·중복, 업적·퀘스트 mirror 제자리 갱신, 기준선 배치 12 단언 |
| `test_multiplayer_quest_scope` | v21 record 패치 거절표(명시적 새 회차 base 위), 이후 회차 수용 |
| `test_quest_production_isolation` | v21 snapshot 이 보고 대기와 회차 이력을 그대로 왕복 |
| `test_save_v6_recovery` | 회차 이력 save 를 Host Saved Game 으로 호스팅(두 번째 호스트는 새 AppRoot), serving host 의 Load 는 여전히 거절 |
| 버전 단언 | inventory persistence·slots, network input validation, player animation, v6 migration fixtures |
| ENet local probe | client 의 `baseline_complete`, 처치한 플레이어 **자신의** mirror 에 kill 통계, 다른 플레이어 업적 기록 부재 |
| ENet restart probe | Save v6·호스트 재시작 뒤 seed 한 kill 통계가 본인 mirror 에 복원, 어떤 client 에도 남의 업적 기록 없음 |
| protocol probe | `VERSION - 1`(v20) client 가 handshake 에서 거절 |

## 3. 검증

로그: `D:/Godot_Project/ReturnToCage/validation/quest-step5-3/`.

| 항목 | 결과 |
|---|---|
| Project Check | PASS: content 37, Test Runner **8,536**(5-2 8,499), restart 1/25 |
| 집중 옵션 | protocol-v21 80, shipped-activation·event-producers·quest-content·quest-events·event-transactions·quest-dispatch·achievement·quest-journey·event-benchmark 모두 PASS. save-v6 453(−2)·save-windows 877(−2)·quest-domain 153(−1): 제거된 v20 Host 경계 단언이 빠진 만큼 |
| Python `tools/tests` | OK |
| Python Monster Editor | contract 단위 테스트 76 PASS, 실제 Godot contract(`check_godot_contract.py`) FAIL 0 — "network protocol version" 21 |
| ENet | local 2·4, restart 2 valid·invalid·3 valid, protocol 2(v20 거절), worlds 2·3, world_runtime 2·3, forest 2·3, authority 2·3 각 ×3, disconnect `--ipv6 require`, roster 2·3, session lifecycle headless — exit 0. local 3: 회귀 묶음 FAIL(4절) + 재실행 3/3 PASS |

`summary.txt` 3–4행(`enet-local-4`, `enet-restart-2-valid`)은 중단한 이전 실행(4절)이 같은 파일에 덧붙인 것이다. 이번 실행의 값은 22–23행이다.

## 4. 최초 실패

| 실패 | 분류 | 처리 |
|---|---|---|
| 초기 restart 2 invalid 3회 중 2회: seed-host / seed-client-B 가 `SEED SAVED`·`SEED COMPLETE` marker 뒤 `0xC0000005` | KNOWN_ENGINE_CRASH(marker 뒤), 하네스 FAIL | 빈도 비교(같은 invalid 시나리오 교대 8회, `restart-compare/summary.txt`): 기준 `e1e5399` **4/8**, 현재 **1/8** — 회귀 아님. 회귀 묶음에서는 PASS |
| 첫 회귀 묶음 중단 | 진행 중에 `QuestBaselineBatch` 를 추가(코드 변경)해 결과가 무효 | 중단·class cache import 후 처음부터 다시 실행. 무효 묶음 기록: `summary-aborted-midrun-edit.txt`. 그 안의 quest-journey `rc=139`(`TEST PASS: 68` 뒤 종료 시 segfault)와 python-tools-tests 의 `git` `0xC0000142`(프로세스 정리 시점의 생성 실패, `python-tools-tests-aborted.log`)는 다시 실행한 묶음에서 PASS. 중단 시 남은 이전 스크립트 트리는 직접 종료 |
| 회귀 묶음 local 3: client-2 가 마지막 `PROBE CLIENT SESSION END OK` 뒤 `0xC0000005`(`enet-local-3-first.log`) | KNOWN_ENGINE_CRASH, 하네스 FAIL | 재실행 3/3 PASS. 재실행 성공을 수정으로 기록하지 않는다 |

## 5. 판정

5-3 PASS_WITH_KNOWN_ENGINE_ISSUES. VERSION 은 5-3 에서 21 로 한 번 올렸고, 5-4 의 원격 의도 RPC 는 master 병합 전 같은 v21 경계 안에 들어간다(지시문 2절: 5-3·5-4 한 릴리스 경계). Windows 실제 창 확인(상대 개인 정보 부재)과 4인 동시 진행 단언은 5-5 최종 검증 범위로 둔다.

## 6. 원격 CI (`9d6dbb4`)

| workflow | 시도 | 결과 |
|---|---|---|
| Godot validation (run 48090255320) | 1 | 전체 성공: headless, windows-build, windows-editor-e2e, exe-lifecycle-headless, exe-lifecycle-rendered, exe-content-enet, windows-demo |
| Python Monster Editor (run 48090255219) | 1 | 전체 성공: core(windows·ubuntu), gui-windows, godot-contract(protocol 21) |
