# ReturnToCage — Quest & Achievement System STEP 4 실행 지시문

## 1. 목표와 기준

Save v6의 작성·읽기·이관·복구 경로를 구현한다. STEP 3의 퀘스트와 도전과제 상태가 파일 왕복 뒤에도 소유권, 진행과 수령 이력을 보존하는지 실제 파일로 검증한다. 배포 게임플레이는 STEP 3의 레거시 동작을 유지한다.

- [시스템 설계](quest_achievement_system_design.md) 5·8절과 STEP 3 결정 이력을 읽는다.
- [STEP 3 통합 보고서](quest_achievement_step3_report.md) 14~18절, 20~24절 및 [3-5 이관 준비](quest_achievement_step3/step3-5_migration_prep_and_final_validation.md)를 기준으로 삼는다.
- [저장 및 복구 계약](save_format.md), [세션 아키텍처](session_architecture.md), [멀티플레이](multiplayer.md), [테스트](testing.md), [알려진 문제](known_issues.md), [저장소 규칙](../CLAUDE.md)을 확인한다.

작성 시점의 STEP 3 코드 기준은 `ae07b72`, 기능 브랜치 HEAD는 `3482a2e`, 해당 작업의 master 기준은 `5a200d7`이다. `00f0f4a`의 [코드 기준 CI](https://github.com/wolfy03/ReturnToCage/actions/runs/47557896094)는 7개 작업이 성공했다. `3482a2e`의 [문서 커밋 CI](https://github.com/wolfy03/ReturnToCage/actions/runs/47559479469)는 Windows editor import 접근 위반으로 실패했다. 각각의 대상 SHA와 결과를 유지한다.

작업 시작 시 원격 SHA, 실제 공통 조상, 작업 트리 상태를 재확인한다. master의 로컬 사용자 변경을 보존하고 전용 작업 트리를 사용한다. 기존 포맷은 Save v5, 네트워크는 Protocol v20, 엔진은 공식 Godot `4.7.2.stable.official.ed1daf0bf`다. 수정 전 Project Check를 격리된 사용자 데이터에서 실행한다. 비교 기준은 Resource 37개, 전체 7,948 assertions, restart write/read 1/25다. 현재 코드와 수치가 다르면 증거와 원인을 먼저 기록한다.

## 2. 범위와 구현 순서

| 순서 | 작업 | 완료 조건 |
|---|---|---|
| 4-0 | 기준선 확인 및 STEP 3 리뷰 보강 | 업적 revision 역행과 배치 검증 누락이 회귀 테스트로 재현되며 수정 뒤 같은 입력이 통과 |
| 4-1 | v6 스키마와 엄격한 reader/writer | 개인·공유·분리된 플레이어 상태가 정확히 왕복하고 손상된 v6 입력은 staging에서 거절 |
| 4-2 | v1~v5 마이그레이션 | STEP 3 fixture 16개와 구버전 실파일이 생산 파이프라인을 통해 검증됨 |
| 4-3 | 파일 거래, 복구와 호스트 경계 | primary/backup·신원·Host Saved Game·재시작·쓰기 실패에서 기존 보장 유지 |
| 4-4 | 최종 검증과 보고 | 로컬·Windows·ENet·원격 CI 근거와 잔여 정책을 최종 문서에 기록 |

STEP 4는 저장과 복구, 독립 리뷰의 두 결함 보강까지만 진행한다. Protocol v20과 기존 payload를 유지한다. 운영 `GameSession._create_quest_system()`의 `extended_rules = false`를 유지하고 업적 소비자는 자동 등록하지 않는다. 업적 UI, 신규 RPC, v21, NPC 승인, 운영 이벤트 생산자, AUTO 시작 대상 확대, 새 콘텐츠는 STEP 5 이후 범위다. v6 지원 추가로 stage가 있는 새 배포 퀘스트를 활성화하지 않는다.

## 3. 4-0 — 선행 회귀 보강

### 3.1 업적 변경 게시 순서

`core/services/achievement_system.gd`에서 `achievement_unlocked` 콜백이 즉시 보상을 수령하면 변경 revision이 `[3, 2]` 순으로 발행되는 문제를 재현한다. 사본과 단일 수령 잠금은 유지한다. canonical 적용 뒤 게시하며, 동기 콜백이 더 최신 revision을 만들더라도 과거 revision이 뒤늦게 발행되지 않도록 고친다.

단일 달성, 한 사건의 복수 달성, 달성 콜백의 수령, 가방 변경 콜백의 재수령을 검증한다. 최종 revision과 마지막 유효 게시가 일치하고, 보상은 정확히 한 번 지급되며 수집 이벤트가 생기지 않아야 한다.

### 3.2 후보 교체가 기존 정의에 주는 영향

`autoload/content_registry.gd::validate_batch()`에 `rusty_scrap`과 같은 ID로 다른 종류의 정의를 제출해 보라. 기존 `sewer_supplies` 목표가 깨져도 일괄 검증이 통과했던 사례다. 교체를 허용하는 경우 영향받은 기존 정의를 합성 레지스트리에서 재검증한다. 교체를 금지하는 종류나 상황이라면 충돌한 ID를 정확히 보고한다. 정상 후보 간 참조, 오류 시 Registry 불변, 그래프 순환 검사도 유지한다.

두 리뷰 보강은 저장 구현과 별도 커밋으로 분리한다. 공유 완료 후 개인 AUTO가 완료 기여자에게만 평가되는 동작과 무기여 완료에서 건너뛰는 동작은 STEP 5 정책 항목으로 남긴다. 이번 단계의 로드나 재접속이 누락된 AUTO를 소급 발화하는 우회 경로가 되어서는 안 된다.

## 4. 4-1 — Save v6 영속 계약

### 4.1 데이터 구조

기존 v5의 `shared`와 `players[player_id]` envelope를 유지한다. 다음 데이터만 추가하거나 확장한다.

| 위치 | 기록 |
|---|---|
| `shared.progression.quests[]` | PARTY/WORLD 퀘스트의 `quest_id`, `run_id`, `completion_count`, `claimed_count`, `completed`, `reported`, `reward_claimed`, `progress_by_objective_id` |
| `players[player_id].personal_progression.quests[]` | 같은 필드의 PERSONAL 퀘스트. 파일 내부 소유권은 부모 `player_id`가 결정 |
| `players[player_id].personal_progression.achievements` | 누적 통계, 단발 사건 키, 달성 ID·최초 UTC 시각·보상 상태·달성 원인 |
| 해당 공유 또는 개인 진행 도메인의 비활성 보존 영역 | 현재 정의로 안전하게 활성화할 수 없는 과거 레코드. 원본 소유권·출처 버전·식별자와 지급 증거 보존 |

업적 통계 키의 표현은 저장 스키마에 명시하고, 런타임 `type:target`와 `type:*` 버킷을 결정적으로 왕복한다. 중복을 검증할 수 있는 배열 레코드를 사용하고 통계와 단발 사실을 분리한다. `LIVE_EVENT`/ `REEVALUATION` 및 `NONE`/ `PENDING`/ `CLAIMED`를 잃지 않는다. revision, peer ID, 월드 ready, dispatcher 큐, 재진입 잠금, 미확보 원정 전리품, 연결·actor 수명 정보는 저장 범위에서 제외한다.

### 4.2 적용 경계

- `SaveManager.CURRENT_VERSION`을 6으로 올린다. v1~v6을 읽고 성공한 명시적 저장은 v6만 쓴다. STEP 3 코드가 v6을 거절하는 회귀를 검증한다.
- `core/serialization/session_snapshot.gd`와 `ProgressionState`, `PersonalProgressionState`, `QuestState`, `AchievementState`의 기존 책임을 재사용한다. v5 호환 데이터 생성과 v6 파일 직렬화는 구별한다. `has_v5_export_blockers()`를 v6 writer의 일반 차단으로 사용하지 않고 v5 계열 출력과 v20 호환 검사에 남긴다.
- 정수와 enum, 회차·완료·보고·수령 불변식, 진행량 범위, 중복 quest ID 및 업적 키, 소유 도메인, 전체 인벤토리의 ItemInstance 중복을 detached staging에서 검증한다. v6 구조·타입 오류를 구버전 호환 보정으로 정상화하지 않는다. 삭제된 콘텐츠를 이유로 이미 지급된 이력이 사라지지 않아야 한다.
- 새 게임 초기화, load의 모델 설치, 세션 종료, 같은 세션 재접속을 구분한다. v6 파일에서 상태가 로드되어도 legacy 동작이 회차 이력을 초기화하거나 보고·수령 상태를 덮을 수 있는 레코드는 호환 경계에서 보호한다. 예를 들어 v6의 2회차·미보고 상태를 오프라인에서 읽고 다시 저장해도 그대로 남아야 한다. 새 규칙을 켜서 이 문제를 우회하지 않는다.
- v20으로 표현할 수 없는 활성 퀘스트 상태는 기존 snapshot이 안전하게 전송할 수 없다. Host Saved Game에서 ENet을 열기 전에 호환성을 확인해 거절하고 사유를 반환한다. 이미 연결된 호스트의 Load 경로에도 같은 보호가 필요하다. 비활성 보존 기록과 개인 업적은 wire에 넣지 않는다. 호환되는 활성 퀘스트와 개인 영속 업적이 함께 있는 Save는 소유권을 보존한 채 Host Saved Game에서 읽을 수 있어야 한다.
- 파일 load, 이관, backup 복구, 신원 검사에서는 달성 재평가, AUTO 시작, 완료 사건, 아이템 지급, 신규 토스트가 발생하지 않는다. 진행 중 또는 대기 중 사건의 부분 저장 차단과 원정 저장 금지를 유지한다.

## 5. 4-2 — 이관 정책과 승인 기준

[목표 순서표](../tests/fixtures/save_v5_objective_map.json), [16개 입력·기대값](../tests/fixtures/save_v6_migration_cases.json), [순수 계산 fixture](../tests/fixtures/save_v6_quest_migration.gd)를 읽고 생산 migration과 대조한다. 테스트 도우미를 출시 빌드의 의존성으로 만들지 않는다. 운영 이관표는 리소스 또는 코드로 배포하고 역사적 index·목표 ID 매핑을 테스트로 고정한다.

1. 기존 v1→v2→v3→v4→v5의 순서와 역사적 보정 규칙을 유지한 뒤 v5→v6을 한 단계 추가한다. `sewer_supplies`의 v5 index 0은 `collect_rusty_scrap`, index 1은 `upgrade_workbench`다. 현재 정의의 배열 순서를 이관에 사용하지 않는다.
2. 기존 완료·수령 기록은 run 1과 v5 플래그가 증명하는 최소 누계로 이관한다. 기존 완료·미수령 상태는 매핑 후에도 완료 조건을 충족하면 종전처럼 수령할 수 있도록 보고 완료로 이관한다. 업적 기록은 빈 상태에서 시작한다. 과거 반복 횟수·기여자·달성 시각을 추정하지 않는다.
3. **STEP 3의 네 가지 의도된 차이**를 원본 fixture와 대조한다. 목표 재정렬은 역사적 index로 매핑한다. 수령 완료 회차는 유효한 현재 목표를 채워 지급 상태를 유지한다. `reward_claimed = true, completed = false`는 확인된 수령을 보존하도록 보정한다. 중복된 v5 레코드는 **수령 > 완료 > 진행, 동률은 원본의 첫 항목**으로 고른다. 진행을 합산하거나 공유와 개인 소유 기록을 합치지 않는다. 네 결과를 구버전 로더와 나란히 보고한다.
4. **목표가 추가된 완료·미수령 레코드**는 STEP 3 fixture 기준으로 새 목표를 0에서 시작하고 남은 진행에 따라 완료를 다시 판단한다. 이 결정이 기존 미수령 자격에 주는 영향을 명시한다. 수령 완료 레코드는 재지급 없이 닫힌 상태로 보존한다.
5. **정의가 삭제되었거나 이관표로 매핑할 수 없는 기록**은 활성 목록에서 제외하고 경고한다. STEP 3 fixture는 그런 기록을 활성 결과에서 버렸지만, 상위 설계는 비활성 보존을 요구한다. 형식과 소유권이 확인되는 과거 기록과 제거된 목표의 진행·지급 증거는 비활성 데이터로 보존한다. 형식 불명·잘못된 스코프 등 기존 fixture에서 버리는 손상된 레코드는 같은 활성 결과를 유지하며 경고한다. 두 종류를 구별하는 추가 테스트를 등록한다. 비활성 기록은 명시적 매핑과 검증 없이 진행·수령이나 v20 snapshot으로 돌아오지 않는다.
6. 변환 전 원본 Dictionary와 파일 bytes를 보존한다. v6 입력을 다시 migration해도 결과가 같고, v6 저장→재시작→저장은 시각·런타임 revision처럼 비영속적인 값을 제외하면 같은 내용이어야 한다. 구버전에서 의도적으로 복구한 항목과 정보가 부족해 복구할 수 없는 항목을 구분한다.

## 6. 4-3 — 파일 거래, 신원과 호스트 복구

- `SaveManager.resolve_save_candidate()`에서 primary 우선 정책을 공유한다. 모든 owner를 독립 staging한 뒤 선택한다. primary가 구조적으로 유효하지만 현재 신원만 없으면 신원 오류를 반환한다. 이때 다른 신원의 backup으로 자동 전환하지 않는다. primary가 손상되었거나 없을 때만 검증된 `.bak`을 쓴다. `.tmp`, `.bak.rollback`, `.corrupt`를 후보로 사용하지 않는다.
- 저장의 임시 파일 검증, primary/backup 교체와 rollback을 재사용한다. v1~v5를 읽거나 복구하는 것만으로 파일을 덮어쓰지 않는다. 실패한 저장·로드·복구에서 검증된 원래 bytes와 live 상태가 유지되는지 기존 실패 주입을 확장해 확인한다.
- `_validate_save_file()`의 슬롯 호환 보정 기준은 **원본 버전이 v5 미만인지**로 유지한다. `SessionSnapshot.build_persistent()`의 현재 `format_version == 5` 검사와 v6 indexed 슬롯 검사를 대조한다. `_identity_version_error()`는 **원본 v4~v6**만 신원 후보에 사용하고 v1~v3은 기존처럼 거절한다. 검사 결과를 본 뒤 파일이나 후보가 바뀌면 fingerprint 재검증에서 거절한다.
- `AppRoot._host_saved_game()`의 순서는 후보 선택·전체 staging·v20 호환 검사 → `begin_host_restore()` bind → `apply_persistent_snapshot()` → `finalize_host_restore()`다. host만 peer 1에 attach한다. 저장된 B/C는 영속 ID의 detached 기록으로 남고, 같은 profile로 재접속하면 이전 기록에 연결된다. staging 실패는 transport를 열지 않고, bind 실패는 live를 보존하며, post-open 실패는 기존 abort 경로로 정리한다.
- `tools/build_windows_demo.py` 등 저장 버전을 표기하는 릴리스 도구와 기존 테스트·문서를 찾아 v6에 맞춘다. Protocol 버전과 profile 버전은 각각 20과 기존 값을 유지한다. artifact가 가리키는 SHA와 실제 실행 파일 해시를 비교한다.

## 7. 4-4 — 필수 검증

| 항목 | 검증 기준 |
|---|---|
| 기준선·기존 회귀 | 공식 Godot으로 `python tools/check_project.py --godot <경로>`. editor import, 콘텐츠, sprite, 전체 Test Runner, restart write/read, boot의 종료 코드와 성공 marker 기록 |
| STEP 3 리뷰 보강 | 업적 재진입 revision과 배치 교체의 수정 전·후 결과. 승인된 batch 간 참조와 실패 후 Registry 불변 |
| 구버전 실파일 | v1·v2·v3·v4·v5 각각 실제 파일로 load→v6 save→재로드. 원본 bytes/backup·기존 슬롯·수령·소유자 보존 |
| v6 모델 | PERSONAL·PARTY·WORLD, 다단계·반복 회차, 미보고·수령 완료, 복수 owner·detached, 업적 통계/사실/시각/원인/보상 상태, 비활성 기록 왕복 |
| v6 거절 | NaN/비정수/범위 밖 값, 모순된 완료·보고·수령·누계, 중복 키/레코드/ItemInstance, 잘못된 소유권, 미래 버전. 실패 시 live와 파일 비교 |
| 파일 거래·복구 | 정상 primary와 다른 identity의 backup, 손상/missing primary, 양쪽 실패, identity/profiles/fingerprint, 실패 주입과 다음 정상 save |
| Host Saved Game | 호환되는 v6·detached 재연결 성공, v20에 표현 불가한 상태는 bind 전 거절, bind 실패와 post-open rollback. 기존 ENet v20 및 버전 불일치 거절 |
| 동기 거래 | 아이템 지급·수령 기록·후속 상태가 일치하는 저장, APPLYING/대기 중 저장 차단, 두 번의 load/claim으로 수량 증가 없음, 복원에 따른 사건·지급·알림 0 |
| Windows 실제 창 | New/Load, 정착지 저장, 원정 중 저장 거절, backup 안내, Host Saved Game, 신원 복구 화면에서 확인. 실행 렌더러·검사에 사용한 입력·결과 기록 |
| 실제 ENet | `test_multiplayer_local.py` 2·3·4인, restart 2인 valid/invalid와 3인 valid, protocol mismatch. 기존 호스트·재접속 테스트와 관련 하네스는 역할별 사용자 데이터를 분리해 순차 실행 |
| 원격 CI | 최종 코드 SHA를 대상으로 Linux headless, Windows build·editor E2E·EXE content/ENet·headless/rendered lifecycle·windows-demo 전체 결과 확인. 실제 실패 증거와 최신 유효 attempt를 각각 기록 |

새 테스트는 기본 Test Runner에 등록한다. 기존 fixture나 assertion을 완화해 통과시키지 않는다. 플랫폼·아티팩트별 미실행 항목은 `NOT_RUN`으로 표시한다. 성공 marker 전에 발생한 `0xC0000005`는 `UNKNOWN_NATIVE_CRASH`이며, 성공 marker 뒤 다른 실패가 없는 개별 프로세스만 `KNOWN_ENGINE_CRASH`로 분류한다. 재실행 성공 뒤에도 최초 실패 로그와 전체 하네스 판정을 보존한다.

## 8. 산출물과 종료 조건

- 구현과 직접 관련된 [저장 문서](save_format.md), [세션 문서](session_architecture.md), [테스트 문서](testing.md), 릴리스 버전 표기를 갱신한다.
- `docs/quest_achievement_step4_report.md`를 작성한다. 기준·최종 SHA, v6 스키마, 16개 fixture와 네 가지 의도적 차이, 비활성 보존, v20 호스트 경계, 리뷰 보강, 프로세스별 증거, 엔진 종료 오류, 남은 STEP 5 정책을 기록한다.
- 결과표에는 7절의 필수 항목별 `PASS / FAIL / NOT_RUN / N/A`와 재현 근거를 적는다. 최종 판정은 `PASS / PASS_WITH_KNOWN_ENGINE_ISSUES / FAIL / BLOCKED` 중 하나다. 요구된 필수 검증과 최종 코드 원격 게이트가 성공하고 권위·거래·유실 문제가 닫혔을 때만 STEP 5를 `READY`로 판정한다.
- 기능 브랜치에서 리뷰 회귀 보강, v6 직렬화·이관, 복구 검증, 결과 문서를 논리적으로 커밋한다. force push나 master 자동 병합을 하지 않는다. 보고 후 멈추고 STEP 5는 후속 요청에서 시작한다.
