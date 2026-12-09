# ReturnToCage — Quest & Achievement STEP 5.1 수정 지시문

## 1. 목표와 기준

STEP 5 리뷰에서 재현한 6건을 수정하고 STEP 6에서 사용할 저장·보상·신호·복제 계약을 검증한다. 현재 리뷰 판정은 **STEP 5 FAIL / STEP 6 NOT_READY**다.

- 저장소는 `wolfy03/ReturnToCage`, 작업 브랜치는 `feature/quest-achievement-step5-results-network`다. 리뷰 기준 원격 HEAD는 `509fa17061e55b95799a270b7d184d546b67df76`, STEP 5 최종 검증 커밋은 `b91491e`, 마지막 운영 코드 커밋은 `a92c35f`다. 원격 최신 SHA와 이 기준 사이의 diff를 먼저 확인한다. 이후 커밋에서 해결된 항목도 동일 재현으로 검증한다.
- Godot `4.7.2.stable.official.ed1daf0bf`, Save v6, Network Protocol v21, Profile v1을 기준으로 한다. 기준 테스트는 전체 8,595 assertions, 콘텐츠 37개, 재시작 쓰기 1 / 읽기 25다.
- 기존 전용 worktree를 재사용하고 다른 worktree의 사용자 변경을 보존한다. [저장소 규칙](../CLAUDE.md), [STEP 5 지시문](quest_achievement_step5_instructions.md), [STEP 5 통합 보고서](quest_achievement_step5_report.md), [STEP 2.1 안정화](quest_achievement_step2_stabilization_report.md), [STEP 4 보고서](quest_achievement_step4_report.md), [저장 형식](save_format.md), [세션](session_architecture.md), [멀티플레이](multiplayer.md), [테스트](testing.md), [알려진 이슈](known_issues.md)를 읽고 실행 코드를 우선한다.
- 범위는 아래 결함과 관련 테스트·문서다. Save·wire 필드 추가, 신규 RPC·autoload·이벤트 종류, STEP 6 UI, 신규 콘텐츠 및 전투·이동·맵 에디터 변경은 범위에서 제외한다. 기존 실패 조건과 타임아웃을 유지한다.

리뷰 재현 로그의 기준 위치는 `D:/Godot_Project/ReturnToCage/validation/quest-step5-independent-509fa17/review-probes-seed.log`다. 이 경로를 사용할 수 없으면 아래 시나리오로 다시 재현한다.

| ID | 우선순위 | 재현된 문제 |
|---|---|---|
| S5.1-01 | P1 | 장비 3종 제작 중 첫 사건에서 저장하면 아이템은 3종 모두, 제작 통계는 `[1, 0, 0]` |
| S5.1-02 | P1 | 이미 지급된 비반복 퀘스트를 보존한 뒤 정의를 복원하면 보상 수량 `1 → 2` |
| S5.1-03 | P2 | 오프라인 귀환 완료 콜백에서 저장하면 씨앗은 소모됐지만 사용 통계는 `0` |
| S5.1-04 | P2 | 상태 신호의 첫 구독자가 즉시 보상을 받으면 뒤 구독자가 revision `[3, 2]` 수신 |
| S5.1-05 | P2 | 완료·미보고 상태에서 콘텐츠의 보고 요건을 제거하면 보고와 수령 모두 거절 |
| S5.1-06 | P3 | 같은 퀘스트 키 두 개를 개수 2로 종료하면 고유 기록 하나로 기준선이 완료됨 |

## 2. S5.1-01 제작 결과의 저장 경계

대상은 `SettlementCommandService.try_craft()`, `GameSession.report_gameplay_event()`, `GameplayEventDispatch`, `SaveManager.can_save()`다.

1. `field_gear_recipe` 실제 제작을 호출하고 첫 `CRAFT_ITEM` 관찰자에서 즉시 저장한다. 저장 파일을 다시 열어 세 아이템 수량과 세 통계가 같지 않은 기존 동작을 재현한다.
2. 하나의 성공 제작에 속한 모든 산출물 사건을 첫 전달 전에 확정하고 공통 거래 경계에 넣는다. 사건 하나당 산출물 ID별 실제 수량을 유지한다. 반복 ID가 있다면 합산하고 실패한 제작에서는 사건을 만들지 않는다.
3. 첫 사건부터 마지막 파생 사건까지 진행 중인 동기 저장·직접 export에 부분 결과가 들어가지 않게 한다. 저장 요청을 차단하는 동안 기존의 명확한 실패 결과를 반환한다. 모든 사건과 상태 소비자의 반영이 끝난 뒤에는 현재 호출 스택에서 정상 저장할 수 있어야 한다.
4. 가방·창고 신호가 나올 때에는 이미 반영된 아이템과 전체 통계를 볼 수 있어야 한다. FIFO·사본 격리·기존 단일 사건의 저장 동작을 유지한다. 마지막 pending까지 무조건 다음 프레임으로 미루는 방식은 사용하지 않는다.

**완료 조건** · 첫 사건에서 요청한 저장은 일관된 결과를 만들거나 명시적으로 거절한다. 완료 경계에서 저장 후 재로드하면 세 산출물과 통계가 각각 `[1, 1, 1]`이다. 단일 산출물, 실패, 동기 재진입에서 수량과 사건 횟수를 확인한다.

## 3. S5.1-02 보존된 지급 기록에 대한 중복 방지

대상은 `QuestSystem._start_check()`, `ProgressionService.check_quest_start()`, `ProgressionState`, `QuestSaveCodec`과 v5→v6 이관 코드다.

1. 보상 지급 → v6 저장 → 정의 없이 로드·저장 → 같은 ID 복원 → 로드 → 재수락·재지급 순으로 실제 파일 재현을 만든다.
2. 같은 퀘스트 ID와 같은 소유 영역에 확인된 지급 증거가 있는 비반복 퀘스트의 신규 수락과 재지급을 막는다. PERSONAL은 영속 `player_id`별, PARTY·WORLD는 기존 공유 저장 영역 기준이다. 수동 수락, AUTO, 후속 시작이 같은 자격 검사에 도달하는지 확인하고 읽기 전용 자격 검사에도 같은 결과를 적용한다.
3. 기존 v5·v6 보존 레코드에서 확인 가능한 지급 증거를 해석한다. 보존 레코드의 존재만으로 지급 사실을 단정하지 않는다. 활성 회차와 같은 ID의 정상적인 보존 사본이 공존하는 경우 기존 활성 회차의 정당한 진행·수령을 보장한다.
4. 보존 레코드 자동 활성화, 다른 ID·소유 영역으로의 지급 이력 이동, 과거 회차 합산, 이미 중복 지급한 아이템의 회수는 별도 정책으로 남긴다. 기존 활성 반복 퀘스트의 다음 회차를 검증한다. 활성 상태가 없고 보존된 과거 회차만 있는 반복 퀘스트는 회차를 추정해 시작하지 말고 기존 정책과 남은 제약을 보고한다.

**완료 조건** · 정의 복원 뒤 같은 소유자의 비반복 보상은 수량이 증가하지 않는다. 다른 개인 소유자, 미지급 보존 기록, 활성 반복의 정당한 다음 회차에서 오차가 없다. 기존 Save v6의 보존 레코드를 왕복한다.

## 4. S5.1-03 오프라인 귀환 씨앗의 거래 경계

대상은 `NetworkManager.complete_return_item()`, `request_return_to_settlement()`, `GameSession.finish_adventure()`와 멀티플레이 개별 귀환 경로다.

1. 실제 오프라인 원정에서 귀환 채널을 성공시키고 `adventure_finished` 콜백 안에서 동기 저장해 씨앗과 통계의 불일치를 재현한다. `phase_changed`, 관련 가방 신호에서도 관찰 가능한 값을 확인한다.
2. 씨앗 최종 소비, 원정 성공과 관련 사건을 하나의 커밋 경계에서 다룬다. 성공한 귀환에서 `USE_ITEM(return_seed)`와 `COMPLETE_ADVENTURE`가 각각 한 번 기록되며, 성공 신호에서 저장이 허용되는 시점에는 두 사실이 모두 저장 데이터에 들어 있어야 한다.
3. 중단된 채널, 소모 실패, 정착지 전환 실패와 재진입에서 기존 성공·실패 정책과 롤백 지점을 대조한다. 모델 전환과 장면 표시의 실패 결과를 구분하고, 어떤 경우에도 씨앗과 귀환 통계가 서로 다른 결과를 기록하지 않게 한다. 기존 정상 탈출과 호스트 권위 멀티 귀환을 회귀로 확인한다. 원정 중 저장 거절은 그대로 적용한다.

**완료 조건** · 실제 귀환 후의 동기 저장을 다시 열면 씨앗은 1개 감소하고 두 성공 기록은 1씩 증가한다. 실패·취소·중복 완료에서는 추가 소모·성공 사건이 없다.

## 5. S5.1-04 업적 신호의 재진입 순서

대상은 `AchievementSystem.publish_changes()`, `_announce()`, `claim_reward()`와 `GameSession.achievement_state_changed` 전달이다.

1. 업적 상태 변경 신호에 구독자 두 개를 연결한다. 앞 구독자가 최초 알림에서 보상을 동기 수령할 때 뒤 구독자가 받는 revision 순서를 기록한다.
2. 한 revision을 모든 구독자에게 전달한 뒤 재진입으로 생긴 새 revision을 게시하도록 정리한다. 같은 소유자에 대한 값은 엄격히 증가하고, 마지막 발행값은 최신 상태와 일치해야 한다. 이전 세대의 대기 발행이 새 서비스에서 실행되지 않게 한다.
3. 기존 달성 알림, 달성 콜백 수령, 가방 신호 재수령 방지, 여러 업적 또는 소유자 갱신을 유지한다. 보상 작업의 동기 결과와 신호 순서를 따로 검증한다.

**완료 조건** · 두 번째 구독자는 `[2, 3]`처럼 증가하는 순서를 수신한다. 여러 번의 게시에서 중복 revision이나 중복 지급이 없다. `GameSession` 전달 경로와 owner 전용 전송도 확인한다.

## 6. S5.1-05 보고 요건이 달라진 Save 복원

대상은 `QuestSaveCodec.read_v6()`, `reconcile_completion()`, `QuestState`, 정상 퀘스트 보고·수령 명령이다.

1. 보고 필수 정의에서 목표를 채운 뒤 보고 전 Save v6 파일을 만든다. 같은 목표를 유지하고 정의의 보고 요건만 제거한 뒤 로드·수령을 검증한다.
2. 현재 정의가 보고를 요구하지 않고 저장된 회차가 완료·미보고라면, 복원 시 그 회차를 보고 요건 충족 상태로 정리하고 진단을 남긴다. 회차·누계·지급 이력을 유지한다. 이미 보고·수령을 완료한 기록은 그대로 보존한다.
3. 복원 과정에서 `TALK_TO_NPC`, `COMPLETE_QUEST` 등 과거 사건을 다시 보고하거나 업적·보상을 자동으로 발생시키지 않는다. 구조적으로 잘못된 v6는 기존처럼 실패한다. 보고가 여전히 필요한 회차는 보고 전 수령할 수 없고, 아직 미완료인 회차는 보고 완료로 바뀌지 않는다.

**완료 조건** · 원본 로드가 파일을 다시 쓰지 않는다. 로드 후 명시적으로 한 번만 수령할 수 있고, 저장·재로드와 v21 snapshot 왕복에서도 같은 회차 상태가 유지된다.

## 7. S5.1-06 v21 기준선의 고유 레코드 검증

대상은 `QuestBaselineBatch.record_quest()`·`finish()`, `QuestReplicationService._receive_baseline_` 수신 경로, `GameSession.retain_quest_mirrors()`다.

1. 같은 `(owner_player_id, quest_id)` 키를 두 번 넣고 기대 개수 2로 종료하는 기존 실패를 재현한다. 개수에는 검증된 고유 레코드만 포함하고, 중복은 완료 근거와 두 번째 변경 통지에 사용하지 않는다.
2. 불완전하거나 무효인 배치에 대해 `baseline_completed`와 미러 정리를 호출하지 않는다. 고유 레코드가 모두 수신된 정상 배치에서만 정리한다. DTO·RPC 형태와 업적 owner 검사는 유지한다.
3. 0건 정상 완료, 누락, 중복, 잘못된 owner·세션, 지연된 배치, 재접속 세대 교체와 후속 정상 배치를 테스트한다. 반복·지연 레코드가 유효한 미러를 덮거나 더 최신 revision을 지우지 않는지도 확인한다.

**완료 조건** · 중복 1개를 추가해도 고유 1개를 기대 2개 완료로 오판하지 않는다. 기존 미러가 보존되고 후속 정상 배치는 완료된다. 실제 ENet에서 2·3·4인에게 공유 및 본인 상태만 복제된다.

## 8. 검증 순서와 원격 게이트

1. 수정 전 최소 재현 6개와 Project Check 기준선을 남긴다. 수정 후 같은 테스트를 기존 Runner에 등록한다. 기본 경로는 운영 코드의 실제 제작·귀환·수락·수령·저장·복제다. 정상 ENet에서 관측되지 않은 기준선 중복은 별도 모델 또는 수신 경로 fixture로 검증한다.
2. 집중 실행은 `--event-producers-only`, `--event-transactions-only`, `--save-v6-only`, `--achievement-only`, `--quest-intents-only`, `--protocol-v21-only`와 관련 도메인·보상 거래 테스트를 사용한다.
3. 전체 `python tools/check_project.py --godot <Godot 4.7.2 실행 파일>`로 import, 콘텐츠 37, Sprite Pipeline, 전체 Runner, 재시작 write/read, 부팅을 확인한다. Windows 실제 창의 Compatibility와 D3D12 Forward+에서 Save·Quest Journey·Inventory UI를 실행한다. ENet은 실제 프로세스 2·3·4인 local, restart 2인 valid/invalid와 3인 valid, authority, protocol mismatch, reconnect/ready baseline을 필수로 검증한다. 나머지 변경 영향 하네스는 `CLAUDE.md`를 따라 별도 프로세스로 순차 실행한다.
4. 새 수정 코드 SHA의 원격 workflow에서 Linux headless, Windows build·editor E2E, EXE content/ENet, headless/rendered lifecycle, 종합 windows-demo 7개와 전체 conclusion을 확인한다. `b91491e` run [48308034186](https://github.com/wolfy03/ReturnToCage/actions/runs/48308034186)의 attempt 2 성공과 문서만 추가한 `509fa17` run [48310856545](https://github.com/wolfy03/ReturnToCage/actions/runs/48310856545)의 2인 roster 및 종합 게이트 실패를 둘 다 보존한다. 2인·3인 roster 실패의 비슷한 서명만으로 원인이나 회귀 여부를 단정하지 않는다.
5. 엔진 종료 문제는 [known_issues.md](known_issues.md)를 적용한다. 해당 프로세스의 접근 위반 코드·필수 성공 마커·별도 실패 부재가 함께 확인될 때만 `KNOWN_ENGINE_CRASH`로 분류한다. STEP 5의 authority 2·3인 종료 타임아웃은 별도 프로세스 결과다. 최초 실패, 재실행 결과와 전체 하네스 판정을 각각 남긴다. 원래 실패를 성공으로 덮거나, 대상 SHA가 다른 증거를 현재 게이트로 사용하지 않는다.

## 9. 결과물과 종료

- 커밋은 거래 경계, 저장·지급 이력, 신호·기준선, 결과 문서처럼 검토 가능한 단위로 구성한다. 기존 feature 브랜치를 사용하고 master 병합과 force push는 하지 않는다. 원격 게이트는 권한이 있는 feature 브랜치의 push를 통해 확인한다.
- `docs/quest_achievement_step5_stabilization_report.md`에 기준·최종 SHA, 변경 파일, 각 결함의 수정 전·후 재현, 실제 저장 내용, 테스트 결과, 원격 run·attempt·SHA·conclusion, 최초 실패·재실행, 남은 위험을 작성한다. 기준 보고서의 통과 사실은 유지하고 이번 검토·수정 결과로 연결한다.
- `S5.1-01`~`S5.1-06`과 전체 Project Check, Windows 실제 창, 실제 ENet, 저장/프로토콜 호환, 원격 CI, 최종 자체 리뷰를 각각 `PASS / FAIL / NOT_RUN / N/A`로 기록한다. 실행이나 근거가 없는 항목은 `PASS`로 쓰지 않는다.
- **STEP 6 READY**는 6건 모두 검증 완료, 저장·보상 일관성과 owner 분리 유지, 필수 로컬 검사 및 최종 수정 SHA 원격 전체 conclusion `success`를 충족할 때만 기록한다. 검증을 못 했으면 구체적 차단 사유와 재개 조건을 적는다. 결과 보고 후 이 단계에서 종료한다.
