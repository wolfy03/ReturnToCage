# 숲 채집 지점

숲길에서 반짝이는 껍질, 조약돌, 열매 덤불, 이끼 옆에 서서 E를 누른다. 모험 중 획득한 다른 자원과 마찬가지로 귀환 전까지는 미확보 전리품이다. 채집한 자리는 해당 모험에서 다시 채집할 수 없다. 껍질을 벗겨도 참나무는 남는다.

### 마을로 가는 숲길

| 아이템 ID | 수량 | 지점 이름 |
| --- | --- | --- |
| `berry` | 2개, 4곳 × 1개 | BerryBush, OverlookBerries, CanopyBerry, OrchardBerry, HedgerowBerry |
| `moss_fiber` | 2개, 2곳 × 1개 | MossPatch, FernMoss, BrookMoss |
| `tree_bark` | 4곳 × 2개, 2곳 × 1개 | TrailOak, HollowOak, RootOak, EastOak, FernOak, CanopyOak |
| `clean_pebble` | 4곳 × 2개, 1개 | WestPebbles, BankPebbles, LogPebbles, EastPebbles, BrookStones |

### 산딸기 숲에서 갈라지는 오솔길

오솔길에는 채집 지점이 12곳 있다. 모두 한 번에 한 개씩 얻는다.

| 지역 | 채집 위치 | 몬스터 |
|---|---|---|
| 단풍 굽이 | 서쪽 참나무의 나무껍질, 가운데 높은 발판의 야생 베리, 동쪽 길가의 이끼 섬유 | 딱정벌레, 밤에는 황혼박쥐 추가 |
| 버들개울 | 개울의 조약돌, 통나무 위의 이끼 섬유, 동쪽 둑의 야생 베리 | 개구리, 밤에는 황혼박쥐 추가 |
| 거대한 참나무 | 4·12·20번째 발판의 이끼 섬유, 8·16·24번째 발판의 야생 베리 | 6·11·18·23번째 발판에 참나무 애벌레 한 마리씩 |

참나무의 넓은 발판은 깊이 20px, 채집 지점은 깊이 -10px이다. 기본 깊이에서 착지하면 앞뒤로 움직이지 않고 **E**로 채집할 수 있다.
위치를 옮길 때는 해당 지점이 발판의 X 범위와 `FieldPlatform.supports_depth()` 범위 안에 있는지 확인한다.

## 배치와 확장

1. Godot에서 해당 숲의 `world/adventure/<지역 ID>.tscn`을 열고 `GatherPoints`의 자식 마커를 복제한다. 나무껍질, 열매, 이끼 섬유는 지면에서 30px, 조약돌은 20px 위에 마커 중심을 둔다. 배경의 패럴랙스와 별개로 마커가 이동하면 나무와 채집 위치가 함께 이동한다.
2. 기존 채집 지점 및 탈출구와 겹치지 않는 `interaction_id`를 정하고 `item_id`, `amount`를 지정한다. 반전은 마커의 X 스케일 부호로 조절한다. 실행 중에만 그림을 붙이므로 Godot 편집 화면에서는 마커로 위치를 확인한다. Python 맵 에디터에서는 같은 PNG에 마커의 배율과 반전, 반짝임을 적용한 모습을 확인할 수 있다.
3. 새 자원은 `data/content/items`에 ItemDefinition을 추가하고 `localization/translations.csv`에 이름과 설명을 등록한다. 지역의 주요 자원이라면 `major_resource_ids`도 갱신한다.
4. `world/adventure/gather/tree_bark.tscn`을 예로 삼아 그림 전용 장면을 만든다. 루트 바로 아래 `Harvest` Sprite2D와 그 자식은 채집 시 사라진다. 나무처럼 계속 보여야 하는 요소는 `Harvest`의 형제로 둔다. 별도 충돌체나 보상 스크립트는 필요 없다.
5. `GatherPoints`의 `scenes_by_item`에 아이템 ID와 장면 경로를 연결한다. 등록하지 않은 자원은 원래 표시를 사용한다. 다른 지역은 같은 그룹에 `gather_visuals.gd`를 연결해 선택적으로 적용할 수 있다.

## 검증

테스트 전용 APPDATA로 `godot --headless --path . res://tests/editor/forest_gather_probe.tscn`을 실행한다. 테스트는 첫 숲과 오솔길 세 곳에서 햄스터를 각 지점 옆에 놓고 E키를 입력해 한국어 안내, 소진, 수량과 중복 방지를 검사한다. 렌더링 창에서 실행할 때 `-- --screenshots <기존 폴더>`를 붙이면 채집 전후 화면을 저장한다. 콘텐츠 수나 배치량을 바꾸면 전체 테스트에서 검사하는 고정 수량도 함께 확인한다.

## 임시 스프라이트

이 프로젝트용으로 OpenAI 이미지 생성 도구로 만든 투명 아틀라스를 Godot 4.8에서 분리하고 축소한 PNG다. 별도 외부 에셋은 사용하지 않았다. 숲 배경의 녹색과 갈색 계열을 참고했고, 청회색 조약돌과 밝은 속껍질로 채집 대상을 구분한다. 아래 경로는 `assets/decorations/forest/gather/` 기준이다.

| 파일 | 픽셀 | 용도 |
| --- | --- | --- |
| oak.png, oak_2.png, oak_3.png, oak_4.png | 144 × 188 | 채집 마커의 X 좌표를 540px씩 나눠 기본·덩굴·버섯·단풍 순으로 반복 |
| loose_bark.png | 23 × 44 | 밑동의 들뜬 껍질 및 아이템 아이콘 |
| pebble_pile.png | 56 × 20 | 지면의 조약돌 무더기 |
| berry_bush.png | 68 × 38 | 붉은 야생 베리가 달린 덤불 |
| moss_fiber.png | 64 × 32 | 포자줄기가 돋은 이끼 섬유 |
