# ReturnToCage — Quest & Achievement STEP 5.2 안정화 보고서

## 기준

- 작업 브랜치 `feature/quest-achievement-step5-results-network`. 기존 STEP 5 전용 worktree를 사용했다. 다른 worktree의 로컬 master와 사용자 변경은 건드리지 않았다.
- 원격 master `5a200d714bba79ffbe106a74d5cca53f1bfe07ea`, 시작 HEAD `8c458c98bb654464aff13a80cf764ba342267637`. `56555b84a982258c9bebc95dc3cbc95ba2cc5812`에서 시작 HEAD까지는 보고서·지시문 4개만 바뀌었다.
- Windows 공식 Godot `4.7.2.stable.official.ed1daf0bf`, Save v6, Protocol v21, Profile v1. 수정 전 격리 Project Check 8,737 assertions, 콘텐츠 37개, restart write/read 1/25 및 boot 통과.
- 로그의 기준 폴더는 `D:/Godot_Project/ReturnToCage/validation/quest-step5-2/`다. 이번 검사 결과는 아래에 파일명으로 명시했다. 사용자 Save와 프로필은 테스트에 사용하지 않았다.
- 구현 커밋 `622cd1c`에서 핵심 기능과 회귀 테스트를 추가했고, `0569365`에서 roster 실패 시 기존 호스트 진단을 보존하도록 했다. 최종 기능 SHA는 `49330375d33186ccd37983f91d6240d1b9978435`다. GUI 기능 지원 신호, pending 수명 및 baseline 전체 적용·삭제 회귀를 추가했다.

## 수정 전후

| 항목 | 수정 전 | 수정 및 검증 |
|---|---|---|
| FIX-01 멀티 귀환 거래 | 실제 2인 ENet에서 마지막 원격 플레이어 귀환의 `player_world_changed` 중 Save와 직접 export가 가능했다. 파일의 씨앗 0, 사용 통계 0, 호출 완료 후 실시간 사용 통계 1이었다. `before-authority-2.log` | `GameSession.finish_player_adventure()`와 오프라인 귀환에 한정된 적용·게시 가드를 추가했다. 귀환 전에 확정한 잔여 생존시간, 귀환 완료 및 씨앗 사용을 `submit_all`로 함께 제출한다. 월드 변경 신호는 기존 위치에서 런타임·spawn에 전달하되 저장과 export를 닫는다. 실제 authority 2·3인에서 재진입 및 일부 저장이 거절됐고, 2인에서 완료 저장 파일에 씨앗·전리품·두 사실을 확인했다. `final-code-authority-{2,3}.log`. |
| FIX-02 귀환 비용 | 도메인 `finish_player_adventure(RETURN_ITEM_ESCAPE, false)`가 성공할 수 있는 분기가 있었다. `NetworkManager` 정상 호출은 이 조합을 보내지 않았다. | 비용 flag와 결과를 대칭 검증한다. 실제 권위 채널·거리·actor·월드 검사는 어댑터에 유지했다. 잘못된 조합 및 정상·취소된 실제 채널을 권위 ENet과 STEP 5.1 회귀에서 확인했다. |
| FIX-03 baseline 필수 업적 | 유효 퀘스트 한 건과 END만으로 도전과제 없이 완료됐다. `before-domain.log` | `QuestBaselineBatch`는 유효한 업적 스냅샷 한 건을 필수로 한다. 빈 스냅샷은 정상이며 누락·오너/내용 오류·중복은 실패다. 기존 RPC 서명과 END의 퀘스트 수를 유지한다. |
| FIX-04 baseline 일괄 적용 | 기존 수신 코드가 레코드 도착 즉시 미러를 바꿨다. | `QuestReplicationService`가 검증한 DTO를 END까지 임시 보관한다. 검증·동일 revision 내용 비교가 끝나면 `GameSession`에서 제자리 반영과 삭제를 마친 뒤 게시한다. 삭제된 ID의 revision은 transport 종료까지 유지해 같은 revision의 지연 갱신으로 되살아나는 것을 막는다. 실제 ENet의 중복·업적 누락 배치는 미러 변경 0건이다. 정상 배치의 첫 퀘스트 변경 콜백에서 두 번째 퀘스트와 새 업적 통계가 함께 보였고, 다음 배치에서 삭제한 퀘스트는 지연된 옛 revision으로 되살아나지 않았다. |
| FIX-05 GUI 요청/응답 | 원격은 요청과 매칭할 수 없는 표시용 알림만 받았다. | 기존 settlement 결과 RPC에 구버전 수신기가 무시하는 타입을 사용한다. 호스트 지원 표시, 구조화된 결과, 로컬/원격 공통 API, 공개 읽기 뷰, 요청 개수·중복 제한을 추가했다. 실제 ENet에서 TALK/ACCEPT 순서와 거절의 sequence·code 일치를 확인했다. |
| FIX-06 미수령 업적 보상 | 현재 보상 목록을 지우면 빈 exchange가 성공했고, 아이템 지급 없이 상태가 CLAIMED로 바뀌었다. `before-domain.log` | `AchievementDefinition.validate_reward()`를 수령 직전에 재사용한다. 빈 보상, 누락 아이템, 잘못된 수량에서 PENDING 유지와 무지급을 검증했다. 복구 뒤 현재 정의로 지급하고 CLAIMED를 재지급하지 않는다. |
| FIX-07 보존 반복 회차 | 보존된 지급 완료 12회차 뒤 재수락이 1회차가 됐고, 상한 회차에서 재수락해 같은 번호를 썼다. `before-domain.log` | `ProgressionState`는 같은 소유 영역의 신뢰 가능한 archived v6 원본 중 최상위 회차를 검증해 복원한다. 지급 완료와 호환되는 미지급 이력을 유지한다. 미지급 진행이 현재 목표와 불일치하거나 이력이 모호하면 새 1회차를 보호한다. 최댓값을 도메인과 모델 양쪽에서 거절한다. |
| FIX-08 Linux roster | [48336136308](https://github.com/wolfy03/ReturnToCage/actions/runs/48336136308)의 Linux job `148417588219`에서 B가 A의 위치 변화는 봤으나 관찰 중 적용한 35개 스냅샷에서 이동 속도·run이 0이었다. | 원래 실패를 기능 검증 실패로 보존했다. 실패 시에만 호스트의 기존 `net_stats`를 수집하도록 하며 이동 규칙, assertion, timeout, 전송 빈도와 채널을 유지했다. |

### 거래·복제 계약

- `ReturnCommit.APPLYING`에서는 Save와 두 직접 export 경계가 닫힌다. 세션 교체·귀환 재진입도 거절한다. 기존 월드 변경 signal은 server runtime·spawn/ready·UI 바인딩에서 계속 사용한다. 완료 사실들이 반영되면 후속 인벤토리 및 완료 게시에서 원래의 저장 제약을 적용한다. 오프라인의 가방 신호는 아직 원정 phase에서 발행되고 phase 전환 이후 저장할 수 있다. 모델 귀환 성공과 장면 표시 실패는 STEP 5.1처럼 구분한다.
- 전송 순서는 기본 reliable 채널의 baseline BEGIN → 퀘스트 → owner 업적 → END → 후속 live다. 호스트는 같은 world revision의 필수 레코드를 보낸 뒤 live를 허용한다. 낮은 revision은 건너뛰고 동일 revision의 다른 내용은 배치 실패 처리한다. 새 transport에서는 revision 비교를 다시 시작한다. 미완료 기준선은 10초가 지나면 명시적 FAILED가 되며 다음 world-ready 또는 재접속에서 복구한다. wire signature나 version 변경은 없다.
- 도전과제의 보상은 **수령 시점의 유효한 정의**를 적용한다. `NONE`이나 `CLAIMED`는 콘텐츠 변경으로 PENDING이 되지 않는다. 정의가 사라져도 저장에 남으며 복구 전에는 지급하지 않는다. 최초 달성 시점의 보상 권리를 고정하려면 별도의 영속 보상 정보와 제품 정책이 필요하다.
- 보존 반복 회차는 현재와 같은 owner domain의 검증된 v6 원본만 사용한다. 동일 최고 회차의 내용 충돌·손상이나 안전하지 않은 미지급 이력에서는 새 회차를 만들지 않는다. 활성 원본이 있으면 그 기록이 우선하고 archive는 유지한다. PARTY와 WORLD는 기존 공유 저장 영역 하나를 사용하며 PERSONAL로 기록을 옮기지 않는다. v5 보존 기록에는 정확한 회차가 없으므로 추정하지 않는다. 콘텐츠 제작자는 같은 목표 ID의 의미를 유지해야 기존 미지급 진행의 의미가 보존된다.

### Linux 진단

실패 artifact `16301750963`의 `roster2/steps.jsonl`과 B 실패 보고를 확보했다. A의 입력 축 1은 물리 tick 111에 수신됐고 tick 146에서 키를 놓았다. A 자신의 이동 검증은 통과했다. B의 감시는 이동 이전에 시작됐고 관찰 중 최대 프레임 간격은 8ms, stale 카운터는 0이었다. 기존 증거에서는 호스트가 움직이는 동안의 snapshot 생성·전송 대상과 B의 원시 수신/거절을 한 sequence로 연결할 수 없다. 따라서 시간 구간 불일치, 수신 게이트, 전송 누락 중 하나를 원인으로 단정할 수 없다. 이전 runtime 보고서의 B 자기 actor 실패와 이번 B의 A 미러 실패는 관측 대상도 다르다.

로컬 WSL에 설치된 Linux 배포판이 없어서 Linux 기준별 10회 반복을 수행하지 않았다. Linux 증거는 실제 원격 workflow와 기존 artifact를 구분했다. 중간 코드 `0569365`의 원격 Linux headless가 통과했다. Linux roster 최신 코드 2·3인 반복은 별도로 실행하지 않았다.

## 검증

- `baseline-project.log`는 원본 8,737, `final-project.log`는 초기 변경본 8,765 assertions를 확인했다. 최종 기능 코드의 `final-code-project.log`는 **8,779 assertions**와 전체 Project Check 성공이다. 콘텐츠 37, Sprite Pipeline, 재시작 1/25, boot를 확인했다.
- 새 집중 검사는 최종 변경에서 30 assertions, STEP 5.1 재현 계약은 전체 검사에 포함했다. Protocol 집중 85, Save v6 453, NPC 의도 최신 64를 확인했다. 테스트 전후 ContentRegistry fixture를 정리하고 실행별 Save 및 프로필을 분리했다.
- `enet-authority-2.log`, `enet-authority-3.log`에서 실제 귀환 저장 경계, 원격 구조화된 응답과 실패 baseline의 미러 보존을 검증했다. `enet-local-{2,3,4}.log`는 동시 진행 및 다른 owner 기록 비노출 검사다. 구버전 v21을 호스트 또는 클라이언트 한쪽에 배치한 `mixed2-old-{host,client}.log`도 통과했다.
- Windows 실제 창에서 Compatibility와 D3D12 Forward+의 Save 877, Quest Journey 69, Inventory UI 169, 초기 NPC 의도 58이 통과했다. 이후 추가된 pending 수명까지 포함한 NPC 의도 64 및 STEP 5.1 실제 귀환 136도 양쪽 실제 창에서 통과했다. 로컬 GUI 검사와 원격 릴리스 EXE 검사를 분리한다.
- 100회 staging 측정은 한 회차당 퀘스트 0·10·100·500개에서 각 25회였다. 초기 focused 실행의 합계 285 / 3,101 / 19,570 / 52,772µs, peak 0/10/100/500 레코드, 완료 후 DTO 강한 참조 0, Godot 객체 수 차이 0이었다. 모델 측정은 인코딩된 ENet 트래픽이나 힙 사용량 측정에 해당하지 않는다.

## 최초 실패 및 재실행

- 개발 중 오프라인 가방 신호가 기존보다 늦게 발행된 회귀는 phase 전 게시로 돌렸다. 멀어진 뒤 복귀한 서버 문맥을 지우던 초기 시도는 기존 NPC 테스트를 실패시켜, 현재 거리 재검증과 로컬 창 닫기 정책을 유지했다.
- 최초 전체 검사에서 성공 assertions 뒤 종료 중 새 signal 연결 해제 오류가 있었다. `_exit_tree()`에서 실제 연결 여부를 확인하도록 고친 뒤 전체 검사가 통과했다.
- 기존 STEP 5.1 기능 커밋 [48333599613](https://github.com/wolfy03/ReturnToCage/actions/runs/48333599613)은 7개 성공이다. 시작 문서 커밋 [48336136308](https://github.com/wolfy03/ReturnToCage/actions/runs/48336136308)은 Linux roster와 종합 Windows 실패이며 의존 Windows 검사는 실행되지 않았다.
- Windows ENet 묶음 최초 실행에서 world-runtime 2인 client와 protocol host는 각각 성공 마커 뒤 3221225477로 종료했다. forest 2인 host도 같은 종료 코드였고 다른 client는 종료 대기 타임아웃이 났다. 이 세 하네스 최초 실행은 실패이며, 후속 개별 실행에서는 모두 exit 0을 확인했다. `regression-summary.log`, `retry2-summary.log`. Compatibility와 D3D12 rendered lifecycle도 각각 exit 0이었다.

## 변경 위치와 STEP 6 계약

| 위치 | 목적과 테스트 |
|---|---|
| `autoload/game_session.gd`, `autoload/network_manager.gd` | 귀환·저장·world signal 경계. STEP 5.1 및 실제 authority probe |
| `world/multiplayer/quest_baseline_batch.gd`, `quest_replication_service.gd`, `settlement_replication_service.gd` | 필수 DTO 검증, 일괄 반영, 공개 준비 상태, v21 확장 응답. Protocol 및 권위 ENet 테스트 |
| `core/models/network/quest_intent_result.gd`, `core/models/command_result.gd` | 요청 상관관계와 코드. 직렬화와 오래된 결과 거절 검사 |
| `core/models/session/progression_state.gd`, `core/models/quest_state.gd`, `core/services/progression_service.gd`, `quest_system.gd` | 보존 회차 및 상한 보호. STEP 5.1 및 신규 도메인 테스트 |
| `core/services/achievement_system.gd`, `data/definitions/achievement_definition.gd` | 미수령 보상 사전 확인. Save v6 codec 왕복 테스트 |
| `tools/test_multiplayer_roster.py` | 기존 실패에서 권위 진단만 추가 |
| [STEP 6 인터페이스](quest_achievement_step6_interface_contract.md) | 실제 읽기·동기화·요청 API와 신호, 구버전·종료 처리 |

## 완료 매트릭스

이 표는 실행 증거를 기준으로 갱신한다.

| ID | 항목 | 결과 | 근거 |
|---|---|---|---|
| S5.2-01 | 최신 원격 기준선 및 기존 CI 조사 | PASS | 원격 SHA 및 48333599613·48336136308 조회 |
| S5.2-02 | 멀티 귀환 부분 저장 재현 | PASS | before-authority-2.log에서 파일의 씨앗 0·통계 0, 실시간 통계 1 |
| S5.2-03 | 귀환 중 Save 차단·완료 | PASS | authority 2·3, 2인 귀환 파일 검사 |
| S5.2-04 | 귀환 중 직접 export | PASS | 권위 probe 월드·생존 콜백에서 빈 직접 export |
| S5.2-05 | 월드 signal 거래 경계 | PASS | 권위 probe 월드 관찰 및 기존 world/runtime 검사 |
| S5.2-06 | 귀환 알림 및 가방·창고 게시 | PASS | STEP 5.1, 오프라인 GUI 회귀 및 멀티 권위 경로 |
| S5.2-07 | 생존시간 flush 재진입 | PASS | authority 2·3의 생존 관찰자 저장·재귀 귀환 거절 |
| S5.2-08 | 오프라인 귀환 회귀 | PASS | STEP 5.1 실제 채널·취소·장면 실패 및 정상 탈출 |
| S5.2-09 | 귀환 씨앗 검증 대칭성 | PASS | 잘못된 결과/비용 거절과 실제 씨앗 경로 |
| S5.2-10 | 귀환 중복 비용 및 사건 방지 | PASS | 권위 재진입과 기존 중복 완료 회귀 |
| S5.2-11 | 실패 귀환에서 상태 변화 없음 | PASS | 권위 의도 거절 전후 및 STEP 5.1 소모 실패 |
| S5.2-12 | 정상 빈 Achievement baseline | PASS | Protocol v21 및 실제 신규 접속 |
| S5.2-13 | Achievement baseline 누락 거절 | PASS | 권위 ENet 누락 배치에서 미러 변경 0 |
| S5.2-14 | Achievement baseline 검증 실패 | PASS | Protocol v21 잘못된 레코드/owner 및 배치 거절 |
| S5.2-15 | 중복 baseline 처리 | PASS | unit 및 권위 ENet 중복 퀘스트, unit 중복 업적 |
| S5.2-16 | 다른 owner 레코드 거절 | PASS | Protocol v21 owner 검증과 ENet 비노출 |
| S5.2-17 | 실패 batch의 live 상태 보존 | PASS | 잘못된 batch 뒤 이벤트 수와 이전 실제 미러 비교 |
| S5.2-18 | baseline 일괄 적용·게시 | PASS | whole-baseline 실제 첫 quest signal에서 다른 quest 및 업적 확인 |
| S5.2-19 | baseline 기존 미러 제거 | PASS | 실제 ENet에서 baseline 삭제 뒤 옛 revision 재수신에도 빈 상태 |
| S5.2-20 | revision 단조성 | PASS | STEP 5.1 발표 순서, Protocol v21 미러 revision 검사 |
| S5.2-21 | live update와 baseline | PASS | whole-baseline 권위 probe의 실패·복구 중 변경 |
| S5.2-22 | reconnect 및 transport 교체 | PASS | local 및 restart 2·3인, Linux HEADLESS 전용 job과 분리 기록 |
| S5.2-23 | baseline-ready 읽기 계약 | PASS | sync state 및 실제 권위 probe의 뷰 |
| S5.2-24 | 명령 결과 공통 계약 | PASS | 로컬 64 assertions 집중 및 ENet 구조 응답 경로 |
| S5.2-25 | 원격 요청·응답 상관관계 | PASS | 권위 ENet sequence·action·target·응답 순서 |
| S5.2-26 | 명령 거절 및 재시도 | PASS | pending 만료·취소 구분, 권위 검증 및 수령 실패 후 수동 재시도 계약 |
| S5.2-27 | 이전 세션 명령 결과 제거 | PASS | 이전 transport 결과 거절 fixture 및 실제 reconnect 회귀 |
| S5.2-28 | GUI 읽기 전용 상태 | PASS | 복제 서비스 read API 및 ENet 첫 게시 시 일관된 quest/업적 조회 |
| S5.2-29 | 보상 삭제 시 PENDING 유지 | PASS | Save v6 codec 왕복 후 빈 보상·누락 아이템 거절 |
| S5.2-30 | 보상 정의 변경 정책 | PASS | 현재 아이템·수량 적용, 복구 재시도 및 명시적 정책 |
| S5.2-31 | 기존 CLAIMED 재지급 방지 | PASS | 정의 변경 뒤 bag 수량 고정 및 claimed round trip |
| S5.2-32 | 도전과제 정의 삭제 및 복구 | PASS | Save codec이 정의 유무와 무관하게 기록 보존, 현재 정의 검증으로 지급 방어 |
| S5.2-33 | 보존 반복 회차 연속성 | PASS | 보존된 12회차에서 13회차와 누계 12 |
| S5.2-34 | 보존된 완료·미수령 보호 | PASS | 호환 미지급 수령 및 목표 불일치 보호 |
| S5.2-35 | 보존 기록 중복·owner 분리 | PASS | 중복 최고 회차를 합산하지 않고 다른 개인 owner 분리 |
| S5.2-36 | 최대 run_id 보호 | PASS | 모델·도메인 양쪽 상한 거절 |
| S5.2-37 | Save v6 및 기존 이관 | PASS | Save v6 453 및 전체 Project Check·실제 restart |
| S5.2-38 | Protocol v21 호환 | PASS | 단위 85, 실제 v20 거절 및 구·신 v21 양방향 혼합 |
| S5.2-39 | STEP 5.1 결함 회귀 | PASS | STEP 5.1 집중 검사와 새 baseline·회차 정책 |
| S5.2-40 | Linux roster 재현 증거·분석 | PASS | 실패 artifact 및 이전/후 원격 검사, 원인 미확정 |
| S5.2-41 | Linux 2·3인 roster | NOT_RUN | 중간 SHA의 Linux headless 기본 roster 성공. 최종 SHA/Linux 3인 별도 실행 증거 없음 |
| S5.2-42 | Windows 이동 lifecycle | PASS | 양쪽 렌더러의 실제 rendered lifecycle |
| S5.2-43 | 실제 ENet 2·3·4인 | PASS | local 2·3·4, authority 2·3 등 하네스 |
| S5.2-44 | Windows Quest Journey | PASS | Compatibility/D3D12 실제 창 각 69 |
| S5.2-45 | Windows Inventory UI | PASS | Compatibility/D3D12 실제 창 각 169 |
| S5.2-46 | 이벤트 거래·수명주기 | PASS | 전체 및 집중 회귀, 실제 reconnect·귀환 |
| S5.2-47 | staging·pending 참조 정리 | PASS | 100회 staging 및 pending 중복·취소·만료 fixture |
| S5.2-48 | 성능·메모리 측정 | PASS | 0/10/100/500 모델 측정 및 객체 수 델타, ENet 힙 미측정 |
| S5.2-49 | 전체 Project Check | PASS | 최종 코드의 전체 검사 로그 |
| S5.2-50 | 최신 최종 CI | NOT_RUN | 사용자 지시로 원격 Windows 생략. 결합된 workflow 재시작을 피하도록 최종 push에 CI skip 적용 |
| S5.2-51 | 배포 EXE 및 SHA | NOT_RUN | 사용자 지시로 최종 SHA의 원격 Windows 빌드·EXE 검증 생략 |
| S5.2-52 | 신규 GUI 제외 | PASS | diff에 GUI 소스 없음 |
| S5.2-53 | 최종 자체 리뷰 | PASS | 소유권·거래·보상·세대·저장·wire 검토 |
| S5.2-54 | STEP 6 인터페이스 문서 | PASS | quest_achievement_step6_interface_contract.md |

## 최종 판정

**기능 판정 · PASS_WITH_KNOWN_ENGINE_ISSUES.** 지정된 로컬 Project Check와 실제 Windows 창, ENet, Save/Protocol 호환성 검사가 통과했다. 통과 마커 이후 개별 프로세스 종료 문제와 별도 타임아웃의 최초 실패 기록은 위에 보존했다.

**STEP 6 준비 · READY_WITH_CONDITIONS.** STEP 6의 읽기·명령 계약은 존재하고 검증했다. 최신 기능 SHA의 원격 Windows 빌드·테스트는 사용자 지시로 생략했다. Linux·Windows가 결합된 workflow의 새 실행을 만들지 않았으므로, 최종 SHA의 원격 전체 게이트 및 EXE는 미검증이다. 과거 Linux roster의 정확한 원인도 미확정이다.

중간 코드 `056936509f719e23b921d4e6f518a09fc07d3796`의 [run 48729013457](https://github.com/wolfy03/ReturnToCage/actions/runs/48729013457)에서는 Linux headless, Windows build, Windows editor E2E, EXE content/ENet 및 EXE headless lifecycle이 사용자 생략 지시 전에 통과했다. Windows rendered lifecycle은 중단했고, 종합 windows-demo는 필수 rendered job 미통과로 실패했다. workflow 전체 conclusion은 cancelled다. 이 실행의 결과는 해당 중간 SHA에만 해당한다.

STEP 6 GUI를 시작하기 전 위 검증 제외와 Linux roster 잔여 위험을 확인한다. 이번 단계에서 새 GUI나 master 병합은 수행하지 않았다.
