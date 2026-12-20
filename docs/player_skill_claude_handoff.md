# 플레이어 액티브 스킬 인수인계 · S1 완료 → S2 시작

## Claude에 전달할 첫 요청

> `docs/player_skill_claude_handoff.md`, `CLAUDE.md`, `AGENTS.md`를 읽고 `docs/player_skill_system_instructions.md`의 공통 규칙과 S2만 구현해 줘. 먼저 현재 브랜치와 변경 파일, S1 구현이 유지되는지 확인해 줘. 플레이어별 쿨다운이 연결 해제와 사망 중에 멈추고 재접속과 부활 뒤 이어지는지, 비권위 클라이언트에서 만료되지 않는지 테스트해 줘. 변경 전후 검증 결과와 남은 위험을 기록하고 S2 파일만 커밋·푸시한 뒤 원격 커밋 ID를 확인해 줘. S3는 시작하지 마.

## 출발점

- 저장소 루트는 이 PC의 `D:\Godot_Project\ReturnToCage\return-to-cage`다. 상위 폴더에 다른 작업 복사본도 있다.
- S1 구현 커밋은 `master`의 [`b92548a`](https://github.com/wolfy03/ReturnToCage/commit/b92548a476cdcd46a574675842460a44be165a2e)다. 인수인계 문서 작성 직전에 `origin/master` 반영과 깨끗한 작업 트리를 확인했다. 이후 커밋이 있으면 차이를 먼저 검토하고 기존 작업을 보존한다.
- [원본 지시서](player_skill_system_instructions.md)의 `7b9607a`와 56개 콘텐츠는 S1 이전 기준이다. 현재 Godot `4.8.stable.official.6b1d9928d`, 저장 v6, 프로토콜 v22다.
- [저장소 규칙](../CLAUDE.md)과 [완료 절차](../AGENTS.md)를 따른다. 한 번에 한 단계만 진행한다.

## S1에서 확인된 동작

[SkillDefinition](../data/definitions/skill_definition.gd)은 정적 데이터다. [ContentRegistry](../autoload/content_registry.gd)의 `get_skill_by_slot(1)`과 `get_skill_by_slot(2)`로 조회한다. 슬롯이 없거나 중복되거나 범위를 벗어나면 `null`을 반환한다. ID 조회에는 `get_definition(id)`를 쓴다.

| 슬롯 | 스킬 | 기본 권한 | 기력 | 쿨다운 | 전용 효과 |
|---|---|---|---:|---:|---|
| 1 질주 | [`skill_sprint`](../data/content/skills/skill_sprint.tres) | 허용 | 20 | 12초 | [`effect_skill_sprint`](../data/content/effects/effect_skill_sprint.tres) · 4초간 `move_speed` +45 |
| 2 수비 태세 | [`skill_guard`](../data/content/skills/skill_guard.tres) | 잠김 | 25 | 18초 | [`effect_skill_guard`](../data/content/effects/effect_skill_guard.tres) · 5초간 `defense` +4 |

전체·배치 검증, 한영 번역, [정의 테스트](../tests/unit/test_skill_definition.gd)까지 구현했다. 숫자 키를 눌러도 아직 스킬은 발동하지 않는다. 현재 정의에는 쿨다운의 기본 길이만 있다. S2에서 플레이어별 잔여 시간을 관리하고 공유 `.tres`에는 잔여 시간을 쓰지 않는다.

## S2 작업 순서

1. `core/models/session/skill_state.gd`에 타입을 명시한 `SkillState extends RefCounted`를 추가한다. `remaining(id)`, `start(id, seconds)`, `tick(delta)`, `reset()`을 제공한다. `StringName` 스킬 ID별로 잔여 초를 관리하고 만료 항목은 제거한다. 시작과 만료를 각각 한 번만 알린다. 신호 이름과 재시작 시 처리 방식은 원문에 지정되지 않았으므로 선택한 동작을 테스트로 명시한다.
2. [PlayerState](../core/models/session/player_state.gd)가 각자 하나씩 소유하고 `reset()`에서 비운다. 새 autoload나 액터 타이머를 만들지 않는다. [PlayerRuntimeState](../core/models/network/player_runtime_state.gd)는 연결마다 다시 만들어지므로 여기에 저장하면 재접속 시 시간이 사라진다.
3. [GameSession](../autoload/game_session.gd)의 `_process(delta)`에서 기존 효과와 같은 조건으로 같은 `delta`를 한 번씩 적용한다. 권위 시뮬레이션, 비어 있지 않은 세션 ID, 정착지·원정, 연결된 `players`, `LifePhase.ALIVE`를 확인한다. [EffectRuntimeModel.tick()](../core/models/effect_runtime_model.gd)은 내부에서 `paused`를 검사한다. 바로 옆에 쿨다운 호출만 추가하면 일시정지 중에도 쿨다운이 줄어든다.
4. 연결과 생명 전환은 아래 경로에서 검증한다. 기존 전투 물리 순서와 스태미나 재생은 유지한다.

| 경로 | 확인할 동작 |
|---|---|
| `detach_player()` → `attach_player()` | 연결 목록에서 빠져도 `_player_states_by_id`에 상태가 남는다. 같은 `player_id`로 다른 `peer_id`에 붙어도 잔여 시간이 이어진다. |
| `handle_player_death()` → `complete_respawn()` → `arm_player_life()` | 오프라인에서 `complete_respawn()`이 정착지로 복귀시키고 효과 정지를 해제해도 생명 상태가 아직 `RESPAWNING`일 수 있다. `arm_player_life()`로 `ALIVE`가 된 뒤에만 진행한다. 멀티플레이에서는 사망한 플레이어만 멈춘다. |
| 월드 이동·액터 교체 / `start_new_game()` | 같은 세션에서 액터가 바뀌어도 유지한다. 새 게임은 비어 있어야 하며 이전 세션의 상태가 계속 진행되면 안 된다. |
| [NetworkManager.is_authoritative_simulation()](../autoload/network_manager.gd) | 오프라인과 준비 완료된 호스트만 진행한다. 비권위 미러는 스스로 시간을 만료시키거나 만료 신호를 보내지 않는다. |

## S2 완료 판정

새 검사는 `tests/unit/` 또는 `tests/integration/`에 `run(t: Node) -> void`로 작성하고 [테스트 러너](../tests/test_runner.gd)의 `run_all()`에 등록한다. [멀티플레이 생명 주기](../tests/unit/test_multiplayer_lifecycle.gd)와 [세션 안정성](../tests/integration/test_session_stability.gd) 테스트에 재사용할 호출 순서가 있다. 실제 대기 대신 정해진 `delta`를 사용한다.

- [ ] A의 질주를 12초로 시작해 4초 진행하면 A는 8초, B는 0초다. A의 다른 스킬도 독립적으로 진행한다. 테스트에서 수비 태세의 운영 권한은 바꾸지 않는다.
- [ ] 8초가 남은 상태에서 월드·액터 교체, 분리 중 시간 경과, 동일 플레이어 재연결을 거쳐도 8초다. 재개 후 1초를 진행하면 7초다.
- [ ] 효과 일시정지, 사망·부활 대기, 비권위 미러에서는 시간이 줄지 않고 만료 알림도 없다. 다른 연결 플레이어의 시간은 독립적이다.
- [ ] 시작 신호는 한 번이다. 큰 `delta`로 0을 지나고 다시 진행해도 만료 신호는 한 번이다. 음수·NaN·무한대 입력으로 잔여 시간이 늘거나 오염되지 않는다.
- [ ] `PlayerState.reset()`과 새 세션에서 잔여 시간은 0이다. 임시 노드와 신호 연결을 정리하고 공유 리소스는 변조하지 않는다.

## 검증과 마무리

저장소 루트에서 전용 PowerShell로 실행한다. 변경 전과 후에 각각 새 임시 경로를 만든다. 아래 마지막 명령은 **S1 전용**이며 S2 검사는 전체 러너에서 확인한다.

```powershell
git status -sb
git log -3 --oneline
git merge-base --is-ancestor b92548a HEAD
if ($LASTEXITCODE -ne 0) { throw "S1 이력과 현재 브랜치를 확인하세요." }
$Godot = 'C:\Godot\Godot_v4.8-stable_win64_console.exe'
$root = Join-Path $env:TEMP ("rtc-s2-" + [guid]::NewGuid().ToString("N"))
$env:APPDATA = Join-Path $root "appdata"
$env:LOCALAPPDATA = Join-Path $root "local"
New-Item -ItemType Directory -Path $env:APPDATA,$env:LOCALAPPDATA | Out-Null
& $Godot --version
python tools/check_project.py --godot $Godot
if ($LASTEXITCODE -ne 0) { throw "전체 검사 실패" }
git diff --check
if ($LASTEXITCODE -ne 0) { throw "변경 파일 공백 검사 실패" }
& $Godot --headless --path . res://tests/test_runner.tscn -- --skill-definitions-only
```

- [S1 검증 기록](testing.md)에서 콘텐츠 60개, 한영 번역 408개(미사용 0개), 전체 9,350개 단언, S1 단독 40개, 재시작 쓰기 1개·읽기 25개, 스프라이트 및 60프레임 부팅이 통과했다. S1 단독 40개는 전체에 포함된다. S2에서는 추가한 검사의 결과를 따로 기록한다.
- 멀티플레이 동작에 영향을 주는 변경은 [CLAUDE.md 0절](../CLAUDE.md)의 프로세스 분리 검사를 순차 실행한다. 실제 사용자 저장·프로필을 쓰지 않는다.
- [세션 구조](session_architecture.md)와 [테스트 기록](testing.md)에 소유권, 진행 조건, 검증 결과, 미실행 항목과 위험을 남긴다. 새 `.gd.uid`와 스테이징 목록을 확인하고 `git diff --cached --check`를 실행한다. 해당 단계만 커밋하고 현재 추적 브랜치에 푸시한 뒤 로컬과 원격 커밋 ID를 대조한다.

## 다음 단계의 경계

**S2는 세션 메모리까지만 다룬다.** 저장 v6과 프로토콜 v22를 유지한다. 다음 작업은 [원본 지시서](player_skill_system_instructions.md)에서 해당 단계의 통과 조건을 다시 확인한 뒤 시작한다.

| 단계 | 이어받을 작업 |
|---|---|
| S3 | 효과와 쿨다운의 잔여 시간을 함께 저장·복원한다. 구버전 마이그레이션과 손상된 파일 복구를 검증한다. |
| S4 | 호스트가 발동을 한 번만 확정한다. `GameSession.resolve_skill_access(player_id, skill_id)`를 이후 HUD와 퍽에서 재사용한다. |
| S5 → S6 | 오프라인 숫자 키 입력을 연결한 뒤 HUD에 비용·상태·거절 사유를 표시한다. |
| S7 → S8 | 명령과 소유자 상태의 통신 형식을 확정한다. 호스트 검증·소유자 동기화·클라이언트 적용을 마친 뒤 멀티플레이 입력을 연다. |
| S9 → P1 | 싱글·호스트·원격 회귀 검증을 마친 뒤 [별자리 퍽 지시서](constellation_perk_system_instructions.md)로 넘어간다. P5에서 수비 태세 사용권과 질주 비용 감소를 연결한다. |
