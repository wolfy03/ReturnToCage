# 플레이어 액티브 스킬 구현 지시서

**권장 첫 작업은 S1이다.** 이 문서의 공통 규칙과 선택한 단계 하나를 함께 사용한다. 후속 [별자리 퍽 지시서](constellation_perk_system_instructions.md)는 S1에서 정한 스킬 ID와 S4에서 만든 사용 권한 조회를 재사용한다.

> 실행 예시 — `docs/player_skill_system_instructions.md`의 공통 규칙을 읽고 S1만 구현해 줘. 선행 조건을 확인하고, 단계에 적힌 실패 사례까지 테스트해 줘. 다음 단계는 시작하지 말고 검증 결과와 남은 위험을 기록한 후 커밋하고 푸시해 줘.

## 1. 현재 코드 검토와 권장 범위

검토 기준은 `master`의 `7b9607a`, Godot 4.8, 저장 형식 v6, 네트워크 프로토콜 v22다. 아래의 스킬 이름, 키, 수치, 발동 조건과 버전 변경은 구현 제안이다. 새 클래스와 API는 해당 단계에서 만든다.

| 확인한 경로 | 현재 동작과 구현 시 주의점 |
|---|---|
| [player_input_component.gd](../gameplay/components/player_input_component.gd), [local_input_context.gd](../autoload/local_input_context.gd) | 게임 입력은 `_handle_gameplay_input()`에서 새로 누른 경우만 처리한다. 키를 추가할 때 `GAMEPLAY_ACTIONS`도 갱신해야 창을 닫을 때 누른 키가 재발동하지 않는다. |
| [player.gd](../gameplay/actors/player/player.gd), [player.tscn](../gameplay/actors/player/player.tscn) | `_ready()`가 세션 모델과 컴포넌트를 연결한다. 권위 물리 순서는 피격 → 회피 → 전투 → 버퍼 → 이동이다. 플레이어 노드는 월드 이동이나 부활 때 교체될 수 있다. |
| [combat_component.gd](../gameplay/components/combat_component.gd), [combat_input_buffer_component.gd](../gameplay/components/combat_input_buffer_component.gd) | 스태미나는 `PlayerRuntimeState.combat`에 있다. 기본 공격은 ACTIVE 진입 때 타격별로 지불한다. 공격·회피가 공유하는 예약 입력은 한 칸이다. 즉시형 스킬은 기존 예약을 건드리지 않는다. |
| [effect_runtime_model.gd](../core/models/effect_runtime_model.gd), [game_session.gd](../autoload/game_session.gd) | `GameSession._process()`가 정착지·원정의 살아 있는 연결 플레이어 효과를 진행한다. `apply_effect()`는 반환값 없이 동기 신호를 보내며, `to_array()`는 임시 효과와 잔여 시간을 보존한다. |
| [player_state.gd](../core/models/session/player_state.gd), [session_snapshot.gd](../core/serialization/session_snapshot.gd) | `PlayerState`는 분리 후에도 `player_id`별로 남는다. 효과만 저장하고 쿨다운을 버리면 로드로 즉시 다시 쓸 수 있다. 둘의 수명을 맞춘다. |
| [network_dodge_component.gd](../gameplay/components/network_dodge_component.gd), [network_manager.gd](../autoload/network_manager.gd) | 로컬 의도 → 호스트 검증 → 실제 성공 시 표현의 선례다. `_request_handshake()`의 개인 스냅샷은 입장 시점 자료다. 이후 효과 시작·종료가 자동 전파된다고 가정하면 장비창 수치가 어긋난다. |

첫 목표는 원정 중 **1번으로 질주를 쓰고, 퍽으로 2번 수비 태세를 열어 실제 피해를 줄이는 것**이다. 이동 속도는 `MovementComponent`의 스탯 변경 처리, 방어력은 `PlayerActor._on_stat_changed()`와 `HealthComponent`의 피해 계산으로 이미 이어진다. 두 경로를 사용하면 새 판정 영역, 애니메이션, 무기 콤보 변경 없이 발동부터 만료까지 검증할 수 있다.

| 고정 슬롯 | 콘텐츠 ID | 기본 사용권 | 비용 | 쿨다운 | 전용 효과 |
|---|---|---|---:|---:|---|
| 1 질주 | `skill_sprint` | 허용 | 20 | 12초 | `effect_skill_sprint`, 4초간 `move_speed` +45 |
| 2 수비 태세 | `skill_guard` | 잠김 | 25 | 18초 | `effect_skill_guard`, 5초간 `defense` +4 |

- 슬롯은 1, 2를 그대로 사용한다. 각 쿨다운은 스킬 ID별로 독립이다. 두 효과는 공존하며 같은 효과는 중첩하지 않는다. 장비·음식이 주는 같은 종류의 보너스는 유지한다.
- 정착지와 원정에서 생존, 현재 생명, 행동 `IDLE`, 등반·귀환 중이 아님, 예약 입력 없음일 때 즉시 발동한다. 공중 발동은 허용한다. 실패하면 기존 공격·회피·귀환도 그대로 둔다.
- 시간은 게임 플레이 중에만 흐른다. 연결 해제·사망 중에는 효과와 쿨다운 모두 정지하고 같은 세션의 재접속·부활 시 남은 값부터 진행한다. 월드 이동으로 초기화하지 않는다. 새 게임은 비어 있다.
- 첫 버전은 고정 슬롯으로 끝낸다. 자유 장착, 조준 공격, 시전 중 취소, 마나, 전용 모션은 별도 기능으로 분리한다. 이후 공격형을 추가할 때는 `CombatActionController`의 시작·확정·중단과 `DamageContext`를 먼저 설계한다.

## 2. 모든 단계의 작업 규칙

1. `S1 → S2 → S3 → S4 → S5 → S6 → S7 → S8 → S9` 순서로 진행한다. 각 단계는 바로 앞 단계까지 완료된 상태를 전제로 한다. S5~S7은 통합 중간 상태다. S8 전에는 멀티플레이에서 새 입력을 노출하지 않는다.
2. [저장소 규칙](../CLAUDE.md)과 [완료 절차](../AGENTS.md)를 읽고 현재 브랜치·버전·변경 파일을 확인한다. 새 autoload 없이 정적 정의는 `Resource`, 실행 상태는 타입이 있는 `RefCounted`, 세션 진입점은 `GameSession`을 사용한다. 테스트 중 공유 리소스를 변조하지 않는다.
3. 새 테스트는 `tests/unit/` 또는 `tests/integration/`에서 `run(t: Node)` 형태로 작성하고 `tests/test_runner.gd`의 `run_all()`에 등록한다. 진짜 플레이어 저장·프로필을 쓰지 않는다. `.uid`와 CSV 재임포트 결과를 확인한다.
4. 변경 전후 아래 검사를 실행한다. `$Godot`은 설치된 4.8 콘솔 실행 파일 경로다. 실패를 새로 만들면 수정하고, 기존 실패는 결과에서 분리한다. 해당 단계가 바꾼 [조작](controls.md), [저장](save_format.md), [멀티플레이](multiplayer.md), [콘텐츠](content_authoring_guide.md), [테스트](testing.md) 문서도 갱신한다. 변경 경로·실행 결과·미검증 항목을 보고하고 해당 단계만 커밋·푸시한다.

```powershell
& $Godot --version
python tools/check_project.py --godot $Godot
git diff --check
```

검토 시 기존 코드를 별도 복사본에서 검사했다. Godot `4.8.stable.official.6b1d9928d`에서 콘텐츠 56개, 번역 400개, 스프라이트 검증, 본 검사 9,306개 단언, 재시작 쓰기 1개·읽기 25개 단언, 60프레임 부팅이 통과했다. 이 수치는 비교용이다. 아래 기능의 완료 판정에는 각 단계의 새 검사가 필요하다.

## S1. 스킬 두 개를 데이터로 정의하고 잘못된 구성을 차단한다

1. `data/definitions/skill_definition.gd`에 `SkillDefinition extends ContentDefinition`을 추가한다. `display_name, description, slot, granted_by_default, stamina_cost, cooldown_seconds, effect_id`를 정의한다. 표의 네 리소스를 `data/content/skills/`와 `data/content/effects/`에 만든다. 효과는 기존 `EffectDefinition`의 `STAT_MODIFIER / ADD / REFRESH`로 작성한다.
2. `validate_definition(registry)`로 유한한 양수 비용·시간, 효과 타입과 대상 스탯, 지속 시간 0 초과 및 쿨다운 이하를 검사한다. `ContentRegistry.validate_all()`과 `validate_batch()`의 합성 레지스트리 양쪽에서 슬롯 중복·범위와 필수 슬롯 누락을 검사한다. 기존 재귀 등록을 활용한다.
3. `core/localization/content_text.gd`의 `schema()`에 `SKILL`을 추가하고 이름·설명과 효과의 한영 번역을 반영한다. `tests`에서 `all_definitions().size()`의 56 고정값 네 곳을 점검한다. 운영 콘텐츠 집합과 임시 리소스 누출 검증을 유지한다.

**통과 조건** — 실제 두 슬롯 조회가 성공한다. 중복 슬롯·누락 효과·잘못된 타입·무한 비용·영구 효과의 개별 테스트가 실패 입력을 검출하고 기존 레지스트리를 보존한다. 입력과 저장은 아직 변경하지 않는다.

## S2. 쿨다운을 플레이어별로 관리한다

1. `core/models/session/skill_state.gd`에 `SkillState`를 만들고 `PlayerState`가 소유한다. `remaining(id)`, `start(id, seconds)`, `tick(delta)`, `reset()`을 제공한다. 0에 도달한 항목은 지우고 시작·만료 알림은 각 1회만 보낸다.
2. `GameSession._process()`의 기존 효과 진행 조건을 공유한다. `effects.paused`, 생존 여부 및 연결 상태를 확인하고 같은 delta로 한 번만 줄인다. 액터의 물리 순서나 기본 공격에는 타이머를 추가하지 않는다.
3. `PlayerState.reset()`, 세션 교체, `attach_player()/detach_player()`, `complete_respawn()`의 소유 관계를 시험한다. 권위가 없는 미러는 스스로 완료를 선언할 수 없다.

**통과 조건** — A의 12초가 4초 뒤 8초가 되고 B는 0이다. A의 액터 교체·분리 후 재연결에도 8초가 남는다. 큰 delta에도 만료 신호는 한 번이며, 음수·NaN 입력으로 시간이 증가하지 않는다.

## S3. 저장과 로드에서 남은 시간을 보존한다

1. [save_manager.gd](../autoload/save_manager.gd)의 `CURRENT_VERSION`을 다음 버전으로 올린다. 기준안은 v6 → v7이다. `migrate_with_warnings()`에서 모든 플레이어의 `player_state.skill_cooldowns`를 빈 배열로 초기화한다. 입력은 복제하고 기존 버전별 마이그레이션은 유지한다.
2. `GameSession.export_persistent_state()`에서 호출하는 플레이어 저장 경로와 `SessionSnapshot.build_persistent()`에 전용 코덱을 연결한다. 형식은 `[{"skill_id":"skill_sprint","remaining":8.0}]`이며 ID 순으로 쓴다. `active_effects`는 기존 경로만 사용하고 스태미나·peer ID·네트워크 시퀀스는 저장하지 않는다.
3. 새 형식에서 필수 키 누락, 중복, 미등록 ID, 0 이하·비유한·정의 상한 초과 시간은 스테이징 오류로 처리한다. `skill:` 출처의 활성 효과는 대응하는 스킬의 효과 ID가 맞고 쿨다운이 효과 잔여 시간 이상인지 검사한다. 실패 시 현재 세션을 유지하고 기존 백업 복구 경로를 사용한다. 구버전 내보내기로 활성 상태가 유실되지 않도록 점검한다.
4. `tests/unit/test_save_v6*.gd`, `tests/test_runner.gd`, `tests/stability_tests.gd`, `tests/integration/multiplayer_probe.gd`, `tools/test_multiplayer_restart.py`의 현재 형식 기대값을 검색한다. v6 입력 fixture와 과거 버전 전용 테스트는 그대로 유지한다.

**통과 조건** — 새 게임, 구버전, 분리된 두 번째 플레이어, 손상된 주 파일과 정상 백업을 합성 데이터로 검증한다. 질주 사용 2초 후 정착지 저장을 모사해 로드하면 효과 2초·쿨다운 10초가 남는다. 저장 가능 장소 조건은 유지한다.

## S4. 호스트가 즉시 발동을 한 번만 확정한다

1. `core/services/skill_service.gd`에 `SkillService`를 만든다. `GameSession`을 통해 `resolve_skill_access(player_id, skill_id)`로 사용 가능 여부와 최종 비용을 조회한다. 지금은 `granted_by_default`와 정의 비용을 사용한다. P5에서 같은 조회에 퍽을 합친다. 조회는 부작용이 없어야 한다.
2. `try_use(actor, slot)`에서 `is_simulation_authority()`, 실제 연결된 액터와 플레이어, `has_current_life()`, 생존·세션·행동 조건, `input_buffer.has_pending()`, 사용권, 남은 시간, 효과와 비용을 검증한다. 멀티플레이는 액터와 배정 월드도 대조한다. 오프라인에서는 `setup_player()`의 기본 `world_id`가 비어 있을 수 있으므로 세션의 월드와 현 액터를 확인한다. `CombatComponent.can_spend_stamina()`와 `spend_stamina()`를 사용한다.
3. 요청 처리 중 재진입을 막는다. 효과와 실행 인자를 모두 준비한 뒤 비용을 한 번 지불하고 쿨다운과 효과를 확정한다. `apply_effect(definition, ItemDefinition.FoodSlot.NONE, source, false, skill_id)`에 `skill:<skill_id>` 출처를 쓴다. 신호 콜백에서 중간 상태를 저장·재발동하지 않게 변경 통지를 모은다. 성공 후에만 실행 이벤트를 발행한다.
4. 결과는 타입 있는 성공·실패 코드와 슬롯, 실제 비용을 포함한다. `LOCKED`, `COOLDOWN`, `NO_STAMINA`, `BUSY` 등을 구분한다. UI 문자열과 RPC 호출은 서비스에서 제외한다.

**통과 조건** — 기본 스태미나 100, 이동 속도 190인 독립 fixture에서 사용 즉시 80·235, 4초 후 속도 190, 12초 후 재사용 가능이다. 시간 경과 중 스태미나 재생은 별도 검증한다. 잠긴 2번, 스태미나 19, 피격·회피·공격 후딜·등반·귀환 및 신호 재진입에서 비용·효과·예약이 중복 변경되지 않는다. 테스트용 권한으로 방어 +4일 때 기존 최소 피해 1도 유지한다.

## S5. 오프라인 플레이어 입력을 연결한다

1. `project.godot`에 `use_skill_1`, `use_skill_2`를 숫자 행 1, 2로 등록한다. 기존 J·Shift·Q·K·L·I·P를 유지한다. `LocalInputContext.GAMEPLAY_ACTIONS`와 `PlayerInputComponent._handle_gameplay_input()`에 두 동작을 추가한다. `_is_fresh_press()`를 통과한 경우에만 `skill_requested(slot)`을 보낸다.
2. `player.tscn`에 `NetworkSkill` 자식을 추가하고 `player.gd`에서 `NetworkDodge`와 같은 방식으로 연결·해제한다. 오프라인의 로컬 권위 액터에서 S4를 호출한다. 멀티플레이는 S8까지 비활성화한다. 임의의 `InputMap` 런타임 등록이나 중복 폴링을 금한다.
3. `tests/unit/test_local_input_context.gd`에 창 소유자가 두 명일 때, 포커스 상실, 키를 누른 채 닫기, 액터 교체, 키 반복을 추가한다.

**통과 조건** — 1을 오래 눌러도 한 번만 발동하고 떼었다가 다시 눌러야 재시도한다. 잠긴 2는 거절되며 공격 콤보와 회피 예약이 바뀌지 않는다. 원격 표현 액터는 키에 반응하지 않는다.

## S6. 두 슬롯의 상태와 실패 이유를 HUD에 표시한다

1. `ui/game_hud.gd`의 `_build_ui()`, `_bind_player()`, 전환·세션 종료 경로에 작은 `ui/skills/` 표시 컴포넌트를 붙인다. 바인딩을 해제한 이전 플레이어의 이벤트는 무시한다. 서버 전용 액터에 UI를 만들지 않는다.
2. 키·이름·실제 비용, 잠금, 사용 가능, 지속 중, 쿨다운 잔여 초, 스태미나 부족을 구분한다. 지속과 쿨다운은 동시에 보일 수 있다. 비용·사용권은 S4의 조회를 그대로 읽는다. 거절 사유는 짧은 번역 문구로 보여 주고 성공 연출과 구분한다.
3. 잔여 표시 갱신은 표시값이 변할 때로 제한한다. 한영 전환, 1280×720 및 1920×1080, 인벤토리·퀘스트·귀환 표시와 겹침을 확인한다.

**통과 조건** — 새 게임에서 1은 사용 가능, 2는 잠김이다. 1 사용 4초 후 효과 표시는 사라지고 재사용 대기 8초가 보인다. 정착지에서 저장 후 로드해도 HUD와 모델이 일치한다.

## S7. 네트워크 요청·응답과 소유자 상태의 형식을 확정한다

1. `core/models/network/`에 `PlayerSkillCommand`, 결과, 소유자 스냅샷을 만들고 `to_payload()/from_payload()`를 검증한다. 명령은 슬롯·증가 sequence와 세션·연결 세대·월드 ID·월드 revision·생명 식별에 필요한 문맥만 가진다. 전송자 신원은 호스트가 연결에서 구한다. 비용·효과·보유 퍽을 입력받지 않는다.
2. `autoload/network_manager.gd`에 요청, 요청자 결과, 소유자 상태, 같은 월드용 성공 표현 RPC와 신호를 함께 선언한다. `core/network/network_protocol.gd`의 버전을 이 변경에서 상향한다. `test_network_input_validation.gd`, `test_protocol_v21_snapshots.gd` 등에서 현재 버전 22를 고정한 곳과 구버전 핸드셰이크 거절을 함께 확인한다.
3. 소유자 상태는 식별 문맥, 증가 revision, 슬롯별 스킬 ID·최종 비용·사용권·남은 쿨다운·스킬 효과 잔여 시간을 포함한다. 값 범위와 예상 슬롯 집합을 통째로 검증한다. 표현 이벤트에는 발동자·스킬 ID·중복 방지 번호와 월드 문맥만 둔다. 비공개 상태를 섞지 않는다.

**통과 조건** — 정상 왕복, 범위 밖 슬롯, 거짓 타입, 초과 길이, 중복 ID, 음수·비유한 시간, 잘못된 소유자, 구버전 연결을 검사한다. 잘못된 패킷으로 모델과 화면을 일부만 갱신하는 일이 없어야 한다.

## S8. 멀티플레이 발동과 소유자 교정을 연결한다

작업을 나눌 때는 1~2번의 호스트 처리, 3번의 상태 전송, 4~5번의 클라이언트 적용을 각각 한 작업으로 진행한다. 각 작업에서 중복 요청, 수신 범위, 재접속을 차례로 검사하고 세 작업이 끝난 뒤 원격 입력을 활성화한다.

1. `NetworkSkill`에서 호스트 로컬·원격 요청을 같은 서버 처리 함수로 모은다. `NetworkProtocol.valid_command_sender()`, 월드 준비와 현재 문맥을 검증하고 유효한 sequence는 게임 규칙 검사 전에 소비한다. 액터 교체 때 sequence가 되감기지 않도록 연결 단위로 관리한다. 이전 생명·연결·월드의 요청은 폐기한다.
2. 서버가 S4를 한 번 호출한다. 거절은 요청자에게만, 성공 표현은 같은 월드의 준비된 피어에게만 보낸다. 중복 표현을 제거한다. 스태미나는 기존 `PlayerCombatRuntimeSnapshot` 일원화를 유지한다. 클라이언트는 표현 이벤트로 효과를 실행하지 않는다.
3. `core/boot.tscn`의 `NetworkServices` 아래 전용 복제 서비스를 연결한다. 준비 완료·재입장·발동·효과 만료·쿨다운 종료·사용권 변경 시 소유자에게 신뢰 전송한다. 전환 중 누락은 준비 시 전체 상태로 교정한다. HUD의 잔여 시간 추정은 표시 전용이며 상태·스탯 판정은 호스트만 한다. 매 프레임 신뢰 전송하지 않는다.
4. `PlayerPrivateStateSnapshot`으로 먼저 들어온 효과와 일치하는 `skill:` 출처만 소유자 스냅샷으로 교체·제거한다. 기존 `EffectRuntimeModel`과 `StatBlock`을 유지하고 장비·음식·퀘스트는 건드리지 않는다. 시작과 종료 때 장비창과 `preview_equipment_stats()`에도 반영한다. 초기 개인 상태를 재적용해 모델이 교체되면 다시 바인딩한다.
5. 최초 동기화 전·연결 종료·월드 전환 중에는 입력을 잠그고 이전 결과를 폐기한다. P5부터는 퍽의 변경 revision과 사용권 상태의 일치도 확인한다.

**통과 조건** — 2인 상태에서 원격 사용 시 자기 스태미나만 한 번 감소한다. 같은 sequence 재전송, 거절 후 같은 번호 재시도, 사망 전 패킷, 다른 월드, 중간 합류, 재접속을 검증한다. 다른 피어에 개인 비용·쿨다운을 보내지 않는다.

## S9. 실제 플레이 경로와 회귀를 검증한다

1. `tests/integration/`에 정착지 발동 → 원정 진입 → 만료 → 재사용 → 사망·부활 → 정착지 저장·재로드를 추가한다. 공격·회피를 섞고 새 게임 초기화, 기존 장비·음식과 같은 스탯 사용, 장비창 미리보기도 확인한다.
2. 기존 ENet 프로브 패턴으로 원격 사용과 분리 월드 검사를 자동화한다. `CLAUDE.md`의 재시작·월드·서버 런타임·숲 검사를 각각 독립된 사용자 경로에서 순차 실행한다. 4인에서는 두 월드로 나눠 동시 입력과 개인 상태 수신 범위를 확인한다.
3. 실제 화면에서 키 입력, 잠금, 남은 시간과 한영 표시를 확인한다. `docs/testing.md`에 실행 명령·결과·미실행 항목을 남긴다. 테스트용 권한은 운영 콘텐츠에서 제거한다.

**인수 기준** — 퍽이 없는 상태에서도 질주는 싱글·호스트·원격에서 동작한다. 수비 태세는 운영 환경에서 계속 잠겨 있다. [P1부터](constellation_perk_system_instructions.md) 진행하고, P5에서 권한을 연결한 뒤 마지막에 두 스킬을 다시 검증한다.
