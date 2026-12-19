# ReturnToCage Quest & Achievement STEP 6.1 — GUI 결함 수정과 Windows 통합 검증

## 1. 기준

| 항목 | 값 |
|---|---|
| 시작 SHA | `0b9a329fd821488b00bce10f2f7630d0866d12c2` (작업 시작 시 origin/master) |
| 최종 코드 SHA | `41dfcd589bae034a2943e5b863ecd8ae55aa6bd2` (이후 커밋은 문서와 화면 증거) |
| 브랜치 | `feature/quest-achievement-step6-stabilization` |
| 엔진 | 공식 Windows `4.7.2.stable.official.ed1daf0bf` |
| 장비 | NVIDIA RTX 3070 Laptop, 1920×1080 100%(주 화면), 2560×1600 150%(보조 화면) |
| 형식 | Save v6, Protocol v21, Profile v1. `core/network`와 `core/serialization`은 바뀌지 않았다 |

지시서의 기준 `dbb3cd1` 뒤에 두 커밋이 있었다. `03a43f8`이 `test_region`을 등록해 콘텐츠는 37개가 아니라 **38개**이고,
`0b9a329`는 동작 변화 없는 정리다.

## 2. 작업 전 기준선 (`0b9a329`)

- Project Check PASS: 8,825 / 1 / 25 assertions, 하위 프로세스 종료 코드 전부 0.
- 집중 검사 기능 실패 0: Quest UI 46, Intent 64, 이벤트 31·33·38, Journey 69, STEP 5.1 143, STEP 5.2 30, Save v6 453, Protocol v21 85.
- 성공 marker 뒤 `0xC0000005`가 12개 중 3개에서 났다(알려진 엔진 종료 crash).

## 3. FIX별 결과

"수정 전"은 새 회귀 테스트를 `0b9a329`에서 실행한 결과다. 89개 중 25개가 실패했다. 그중 공격 키 재활성화와 수량 창 Esc 두
건은 앞선 실패가 화면을 열어 둔 채 이어진 연쇄였고, 독립 결함으로 세지 않는다.

| FIX | 수정 전 | 수정 |
|---|---|---|
| 01 수락 버튼 | `EXPLICIT + report_npc = milo`에 버튼이 없음 | 수락 위치를 `start_policy`로만 정한다. 자격은 기존 `can_accept`, 최종 판정은 권위 |
| 02 Toast 유실 | 원정 진입에서 표시 1건·대기 2건이 모두 사라짐. 공백 중 닫힌 반복 회차의 완료 알림 누락 | 큐를 세션 소유로 바꾸고 새 세션·이력 소유자 변경에서만 비운다. 이력을 완료·수령 **누계**로 비교하고 여러 건은 `×2`로 합친다 |
| 03 재평가 알림 | 원격 클라이언트만 재평가 달성을 Toast로 표시(실제 ENet snapshot으로 재현) | 모든 peer가 `LIVE_EVENT`만 알리고 재평가는 이력에만 등록한다 |
| 04 단계 순서 | 정렬되지 않은 정의에서 `Stage 1` 제목이 두 번 | 표시 DTO만 단계순·작성순으로 묶는다. 정의·저장·복제 순서는 그대로 |
| 05 Archive 표시 | 지급 이력 없는 비반복 archive가 `PROTECTED_HISTORY`이면서 `can_accept = true` | 권위 판정 code로 상태를 정한다. 거절에 구조화 code를 붙였다. archive 정책은 바꾸지 않았다 |
| 06 입력 | 저널 뒤에 인벤토리·장비·Tooltip이 남음, 전환 순간 입력 차단이 풀림, 가려진 HUD 버튼이 Enter/Space에 반응 | 열 때 아이템 창을 닫고, 새 화면이 점유한 뒤 이전 화면을 정리하며, 포커스를 모달 안에 둔다 |
| 07 경합 검증 | 요청하지 않은 참가자도 이전 TALK 문구로 통과 | 4절 |
| 08 해상도 | Toast가 상호작용 안내·귀환 막대를, 귀환 막대가 저널 버튼을 가림 | 귀환 막대를 원래 정한 300px 폭으로 가운데 두고 Toast를 안내 아래로 내렸다 |
| 09 호스트 교체 | 미실행 | GUI 결함 없음. 검증 중 10절의 네트워크 결함을 찾아 고쳤다 |
| 10 구 v21 | 미실행 | 결함 없음. 7절 |
| 11 성능 | 닫힌 저널에서 통계가 바뀔 때마다 전체 행 생성 | 달성 원인과 회차 수치만 읽는다. 8절 |
| 12 CI | 수동 실행 불가, GUI 로그 미보존 | `workflow_dispatch`, 호스트 교체 실행, 로그 artifact 추가. Windows 전용 구조 유지 |

- FIX-02: 월드 로딩은 한 프레임 안의 동기 작업이고 화면을 덮는 TransitionLayer 내용도 없다. 4초 로딩을 넣어도 표시 시간이 줄지
  않아(엔진이 긴 프레임의 delta를 제한) 일시 정지 기능은 넣지 않았다.
- FIX-02: 사망 뒤 복귀는 같은 월드 변경 경로를 쓰지만 Toast를 따로 단언하지는 않았다. 귀환 씨앗은 채널링을 생략하고 실제 귀환
  확정 경로로 검사했다. 채널링 자체는 authority ENet 검사가 맡는다.
- FIX-03: 배포 코드에는 `reevaluate_owner()`를 부르는 경로가 없다. 콘텐츠를 늦게 추가한 뒤 실제 ENet snapshot으로 보내는 통제된
  fixture로 검증했다.
- FIX-06: 이미 보낸 아이템 요청은 창이 닫혀도 취소하지 않는다(기존 `InventoryPresenter` 계약 유지).
- 뮤테이션: 원격 재평가 조건 제거와 동기화 시 큐 비우기를 각각 되살리면 ENet probe가 실패한다.

## 4. 실제 공유 명령 경합

모든 원격 참가자가 barrier 뒤 같은 명령(같은 `expected_run`)을 GUI controller로 보낸다. 각자 보낸 sequence의 구조화 결과를
기록하고 호스트가 합산한다.

| 구성 | ACCEPT | CLAIM | 재요청 |
|---|---|---|---|
| 2인(원격 1) | 성공 1 | 성공 1 | 거절 1 |
| 3인(원격 2) | 성공 1, `quest_already_started` 1 | 성공 1, `reward_unavailable` 1 | 거절 2 |
| 4인(원격 3) | 성공 1, 거절 2 | 성공 1, 거절 2 | 거절 3 |

생성된 run 1개, `claimed_count` 1, 공용 창고 +1, 개인 가방 0, Save 복원 뒤 재지급 거절을 함께 확인했다. 버튼이 사라져 요청하지
않은 참가자는 별도 GUI 경로로 세며 서버 거절로 기록하지 않는다. 로그는 `QUEST GUI RACE` 줄이다.

## 5. Windows 실제 창

| 요청 크기 | 실제 창 | 판정 |
|---|---|---|
| 1280×720, 1366×768, 1920×1080 | 동일 | PASS |
| 1920×1200, 2560×1440, 2560×1600, 3840×2160 | 동일하지만 화면보다 큼 | 배치·입력 PASS, 화면 전체의 물리 표시는 NOT_RUN |
| 전체화면 ↔ 창모드, 두 화면 | 화면 크기 | PASS |

Compatibility와 Forward+에서 각각 1,189 assertions. 긴 제목·설명, 24개 항목, 탭·휠·상세 스크롤·마지막 선택지, 모달 밖 잘림, HUD 6개
요소 겹침을 실제 rect와 viewport 입력으로 검사했다.

**DPI.** 100% 주 화면은 PASS다. Godot 4.7.2는 주 화면 DPI만 인식하므로 150% 보조 화면에서는 Windows가 화면을 확대한다(게임에는
1707×1067로 보인다). 이 조건의 배치와 입력은 PASS다. 125·150·200%를 주 화면에서 직접 쓰는 조건은 사용자 디스플레이 설정을 바꿔야 해
NOT_RUN이다. 물리 마우스 입력도 NOT_RUN이다(viewport 주입 입력 사용).

| 화면 (`quest_achievement_step6_1_screens/`) | 내용 |
|---|---|
| [01](quest_achievement_step6_1_screens/01-explicit-report-accept.png) | 보고 NPC가 있는 EXPLICIT 퀘스트의 수락 버튼 |
| [02](quest_achievement_step6_1_screens/02-staged-journal.png) | 정렬된 다단계 목표, 720p |
| [03](quest_achievement_step6_1_screens/03-archive-protected.png) | Archive 보호 상태 |
| [04](quest_achievement_step6_1_screens/04-toast-after-return.png) | 원정 왕복 뒤에도 이어지는 Toast(뒤에 3건 대기) |
| [05](quest_achievement_step6_1_screens/05-journal-replaced-inventory.png) | 인벤토리를 대신한 저널 |
| [06](quest_achievement_step6_1_screens/06-remote-client-new-host.png), [07](quest_achievement_step6_1_screens/07-remote-client-restored-host.png) | 새 호스트와 복원된 호스트에 접속한 원격 클라이언트 |
| [08](quest_achievement_step6_1_screens/08-hud-1920x1080.png), [09](quest_achievement_step6_1_screens/09-achievements-2560x1600.png) | 1080p HUD, 2560×1600 도전과제 |

모두 엔진이 그린 실제 화면이며 표시된 퀘스트는 테스트 fixture다. 04·08·09는 `docs/` PNG 1 MiB 제한
(`tools/python_monster_editor/tests/test_step3_s2.py`)을 무손실 재압축으로는 맞출 수 없어, 픽셀 크기를 유지한 채 256색
팔레트로 양자화했다(dithering 없음). 배경 그라데이션에만 약한 색 띠가 생기고 UI 글자와 배치는 그대로다.

## 6. 호스트 교체

독립 프로세스 3개가 호스트를 두 번 바꾼다. A의 새 게임 → B의 새 게임 → A의 저장 복원(첫 세션과 같은 session ID). 매번 화면, pending,
대화 문맥, 안내, Tracker, Toast, 이력, 미러 표시, Tooltip, 입력 점유가 비었는지 확인한다. 응답 없는 요청을 남긴 채 호스트를 끝내고,
다음 세션 두 곳에 이전 호스트의 늦은 응답을 주입해 무시되는지 확인한다. 새 호스트에서 저널을 연 동안 다른 플레이어의 이동과 `run`
애니메이션, 원정과 적 복제가 계속되고, 닫은 뒤 자기 이동이 돌아온다. headless와 두 렌더러에서 PASS다.

세션이 끝난 뒤에도 공유 퀘스트 모델은 다음 세션이 덮어쓸 때까지 메모리에 남는다. 메뉴 상태에서는 표시도 저장도 되지 않으며 기존
설계라 바꾸지 않았다.

## 7. 구·신 Protocol v21

구조화 결과는 `622cd1c`에서 들어갔다. 그 부모 `8c458c9`를 미지원 기준, `06bfb8e`를 STEP 5.2 기준으로 고정했다.

| 호스트 | 클라이언트 | 결과 |
|---|---|---|
| 6.1 | 6.1 | PASS |
| 6.1 | 5.2 | PASS, 기존 Milo 단축 |
| 5.2 | 6.1 | PASS, 대화 GUI와 구조화 명령 |
| 미지원 | 6.1 | PASS, 읽기 전용 저널과 단축 fallback. 업적 수령 버튼 비활성, 보상은 PENDING 유지 |
| 6.1 | 미지원 | PASS |

접속, baseline, 수락, 완료, 수령, 업적 보상, 재접속, 종료를 포함한다. **소스 조합**이며 배포 EXE 조합은 NOT_RUN이다. capability는 baseline
직후 같은 reliable 채널로 오므로 "아직 안 옴"과 "미지원"의 구분 상태는 추가하지 않았다.

## 8. 성능

CPU 시간이며 전체 프레임 시간이 아니다. 15회의 중앙값 / 최대값, 단위 ms.

| 정의 수(종류별) | 닫힌 저널 통계 변경 전 → 후 | 처치 사건 전체 전 → 후 | 열린 저널 갱신 전 → 후 |
|---:|---|---|---|
| 0 | 0.02/0.03 → 0.01/0.01 | 0.07/0.11 → 0.06/0.07 | 0.02/0.03 → 0.02/0.03 |
| 10 | 0.23/0.36 → 0.07/0.09 | 0.28/0.37 → 0.09/0.11 | 0.57/0.75 → 0.58/0.63 |
| 50 | 0.85/1.32 → 0.06/0.08 | 1.00/1.50 → 0.21/0.24 | 2.77/3.31 → 3.09/3.68 |
| 100 | 1.57/1.94 → 0.06/0.07 | 1.88/2.32 → 0.37/0.41 | 6.37/7.10 → 7.67/7.91 |
| 500 | 8.08/8.68 → 0.06/0.08 | 10.48/11.54 → 1.63/1.82 | 38.2/39.2 → 42.3/43.7 |

500개 동시 달성은 79.7 → 26.4ms(단일 측정)다. 열린 저널의 갱신은 이번에 최적화하지 않았고 500개에서 약 10% 느리게 측정됐다. 정의 500개를
한 주민이 모두 제공하면 대화 목록은 약 0.3초가 걸린다. 배포 콘텐츠는 퀘스트 1개, 도전과제 0개라 캐시는 추가하지 않았다.

화면 300회 뒤 노드 510 → 494, 리소스 569, 정적 메모리 약 201MB(500개, 기준선 약 200MB). 화면 100회·원정 5회·세션 20회 반복 뒤 signal 연결 수가
같고 pending·입력 점유·Tween이 0이다.

## 9. 최종 회귀

`41dfcd5`: Project Check PASS **8,921 / 1 / 25** assertions(기준선보다 +96), 릴리스 도구 62, 안정화 96, 렌더러별 안정화 6회씩 PASS, 구·신 v21 5조합,
roster 2·3인 렌더링, 세션 lifecycle, disconnect, protocol PASS.

`228ba89`(뒤의 차이는 테스트 클릭 방식뿐): 집중 검사 21종, Quest GUI ENet 2·3·4인과 호스트 교체를 headless·Compatibility·Forward+로, local 2·3·4인,
restart, worlds, world_runtime, forest, authority 2·3인을 실행했다. 아래 11절의 항목을 빼고 PASS다.

## 10. 검증 중 찾은 네트워크 결함

월드를 불러오느라 **응답이 늦었던 참가자에게 다른 플레이어가 약 1초에 한 번씩만 움직여 보였다.** Godot ENet은 응답이 늦으면 unreliable 패킷을
1/32까지 버리고 수 초에 걸쳐 회복한다.

- 발견: 렌더링 호스트 교체 반복에서 간헐적으로 `run`이 보이지 않았다. 처음 세운 "가려진 창의 렌더링 정지" 가설은 양쪽 프레임 공백이
  21ms 이하로 측정돼 버렸다. 실패한 실행만 호스트의 ENet throttle이 0/32였다.
- 재현: 한 참가자가 900ms 늦게 응답하면 수정 전 3/3회 0/32.
- 수정: 직접 연결마다 throttle 감속을 0으로 설정한다(`NetworkManager`). Protocol·채널·payload는 같고, ENet이 상대에게도 설정을 전달한다.
- 확인: 같은 조건에서 32/32 유지, Forward+ 24/24회 정상.

`docs/runtime_stabilization.md`에 원인 미확정으로 남아 있던 "snapshot이 초당 약 1개" 유형과 증상이 같다. 과거 실행의 throttle 값이 없어 같은
원인이라고 단정하지 않는다. snapshot은 왔지만 속도가 없던 유형은 별개이며 여전히 미확정이다.

## 11. 실패 기록

| 최초 실패 | 분류 | 이후 |
|---|---|---|
| questgui-2, worlds-2(`16014e8`), questgui-4 Compatibility, domain-only, v21 마지막 조합, protocol(`228ba89`), Compatibility 해상도 1회, Forward+ 호스트 교체 1회 | KNOWN_ENGINE_CRASH: 성공 marker 뒤 `0xC0000005`, 다른 오류 없음. 해당 실행은 실패로 유지 | 재실행 PASS |
| Forward+ 호스트 교체에서 `run` 미관찰 | FUNCTIONAL_FAILURE, 10절 | 수정 뒤 24/24 |
| 렌더링 안정화 테스트 11건 | FIXTURE_FAILURE: 스크롤이 반영되기 전 좌표를 클릭해 대화가 닫힘 | 보인 뒤 클릭하도록 수정, 12/12 |
| 같은 테스트의 New Game 클릭 미반응 2회 | FIXTURE_FAILURE로 추정: 실제 커서가 창 위에 있었음 | 시작 버튼을 신호로 실행 |
| v21 `6.1 호스트 + 미지원 클라이언트` 첫 실행 | FIXTURE_FAILURE: 구버전 `baseline_complete`가 이전 연결의 값을 유지 | 실제 기록을 기다리게 수정 |
| disconnect, roster, lifecycle 첫 재실행 | 실행 스크립트가 이전 증거 폴더를 재사용해 시작하지 못함 | 새 폴더에서 PASS |

## 12. 원격 CI

NOT_RUN. 사용자의 원격 Windows 생략 지시를 유지하고 이 브랜치 push에 `[skip ci]`를 붙였다. 새 workflow는 원격에서 실행된 적이 없으며
`windows-source`의 30분 제한 안에 끝나는지도 확인되지 않았다. 릴리스 증거 선택은 run ID·attempt·head SHA로 묶여 수동 실행에서도 같은 계약을 쓴다.

## 13. 완료 매트릭스

| ID | 판정 | 근거 |
|---|---|---|
| S6.1-01, 02 | PASS | 2절 |
| S6.1-03 ~ 06 | PASS | 정책별 실제 버튼, 권위 수락과 run 증가, 잘못된 주민·거리·회차 거절 |
| S6.1-07 ~ 09 | PASS | 실제 원정 왕복, 원격 왕복에서 대기 Toast 보존 |
| S6.1-10 | PASS | 씨앗 귀환 확정 경로(채널링 생략) |
| S6.1-11 ~ 14 | PASS | 공백·중복 baseline·회차 누계·새 게임·로드·호스트 교체 |
| S6.1-15 ~ 17 | PASS | 오프라인과 실제 ENet. 재평가는 통제된 fixture |
| S6.1-18 ~ 20 | PASS | 실제 제목 배치, 정의와 Save 레코드 동일성 |
| S6.1-21 ~ 23 | PASS | archive 7종, 표시·버튼·권위 일치. 거절 표현은 결과 주입으로 확인 |
| S6.1-24 ~ 29 | PASS | viewport 입력, 두 렌더러 |
| S6.1-30 ~ 32 | PASS | 4절 |
| S6.1-33, 34 | PASS | 5절 |
| S6.1-35 | NOT_RUN | 배치·입력은 실제 크기로 PASS, 물리 화면 전체 표시는 미확인 |
| S6.1-36 | NOT_RUN | 100%와 Windows 확대 150%는 PASS, 주 화면 125·150·200% 미실행 |
| S6.1-37 ~ 39 | PASS | 두 화면, 두 렌더러 |
| S6.1-40 ~ 43 | PASS | 6절 |
| S6.1-44, 45 | PASS | 7절, 소스 조합 |
| S6.1-46 ~ 48 | PASS | headless와 두 렌더러 |
| S6.1-49 | PASS | roster와 호스트 교체, 10절 수정 포함 |
| S6.1-50, 51 | PASS | Save v6 453, 이관 164, 저장 창 877 |
| S6.1-52 ~ 54 | PASS | 8절 |
| S6.1-55, 56 | PASS | 형식과 버전 변경 없음 |
| S6.1-57 | PASS | 8,921 assertions |
| S6.1-58 | PASS | 구조 검토와 릴리스 도구 테스트. 원격 실행 근거는 아님 |
| S6.1-59 | NOT_RUN | 12절 |
| S6.1-60, 61 | PASS | 전체 diff 검토(닫힌 뒤 포커스 이동 1건 수정), 이 문서 |
| S6.1-62 | READY_WITH_CONDITIONS | 14절 |
| Linux 실행 | OUT_OF_SCOPE | 과거 실패 기록은 그대로 보존 |

## 14. 판정

기능 판정 **PASS_WITH_KNOWN_ENGINE_ISSUES**, STEP 7 준비 상태 **READY_WITH_CONDITIONS**.

남은 조건과 위험:

1. 원격 Windows workflow를 한 번도 실행하지 않았다. 실행 시간과 종료 crash 빈도를 모른다.
2. 엔진 종료 crash는 성공한 검사도 실패로 끝낸다. 필수 gate에서의 처리는 `docs/known_issues.md` 정책대로 사람이 판단한다.
3. 주 화면 고DPI, 1080p를 넘는 물리 화면, 물리 마우스, 구버전 **배포 EXE** 조합은 STEP 7에서 확인해야 한다.
4. 혼잡한 실제 인터넷 회선에서 throttle 해제의 영향은 측정하지 않았다. 최대 4인의 작은 패킷이라는 판단에 근거한다.

로컬 로그는 임시 폴더에만 있다. master 병합과 STEP 7은 시작하지 않았다.
