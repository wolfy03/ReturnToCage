# STEP 5-4 보고서 — 원격 의도

작성 2026-12-09 KST. 지시문 [초안](../quest_achievement_step5_instructions.md) 6절. Protocol **v21**(5-3 과 같은 릴리스 경계, VERSION 재상향 없음), Save v6 그대로.

## 1. 변경

| 항목 | 구현 |
|---|---|
| intent DTO (신규) | `QuestIntentCommand` = `{action, target_id, expected_run, sequence, world_id, world_revision}` 6필드뿐. 동작 TALK·ACCEPT·REPORT·CLAIM·CLAIM_ACHIEVEMENT. ACCEPT 는 요청자가 본 이전 회차(처음이면 0), REPORT·CLAIM 은 현재 회차, TALK·CLAIM_ACHIEVEMENT 는 0. 형식·타입·ID(snake_case, world 만 `:` 허용)·범위가 다르면 정규화 없이 거절. 잘못된 payload 도 쓸 수 있는 sequence 는 노출해 소비되게 한다 |
| 단일 검증 경로 | `QuestReplicationService.execute_intent(peer, payload)` — 원격(`_request_intent`, any_peer reliable)·호스트 플레이어·오프라인 공통. 순서: 전송자/attachment → **sequence 소비** → payload → world/revision(+ready) → 살아 있는 권위 actor(사망·HURT·DODGE 거절) → 주민 거리·승인된 대화 → 규칙 |
| 대화 | 승인된 TALK 1회 = 대화 1개 = `TALK_TO_NPC` 1회(`GameSession.report_npc_conversation`). 대화는 peer 별 런타임 값(npc·player·world·revision·attachment)이며 같은 attachment·world·revision 에서 주민이 닿는 동안만 `QuestInteractionContext` 가 된다. 대화 안의 수락·보고·수령은 talk 를 다시 내지 않고, 새 TALK 는 새 대화로 다시 센다 |
| 거리 | 서버 world scene(멀티는 server runtime, 오프라인은 로컬 world)의 주민 `InteractionTarget.is_in_range` — 서버 transform 만 사용 |
| 규칙 적용 | `GameSession` 의 알림 없는 명령 `start_quest_command`·`report_quest_command`·`claim_quest_reward_command`(명시적 expected run)·`claim_achievement_reward_command`. 콘텐츠 자격·현재 상태·expected run 은 `QuestSystem`/`AchievementSystem` 이 판단 |
| 업적 보상 재시도 | CLAIM_ACHIEVEMENT. owner = 요청자이므로 다른 owner 요청은 표현 불가. 모르는 업적·미해금·보상 없음·이미 지급·가방 부족은 `AchievementSystem.claim_reward` 가 거절(가방 부족은 PENDING 유지) |
| 통지 | 결과마다 `GameplayNotificationService.notify_player` 한 번(로컬 HUD 또는 owner peer). 별도 결과 RPC 없음. 5-3 의 run 없는 `_request_reward`/`_receive_reward_result` 제거 |
| Milo | `settlement.gd` 의 상호작용이 `request_npc_conversation(&"milo", &"sewer_supplies")` — TALK 후 요청자 자신의 상태(client 는 mirror)에서 `next_quest_step()` 이 고른 한 단계(수락/보고/수령). server runtime 의 Milo 는 거리 검사용(runtime actor 는 로컬 입력이 없다) |

## 2. 테스트

| 테스트 | 내용 |
|---|---|
| `test_quest_intents` (신규, `--quest-intents-only`) | payload 거절표 16, 잘못된 payload 의 sequence 소비, 알 수 없는 peer, 대화 없는 수락, 먼 주민, 주민 아닌 대상, 다른 world·revision, HURT·DODGE·사망, 지연된 expected run, 중복 sequence, 미완료 보고·보고 전 수령·다음 회차 보고, 멀어진 대화, 수령 1회, 업적 보상(모름·지급 1회·재수령 거절), 대화 1회 = talk 1, 요청자 흐름(`request_npc_conversation`·`next_quest_step` 수락→보고→수령). 거절은 퀘스트·가방·사건 불변 |
| `test_offline_quest_journey` | 실제 boot 의 Milo 상호작용으로 시작·수령. 첫 대화 talk 1, 수령 후 두 번의 대화는 talk 2 와 그 외 사건 0(이전 단언 "사건 0" 은 대화 사실이 생겨 의도적으로 변경) |
| ENet authority probe | `QUEST INTENTS PASS`: 먼 대화(talk·수락 거절), 3인에서 대화 없는 C 의 수락 거절, HURT 중 대화 거절, 승인된 대화 → talk 1·수락·요청자 mirror run 1, 재전송 sequence·이전 world revision·잘못된 동작이 각각 거절되고 상태 불변 — 실제 ENet sender 경계 |

## 3. 검증

로그: `D:/Godot_Project/ReturnToCage/validation/quest-step5-4/`.

| 항목 | 결과 |
|---|---|
| Project Check | PASS: content 37, Test Runner **8,595**(5-3 8,536 + 59), restart 1/25 |
| 집중 옵션 | quest-intents 58, protocol-v21 80, quest-journey 69, save-v6 453, achievement 89 외 shipped-activation·event-producers·save-windows·quest-domain·quest-content·quest-events·event-transactions·quest-dispatch·event-benchmark 모두 PASS(achievement·quest-journey 는 4절의 종료 crash) |
| Python `tools/tests` | OK |
| ENet | **authority 2·3 각 ×3 — 6/6 `QUEST INTENTS PASS`**, local 2·3·4, restart 2 valid·invalid, worlds 2·3, world_runtime 2·3, forest 2·3, disconnect `--ipv6 require`, roster 2·3, session lifecycle headless — exit 0. restart 3 valid·protocol 2 는 4절 |

## 4. 최초 실패

| 실패 | 분류 | 처리 |
|---|---|---|
| 개발 중 `test_offline_quest_journey`: "두 번의 수령 요청은 사건 0" 이 9 ≠ 7 | 의도된 동작 변경 — Milo 대화마다 TALK_TO_NPC 1 | 단언을 "talk 2, 그 외 0" 으로 갱신하고 첫 대화 talk 1 단언 추가 |
| 개발 중 `test_quest_intents` 요청자 흐름 5건: `stale sequence` | 테스트 결함 — 테스트가 직접 보낸 sequence(1000+)가 서비스 자체 카운터보다 커서 서비스 요청이 정상적으로 역행 거절됨 | 요청자 흐름 전에 서비스 카운터를 이어 받게 함(거절 자체는 올바른 동작) |
| 회귀 묶음 achievement·quest-journey `rc=139` | `TEST PASS` 뒤 종료 segfault — KNOWN_ENGINE_CRASH | 빈도 비교(아래) |
| 회귀 묶음 restart 3 valid: seed-client-B 가 `SEED COMPLETE` 뒤 `0xC0000005` | KNOWN_ENGINE_CRASH, 하네스 FAIL | 빈도 비교 |
| 회귀 묶음 protocol 2: client 가 `PROBE PASS protocol-mismatch client` 뒤 `0xC0000005` | KNOWN_ENGINE_CRASH, 하네스 FAIL | 빈도 비교 |

빈도 비교(`crash-compare/`, 기준 `bb3922f` 와 교대 실행): achievement 기준 0/6·현재 1/6, quest-journey 0/6·0/6, protocol 2 기준 2/6·현재 1/6, restart 3 valid 기준 3/16·현재 5/16. 모두 같은 형태(성공 marker 뒤 또는 종료·정리 단계의 0xC0000005)이고 5-3 비교(restart 2 invalid 기준 4/8·현재 1/8)와 함께 보면 차이는 표본 변동 범위다. 5-4 는 종료 경로를 바꾸지 않았다(새 신호 연결 1개는 `_exit_tree` 에서 해제). 재실행 성공을 수정으로 기록하지 않는다.

## 5. 판정

5-4 PASS_WITH_KNOWN_ENGINE_ISSUES. 다음은 5-5 최종 검증(Windows 실제 창의 상대 개인 정보·toast 부재, 4인 동시 진행, 통합 보고서).

## 6. 원격 CI (`a92c35f`, run 48299881444)

| 시도 | 결과 |
|---|---|
| 1 | 전체 성공: headless, windows-build, windows-editor-e2e, exe-lifecycle-headless, exe-lifecycle-rendered, exe-content-enet, windows-demo. Python Monster Editor 는 경로 해당 없음 |
