# ReturnToCage — Quest & Achievement STEP 5 통합 보고서

작성 2026-12-09 KST. 지시문: [STEP 5 지시문(초안)](quest_achievement_step5_instructions.md). 단계 보고서: [docs/quest_achievement_step5/](quest_achievement_step5/README.md).
브랜치 `feature/quest-achievement-step5-results-network`(STEP 4 HEAD `4585b2f` 에서 분기). master 미병합.

> **STEP 5.1 (후속).** 이 보고서 뒤의 리뷰가 6건(S5.1-01~06)을 재현해 STEP 5 를 FAIL / STEP 6 NOT_READY 로 판정했다. 수정과 재검증은
> [STEP 5.1 안정화 보고서](quest_achievement_step5_stabilization_report.md)에 있다(최종 코드 `56555b8`, STEP 6 READY). 아래 기록은 당시 사실 그대로 둔다.

## 1. 결과 요약

실제 게임 결과 12종이 하나의 권위 입력(`GameSession.report_gameplay_event()`)으로 들어오고, 배포 세션이 확장 퀘스트 규칙과 업적을 쓰며,
회차 이력·보고·업적이 protocol v21 로 owner 에게만 복제되고, 플레이어의 퀘스트·업적 요청은 하나의 서버 검증 경로를 지난 의도로만 상태를 바꾼다.

| 단계 | 내용 | wire | 보고서 | 판정 |
|---|---|---|---|---|
| 5-0 | 기준선(Test Runner 8,423), 생산자·복제·의도 현황, 정책 기본값 | v20 | [5-0](quest_achievement_step5/step5-0_report.md) | 완료 |
| 5-1 | CRAFT_ITEM·USE_ITEM·COMPLETE_ADVENTURE·PLAYER_DEATH·SURVIVE_DURATION 생산자, 기존 4종 회귀 | v20 | [5-1](quest_achievement_step5/step5-1_report.md) | PASS_WITH_KNOWN_ENGINE_ISSUES |
| 5-2 | 배포 세션 확장 규칙, 업적 소비자(세대마다 1개), AUTO 평가 지점, 해금 flag 출처, 보호 상태 재개 | v20 | [5-2](quest_achievement_step5/step5-2_report.md) | PASS_WITH_KNOWN_ENGINE_ISSUES |
| 5-3 | v6 레코드 퀘스트 DTO, owner 전용 업적 DTO, ready 기준선 배치(`QuestBaselineBatch`), v20 Host 경계 제거, `VERSION = 21` | **v21** | [5-3](quest_achievement_step5/step5-3_report.md) | PASS_WITH_KNOWN_ENGINE_ISSUES |
| 5-4 | `QuestIntentCommand`, 단일 검증 경로 `execute_intent`, 대화 1회 = TALK_TO_NPC 1, 업적 보상 재시도, Milo 요청 | v21 | [5-4](quest_achievement_step5/step5-4_report.md) | PASS_WITH_KNOWN_ENGINE_ISSUES |
| 5-5 | 최종 검증: 4인 동시 진행·사생활, Windows 실제 창의 사생활·toast, 전체 회귀, 원격 CI | v21 | 이 문서 | 6절 |

## 2. 5-5 에서 더한 검증

| 위치 | 단언 |
|---|---|
| `tests/integration/multiplayer_probe.gd`(local 2·3·4) | 호스트가 한 프레임에 모든 플레이어의 TALK_TO_NPC 사실을 보고 → PERSONAL 퀘스트는 owner 만 완료, PARTY 는 N, 업적 통계는 각자 1. 각 client 는 자기 run·통계·PARTY N 과 남의 PERSONAL 퀘스트·업적 기록 부재를 확인 |
| `core/validation/session_recovery_probe.gd` + `tools/test_session_recovery.py` | 3인 세션에서 B 가 Milo 와 대화 → B 창의 상태줄·자기 통계 갱신. D 와 호스트 창: B 의 결과 알림이 상태줄·수신 로그에 없음, D 통계 0, D 에 남의 PERSONAL 퀘스트·업적 없음. headless 와 실제 창(`--rendered`, OpenGL·D3D12) |

## 3. 필수 검증 표 (지시문 8절)

최종 회귀 로그: `D:/Godot_Project/ReturnToCage/validation/quest-step5-5/`(`summary.txt`, 기준 커밋 `9c2d082` + 5-5 검증 변경).

| 항목 | 기준 | 결과 |
|---|---|---|
| 기준선·회귀 | Project Check(37 / Test Runner / restart 1·25) 전후 | 전 8,423(5-0) → 후 **8,595**, content 37, restart 1/25, `ALL PROJECT CHECKS PASS` |
| 생산자 | 12종 성공·거절·중복·부분 성공, 실제 entry point(싱글 실제 마커 채집) | `--event-producers-only` 38, `--quest-journey-only` 69(실제 boot 의 채집 마커·적·탈출·작업대·Milo), `--quest-events-only` 31. TALK_TO_NPC 는 `--quest-intents-only` 58. COMPLETE_QUEST·DEFEAT_BOSS 는 확장 규칙 파생(`--quest-dispatch-only` 101), 배포 적에 보스 없음 |
| 활성화 | 확장 규칙의 Milo 흐름·반복·보고·해금, AUTO 지점, load·재접속 무소급, 보호 상태 재개 | `--shipped-activation-only` 27, `test_quest_production_isolation`, `--save-v6-only` 453, `--quest-intents-only`(Milo 수락→보고→수령) |
| v21 DTO | validator 거절표, revision 역행·중복, 세션·연결 세대, 기준선 0건/중단, handshake v20↔v21 | `--protocol-v21-only` 80, `tools/test_multiplayer_protocol.py`(v20 client 거절) |
| 원격 의도 | 지연된 expected_run, 다른 owner, 먼 NPC, 이전 world/revision, 중복 sequence, 사망/HURT/DODGE — 양측 불변 | `--quest-intents-only` 58(전 항목, 다른 owner 는 구조상 표현 불가 — 5-4 보고서 1절), ENet authority 2·3 `QUEST INTENTS PASS` 회귀 묶음 4+4 |
| 거래 | 일괄 commit 중 동기 저장, 수령·업적 지급 1회, 두 번 load/claim 수량 불변 | `--event-transactions-only` 33, `test_reward_save_boundary`, `--save-v6-only`(지급된 회차 재수령 거절 반복), `--achievement-only` 89 |
| 실제 ENet | local 2·3·4(4인 동시 진행·사생활), restart 2 valid/invalid·3 valid, worlds·world_runtime·forest 2·3, authority 2·3, protocol, disconnect, roster 2·3, 늦은 ready·새 peer 재접속 | 회귀 묶음 30/35 exit 0, 나머지 5건은 성공 marker 뒤 종료 crash(4절)로 각각 재실행 PASS. local 2·3·4 `PROBE CONCURRENT PROGRESS N PLAYERS`, restart 는 Save v6·호스트 재시작 뒤 업적·회차 보존(5-3), 늦은 ready·새 peer 재접속은 local probe 의 fresh reconnect 와 ready baseline |
| Windows | 실제 창에서 상대 개인 정보·toast 부재, HUD·인벤토리 smoke, session lifecycle rendered | `test_session_recovery.py --rendered` OpenGL Compatibility·D3D12 Forward+ 각 PASS(`quest conversation privacy` 포함), headless PASS. 실제 창 Test Runner(두 렌더러): save-windows 877, quest-journey 69, inventory-ui 169, quest-intents 58 |
| 원격 CI | 최종 코드 SHA 의 Godot validation 7 job, Python Monster Editor(경로 해당 시) | 5절 |

## 4. 알려진 엔진 이슈와 최초 실패

STEP 5 전체에서 반복된 것은 기존의 Windows 종료 접근 위반 `0xC0000005`(segfault `rc=139` 포함)다. 성공 marker 뒤에 나면
KNOWN_ENGINE_CRASH, 앞이면 UNKNOWN_NATIVE_CRASH 로 분류했고 재실행 성공을 수정으로 기록하지 않았다. 코드 차이로 인한 빈도 증가는
교대 비교에서 보이지 않았다:

| 비교 | 기준 | 변경 후 |
|---|---|---|
| 부트 smoke(5-2) | `3482a2e` 2/80 | 1/80 |
| restart 2 invalid(5-3) | `e1e5399` 4/8 | 1/8 |
| restart 3 valid(5-4) | `bb3922f` 3/16 | 5/16 |
| protocol 2(5-4) | 2/6 | 1/6 |
| achievement 종료(5-4) | 0/6 | 1/6 |

5-5 최종 회귀 묶음의 실패 5건 — 모두 모든 프로세스의 성공 marker 뒤:

| 항목 | 현상 | 재실행 |
|---|---|---|
| local 4 | client-3 `PROBE CLIENT SESSION END OK` 뒤 `0xC0000005` | PASS |
| restart 2 valid | resume-client-B `HOST DISCONNECT PASS` 뒤 phase-two 정리 중 `0xC0000005` | PASS |
| protocol 2 | host `PROBE PASS protocol-mismatch host` 뒤 `0xC0000005` | PASS |
| authority 2 run3 | host `WORLD RUNTIME PROBE PASS` 뒤 `0xC0000005`, client-1 은 PASS 뒤 종료 대기 timeout | PASS |
| authority 3 run1 | client-2 PASS 뒤 `0xC0000005`, client-1 PASS 뒤 종료 대기 timeout | PASS |

5-5 는 운영 코드를 바꾸지 않았다(`a92c35f` 이후 변경은 probe·하네스·문서뿐). 단계별 최초 실패(의도된 동작 변경, 테스트 결함, 중단된 묶음)는
각 단계 보고서 4절에 있다. 기존 미해결 간헐: Linux headless lifecycle A `input_authority`(STEP 3-0 부터, 5-1 원격 attempt 1),
`--export-release` 종료 crash(5-1 원격 attempt 2), content-enet editor 호스트 crash(5-2 원격 attempt 1).

## 5. 원격 CI

| run | 커밋 | 시도 | 결과 |
|---|---|---|---|
| [48070389048](https://github.com/wolfy03/ReturnToCage/actions/runs/48070389048) Godot | `6bbdf2d` 5-0 | 1 | success |
| [48073196256](https://github.com/wolfy03/ReturnToCage/actions/runs/48073196256) Godot | `0dfceec` 5-1 | 1–3 | attempt 1 Linux headless lifecycle `input_authority`(기존 간헐), attempt 2 `--export-release` 종료 crash, attempt 3 success |
| [48077280464](https://github.com/wolfy03/ReturnToCage/actions/runs/48077280464) Godot | `121583a` 5-1 기록 | 1 | success |
| [48082782364](https://github.com/wolfy03/ReturnToCage/actions/runs/48082782364) Godot | `e1e5399` 5-2 | 1–2 | attempt 1 content-enet editor 호스트 `0xC0000005`, attempt 2 success |
| [48090255320](https://github.com/wolfy03/ReturnToCage/actions/runs/48090255320) Godot | `9d6dbb4` 5-3 | 1 | success |
| [48090255219](https://github.com/wolfy03/ReturnToCage/actions/runs/48090255219) Python Monster Editor | `9d6dbb4` 5-3 | 1 | success(godot-contract protocol 21) |
| [48092575418](https://github.com/wolfy03/ReturnToCage/actions/runs/48092575418) Godot | `bb3922f` 5-3 기록(문서만) | 1 | **failure**: windows-editor-e2e roster3 B `transform/run animation missing`(기존 미해결 1.4, 아래). 재실행하지 않음 — 같은 코드의 `9d6dbb4` 와 다음 커밋들이 success |
| [48299881444](https://github.com/wolfy03/ReturnToCage/actions/runs/48299881444) Godot | `a92c35f` 5-4 | 1 | success |
| [48302116864](https://github.com/wolfy03/ReturnToCage/actions/runs/48302116864) Godot | `9c2d082` 5-4 기록 | 1 | success |
| [48308034186](https://github.com/wolfy03/ReturnToCage/actions/runs/48308034186) Godot | `b91491e` 5-5 최종 검증 | 1–2 | attempt 1 windows-editor-e2e roster3 B `transform/run animation missing`(같은 기존 이슈), windows-demo 는 그 게이트를 이어받아 실패. attempt 2(실패 job 재실행) **7 job 전체 success** |

roster3 실패는 [runtime_stabilization.md](runtime_stabilization.md) 1.4 의 미해결 간헐 "run animation missing"(원격 presentation 이 이동 구간 내내 moving snapshot 을 적용하지 못함, `moving_snapshots_applied=0`)과 같은 서명이다. STEP 3-0 에서도 문서만 바꾼 커밋에서 관측됐고, 두 번 모두 roster probe 와 운영 이동 코드는 변경이 없었다. 재실행 성공을 수정으로 기록하지 않는다. 최종 코드의 운영 코드는 `a92c35f` 와 같고 그 SHA 는 attempt 1 에 7 job success 다.

## 6. 판정과 STEP 6 준비

**STEP 5: PASS_WITH_KNOWN_ENGINE_ISSUES.** 지시문 8절의 모든 항목을 충족했다. 남은 실패는 전부 기존의 Windows 종료 crash 와
미해결 간헐 두 건(roster "run animation missing", Linux lifecycle `input_authority`)이며, 코드 변경 전후 빈도 비교와 재실행으로 회귀가 아님을
확인했다. Save v6 형식, 새 autoload, 전투 tick 순서는 바뀌지 않았다. Protocol 은 v21 로 한 번 올렸다(5-3·5-4 한 릴리스 경계).

**STEP 6 준비 상태: READY.** STEP 6(UI: 저널·HUD·NPC 선택 화면)이 쓸 계약이 모두 운영 경로에 있다.

- 표시 데이터: 자기 퀘스트 mirror(공유 + 본인 PERSONAL, v6 레코드), 자기 업적 mirror(`AchievementState`), `AchievementSystem.presentation_for()`
  (숨김 업적 은닉), `QuestSystem.can_start_quest()`(읽기 전용 수락 가능 판정), `QuestReplicationService.next_quest_step()`.
- 요청: `request_npc_conversation`, `request_quest_action(ACCEPT/REPORT/CLAIM, quest, run)`, `request_achievement_reward` — 모두 단일 서버 검증 경로.
- 통지: 결과는 `GameplayNotificationService` 한 경로로 owner 에게만 간다. toast 표현은 STEP 6 이 이 신호 위에 만든다.

STEP 6 이 결정할 것: NPC 선택 화면에서 한 대화 안의 여러 단계(현재 Milo 는 상호작용마다 한 단계), 대화 창을 닫는 시점(현재 대화는 새 TALK·
이탈·world 변경까지 유효), 업적 보상 재시도 UI, 재접속 직후 가방 표시(STEP 4 7.1), 9절 정책 기본값의 사용자 확인. master 병합은 사용자
승인 전까지 하지 않는다.
