# 콘텐츠 제작 가이드

## 활과 화살

`wooden_bow`와 `safety_pin_bow`는 주 장비 슬롯의 1단계 PROJECTILE 무기다.
`ammo_item_id`는 일반 가방에서 발사 시 1개씩 차감할 아이템을 가리킨다.
빈 값은 탄약이 필요 없는 무기에 사용한다. 화살은 `player_arrow.tscn`을 사용한다.
공격 단계의 `range`는 캐릭터부터 잰 최대 거리, `hitbox_offset`은 화살촉이 처음 나갈 위치,
`hitbox_size`는 화살촉 판정 크기다. 발사 위치까지의 짧은 구간도 검사한다.
조준 시 `projectile_pivot`을 중심으로 화살촉과 양손이 회전한다. 256px 사격 프레임의 (128,179)에
표시 배율 0.35와 몸체 오프셋을 적용한 값은 (0, −7.35)다. `hitbox_offset`은 당긴 화살촉에 맞춘다.
각 활의 `presentation_key`는 장비 ID와 같으며 두 키 모두 `shoot`에 연결한다.
활 시트와 손 위치는 [햄스터 스프라이트 규격](../assets/characters/player_hamster/README.md)을 따른다.

## 2.5D 지역과 몬스터

플레이어는 Z=0에서 시작한다. 몬스터와 채집물, 장식, 얇은 발판은 각각 깊이를 지정할 수 있다.
수평 바닥은 두께 64px 이상, 너비는 두께 이상으로 만든다. 발판은 지정한 Z 기준 −46~+6에서 밟을 수 있다.
[맵 편집기](python_map_editor.md)와 [Godot 플러그인](field_editor.md)의
깊이 표시로 범위를 확인한다. 몬스터의 추격과 공격 거리는 높이와 앞뒤 간격을 포함한다. [공격 거리 확인법](monster_editor_runtime_contract.md)을 참고한다.

하수도의 고철과 열매는 해당 발판 위에 두고, 방패쥐를 기준으로 궁수쥐는 뒤쪽에, 우회하는 쥐는 앞쪽에 둔다.
중앙 발판의 동굴거미(`sewer_spider_mid`)는 Z=−4에서 −40까지 순찰한다.
고철(`scrap_cache_b`)은 Z=−44에 두어 거미가 앞다리를 드는 모습이 보이게 한다.
숲 서쪽 발판의 딱정벌레는 Z=−4에서 −40까지 순찰하므로 양 끝이 모두 발판 범위에 들어가야 한다.
나무껍질과 들풀은 같은 깊이에 둔다. 채집 전후 모두 같은 깊이에서 걸어서 통과할 수 있어야 한다.

## 공통 규칙

정적 데이터는 data/content 아래 `.tres`로 추가하고 안정적인 snake_case id를 부여한다. 현재 수량·내구도·효과 시간·회수 여부는 런타임 모델에만 기록한다. 새 콘텐츠를 추가한 뒤 `godot --headless --path . res://core/validation/validate_content.tscn`을 실행한다.

화면에 보이는 이름·설명(아이템·퀘스트·목표·업적·적·시설·지역·출구·효과·스킬·난이도)은 `.tres`에 영어로 쓰고,
`localization/translations.csv`에 id 규약 키(`ITEM_<ID>_NAME`, `QUEST_<ID>_OBJ_<OBJECTIVE_ID>` 등)로 모든 언어를
추가한 뒤 다시 import한다. CSV의 `en` 값은 `.tres` 원문과 같아야 하며, id를 바꾸면 키도 바꾼다.
`godot --headless --path . res://core/validation/validate_localization.tscn`이 누락·불일치를 잡는다. 규약은
[다국어](localization.md).

## 아이템, 음식, 장비와 효과

ItemDefinition의 중첩·무게·보호·허기/갈증 회복과 effects를 지정한다. EffectDefinition의 kind는 능력치 변경, 주기 회복, 주기 피해다. 주기 효과는 tick_interval_seconds마다 magnitude × stacks를 적용한다. duration_seconds 0은 시간 만료가 없는 효과다. REPLACE는 중첩과 tick 타이머를 초기화하고 REFRESH는 지속시간을 갱신한다. STACK은 max_stacks까지 중첩한다. 음식은 food_slot이 같은 기존 효과를 교체한다.

EquipmentDefinition.stat_modifiers는 가산 능력치, equip_effects는 장착 중 지속 효과다. 내구도 0이면 둘 다 적용하지 않고 무기 공격도 거부한다. `WeaponDefinition.attack_combo`의 각 `AttackDefinition` step에는 `startup_seconds`/`active_seconds`/`recovery_seconds`와 `range`, `hitbox_size`, `hitbox_offset`, `knockback`, semantic `presentation_key`를 작성한다. `presentation_key`는 texture/animation 경로가 아니며 `presentation/player/player_animation_profile.tres`의 `AttackAnimationBinding`과 연결된다. `range`는 근접 reach metadata이자 projectile 이동 거리이며 실제 근접 판정은 양수 rectangle `hitbox_size`와 local `hitbox_offset`이 정한다. 두 값은 같을 필요가 없다. offset과 knockback은 공격자 기준이라 facing에 따라 x만 반전되고 y는 그대로다. knockback은 zero와 음수 x/y도 허용한다. `WeaponDefinition.attack_range`와 단일 `attack_definition`은 없다. `target_factions`와 `hit_effects`는 WeaponDefinition에 남는다. PROJECTILE은 ProjectileAttack을 루트로 하는 attack_scene이 필수다. CollisionShape2D와 Hurtbox를 감지하는 collision_mask(현재 Hurtbox 레이어 값 2)를 설정한다. tests/fixtures/projectile_attack.tscn은 최소 구성 예다. 전략 확장은 CombatComponent.strategies에 AttackStrategy 구현을 등록한다. SpriteFrames 제작 규약은 `docs/character_animation_assets.md`를 따른다.

## 플레이어 액티브 스킬 (S1)

`data/content/skills/`의 `SkillDefinition`은 `effect_id`로 `data/content/effects/`의 전용 효과를 참조한다.
다음 값은 정적 정의다. S1에는 키 입력과 발동 처리가 없다.

| 슬롯 | 스킬 ID | 기본 사용권 | 기력 비용 | 재사용 대기 | 효과 ID | 능력치 변화 |
|---|---|---|---:|---:|---|---|
| 1 | `skill_sprint` | 허용 | 20 | 12초 | `effect_skill_sprint` | 4초간 `move_speed` +45 |
| 2 | `skill_guard` | 잠김 | 25 | 18초 | `effect_skill_guard` | 5초간 `defense` +4 |

- `validate_all()`과 `validate_batch()`는 각각 전체 목록과 후보를 덮어쓴 목록에서 슬롯 1과 2가 정확히 한 번씩 나오는지 검사한다. `ContentRegistry.get_skill_by_slot(slot)`은 범위 밖이거나 비어 있거나 중복된 슬롯에 `null`을 반환한다.
- `stamina_cost`와 `cooldown_seconds`는 유한한 양수다. 효과는 슬롯별 대상 능력치에 `STAT_MODIFIER / ADD / REFRESH`를 사용한다. `duration_seconds`는 유한하고 0보다 크며 재사용 대기 시간 이하여야 한다.
- 스킬과 효과의 이름과 설명을 각각 번역한다. 수치를 조정할 때는 설명에 들어간 수치도 두 언어에서 확인한다.

## 별자리 퍽 (P1)

`data/content/perks/`의 `PerkDefinition`이 별 하나, `data/content/constellations/`의 `ConstellationDefinition`이 별자리 하나다.
별과 별자리의 소속은 별자리의 `star_positions`(별 ID → 정규화 좌표, 왼쪽 위 (0,0) ~ 오른쪽 아래 (1,1)) **한 곳에만** 기록한다.
별 정의에는 소속 별자리 필드가 없다. 배경·실루엣 같은 표현 자원은 콘텐츠 스캔 경로 밖에 둔다.

- 별: `display_name`, `description`, `max_rank`(1 이상), `rank_costs`(등급마다 1개, 각 1점 이상), `prerequisites`, `effects`.
- `PerkPrerequisite`(내장 하위 Resource): `perk_id`와 `min_rank`(1..대상 `max_rank`). 자기 자신·중복·별이 아닌 ID는 거절한다.
  별자리 지도의 연결선도 이 기록을 그대로 그린다.
- `PerkEffect`(내장 하위 Resource)는 효과 종류에 따라 적용한다.
  - `STAT_ADD`: `stat_id`가 `StatBlock.DEFAULT_BASE_VALUES`의 키이고 0이 아닌 유한 `amount_per_rank`(등급마다 가산).
    `max_health`는 아직 거절한다: 저장 복원이 개인 기록보다 먼저 체력을 제한하므로 순서를 바꾼 뒤에 허용한다.
  - `UNLOCK_SKILL`: `skill_id`가 `SkillDefinition`, `amount_per_rank`는 0.
  - `SKILL_COST_REDUCTION`: `skill_id`가 `SkillDefinition`, 양의 유한 `amount_per_rank`(등급마다 비용 감소).
  - 궁수자리의 `BOW_AIM`은 수치가 0이며 조준을 연다. `BOW_DAMAGE`, `BOW_COST`, `BOW_IMPACT`는 양의 유한 수치로 화살 피해 증가, 기력 소모 감소, 밀치기 증가를 지정한다. 네 효과 모두 스탯과 스킬 ID는 비워 둔다.
- 별자리: `display_name`, `description`, 비어 있지 않은 `star_positions`. 키는 모두 `PerkDefinition`, 좌표는 유한한 0~1.
- 번역 키는 `PERK_<ID>_NAME/_DESC`, `CONSTELLATION_<ID>_NAME/_DESC`다.

첫 별자리 `constellation_homebird`(귀환새자리), 모든 등급 1점:

| 별 | 좌표 | 선행 | 최대 등급 | 효과 |
|---|---|---|---:|---|
| `perk_first_breath` 첫숨 | 0.50, 0.85 | 없음 | 1 | `stamina_regen` +2 |
| `perk_wingbeat` 날갯짓 | 0.30, 0.56 | 첫숨 1 | 2 | `attack_power` 등급당 +1 |
| `perk_plumage` 깃털 갑옷 | 0.70, 0.56 | 첫숨 1 | 2 | `defense` 등급당 +1 |
| `perk_light_step` 가벼운 발 | 0.09, 0.22 | 날갯짓 2 | 1 | `skill_sprint` 비용 5 감소 |
| `perk_guard` 수비 태세 | 0.91, 0.22 | 깃털 갑옷 1 | 1 | `skill_guard` 사용 허용 |
| `perk_deep_breath` 긴 호흡 | 0.50, 0.12 | 날갯짓 1과 깃털 갑옷 1 | 1 | `max_stamina` +15 |

### 별자리 그래프 검증 (P2)

`PerkGraphValidator`가 `validate_all()`의 전체 목록과 `validate_batch()`의 후보 덮어쓰기 목록을 함께 검사한다. 별마다 소속 별자리가
정확히 하나여야 하고, 자기·중복 간선, 대상 최대 등급을 넘는 선행 등급, 다른 별자리의 선행, 순환(경로를 오류에 표시), 선행이 없는
루트 별이 없는 별자리, 0~1 밖이거나 같은 좌표를 거절한다.

최소 도달 비용은 그 별 1등급을 사기 위해 필요한 등급의 합이다. 공통 조상은 경로들이 요구하는 가장 높은 등급으로 한 번만 센다
(긴 호흡은 첫숨 1 + 날갯짓 1 + 깃털 갑옷 1 + 자신 1 = 4점). 최대 예산보다 비싼 별은 오류다(경로를 오류에 남긴다). 별자리 전체를
완성하는 비용이 예산보다 큰 선택형 설계는 허용한다. 귀환새자리는 최소 비용 첫숨 1, 날갯짓·깃털 갑옷 2, 수비 태세 3, 가벼운 발·
긴 호흡 4이고, 6점 예산에서 미투자 포함 28가지 배분(6점을 모두 쓰는 배분 7가지)이 가능하다. 예산 정책은 P3에서 연결한다.

## 지역, 출입구, 탈출 지점

전체 지도는 열 때마다 ContentRegistry의 RegionDefinition을 읽는다. 정착지와의 연결은 SettlementExitDefinition.connected_region_ids와 ExpeditionRoute.entrance()에서, 필드 사이는 실제 통로와 같은 ExpeditionRoute.PASSAGE_MARKERS 및 destination()에서 가져온다. 새 지역을 등록하고 기존 방식으로 통로를 연결하면 지도 전용 좌표나 연결 목록을 작성할 필요가 없다. 통로가 없는 지역도 미연결로 표시된다. 케이지 내부는 정착지 안의 상호작용 화면이므로 별도 지역에 포함되지 않는다.

1. RegionDefinition에 PackedScene 경로, entry_point_ids, escape_point_ids, ItemDefinition 자원 ID와 EnemyDefinition 적 ID를 지정한다.
2. 해당 씬에 RegionPoint Marker2D를 배치하고 kind와 point_id를 정의 목록과 일치시킨다. 플레이어는 선택한 ENTRY Marker에 생성된다. ESCAPE Marker에는 실제 상호작용 오브젝트가 생성된다. 상단 플랫폼 탈출은 requires_landing을 켠다.
3. SettlementExitDefinition에 connected_region_ids와 모든 연결 지역에 존재하는 entry_point_id를 지정한다. required_flags와 required_facility_levels로 요구 조건을 선언한다. 해당 출구와 지역은 모두 해금되어야 한다.
4. 상호작용은 `request_adventure_from_exit(exit_id, selected_region_id)`에 선택 지역을 명시한다. 여러 연결이 있으면 호출 UI에서 지역을 선택한다. 연결 배열의 첫 요소를 임의 사용하지 않는다.

미구현 출구는 development_locked를 켜고 거짓 연결을 넣지 않는다. 현재 field_gate는 이 상태다. Validator는 Resource 타입, 연결 지역, 진입점, 선언·실제 Marker 불일치, 중복 ID를 검사한다.

## 사다리와 밧줄

ClimbableDefinition을 작성하고 LADDER/ROPE, speed_multiplier, alignment_tolerance, alignment_speed, 상하단·점프 이탈 허용, requires_interaction, drop_on_damage를 지정한다. 현재는 Polygon/선 그래픽을 사용한다. 아트 애니메이션은 MovementComponent의 mode_changed와 CLIMB 상태에 연결할 수 있다.

씬 배치:

1. Area2D에 ClimbableArea2D 스크립트와 definition을 지정한다. collision_layer는 0, collision_mask는 플레이어 Body 레이어(현재 1), monitoring을 켠다.
2. CollisionShape2D로 등반 가능 구간을 감싼다. Area 원점의 X가 정렬 중심선이다. 지나치게 넓은 영역 대신 alignment_tolerance에 맞는 폭을 사용한다.
3. 상단·하단 Marker2D를 배치하고 top_marker/bottom_marker에 직접 연결한다. 노드 이름은 자유다. 위쪽 y가 아래쪽보다 작아야 한다.
4. 상단 Marker는 플레이어 중심이 플랫폼 위에 놓이는 높이에 둔다. 아래에서 올라올 플랫폼은 one_way_collision을 사용한다. 상단 탈출 RegionPoint는 같은 착지 높이에 둔다.
5. W로 진입, 입력 해제 시 정지, S로 하강, Space 이탈, 피격·귀환 차단을 실제 씬에서 검증한다.

샘플은 climbing/ladder.tres와 rope.tres, sewer_region.tscn의 EmergencyLadder/TestRope다. 공격은 등반 중 차단한다. drop_on_damage=false면 일반 피격 시 유지하지만 강제 넉백·사망은 항상 이탈한다.

## 사망, 시설, 퀘스트와 제작

GameStartDefinition은 초기 데이터와 respawn_policy/survival_config를 참조한다. RespawnPolicy는 체력·허기·갈증 부활 비율을 지정한다. 사망 드롭 생성 여부는 원정 난이도의 recovery_policy를 따른다.

FacilityDefinition은 선행 시설/퀘스트, 각 레벨 비용과 해금 플래그를 선언한다. 선행 시설은 최소 레벨 1, 선행 퀘스트는 완료 상태가 필요하다. QuestDefinition은 objectives와 선행/후속 목록, repeatable을 지정한다. 후속 퀘스트는 보상 수령 후 열리며 반복 퀘스트는 완료·수령 후 재시작할 수 있다.

RecipeDefinition은 입력/출력 Item ID와 수량, 시설 ID/레벨, unlock_flags를 선언한다. 정착지 HUD 또는 GameSession.craft()로 실행한다. 출력 공간까지 검사한 뒤 입력 제거와 출력을 한 번에 적용한다. 현재 최소 제작은 즉시 거래이며 craft_seconds를 사용하는 제작 대기열은 후속 확장 대상이다.

비용/보상/전리품 배열 길이와 음수 수량, 선행 조건·목표의 Resource 타입을 검증한다. 주민은 아직 ResidentDefinition Registry가 없으므로 TALK_TO_NPC 대상은 시작 설정의 주민 ID로 검증한다. 발견 목표는 지역의 탈출 지점 ID로 검증한다.

### 퀘스트·도전과제 정의 규칙

이 절은 콘텐츠 계약의 기준이다(이후의 편집 도구도 이 절을 따른다). 아래 필드는 모두 배포 세션에서 동작한다. 실제 콘텐츠와
값은 [카탈로그](quest_achievement_content_catalog.md)에 있다. enum 정수값은 `.tres`와 저장에 쓰이므로 순서를 바꾸지 않는다.

- **ID**: quest/achievement ID, `objective_id`, `condition_id`, 퀘스트 `unlock_flags` 는 소문자 snake_case
  (`[a-z_][a-z0-9_]*`). 배포한 ID 는 바꾸지 않는다 — 저장과 복제가 이 ID 로 진행량을 찾는다.
- **목표**: 모든 목표에 퀘스트 안에서 유일한 `objective_id` 가 필요하다. 배열 순서와 표시 문구는 식별자가 아니다.
  `stage` 는 0부터 빈칸 없이 이어진다. 같은 stage 는 AND 이고 다음 stage 는 이전 stage 가 모두 끝난 뒤 열린다.
  stage 를 쓰지 않은 퀘스트는 전부 stage 0(기존 병렬 목표)이다. `required_amount` 는 1~9999.
- **목표 타입**: 퀘스트 목표는 COLLECT_ITEM, KILL_ENEMY, DISCOVER_POINT, UPGRADE_FACILITY, TALK_TO_NPC 만 쓸 수 있다.
  나머지 이벤트 타입(5~11)은 도전과제 조건 전용이다.
- **분류·반복**: `category`(MAIN/SIDE)는 표시용이며 `repeatable` 과 독립이다.
- **시작 정책**: `start_policy` 기본값 EXPLICIT 은 기존 동작이다. NPC 는 `offer_npc_id`(주민 ID)가 필요하고,
  `offer_npc_id` 는 NPC 정책에서만 쓴다. AUTO 는 반복형과 함께 쓸 수 없다. 플레이어의 수락·보고·수령은 STEP 5-4 부터 주민과의
  승인된 대화(TALK intent) 안에서만 일어나며, 대화 1회가 TALK_TO_NPC 1회다.
- **보고**: `report_required = true` 이면 `report_npc_id`(주민 ID)가 필요하고, 그 반대도 마찬가지다.
  출시 후 보고 요건을 없애면 완료·미보고로 저장된 회차는 load 때 보고 충족으로 읽힌다(STEP 5.1, 경고만 남고 보상은 플레이어가
  수령해야 한다). 요건을 새로 켜면 저장된 완료 회차는 보고를 기다린다.
- **삭제·복원**: 정의를 지우면 저장된 기록은 보존 영역으로 간다. 같은 ID 를 되살린 비반복 퀘스트는 보존 기록이 지급을
  증명하면 같은 소유자가 다시 수락할 수 없다(보상 중복 방지). 활성 기록 없이 보존 기록만 남은 반복 퀘스트도 새로
  시작하지 않는다(`archived_history_protected`): 1회차부터 다시 세면 이미 지급한 회차를 잃기 때문이다.
- **해금 보상**: `unlock_region_ids`/`unlock_exit_ids`/`unlock_flags` 는 공유 세계 상태이므로 PARTY/WORLD 퀘스트만
  가질 수 있다. 퀘스트가 주는 flag 는 어떤 출구(`required_flags`), 지역 또는 레시피(`unlock_flags`)가 요구해야 한다.
- **시설 선행**: `FacilityDefinition.prerequisite_quest_ids` 에 PERSONAL 퀘스트를 넣지 않는다(시설은 공유 진행만 읽는다).
- **관계 그래프**: 선행(완료)·후속(보상 수령)·완료 목표를 "A 다음 B" 간선으로 합쳐 검사한다. 자기 참조, 한 목록 안의
  중복, 모든 순환(선행·후속·혼합)은 경로와 함께 오류다. 같은 쌍을 선행과 후속으로 양쪽에 적는 것은 정상이다.
- **보스**: `EnemyDefinition.is_boss` 만이 DEFEAT_BOSS 대상을 정한다. 기본값은 일반 적이다. Monster Editor 는 아직
  이 필드를 편집하지 않는다(정의 파일에서 직접 설정).

이벤트 타입별 대상과 수량:

| 값 | 타입 | target | amount | 기여자(actor) |
|---|---|---|---|---|
| 0 | COLLECT_ITEM | ItemDefinition | 1..2^31-1 | 필수 |
| 1 | KILL_ENEMY | EnemyDefinition | 1..2^31-1 | 필수 |
| 2 | DISCOVER_POINT | 지역의 탈출 지점 ID | 1..2^31-1 | 선택 |
| 3 | UPGRADE_FACILITY | FacilityDefinition | 1..2^31-1 | 선택 |
| 4 | TALK_TO_NPC | 시작 설정 주민 ID | 1..2^31-1 | 선택 |
| 5 | CRAFT_ITEM | 레시피 출력 ItemDefinition | 1..2^31-1 | 필수 |
| 6 | COMPLETE_ADVENTURE | RegionDefinition | 1 | 필수 |
| 7 | COMPLETE_QUEST | QuestDefinition | 1 | 선택(공유 완료는 기여자 없이 가능) |
| 8 | DEFEAT_BOSS | `is_boss` EnemyDefinition | 1 | 필수 |
| 9 | PLAYER_DEATH | 고정 키 `player_death` | 1 | 필수 |
| 10 | SURVIVE_DURATION | 고정 키 `survive_seconds` (초) | 1..2^31-1 | 필수 |
| 11 | USE_ITEM | 소모품 또는 귀환 아이템(장비 제외) | 1..2^31-1 | 필수 |

0~4 의 수량 범위와 기여자 규칙은 기존 그대로다. 같은 표가 `QuestObjectiveDefinition` 의 상수와
`GameplayEvent.is_valid()` 에 하나로 구현되어 있다.

- **도전과제**: `AchievementDefinition` 은 제목이 필요하고 조건이 하나 이상이어야 한다. 조건은 모두 AND 다.
  `AchievementConditionDefinition.kind` 는 STAT_THRESHOLD(누적 임계값, threshold 1~2^31-1) 또는
  EVENT_OCCURRED(발생 사실, threshold 는 1)다. 전체 대상은 `all_targets = true` 와 빈 `target_id` 로만 표현한다 —
  빈 target 이 우연히 "전체" 가 되지 않는다. 고정 키 타입(PLAYER_DEATH, SURVIVE_DURATION)은 `all_targets` 를 쓰지 않고
  고정 키를 target 으로 쓴다. 보상은 선택이며 빈 배열이 "보상 없음"이다. 새 콘텐츠이므로 보상 수량은 1~9999 다
  (기존 퀘스트의 0 보상은 호환을 위해 계속 허용한다). `hidden` 은 표시 정책일 뿐 비밀이 아니다.
- **배치 검증**: `ContentRegistry.validate_batch()` 는 후보들을 기존 Registry 위에 겹친 임시 문맥에서 검사하므로
  같이 추가하는 정의끼리 서로 참조할 수 있다. 실패해도 Registry 는 바뀌지 않는다.
  이미 등록된 ID 를 가진 후보는 그 정의를 **교체**한다. 교체는 같은 정의 클래스여야 하며, 종류가 바뀌면(아이템 ID 가
  퀘스트가 되는 경우 등) 충돌한 ID 를 지목해 거절한다. 같은 종류의 교체라도 그 정의를 읽는 기존 콘텐츠가 깨질 수 있으므로,
  교체가 하나라도 있으면 배치 밖의 등록 정의 전체를 합성 문맥에서 다시 검증하고 오류에 교체된 ID 를 붙인다(STEP 4-0).

#### 새 퀘스트를 만드는 순서

1. `data/content/quests/<id>.tres`를 만든다. `sewer_route_survey.tres`(공유, 병렬 목표), `forest_pathfinder.tres`(단계형),
   `moss_supply_request.tres`(개인 반복), `berry_supplies.tres`(EXPLICIT + 보고 NPC)가 본보기다. 등록 코드는 없다.
2. **대상의 실제 출처를 확인한다.** 검증기는 ID의 종류만 본다. 채집·적·탈출 지점이 새 게임에서 들어갈 수 있는 지역 씬에
   배치돼 있는지는 `test_production_quest_content`의 `_test_sources()`가 본다.
3. 목표 집계를 문구와 맞춘다.
   - 수락한 뒤의 사건만 센다. 이미 가진 아이템, 창고 이동, 버렸다가 다시 주운 아이템, 퀘스트·업적 보상은 세지 않는다.
   - 목표에는 지역 제한이 없다. `berry`는 어느 지역에서 얻어도 세므로 "숲에서"라고 쓰지 않는다.
   - 보상 수령은 목표 아이템을 가져가지 않는다. 납품·차감으로 읽히는 문구를 쓰지 않는다.
   - 시설 목표는 남은 레벨이 있어야 끝난다. 이미 최대 레벨인 세계는 그 퀘스트를 끝낼 수 없다.
4. 단계 순서를 실제 동선과 맞춘다. 뒤 단계의 사건은 미리 세지 않는다. 탈출 지점의 발견은 **원정마다 한 번**, 65px 안에 들어간
   순간이다. 앞 단계를 하다가 먼저 지나치면 그 원정에서는 다시 나오지 않으므로 다음 원정에서 끝낼 수 있어야 한다.
5. 범위를 고른다. PERSONAL은 본인의 처치·채집만 세고 개인 가방에 지급한다. PARTY/WORLD는 모두의 기여를 합치고 공용 창고에
   한 번 지급한다. 해금은 PARTY/WORLD만 줄 수 있고 이미 해금된 세계에서는 아무것도 바꾸지 않는다.
6. 후속 조건을 고른다. `prerequisite_quest_ids`는 **완료**, `follow_up_quest_ids`는 **보상 수령**이 조건이다. 둘 다 적으면
   저널의 Prerequisites에도 보이고 수령까지 요구한다. 후속이 EXPLICIT/AUTO면 수령 즉시 시작하고, NPC면 주민에게 수락할 수
   있게만 된다.
7. 계약 표(`test_production_quest_content.gd`의 `CONTRACT`)와 카탈로그에 추가한다. 등록 수를 고정한 테스트 값도 올린다.

시작 정책별로 수락이 나타나는 곳:

| 정책 | 수락 | 쓸 때 |
|---|---|---|
| EXPLICIT | 일반 의뢰 대화(포도·보리 제외) | 주민을 가리지 않는 의뢰. 보고 NPC는 따로 지정할 수 있다 |
| NPC | `offer_npc_id`와의 대화만 | 이야기가 있는 의뢰 |
| AUTO | 버튼 없음. 새 게임, 첫 개인 상태, 완료·수령 직후에 조건이 맞으면 시작 | 안내 퀘스트. 반복형 불가, load에서는 시작하지 않음 |

반복 퀘스트의 회차(`run_id`)는 수락할 때마다 1 늘고 진행량은 비워진다. 완료·수령 누계는 유지된다. 수락·보고·수령 요청은 본 회차를
함께 보내며, 다른 회차면 `run_changed`로 거절된다.

#### 새 도전과제를 만드는 순서

1. `data/content/achievements/<id>.tres`. 한 번의 사건은 `first_hunt.tres`, 누적은 `resource_collector.tres`, 복합은
   `field_veteran.tres`, 숨김은 `emergency_escape.tres`를 본보기로 삼는다.
2. 조건은 이벤트 타입 5~11도 쓸 수 있다. 귀환 씨앗은 귀환이 확정될 때만 USE_ITEM이 되므로 채널링 취소·피격은 세지 않는다.
   SURVIVE_DURATION은 모든 원정의 합계이고 지역별 값이 없다 — 특정 지역처럼 쓰지 않는다(`expedition_survivor`).
3. `hidden` 업적은 달성 전 목록에 `???`만 보이고 제목·설명·조건·진행·보상을 감춘다. 설치된 `.tres`는 읽을 수 있으므로 비밀은 아니다.
4. 보상은 달성 시 자동 지급되지 않는다. `PENDING`으로 남고 소유자가 업적 일지에서 받는다. 가방이 부족하면 그대로 `PENDING`이다.
5. 계약 표(`test_production_achievement_content.gd`)와 카탈로그에 추가한다.

#### 배포 후 바꿀 수 있는 것과 없는 것

- 바꿔도 되는 것: 제목, 설명, 목표 문구, 목록 순서.
- 바꾸지 않는 것: 퀘스트·업적 ID, `objective_id`, `condition_id`, `scope`. 저장 기록이 이 값으로 연결된다.
- 정의를 삭제하면 저장 기록은 보존 영역에 남는다. 수량 변경은 기존 진행을 새 수량으로 자르거나 다시 판정하므로 저장 fixture로 확인한다.
- **기존 저장과 새 업적**: 통계는 정의가 없어도 저장된다. 검증된 저장을 불러와 세션을 교체한 직후, 저장된 모든 플레이어의 통계를
  현재 정의와 한 번 비교한다. 이미 충족한 업적은 `REEVALUATION`으로 기록하고 Toast·사건·지급을 만들지 않는다. 보상은 `PENDING`이다.
  통계가 없는 Save v1~v5에서 가방이나 시설 레벨로 과거를 추정하지 않는다.
- **기존 저장과 새 퀘스트**: 자동으로 시작하지 않으며 정상 수락 조건을 따른다.
- **콘텐츠 버전과 멀티플레이**: 같은 Protocol v21이라도 콘텐츠가 다르면 함께할 수 없다. 출시 기준은 같은 콘텐츠 빌드끼리의 접속이다.
  모르는 퀘스트를 받은 쪽은 기준선 전체를 적용하지 않고 저널에 동기화 실패를 표시한다([multiplayer.md](multiplayer.md)).

검증:

```powershell
godot --headless --path . res://core/validation/validate_content.tscn
godot --headless --path . res://tests/test_runner.tscn -- --production-progression-only
python tools/test_production_playthrough.py --godot <Godot 콘솔 실행 파일>
```

### Crafting to the owner's bag

Recipes normally deliver their results to Settlement storage. Set
`output_to_player_inventory = true` to deliver all outputs directly to the
requesting player's main bag, as in `field_gear_recipe`. Materials still come
from storage. A full destination rejects the whole exchange. Equipment with
authored positive maximum durability starts at that durability.

## Scene 기반 필드 배치

`sewer_region.tscn`을 예제로 사용한다. Godot 2D 뷰포트에서 `Terrain`의
StaticBody2D를 이동한다. 크기를 바꿀 때 CollisionShape2D의 사각형과
Polygon2D 외곽을 함께 편집한다. 일반 지형의 layer와 mask는 1이며,
사다리 상단 Landing의 one-way 설정은 해당 충돌 Shape 노드에 있다.

하수구 배경은 `world/environment/presets/sewer_environment.tres`의 `sewer_wall` 레이어에서
`assets/backgrounds/sewer/sewer_start_background.png`를 사용한다. 배경은 화면에 고정되며,
`COVER` 모드로 원본 비율을 유지하고 화면을 채운다.
이 레이어의 `texture_material`에 연결된 `world/environment/sewer_water.gdshader`는
원본 그림(1672×941)의 좌표로 원형 배수구와 양쪽 물길, 물방울 위치를 지정한다.
그림의 구도가 바뀌면 셰이더의 수면 경계, 물길 시작점(`lip`), 낙하 위치와 높이(`drip`)를
함께 맞춘다. 인스펙터에서 `flow_speed`는 물결과 물줄기 속도, `glint_strength`는
수면 반사광 강도, `drip_strength`는 물방울과 파문의 밝기를 조절한다.
천장 먼지는 그림의 (836, 112)에서 아래로 넓어지는 빛 안에만 나타난다.
`dust_strength`로 밝기를 조절하며 0으로 설정하면 사라진다.
같은 셰이더에서 `lamp_flicker`는 조명이 간헐적으로 어두워지는 정도를,
`beam_shimmer`는 조명의 느린 밝기 변화와 빛줄기의 일렁임을 조절한다.
두 값 모두 0이면 조명은 고정되고 먼지와 물 효과는 계속 움직인다.

`world/environment/sewer_water.tscn`의 `FloorMist`는 바닥 윗면 중앙 (750, 535)에 놓인
너비 1600, 높이 112의 안개 영역이다. 바닥을 편집할 때 이 노드의 위치와 가로 스케일을
함께 맞춘다. `sewer_mist.gdshader`의 `mist_color` 알파로 농도를, `drift_speed`로
흐르는 속도를 조절한다.

`sewer_wall`의 `texture_effect`는 `world/environment/sewer_water.tscn`을 가리킨다.
`assets/audio/sewer/`에 있는 음원은 이 배경을 위해 합성한 스테레오 Ogg 파일이다.
`Flow`는 20초짜리 물 흐름을 임의 지점부터 0.8초 동안 서서히 키운다. 이 음원만
임포트 설정에서 Loop를 켠다. `Tunnel`, `Left`, `Right`는 원형 배수구와 좌우 물길에
각각 대응하며 좌우 방향과 잔향은 음원에 포함돼 있다. 음량은 각 AudioStreamPlayer의
`volume_db`로, 물방울 간격은 `sewer_water.gd`의 `PERIODS`로 조절한다. 매번 간격은
±0.45초, 재생 음높이는 ±7% 범위에서 달라진다.

- 적은 `FieldEnemySpawnPoint` Marker2D를 만들고 `spawn_id`, `enemy_id`,
  `enabled`를 지정한다. ID는 월드 안에서 유일해야 하며, 적 종류는 등록된
  EnemyDefinition ID를 사용한다.
- 채집은 `FieldGatherPoint` Marker2D에 `interaction_id`, `item_id`,
  `amount`, `enabled`를 지정한다. 채집 ID는 다른 채집 지점이나 ESCAPE와
  겹칠 수 없다. 비활성 마커도 편집 중 검증 대상이다.
- 입구와 탈출은 기존 `RegionPoint`를 사용한다. ENTRY와 ESCAPE는 각 종류
  안에서 ID가 유일해야 한다. 기존 하수구 입구는 두 종류에 같은 ID를 사용한다.
- 두 필드 Marker는 씬 내 폴더 이름에 의존하지 않는다. EditorPlugin이 노드를
  추가할 때 `owner`를 편집 중인 씬 루트로 지정하고 로컬 transform을 저장한다.
  팔레트의 적·아이템 선택은 등록된 EnemyDefinition·ItemDefinition을 사용한다.
  런타임 Actor나 EscapePoint2D는 팔레트에서 직접 배치하지 않는다.

검증은 씬을 트리에 붙이기 전에 수행하므로 편집과 검증에서 시뮬레이션이 시작되지 않는다.

GUI에서 씬 배치를 편집하는 방법은 [Field Editor 사용법](field_editor.md)을 참고한다.

새 AdventureRegion은 [New Region과 배치 프리셋](field_editor.md#지역-생성과-배치-프리셋)으로 시작할 수 있다. 생성 후 출구 연결과 해금 조건을 작성한다.

## 시작 정착지

정착지의 공원 배경은 `world/environment/presets/settlement_park_environment.tres`에 있고,
잔디 바닥·발판·무당벌레·포털은 `world/settlement/settlement_park_visuals.tscn`에서 구성한다.
배수관은 하수구 출구, 나무뿌리는 숲 출구, 돌은 잠긴 필드 출구에 붙는다.
지형 크기와 출입구 판정은 정착지의 기존 코드에서 정의한다.

공원 그림(1672×941)에 맞춘 `park_breeze.gdshader`에서 `wind_strength`는 식물의
흔들림, `cloud_opacity`는 구름 농도, `sunlight`는 햇살의 밝기를 조절한다.
그림을 바꾸면 트럭과 우리를 고정하는 `outside_box` 영역, 해의 중심 `SUN`,
`park_ambience.gd`의 나비 비행 중심도 새 그림에 맞춘다.

`world/environment/park_ambience.tscn`의 `AcornRoad`가 정착지 테마곡
〈도토리 한 알의 여행〉(`assets/audio/settlement/acorn_road.ogg`)을 재생한다.
사장조 6/8박자의 오리지널 곡으로 48마디가 한 주기다. 오디오 임포트의 Loop를 켜고
시작 오프셋은 0으로 둔다. 기본 음량은 플레이어의 `volume_db`로 조절한다.

무당벌레의 비행 범위는 이 씬의 `Ladybug`를 선택해 인스펙터의 `Flight Bounds`에서 조정한다.
`ParkVisuals` 기준의 사각형이며, 무당벌레의 중심이 상하 움직임을 포함해 이 안에 머문다.
`Transform > Position`은 범위 안에 두고, 사각형 아래쪽은 펼친 날개가 잔디 발판에 닿지 않도록 여유를 둔다.

## Forest Trail (`forest_region`)

두 번째 모험 지역이다. 새 로더나 스키마 없이 기존 Region 구조만 쓴다.

| 항목 | 위치 |
|---|---|
| 정의 | `data/content/regions/forest_region.tres` |
| 씬 | `world/adventure/forest_region.tscn` (`region_scaffold.tscn`과 같은 그룹 구조) |
| 정착지 출구 | `data/content/exits/forest_gate.tres`, `Settlement._create_region_exit()` |
| 배경 | `world/environment/presets/forest_environment.tres` (far / mid / near 3 레이어) |
| 지형 테마 | `assets/terrain/forest_grass_dirt`, `forest_soil`, `forest_tree_root`, `forest_fallen_log` |

숲 프리셋의 `far` 레이어에 `world/environment/forest_ambience.tscn`을 한 번 연결한다.
`Sunbeams` 재질의 `strength`는 햇살의 농도다. `mid`와 `near`는 `forest_wind.gdshader`를
공유하고 각 재질의 `anchor` 아래는 고정한다. `bend_depth`는 흔들리는 구간의 높이 비율,
`sway_pixels`는 흔들림의 크기다. `tree_bark.tscn`의 `Grass`에만 `forest_oak.gdshader`를 적용한다. 나무껍질 채집 표시는 독립적으로 유지한다.

민들레, 홀씨, 강아지풀, 들풀, 고사리는 외부 원본 없이 프로젝트에서 생성한다. 기존 스프라이트는 배치와 크기 기준으로 유지한다. 디오라마에서는 가로·세로 4배의 전용 텍스처를 사용한다. `godot --headless --script res://tools/art/paint_meadow.gd`로 `assets/decorations/forest/meadow/`의 PNG 다섯 장을 재생성한다. 바람에 잎이 휘어도 끝이 잘리지 않도록 생성 시 투명 여백을 검사한다.

`assets/audio/forest/`의 스테레오 Ogg 네 개는 숲을 위해 합성한 음원이다.
`Breeze`의 24초짜리 바람만 Loop를 켠다. `Call`과 `Trill`은 5.5~11초 간격으로
번갈아 울고 `Rustle`은 8~14초 간격으로 재생된다. 소리 크기는 각 플레이어의
`volume_db`로 조절한다. 잎 스치는 소리를 교체하면 `forest_ambience.gd`에서
낙엽이 가장 빨리 움직이는 시점(기본 1.4초)도 음원에 맞춘다.

- 정착지 `forest_gate`에서 원정 한 번으로 마을길 여섯 맵과 오솔길 방면 네 맵을 왕복한다. 마을길은 `ForestRoute.REGIONS`의 순서에 따라
  `RegionPoints/EastPassage`와 `WestPassage`에서 E를 누르면 인접한 맵의 반대편 입구로 이동한다.
  처치한 적, 채집한 지점, 미확보 전리품은 원정 동안 기록한다. 마을에서도 원정의 생존·저장 규칙이 적용된다.

| 맵과 지역 ID | X 범위(px) | 길잡이 |
|---|---|---|
| 숲 1 · 햇살 오솔길 · `forest_region` | 0–2400 | 입구 `forest_trail`, 위쪽 전망대 `forest_overlook`에서 귀환 가능 |
| 숲 2 · 고사리 둔덕 · `forest_fern` | 2400–3800 | 뿌리와 통나무 위 이끼 |
| 숲 3 · 통나무 여울 · `forest_brook` | 3800–5200 | 물을 걸어서 건너거나 위쪽 통나무 이용 |
| 숲 4 · 나무꼭대기 고개 · `forest_ridge` | 5200–6600 | 오르막과 높은 열매 발판 |
| 숲 5 · 산딸기 숲 · `forest_orchard` | 6600–8000 | 산딸기 울타리와 마지막 개구리 |
| 시골쥐 마을 · `mouse_village_region` | 8000–9800 | 동쪽 수레 앞 `mouse_village`에서 귀환 |

산딸기 숲의 `RegionPoints/ForkPassage`(X=7530)에서 `forest_fork`를 사용하면 `ForestRoute.SIDE_PATH`로 들어간다.
첫 오솔길에서 서쪽으로 돌아오면 산딸기 숲의 `trail_fork`에 도착한다. 마을에서 돌아오면 기존 `trail_east`에 도착한다.
오솔길과 나무꼭대기는 각 맵의 로컬 좌표를 사용한다.

| 지역 | X 범위(px) | 이동 |
|---|---|---|
| 오솔길 1 · 단풍 굽이 · `forest_path_1` | 0–1440 | 딱정벌레가 지키는 길과 높은 가지의 열매 |
| 오솔길 2 · 버들개울 · `forest_path_2` | 0–1520 | 개구리가 있는 개울의 조약돌과 통나무 위 이끼 |
| 오솔길 3 · 거대한 참나무 · `forest_path_3` | 0–1080 | 바닥 Y=535에서 Y=-817까지 52px 간격으로 26개 발판을 오른다. 네 칸마다 넓은 발판에서 [이끼와 열매](forest_gathering.md)를 채집한다. 6·11·18·23번째 발판은 참나무 애벌레가 지킨다. `EastPassage`는 마지막 발판 위에 둔다. |
| 나무꼭대기 · `forest_treetop` | 0–1080 | 서쪽 출구로 나가면 참나무의 가장 높은 발판으로 복귀 |

- 단풍 굽이와 버들개울은 위험도 1이다. 기존 숲과 같이 지상 몬스터는 `SpawnPoints`로, 밤에 추가되는 황혼박쥐는 `AdventureRegion.BAT_ROOSTS`로 배치한다.
- 플레이어 점프 높이는 약 69px(-390 / 1100)이다. 위쪽 경로는 one-way 발판으로 구성한다.
  지형은 맵 편집기에서 관리하도록 각 `world/adventure/<지역 ID>.tscn`의 Terrain에 두고, 마을 배치는
  `world/adventure/mouse_village.tscn`에서 편집한다. `TrailLandmark`의 위치·깊이·바닥 면적은
  서버와 클라이언트가 공유한다. 건물 모델과 풍차 애니메이션은 로컬 디오라마에서만 생성한다.
- `MouseVillage/Residents` 아래 다섯 마커는 각 주민의 기본 위치다. `Merchant`와 `QuestGiver`는
  각각 포도(`podo`)와 보리(`bori`)의 상호작용 위치와 깊이를 결정한다. 두 주민을 시작 설정에 등록한다.
  `VillageTradeService.GOODS`는 거래 가능한 일반 아이템 목록이다. 구매가는 아이템 기본 가치와
  조약돌 기본 가치의 비율을 올림한 값(최소 2), 판매가는 구매가의 절반을 내림한 값이다.
  여러 개를 거래할 때는 이 단가에 수량을 곱한다. 한 묶음의 최대 수량을 넘어도 가방에 들어가면 거래할 수 있다.
  `village_message`와 `village_berries`는 개인 의뢰이며 수락·보고·수령 모두 보리에게서 한다.
  첫 의뢰는 포도와의 대화, 반복 의뢰는 새 채집 이벤트를 센다. 거래는 채집 이벤트를 만들지 않는다.
  채집물과 적 드롭도 `GOODS`의 판매가를 따른다. 전리품인 `clean_pebble`은 예외로 가방에 1대1로 옮긴다.
  일괄 구매와 판매도 각각 같은 품목과 단가를 사용한다. 일괄 구매 목록에는 보유량이 0인 상품도 표시한다. 보호 아이템과 장비, 조약돌 자체는 일괄 거래 목록에서 제외된다.
- `presentation/diorama/village_life.gd`의 `_route`는 각 주민의 도착 시각(초), X·Z 위치, 머무는 시간,
  할 일, 방향, 이동 중 들고 갈 물건을 정한다. 다음 지점까지 남은 시간이 이동 시간이다.
  대화 상대끼리 같은 시각에 도착하도록 배치하고 7초 동안 서로 마주 보게 한다.
  말풍선은 `localization/translations.csv`의 `DIALOGUE_MICE_*`에서 번역한다.
- 통나무·뿌리는 사각형 `FieldPlatform` + nine-slice 테마다. 불규칙 충돌체는 쓰지 않는다.
- 새 게임만 `forest_gate`/`forest_region`이 해금된다(`default_game_start.tres`). 기존 Save는
  저장된 해금 목록을 그대로 쓰므로 숲이 열리지 않는다.
- 지형은 편집기용 9조각 PNG와 [플레이 화면용 아틀라스](diorama.md)를 함께 관리한다.
- 숲 배경과 덤불·버섯·참나무는 이 프로젝트용으로
  OpenAI 이미지 생성 도구로 만든 아틀라스를 Godot 4.8에서 분리하고 축소했다.

### 숲 배경과 장식 선택

맵 에디터의 **지역 설계 → 환경 → 배경 프리셋**에서 선택 후 **적용**한다.
각 프리셋은 `assets/backgrounds/forest/`의 `forest_far`, `forest_mid`, `forest_near` 세 장을
같은 접미사로 묶는다. 모두 2560×1440이다. 중경과 근경은 화면 높이에 맞추고 기준 화면에서 1280 간격으로 가로 반복한다.
숲 원경은 기존 아틀라스의 각 장면을 OpenAI 이미지 생성 도구로 개별 복원했고, 중경과 근경은 원본 투명 아틀라스에서 다시 추출했다.
정착지 공원과 하수도는 기존 그림을 유지했다. 모두 Godot에서 Lanczos 보간으로 QHD 크기에 맞췄다.

| 프리셋 | 파일 접미사 | 사용 지역 |
|---|---|---|
| 햇살 숲 | 없음 | 햇살 오솔길, 고사리 둔덕, 시골쥐 마을, 거대한 참나무 |
| 버드나무 폭포 | `_2` | 통나무 여울, 버들개울 |
| 산악 침엽수림 | `_3` | 나무꼭대기 고개, 나무꼭대기 |
| 노을 단풍숲 | `_4` | 산딸기 숲, 단풍 굽이 |

장식에서 덤불(72×44), 버섯(24×24), 참나무(144×188)를 검색해 각 4종 중에서 고른다.
원본 경로 `assets/decorations/forest/`의 `bush`, `mushroom`, `gather/oak`에 위와 같은 접미사가 붙는다.
장식은 중앙 정렬이고 충돌이 없다. 나무껍질과 들풀 배치는 [숲 채집 지점](forest_gathering.md)을 참고한다.

### 공용 머리 위 이펙트

`presentation/overhead_effect.gd`의 `display(body, reaction, height, facing)`을 캐릭터 표시 코드에서 호출한다. 높이는 캐릭터 중심 기준 픽셀이며 `DamageContext.Reaction.NONE`을 전달하면 숨긴다. 캐릭터에 한 번만 붙는 `AnimatedSprite2D`가 `assets/effects/overhead/reactions.tres`에서 땀, 별, 병아리 클립을 재생한다. 신호나 피해 판정은 이 클립을 참조하지 않는다.

### 횡단보도 갱스터 비둘기

`roadside_1`의 `SpawnPoints`에 두 종류를 배치한다. `pigeon_diver`는 박쥐와 `orbit_agent.gd`를 공유하며 `orbit_seconds`로 선회 시간을 조절한다. 조준 뒤에는 플레이어를 따라 방향을 바꾸지 않는다. `pigeon_bruiser`는 지상 순찰과 추적만 사용한다. 한 공격에서 0.3초에 쪼고 0.9초에 날개를 휘두른다. 타이밍 변경 시 `pigeon_combo.gd`와 10fps 공격 클립의 3번, 9번 프레임을 함께 확인한다.
