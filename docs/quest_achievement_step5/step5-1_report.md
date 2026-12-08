# STEP 5-1 보고서 — 실제 결과 생산자

작성 2026-12-08 KST. 지시문 [초안](../quest_achievement_step5_instructions.md) 3절. Protocol v20·Save v6 그대로.

## 1. 연결한 생산자

| 종류 | 확정 지점 | 규칙 |
|---|---|---|
| CRAFT_ITEM | `SettlementCommandService.try_craft` | 출력 item ID 별 합산 수량 1사건씩. 창고와 owner 가방을 batch 로 묶고, 사건 적용 뒤(`publish_after_gameplay_events`) 게시 |
| USE_ITEM | `GameSession.execute_use_item_command`, fallback `PlayerActor.consume_item` | 성공 1회. 두 경로는 배타적이라 이중 보고 없음. 귀환 씨앗은 성공한 귀환에서만 — 멀티 `finish_player_adventure(consume_return_item)`, 오프라인 `NetworkManager.complete_return_item` 성공 분기 |
| COMPLETE_ADVENTURE | `finish_adventure`(오프라인), `finish_player_adventure`(멀티 개별) | 정상·귀환 아이템 탈출만, 정착지 world 커밋 뒤. 오프라인은 phase 가 아직 ADVENTURE 일 때 보고(저장 불가 구간) |
| PLAYER_DEATH | `handle_player_death` | `DeathResolutionService.resolve` 직후 1회, item batch 종료는 사건 뒤. 캐시 재반환·은퇴한 생명은 도달하지 않음 |
| SURVIVE_DURATION | `GameSession._accumulate_survival`(권위 `_process`) | 원정 world·ALIVE·attach 플레이어만. `[world revision, 초]` 이월, 10초마다 정수 초 배치(프레임마다 dispatch 없음), 귀환·사망·detach 직전 flush 후 소수 버림, 다른 revision 의 이월은 폐기, 세션 교체 시 비움 |

배포 세션은 아직 legacy 퀘스트 규칙(목표 0–4 종)이고 업적 소비자가 없으므로 새 사건은 배포 플레이 결과를 바꾸지 않는다.
TALK_TO_NPC 는 5-4.

## 2. 검증

로그: `D:/Godot_Project/ReturnToCage/validation/quest-step5-1/` (`summary.txt`).

| 항목 | 결과 |
|---|---|
| `--event-producers-only` (신규) | **38** PASS — 기존 4종 성공·거절·반복·기여자 없음, CRAFT 출력별·거절 2종·가방 게시 1회, USE 성공·장비·귀환 씨앗·없음, SURVIVE 정착지 0·배치 13초·flush 3초·귀환 뒤 0, COMPLETE_ADVENTURE 1, PLAYER_DEATH 1·생존 6초 선보고·사망은 완료 아님·반복/은퇴 0 |
| ENet authority 2 ×3, 3 ×3 | PASS — 호스트가 B 의 귀환 아이템 탈출에서 `[COMPLETE_ADVENTURE sewer_region, USE_ITEM return_seed]` 를 정확히 한 번씩 관찰(probe 단언 추가) |
| Project Check | 재실행 PASS: content 37, Test Runner **8,461**(+38), restart 1/25. 첫 실행은 9절 |
| 집중 옵션 | save-v6 450, quest-events 30, event-transactions 32, quest-dispatch 100, achievement 89, event-benchmark 101 |
| Python `tools/tests` | 62 OK |
| ENet | local 2·3·4, restart 2 valid·invalid·3 valid, protocol 2, worlds 2·3, world_runtime 2·3, forest 2·3, disconnect `--ipv6 require`, roster 2·3 — 전부 exit 0 |
| session lifecycle (에디터 바이너리 headless) | PASS |
| 원격 CI [48073196256](https://github.com/wolfy03/ReturnToCage/actions/runs/48073196256) (`0dfceec`) | attempt 1 **failure**: Linux headless lifecycle A `input_authority`(STEP 3-0 부터의 기존 간헐, 3절). attempt 2 **failure**: `windows-build` `--export-release` 가 savepack `DONE` 뒤 `0xC0000005`(STEP 3·4 와 같은 종료 crash). attempt 3 **success**, 7 job 전체 |

## 3. 최초 실패

| 실패 | 분류 | 처리 |
|---|---|---|
| 생산자 테스트 첫 실행에서 모든 사건이 비어 있음 | 테스트 결함: `start_new_game()` 이 dispatcher 를 새로 만들어 구독이 사라짐 | 새 게임마다 다시 구독 |
| Project Check `--restart-write` 가 `TEST PASS: 1 assertions` 뒤 `0xC0000005` | 프로세스 KNOWN_ENGINE_CRASH, 하네스 FAIL | 재실행 PASS |
| CI attempt 1 Linux headless lifecycle `input_authority` | 기존 원인 미확정 간헐 기능 실패(저장·사건 경로 밖) | attempt 2 에서 headless success |
| CI attempt 2 `--export-release` 종료 `0xC0000005` | 성공 marker 정의 없음 → UNKNOWN_NATIVE_CRASH(STEP 3·4 와 같은 계열) | attempt 3 success |

**추세 기록.** restart write/read 의 성공 marker 뒤 종료 crash 가 STEP 4 이후 Project Check 에서 이번까지 5회다(STEP 4 보고서 7절 비교:
단독 반복 30/30, 교대 비교 기준선 0/12·HEAD 1/12). 기능 실패는 아니지만 빈도가 높아 별도 조사 대상으로 남긴다.

## 4. 판정

5-1 PASS_WITH_KNOWN_ENGINE_ISSUES. 다음은 5-2(배포 세션 활성화).
