# 기반 시스템 아키텍처

3D 브랜치의 메인 씬은 `park3d/park_app.tscn`이며 구조는 [3D 공원](park3d.md)에서 설명한다. 이 문서의 나머지는 2.5D 게임에 관한 내용이다.

`core/boot.tscn`은 유지되는 UI와 교체되는 WorldLayer를 소유한다. SceneRouter는 검증된 AdventureContext를 지역에 전달하고 이전 월드를 즉시 트리에서 분리한다. 새 autoload는 추가하지 않았다.

## 숲길과 오솔길

`ForestRoute`는 출발 지역과 통로에서 목적지와 도착 입구를 결정한다. 기존 마을길 순서인 `REGIONS`는 과거 사망 전리품 좌표를 해석할 때도 사용한다.
오솔길과 나무꼭대기는 `SIDE_PATH`에 두고, 원정 공유와 종료 처리는 양쪽을 합친 `ALL_REGIONS`를 사용한다.

## 시골쥐 마을

`AdventureRegion`은 가판대와 게시판에 `InteractionTarget`을 만든다. `QuestInterface`는 승인된 대화에 맞춰
상품이나 의뢰를 보여 준다. `QuestReplicationService`가 대화와 거리를 확인하고 `GameSession`에 명령을 전달한다.
수량을 고르는 동안 `TradeQuantityPanel`은 가방과 전리품을 바꾸지 않는다. `VillageTradeService.maximum`은
지불할 때 비워지는 칸까지 반영한다. 최대치보다 적게 거래하면 칸이 비지 않을 수도 있어 입력한 수량은 따로 검사한다.
거래 품목과 단가는 `VillageTradeService`가 결정한다. 개인 가방 안에서의 거래에는 `InventoryModel.exchange`를,
원정 전리품 판매에는 `transfer_to`를 사용한다. 두 가방 모두 수량과 공간 검사에 통과한 뒤에만 변경한다.
여러 품목은 `TradeBatchPanel`이 거래 방향에 따라 `VillageTradeBatch`에 담는다.
`buy_batch`는 미리보기와 실제 결제에서 같은 단가와 수량으로 총액을 구한다. 조약돌 차감과 구매품 지급을 단일 가방 교환으로 처리한다.
`sell_batch`는 가방 판매분과 원정 판매분을 분리해
가방에서 빠질 물품을 `transfer_to`의 `destination_inputs`로 넘긴다. 대금 수령 공간은 판매분을 모두 뺀 상태로 검사한다.

## 플레이어 활

`CombatComponent`가 선딜 시작과 발사 직전에 무기와 탄약을 확인한다.
`ProjectileAttackStrategy`는 투사체 인스턴스를 검증한 뒤 발사 시점에만 탄약을 차감한다.
`PlayerArrow`는 발사 당시의 깊이와 방향을 유지하고 지형이나 첫 적에게 닿으면 사라진다.
`BowSprite`는 몸과 같은 presenter 아래에서 현재 프레임의 앞발을 따라간다.
3D 무대는 카메라 축을 따라 활을 몸보다 조금 앞에 배치해 투영 위치를 유지한다.

## 상태와 명령

GameSession은 다섯 State의 facade다. [소유권 표](session_architecture.md)를 따른다. Resource는 정적 콘텐츠이며 현재 수량, 효과 시간, 손실, 위치는 RefCounted 모델에만 기록한다. UI는 명령 결과와 시그널을 사용하며 저장 Dictionary를 수정하지 않는다.

- `PlayerState`: 능력치, 장비, 인벤토리, 생존, 체력, 안전 위치, `EffectRuntimeModel`.
- `SettlementState`: 창고, 시설, 주민, 넘친 전리품 `pending_loot`.
- `ProgressionState`: 퀘스트 진행, 해금, 발견 지점.
- `AdventureState`: 현재 원정과 지역별 `DeathDropRecord`.
- `DifficultyState`: 다음 원정의 프리셋·Override. 진행 중 원정은 `AdventureRulesSnapshot`의 복제된 유효 난이도를 사용한다.

`ExitService`, `ProgressionService`, `CraftingService`가 연결·선행 조건·거래 규칙을 검사한다. InventoryModel의 preview/exchange는 출력 공간까지 시뮬레이션한 뒤 한 번에 적용한다. 정상 탈출 시 한 종류라도 공간이 부족하면 전리품 전체를 pending에 유지한다. 퀘스트 보상도 지급 성공 후에만 수령 처리한다.

## 세션 흐름

`MENU → SETTLEMENT → ADVENTURE → SETTLEMENT`이며 사망은 `RESPAWNING`을 거친다. SaveManager는 SETTLEMENT에서만 저장, MENU/SETTLEMENT에서만 불러오기를 허용한다. 직접 함수 호출도 검사한다. 활성 원정 중 SceneRouter를 통한 정착지 이동도 거부한다.

원정 시작 시 난이도 프리셋과 Override를 합친 값을 복제한다. 적 체력·공격력, 생존 소모, 전리품, 인벤토리·장비 손실, 드롭, 탈출 지점 표시가 같은 스냅샷을 조회한다. 프로그래밍 API로 전역 설정을 바꿔도 다음 원정부터 적용된다.

## 사망과 회수

PlayerActor가 실제 위치와 함께 `handle_player_death()`를 한 번 호출한다. GameSession과 Actor 양쪽의 중복 방지 장치가 손실 재적용을 막는다. `DeathResolutionService`는 기존 `DeathLossPolicy`를 사용하고 `RespawnResult`에 유지/손실 아이템, 장비 손상/손실, 드롭, 부활 체력·생존·위치를 반환한다. 부활 비율은 `RespawnPolicy` Resource에서 읽는다. 정착지 사망은 원정 손실을 적용하지 않는다.

체력은 월드 교체 전에 복구한다. 효과 tick은 부활 대기 동안 정지하고 새 Actor 준비 후 재개한다. DROP_AT_DEATH만 영속 회수 기록을 만들며, 동일 지역 재진입 시 해당 위치에 오브젝트를 생성한다. 성공적으로 추가한 수량만 미확보 전리품으로 이동한다. 일부 회수한 기록은 유지하고, 전체 회수한 기록만 제거한다. 회수 뒤 다시 사망하면 미확보 전리품이 새 기록으로 이동한다.

## 효과와 전투

플레이어 EffectController는 세션 효과 모델의 어댑터다. Scene Node가 효과 시간을 소유하지 않는다. 효과는 GameSession에서 tick하며 장면 이동 시 유지된다. 적은 자기 수명에 맞는 로컬 효과 모델을 쓴다. source별 Modifier 교체는 중간 값을 노출하지 않아 최대 체력 갱신 시 손실이 없다.

STAT_MODIFIER, PERIODIC_HEAL, PERIODIC_DAMAGE를 실행한다. tick_interval_seconds마다 magnitude × stacks를 적용한다. 음식 슬롯 교체와 REPLACE/REFRESH/STACK을 지원한다. 장비 source는 `equipment:<slot>`, 효과 source는 `effect:<source>/<effect_id>` 형식이다. 장비 효과는 장착 중 지속하며 저장 시 제외하고 장비로 재구성한다. 내구도 0인 장비는 능력치·효과·공격을 제공하지 않는다.

CombatComponent는 근접/투사체 전략을 선택한다. 무기는 `AttackComboDefinition` 하나를 소유하고 그 안의 각 `AttackDefinition`이 **한 타격 step**이다. `attack_mode`와 `attack_scene`은 `WeaponDefinition`이 소유하므로 한 combo의 모든 step은 같은 실행 방식을 공유한다(step별 attack mode는 현재 지원하지 않는다). step은 timing과 논리적 range, rectangle `hitbox_size`/`hitbox_offset`, 공격자 기준 knockback, 그리고 후속 window(`chain_window`/`dodge_cancel_window`)를 소유한다. 전략은 실행 중인 step을 인자로 받으며 무기에서 다시 조회하지 않는다. 각 step은 자기 `DamageContext`를 새로 만들고 `ATTACK_ACTIVE` 진입 시 자기 스태미나를 한 번 차감한다. 근접 전략은 이 geometry로 Hitbox를 구성하고 투사체는 같은 정의의 range만큼 이동한다. 공격 시작 시 facing으로 x만 반전한 knockback을 `DamageContext`에 snapshot한다. Hurtbox는 target_factions를 검사하고 성공한 피격에 hit_effects를 적용하며, 권위 Player/Enemy는 context impulse를 기존 `CharacterBody2D.velocity`에 더한다.

권위 전투 시간은 단일 physics clock이다. attack phase와 `attack_elapsed`, cancel/chain window, input buffer 만료, HURT, dodge, movement가 모두 `PlayerActor._physics_process`에서 `hurt → dodge → combat → input_buffer → movement` 순서로 진행한다. `CombatComponent`는 `_process`를 갖지 않고 `physics_tick(delta)` 하나만 가진다 — render frame이 phase 시간이나 window 시간을 소유하면 후속타 성립 여부가 프레임레이트에 좌우된다. combat이 input buffer보다 먼저 진행하므로 이번 프레임에 열린 window를 이번 프레임에 쓴다.

콤보 연결과 dodge cancel은 authored window가 결정한다. 두 window 모두 half-open `[start, end)`이고 8차에서는 recovery 안에만 존재한다 — 선딜과 판정 구간은 commitment다. `ATTACK_RECOVERY`에서 다음 step의 `ATTACK_STARTUP`으로, 또는 `DODGE`로 **직접** 전이하므로 관찰자가 콤보 도중 IDLE을 보지 않는다. 조금 이른 입력은 권위 `CombatInputBufferComponent`가 들고 있다가 가능해지는 순간 한 번 실행한다. slot은 하나이고 최신 입력이 이전 것을 대체하며, `IDLE`에서 게임플레이 사유로 거절된 요청은 buffer하지 않는다. buffer는 client prediction이 아니라 서버 스케줄러이므로 실제 action이 시작되기 전에는 presentation event를 만들지 않는다.

Player HURT는 locomotion이 아니라 scene-local Combat Action이다. `PlayerHurtComponent`가 0.25초 timer, 공격 interruption, 독립 control lock을 소유한다. `DamageContext.causes_hurt`가 직접 hit reaction 여부를 정하며 knockback과는 독립이다. periodic/starvation은 HURT를 만들지 않고 lethal damage는 기존 death lifecycle로 바로 간다. HURT는 저장·복제하거나 별도 RPC로 보내지 않으며, client는 권위 movement 결과만 기존 snapshot으로 관찰한다.

따라서 remote presentation actor는 서버 HURT를 모를 수 있고 `InteractionTarget.activated`도 권위 검증이 아니다. 실제 multiplayer mutation은 서버 command boundary가 현재 peer/world의 authoritative PlayerActor를 다시 찾아 검증한다. HURT 동안 attack, quick item, loot, gather, region entry, Settlement return/escape를 거절하며, dialog/crafting/facility의 향후 제한은 각 명령 정책으로 별도 확장한다.

## 전투 표현과 애니메이션

Gameplay simulation과 presentation은 분리된다. `PlayerActor`의 `PresentationAnchor`는
`presentation_enabled=true`일 때만 `presentation/player/player_visual.tscn`을 lazy load한다.
server/headless actor에는 `PlayerVisual`, `AnimatedSprite2D`, Polygon placeholder,
`PlayerAnimationPresenter`가 생기지 않는다. 현재 shipped profile은 generated production
`SpriteFrames`를 사용하고 `allow_placeholder=false`다. 기존 햄스터 Polygon은 gameplay scene이
아니라 visual scene에 diagnostic fallback으로만 남아 있다.

sprite asset은 build-time pipeline으로 들어온다. raw 생성형 출력을 **Python Sprite Asset Build
Tool**이 정규화해 `assets/characters/<캐릭터>/source/`에 놓고, 거기서부터 `PlayerSpriteManifest`
(어느 sheet가 어느 clip인지, grid·fps·loop) → **Godot** `PlayerSpriteFramesBuilder`의 결정적
row-major slicing → 생성된 `SpriteFrames` → `CharacterAnimationProfile`이다. 두 도구의 책임은
겹치지 않는다: Godot builder는 이미 정규화된 sheet를 자를 뿐 resize·배경 제거·재배치를 하지 않는다.
manifest는 sheet를 어떻게 자를지만 정하고, 화면에서의 크기·방향·위치는 profile 단독 소유다. spawn마다 PNG를
자르지 않고 한 번 구워서 commit하며, 이 Resource들은 전부 presentation 전용이라 ContentRegistry에
등록하지 않는다. 캐릭터 그림을 교체해도 gameplay/network 코드는 그대로다 — 크기 차이는
`visual_scale`/`visual_offset`이 presentation child에서 흡수하고, collision·hitbox·hurtbox는 art와
무관하게 유지된다. production art는 required clip 12개가 모두 준비돼 검증을 통과했을 때만
활성화하며(`allow_placeholder = false`), 그 전까지는 placeholder를 통째로 쓴다. shipped 경로는
출처와 완성도 양쪽으로 잠겨 있다 — 불완전한 manifest도, 기본이 아닌 manifest도 그 자리에 쓰지
못한다. `check_project.py`가 manifest·생성 resource·profile 셋의 정합성을 매번 검사하므로 셋 중
하나만 갱신된 상태는 master에 남지 않고, 비교에 frame별 duration까지 들어가서 editor에서 손으로
retime한 generated resource도 stale로 잡힌다.

`PlayerAnimationPresenter`는 `CombatActionController`, `CombatComponent.attack_elapsed()`,
`PlayerHurtComponent`, `PlayerDodgeComponent`, `MovementComponent`를 read-only로 해석한다.
권위 actor의 실제 gameplay state 우선순위는
`DEATH > HURT > DODGE > ATTACK > CLIMB > AIR > RUN > IDLE`이다. 공격 frame은
`AttackAnimationBinding`의 STARTUP/ACTIVE/RECOVERY half-open frame partition에 권위 gameplay
elapsed를 매핑한다. animation 완료·frame callback은 hitbox, stamina, action transition을 절대
구동하지 않으며 authoritative combat은 animation을 기다리지 않는다.

remote actor는 CombatAction/HURT/Dodge/combo runtime을 복제하지 않는다. 실제 시작 순간의
reliable presentation event만 받아 visual timer를 돌리고, locomotion은 기존 replicated
position/velocity/facing/movement mode를 사용한다. Attack은 committed facing, Dodge는 committed
direction을 유지하며 HURT refresh는 별도 event로 같은 clip을 frame 0부터 다시 시작한다.
presentation event는 remote gameplay state를 재구성하거나 mutation하지 않는다. remote는
gameplay priority를 알지 못하므로 가장 최근에 도착한 유효 Attack/Dodge/HURT event가 현재
transient visual을 교체한다. 종류별 sequence의 stale/duplicate 방어는 독립적으로 유지하며
서로 다른 종류의 sequence 숫자를 비교하지 않는다. cosmetic timer는 새 서버 event를 막지
못하고 death만 절대 visual override다.

## 이동과 등반

PlayerInputComponent는 Input Map에서 수평·수직 축을 제공한다. MovementComponent는 GROUND/AIR/CLIMB을 구분한다. ClimbableArea2D와 겹치고 중심선 허용 거리 안에서 W/S를 눌러야 진입한다. CLIMB은 중력을 끄고 Resource 속도·정렬·이탈 정책을 사용한다. 공격과 귀환 채널링은 등반과 함께 실행할 수 없다. 피격은 drop_on_damage, non-zero 넉백·사망은 강제 이탈이며 넉백은 locomotion mode가 아닌 additive external impulse다. 영역 이탈·상하단·점프·장면 변경도 일반 이동으로 복구한다.

## 저장 경계와 시그널

권위 GameplayEvent는 현재 퀘스트와 추가 상태 소비자를 동기 반영한 다음 Quest revision 신호와 읽기 전용 관찰자를 호출한다. 반영 도중 또는 아직 대기 중인 사건이 있으면 `SaveManager.can_save()`와 직접 export가 부분 스냅샷을 거절한다. 적용을 끝낸 신호에서는 대기 사건이 없으면 동기 저장이 가능하다. 세션 교체는 전체 동기 전달이 끝난 뒤에 실행한다.

각 State가 자신의 flat save 필드를 직렬화한다. SessionSnapshot에서 독립 복원·검증한 뒤 전체 State를 교체한다. 치명적 오류는 현재 세션을 유지한다. 교체 시 이전 inventory/storage relay를 끊고 새 모델에 연결한다. 기존 8개 시그널은 유지하며 phase_changed/player_respawned를 추가했다. [저장 형식](save_format.md)을 참고한다.

전역 EventBus, 주민 AI, 슬롯형 인벤토리, 장비 Instance 전면 재작성은 도입하지 않았다. 기존 Component와 Enemy 상태 노드는 유지한다.

## 로컬 설정

`AppRoot`는 화면을 만들기 전에 `LocalSettings`를 초기화한다. 메인 메뉴와 상태창이 공유하는
`SettingsTabs`는 HUD 표시·음향·화면·키 배치를 `user://settings.cfg`에 보관한다.
`KeyBindings`는 project.godot에 정의된 액션의 첫 물리 키만 교체하고, 방향키와 스틱 입력을 유지한다.
화면 모드와 모드별 해상도는 독립적으로 저장한다. 기존 fullscreen 불리언은 처음 읽을 때 창 모드 또는 전체 화면으로 변환한다.
전체 화면은 MODE_EXCLUSIVE_FULLSCREEN을 사용한다. 테두리 없는 창은 화면을 채울 때 MODE_FULLSCREEN을 사용하고,
작은 크기에서는 MODE_WINDOWED에서 borderless를 켠다. 전체 화면에서는 모니터 출력 설정을 유지하고
Godot 창의 콘텐츠 배율 모드와 화면 비율을 조합해 기본 해상도·게임 기준 해상도와 16:9 표시를 지원한다.
UI 크기는 화면 모드와 독립적으로 저장한다. UiScale은 화면을 채우는 Control의 배율에 맞춰 앵커를 역으로 조절한다.
메뉴·HUD·일지에 적용하며, 이동 가능한 아이템 창은 자체 배치 계산에서 배율과 가용 공간을 함께 고려한다.
월드 카메라와 렌더링 해상도는 UI 크기 변경의 영향을 받지 않는다.
환경음은 Ambience, 효과음은 Effects, 배경 음악은 Music 버스를 거쳐 Master로 보낸다.
Music 음량도 로컬 설정의 `audio` 섹션에 저장한다. 기존 설정에 값이 없으면 100%로 시작한다.
창을 닫으면 `SceneRouter.quit_after_world_cleanup()`이 표시 중인 월드를 먼저 분리하고 새 월드 로드를 차단한다.
오디오 믹서가 재생 중이던 스트림을 해제할 수 있도록 일시정지나 게임 속도와 무관한 실제 시간으로 종료를 지연한다. 일반 맵 전환에는 이 지연이 없다.
저장·불러오기와 원정 규칙은 기존 세션 UI가 게임플레이 탭에 추가하며 개인 설정으로 저장하지 않는다.

## 다국어 표시

화면 텍스트는 Godot CSV 번역(`localization/translations.csv`, `en`/`ko`, fallback `en`)으로 표시한다.
언어 선택은 세션 상태가 아니라 이 설치본의 표시 설정이다: `TranslationServer` 가 현재 locale 을,
`user://settings.cfg` 가 선택을 가지며 `LocalizationManager`(static, autoload 아님)가 시작 시 한 번 적용한다.
화면 갱신은 엔진의 `NOTIFICATION_TRANSLATION_CHANGED` 로만 일어나고 GameSession·Save·payload 는 언어를 모른다.
콘텐츠 Resource 는 영어 원문을 유지하고 `ContentText` 가 종류·id 규약 키로 번역한다. 서비스·호스트가 만드는
메시지 문장은 아직 영어다. 자세한 규칙은 [다국어](localization.md).

## 안정화 경계

StackValidation은 모델의 입력 규칙과 저장 레코드 보정을 공유한다. Snapshot의 일회성
instance ID 검사 집합으로 전체 저장 상태의 중복을 제거하며 전역 ItemInstance 저장소는 없다.
InventoryModel의 restore/initialize/exchange는 최종 changed를 한 번만 발행한다.
정확한 instance 입력은 해당 ID만 제거한다. 모든 exchange 실패는 원본을 유지한다.

권위 생산자는 성공한 실행마다 GameplayEvent 하나를 만들어 GameSession.report_gameplay_event에 제출한다.
facade가 대상·수량·플레이어 attachment·세션 및 월드 세대를 검사한다. QuestSystem은 해당 사건의 공유 및 개인 목표를 함께 반영한 뒤 변경을 알린다.
추가 소비자는 GameSession.subscribe_gameplay_events로 세션 동안 구독하며 독립된 사본을 받는다. 같은 원본을 다시 제출하면 무시하고, 다른 원본의 재진입은 FIFO로 처리한다.
실행 객체가 일회성 제출 상태를 소유하므로 과거 사건 키 목록을 보관할 필요가 없다. 이 문맥은 Save v5와 Protocol v20에 직렬화하지 않는다.

상태 소비자(STEP 3-4)는 `register_gameplay_state_consumer(apply, publish)` 로 등록한다. `apply` 는 APPLYING 에서 canonical
상태만 바꾸고 값을 반환하며, 선택 인자 `publish` 가 PUBLISHING 에서 그 값을 받아 신호를 낸다. 등록·해제
(`unregister_gameplay_state_consumer`)는 사건 사이에서만 된다. 확장 퀘스트 규칙의 QuestSystem 은 사건 적용 중 파생 사실
(회차 완료당 `COMPLETE_QUEST` 1건, 보스 처치당 `DEFEAT_BOSS` 1건)을 만들고, dispatcher 가 그 사건의 APPLYING 직후 같은 FIFO 뒤에
넣는다 — 재귀 적용하지 않으며, 파생 사실이 남아 있는 동안 저장·export·세션 교체는 계속 거절된다. 파생 사실은 원본의 기여자와
권위 문맥을 물려받고 자신의 source 를 가지므로 원본과 마찬가지로 한 번만 전달된다. 도메인 scope·owner·run 은 런타임 필드이며
저장·복제하지 않는다. 운영 GameSession 은 legacy 퀘스트 규칙과 소비자 없음으로 동작하므로 파생 사실이 생기지 않는다.

QuestState와 SettlementState의 작은 수령 잠금은 storage_changed 콜백의 재진입을 막는다.
reward_claimed는 지급 성공 후 확정한다. 후속 퀘스트 시작 실패는 이미 지급한 보상을
rollback하지 않는다. 해당 퀘스트의 선행 조건이 충족되면 기존 start_quest 경로로 시작한다.

사망은 설정과 좌표를 먼저 검증한다. 실패한 RespawnResult는 phase/pause/소지품을
변경하지 않는다. 씬 로드 실패 시 respawn은 재시도 가능하게 남고 stale paused 플래그는
해제한다. RESPAWNING에서는 tick을 유예해 새 월드가 준비될 때까지 추가 피해를 막는다.

## 배경 환경 표현

배경은 gameplay 상태가 아니라 client presentation이다. `world/environment/`의
`EnvironmentDefinition`(fallback 색, 기준 viewport 크기, 레이어 목록)과
`BackgroundLayerDefinition`(texture 또는 atlas 영역 sprite 목록, fit 모드, `scroll_scale`,
`autoscroll`, `repeat_size`, `z_index`)은 일반 `Resource`이며 `ContentDefinition`을 상속하지
않는다. Preset은 `world/environment/presets/*.tres`에 두고 `res://data/content` 아래에 두지
않는다. ContentRegistry가 시작 시 모든 콘텐츠를 로드하므로 배경 Texture가 headless/server
런타임에 딸려 들어가지 않게 하기 위해서다. 새 Autoload는 없다.

흐름은 `World scene → environment_path(문자열) → EnvironmentPresenter → EnvironmentDefinition →
Parallax2D(레이어마다 하나) → Sprite2D`다. Settlement는 `settlement.gd`의 `environment_path`
export를, AdventureRegion은 `context.region_id → RegionDefinition.environment_path`를 사용한다.
`RegionDefinition.validate_definition()`은 경로 존재 여부와 EnvironmentDefinition script dependency를
확인하되 Preset을 load하지 않는다.
SceneRouter는 배경을 관리하지 않으며 각 world scene이 presenter의 생명주기를 소유한다.
레이어의 선택 속성 `texture_material`은 화면에 맞춰 배치한 단일 텍스처의 Sprite2D에만
적용한다. 선택 속성 `texture_effect`는 해당 Sprite2D의 자식으로 인스턴스화되며
레이어를 제거할 때 함께 해제된다. 하수도 프리셋은 배경 UV와 `TIME`으로 물 흐름과
반사광을 그린다. `sewer_water.tscn`은 물소리를 재생하고 물방울 세 곳의 착수 시간을
Sprite2D 인스턴스 셰이더 파라미터 `since_impact`로 전달한다. 각 시간이 0을 지날 때
파문과 물방울 소리가 시작된다. 재생 위치와 난수는 화면에 표시하는 씬에만 둔다.
천장 조명의 밝기 변화는 정점 셰이더에서 계산한다. 배경 UV로 정한 조명 틈과
빛줄기 안에서만 그림과 먼지의 밝기에 반영한다. 같은 씬의 `FloorMist`는 `top_level`을 켠
Polygon2D로 월드의 바닥에 위치하며 플레이어와 지형 뒤(z -100)에 그린다.

정착지 공원의 `roadside`는 배경 UV로 하늘과 식물의 움직임을 계산한다.
같은 레이어의 `ParkAmbience`가 나비와 씨앗을 그리고 음악을 반복 재생한다.
배경을 교체할 때 재생 노드도 함께 제거되며 서버 월드에는 생성되지 않는다.

숲에서는 반복되지 않는 원경의 `texture_effect`가 햇살과 꽃가루, 낙엽, 환경음을
관리한다. `ForestAmbience`는 배경 좌표를 따르며 절대 z -110에서 그린다.
잎 스치는 소리의 재생 위치로 낙엽과 꽃가루의 이동 속도를 조절한다. 난수와 재생
상태는 씬 인스턴스에만 둔다. 반복되는 나무와 덤불 레이어에는 재질만 적용한다.

`server_runtime_mode`인 scene(ServerWorldRuntime이 instantiate하는 Settlement/AdventureRegion)은
`_create_environment()`를 호출하지 않으므로 EnvironmentPresenter도, 배경 Texture 로드도 없다.
이전에 `_ready()`가 호출하던 `RenderingServer.set_default_clear_color()`는 제거했고, fallback 색은
presenter가 소유한 Backdrop(Parallax2D + Polygon2D, z -1100)이 화면 뒤에 그린다.

Presenter는 Preset을 `ResourceLoader.load_threaded_request`로 비동기 로드해 월드 전환 프레임에서
이미지 디코딩이 일어나지 않게 한다. 로드 중 scene이 제거되면 callback만 해제하고, SceneTree
root 아래에 지연 생성되는 client-only `EnvironmentLoadCoordinator`가 완료된 결과와 loader token을
회수한다. 따라서 빠른 재전환도 메인 스레드를 기다리게 하지 않는다. Preset 자체의 fallback을
읽기 전에는 Settlement/RegionDefinition의 `environment_loading_color`를 즉시 그린다. Viewport
`size_changed`마다 fit scale과 sprite 배치를 다시 계산한다. `set_time_normalized()`는 향후
authoritative 낮/밤 값의 입력 지점이며 presenter는 자체 시계를 돌리지 않는다. z-index 범위:
Backdrop -1100, 배경 -1000..-100, gameplay 0, 전경(미구현) 100..900.

## Fixed inventory slots (Stage 2)

InventoryModel stores capacity-sized nullable cells; dense stacks()/to_array() remain compatibility views. Strict slot commands and exchanges validate/stage before commit, paired storage transfers commit both models before signals, and death losses preserve retained indices. Read-only UI uses slots(). See [inventory_slots.md](inventory_slots.md) for API contracts and the deliberately unchanged Save/wire limits.

## Stage 3 slot serialization and authority

SaveData validates the indexed container shared by Save v5 and v17 snapshots. The inventory presenter submits slot intents through the existing owner-private service, which validates them on the server. See [inventory_persistence.md](inventory_persistence.md).

## Scene 기반 하수구 필드

`RegionDefinition.scene_path`가 지형, RegionPoint와 필드 Marker가 배치된
씬을 가리킨다. 같은 씬을 권위 월드와 표시 월드에서 사용한다. 적 Marker는
권위 경로에서만 EnemySpawnManager가 처리하고, 채집 Marker는 각 월드의
InteractionTarget을 구성한다. 서버의 채집 소모 상태는 기존 월드별 이벤트와
ready 시점 동기화로 전달된다. 마커는 수량과 위치를 정의하며 소모 여부는
런타임에 남는다. 배경 프리셋은 표시 월드만 비동기로 읽는다.
