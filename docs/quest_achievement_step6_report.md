# ReturnToCage Quest & Achievement STEP 6

## 기준과 배포 정책

작업 브랜치는 feature/quest-achievement-step6-gui다. 시작 SHA는
06bfb8e88d924194daa2d25fa821e693c1a8523e, STEP 5.2 기능 기준은
49330375d33186ccd37983f91d6240d1b9978435다. 원격 master
5a200d714bba79ffbe106a74d5cca53f1bfe07ea는 시작 SHA의 조상이다.
최종 기능 SHA는 3392d037927a2fb53429ec16cb9242c05c88956b다. Windows 공식 Godot 4.7.2.stable.official.ed1daf0bf로 검증했다.

공식 게임 지원은 Windows x86-64, Compatibility와 Forward+, 오프라인과 호스트 포함 2·3·4인
ENet, Windows 배포 EXE다. 게임의 Linux·WSL 실행은 OUT_OF_SCOPE다. STEP 5.1/5.2 Linux
roster 실패 기록은 유지했다. CI의 Windows 소스 job이 기존 Linux 필수 기능 검사와 신규
Quest GUI ENet을 수행하고 Windows build와 editor E2E의 선행 조건이 된다.
릴리스 후보 선택, SHA, 재시도 번호, artifact 검증은 기존 계약을 따른다. 독립 Python 편집기와
릴리스 도구 검사는 계속 수행한다. 원격 Windows는 NOT_RUN이다. 릴리스 EXE 게이트는 STEP 7 범위다.

## 화면과 조작

| 영역 | 구현과 조작 |
|---|---|
| 퀘스트 일지 | K 또는 HUD 버튼. 진행 중, 수락 가능, 완료 탭. 메인/서브와 개인/파티/월드, 반복 회차와 누계, 단계별 목표, 선행 조건과 보상. 현재 회차에 따라 한 탭에 표시한다. |
| 도전과제 일지 | L 또는 HUD 버튼. 전체/카테고리, 달성률, 단발·누적·복합 조건, UTC 달성 시각, 보상 수령. 숨김 미달성 카드의 제목·설명·조건·보상·진척을 가린다. |
| NPC 대화 | 기존 상호작용 키 E로 Milo와 대화한다. TALK 승인 후 수락·보고·수령을 명시적으로 선택한다. 권위 수령 조건은 유효한 거주민 대화다. 별도 수령 NPC 필드는 없다. |
| HUD | 진행 중인 퀘스트를 선택해 추적한다. 첫 신규 수락은 빈 Tracker에 자동 설정한다. 현재 단계 또는 보고·수령 안내를 표시하며 수령·정의 제거 시 해제한다. |
| Toast | 수락·단계 완료·목표 완료·퀘스트 보상·업적 달성에 표시한다. 한 건을 표시하고 최대 여덟 건을 대기시킨다. Save 로드 및 baseline으로 이력을 초기화하며 기존 기록을 재생하지 않는다. |
| 입력 | Esc로 현 창을 닫는다. LocalInputContext로 로컬 조작을 막으며 공유 시뮬레이션은 계속 진행한다. Q와 J는 기존 아이템과 공격 동작에 쓰인다. |

Boot의 QuestInterface CanvasLayer 아래 퀘스트/도전과제 저널, NPC 대화, Tracker/Toast를
분리했다. ItemList와 ScrollContainer, 기존 인벤토리 Theme과 아이템 아이콘 및 placeholder를 사용한다.

QuestReplicationService는 권위·오프라인 명령에도 공통 in-flight 보호를 적용한다.
QuestUICommandController는 호출 전에 추적을 등록하고, 동기 응답을 반환된 sequence와 대조한다.
원격 응답·시간 초과·취소도 같은 계층을 사용한다. 대화 generation으로 새 창과 이전 결과를
구분하고, 권위 측 TALK의 승인 게시 직전에는 원래 세션과 actor를 다시 확인한다. 구 v21
호스트에서는 읽기 일지와 기존 Milo 단축 상호작용을 사용한다. 취소는 요청 추적에 적용되며
실제 지급 결과는 이후 권위 모델에서 확인한다.

표시 모델은 값 DTO를 반환하며 아이템 그림에는 Texture2D를 사용한다. Save v6 이관,
Profile v1과 Protocol v21, 개인 및 공유 데이터 권위는 기존 모델과 복제 서비스가 담당한다.
모달의 선택, 보상 대기, Tracker 및 Toast는 화면 수명에 맞춰 정리한다.

## Windows 검증

- 수정 전 전체 검사는 37개 콘텐츠, 8,779 assertions, restart write/read 1/25, 부팅 PASS였다. 최종 검사는 PASS다. 8,815 assertions, restart 1/25, 콘텐츠 37개, Sprite Pipeline 및 부팅 정상 종료.
- 집중 검사로 STEP 5.2 30, STEP 5.1 143, 이벤트 31, 명령 64, Quest Journey 69,
  Save v6 453, Protocol v21 85, Inventory UI 169 assertions를 통과했다.
- 실제 Windows 렌더링 창에서 viewport 키·마우스 입력을 사용했다. Compatibility는
  1280×720, 1366×768, 2560×1440, 3840×2160, 1920×1200, 2560×1600,
  Forward+ D3D12는 1920×1080 창 설정을 사용했고 7건 모두 32 assertions를 통과했다.
  720p와 1080p의 후속 재검사는 각 36 assertions 및 정상 종료로 PASS다. Windows 작업 영역 제한으로 캡처의 실제 크기는
  1280×720, 1366×768, 1920×1061, 2560×1061 또는 3631×1061이었다.
  전체화면과 실제 DPI 설정 변경, 물리 마우스는 NOT_RUN이다.
- Windows 실제 렌더링 ENet 프로세스에서 대화 승인, 공유 수락·보고·한 번 지급,
  개인 업적 수령과 비노출, 호스트 저장·복원을 검사했다. 수집 사건은 권위 fixture가
  주입했다. 기존 Quest Journey는 실제 원정·채집 동작을 별도로 검증했다.
  최종 2인·3인과 4인 재실행에서 모든 역할이 성공 마커와 코드 0을 기록했다. 세 인원 구성에서 역할 1의 재접속, 본인 업적과 공유 수령 상태 복원, 기존 Toast 미재생을 검증했다. 최종 4인 첫 실행의 host는 성공 마커 뒤 3221225477로 종료했다. 2인·3인 이동 및 애니메이션 roster 재검사도 통과했다. 이전 3인 roster 역할 C는 성공 마커 뒤 종료 대기 timeout으로 별도 FAIL이다.
- 0/10/50/100/500개의 독립 정의와 실제 저널을 측정했다. 아래는 단일 실행 CPU 벽시계
  밀리초다. 해당 작업의 렌더링 프레임 시간과 GPU 메모리는 별도로 계측하지 않았다.

| 유형별 정의 수 | Quest 열기 | Quest 갱신 | Achievement 열기 | 탭 전환 2회 | 선택 |
|---:|---:|---:|---:|---:|---:|
| 0 | 0.60 | 0.04 | 0.59 | 0.01 | 0.00 |
| 10 | 4.02 | 0.82 | 2.21 | 2.89 | 2.50 |
| 50 | 4.50 | 2.98 | 1.91 | 4.19 | 2.57 |
| 100 | 8.67 | 7.35 | 4.06 | 6.10 | 2.45 |
| 500 | 39.87 | 38.40 | 21.79 | 20.77 | 2.52 |

500씩 등록했을 때 Godot 전역 static 메모리는 189,874,837 bytes, 리소스 566개, 객체 8,171개였다.
빈 목록은 173,660,273 bytes, 563개, 3,626개였다. 정의와 상태 객체도 포함된 수치다.
각 화면 100회, 총 300회 열고 닫은 뒤 노드 수는 510→494였다. 입력 점유와 pending 요청은 0이었다.
성능·수명 probe의 12 assertions가 통과했다.

## 실패 기록과 증거

초기 전체 검사에서 세션 종료 인자가 bool 핸들러로 들어가 실패했다. 명시적 핸들러로 수정했다.
원격 대화의 승인 대기 경로에서 빈 배열 타입이 맞지 않는 오류를 수정했다. 입력 테스트에서
거주민 선택 우선순위와 deferred 화면 갱신 대기 및 메뉴 정리 완료 조건을 보완했다.
최초 4인 렌더링의 역할 3과 별도 전체 검사 콘텐츠 프로세스의 성공 마커 이후 3221225477은
KNOWN_ENGINE_CRASH로 기록했다. 4인 검증 중 나온 ENet 채널 오류와 재접속 미완료는 별도
실패 이력이다. 독립 Python 릴리스 경계 검사는 62개를 통과했다. 최초 실행에서 상속된
빈 GIT_CONFIG_VALUE_0이 Windows의 환경 변수 복원 중 사라져 임시 fixture의 git init이
8회 실패했다. 로컬 테스트 프로세스에서만 GIT_CONFIG_* 전달을 제거해 재실행했다.

로컬 증거 폴더는 %TEMP%/rtc-step6-matrix, %TEMP%/rtc-step6-final,
%TEMP%/rtc-step6-resume 및 %TEMP%/rtc-step6-delivery와 %TEMP%/rtc-step6-final-verify다. 렌더링 하위 폴더의 quest-active.png,
dialogue.png, achievement-hidden.png, achievement-claimed.png는 엔진 화면이다.
테스트 사용자 데이터는 실행별로 분리했다.

## 완료 매트릭스

| ID | 판정 | 실행 근거 또는 범위 |
|---|---|---|
| S6-01 | PASS | 원격 두 SHA와 feature의 조상 관계 확인 |
| S6-02 | PASS | Windows 공식 지원 문서 |
| S6-03 | PASS | Linux 게임 실행 OUT_OF_SCOPE, 과거 이력 보존 |
| S6-04 | PASS | Windows source → build/editor → release 계약 |
| S6-05 | PASS | TALK, ACCEPT, CLAIM, 업적 CLAIM 동기 재진입 검사 |
| S6-06 | PASS | 공통 컨트롤러 |
| S6-07 | PASS | 오프라인 UI/호스트 요청 |
| S6-08 | PASS | ENet 원격 응답 |
| S6-09 | PASS | 취소와 timeout 중심 검사 |
| S6-10 | PASS | 대화 generation 및 동기 종료 |
| S6-11 | PASS | 늦은 응답 sequence 격리 |
| S6-12 | PASS | 복사 DTO |
| S6-13 | PASS | 본인/숨김 DTO |
| S6-14 | PASS | 실제 창 |
| S6-15 | PASS | 세 탭 |
| S6-16 | PASS | 기존 enum 표시 |
| S6-17 | PASS | scope 표시와 기존 owner 회귀 |
| S6-18 | PASS | 단계 표시와 기존 단계형 검증 |
| S6-19 | PASS | 회차·누계 표시와 기존 보존 회귀 |
| S6-20 | PASS | 선행 조건과 잠금 이유 |
| S6-21 | PASS | 보상 행·지급 위치·해금 |
| S6-22 | PASS | 추적과 자동 초기 선택 |
| S6-23 | PASS | 실제 창과 빈 목록 benchmark |
| S6-24 | PASS | 기존 카테고리 |
| S6-25 | PASS | 조건·수치 표시 |
| S6-26 | PASS | 복합 조건 fixture 및 기존 AND 도메인 검사 |
| S6-27 | PASS | concealed와 표시 정보 제거 |
| S6-28 | PASS | UTC 표시 |
| S6-29 | PASS | 오프라인/원격 UI |
| S6-30 | PASS | 기존 공간 부족/재시도 도메인 회귀. 신규 실제 창에서는 수령 성공 경로 |
| S6-31 | PASS | 중복 요청 차단과 지급 증분 |
| S6-32 | PASS | 대화 승인 후 버튼 |
| S6-33 | PASS | 로컬/원격 |
| S6-34 | PASS | 로컬/원격 |
| S6-35 | PASS | 로컬/원격 |
| S6-36 | PASS | 기존 Journey 및 신규 중복 TALK 검사 |
| S6-37 | PASS | 기존 intent 범위/actor 검사 |
| S6-38 | PASS | 실제 창의 HUD와 추적 선택 |
| S6-39 | PASS | 활성 목표·보고/보상 상태를 읽음. 단계별 도메인 회귀 포함 |
| S6-40 | PASS | 퀘스트 live 상태 전이 및 큐 |
| S6-41 | PASS | owner-private live 업적 및 큐 |
| S6-42 | PASS | 재접속 기본선 증거, 기존 로드 회귀 |
| S6-43 | PASS | 단일 Tween과 유한 큐 |
| S6-44 | PASS | Inventory UI 169 |
| S6-45 | PASS | Esc가 활성 창만 닫음 |
| S6-46 | PASS | LocalInputContext 점유 및 해제 검사 |
| S6-47 | PASS | 실제 ENet 창과 게임 시뮬레이션 활성 검사 |
| S6-48 | NOT_RUN | 창 크기 옵션과 캡처 확인. 요청한 고해상도 일부는 Windows가 제한했으며 DPI 미검사 |
| S6-49 | PASS | GL Compatibility 창 |
| S6-50 | PASS | D3D12 Forward+ 창 |
| S6-51 | PASS | Windows 렌더링 2인 |
| S6-52 | PASS | Windows 렌더링 3인 |
| S6-53 | PASS | Windows 렌더링 4인 |
| S6-54 | PASS | 3·4인 원격에서 수락 성공 1건과 이미 수락됨 거절을 확인. 공용 보상 한 번 지급 |
| S6-55 | PASS | 원격 owner 보상/업적 비노출 |
| S6-56 | NOT_RUN | 동일 host 재접속 PASS. 호스트 교체 GUI는 NOT_RUN |
| S6-57 | PASS | ready/FAILED 표현 및 기존 baseline 검증 |
| S6-58 | NOT_RUN | 계약·fallback 유지와 v21 집중 검사 PASS. 새 GUI와 구 바이너리의 조합은 미실행 |
| S6-59 | PASS | Save v6 453 및 마이그레이션 포함 전체 검사 |
| S6-60 | PASS | Protocol v21 85와 실제 ENet |
| S6-61 | PASS | STEP 5.2 30 및 전체 표준 실행 |
| S6-62 | PASS | 300회와 종료 후 객체 수 |
| S6-63 | PASS | 독립 정의 500개와 정적 메모리/노드 수 |
| S6-64 | PASS | 전체 Windows Project Check, 최초 AV 보존 |
| S6-65 | PASS | Windows 렌더링 이동/애니메이션 roster |
| S6-66 | NOT_RUN | 원격 Windows CI 생략 |
| S6-67 | PASS | 37개 콘텐츠 및 Sprite Pipeline |
| S6-68 | PASS | 권위·입력·수명주기 및 변경 목록 검토 |
| S6-69 | PASS | 이 문서와 연동 계약 |
| S6-70 | BLOCKED | 필수 Windows 범위와 미검증 조건 참조 |

## STEP 7 준비 상태

기능 판정은 **PASS_WITH_KNOWN_ENGINE_ISSUES**, STEP 7 준비 상태는 **NOT_READY**다. 로컬 기능 회귀와 신규 2·3·4인 검사가 통과했다. 새 GUI와 구 바이너리 조합, 호스트 교체, 실제 DPI 및 전체화면 등 미검증 항목이 남아 있다. 독립 도구 및 원격 배포 게이트의 상태도 별도로 기록했다.

실제 DPI와 전체화면, 별도 GUI 상태의 독립 움직임·애니메이션, 호스트 교체, 원격 릴리스
게이트는 추가 검증이 필요하다. 등록된 기본 콘텐츠는 37개이며 퀘스트는 sewer_supplies 1개,
도전과제는 0개다. 실제 콘텐츠 후보로 기존 KILL_ENEMY 기반 첫 하수구 사냥과
COMPLETE_ADVENTURE 기반 첫 귀환을 무보상으로 제작할 수 있다. 이번 구현의 추가 정의는 테스트에 한정했다.
