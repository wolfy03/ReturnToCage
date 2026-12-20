# 플레이어 액티브 스킬 · Claude용 단계별 프롬프트

**S1은 완료됐다. S2부터 한 번에 한 블록씩 복사한다.** 이 PC에서는 `D:\Godot_Project\ReturnToCage\return-to-cage`를 Claude Code의 작업 폴더로 연다. 각 블록은 새 대화에서도 단독으로 사용할 수 있다.

1. 아래에서 해당 단계의 코드 블록 전체를 복사한다. 공통 지시를 따로 붙일 필요가 없다.
2. Claude가 보고한 통과 조건, 미검증 항목, 원격 커밋을 확인한다. 선행 단계가 끝나지 않았다면 해당 단계부터 마무리한다.
3. 다음 단계는 새 블록으로 요청한다. S8은 세 작업을 차례로 처리하는 한 블록이다. S9에서 스킬 인수를 마친다.

[S2 쿨다운](#s2-플레이어별-쿨다운) · [S3 저장](#s3-저장과-복원) · [S4 발동](#s4-호스트의-스킬-발동-처리) · [S5 입력](#s5-오프라인-숫자-키-입력) · [S6 HUD](#s6-두-슬롯-hud와-거절-사유) · [S7 프로토콜](#s7-네트워크-메시지와-프로토콜) · [S8 멀티플레이](#s8-멀티플레이-발동과-소유자-동기화) · [S9 최종 검증](#s9-실제-플레이와-최종-회귀-검증)

[원본 지시서](player_skill_system_instructions.md) · [S1 인수인계와 실행 환경](player_skill_claude_handoff.md) · [검증 기록](testing.md) · [저장소 규칙](../CLAUDE.md) · [완료 절차](../AGENTS.md)

## S2 플레이어별 쿨다운

```text
ReturnToCage의 플레이어 액티브 스킬 S2(플레이어별 쿨다운)만 진행해 줘.
먼저 CLAUDE.md, AGENTS.md, docs/player_skill_system_instructions.md의 공통 규칙과 S2 전체를 읽어. 현재 브랜치·변경 파일·버전과 S1 완료 여부를 코드와 테스트로 확인해. 선행 작업이 빠졌다면 누락 내용을 보고하고 멈춰.
S1의 두 스킬과 ContentRegistry.get_skill_by_slot()이 있는지 확인해. docs/player_skill_claude_handoff.md의 코드 경로와 생명 주기 주의점도 읽어. S1 단독 검사는 tests/test_runner.tscn에 -- --skill-definitions-only를 전달해 실행해.

1. core/models/session/skill_state.gd에 타입이 있는 SkillState extends RefCounted를 만들고 PlayerState가 하나씩 소유하게 해. 스킬 ID별 remaining(id), start(id, seconds), tick(delta), reset()을 구현해. 만료 항목은 지우고 시작·만료 신호는 각각 한 번만 보내.
2. GameSession._process()에서 기존 효과와 같은 delta를 한 번씩 적용해. 권위가 있고 세션이 유효한 정착지·원정에서 연결된 ALIVE 플레이어만 진행하고 effects.paused도 확인해. 액터나 PlayerRuntimeState에 타이머를 두지 마.
3. A만 질주 쿨다운을 12초로 시작하고 4초 뒤 A는 8초, B는 0초인지 검증해. 다른 스킬과의 독립성, 월드·액터 교체, detach 후 다른 peer_id로 같은 player_id 재접속, 사망·부활을 시험해. complete_respawn()과 arm_player_life() 사이에 조기 재개되지 않는지 확인해.
4. 큰 delta에도 만료 신호가 한 번만 발생하고 음수·NaN·무한대로 시간이 늘거나 손상되지 않는지 확인해. 일시정지·비권위 미러에서는 감소와 만료를 막고 PlayerState.reset()과 새 세션에서 초기화되는지 검사해. 저장 v6, 프로토콜 v22, 입력과 발동 경로는 유지해.

$Godot에 설치된 Godot 4.8 콘솔 경로를 지정하고 실제 저장·프로필과 분리된 임시 사용자 경로에서 변경 전과 후에 각각 아래 검사를 실행해.
& $Godot --version
python tools/check_project.py --godot $Godot
git diff --check

멀티플레이에 영향이 있으면 CLAUDE.md의 추가 검사도 순차 실행해. 새 단위·통합 테스트는 tests/test_runner.gd의 run_all()에 등록해. 새 .uid와 CSV 재임포트 결과도 확인해.
세션 구조 문서(docs/session_architecture.md)와 docs/testing.md에 변경 내용과 검증 결과를 남겨. 기존 실패와 새 실패를 구분하고 새 실패는 수정하고 필수 검사가 통과해야 커밋해. 검증 후 S2 변경만 커밋·푸시하고 원격 반영을 확인해.
변경 경로, 검사 결과, 미검증 항목과 위험, 커밋 ID를 보고해. 다음 단계(S3)로 넘어가지 마.
```

## S3 저장과 복원

```text
ReturnToCage의 플레이어 액티브 스킬 S3(저장과 복원)만 진행해 줘.
먼저 CLAUDE.md, AGENTS.md, docs/player_skill_system_instructions.md의 공통 규칙과 S3 전체를 읽어. 현재 브랜치·변경 파일·버전과 S2 완료 여부를 코드와 테스트로 확인해. 선행 작업이 빠졌다면 누락 내용을 보고하고 멈춰.
S2에서 PlayerState가 플레이어별 SkillState를 소유하고 재접속 후 잔여 시간이 유지되는지 확인해.

1. SaveManager.CURRENT_VERSION을 현재 값에서 다음 버전으로 올려(기준 v6 → v7). migrate_with_warnings()에서 구버전 입력을 복제하고 모든 플레이어의 player_state.skill_cooldowns를 빈 배열로 초기화해. 과거 마이그레이션과 v6 입력 fixture는 유지해.
2. GameSession.export_persistent_state()와 SessionSnapshot.build_persistent()에 전용 코덱을 연결해. [{"skill_id":"skill_sprint","remaining":8.0}] 형식으로 ID순 저장하고 active_effects는 기존 경로만 사용해. 스태미나·peer ID·시퀀스는 제외해.
3. 필수 키 누락, 중복·미등록 ID, 0 이하·비유한·정의 상한 초과 시간, skill: 출처의 효과 ID 불일치와 효과보다 짧은 쿨다운을 복원 확정 전에 거절해. 실패 시 기존 세션 보존, 백업 복구와 구버전 내보내기 시 상태 유실 방지를 검사해.
4. S4 발동 서비스 없이 합성 데이터로 질주 시작 2초 뒤 정착지 저장·복원을 재현해. 효과 2초와 쿨다운 10초가 남아야 해. 새 게임·구버전·분리된 두 번째 플레이어·손상 주 파일과 정상 백업·원정 저장 제한도 검사해. 원문 S3의 테스트·프로브에서 현재 버전 기대값만 갱신해.

$Godot에 설치된 Godot 4.8 콘솔 경로를 지정하고 실제 저장·프로필과 분리된 임시 사용자 경로에서 변경 전과 후에 각각 아래 검사를 실행해.
& $Godot --version
python tools/check_project.py --godot $Godot
git diff --check

멀티플레이에 영향이 있으면 CLAUDE.md의 추가 검사도 순차 실행해. 새 단위·통합 테스트는 tests/test_runner.gd의 run_all()에 등록해. 새 .uid와 CSV 재임포트 결과도 확인해.
저장 형식 문서(docs/save_format.md)와 docs/testing.md에 변경 내용과 검증 결과를 남겨. 기존 실패와 새 실패를 구분하고 새 실패는 수정하고 필수 검사가 통과해야 커밋해. 검증 후 S3 변경만 커밋·푸시하고 원격 반영을 확인해.
변경 경로, 검사 결과, 미검증 항목과 위험, 커밋 ID를 보고해. 다음 단계(S4)로 넘어가지 마.
```

## S4 호스트의 스킬 발동 처리

```text
ReturnToCage의 플레이어 액티브 스킬 S4(호스트의 스킬 발동 처리)만 진행해 줘.
먼저 CLAUDE.md, AGENTS.md, docs/player_skill_system_instructions.md의 공통 규칙과 S4 전체를 읽어. 현재 브랜치·변경 파일·버전과 S3 완료 여부를 코드와 테스트로 확인해. 선행 작업이 빠졌다면 누락 내용을 보고하고 멈춰.
S3에서 효과와 쿨다운이 함께 복원되고 손상된 저장이 거절되는지 확인해.

1. core/services/skill_service.gd에 SkillService를 구현해. GameSession.resolve_skill_access(player_id, skill_id)는 정의의 기본 권한과 최종 비용을 부작용 없이 반환하게 해. 퍽·키 입력·HUD·RPC는 추가하지 마.
2. try_use(actor, slot)에서 시뮬레이션 권위, 실제 연결된 현재 액터·생명·세션·월드, 생존, IDLE, 등반·귀환·예약 입력 여부, 권한·쿨다운·효과·기력을 검사해. 공중 사용은 허용해. 오프라인의 빈 world_id는 세션과 현재 액터로 확인해.
3. 실행 인자를 준비하고 CombatComponent.can_spend_stamina()/spend_stamina()로 한 번만 지불해. 쿨다운과 skill:<skill_id> 출처의 효과를 함께 확정하고 통지를 모아 콜백의 중간 저장·재발동을 막아. 성공 후에만 실행 이벤트를 보내고 타입 있는 결과에 코드·슬롯·실제 비용을 담아.
4. 기력 100·속도 190에서 질주 직후 기력 80·속도 235, 4초 뒤 속도 190, 12초 뒤 재사용을 검증해. 기력 재생은 별도 검사해. LOCKED, COOLDOWN, NO_STAMINA(기력 19), BUSY, 피격·회피·후딜·등반·귀환·예약·재진입에서 기존 상태 보존을 확인해. 격리된 테스트 권한으로만 수비 태세의 방어 +4와 최소 피해 1을 검증해.

$Godot에 설치된 Godot 4.8 콘솔 경로를 지정하고 실제 저장·프로필과 분리된 임시 사용자 경로에서 변경 전과 후에 각각 아래 검사를 실행해.
& $Godot --version
python tools/check_project.py --godot $Godot
git diff --check

멀티플레이에 영향이 있으면 CLAUDE.md의 추가 검사도 순차 실행해. 새 단위·통합 테스트는 tests/test_runner.gd의 run_all()에 등록해. 새 .uid와 CSV 재임포트 결과도 확인해.
세션 구조 문서(docs/session_architecture.md)와 docs/testing.md에 변경 내용과 검증 결과를 남겨. 기존 실패와 새 실패를 구분하고 새 실패는 수정하고 필수 검사가 통과해야 커밋해. 검증 후 S4 변경만 커밋·푸시하고 원격 반영을 확인해.
변경 경로, 검사 결과, 미검증 항목과 위험, 커밋 ID를 보고해. 다음 단계(S5)로 넘어가지 마.
```

## S5 오프라인 숫자 키 입력

```text
ReturnToCage의 플레이어 액티브 스킬 S5(오프라인 숫자 키 입력)만 진행해 줘.
먼저 CLAUDE.md, AGENTS.md, docs/player_skill_system_instructions.md의 공통 규칙과 S5 전체를 읽어. 현재 브랜치·변경 파일·버전과 S4 완료 여부를 코드와 테스트로 확인해. 선행 작업이 빠졌다면 누락 내용을 보고하고 멈춰.
S4의 공통 발동 서비스가 질주 성공과 수비 태세 잠금을 구별하고 거절 시 예약 입력을 보존하는지 확인해.

1. project.godot에 숫자 행 1·2를 use_skill_1, use_skill_2로 등록해. J·Shift·Q·K·L·I·P는 유지해. LocalInputContext.GAMEPLAY_ACTIONS와 PlayerInputComponent._handle_gameplay_input()에 추가하고 _is_fresh_press()를 통과할 때만 skill_requested(slot)을 보내. 런타임 InputMap 등록이나 중복 폴링은 하지 마.
2. player.tscn의 NetworkSkill 자식을 player.gd에서 NetworkDodge 패턴으로 연결·해제해. 오프라인 로컬 권위 액터만 S4를 호출해. 멀티플레이 호스트·클라이언트와 원격 표현 액터에는 스킬 입력을 열지 마.
3. tests/unit/test_local_input_context.gd에서 창 소유자 두 명, 포커스 상실, 키를 누른 채 창 닫기, 키 반복, 액터 교체를 재현해. 1을 길게 눌러도 한 번만 발동하고 떼었다 다시 눌러야 재시도하는지 확인해. 잠긴 2번 거절과 기존 공격 콤보·회피 예약 보존도 확인해.

$Godot에 설치된 Godot 4.8 콘솔 경로를 지정하고 실제 저장·프로필과 분리된 임시 사용자 경로에서 변경 전과 후에 각각 아래 검사를 실행해.
& $Godot --version
python tools/check_project.py --godot $Godot
git diff --check

멀티플레이에 영향이 있으면 CLAUDE.md의 추가 검사도 순차 실행해. 새 단위·통합 테스트는 tests/test_runner.gd의 run_all()에 등록해. 새 .uid와 CSV 재임포트 결과도 확인해.
조작 문서(docs/controls.md)와 docs/testing.md에 변경 내용과 검증 결과를 남겨. 기존 실패와 새 실패를 구분하고 새 실패는 수정하고 필수 검사가 통과해야 커밋해. 검증 후 S5 변경만 커밋·푸시하고 원격 반영을 확인해.
변경 경로, 검사 결과, 미검증 항목과 위험, 커밋 ID를 보고해. 다음 단계(S6)로 넘어가지 마.
```

## S6 두 슬롯 HUD와 거절 사유

```text
ReturnToCage의 플레이어 액티브 스킬 S6(두 슬롯 HUD와 거절 사유)만 진행해 줘.
먼저 CLAUDE.md, AGENTS.md, docs/player_skill_system_instructions.md의 공통 규칙과 S6 전체를 읽어. 현재 브랜치·변경 파일·버전과 S5 완료 여부를 코드와 테스트로 확인해. 선행 작업이 빠졌다면 누락 내용을 보고하고 멈춰.
S5에서 오프라인 1번은 한 번만 발동하고 2번은 거절되며 멀티플레이 입력은 차단되는지 확인해.

1. ui/skills/에 작은 표시 컴포넌트를 만들고 ui/game_hud.gd의 _build_ui(), _bind_player(), 전환·세션 종료 경로에 연결해. 재바인딩 후 이전 플레이어의 이벤트를 무시하고 서버 전용 액터에는 UI를 만들지 마.
2. S4의 resolve_skill_access()에서 실제 비용과 권한을 읽어. 키·이름·비용, 잠김·사용 가능·효과 지속·쿨다운·기력 부족을 구별하고 지속 시간과 쿨다운을 동시에 표시해. 표시값이 바뀔 때만 갱신하고 거절 사유는 짧은 번역 문구로 보여 줘. 성공 연출과 분리해.
3. 새 게임의 1번 사용 가능·2번 잠김, 질주 4초 뒤 효과 표시 종료와 대기 8초, 정착지 저장·로드 직후 모델과 HUD 일치를 검사해. 한영 전환과 1280×720·1920×1080에서 인벤토리·퀘스트·귀환 표시와 겹침을 실제 화면으로 확인해. 화면 검증과 헤드리스 결과를 구분해. 멀티플레이 입력은 계속 차단해.

$Godot에 설치된 Godot 4.8 콘솔 경로를 지정하고 실제 저장·프로필과 분리된 임시 사용자 경로에서 변경 전과 후에 각각 아래 검사를 실행해.
& $Godot --version
python tools/check_project.py --godot $Godot
git diff --check

멀티플레이에 영향이 있으면 CLAUDE.md의 추가 검사도 순차 실행해. 새 단위·통합 테스트는 tests/test_runner.gd의 run_all()에 등록해. 새 .uid와 CSV 재임포트 결과도 확인해.
조작·번역 문서(docs/controls.md, docs/localization.md)와 docs/testing.md에 변경 내용과 검증 결과를 남겨. 기존 실패와 새 실패를 구분하고 새 실패는 수정하고 필수 검사가 통과해야 커밋해. 검증 후 S6 변경만 커밋·푸시하고 원격 반영을 확인해.
변경 경로, 검사 결과, 미검증 항목과 위험, 커밋 ID를 보고해. 다음 단계(S7)로 넘어가지 마.
```

## S7 네트워크 메시지와 프로토콜

```text
ReturnToCage의 플레이어 액티브 스킬 S7(네트워크 메시지와 프로토콜)만 진행해 줘.
먼저 CLAUDE.md, AGENTS.md, docs/player_skill_system_instructions.md의 공통 규칙과 S7 전체를 읽어. 현재 브랜치·변경 파일·버전과 S6 완료 여부를 코드와 테스트로 확인해. 선행 작업이 빠졌다면 누락 내용을 보고하고 멈춰.
S6의 오프라인 HUD와 S4의 발동 결과를 확인해. 멀티플레이 스킬 입력은 이번 단계 내내 비활성화해.

1. core/models/network/에 PlayerSkillCommand, 결과, 소유자 스냅샷을 만들고 to_payload()/from_payload()를 검증해. 명령은 슬롯·증가 sequence·세션·연결 세대·월드 ID와 revision·생명 문맥으로 제한해. 신원은 호스트가 연결에서 구하고 클라이언트가 비용·효과·퍽을 지정할 수 없게 해.
2. autoload/network_manager.gd에 요청, 요청자 결과, 소유자 상태, 같은 월드 성공 표현 RPC와 신호를 선언해. core/network/network_protocol.gd의 실제 버전을 확인하고 이 단계에서 한 번 올려(기준 v22 → v23). test_network_input_validation.gd와 test_protocol_v21_snapshots.gd 등 현재 버전 고정값과 구버전 핸드셰이크 거절을 확인해.
3. 소유자 상태는 식별 문맥·증가 revision·두 슬롯의 ID·최종 비용·권한·쿨다운과 효과 잔여 시간을 한꺼번에 검증해. 표현에는 발동자·스킬 ID·중복 방지 번호·월드 문맥만 담아.
4. 정상 왕복, 잘못된 타입·길이·슬롯·소유자, 누락 슬롯·중복 ID, 음수·비유한 시간, 구버전 연결을 시험해. 잘못된 패킷이 모델이나 HUD를 일부라도 바꾸지 않는지 확인해. 실제 원격 발동과 복제 연결은 다음 단계에 남겨 둬.

$Godot에 설치된 Godot 4.8 콘솔 경로를 지정하고 실제 저장·프로필과 분리된 임시 사용자 경로에서 변경 전과 후에 각각 아래 검사를 실행해.
& $Godot --version
python tools/check_project.py --godot $Godot
git diff --check

CLAUDE.md의 멀티플레이 검사를 순차 실행해. 새 단위·통합 테스트는 tests/test_runner.gd의 run_all()에 등록해. 새 .uid와 CSV 재임포트 결과도 확인해.
멀티플레이 문서(docs/multiplayer.md)와 docs/testing.md에 변경 내용과 검증 결과를 남겨. 기존 실패와 새 실패를 구분하고 새 실패는 수정하고 필수 검사가 통과해야 커밋해. 검증 후 S7 변경만 커밋·푸시하고 원격 반영을 확인해.
변경 경로, 검사 결과, 미검증 항목과 위험, 커밋 ID를 보고해. 다음 단계(S8)로 넘어가지 마.
```

## S8 멀티플레이 발동과 소유자 동기화

```text
ReturnToCage의 플레이어 액티브 스킬 S8(멀티플레이 발동과 소유자 동기화)만 진행해 줘.
먼저 CLAUDE.md, AGENTS.md, docs/player_skill_system_instructions.md의 공통 규칙과 S8 전체를 읽어. 현재 브랜치·변경 파일·버전과 S7 완료 여부를 코드와 테스트로 확인해. 선행 작업이 빠졌다면 누락 내용을 보고하고 멈춰.
S7의 명령·결과·소유자 스냅샷과 RPC, 구버전 거절을 확인해. 아래 세 작업을 순서대로 구현하고 세 작업의 검사를 모두 마칠 때까지 멀티플레이 키 입력을 열지 마.

1. 호스트 처리 — NetworkSkill에서 호스트 로컬·원격 요청을 같은 서버 함수로 모아. valid_command_sender(), 월드 준비, 세션·연결·월드·생명 문맥을 검증해. 유효한 sequence는 게임 규칙 검사 전에 연결 단위로 소비해. S4를 한 번만 호출하고 거절은 요청자에게만, 성공 표현은 같은 월드의 준비된 피어에게만 보내. 중복 요청·표현, 거절 후 같은 번호 재시도, 액터 교체와 사망 전 패킷을 검사해.
2. 소유자 전송 — core/boot.tscn의 NetworkServices 아래에 복제 서비스를 연결해. 준비·재입장·발동·효과 만료·쿨다운 종료·권한 변경 때 소유자에게 신뢰 전송하고 전환 누락은 준비 시 전체 상태로 교정해. 매 프레임 신뢰 전송하지 마. 스태미나는 PlayerCombatRuntimeSnapshot을 유지해. 다른 피어에게 비용·쿨다운이 노출되지 않는지 검사해.
3. 클라이언트 적용 — PlayerPrivateStateSnapshot과 대조해 해당 skill: 출처만 교체·제거해. EffectRuntimeModel과 StatBlock을 유지하고 개인 상태가 모델을 교체하면 다시 바인딩해. 장비·음식·퀘스트 보존, 장비창과 preview_equipment_stats()의 시작·종료 반영을 검사해. 표현 이벤트로 효과를 실행하지 말고 HUD 시간 추정은 표시로 한정해. 최초 동기화 전·연결 종료·월드 전환 중에는 입력을 잠그고 오래된 결과를 버려. 중간 합류와 재접속을 검사해.
4. 세 작업을 검증한 뒤 멀티플레이 입력을 활성화해. 실제 2인 ENet에서 호스트·원격 발동, 요청자 스태미나만 한 번 감소, 분리 월드 수신 범위와 재접속 교정을 다시 확인해. 퍽 연동은 P5까지 보류해.

$Godot에 설치된 Godot 4.8 콘솔 경로를 지정하고 실제 저장·프로필과 분리된 임시 사용자 경로에서 변경 전과 후에 각각 아래 검사를 실행해.
& $Godot --version
python tools/check_project.py --godot $Godot
git diff --check

CLAUDE.md의 멀티플레이 검사를 순차 실행해. 새 단위·통합 테스트는 tests/test_runner.gd의 run_all()에 등록해. 새 .uid와 CSV 재임포트 결과도 확인해.
멀티플레이·조작 문서(docs/multiplayer.md, docs/controls.md)와 docs/testing.md에 변경 내용과 검증 결과를 남겨. 기존 실패와 새 실패를 구분하고 새 실패는 수정하고 필수 검사가 통과해야 커밋해. 검증 후 S8 변경만 커밋·푸시하고 원격 반영을 확인해.
변경 경로, 검사 결과, 미검증 항목과 위험, 커밋 ID를 보고해. 다음 단계(S9)로 넘어가지 마.
```

## S9 실제 플레이와 최종 회귀 검증

```text
ReturnToCage의 플레이어 액티브 스킬 S9(실제 플레이와 최종 회귀 검증)만 진행해 줘.
먼저 CLAUDE.md, AGENTS.md, docs/player_skill_system_instructions.md의 공통 규칙과 S9 전체를 읽어. 현재 브랜치·변경 파일·버전과 S8 완료 여부를 코드와 테스트로 확인해. 선행 작업이 빠졌다면 누락 내용을 보고하고 멈춰.
S8에서 호스트와 원격 발동, 소유자 교정, 중복 방지와 월드별 수신 범위가 연결됐는지 확인해. S1~S8의 실제 구현을 기준으로 인수 검증하고 발견한 스킬 회귀만 수정해.

1. tests/integration/에 정착지 질주 → 원정 진입 → 효과 만료 → 쿨다운 종료 후 재사용 → 사망·부활 → 정착지 저장·재로드를 추가해. 공격·회피를 섞고 새 게임 초기화, 같은 스탯을 쓰는 장비·음식과 공존, 장비창 미리보기까지 검증해.
2. 기존 ENet 프로브 패턴으로 원격 사용과 분리 월드를 자동화해. CLAUDE.md 0절의 재시작·월드·서버 런타임·숲 검사를 각각 독립된 사용자 경로에서 순차 실행해. 별도로 4인을 두 월드로 나눠 동시 입력, 같은 월드의 성공 표현, 소유자별 비용·쿨다운 수신 범위를 검사해.
3. 실제 게임 화면에서 숫자 키, 잠금, 잔여 시간, 한영 전환을 확인해. 싱글·호스트·원격 각각에서 퍽 없이 질주가 동작하고 수비 태세가 잠겨 있어야 해. 테스트용 권한이 운영 콘텐츠에 남지 않았는지 확인해.
4. docs/testing.md에 재현 명령, 참여 인원·월드 구성, 자동 검사와 실제 화면 확인 결과, 미실행 항목·사유를 기록해. 빠진 필수 검사는 인수 보류로 표시해. P5 권한 연동 후 두 스킬을 다시 확인해야 한다는 점만 인계해.

$Godot에 설치된 Godot 4.8 콘솔 경로를 지정하고 실제 저장·프로필과 분리된 임시 사용자 경로에서 변경 전과 후에 각각 아래 검사를 실행해.
& $Godot --version
python tools/check_project.py --godot $Godot
git diff --check

CLAUDE.md의 멀티플레이 검사를 순차 실행해. 새 단위·통합 테스트는 tests/test_runner.gd의 run_all()에 등록해. 새 .uid와 CSV 재임포트 결과도 확인해.
docs/testing.md와 실제 수정한 기능의 관련 문서를 갱신해. 기존 실패와 새 실패를 구분하고 새 실패는 수정하고 필수 검사가 통과해야 커밋해. 검증 후 S9 변경만 커밋·푸시하고 원격 반영을 확인해.
변경 경로, 검사 결과, 미검증 항목과 위험, 커밋 ID를 보고해. 별자리 퍽 P1은 시작하지 마.
```
