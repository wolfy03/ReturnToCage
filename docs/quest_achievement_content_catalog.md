# 퀘스트·도전과제 카탈로그

배포 콘텐츠의 실제 값이다(STEP 6.2, 퀘스트 6개 · 도전과제 13개). 원본은 `data/content/quests`와 `data/content/achievements`이며, 값은
`test_production_quest_content`와 `test_production_achievement_content`의 계약 표가 고정한다. 제작 규칙은
[콘텐츠 제작 가이드](content_authoring_guide.md)에 있다.

## 실제 공급원

원정 1회에 얻을 수 있는 양이다. 채집 지점과 고정 배치된 적은 새 원정이 시작되면 다시 배치된다. 밤에만 출현하는 황혼박쥐는 표의 수량에서 제외했다.

| 지역 (출구) | 채집 | 적 | 탈출 지점 |
|---|---|---|---|
| `sewer_region` (`sewer_gate`) | `rusty_scrap` 2+2, `berry` 1 | `sewer_beetle` 1 | `sewer_entrance`, `sewer_ladder` |
| 숲 1–5 및 시골쥐 마을 합계 (`forest_gate`) | `berry` 6, `moss_fiber` 4, `tree_bark` 10, `clean_pebble` 9 | `sewer_beetle` 4, `frog` 4 | `forest_trail`, `forest_overlook`, `mouse_village` |
| 오솔길 1–3 합계 (산딸기 숲 갈림길) | `berry` 5, `moss_fiber` 5, `tree_bark` 1, `clean_pebble` 1 | `sewer_beetle` 1, `frog` 1, `caterpillar` 4 | 없음 |

전리품: 딱정벌레는 `moss_fiber` 1~2 또는 `clean_pebble` 1(3:1), 개구리는 `moss_fiber` 1~2 또는 `water_drop` 1(2:1).
`field_gate`는 잠긴 개발용 출구이고 `test_region`은 연결된 출구가 없다. 둘은 목표로 쓰지 않는다.

| 사건 | 실제로 발생하는 곳 |
|---|---|
| COLLECT_ITEM | 채집 지점, 적 전리품 줍기. 이미 가졌던 물건을 버렸다가 줍는 것, 창고 이동, 보상은 제외 |
| KILL_ENEMY | 플레이어가 마지막으로 피해를 준 적의 죽음. 환경 사망은 제외 |
| DISCOVER_POINT | 탈출 지점 65px 안에 처음 들어간 순간. 원정마다 지점별 1회 |
| UPGRADE_FACILITY | 비용을 낸 성공한 개량. `workbench`는 레벨 0 → 1 한 번 |
| TALK_TO_NPC | 승인된 대화 1회 |
| CRAFT_ITEM | 성공한 제작의 출력. `field_gear_recipe`는 작업대 레벨 0에서도 가능 |
| COMPLETE_ADVENTURE | 탈출 지점 또는 귀환 씨앗으로 성공한 귀환. 사망은 제외 |
| USE_ITEM | 소모품 사용. `return_seed`는 귀환이 확정된 때 |
| SURVIVE_DURATION | 원정에서 살아 있던 시간(초). 모든 지역의 합 |

사용하지 않은 사건: DEFEAT_BOSS(보스가 없음), PLAYER_DEATH.

## 퀘스트

모두 주민 `milo`와의 대화에서 다룬다. PARTY 보상은 공용 창고, PERSONAL 보상은 개인 가방에 들어간다.

| ID | 표시 제목 (기획 제목) | 분류 · 범위 | 시작 | 보고 | 반복 | 조건 |
|---|---|---|---|---|---|---|
| `sewer_supplies` | A Bench Worth Using | SIDE · PARTY | EXPLICIT | 없음 | 아니오 | 없음 |
| `sewer_route_survey` | Beyond the Drain (배수로 너머의 길) | MAIN · PARTY | NPC | milo | 아니오 | 없음 |
| `forest_pathfinder` | The Forest Pathfinder (숲의 길잡이) | MAIN · PARTY | NPC | milo | 아니오 | `sewer_route_survey` 보상 수령 |
| `moss_supply_request` | Small Supplies (작은 보급품) | SIDE · PERSONAL | NPC | 없음 | 예 | 없음 |
| `frog_hunter` | Trouble in the Hollow (숲의 불청객) | SIDE · PERSONAL | NPC | milo | 아니오 | 없음 |
| `berry_supplies` | Food for the Road (작은 식량 창고) | SIDE · PERSONAL | EXPLICIT | milo | 아니오 | 없음 |

| 퀘스트 | 단계 | 목표 ID | 사건 · 대상 | 수량 | 보상 |
|---|---|---|---|---|---|
| `sewer_supplies` | 0 | `collect_rusty_scrap` | COLLECT_ITEM · rusty_scrap | 3 | mushroom_stew ×1 |
| | 0 | `upgrade_workbench` | UPGRADE_FACILITY · workbench | 1 | |
| `sewer_route_survey` | 0 | `clear_beetles` | KILL_ENEMY · sewer_beetle | 2 | water_drop ×2, berry ×2 |
| | 0 | `survey_ladder` | DISCOVER_POINT · sewer_ladder | 1 | 해금: `forest_region`, `forest_gate` |
| `forest_pathfinder` | 0 | `forest_berries` | COLLECT_ITEM · berry | 3 | mushroom_stew ×2, water_drop ×2 |
| | 0 | `forest_moss` | COLLECT_ITEM · moss_fiber | 2 | |
| | 1 | `defeat_frog` | KILL_ENEMY · frog | 1 | |
| | 2 | `survey_overlook` | DISCOVER_POINT · forest_overlook | 1 | |
| `moss_supply_request` | 0 | `gather_moss` | COLLECT_ITEM · moss_fiber | 5 | water_drop ×1 |
| `frog_hunter` | 0 | `defeat_frogs` | KILL_ENEMY · frog | 2 | mushroom_stew ×1, berry ×2 |
| `berry_supplies` | 0 | `gather_berries` | COLLECT_ITEM · berry | 5 | water_drop ×1, mushroom_stew ×1 |

실제 플레이 결과:

- `sewer_route_survey`: 하수구에는 딱정벌레가 한 마리라 원정 2회가 필요하다. 숲에서 잡은 딱정벌레도 센다.
- `forest_pathfinder`: 채집 → 전망대 아래의 개구리 → 전망대 순서로 원정 1회에 끝난다. 개구리를 먼저 잡거나 전망대를 먼저 지나면 다음
  원정에서 이어진다. 채집 목표에는 지역 제한이 없다.
- 해금 보상은 숲이 없던 오래된 저장을 위한 것이다. 새 게임에서는 이미 열린 지역과 출구를 해금 보상에 표시하지 않는다.
- `sewer_supplies`는 작업대가 이미 강화된 상태도 인정한다. 고철은 수락 후 모은다.
- 보리의 작업대와 이웃 의뢰는 같은 월드에서 파티가 먼저 얻은 나무껍질과 개구리 처치 기록을 인정한다. 반복 의뢰는 수락 후의 행동만 센다.

## 도전과제

모두 개인 기록이다. 공유 퀘스트의 완료는 마지막 목표를 채운 플레이어에게만 `COMPLETE_QUEST`로 기록된다.

| ID | 표시 제목 (기획 제목) | 분류 | 조건 | 보상 |
|---|---|---|---|---|
| `first_collection` | First Steps in the Wild (생존의 첫걸음) | COLLECTION | COLLECT_ITEM, 전체, 1회 | 없음 |
| `jaywalking` (숨김) | The Price of Jaywalking (무단횡단의 대가) | COMBAT | PIGEON_TRAFFIC_KILL, 갱스터 비둘기 두 종류 중 하나를 차도로 밀어내 차량 충돌로 처치, 1회 | 없음 |
| `first_hunt` | First Hunt (첫 번째 사냥) | COMBAT | KILL_ENEMY, 전체, 1회 | berry ×2 |
| `safe_return` | Home Safe (무사 귀환) | EXPLORATION | COMPLETE_ADVENTURE, 전체, 1회 | 없음 |
| `first_upgrade` | A Growing Settlement (정착지의 발전) | SETTLEMENT | UPGRADE_FACILITY, 전체, 1회 | 없음 |
| `first_craft` | Nimble Paws (손재주 좋은 햄스터) | SETTLEMENT | CRAFT_ITEM, 전체, 1회 | 없음 |
| `first_discovery` | Little Explorer (작은 탐험가) | EXPLORATION | DISCOVER_POINT, 전체, 1회 | 없음 |
| `meet_the_resident` | A Friendly Face (주민과의 만남) | SETTLEMENT | TALK_TO_NPC, milo, 1회 | 없음 |
| `first_quest` | First Assignment (첫 번째 임무) | QUEST | COMPLETE_QUEST, 전체, 1회 | 없음 |
| `resource_collector` | Master Gatherer (수집의 달인) | COLLECTION | COLLECT_ITEM 누적 30 | 없음 |
| `expedition_survivor` | Stubborn Survivor (끈질긴 생존자) | SURVIVAL | SURVIVE_DURATION 누적 600초 | 없음 |
| `field_veteran` | Field Veteran (노련한 모험가) | COMBAT | sewer_beetle 5 · frog 2 · COMPLETE_ADVENTURE 3 | mushroom_stew ×1 |
| `emergency_escape` (숨김) | Homeward Bound (위기 탈출) | SPECIAL | USE_ITEM, return_seed, 1회 | 없음 |

기획안의 `forest_survivor`는 `expedition_survivor`로 확정했다. 생존시간은 모든 원정의 합이고 지역별로 나뉘지 않는다.
기존 플레이스루에서 12개를 달성하고, 횡단보도에서 비둘기를 차량에 치이게 해 처치하면 무단횡단의 대가를 달성한다. 보상이 있는 두 업적은 업적 일지에서 직접 받는다.
