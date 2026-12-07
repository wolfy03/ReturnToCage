# Quest & Achievement STEP 4 보고서 — Save v6 저장과 복구

작성 2026-12-06 KST. 지시문: [quest_achievement_step4_instructions.md](quest_achievement_step4_instructions.md).
설계 결정 요약은 [시스템 설계 변경 이력](quest_achievement_system_design.md) "2026-12-06 STEP 4" 에 있다.

## 1. 기준과 최종 SHA

| 항목 | 값 |
|---|---|
| 시작 기준 (STEP 3 브랜치 HEAD) | `3482a2e` (코드 기준 `ae07b72`), master 기준 `5a200d7` — 시작 시 원격과 일치, merge-base `5a200d7` 확인 |
| 작업 브랜치 | `feature/quest-achievement-step4-save-v6` (`3482a2e` 에서 분기) |
| 리뷰 보강 | `5d09453` 업적 게시 revision 순서, `ae059d3` 배치 교체 재검증 |
| v6 직렬화·이관 | `9d3ccbb` |
| 복구·호스트 경계 | `23fd937` (마지막 운영 코드 변경), `0f304e5`, `829d54c` (테스트) |
| lifecycle probe 원인 규명 (7.1) | `068cfc6` 진단 출력, `b09983c` join 이 item snapshot 을 기다림 |
| 문서 | `782b5a0`, 이 보고서 커밋 |
| 최종 코드 SHA | `b09983c` (운영 코드는 `23fd937` 이후 불변, 이후는 문서 전용) |
| 버전 | `SaveManager.CURRENT_VERSION = 6`, `NetworkProtocol.VERSION = 20`(유지), profile 1(유지), Godot `4.7.2.stable.official.ed1daf0bf` |

`3482a2e` 의 원격 CI [47559479469](https://github.com/wolfy03/ReturnToCage/actions/runs/47559479469) 는 Windows editor import 접근 위반으로 실패했고,
`00f0f4a` 의 [47557896094](https://github.com/wolfy03/ReturnToCage/actions/runs/47557896094) 는 attempt 2 에서 7 job 성공이다(지시문 기록 그대로 유지).

### 수정 전 기준선

격리 `APPDATA` 에서 Project Check. 첫 실행은 `--editor --quit` 이 성공 marker 전에 `0xC0000005` 로 끝났다(**UNKNOWN_NATIVE_CRASH**,
`validation/quest-step4-0/baseline-project-check.log` 보존). 재실행 PASS: Resource **37**, Test Runner **7,948**, restart write/read **1/25**
— 지시문의 비교 기준과 같다.

## 2. 4-0 STEP 3 리뷰 보강

| 결함 | 수정 전 재현 | 수정 | 수정 후 |
|---|---|---|---|
| 업적 게시 revision 역행 | unlock 콜백이 즉시 수령하면 `[3, 2]`, 보상 업적 둘이면 `[4, 5, 3]` 순으로 게시(`validation/quest-step4-0/before-fix-achievement.log`) | `AchievementState.published_revision`(런타임 전용)과 `AchievementSystem._announce()`: 더 새로운 revision 만, 표시 후 emit. `publish_changes()`·`claim_reward()` 가 공유. 사본·단일 수령 잠금 유지 | 단일·복수 달성, 콜백 수령, 가방 신호 재수령 모두 단조 증가·마지막 게시 = 최종 revision·1회 지급·COLLECT 통계 없음 (`test_achievement_publish_order`) |
| 배치 교체가 기존 정의를 깨도 통과 | `rusty_scrap` 을 퀘스트로, `twig_sword` 내구도를 낮춘 교체 모두 오류 `[]`(`before-fix-batch.log`) | 등록 ID 교체는 같은 정의 클래스만. 종류가 바뀌면 ID 를 지목해 거절. 교체가 있으면 배치 밖 등록 정의 전체를 합성 문맥에서 재검증하고 교체 ID 를 오류에 붙임 | `sewer_supplies`·`default_game_start` 손상이 보고됨, 호환 교체·후보 간 참조 통과, 순환 검출 유지, Registry 불변 (`test_content_batch_replacement`) |

두 보강은 저장 구현과 별도 커밋이다. 공유 완료 후 개인 AUTO 평가 범위는 STEP 5 정책으로 남겼고, 이번 단계의 load·재접속은
AUTO 를 평가하지 않으므로(legacy 규칙, `evaluate_auto_starts` 미호출) 누락된 AUTO 를 소급 발화하는 경로가 없다.

## 3. Save v6 스키마

```text
format_version: 6, saved_at
shared.session / settlement / difficulty / adventure        (v5 그대로)
shared.progression.quests[]           PARTY/WORLD
shared.progression.archived_quests[]
shared.progression.unlocked_* / discovered_escape_points
players[player_id].player_state       (v5 그대로)
players[player_id].personal_progression.quests[]            PERSONAL
players[player_id].personal_progression.archived_quests[]
players[player_id].personal_progression.achievements {stats[], seen[], unlocked[]}
```

- 퀘스트: `{quest_id, run_id, completion_count, claimed_count, completed, reported, reward_claimed, progress_by_objective_id}`. 소유자는 위치가 정한다.
- 업적 통계 키: `{event_type, target_id, all_targets}`. 런타임 `"<type>:<target>"` 과 `"<type>:*"` 버킷이 결정적으로 왕복한다. `reward_status`·`cause` 는 이름.
- 보존 기록: `{quest_id, reason, source_format_version, record}` (`definition_removed`, `unmapped_v5_order`, `objective_removed`, `duplicate_v5_record`).
- 저장하지 않는 것: revision, 게시 revision, peer ID, world ready, dispatcher 큐, 재진입 잠금, 미확보 원정 전리품, 연결·actor 수명.
- 배열은 ID 순으로 정렬되고 보존 기록의 정수는 정규화되어, 같은 상태는 `saved_at` 을 빼면 byte 가 같은 파일이 된다(테스트).

세부는 [save_format.md](save_format.md) "v6 퀘스트 레코드" 이하.

### 적용 경계

| 경계 | 구현 |
|---|---|
| writer | `export_persistent_state()` 가 `to_save_dict_v6()`/`personal_to_save_dict_v6()` 를 쓴다. `has_v5_export_blockers()` 는 v6 writer 를 막지 않고, v5 형태 `export_state()`·`to_save_dict()` 와 v20 `QuestStateSnapshot` 경계로만 남는다 |
| reader | `SessionSnapshot.build_persistent` 가 `format_version >= 6` 이면 엄격한 `restore_v6()`/`restore_personal_v6()` 를 쓴다. 손상은 `fatal_error`, 콘텐츠 변화는 경고 + 보존 |
| 슬롯 보정 | `_validate_save_file()` 의 `legacy_repairs` 는 **원본 버전 < 5** (이전 `< CURRENT_VERSION` 의 의미 유지). `build_persistent()` 의 indexed 슬롯 검사는 `== 5` → `>= 5` |
| 신원 | `_identity_version_error()` 는 원본 v4–v6 만 후보로 쓴다. v1–v3 거절 유지 |
| legacy 규칙 | `QuestSystem.is_protected()`: v5 로 표현 불가한 상태에 legacy 규칙은 진행·시작·수령을 하지 않는다 |
| 부작용 | load·이관·backup 복구·신원 검사는 사건·AUTO·지급·알림을 만들지 않는다(테스트: 사건 0, quest 신호 0, 인벤토리 신호 0) |

## 4. 4-2 이관

v1→v5 단계는 그대로, `SaveV6Migration` 이 v5→v6 한 단계를 더한다. 운영 이관표는 코드(`SaveV5ObjectiveMap`)로 배포되며
테스트 도우미(`tests/fixtures/save_v6_quest_migration.gd`)에 의존하지 않는다. 표는 fixture JSON 과 일치해야 한다(테스트).

### 16개 fixture

16사례 모두 실제 v5 파일로 써서 `SaveManager.prepare_load()`(이관 → 엄격 reader → full staging)를 통과시키고, staged 상태를 fixture
기대값과 비교했다(`test_save_v6_migration_production`). 사례마다 업적 빈 상태, 진단 유무 일치, 파일 불변, v6 재이관 불변,
v5 → v6 저장 → 재로드 안정성을 함께 확인했다. 16/16 일치.

### 네 가지 의도적 차이 (구 v5 로더 대비)

| 사례 | 구 v5 로더 | 생산 v6 이관 |
|---|---|---|
| `objectives_reordered` | 현재 index 로 읽어 upgrade 2→1, collect 1 | v5 순서로 collect 2, upgrade 1 |
| `objective_added_after_claim` | 새 목표 0 → 수령 회차가 미완료로 | 진행 채움, 수령 완료 유지(재지급 불가) |
| `claimed_without_completion` | `reward_claimed ∧ ¬completed` 를 그대로 수용(불변식 위반) | 완료·보고·수령 회차로 보정 |
| `duplicate_records` | 공유 마지막·개인 첫 레코드가 조용히 승리 | 수령 > 완료 > 진행, 동률 첫 항목. 패자는 보존 영역 |

STEP 3 의 `test_save_v6_migration_fixtures` 가 같은 16사례에서 구 로더와의 `same`/`differs` 를 계속 확인한다.

### 목표가 추가된 완료·미수령 레코드

STEP 3 fixture 대로 새 목표는 0 에서 시작하고 완료를 다시 판단한다. 따라서 이관 전 "완료·미수령" 이던 레코드는 미완료가 되어
**새 목표를 채울 때까지 수령 자격을 잃는다**. 수령 완료 레코드는 진행을 채운 닫힌 상태로 남아 재지급되지 않는다.

### 비활성 보존

| 종류 | 처리 | 근거 사례 |
|---|---|---|
| 정의 삭제 | 보존(`definition_removed`) + 경고 | `deleted_definition` |
| v5 순서 기록 없음 | 보존(`unmapped_v5_order`) + 경고 | 운영 표 밖 퀘스트 |
| 목표 삭제 | 활성은 남은 목표로 계속, 원본을 보존(`objective_removed`) | `objective_removed` |
| v5 중복 패자 | 보존(`duplicate_v5_record`) | `duplicate_records` |
| 형식 불명(Dictionary 아님, quest_id 없음) | 버림 + 경고 (fixture 와 같은 활성 결과) | `deleted_definition` 의 `7` |
| 잘못된 스코프 컬렉션 | 버림 + 경고 | `scope_mismatch` (보존 없음을 단언) |

v6 파일에서도 같은 규칙이다(정의 삭제·목표 삭제는 보존, 목표 추가·요구량 감소는 경고와 재판단). 보존 기록은 명시적 매핑 없이
활성 목록, 지급, v5/v20 출력으로 돌아오지 않는다.

### 복구할 수 있는 것과 없는 것

v5 가 증명하는 현재 회차 진행·완료·수령과 소유 도메인은 복구한다. 과거 반복 횟수, 기여자, 달성 시각, 업적 통계는 v5 에
정보가 없어 복구할 수 없으며 추정하지 않는다(업적은 빈 상태에서 시작).

## 5. 4-3 파일 거래·신원·호스트

- 후보 선택(`resolve_save_candidate`)은 그대로: primary 우선, 모든 owner 를 독립 staging, 구조적으로 유효한 primary 에 현재 신원이 없으면
  신원 오류(다른 신원의 backup 으로 전환하지 않음), primary 손상·부재일 때만 검증된 `.bak`. `.tmp`·`.bak.rollback`·`.corrupt` 는 후보 아님.
- 저장 거래(임시 파일 검증, primary/backup 교체, rollback)는 재사용. v1–v5 를 읽거나 복구하는 것만으로 파일을 쓰지 않으며, 다음 정상
  Save 에서 원본 bytes 가 `.bak` 이 된다. 실패 주입(`temp_validate`, `backup_create`, `primary_install`)에서 v5 primary bytes 와 live 상태 유지.
- Host Saved Game 순서: 후보 선택·전체 staging·**v20 호환 검사** → `begin_host_restore()` → `apply_persistent_snapshot()` → `finalize_host_restore()`.
  v20 에 실을 수 없는 활성 퀘스트가 있으면 transport 를 열지 않고 사유(`protocol v20`)를 보여 준다. serving 중인 host 의 Load 도 같은 사유로 거절.
  호환 save 는 host 만 peer 1 에 attach, B 는 detached 로 남고 재접속 시 같은 개인 진행 객체(퀘스트·업적)에 다시 연결된다.
- 릴리스 도구·하네스의 save 버전 표기 6 으로 갱신: `build_windows_demo.py`(manifest), `test_windows_export.py`, `test_multiplayer_roster.py`,
  `test_multiplayer_disconnect.py`, `test_session_recovery.py`, `test_multiplayer_restart.py`, `tools/tests/test_windows_release_validation.py`.
  protocol 20, profile 1 유지. CI 의 build·content-ENet job 이 artifact 의 manifest 와 실행 파일 해시를 비교한다(20.4 의 원격 결과).

## 6. 필수 검증 결과 (7절)

로그: `D:/Godot_Project/ReturnToCage/validation/quest-step4-4/` (`summary.txt`, 대상 `0f304e5`; 이후 `829d54c` 는 `test_save_v6` 에 claim-once
단언만 추가 — Project Check·save-windows 를 다시 실행). 하네스는 순차 실행, Test Runner 는 단계별 격리 APPDATA.

| 항목 | 결과 | 근거 |
|---|---|---|
| 기준선·기존 회귀 | PASS | 수정 전 7,948/37/1·25(1절). 최종 `829d54c` Project Check: editor import, content 37, sprite, Test Runner **8,423**, restart write 1 / read 25, boot — `ALL PROJECT CHECKS PASS` (`project-check-final4.log`). 최초 실패 2건은 9절 |
| STEP 3 리뷰 보강 | PASS | 2절. 수정 전 재현 로그와 수정 후 `--achievement-only` 89, `--quest-content-only` 215 |
| 구버전 실파일 | PASS | v1·v2·v3·v4·v5 각각 실제 파일: load 가 파일을 쓰지 않음·backup 없음, 수령 완료 run 유지, 로컬 소유자, v6 저장 후 원본 bytes = `.bak`, 재로드 안정, v5 indexed 슬롯 유지 (`test_save_v6._test_legacy_files`) |
| v6 모델 | PASS | PERSONAL·PARTY·WORLD, 다단계·반복(3회차), 보고 대기, 수령 완료, host + detached B, 통계·사실·시각·원인·보상 상태, 삭제된 업적의 수령 기록, 공유·개인 보존 기록의 write→read→write 와 byte 안정성 (`_test_round_trip`) |
| v6 거절 | PASS | 30사례(소수·문자열·음수·초과 진행, run 0, bool 자리 정수, 보고·수령 모순, 누계 불일치, 진행 모순, 중복 퀘스트·통계·달성, 소유 도메인 위반 2, 미지 필드, 보존 목록 누락·잘못된 reason, 업적 누락, 0 통계, 사실 없는 통계, 버킷 < 대상, 잘못된 키, 미지 사건, 미지 보상 상태, 숫자 원인, 음수 시각, ItemInstance 중복, 미래 버전 7). 각 거절 뒤 live export·파일 bytes 동일, backup 없음 |
| 파일 거래·복구 | PASS | 신원 없는 유효 v6 primary + 다른 backup → 신원 오류·PRIMARY, 손상 primary → v6 backup, `.tmp` 비후보, v6 신원 후보·fingerprint 변경 거절, 실패 주입 3종 후 원본 유지와 다음 정상 저장 (`test_save_v6_recovery`) + 기존 `test_save_backup_recovery`·`test_save_identity_recovery`·`test_identity_recovery_gate` (v6 writer 로 실행) |
| Host Saved Game | PASS | v20 불가 save 는 transport 전 거절(OFFLINE, live 불변, 오류 표시), 호환 v6 + 업적 + detached 호스팅·B 재연결, serving host 의 Load 거절. 기존 bind 실패·post-open rollback·backup 호스팅(`test_host_saved_game`). ENet restart 2 valid·2 invalid·3 valid(Save v6 seed, 새 Host Saved Game 프로세스), protocol mismatch PASS |
| 동기 거래 | PASS | APPLYING/파생 대기 중 저장 거절(`test_quest_achievement_dispatch`: "still being applied"), 커밋 후 업적 기록 저장 허용, 보상 저장 경계(`test_reward_save_boundary`), 퀘스트·업적 수령 후 저장 → 두 번 load → 재수령 거절·수량 증가 없음(`_test_claims_once_across_loads`), load 의 사건·quest 신호·인벤토리 신호 0, PENDING 보상 미지급 |
| Windows 실제 창 | PASS | `--save-windows-only` (신원 복구 화면·backup 안내·Host Saved Game·Save v6·원정 중 저장/로드 거절, 실제 AppRoot) — Compatibility(OpenGL 3.3, RTX 3070 Laptop) **874**, Forward+ D3D12 **874**. Journey 68/68, Inventory UI 169/169 (두 렌더러). 실제 GUI session lifecycle(New/Load 버튼, 정착지 저장, field gear 저장 → Host Saved Game, 재접속): 에디터 바이너리 headless PASS, **rendered PASS**(`SESSION LIFECYCLE RECOVERY PASS`) |
| 실제 ENet | PASS | local 2·3·4, restart 2 valid·2 invalid·3 valid, protocol 2, worlds 2·3, world_runtime 2·3, forest 2·3, authority 2 ×3, authority 3 ×5, disconnect `--ipv6 require`, roster 2·3 — 전부 exit 0, 역할별 user 데이터 분리 |
| 원격 CI | PASS | 6.1. 최종 코드 `829d54c` attempt 1 에서 7 job success. 이전 SHA 의 실패 보존 |

부가: `--save-v6-only` 450, `--inventory-persistence-only` 69, quest-domain 151, dispatch 100, migration(STEP 3) 164, quest-events 30,
event-transactions 32, event-benchmark 101, Python `tools/tests` 62 OK, Monster contract PASS, Monster extensibility PASS.

### 6.1 원격 CI

| run | SHA | attempt | 결과 |
|---|---|---|---|
| [47623878275](https://github.com/wolfy03/ReturnToCage/actions/runs/47623878275) Python Monster Editor | `782b5a0` | 1 | **success**: godot-contract, gui-windows, core(windows), core(ubuntu) |
| [47623878330](https://github.com/wolfy03/ReturnToCage/actions/runs/47623878330) Godot validation | `782b5a0` | 1 | **failure**: headless·windows-build·editor-e2e·content-enet·lifecycle-headless success, `windows-exe-lifecycle-rendered` 가 `FUNCTIONAL_FAIL` — B `slot_check` "slot layout changed across world transition or reconnect"(field gear 저장 → Host Saved Game → 재접속 뒤), windows-demo 실패. 재실행하지 않았다 |
| [47624829940](https://github.com/wolfy03/ReturnToCage/actions/runs/47624829940) Godot validation | `829d54c` | 1 | **success**, 7 job 전체(headless, windows-build, windows-editor-e2e, windows-exe-content-enet, windows-exe-lifecycle-headless/rendered, windows-demo) |
| [47818120661](https://github.com/wolfy03/ReturnToCage/actions/runs/47818120661) Godot validation | `068cfc6` (진단) | 1–6 | 재현을 위해 `windows-exe-lifecycle-rendered` 만 반복: attempt 1·2·4·5 success, 3·6 `FUNCTIONAL_FAIL` A `input_authority`(기존 이슈, 7절). `slot_check` 실패는 재현되지 않음 |
| [47827519478](https://github.com/wolfy03/ReturnToCage/actions/runs/47827519478) Godot validation | **`b09983c` (최종 코드)** | 1 | **success**, 7 job 전체 |

`829d54c`·`068cfc6`·`b09983c` 는 테스트·검증 probe 만 바꾼 커밋이라 운영 코드는 `782b5a0` 과 같다. Python Monster Editor workflow 는
경로 조건 때문에 이후 SHA 에서 다시 돌지 않았고, 같은 운영 코드의 `782b5a0` 결과가 success 다. 원격 게이트는 최종 코드 `b09983c` 의
attempt 1 성공으로 PASS 다. `782b5a0` 의 rendered lifecycle 실패는 재실행 성공이 아니라 원인 규명으로 닫았다(7.1).

## 7. 엔진 종료 오류와 최초 실패

최초 실패는 보존했고 재실행 성공을 해결로 기록하지 않는다.

| 단계 | 최초 실패 | 분류 | 처리 |
|---|---|---|---|
| 4-0 기준선 | Project Check `--editor --quit` 이 성공 marker 전 `0xC0000005` | UNKNOWN_NATIVE_CRASH | 재실행 PASS. 기존 Windows editor import 이슈와 같은 계열 |
| 4-1 개발 | `--save-v6-only` 첫 실행이 테스트의 타입 추론 parse error 로 runner 가 종료하지 않음 | 테스트 작성 오류 | 수정 후 PASS. 이후 focused 실행에 timeout 을 걸었다 |
| 4-4 | `829d54c` Project Check 에서 `--restart-write` 가 `TEST PASS: 1 assertions` 뒤 `0xC0000005` | 프로세스 KNOWN_ENGINE_CRASH, 하네스 FAIL | 재실행 |
| 4-4 | 재실행에서 `--restart-read` 가 `TEST PASS: 25 assertions` 뒤 `0xC0000005` | 프로세스 KNOWN_ENGINE_CRASH, 하네스 FAIL | 같은 코드에서 restart write/read 를 15회씩 반복 30/30 exit 0(`restart-loop/summary.txt`), 다음 Project Check PASS |
| 4-4 원격 | `782b5a0` rendered lifecycle: B `slot_check`(seq 69) 슬롯 배치 불일치. 최초 보고에서 "저장 → Host Saved Game → 재접속" 으로 적었으나 **틀렸다**: 실패한 것은 두 번째 check 로, 원정 진입·복귀 뒤 **같은 세션 재접속** 구간이며 저장 파일이 관여하지 않는다. 같은 실행의 저장·재호스팅 뒤 첫 `slot_check`(seq 55)는 통과했다 | 검증 probe 의 대기 누락(7.1) | `b09983c` 로 수정. 결정적 재현과 수정 확인, CI success |
| 4-5 | 원인 규명 중 Project Check `--restart-write` 가 성공 marker 뒤 `0xC0000005` 한 번 더(이번 단계 누계 3회) | 프로세스 KNOWN_ENGINE_CRASH, 하네스 FAIL | 재실행 PASS. 빈도 확인을 위해 STEP 4 이전 `3482a2e`(같은 D: 위치)와 HEAD 를 번갈아 [전체 runner → restart-write → restart-read] 6회씩: 기준선 0/12, HEAD 1/12(restart-read, `TEST PASS: 25` 뒤). 앞선 단독 반복 30/30 정상과 합쳐 유의한 차이는 확인되지 않음(`quest-step4-5/restart-compare/summary.txt`) |
| 4-5 | 로컬 rendered lifecycle 반복 run6: B `assert_motion` FIXTURE_FAIL | 기존 원인 미확정 이슈(STEP 3 원격 attempt 2 와 같은 계열) | 나머지 9회 PASS |
| 4-4 로컬 | rendered session lifecycle 반복 run3: A `input_authority` "authoritative input mismatch" | 기존 미해결 간헐(`runtime_stabilization.md` 1.5, STEP 3-0 에서도 원격 관측) | run1·2·4 PASS(`rendered-repeat/summary.txt`). 저장 경로 밖 |

### 7.1 rendered lifecycle `slot_check` 원인 규명 (2026-12-07)

로그: `D:/Godot_Project/ReturnToCage/validation/quest-step4-5/`.

1. **진단.** `slot_check` 실패 시 기억한 배치와 현재 배치의 차이(슬롯별 양쪽 값), 양쪽의 item revision·월드·berry 수·pending·hold
   상태, 마지막 inbound hold 를 출력하도록 probe 를 고쳤다(`068cfc6`).
2. **우연 재현 실패.** 로컬 에디터 바이너리 rendered 10회, CI release EXE rendered job 6회 반복에서 `slot_check` 실패는 다시 나오지 않았다.
3. **실제 값 추적.** 임시 계측(커밋하지 않음)으로 클라이언트 B 가 받는 모든 item snapshot 과 매 remember/check 를 찍었다. 재접속마다
   클라이언트 mirror 는 새 `PlayerState`(revision `-1`, 빈 가방)로 만들어지고, 인벤토리·보호 가방·장비는 owner-private snapshot 이
   아니라 호스트가 그 peer 의 world ready 를 받은 뒤 보내는 **item snapshot** 으로만 온다. CI 에서 실패한 바로 그 단계(원정 복귀 뒤 같은
   세션 재접속)는 로컬에서도 첫 item snapshot 이 `slot_check` **72 ms 전**에야 도착했다(재호스팅 뒤 첫 check 는 230 ms 여유).
4. **결정적 재현.** 재접속 때마다 첫 item snapshot 을 1.5 초 늦추는 임시 패치로 lifecycle 을 돌리면 매번 `slot_check` 가 실패하고, 진단은
   기억한 모든 슬롯을 `now: null`(빈 새 mirror)로 보고한다. (처음 실험은 revision `0` 을 조건으로 잡아 지연이 두 번째 snapshot 에 걸렸고
   통과했다. 조건을 `-1` 로 고친 뒤 재현했다.)
5. **원인.** probe 의 `join` 단계는 세션·private·월드·스폰 수신과 로컬 world ready 만 기다리고 그 플레이어의 item snapshot 은 기다리지
   않았다. RTT 가 큰 CI rendered 실행(실패 당시 B RTT 137–189 ms)에서는 `slot_check` 가 빈 mirror 를 비교할 수 있다.
6. **수정.** `join` 이 `item_state_revision >= 0`(첫 item snapshot 적용)까지 기다린다(`b09983c`). 같은 1.5 초 지연을 7번의 재접속 모두에
   걸어도 통과, 지연 없는 headless 1·rendered 3·roster 2·3·disconnect 통과, CI `47827519478` 7 job success. 운영·저장 코드는 바꾸지 않았다.

결론: Save v6·인벤토리 유실과 무관한 **검증 probe 의 대기 누락**이다. 제품 관찰: 재접속 직후 첫 item snapshot 이 오기 전까지(한 RTT 남짓)
클라이언트 가방 UI 가 비어 보일 수 있다. 권위 상태는 호스트에 있고 그 사이의 slot 의도는 revision 검사로 거절되므로 결함은 아니며,
UI 에 "동기화 중" 표시를 둘지는 별도 판단이다(8절).

## 8. 남은 STEP 5 정책

- 공유 완료 후 개인 AUTO 는 완료 기여자에게만 평가되고 무기여 완료에서는 건너뛴다. 이 정책의 확정과, load·재접속이 소급 발화하지 않는 현재 동작의 유지.
- legacy 규칙이 보호 중인 상태(2회차 이상·보고 대기)를 extended 규칙 활성화 때 어떻게 재개할지.
- 보존 기록을 다시 활성화하는 명시적 매핑 형식(예: 삭제된 퀘스트의 후속 ID, 제거된 목표의 대체).
- 재평가로 달성한 업적의 보상 수령 허용, 숨김 업적 표시 — STEP 3 에서 이어지는 항목.
- protocol v21 에서 회차 이력·보고·업적을 복제하는 방식. 그때까지 v20 불가 save 는 호스팅할 수 없다.
- 제품 관찰: 이동 키를 놓자마자 귀환 아이템을 쓰면 서버에 남은 이동 입력이 채널을 취소할 수 있다(STEP 3 보고서 21.1).
- 제품 관찰: 재접속 직후 첫 item snapshot 전까지 클라이언트 가방이 비어 보일 수 있다(7.1). 동기화 중 표시 여부.

## 최종 판정

**3-5 방식으로 최초 판정을 보존한다.** 최초 보고(`e88fd84`)는 PASS_WITH_KNOWN_ENGINE_ISSUES / STEP 5 READY_WITH_CONDITIONS 였고, 조건은
rendered lifecycle `slot_check` 불일치의 원인이었다. 7.1 에서 검증 probe 의 대기 누락으로 규명·수정했다.

**최종 판정: PASS_WITH_KNOWN_ENGINE_ISSUES** — 6절 필수 항목 11개가 모두 PASS 이고, 최종 코드 `b09983c` 의 원격 게이트가 attempt 1 에서
7 job 모두 성공했다. 남은 실패는 성공 marker 전후의 `0xC0000005` 종료(editor import, restart write/read — 7절의 빈도 비교 포함)와,
STEP 4 이전부터 있던 원인 미확정 lifecycle 간헐 실패(`input_authority`, `assert_motion` FIXTURE_FAIL)다.

**STEP 5 준비 상태: READY**

| READY 조건 | 상태 |
|---|---|
| 필수 검증과 최종 코드 원격 게이트 성공 | 충족 (6절, 6.1) |
| 권위: 클라이언트가 v6 상태를 결정하지 않음, v20 불가 save 의 호스팅 거절 | 충족 (5절) |
| 거래: 수령 1회, load/claim 반복에도 수량 불변, APPLYING 중 저장 거절 | 충족 (6절 동기 거래) |
| 유실: v1–v6 왕복, 보존 기록, 실패한 저장의 원본 보존 | 충족 (6절). 유일하게 의심되던 rendered lifecycle 슬롯 불일치는 probe 대기 누락으로 규명(7.1) |

STEP 5 의 정책 항목은 8절. STEP 4 는 여기서 멈춘다. STEP 5 로 진행하지 않았고 feature 브랜치를 master 에 병합하지 않았다.
