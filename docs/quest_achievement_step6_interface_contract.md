# ReturnToCage — STEP 6 퀘스트·도전과제 GUI 연동 계약

## 준비 상태와 데이터 조회

`QuestReplicationService`는 `Boot/NetworkServices`에 있으며 `quest_replication_service` 그룹에서 찾을 수 있다. `sync_state()`는 `NOT_STARTED`, `SYNCHRONIZING`, `READY`, `FAILED` 중 하나를 반환한다. 실패 상세는 `sync_failure_reason()`으로 읽는다. 원격의 world-ready는 월드 입력을 위한 상태다. 저널과 NPC 선택 화면은 별도의 퀘스트 baseline-ready를 사용한다. 오프라인과 호스트는 유효한 권위 세션에서 바로 읽을 수 있다.

`ContentRegistry.all_definitions()`에서 정적 퀘스트·도전과제 ID를 열거하고 다음 표시 데이터를 읽는다.

| 대상 | 읽기 API와 의미 |
|---|---|
| 퀘스트 행과 세부 정보 | `quest_view(quest_id)`는 로컬 본인 기준으로 ID·제목·설명·scope·repeatable·run·stage·목표 배열을 반환한다. 아직 시작하지 않은 run은 0, stage는 -1이다. 완료 상태의 stage는 정의의 단계 개수다. 목표에는 `id`, `stage`, `type`, `target_id`, `required`, `progress`가 있다. |
| 퀘스트 동작 | `can_accept`, `report_available`, `claim_available`, `requires_report`, `reported`, `reward_claimed`, `offer_npc`, `report_npc`를 읽는다. `claim_available`은 진행 상태와 보고 요건을 반영하며 가방·창고 용량이나 NPC 거리의 권위 승인은 요청 결과에서 확인한다. `next_quest_step()`은 기존 Milo 단축 동작이 사용할 다음 단계 후보다. |
| 업적 | `achievement_view(achievement_id)`는 `AchievementSystem.presentation_for()`를 로컬 소유자로 호출한다. `unlocked`, `unlocked_at_utc`, `reward_status`, 조건 표시값을 사용한다. `concealed`인 숨김 업적에는 제목·설명·조건을 표시하지 않는다. 조건이 이벤트 발생형이면 해당 조건의 표시를 단발 여부로 해석한다. |
| 소유권 | PERSONAL은 자신의 영속 `player_id`로만 조회한다. PARTY·WORLD는 공용 QuestState다. 서버가 가진 다른 플레이어의 canonical 상태를 로컬 GUI가 조회하거나 표시하지 않는다. |

조회 결과는 표시용이다. `QuestState`, `AchievementState`, 인벤토리, shared progression을 GUI에서 직접 수정하지 않는다. 읽기 뷰를 캐시한다면 세션 및 로컬 월드 변경 때 폐기한다.

## 요청과 응답

| 동작 | 호출 |
|---|---|
| NPC와 대화 열기 | `request_talk(npc_id)` |
| 수락·보고·수령 | `request_quest_action(action, quest_id, expected_run)` |
| 도전과제 보상 | `request_achievement_reward(achievement_id)` |

호출이 보낸 요청의 sequence를 반환한다. 0은 보내지 못한 경우다. 대화 화면은 TALK의 `command_completed(result)` 성공 이후에만 NPC 선택을 활성화한다. 수락에는 이전 회차 번호를, 보고·수령에는 화면이 읽은 현재 회차 번호를 사용한다. `QuestIntentResult`는 `sequence`, `action`, `target_id`, `expected_run`, `success`, `code`, `message`를 제공한다. 동기 완료도 가능하므로 먼저 구독하고, 호출 후 `is_intent_pending(sequence)`로 상태를 확인한다.

- 구조화된 결과의 지원 여부는 `supports_intent_results()`로 읽고 `intent_support_changed(supported)`를 구독해 갱신한다. 이 지원 표시는 baseline 완료 직후에 도착할 수 있다. 기본 v21 요청·baseline RPC는 동일하다. 새 호스트는 기존 settlement 결과 RPC의 예약된 타입으로 기능을 알린다. 구버전 v21 클라이언트는 타입 범위 밖 결과를 무시하고 기존 텍스트 알림을 받는다. 구버전 호스트는 기능을 알리지 않으므로 새 GUI의 구조화된 요청은 비활성화한다. 기존 Milo 단축 요청은 텍스트 알림으로 사용할 수 있다.
- 결과는 같은 세션·transport·월드의 pending 요청에만 적용된다. `is_intent_pending()`으로 같은 버튼의 중복 요청을 차단하고, `cancel_intent(sequence)`로 로컬 추적을 닫는다. 취소나 타임아웃은 서버에서 요청 또는 지급이 취소됐다는 의미가 아니다.
- `ok`는 성공이다. `run_changed` 또는 `stale_world`는 최신 화면 상태를 읽은 다음 새 요청을 만든다. `reward_inventory_rejected`는 공간이나 거래 제약을 해결한 뒤 플레이어가 명시적으로 재시도한다. `reward_content_unavailable`은 콘텐츠 복구까지 업적 보상 대기를 보여준다. `cancelled`와 `timed_out`은 처리 결과 미확정이다. 텍스트 `message`는 화면에 표시하며 문자열을 분류에 사용하지 않는다. 기타 거절은 최신 상태와 서버의 오류 표시를 확인한다.
- NPC 문맥은 권위 서버의 승인과 현재 attachment·월드·거리로 판정한다. 기존 서버 문맥은 이탈 후 복귀만으로 만료되지는 않으며 각 명령이 현재 거리를 다시 검사한다. 창을 닫으면 pending 추적과 `clear_conversation_view()`로 로컬 문맥을 비운다. 다음 창은 새 TALK부터 시작한다. 별도 닫기 RPC나 자동 재지급은 없다.
- 정상 호스트는 상태 snapshot을 해당 변경의 결과 이전에 같은 reliable 채널로 보낸다. GUI는 결과와 표시 상태를 따로 처리하고, 결과를 받았다는 이유만으로 진행·보상을 직접 변경하지 않는다.

## 갱신과 수명주기

- `QuestReplicationService.sync_state_changed`와 `baseline_completed`로 원격 준비·실패를 표현한다. 정상 baseline은 공유+본인 퀘스트와 빈 경우를 포함한 본인 업적 1건을 단일 경계에서 적용한다. 실패하면 마지막 미러가 유지된다. 다음 world-ready나 재접속에서 새 기준선을 받으며 자동 재요청을 반복하지 않는다.
- `GameSession.quest_changed`, `GameSession.achievement_state_changed`로 표시 데이터를 다시 읽는다. 초기 baseline은 모든 모델이 반영된 뒤 변경 신호를 게시한다. 호스트와 오프라인 새 게임·로드 직후에는 `GameSession.session_reset`에서 다시 읽는다.
- 로컬 `GameSession.player_world_changed`, `GameSession.session_reset`와 연결 종료에서 UI를 닫고 선택·대기·이전 결과를 버린다. revision은 같은 transport의 같은 소유 영역에서만 비교한다. 새 호스트가 같은 저장 session ID를 쓸 때에도 새 transport에서 미러가 시작된다.
- 기존 `LocalInputContext`와 인벤토리의 입력 차단 정책을 따른다. 로컬 창은 공유 게임을 정지시키지 않는다. 화면 구독을 닫을 때 해제하고, canonical 상태 관리를 위해 UI 전용 autoload를 추가하지 않는다.

## STEP 6 화면과 신호

`Boot/UILayer/QuestInterface`가 저널과 대화의 표시 상태를 소유한다. K는 퀘스트 일지, L은
도전과제 일지다. NPC 상호작용은 구조화된 결과를 지원하면 TALK만 요청한다. 승인 후
플레이어가 행동을 고른다. 구 v21 호스트에서는 기존 Milo 단축 경로가 실행된다.

`QuestUICommandController`는 호출 전에 대기 상태를 등록한다. 호출 중 받은 동기 결과는
반환된 sequence로 고르고, 후속 결과는 현재 sequence에만 전달한다. 대화 종료에서 서비스의
로컬 generation을 갱신하고 tracking을 취소한다. 게임 권위 거래의 결과는 서버 모델과
복제로 확인한다. 호스트 및 오프라인도 동일한 action/target/run의 실행 중 재진입을 막는다.

`quest_view()`는 상태 이름, 단계 수, 완료·수령 누계, 선행 조건과 보상 표시값을 추가한다.
`achievement_view()`의 concealed 행은 자세한 표시 정보와 보상을 비워 반환한다.
보상 Texture2D를 제외한 화면 DTO는 값으로 구성한다. Quest reward CLAIM에는 현 거주민
대화 문맥이 필요하고, 도메인에는 별도의 수령 NPC 필드가 없다.

초기 baseline을 가져오는 동안 목록을 감추고 동기화 상태 또는 실패 사유를 표시한다.
Toast는 권위 상태 변경과 정상 적용된 live 복제로 새 전이만 큐에 넣는다. 이력의 소유자는
(session ID, transport generation, 로컬 player_id, gameplay event generation)이다. 새 게임·
참가·재접속·로드·세션 종료·콘텐츠 재적재에서는 이력을 버리고 다음 READY 상태를 Toast 없이
초기값으로 읽는다. 같은 소유자의 월드 변경과 이어지는 baseline에서는 이력을 유지하고, READY가
되면 이전 이력과 비교한 새 전이만 Toast로 만든다. 호스트는 귀환의 COMPLETE_ADVENTURE·USE_ITEM
사실을 월드 변경 뒤에 게시하므로, 원격 클라이언트에서는 이 전이가 baseline에만 나타난다.
추적 선택과 Toast 큐는 해당 사용자 화면의 런타임 상태다.

## STEP 6.1에서 정한 표시 규칙

- **수락 버튼**: EXPLICIT는 승인된 모든 거주민 대화, NPC는 `offer_npc`, AUTO는 없음. 보고 NPC는 수락 위치를 제한하지
  않는다. 버튼은 이 위치 규칙과 `can_accept`를 모두 만족할 때만 나오고, 권위가 다시 판정한다.
- **Toast 수명**: 표시 중인 Toast와 대기열은 세션에 속한다. 월드 변경·동기화·콘텐츠 재적재에서는 유지하고, 새 세션이나 이력
  소유자가 바뀔 때만 비운다. 대기 8건을 넘는 새 알림은 의도적으로 버린다(진행·보상 기록과 무관).
- **공백 뒤 요약**: 이력은 회차·단계·완료 누계·수령 누계를 비교한다. 한 공백에 여러 회차가 끝났으면 `×2`처럼 누계 증가만
  알리고 회차별 과정을 추정하지 않는다.
- **재평가 달성**: `REEVALUATION` 달성은 모든 peer에서 기록만 하고 Toast를 만들지 않는다.
- **목표 순서**: `quest_view().objectives`는 단계 오름차순, 같은 단계는 작성 순서다. 정의·저장·복제의 순서는 그대로다.
- **PROTECTED_HISTORY**: 활성 상태가 없고 권위 판정이 `archived_history_protected` 또는 `reward_already_claimed`일 때만
  표시한다. 원격 mirror에는 archive가 없으므로 원격의 `can_accept`는 예측이며, 호스트의 거절 사유를 대화 상태줄에 보여 준다.
- **수락 거절 code**: `quest_already_started`, `run_limit_reached`, `reward_already_claimed`, `archived_history_protected`,
  `prerequisite_incomplete`, `parent_reward_unclaimed`, `run_changed`. 기존 결과 형식의 `code` 값이므로 Protocol은 v21 그대로다.
- **모달**: 저널·대화를 열면 `item_windows` 그룹의 `close_all()`로 인벤토리·장비 창과 Tooltip을 닫는다. 이미 보낸 아이템 요청은
  취소하지 않는다. 새 화면이 입력을 점유한 뒤 이전 화면을 정리하므로 전환 중 조작이 풀리지 않는다. 아래 화면으로 가는 키보드
  포커스는 모달의 닫기 버튼으로 옮긴다.

## STEP 6.2에서 정한 표시 규칙

- **가려진 Toast**: 저널·대화가 열려 있는 동안 피드를 보류한다(`QuestHUDFeed.set_held`). 표시 중이던 Toast는 남은 시간을 그대로
  둔 채 숨기고, 새 알림은 같은 8건 대기열에서 기다린다. 화면 사이를 전환하는 동안에는 풀리지 않고, 모두 닫히면 남은 시간부터 이어진다.
- **포커스 범위**: 모달 안의 컨트롤만 포커스를 가진다. 같은 레이어의 실행 버튼도 아래 화면으로 본다. 더 높은 레이어의 창은 자기
  포커스를 유지한다. 예약된 포커스 이동은 요청한 화면에서만 유효하다.
- **주민 대화 순서**: 보고·수령할 수 있는 것, 수락할 수 있는 것(메인 먼저), 진행 중, 잠김·완료 순이다. 같은 순위는 ID의 글자순이다.
- **읽을 수 없는 퀘스트**: live 또는 기준선에 이 빌드가 모르는 퀘스트가 있으면 동기화 상태를 FAILED로 바꾸고 사유를 표시한다.
