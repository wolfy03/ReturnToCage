# 3D 공원

작은 동물이 되어 사람 크기의 공원을 탐험하는 3인칭 3D 게임이다. 탐험·수집·건축 중심의 흐름은 *Squirreled Away*에서
착안했고 캐릭터, 모델, 의뢰, 지도는 이 프로젝트에서 새로 만들었다. 주인공은 기존 게임의 햄스터다.

## 조작

| 입력 | 동작 |
|---|---|
| W A S D | 카메라 기준 이동 |
| 마우스 / 휠 | 시점 회전 / 거리 조절 |
| Shift | 달리기 (기력 소모) |
| 왼쪽 클릭 또는 J | 공격. 이어 누르면 연속 공격 |
| 오른쪽 클릭 또는 Ctrl | 구르기 (기력 20, 처음 0.27초 무적) |
| 1 / 2 / 3 | 나뭇가지 검 / 고철 창 / 조약돌 새총 |
| Q | 산딸기 먹기 (체력 25) |
| Space | 점프. 글라이더가 있으면 공중에서 길게 눌러 활공 |
| 나무나 가로등으로 달려가기 | 붙잡고 오르기. W/S/A/D로 이동, Space로 뛰어내리기 |
| E | 채집, 대화 |
| I 또는 Tab | 도구 제작 |
| B | 건축 시작·끝내기 |
| 건축 중 | 클릭 설치, 휠 또는 1~8 선택, R 회전, X 철거(재료 전부 반환), 우클릭 끝내기 |
| Esc | 창 닫기, 일시정지 |

Space, Shift, E, I, J, Q는 설정에서 바꾼 키를 따른다. B, R, X, Ctrl은 아직 설정 화면에서 바꿀 수 없다.

## 진행

개암이의 첫 의뢰에서 나무껍질을 모으고, 도끼·곡괭이·글라이더를 만들고, 집을 짓는다. 의뢰는 11개(전투 의뢰 3개 포함)이며 집짓기 의뢰의 마지막은
케이지로 돌아가는 대신 자기 집을 완성하는 이야기다. 황금 도토리 24개가 굵은 가지 등에 숨어 있고 3개마다 최대 기력이 12 늘어난다.
허기는 없고 떨어져도 다치지 않는다.

## 전투

적은 여섯 종류, 26마리다. 이름·체력·공격력은 기존 `EnemyDefinition`을 읽고, 행동과 전리품은 `ParkRules.FOES`에 있다.
모든 적은 붉게 번쩍이는 예고(0.5초 이상) 뒤에 공격한다. 쓰러지면 전리품이 가방에 들어오고 3분 뒤 다시 나타난다.

| 적 | 공격 |
|---|---|
| 시궁쥐, 애벌레 | 가까이서 물기 |
| 딱정벌레 | 곧게 돌진 |
| 개구리 | 뛰어 덮치기 |
| 동굴 거미 | 2.5초 동안 느려지게 하는 거미줄 |
| 비둘기 | 공중에서 급강하 |

공격은 선딜·유효·후딜로 나뉘고 유효 구간이 시작될 때만 맞는다. 한 번 휘둘러 같은 적을 두 번 때리지 않는다. 후딜은 다음 연속 공격이나
구르기로 끊을 수 있고, 조금 일찍 누른 입력은 0.25초 동안 한 개만 기억한다. 창과 새총은 제작 후 쓸 수 있으며 새총은 탄약이 들지 않는다.
8초 동안 싸우지 않으면 체력이 천천히 돌아온다. 체력이 0이 되면 기절했다가 3초 뒤 가장 가까운 침대(없으면 케이지 앞)에서
깨어나며 잃는 것은 없다.

## 함께 하기

최대 네 명이 한 공원에서 논다. 제목의 **함께 하기**에서 **내 공원 열기**(저장이 있으면 이어서)를 누르거나, 놀던 중 일시정지 메뉴에서
**이 공원에 친구 초대하기**를 누른다. 친구는 화면에 나온 주소를 입력한다. UDP 7790번 포트를 쓰므로 인터넷으로 연결하려면
방을 연 쪽의 방화벽과 공유기에서 이 포트를 열어야 한다. Steam 초대는 3D 공원에 연결되어 있지 않다.

- 가방, 도구, 의뢰, 도토리, 집은 모두가 함께 쓴다. 저장은 방을 연 사람의 파일에만 된다.
- 호스트가 이동·전투·채집·건축을 모두 판정한다. 손님은 명령(방향, 점프, 공격 등)과 요청만 보낸다.
- 손님의 화면은 자기 이동을 먼저 보여 주고 호스트 결과로 바로잡는다. 명령 묶음은 최근 네 개를 겹쳐 보내 패킷 손실을 견딘다.
- 함께 하는 동안 메뉴를 열어도 공원은 멈추지 않는다. 방을 연 사람이 나가면 모두 제목으로 돌아간다.
- 버전이나 공원 배치가 다르면 입장을 거절한다.

`ParkNet`은 `ParkApp` 아래에 자기만의 `SceneMultiplayer`를 두므로 2.5D 게임의 `NetworkManager`, 프로토콜 버전, 세션과 섞이지 않는다.

## 구조

| 파일 | 책임 |
|---|---|
| `park_app` | 메인 씬. 제목·일시정지 메뉴, 저장 시점, 2.5D 게임 열기 |
| `park_state` | 진행 상태와 그것을 바꾸는 모든 명령 (`CommandResult` 반환) |
| `park_rules` | 채집·도구·건축·의뢰의 정적 표 |
| `park_layout` | 지면 높이와 배치. 순수 데이터이며 항상 같은 결과 |
| `park_world` | 배치와 상태로 씬을 만들고 상호작용 대상을 찾음, 낮과 밤 |
| `park_ground` | 지형 메시와 충돌, 연못, 풀과 꽃 |
| `park_hero`, `park_camera` | 물리 이동과 궤도 카메라 |
| `park_command`, `park_fight` | 한 틱의 입력, 공격·구르기·피격의 시간 규칙. 노드가 아닌 순수 모델 |
| `park_wilds`, `park_foe`, `park_shot` | 적의 행동, 투사체, 명중 판정, 기절과 회복. 판정은 호스트만 한다 |
| `park_net` | 입장, 명령과 상태 복제, 손님의 요청 |
| `park_hero_rig`, `park_foe_rig`, `park_marks` | 주인공 클립 재생, 적의 관절 표현, 피해 숫자와 이름표 |
| `park_rig` | 동물 친구와 시궁쥐 관절 모델의 절차적 애니메이션. 이동을 결정하지 않음 |
| `park_world.execute` | 채집·대화·제작·건축·먹기 요청을 거리와 규칙으로 검증해 실행하는 유일한 입구 |
| `park_builder` | 조준, 격자 맞춤, 미리보기 |
| `park_hud`, `park_save`, `park_art` | 화면, 파일 입출력, 모델 로딩 |

헤드리스에서는 모델, 풀, 하늘, 소리를 만들지 않고 충돌과 규칙만 동작한다.
아이템은 기존 `tree_bark`, `clean_pebble`, `moss_fiber`, `berry`, `rusty_scrap` 정의를 그대로 쓴다.

## 모델 다시 만들기

모델은 Blender 5.3 스크립트로 생성하며 색은 정점 색이다. 스크립트를 고친 뒤 실행하고 `.glb`와 `.import`를 함께 커밋한다.

```powershell
& "C:\Program Files\Blender Foundation\Blender 5.3\blender.exe" -b --factory-startup -P tools/art3d/build_models.py -- characters
```

끝의 이름은 `characters`, `trees`, `nature`, `furniture`, `building`, `gear` 중에서 고르고, 생략하면 전부 만든다.

주인공은 `assets/characters/hamster`의 원화를 옆모습 기준으로 삼아 따로 만든다. 원화가 옆모습뿐이라 앞·뒤 모습은 추정이다.
주황 털과 검은 띠 털 두 벌이 있고, 세 번째와 네 번째 플레이어는 같은 털에 목도리를 두른다.
`build_hamster.py -- forms`가 형태, 이어서 텍스처 굽기와 `merge_hamster_maps.py`가 털 텍스처, `build_hamster.py -- finish`가
털 다발·뼈대·동작 20개와 `hero.glb`를 만든다. 적은 `build_foes.py`가 만든다. 중간 파일은 Git에서 제외된 `build/hamster/`에 남는다.
텍스처 굽기에는 이 저장소에 없는 recapture 프로젝트의 `image-to-3d` 스킬 `bake_maps.py`를 쓴다. `master.blend`에서
`normal,ao,basecolor`(표본 16), `master_banded.blend`에서 `basecolor`를 아래 인자로 구워 `<폴더>/orange`와 `<폴더>/banded`에 둔 뒤 합친다.
형태를 바꾸지 않고 동작만 고칠 때는 `finish`만 다시 실행하면 된다.

```sh
blender -b --factory-startup -P <스킬>/bake_maps.py -- --blend build/hamster/master.blend --match-by-name --res 2048 \
  --only CH_Hamster_Body_LOD0,CH_Hamster_TailPuff_LOD0,CH_Hamster_ArmL_LOD0,CH_Hamster_ArmR_LOD0,CH_Hamster_EarL_LOD0,CH_Hamster_EarR_LOD0,CH_Hamster_LegL_LOD0,CH_Hamster_LegR_LOD0 \
  --maps normal,ao,basecolor --out <폴더>/orange --extrusion .02 --ray-dist .05 --margin 0 --samples 16
python tools/art3d/merge_hamster_maps.py <폴더>
```

## 저장

`user://park3d_save.json` (버전 2. 전투가 없던 버전 1도 읽는다). 새 의뢰 진행이나 건축 직후, 1분마다, 제목으로 나가거나 창을 닫을 때 저장한다.
직전 저장은 `.bak`으로 남으며 최신 파일이 손상되면 이것을 읽는다. 값이 하나라도 규칙을 벗어나면 고치지 않고 거절한다.
2.5D 게임의 저장과는 서로 읽지 않는다.

## 검증

- `tests/unit/test_park3d.gd`: 채집, 제작, 건축, 의뢰 11개 전체 진행, 전투 시간 규칙, 명령 검증, 손님 상태 복제, 저장 왕복, 손상된 저장 거절, 번역 키.
- `res://tests/park3d_smoke.tscn`: 실제 입력으로 걷기, 달리기, 점프, 채집, 대화, 등반, 활공, 수영, 건축, 무기 세 가지, 구르기, 적의 공격, 기절, 저장 후 이어하기를 확인한다.
  `--headless`로도 실행된다. 격리된 사용자 경로에서 실행하고, 화면을 남기려면 폴더를 지정한다.

```powershell
& $Godot --path . res://tests/park3d_smoke.tscn -- "--shots=$env:TEMP"
```

- `tools/test_park3d_multiplayer.py`: 별도 프로세스의 실제 ENet으로 입장, 이동 예측(명령 패킷 20% 유실), 전투, 채집·제작·건축,
  거짓 요청 거절, 기절, 중간 입장, 정원 초과, 퇴장과 호스트 종료를 확인한다. 한 컴퓨터 안의 검증이며 실제 인터넷 지연은 재현하지 않는다.

```powershell
python tools/test_park3d_multiplayer.py --godot $Godot --players 4
```

## 아직 없는 것

- 3D 공원의 Steam 초대, 채팅, 끊긴 자리로 재접속(다시 들어오면 새 손님이다).
- 게임패드 시점 조작과 버튼 배치.
