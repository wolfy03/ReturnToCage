# STEP 5-0 보고서 — 기준선과 현황

작성 2026-12-08 KST. 지시문 [초안](../quest_achievement_step5_instructions.md) 2절 5-0.

## 1. 기준선

| 항목 | 값 |
|---|---|
| 분기 | `feature/quest-achievement-step5-results-network` ← STEP 4 HEAD `4585b2f`(최종 코드 `b09983c`) |
| master | `5a200d7` (STEP 3·4 미병합) |
| 버전 | Save v6, Protocol v20, profile 1, Godot `4.7.2.stable.official.ed1daf0bf` |
| Project Check (격리 APPDATA) | `CONTENT VALIDATION PASS (37 resources)`, Test Runner **8,423**, restart write 1 / read 25, `ALL PROJECT CHECKS PASS` (`validation/quest-step5-0/baseline-project-check.log`) |
| 원격 CI | STEP 4 최종 코드 `b09983c` 의 [47827519478](https://github.com/wolfy03/ReturnToCage/actions/runs/47827519478) 7 job success |

## 2. 12종 사건 생산자 현황

운영 코드에서 `report_gameplay_event`/`report_quest_event` 를 호출하는 곳을 전수 조사했다.

| 종류 | 현재 생산자 | STEP 5 |
|---|---|---|
| COLLECT_ITEM | `LootSpawnManager.server_try_pickup`, `GameSession.collect_adventure_loot_for_peer`(채집) | 회귀 고정(5-1) |
| KILL_ENEMY | `GameSession.record_enemy_kill(_for_world)` | 회귀 고정(5-1) |
| DISCOVER_POINT | `GameSession.discover_escape(_for_peer)` | 회귀 고정(5-1) |
| UPGRADE_FACILITY | `SettlementCommandService` 시설 업그레이드 성공 | 회귀 고정(5-1) |
| TALK_TO_NPC | 없음 — Milo 콜백(`settlement.gd::_create_npc`)은 `start_quest`/`claim_quest_reward` 만 호출 | 5-4 대화 승인 intent |
| CRAFT_ITEM | 없음 | 5-1 |
| COMPLETE_ADVENTURE | 없음 | 5-1 |
| PLAYER_DEATH | 없음 | 5-1 |
| SURVIVE_DURATION | 없음 | 5-1 |
| USE_ITEM | 없음 | 5-1 |
| COMPLETE_QUEST | 확장 규칙에서만 `QuestSystem` 이 파생(운영은 legacy 라 없음) | 5-2 활성화 |
| DEFEAT_BOSS | 확장 규칙에서만 파생, 배포 적에 `is_boss` 없음 | 5-2 활성화(콘텐츠는 범위 밖) |

## 3. 복제·의도 현황 (Protocol v20)

- `QuestReplicationService`: 원격 의도는 `_request_reward(quest_id)` 하나. sender → player_id·attachment 만 확인하고 NPC·거리·ready·
  생명·sequence·회차를 보지 않는다(설계 4절 그대로). 시작·보고·대화 intent 는 없다.
- 복제는 `QuestStateSnapshot`(현재 회차의 index progress·completed·reward_claimed)뿐이며 v5 로 표현 불가한 상태는 거절한다. 업적 DTO 없음.
- `SharedProgressionSnapshot._known_flags()` 는 시작 설정·지역·레시피·출구의 flag 만 안다. 퀘스트 수령 해금 flag 는 출처에 없다(STEP 3 18절).
- 운영 `_create_quest_system()` 은 `extended_rules = false` 이고 업적 소비자를 등록하지 않는다. Host Saved Game 은 v20 불가 save 를 거절한다(STEP 4).

## 4. 정책 기본값

지시문 9절에 기본값을 적었다. 확인이 필요한 결정은 그대로이며, 사용자가 바꾸지 않으면 5-1 부터 이 기본값으로 진행한다.

## 5. 판정

5-0 완료. 코드 변경 없음.
