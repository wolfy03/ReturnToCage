# ReturnToCage — Quest & Achievement System STEP 5 실행 지시문 (초안)

> 이 지시문은 사용자가 별도 지시문 없이 "다음단계를 진행" 을 요청해, [시스템 설계](quest_achievement_system_design.md) 4·8절의
> STEP 5 행과 STEP 3·4 보고서의 남은 항목을 근거로 작성한 **초안**이다. 9절의 정책 기본값은 사용자가 확인하거나 바꿀 수 있다.
> 사용자가 별도 지시문을 주면 그것이 우선한다.

## 1. 목표와 기준

실제 게임 결과를 하나의 권위 입력 경계(`GameSession.report_gameplay_event()`)로 연결하고, 배포 세션에서 확장 퀘스트 규칙과
도전과제를 켜며, 회차 이력·보고·업적을 protocol v21 로 owner 에게만 복제한다. 클라이언트는 의도만 보내고, 성공 통지로 canonical
진행이 바뀌지 않는다. UI(저널·HUD·NPC 선택 화면)는 STEP 6 범위다.

- 기준: STEP 4 브랜치 `feature/quest-achievement-step4-save-v6` HEAD `4585b2f`(최종 코드 `b09983c`), master `5a200d7`.
  Save v6, Protocol v20, Godot `4.7.2.stable.official.ed1daf0bf`.
- 읽을 것: 설계 1·3·4·8·9절, [STEP 3 보고서](quest_achievement_step3_report.md) 17·18절, [STEP 4 보고서](quest_achievement_step4_report.md) 5·7·8절,
  [저장](save_format.md), [멀티플레이](multiplayer.md), [세션](session_architecture.md), [테스트](testing.md), [저장소 규칙](../CLAUDE.md).
- 작업 브랜치: `feature/quest-achievement-step5-results-network` (STEP 4 HEAD 에서 분기). master 자동 병합·force push 금지.

## 2. 범위와 구현 순서

| 순서 | 작업 | 완료 조건 |
|---|---|---|
| 5-0 | 기준선, 생산자·복제 현황 조사, 정책 기본값 기록 | Project Check 기준선과 12종 생산자 표, 이 지시문의 9절 확인 요청 |
| 5-1 | 신규 생산자 5종 연결 (TALK_TO_NPC 는 5-4) | CRAFT_ITEM, COMPLETE_ADVENTURE, PLAYER_DEATH, SURVIVE_DURATION, USE_ITEM 과 기존 4종의 성공 1회·거절 0·중복 0·부분 성공 fixture. v20 유지 |
| 5-2 | 배포 세션 활성화 | `_create_quest_system()` 확장 규칙, `AchievementSystem` 상태 소비자 등록, AUTO 평가 지점, 퀘스트 해금 flag 의 `_known_flags()` 출처, legacy 보호 상태의 재개. 오프라인·호스트 경로. v20 에서는 v20 불가 상태가 생기면 Host 경계가 막는다 |
| 5-3 | Protocol v21 DTO | `QuestStateSnapshot` 에 run·누계·보고, owner 전용 `AchievementStateSnapshot`, ready 기준선 배치(시작/끝 표시), revision·세션·연결 세대 결합. `NetworkProtocol.VERSION = 21`, v20 혼용 handshake 거절. Host 의 v20 경계를 v21 경계로 교체 |
| 5-4 | 원격 의도 | Milo 대화(TALK_TO_NPC)·수락·보고·수령 intent 에 sequence·expected_run·world revision, 서버의 sender·attachment·ready actor·거리·생명/HURT/DODGE·현재 상태 재검사. 업적 보상 재시도는 owner 전용 intent |
| 5-5 | 최종 검증과 보고 | 8절 표 전체, `docs/quest_achievement_step5_report.md` |

5-1 은 v20 안에서 끝나야 한다(호스트 상태만 바뀐다). wire 변경은 5-3·5-4 를 한 릴리스 경계로 묶어 VERSION 을 **한 번** 올린다.

## 3. 5-1 — 실제 결과 생산자

설계 1절 "게임플레이 결과의 출처" 표를 따른다. 각 생산자는 호스트 또는 오프라인 권위가 결과를 **확정한 뒤** 한 곳에서만 보고한다.

| 종류 | 확정 지점 | 규칙 |
|---|---|---|
| CRAFT_ITEM | `CraftingService.craft` 의 exchange/transfer 성공 | 실제 출력 item ID 별 확정 수량. 실패·preview 0 |
| COMPLETE_ADVENTURE | `finish_adventure`(싱글), `finish_player_adventure`(멀티 개별) | NORMAL_ESCAPE/RETURN_ITEM_ESCAPE 만, 참가자당 region 1회. DEATH/ABORTED/접속 종료 0. `adventure_finished` 신호 구독 금지 |
| PLAYER_DEATH | `DeathResolutionService.resolve` 의 최초 성공 | `is_current_life`·캐시된 결과 재반환과 구별, 본인 1 |
| SURVIVE_DURATION | `GameSession._process` 권위 ALIVE tick | 원정 참가 생존 시간만, 개인별 부분초 이월 후 정수 초 배치, 종료/사망/이탈 전 flush, 프레임마다 dispatch 금지 |
| USE_ITEM | 공통 소비 경계(`ItemUseService.use_item` 호출자 중 한 곳) | 소모·효과 성공분. 귀환 씨앗은 귀환 성공 최종 소비만. rollback·장착·채널 시작 0. 이중 보고 금지 |
| 기존 4종 | 변경 없음 | KILL·COLLECT·DISCOVER·UPGRADE 가 사건 1회·거절 0 임을 회귀로 고정 |

TALK_TO_NPC 는 대화 승인 intent 가 필요하므로 5-4 에서 연결한다. 클라이언트가 성공 종류·actor·수량을 제출하는 RPC 는 만들지 않는다.

## 4. 5-2 — 활성화

- 운영 `GameSession._create_quest_system()` 이 `extended_rules = true` 로 만든다. 새 dispatcher 에 `AchievementSystem` 을
  `register_state_consumer(apply, publish)` 로 등록한다(STEP 3 결정: `hosting_started` 가 아니라 `_create_quest_system()`).
- AUTO 평가는 새 게임, 신규 개인 attach, 관련 선행/해금 변화 직후에만. load·재접속·backup 복구는 평가하지 않는다.
- 퀘스트 수령의 공유 해금 flag 가 `SharedProgressionSnapshot._known_flags()` 검증을 통과하도록 출처를 추가한다.
- legacy 보호(`QuestSystem.is_protected`)는 확장 규칙에서 자동으로 풀린다. v6 에서 읽은 2회차·보고 대기 상태는 확장 규칙의 정상 상태로 재개된다.
- `sewer_supplies` 의 시작/보고 정책은 바꾸지 않는다(9절).
- v21 이전(5-2 커밋 시점)에는 Host 가 v20 불가 상태를 호스팅하지 못하는 STEP 4 경계가 그대로 동작해야 한다.

## 5. 5-3 — Protocol v21

- `QuestStateSnapshot`: `run_id`, `completion_count`, `claimed_count`, `reported` 를 더하고 `progress` 는 objective_id 맵으로. validator 는
  STEP 4 v6 reader 와 같은 불변식을 쓴다. `is_v5_representable()` 거절은 v21 에서 사라지고 Host 경계는 "v21 로 표현 가능" 으로 바뀐다(보존 기록은 여전히 wire 에 없음).
- `AchievementStateSnapshot`(신규): owner 의 stats·seen·unlocked, owner revision. `rpc_id(owner_peer_id)` 에만. 공용 handshake·roster·shared unlock DTO 에 사적 기록 금지.
- ready 기준선 배치: 공유+본인 퀘스트와 본인 업적을 시작/끝 표시와 함께. 0건도 수신 완료와 구별. 다른 ready·연결 세대의 늦은 배치는 폐기.
- 수신자는 owner+quest, owner 별 revision 으로 동일·역행 payload 를 폐기하고 mirror 의 값만 갱신한다(모델 객체 교체 금지).
- `NetworkProtocol.VERSION = 21`. 관련 unit test·인라인 payload·handshake mismatch 테스트를 같은 커밋에서 갱신. release 도구의 protocol 표기 21.

## 6. 5-4 — 원격 의도

- Milo 대화 승인 1회 = TALK_TO_NPC 1. 같은 대화의 창 갱신·버튼마다 재발행 금지. 오프라인도 같은 검증 함수.
- 수락(expected_previous_run), 보고(expected_run), 수령(expected_run): payload 는 동작·대상 ID·expected_run·sequence·world_id/revision 만.
  sequence 는 attachment 확인 후 게임 규칙보다 먼저 소비. 서버는 sender 매핑, 승인 세션, ready 월드의 authoritative actor, NPC 거리,
  생명/HURT/DODGE, 콘텐츠 자격과 현재 상태를 재검사한다.
- 업적 보상 재시도는 owner 전용 intent. 다른 owner 요청·이미 지급·가방 부족 처리.
- 실패 통지는 기존 `GameplayNotificationService` 경로. 같은 사실의 toast 를 두 경로에서 만들지 않는다(표현은 STEP 6).

## 7. 경계 규칙 (STEP 1–4 에서 유지)

새 autoload 없음. Save v6 형식 변경 없음(필요하면 v7 은 별도 지시). `MovementComponent.Mode`·전투 tick 순서 불변. 권위 판정은
`is_authoritative_simulation()` + actor `simulation_enabled`. 지속 변화 값은 throttle + unreliable_ordered, 이벤트는 reliable.
`check_project.py` 경고 = 실패. 최초 실패와 재실행을 모두 보존하고, 성공 marker 전 `0xC0000005` 는 UNKNOWN_NATIVE_CRASH.

## 8. 필수 검증

| 항목 | 기준 |
|---|---|
| 기준선·회귀 | Project Check(37 / Test Runner / restart 1·25) 전후 |
| 생산자 | 12종 각각 성공·거절·중복·부분 성공 fixture, 실제 entry point 재현(싱글 실제 마커 채집 포함) |
| 활성화 | 확장 규칙 배포 세션에서 Milo 흐름·반복·보고·해금, AUTO 평가 지점, load·재접속 무소급, 보호 상태 재개 |
| v21 DTO | validator 거절표, revision 역행·중복, 세션·연결 세대 불일치, 기준선 배치 0건/중단, handshake v20↔v21 거절 |
| 원격 의도 | 지연된 expected_run, 다른 owner, 먼 NPC, 이전 world/revision, 중복 sequence, 사망/HURT/DODGE 중 요청 — 양측 상태 불변 |
| 거래 | 일괄 commit 중 동기 저장, 수령·업적 지급 1회, 두 번 load/claim 수량 불변 |
| 실제 ENet | local 2·3·4(4인 동시 진행·B/C 사생활 단언 추가), restart 2 valid/invalid·3 valid(host 재시작 뒤 업적·회차 보존), worlds·world_runtime·forest 2·3, authority 2·3, protocol mismatch(v20 클라이언트 거절), disconnect, roster 2·3, 늦은 ready·새 peer 재접속 |
| Windows | host/client 실제 창에서 상대 개인 정보·toast 부재, 기존 HUD·인벤토리 smoke, session lifecycle rendered |
| 원격 CI | 최종 코드 SHA 의 Godot validation 7 job, Python Monster Editor(경로 해당 시) |

## 9. 정책 기본값 (확인 필요)

| 항목 | 기본값 | 근거 |
|---|---|---|
| 공유 완료 후 개인 AUTO | 마지막 목표를 채운 기여자에게만 평가, 무기여 완료는 건너뜀. load·재접속이 소급 발화하지 않음 | STEP 3 결정, 설계 3절 |
| v6 보호 상태 | 확장 규칙 활성화와 함께 정상 재개 | STEP 4 7절 |
| 보존 기록 재활성화 | STEP 5 에서 하지 않음(형식만 유지) | STEP 4 8절 |
| `sewer_supplies` | 시작 EXPLICIT·보고 불필요·SIDE 유지(Milo 가 기존처럼 시작·수령) | STEP 3 이후 미확정 → 변경 없음 |
| 재평가 달성 보상 | PENDING 으로 수령 가능 | STEP 3 기본값 |
| 처치 귀속·발견·생존시간 | 마지막 유효 플레이어 피해, 최초 발견자, 원정 ALIVE 시간 | 설계 9절 기본값 |
| 재접속 직후 가방 표시 | 변경 없음(STEP 6 UI 판단) | STEP 4 7.1 |

## 10. 산출물과 종료

단계별 보고서(`docs/quest_achievement_step5/step5-N_report.md`)와 통합 보고서, 관련 문서(`multiplayer.md`, `save_format.md` 해당 시,
`session_architecture.md`, `testing.md`, `content_authoring_guide.md`) 갱신. 최종 판정 PASS / PASS_WITH_KNOWN_ENGINE_ISSUES / FAIL / BLOCKED,
STEP 6 준비 상태. 보고 후 멈춘다.
