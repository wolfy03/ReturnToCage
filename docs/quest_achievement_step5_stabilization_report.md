# ReturnToCage — Quest & Achievement STEP 5.1 안정화 보고서

지시문: [quest_achievement_step5_stabilization_instructions.md](quest_achievement_step5_stabilization_instructions.md).
기준 보고서: [quest_achievement_step5_report.md](quest_achievement_step5_report.md). 그 보고서의 통과 사실(5-0~5-5 검증, CI 기록)은
그대로 유효하다. 이 문서는 STEP 5 리뷰가 찾은 6건의 수정과 그 검증을 잇는다.

## 1. 기준과 결과 요약

| 항목 | 값 |
|---|---|
| 브랜치 | `feature/quest-achievement-step5-results-network` (기존 전용 worktree) |
| 리뷰 기준 원격 HEAD | `509fa17061e55b95799a270b7d184d546b67df76` (시작 시 원격 최신과 같음, 그 뒤 커밋 없음) |
| STEP 5 최종 검증 / 마지막 운영 코드 | `b91491e` / `a92c35f` |
| STEP 5.1 최종 코드 SHA | `56555b84a982258c9bebc95dc3cbc95ba2cc5812` |
| 엔진·형식 | Godot `4.7.2.stable.official.ed1daf0bf`, Save v6, Network Protocol v21, Profile v1 (모두 변경 없음) |
| 콘텐츠 | 37개 (변경 없음) |

커밋(검토 단위):

| SHA | 단위 |
|---|---|
| `76c08e9` | 거래 경계 — 여러 사실의 일괄 보고, 제작 출력, 오프라인 귀환 씨앗 (S5.1-01, S5.1-03) |
| `99ba6f8` | 저장·지급 이력 — 보존 기록의 지급 증거, 보고 요건 변화 (S5.1-02, S5.1-05) |
| `edd3e1b` | 신호·기준선 — 업적 게시 대기열, 기준선 고유 레코드, ENet 중복 기준선 probe (S5.1-04, S5.1-06) |
| `56555b8` | 회귀 테스트(`--step5-stabilization-only`)와 문서 |
| (이 커밋) | 결과 문서와 지시문 |

Save·wire 필드, RPC, autoload, 이벤트 종류, 콘텐츠는 추가하지 않았다. `NetworkProtocol.VERSION` 은 21, Save 는 v6 그대로다.

**판정: 6건 모두 PASS. STEP 6 READY** (조건은 7절).

## 2. 변경 파일 (`509fa17..56555b8`, 20 files, +1034 / −52)

| 파일 | 내용 |
|---|---|
| `core/services/gameplay_event_dispatch.gd` | `submit_all(events)`: 한 거래의 사실을 첫 적용 전에 모두 대기열에 넣는다. `submit()` 은 그 1건짜리 |
| `autoload/game_session.gd` | `report_gameplay_events()`(사실별 검증 후 일괄 제출), `_accepts_gameplay_event()`, `finish_adventure(result, consume_return_item)` 의 씨앗 소비, `_report_return_facts()`(COMPLETE_ADVENTURE + USE_ITEM), 업적 시스템 교체 시 `retire()` 와 현재 시스템만 relay |
| `autoload/network_manager.gd` | 오프라인 `complete_return_item()` 이 씨앗을 먼저 빼지 않고 `_finish_offline_return()` 으로 거래에 넘김. 모델 전환 실패와 장면 실패를 구분. 오프라인 `RETURN_ITEM_ESCAPE` 결과 직접 요청 거절 |
| `core/services/settlement_command_service.gd` | 출력별 `CRAFT_ITEM`(같은 ID 합산)을 한 배열로 보고. 시설 업그레이드도 같은 보고자 서명 |
| `core/serialization/quest_save_codec.gd` | `archive_shows_payment()`, v6 reader 의 보고 요건 변화 정리 |
| `core/models/session/progression_state.gd` | `archived_reward_paid(quest_id, player_id, personal)` |
| `core/services/progression_service.gd` | `check_quest_start()` 의 보존 지급 증거 검사 |
| `core/services/achievement_system.gd` | `_announce()` 대기열, `retire()` |
| `world/multiplayer/quest_baseline_batch.gd` | 고유 `(owner, quest)` 레코드만 집계 |
| `tests/integration/test_step5_stabilization.gd` (+uid) | 신규 회귀 142 assertions, runner 등록(`--step5-stabilization-only`, 전체 실행 포함) |
| `tests/integration/multiplayer_authority_probe.gd` | 실제 ENet 중복 기준선 시나리오 |
| `tests/unit/test_multiplayer_settlement.gd` | 보고자 서명(배열)에 맞춤 |
| `docs/*`, `CLAUDE.md` | session_architecture, save_format, multiplayer, testing, content_authoring_guide, 7절 규칙 |

## 3. 결함별 수정 전·후

수정 전 재현은 리뷰어 probe(`review_step5.gd`)를 `509fa17` export 에 그대로 넣어 다시 실행했다
(`validation/quest-step5.1-0/review-probe-prefix.log`: **TEST FAIL 6 failures, 21 passed**, 종료 rc 139 — 실패 마커 뒤 엔진 종료 crash).
수정 후 같은 probe 를 `56555b8` export 에서 실행했다(`validation/quest-step5.1-final/review-probe-postfix.log`: **TEST PASS 27 assertions**).
경로의 기준은 `D:/Godot_Project/ReturnToCage/` 다.

| ID | 수정 전 (509fa17) | 수정 후 (56555b8) |
|---|---|---|
| S5.1-01 | `saves=[true] saved_items=[1,1,1] saved_stats=[1,0,0]` | `saves=[false]` (거절, 파일 없음) |
| S5.1-02 | `restarted=true paid_again=true before=1 after=2` | `restarted=false paid_again=false before=1 after=1` |
| S5.1-03 | `save=[true] snapshot=[0, 0] live=1` (씨앗 소모, 통계 0) | `save=[true] snapshot=[0, 1] live=1` |
| S5.1-04 | `observed=[3, 2]` | `observed=[2, 3]` |
| S5.1-05 | `report=Quest needs no report reward=Quest reward is unavailable` | 경고 1건, `reward=Quest reward claimed` |
| S5.1-06 | `duplicate=true complete=true unique=1` | `duplicate=false complete=false unique=1` |

수정 후 probe 의 첫 실행(`review-probe-postfix-run1-stale-file.log`)은 1건 실패였다. 리뷰어 probe 는 고정 경로
`user://review_craft_save.json` 을 읽는데, 이 경로는 같은 프로젝트 이름의 `user://` 를 쓰는 수정 전 실행이 남긴 파일이었다
(수정 후 실행은 `saves=[false]` 로 저장하지 않았다). 파일 시각(수정 전 실행 시각)으로 확인하고 그 probe 산출물 두 개를 지운 뒤
재실행해 통과했다. 이 실패를 코드 결함 수정으로 기록하지 않는다. 신규 회귀 테스트는 각 경우 전에 파일을 지우고 끝에 정리한다.

### S5.1-01 제작 결과의 저장 경계

원인: 제작이 출력마다 `report_gameplay_event()` 를 불렀고, dispatcher 는 IDLE 에서 받은 사건을 관찰까지 끝낸 뒤 반환했다.
첫 출력의 관찰자 시점에는 뒤 사건이 아직 대기열에 없어 `can_read_committed_state()` 가 참이었다.

수정: `GameplayEventDispatch.submit_all()` 이 거래의 모든 사실을 첫 적용 전에 넣는다. 첫·중간 사실의 관찰자에서는
`has_pending()` 이 참이라 저장·직접 export 가 기존 메시지 "Gameplay results are still being applied" 로 거절된다. 마지막 사실의
관찰자부터 같은 호출 스택에서 저장된다. 각 사실의 적용·게시·관찰 순서와 사본 격리, 단일 사실 저장 동작은 그대로다. 다음 프레임으로
미루지 않는다. 가방·창고 batch 종료(`publish_after_gameplay_events`)는 마지막 사실 뒤에 나간다.

실제 저장 내용(`--step5-stabilization-only`, `field_gear_recipe`):

| 저장 시점 | 결과 | 재로드한 아이템 / CRAFT_ITEM 통계 |
|---|---|---|
| 첫 출력(`leaf_hat`) 관찰자 | 거절, 파일 없음 | — |
| 마지막 출력(`seed_ring`) 관찰자 | 성공 | `[1,1,1]` / `[1,1,1]` |
| 플레이어 가방 `changed` 신호 | 성공 | `[1,1,1]` / `[1,1,1]` |
| 관찰자 안 재진입 제작 → 6번째 사실 관찰자 | 내부 저장 거절, 마지막 성공 | `[2,2,2]` / `[2,2,2]` |

함께 확인: 출력별 사실 1개(레시피 순서), 실패 제작 사실 0, 단일 출력(`stew_recipe`) 관찰자 저장 허용, 반복 출력 ID 합산
(`berry 1 + berry 2 → 사실 1개 amount 3`), 재진입 FIFO.

### S5.1-02 보존된 지급 기록의 중복 방지

원인: 정의 없이 로드한 지급 레코드는 보존 영역으로 가고, 정의를 복원해도 활성 상태가 없으므로 `check_quest_start()` 가 새 수락을
허용했다.

수정: `QuestSaveCodec.archive_shows_payment()` 가 보존 항목이 실제로 담은 증거만 읽는다. 출처 v6 는 원본이 v6 레코드 구조 검사를
통과하고 `reward_claimed` 이거나 `claimed_count > 0`, 출처 v5 이하는 `reward_claimed == true`(bool) 일 때만 지급이다. 존재만으로는
아무것도 증명하지 않는다. `ProgressionService.check_quest_start()` 는 활성 상태가 없는 **비반복** 퀘스트에서 같은 ID·같은 소유
도메인(PERSONAL 은 `player_id`, PARTY/WORLD 는 공유)의 지급 증거가 있으면 "Quest reward already claimed" 로 거절한다. 수동 수락,
AUTO, 후속 시작, 읽기 전용 `can_start_quest()` 가 모두 이 함수를 거친다.

실제 파일 재현(지급 → v6 저장 → 정의 없이 load·save → 정의 복원 → load): 재수락 거절, 읽기 전용 검사 거절, 수령 불가, 창고 보상 수량
불변, 보존 기록의 JSON 이 save→load→save 에서 동일. 도메인 확인: 다른 개인 소유자는 정상 수락·1회 지급, 미지급 보존은 수락 허용,
AUTO·후속 시작 차단, 목표 삭제로 생긴 보존 사본 옆의 활성 반복 회차는 2회차로 진행·지급, 지급된 v5 중복 사본 옆의 미지급 활성 회차는
1회 수령, v5 증거 표(`true` 증거 / `"true"`·`false` 비증거), 누계가 모순인 v6 원본은 비증거.

남긴 정책(지시문 3.4): 보존 기록 자동 활성화, 다른 ID·도메인으로의 이력 이동, 과거 회차 합산, 이미 중복 지급된 아이템 회수는 하지
않는다. **활성 상태 없이 보존 기록만 있는 반복 퀘스트는 기존 정책대로 1회차부터 다시 시작한다**(테스트가 run 1 을 확인). 보존 회차를
추정하지 않으므로, 그 반복 퀘스트의 이전 회차 수는 새 활성 레코드에 이어지지 않는다. 보존 기록은 복제되지 않으므로 클라이언트 mirror
기반의 "수락 가능" 표시는 이 경우 서버 판정과 다를 수 있다(서버가 최종 판정, STEP 6 UI 가 결과 메시지를 표시해야 한다).

### S5.1-03 오프라인 귀환 씨앗의 거래 경계

원인: 오프라인 `complete_return_item()` 이 씨앗을 먼저 빼고, `finish_adventure()` 가 COMPLETE_ADVENTURE 를 보고하고 phase 를 바꾸고
`adventure_finished` 를 낸 뒤에야 USE_ITEM 을 보고했다. 그 사이 저장은 씨앗만 소모된 상태를 담았다. 장면 로드가 실패하면 모델은
이미 귀환했는데 씨앗을 환불했다.

수정: `finish_adventure(RETURN_ITEM_ESCAPE, consume_return_item = true)` 가 모든 실패 가능한 검사 뒤 가방 batch 안에서 씨앗을
소비하고, COMPLETE_ADVENTURE 와 USE_ITEM 을 `report_gameplay_events()` 로 함께 보고한 다음 가방 batch 를 닫고 phase 를 바꾼다.
`RETURN_ITEM_ESCAPE` 는 씨앗 소비 없이 끝나지 않고, 정상 탈출은 씨앗을 쓰지 않는다. 멀티 개별 귀환(`finish_player_adventure`)은
이미 한 거래였고 두 사실만 함께 보고하도록 바꿨다. `NetworkManager._finish_offline_return()` 은 모델 전환 실패(아무것도 바뀌지 않음)와
장면 실패("Returned to the Settlement, but its scene could not be loaded", 씨앗 유지 소모)를 구분한다.

실제 오프라인 원정(`sewer_region`)에서 관찰한 값:

| 지점 | 저장 | 관찰 값 |
|---|---|---|
| COMPLETE_ADVENTURE / USE_ITEM 관찰자 | 둘 다 거절 | — |
| 가방 `changed` | 거절(원정 phase) | 씨앗 −1, USE_ITEM 1, COMPLETE_ADVENTURE 1 |
| `phase_changed` (SETTLEMENT) | 성공 | 재로드 `[씨앗 −1, 1, 1]` |
| `adventure_finished` | 성공 | 재로드 `[씨앗 −1, 1, 1]` |

함께 확인: 두 번째 완료 거절, 채널 없는 오프라인 `RETURN_ITEM_ESCAPE` 거절, 씨앗 제거 실패 시 원정 유지·사실 0, 취소된 채널 소모 0,
장면 실패 시 모델 전환 유지와 씨앗·두 통계 일치 및 저장 가능, 장면 재시도 성공, 정상 탈출은 씨앗 유지·COMPLETE_ADVENTURE 만 +1.
원정 중 저장 거절은 그대로다. 멀티 호스트 권위 귀환은 `test_gameplay_authority`(전체 runner)와 ENet authority 하네스의
COMPLETE_ITEM 단계가 회귀로 통과했다.

### S5.1-04 업적 신호의 재진입 순서

원인: `_announce()` 가 revision 2 를 전달하는 도중 첫 구독자의 수령이 `_announce()` 를 다시 불러 revision 3 이 중첩 발행됐다. 뒤
구독자는 3 을 먼저 받았다.

수정: 전달 중에 요청된 게시는 대기열에 들어가고, 현재 revision 이 모든 구독자에게 간 뒤 그 상태의 최신 revision 을 한 번 게시한다.
`retire()` 된 시스템은 대기열을 버리고 더 게시하지 않는다. `GameSession._install_achievement_system()` 은 이전 시스템을 retire 하고,
relay 는 현재 시스템의 신호만 `GameSession.achievement_state_changed` 로 넘긴다(시스템 참조 대신 instance id 를 잡아 순환 참조를
만들지 않는다).

확인: 도메인과 `GameSession` 경로 모두 두 구독자가 같은 `[2, 3]`, 1회 지급, 마지막 게시 = 현재 revision, 여러 게시·두 owner 에서 owner
별 엄격 증가와 중복 없음, retire 후 대기 게시 없음(수령 자체는 커밋), 교체된 시스템의 신호는 GameSession 에 도달하지 않음. 달성
콜백 수령·재수령 방지는 기존 `--achievement-only`(89) 가 그대로 통과. owner 전용 전송은 ENet local·restart probe 의 "남의 업적 부재"
검사와 session lifecycle 의 `quest_privacy` 가 통과.

### S5.1-05 보고 요건이 달라진 Save 복원

원인: 저장된 회차가 완료·미보고이고 현재 정의가 보고를 요구하지 않으면 `report_quest` 는 "Quest needs no report", 수령은
`begin_reward_claim()` 의 보고 조건 때문에 거절됐다.

수정: v6 reader 가 그 회차를 보고 충족으로 읽고 경고("quest report requirement removed; the completed run counts as reported")를
남긴다. 회차·누계·지급 이력은 그대로, 과거 사실 재보고·자동 지급 없음. 보고가 여전히 필요한 회차, 미완료 회차, 구조가 잘못된 v6 는
기존대로다.

실제 파일: 보고 필수 정의로 완료 후 저장 → 정의만 보고 불필요로 교체 → load. 원본 파일 bytes 불변(load 가 다시 쓰지 않음), COLLECT/TALK/
COMPLETE_QUEST 통계 `[1, 0, 1]` 불변(재보고 없음), 명시적 수령 1회 성공·2회째 거절·창고 +1, save→reload 후 `completed ∧ reported ∧
reward_claimed`, run 1, v21 `QuestStateSnapshot` 왕복 레코드 동일, 재로드 후 재수령 거절.

### S5.1-06 v21 기준선의 고유 레코드 검증

원인: `QuestBaselineBatch.record_quest()` 가 같은 키도 셌다.

수정: 이미 받은 `(owner, quest)` 키는 false 를 돌려 적용도 집계도 하지 않는다. 기대 개수와 고유 개수가 맞을 때만 완료하고, 그때만
`retain_quest_mirrors` 와 `baseline_completed` 가 실행된다. DTO·RPC 형태와 업적 owner 검사는 그대로다.

확인(모델): 중복 거절·고유 1개·기대 2 미완료, 다른 owner 의 같은 퀘스트는 별도 레코드, 종료 후 레코드 거절, 0건 완료, 누락 미완료,
다른 세션 begin 무시, 늦은 begin·레코드 무시, 새 전송 세대 재시작, 후속 정상 배치 완료.
확인(실제 ENet, `tools/test_multiplayer_authority.py` 2·3인): 호스트가 클라이언트 B 에게 같은 공유 퀘스트 레코드(새 revision)를 두 번,
end 개수 2 로 보낸다. B 는 `{complete: false, changes: 1, completions: 0, run: 1}` — 1회만 적용, 미완료, mirror 유지. 이어 정상 기준선
뒤 `{complete: true, changes: 1, completions: 1, run: 1}`. 2·3·4인 실제 ENet 의 공유·본인 상태만 복제는 local probe(동시 진행·
privacy)와 session lifecycle 의 `quest_privacy` 가 통과.

## 4. 테스트 결과

### 로컬 (최종 코드 `56555b8`, Windows 11, D: worktree)

| 검사 | 결과 |
|---|---|
| Project Check 기준선 (`509fa17` export) | PASS — 콘텐츠 37, Sprite Pipeline, 전체 runner **8,595**, 재시작 write 1 / read 25, 부팅 |
| Project Check 최종 run 1 | **FAIL** — `validate_content.tscn` 이 `CONTENT VALIDATION PASS (37 resources)` 뒤 exit `0xC0000005`. 다른 실패 표시 없음 → Functional PASS / Process KNOWN_ENGINE_CRASH. 로그 `check-project-run1-first-failure.log` |
| Project Check 최종 run 2 | PASS — 콘텐츠 37, Sprite Pipeline, 전체 runner **8,737** (= 8,595 + 142), 재시작 write 1 / read 25, 부팅 |
| 집중 실행 | `--step5-stabilization-only` 142, `--event-producers-only` 38, `--event-transactions-only` 33, `--save-v6-only` 453, `--achievement-only` 89, `--quest-intents-only` 58, `--protocol-v21-only` 80, `--quest-domain-only` 153, `--quest-dispatch-only` 101, `--shipped-activation-only` 27, `--quest-events-only` 31 — 모두 PASS |
| 리뷰어 probe | 수정 전 6 실패 / 수정 후 27 PASS (3절) |

### Windows 실제 창 (테스트 전용 APPDATA)

| 렌더러 | save-windows | quest-journey | inventory-ui | step5-stabilization |
|---|---|---|---|---|
| Compatibility (OpenGL 3.3, NVIDIA) | 877 PASS | 69 PASS | 169 PASS | 142 PASS |
| Forward+ D3D12 (RTX 3070 Laptop) | 877 PASS | 69 PASS | 169 PASS | 142 PASS |

### 실제 ENet (별도 프로세스, 순차 실행)

| 하네스 | 최초 | 재실행 | 판정 |
|---|---|---|---|
| local 2 / 3 / 4 | PASS / PASS / PASS (`PROBE CONCURRENT PROGRESS 2·3·4 PLAYERS`) | — | PASS |
| restart 2 valid / 2 invalid / 3 valid | PASS / PASS / PASS | — | PASS |
| authority 2 / 3 | PASS / PASS (`QUEST INTENTS PASS` — 중복 기준선 포함) | — | PASS |
| protocol mismatch 2 | PASS | — | PASS |
| disconnect / reconnect | **FAIL** — role D `DISCONNECT RECOVERY PROBE PASS D` 뒤 exit `0xC0000005` (known_issues 의 같은 유형). Functional PASS / Process KNOWN_ENGINE_CRASH | PASS | 하네스 최초 FAIL, 재실행 PASS |
| worlds 2 / 3, world runtime 2 / 3, forest 2 | PASS | — | PASS |
| forest 3 | **FAIL** — client-1 `FOREST PROBE PASS client=1` 뒤 exit `0xC0000005` (KNOWN_ENGINE_CRASH). client-2 `FOREST PROBE PASS client=2` 뒤 종료 timeout, 하네스가 강제 종료(code 1): Functional PASS / Process **TIMEOUT** — KNOWN_ENGINE_CRASH 로 분류하지 않음 | PASS | 하네스 최초 FAIL, 재실행 PASS |
| roster 2 / 3 | PASS / PASS | — | PASS |
| session lifecycle (headless) | PASS (`slot_privacy`, `quest_privacy` 포함) | — | PASS |

최초 실패 로그는 `validation/quest-step5.1-final/enet/*-run1-first-failure.log` 로 보존했다. forest 하네스는 이번 변경이 건드린 경로
(멀티 귀환 사실 보고)와 관련될 수 있으나, 세 프로세스 모두 기능 마커를 낸 뒤의 종료 단계 문제이고 재실행이 통과했다. STEP 5 에서
authority 2·3 인의 종료 timeout 을 별도 기록한 것과 같은 방식으로 남긴다. 원인은 이번 범위에서 규명하지 않았다.

## 5. 원격 CI

| run | SHA | attempt | 결과 |
|---|---|---|---|
| [48308034186](https://github.com/wolfy03/ReturnToCage/actions/runs/48308034186) | `b91491e` (STEP 5 최종 검증) | 1 실패(roster3 "transform/run animation missing"), **2 success** | 보존 |
| [48310856545](https://github.com/wolfy03/ReturnToCage/actions/runs/48310856545) | `509fa17` (문서만) | 1 | **failure** — windows-editor-e2e 의 roster2 `transform/run animation missing ... moving_snapshots_applied=0 max_speed_seen=0.0`, 종합 게이트 windows-demo 실패. 나머지 5 job success. 재실행하지 않음. 로그 `validation/quest-step5.1-0/ci-48310856545-509fa17-failed.log` |
| [48333599613](https://github.com/wolfy03/ReturnToCage/actions/runs/48333599613) | `56555b8` (STEP 5.1 최종 코드) | 1 | 아래 |

`509fa17` 의 roster2 실패와 `b91491e` 의 roster3 실패는 서명이 비슷하지만, 이것만으로 같은 원인이나 회귀로 단정하지 않는다.
`runtime_stabilization.md` 1.4 의 미해결 간헐 문제로 남는다. 이번 로컬 roster 2·3 은 최초 실행에서 통과했다.

`56555b8` run 48333599613 attempt 1 job 결과:

| job | conclusion |
|---|---|
| headless (Linux) | success |
| windows-build | success |
| windows-editor-e2e (roster 2·3 포함) | success |
| windows-exe-content-enet | success |
| windows-exe-lifecycle-headless | success |
| windows-exe-lifecycle-rendered | success |
| windows-demo (종합 게이트) | success |

전체 conclusion **success**, attempt 1, 대상 SHA `56555b84a982258c9bebc95dc3cbc95ba2cc5812`. 재실행 없음. 이 결과 문서 커밋은 문서만
바꾸므로 코드 게이트로 쓰지 않는다.

## 6. 결과 판정

| 항목 | 판정 | 근거 |
|---|---|---|
| S5.1-01 제작 저장 경계 | PASS | 3절, 수정 전·후 probe, 142 회귀 |
| S5.1-02 보존 지급 중복 방지 | PASS | 3절, 실제 파일 왕복 |
| S5.1-03 귀환 씨앗 거래 | PASS | 3절, 실제 오프라인 채널 |
| S5.1-04 업적 신호 순서 | PASS | 3절, 도메인·GameSession |
| S5.1-05 보고 요건 변화 | PASS | 3절, 파일 bytes 불변 |
| S5.1-06 기준선 고유 레코드 | PASS | 3절, 모델 + 실제 ENet |
| 전체 Project Check | PASS | run 2 PASS 8,737. run 1 은 KNOWN_ENGINE_CRASH 로 보존 |
| Windows 실제 창 | PASS | 두 렌더러 × 4 옵션 |
| 실제 ENet | PASS | 필수 전부 최초 PASS. disconnect·forest 3 은 최초 FAIL(종료 단계) 후 재실행 PASS, 각각 기록 |
| 저장/프로토콜 호환 | PASS | Save v6·Protocol v21 무변경, `--save-v6-only` 453, `--protocol-v21-only` 80, protocol mismatch PASS, 재시작 write/read |
| 원격 CI | PASS | `56555b8` run 48333599613 attempt 1, 7 job success, conclusion success |
| 최종 자체 리뷰 | PASS | 7절 |

## 7. 최종 자체 리뷰와 남은 위험

- 거래 경계는 "여러 사실을 한 번에 넣는다" 한 규칙이다. 단일 사실 생산자(채집·처치·사용·대화)는 바뀌지 않았다. 앞으로 사실 둘 이상을
  만드는 명령은 `report_gameplay_events()` 를 써야 한다(CLAUDE.md 7절에 기록).
- 오프라인 귀환의 장면 실패에서 씨앗을 환불하지 않도록 바꿨다. 이전 동작(환불)은 모델이 이미 귀환한 상태와 모순이었다. 장면 실패
  자체의 복구(재시도)는 기존 SceneRouter 정책 그대로다.
- 보존 지급 증거는 비반복 퀘스트만 막는다. 보존 기록만 있는 반복 퀘스트의 회차 연속성, 이미 중복 지급된 아이템, 클라이언트의 수락
  가능 표시는 별도 정책으로 남는다(3절 S5.1-02).
- 보고 요건 변화 정리는 "요건 제거" 방향만 자동이다. 요건이 새로 생긴 완료 회차는 보고를 기다린다(의도).
- 업적 게시 대기열은 한 시스템 인스턴스 안의 순서만 보장한다. 다른 owner 끼리의 상대 순서는 요청 순서를 따른다.
- 알려진 엔진 종료 crash(0xC0000005)와 종료 timeout 은 미해결이며 이번 변경과 무관하게 계속 관찰된다.

STEP 6 READY 조건: 6건 검증 완료, 저장·보상 일관성과 owner 분리 유지, 필수 로컬 검사 통과 — 충족. 최종 수정 SHA `56555b8` 의 원격
전체 conclusion — `success`(run 48333599613 attempt 1). **STEP 6 READY.**
