# Enemy 애니메이션

Enemy 표현은 player pipeline(manifest → builder)을 쓰지 않는 별도의 가벼운 구조다.
AI·판정·물리는 그대로이고, 표현은 이미 있는 상태를 읽기만 한다.

```
EnemyAgent.animation_profile_path (문자열 경로)
  └─ EnemyAnimationProfile (.tres, presentation/enemy/profiles/)
       └─ SpriteFrames (assets/characters/enemies/<id>/sprite_frames.tres)
            └─ EnemyAnimationPresenter → AnimatedSprite2D
```

- **경로는 문자열이다.** actor scene은 `EnemyDefinition.actor_scene`으로 `ContentRegistry`가
  미리 로드하므로, scene이 profile을 직접 참조하면 headless 서버까지 텍스처가 따라 들어간다.
- **서버 런타임 actor는 visual을 만들지 않는다.** `EnemySpawnManager`가
  `setup_enemy(..., presentation_enabled = not authoritative_runtime)`로 넘긴다.
- **presenter는 읽기만 한다.** `current_state_id`, `velocity`, `facing`, `health`만 본다.
  권위 actor와 복제된 actor가 같은 규칙을 쓰므로 표현을 위한 추가 네트워크 데이터가 없다.
- **clip 우선순위:** `death > hurt > attack > 공중(jump/fall) > land > prepare(jump_start) > move/idle`.
  같은 clip은 다시 `play()`하지 않는다. death는 한 번만 재생되고 이후 교체되지 않는다.
  같은 hurt 상태에서 다시 맞으면 체력 감소를 계기로 hurt만 다시 시작한다.
- **공중 판정은 수직 속도다.** 복제 actor는 물리를 돌리지 않으므로 `is_on_floor()`를 쓰지 않는다.
  정점에서 속도가 0을 지나는 순간은 짧은 확인 시간으로 가린다.
- **좌우 반전은 presenter child의 scale 부호뿐이다.** actor root·충돌체·hurtbox는 건드리지 않는다.
- **타이밍의 소유자는 상태 노드다.** `States/Attack`의 `duration_seconds`/`recovery_seconds`,
  `States/Dead`의 `removal_seconds`가 gameplay 값이고, profile의 `attack_hit_frame`은 그에 맞춘
  표현 값이다. `tests/unit/test_enemy_animation.gd`가 둘이 어긋나면 실패한다. 아트가 안 맞으면
  clip을 고친다 — 상태 시간을 고치지 않는다.

## 현재 에셋 상태

각 폴더의 `motion_16.png`는 원본 4장 사이의 움직임을 양방향 광학 흐름으로 보간한 시트다.
동작마다 4열 × 4행을 사용하고, 여러 동작은 아래 표의 순서로 위에서부터 쌓는다.
박쥐와 두 비둘기는 사망 동작만 이 시트를 쓴다. 원본 시트는 그대로 보존한다.
대기와 이동은 첫 자세로 연결하고, 시궁쥐 공격은 9번째 컷에서 타격 후 대기 자세로 돌아간다.
사망은 마지막 자세를 유지한다. 각 동작의 전체 재생 시간은 기존과 같다.

| Enemy | clip | 상태 |
|---|---|---|
| `sewer_rat` | idle 16f / move 16f / attack 16f / hurt 2f / death 16f, 384×256 | 햄스터 원화를 참고해 이미지 생성으로 제작한 손그림풍 시트 |
| `sewer_rat_shield`, `sewer_rat_bow` | idle 16f / move 16f / attack 16f / hurt 2f / death 16f, 384×256 | 기존 시궁쥐 원화를 참고해 이미지 생성으로 제작 |
| `sewer_rat_spear` | 같은 순서, 512×256 | 찌르는 창끝까지 포함한 넓은 시트 |
| `sewer_beetle` | idle 16f / move 6f / attack 7f / hurt 3f / death 5f, 384×256 | 보라색 등껍질과 집게턱을 살린 손그림풍 시트 |
| `caterpillar` | idle 3f / move 16f / attack 6f / hurt 2f / death 16f, 368×208 | 녹색 몸을 활처럼 말고 펴는 참나무 애벌레 |
| `cave_spider` | idle 16f / move 16f / attack 5f / hurt 3f / death 5f, 384×256 | 청록색 등 무늬와 주황색 눈을 가진 손그림풍 시트 |
| `frog` | idle 16f / jump_start 2f / jump 2f / fall 2f / land 2f / attack 6f / hurt 3f / death 5f, 384×256 | 올리브색 등 무늬와 금빛 눈, 분홍색 혀를 살린 손그림풍 시트 |

딱정벌레와 동굴거미, 숲길 개구리는 시궁쥐의 선과 채색을 참고해 제작했다. 세 몬스터는
발 기준선 206px, 표시 배율 0.35, 오프셋 (0, −47), 선형 필터를 사용한다.
몸체와 피격 영역은 아래 표의 크기를 유지한다.

## 참나무 애벌레 (`caterpillar`)

오솔길 3의 좁은 가지에서 스폰 지점 좌우 22px를 왕복한다. 0.5초 주기로 속도가 변하고 이동 애니메이션은 초당 32프레임으로 16장을 순환한다.
공격은 시작할 때 표적과 방향을 정하고 0.5초 뒤 네 번째 프레임에서 몸을 편다. 이때 정면의 표적이 같은 높이 범위(중심 Y 차이 20px 이내)에 있으면
가로 560px/s, 위로 115px/s의 충격을 가한 뒤 0.6초간 회복한다. 준비 중에 피격되면 동작이 취소된다.
시트 16칸은 각 프레임의 발을 위에서 198px에 맞추고, 배율 0.18과 오프셋 (0, −6)을 적용한다.

## 동굴거미 (`cave_spider`)

오래된 배수로 중앙 발판의 고철 옆을 순찰한다. 지상 적의 이동·피격·사망 처리는
`sewer_beetle.tscn`에서 상속하고 `States/Attack`에 `cave_spider_attack.gd`를 연결한다.

- 추적 거리는 138이다. 거리 90~138, 높이 차이 40 이내에서 0.4초 동안 조준한 뒤 거미줄을 쏜다.
  조준 방향은 준비 시작 시 고정된다. 거미줄은 초당 220만큼 날아가며 지형에 막힌다.
  맞으면 체력 피해 없이 2.5초간 이동 속도가 40% 감소한다. 다시 맞으면 지속 시간만 갱신한다.
  발사 후 4초 동안은 거미줄 대신 추적과 근접 공격을 한다.
- 근접 공격 준비 거리는 68이다. 준비를 시작할 때 표적과 돌진 방향을 정한다.
- 몸을 낮추고 앞다리를 든 뒤, 마지막 0.15초 동안 처음 조준한 위치로 돌진한다.
  공격 시작 0.4초 뒤 세 번째 프레임에서 한 번 문다. 거리가 42 이내이고 깊이 차이가 18 이내인
  정면의 원래 표적만 맞는다. 옆으로 피하거나 준비 중 공격으로 끊을 수 있다.
- 빗나가도 0.6초간 회복한다. 처치하면 이끼 섬유 또는 고철을 떨어뜨린다.
  호스트가 이동과 피해를 처리하며 복제본은 기존 `ATTACKING` 상태로 같은 동작을 표시한다.

## 시궁쥐 (`sewer_rat`) 공통 AI

하수도 밧줄 옆의 기본형은 맨손으로 공격한다. `gameplay/actors/enemies/sewer_rat.tscn`은
기본 `EnemyAgent`의 표적 선택·순찰·피격·사망 처리를 쓰고, `rat/` 아래 세 상태를 공유한다.

- `Chase`는 장애물이 없는 곳에서 비스듬히 접근하고, 공격할 때마다 다음 접근 방향을 바꾼다.
- `Attack`은 시작할 때 표적과 방향을 기억한다. 기본형은 0.32초 후 아홉 번째 프레임에서 한 번 판정한다.
  표적이 바뀌거나 뒤로 돌아가거나 깊이 범위를 벗어나면 빗나간다.
- 기본형의 `Retreat`는 공격 시작 후 0.72초에 시작해 0.27초간 물러난다. 네트워크에는 이동 상태로 전송한다.

방패·창·활 변형은 이 씬을 계승한 `rat/armed_rat.tscn`을 상속하고 별도의 `EnemyDefinition`과 `animation_profile_path`를 지정한다.
사거리와 공격력은 정의에서, 접근 각도와 후퇴 시간은 상태 노드에서 조정한다.
세 변형은 `States/Attack`에 `RatAttackState`를 상속한 스크립트를 붙이고 무기별로 필요한 메서드만 재정의한다.
타격 또는 발사 시점은 `duration_seconds - recovery_seconds`이며 공격 아홉 번째 프레임과 맞춘다.

| 변형 | 준비 / 전체 / 후퇴 (초) | 전투 동작 |
|---|---|---|
| 방패 | 0.56 / 1.16 / 0.20 | 준비 중 정면 120° 안의 플레이어 공격을 막고 방패로 밀어낸다. 뒤에서 맞으면 공격이 끊긴다. |
| 창 | 0.46 / 1.02 / 0.34 | 사거리 86에서 준비하고 마지막 0.12초 동안 전진한다. 조준선을 중심으로 좌우 13 이내만 적중한다. |
| 활 | 0.70 / 1.46 / 0.55 | 거리 228 이내에서 높이와 깊이를 포함한 방향을 고정한다. 화살은 초당 285의 속도로 최대 268까지 날아간다. |

각 `poses.png`는 4열 4행으로 대기, 보행, 공격, 사망 순서다. 피격은 마지막 행의 첫 두 컷을 공유한다.
`RatArrow`는 지형이나 첫 플레이어와 충돌하면 사라진다. 멀티플레이에서는 서버가 피해를 처리하고
같은 월드의 참가자에게만 발사 위치와 방향을 전송한다. 네트워크 프로토콜은 v33이다.

### 시궁쥐의 협동 전투

하수도 초반 밧줄 옆에는 맨손 시궁쥐 한 마리가 순찰한다. 후반에는 방패, 창, 맨손, 활이 함께 등장한다.
`SewerRat`은 같은 월드와 같은 층에서 310 이내에 있는 동료와 표적을 공유한다.
`ArmedRat`은 이 로직을 상속한다. 방패가 보고 있는 플레이어를 우선한다.
거리 단위는 이동과 동일한 맵 픽셀이다.

- 방패는 플레이어 앞 약 38에 자리 잡는다. 준비 동작 중에는 공격자와 동료 사이를 방패가 가로막을 때만
  동료까지 보호한다. 측면으로 돌아가거나 방패 밀기가 끝난 직후에 공격할 수 있다.
- 창은 약 80에서 방패가 올라갈 때를 기다린다. 이때는 전진하지 않고 방어가 끝나기 전에 찌른다.
  방패가 쓰러지면 창이 선두에서 기존 전진 찌르기를 사용한다.
- 활은 뒤쪽 155~205에서 사격하며, 가까이 붙으면 185를 목표로 거리를 다시 벌린다.
  이동이 막히면 사거리 안에서 제자리 사격이 가능하다.
- 맨손은 방패와 짝을 이뤄 근접 공격 범위 밖으로 돌아 플레이어의 등 뒤를 노린다.
  플레이어가 돌아보거나 등 뒤가 막힌 경우 열린 측면을 노린다. 방패가 올라가면 기존 발톱 공격을
  준비하고 0.32초 뒤에 한 번 할퀸 후 물러난다. 대기 중 방패가 1.7초 동안 방어하지 못하면
  스스로 공격한다. 방패가 쓰러지거나 멀어지면 단독 전투로 돌아간다.
- 플레이어가 대형을 통과하면 깊이 방향으로 동료와 플레이어를 비켜 다시 정렬한다.

판정과 대형 이동은 시뮬레이션 권한을 가진 쪽에서 처리한다. 기존 이동·공격 상태와 화살 전송을 재사용한다.
`godot --fixed-fps 60 res://tests/rat_formation_smoke.tscn`으로 정면 방어, 협동 공격, 방향 전환,
후열 침투와 전열 사망 후의 행동을 검증한다.
`godot --fixed-fps 60 res://tests/rat_ambush_smoke.tscn`으로 맨손의 우회와 후방 기습,
필드 가장자리에서의 측면 공격, 회피와 방패 사망 후 단독 추적을 검증한다.

`godot --fixed-fps 60 res://tests/sewer_rat_smoke.tscn`으로 순찰부터 전리품 드롭까지 검증한다.
무기별 방어·회피·명중·중단은 `godot --fixed-fps 60 res://tests/armed_rat_smoke.tscn`으로 확인한다.
렌더링 모드에서는 `user://validation/`에 전투 화면도 저장한다.

## 개구리 (`frog`) AI

`FrogAgent`(`EnemyAgent` 상속)와 `gameplay/actors/enemies/frog/`의 상태 노드로 구성한다.
개구리는 **hop으로만 이동한다.** 도약할 때 뒷다리를 펴고 내려올 때 앞발을 내밀며 착지하면 몸을 낮춘다.
공격의 세 번째 프레임에서 혀를 내밀며 도약한다. 혀는 시각 효과이며 피해 판정은 기존 도약 중 접촉 검사를 사용한다.

```
idle ─▶ patrol ─▶ (prepare ─▶ hop ─▶ patrol …) ─▶ idle
  └────────── 탐지 ──▶ alert ─▶ chase ─▶ (prepare ─▶ hop ─▶ chase …)
                                  ├─ 사거리 + 쿨다운 ──▶ attack ─▶ chase
                                  └─ 대상 상실/leash/막힘 ──▶ return ─▶ idle
피격 ─▶ hurt ─▶ chase        체력 0 ─▶ dead
```

- **공중 점프가 구조적으로 없다.** 발사는 `prepare`가 접지 상태에서 한 번만 한다. `hop`은
  착지를 기다릴 뿐 속도를 다시 주지 않는다. 웅크린 동안 공중에 뜨면 발사를 취소한다.
- **가장자리·벽 감지:** `FrogAgent.can_hop_toward()`가 착지 예상 지점 아래로 ray를 쏴
  `max_drop`보다 깊으면 hop하지 않는다. patrol은 방향을 바꾸고, chase/return은 `stuck_seconds`
  뒤에 포기한다. return이 막히면 현재 위치를 새 patrol 원점으로 삼아 무한 대기를 막는다.
- **추적 한계:** 대상이 사라지거나 `chase_range × 1.35` 밖이거나 `leash_distance`를 넘으면 return.
- **공격:** 0.2초 웅크린 뒤 짧게 도약한다. 도약 한 번에 `perform_attack()`은 최대 1회이고
  기존 권위·사거리 검사를 그대로 쓴다. `attack_cooldown_seconds`가 다음 공격을 막는다.
  쿨다운은 도약하는 순간 시작하고 공격이 끝날 때 다시 시작한다 — 피격으로 끊긴 도약도 쿨다운을 남긴다.
  대상이 `attack_vertical_reach`보다 위나 아래에 있으면 공격하지 않고 hop으로 접근한다.
- **타깃 결정은 서버다.** 기존 `EnemyAgent._select_target()`(가장 가까운 유효 플레이어)을 쓴다.
- **복제는 기존 snapshot 그대로다.** `EnemyState.snapshot_state()`로 상태별 매핑만 지정한다:
  대기 상태(idle/patrol/alert/chase/return)는 `IDLE`, `prepare`/`hop`은 `MOVING`. payload와
  `NetworkProtocol.VERSION`은 바뀌지 않는다. 복제 actor는 "`MOVING`인데 지상에 멈춰 있음"을
  웅크림(`jump_start`)으로 그린다.
- **알려진 한계:** 공중에서 죽으면 제거될 때까지(0.45초) 그 자리에 멈춘다. 도약이 플레이어
  머리 위에 착지할 수 있다. 복잡한 경로 탐색은 없다.

## 정식 아트 제작 명세

ReturnToCage의 정식 아트는 픽셀 아트가 아니라 **손그림 기반 2D 횡스크롤 RPG**(메이플스토리풍: 굵고 정리된
외곽선, 단순한 면 채색, 과장된 실루엣과 큰 눈) 스타일이다. Enemy도 주인공 햄스터와 같은 해상도·같은
선 굵기·같은 채색 밀도로 그려 한 화면에서 스타일이 섞이지 않게 한다.

### 캔버스

| 항목 | 규격 |
|---|---|
| 형식 | PNG RGBA32, 투명 배경(premultiply 하지 않은 straight alpha), clip당 가로 strip 1장 (`<clip>.png`) |
| frame 크기 | **256×256**. 한 Enemy의 모든 clip이 같은 크기를 쓴다 |
| 안전 여백 | **사방 50px**. 몸·더듬이·혀·이펙트가 가운데 156×156 안에 들어온다 |
| 예외 | 도약·혀 공격처럼 156px에 안 들어가는 Enemy는 그 Enemy의 **모든 clip**을 384×256으로 넓힌다(여백 50px 유지). clip마다 크기를 바꾸지 않는다 |
| 방향 | 오른쪽을 본다 (`faces_right_by_default = true`). 왼쪽은 presenter가 visual child만 뒤집는다 |
| 앵커 | **바닥 중앙.** 발이 닿는 선은 frame 아래에서 50px, 좌우 중심은 frame 가운데다. 모든 frame이 같은 선·같은 중심을 쓴다 |
| 일관성 | frame 사이에 몸 크기·비율·외곽선 굵기·색이 변하지 않는다. 눌림·늘어남은 의도한 자세에서만 쓴다 |
| 위치 | `assets/characters/enemies/<enemy_id>/`, `sprite_frames.tres`가 strip을 `AtlasTexture`로 자른다 |

공중 clip(`jump`/`fall`)도 발 기준선을 유지한 채 그린다. 높이는 물리가 이미 옮기므로 그림에서 몸을
위로 띄우면 두 번 뜬다.

### 화면 크기는 profile이 맞춘다

충돌체와 hurtbox는 아트와 무관하게 고정이다. 그림 크기는 `EnemyAnimationProfile`의 `visual_scale`과
`visual_offset`으로만 맞춘다(visual child에만 적용, actor root·충돌체 금지).

| Enemy | 충돌체 | hurtbox | 화면 목표 크기 | frame 안 그림 크기 (`visual_scale` 0.35 기준) |
|---|---|---|---|---|
| `sewer_rat` | 26×36 | 32×44 | 약 49×49 | 약 140×140 |
| `sewer_beetle` | 34×22 | 40×28 | 약 48×30 | 약 137×86 |
| `cave_spider` | 34×22 | 40×28 | 약 49×28 | 약 140×80 |
| `frog` | 30×22 | 36×28 | 약 44×36 | 약 126×103 |

- `visual_scale`은 주인공과 같은 **0.35**를 기준으로 한다(같은 화면 픽셀 밀도). 양수여야 한다.
- 부모 presenter가 위치까지 확대·축소하므로 `visual_offset.y = 충돌체 높이 / (2 × visual_scale.y) − (frame 높이/2 − 발 여백)`이다.
  시궁쥐는 `18 / 0.35 − 78 ≈ −26.57`에서 발끝이 지면에 가리지 않도록 `−28.5`로 조정했다.
- `visual_offset.x`는 0. 그림의 좌우 중심이 frame 중심에 있어야 좌우 반전에서 몸이 튀지 않는다.
- **Texture filter:** 손그림을 0.35로 줄여 그리므로 profile의 `texture_filter`를
  `TEXTURE_FILTER_LINEAR`(주인공과 동일)로 둔다. 축소에서 선이 깨지면 import의 mipmap을 켜고
  `LINEAR_WITH_MIPMAPS`를 쓴다. `NEAREST`는 저해상도 시트용이며 profile 기본값이다.

### clip과 타이밍

애니메이션은 gameplay를 표현할 뿐이다. 아래 시간은 **상태 노드가 소유한 gameplay 값**이고, 아트는
여기에 맞춘다. 아트가 안 맞으면 frame 수·fps·`attack_hit_frame`을 고친다 — 상태 시간, AI, 판정은 고치지 않는다.

| clip | loop | 권장 frame × fps | 지켜야 할 것 |
|---|---|---|---|
| idle | O | 6~8 × 8 | 호흡 정도의 작은 움직임 |
| move (딱정벌레) | O | 8 × 12 | 순환이 끊기지 않는 걸음 |
| jump_start (개구리) | X | 3 × 16 | 웅크림. `prepare_seconds` **0.18초** 안에 끝난다 |
| jump / fall (개구리) | O | 2~3 × 8 | 상승 자세 / 하강 자세 |
| land (개구리) | X | 3 × 18 | 착지 반응. 약 **0.16초** |
| attack | X | 딱정벌레 7~8 × 10~12, 개구리 6~8 × 10~14 | 아래 "공격" 참조 |
| hurt | X | 3~4 × 12~16 | hurt 상태 **0.25초** 안에 끝난다 |
| death | X | 5~6 × 12~14 | **0.45초**(제거 시점) 안에 끝나고 마지막 frame이 최종 자세 |

**공격.** 피해 판정 시각은 상태 노드가 정한다: 딱정벌레는 공격 시작 **0.20초**에 타격(전체 0.7초),
개구리는 **0.20초**에 도약을 시작하고 도약 중 접촉한 순간 한 번 타격한다(지상 기준 전체 0.6초).
시궁쥐의 첫 타격은 **0.32초**다. profile의 `attack_hit_frame`은 타격이 보이는 첫 프레임이다.
앞 프레임의 duration 합을 fps로 나눈 값이 상태 노드의 타격 시각과 맞아야 한다.
`tests/unit/test_enemy_animation.gd`가 이 정합이 어긋나면 실패한다.

### 교체 절차

1. strip을 `assets/characters/enemies/<enemy_id>/`에 넣고 `sprite_frames.tres`의 region·frame 수·fps·loop를 고친다.
2. profile(`presentation/enemy/profiles/`)의 `visual_scale`/`visual_offset`/`texture_filter`/`attack_hit_frame`을 맞춘다.
3. `sewer_beetle.tscn`·`frog.tscn`의 충돌체, hurtbox, 상태 노드 시간은 건드리지 않는다.
4. `python tools/check_project.py`와 `python tools/test_forest_visual.py`(렌더링, screenshot)를 돌려 확인한다.
5. 이 문서의 "현재 에셋 상태" 표를 정식 아트로 바꾼다. 일부 clip만 정식이면 그 Enemy는 여전히 임시로 적는다.
