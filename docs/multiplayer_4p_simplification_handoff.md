# 4인 멀티플레이 간소화 — 인수인계

브랜치 `feature/multiplayer-4p-simplification`(기준 `origin/master` `a2ccb63`). master 병합은 하지 않았다.
세 단계 모두 적용했고 단계마다 따로 되돌릴 수 있는 커밋이다.

| 단계 | 커밋 | 프로토콜 | 저장 |
|---|---|---|---|
| 1 씬당 엔티티 레지스트리 하나 | `c5b6813` | 변경 없음(21) | 변경 없음(v6) |
| 2 퀘스트·업적 기준선을 연결 단위로 | `cfeb6a5` | **22** | 변경 없음(v6) |
| 3 전송 비용 측정과 정지 transform 생략 | `c7847d0`, `f116de5`(몬스터 예제 binding 갱신) | 변경 없음(22) | 변경 없음(v6) |

기준 결과(`a2ccb63` export, Windows, Godot 4.7.2 `C:/Godot/Godot_v4.7.2-stable_win64_console.exe`):
`check_project.py` PASS — 콘텐츠 38, Sprite Pipeline, 전체 runner 8,921, 재시작 write 1 / read 25, 부팅.

## 1단계 — 씬당 엔티티 레지스트리 하나

- 월드 씬마다(호스트의 `ServerWorldRuntime` 도 자기 씬을 띄운다) `NetworkEntityRegistry` 가 하나라서, 레지스트리 인스턴스가 곧
  월드 경계다. 레지스트리는 엔티티 딕셔너리 하나와 ID 카운터 하나만 가진다.
- **제거:** `_entities_by_world`, `_next_entity_ids`(월드별), `DEFAULT_SCOPE`, `world_id`, `configure_world()`,
  `register_entity_in_world`, `register_remote_entity_in_world`, `unregister_entity_in_world`, `get_entity_in_world`,
  `has_entity_in_world`, `entity_count_in_world`. 호출자는 `DeathDropManager`(이제 일반 API)와 테스트뿐이었다.
  `EnemySpawnManager`·`LootSpawnManager` 의 `_registry.configure_world()` 호출도 없앴다. 매니저의 `world_id` 와 RPC 수신 검증은 그대로다.
- **추가로 막은 것:** 발급 ID 가 원격 등록으로 이미 차 있는 번호를 덮어쓰지 않는다. 전리품 ID 는 기존처럼 프로세스 전역 카운터로
  다시 쓰지 않는다.
- RPC 서명·전송 데이터·프로토콜·저장 형식 변경 없음.

## 2단계 — 퀘스트·업적 초기 동기화를 연결 단위로

- **이전:** 클라이언트는 월드를 바꿀 때마다 SYNCHRONIZING 으로 내려가고, 호스트는 peer 가 world-ready 가 될 때마다 공유 퀘스트와
  본인 퀘스트·업적 전체를 다시 보냈다. 그 사이 live 변경은 보내지 않았다(`_baselined_worlds` 의 world revision 일치 조건).
  세션 snapshot 은 접속 때만 적용되므로 mirror 는 원래 월드 이동에서 유지되고 있었다.
- **지금:** 연결·세션의 최초 world-ready 에서 기준선 한 번. 그 뒤 수신 자격은 연결과 세션에 묶인다(`_baselined_peers`: peer → 세션,
  peer 이탈과 호스트 세션 교체에서 비움). 같은 연결이 다른 월드를 로딩하는 동안 생긴 변경도 live 로 받는다. 재접속·호스트 교체·저장
  복원은 새 연결이라 새 기준선을 받는다. 클라이언트는 월드 이동에서 기준선을 건드리지 않는다(진행 중인 배치를 깨지 않는다).
- **요청은 월드에 묶인 그대로:** 클라이언트는 새 월드 로딩이 끝나기 전에는 퀘스트 요청을 보내지 않고, 월드를 떠나면 대기 요청을
  취소한다. 호스트는 월드가 바뀔 때마다 그 peer 의 승인된 대화를 지운다. intent 마다 world·revision·world-ready·접속·권위 액터 검증은 그대로.
- **제거된 상태·경로:** `_baselined_worlds`, 클라이언트 `_on_local_world_changed` 의 `_await_baseline()` 재진입, live 송신의
  `is_peer_world_ready` 조건, 공유 퀘스트 live 의 `all_ready_remote_peer_ids()` 순회.
- **프로토콜 22:** RPC 와 payload 는 v21 그대로지만, v21 클라이언트는 월드 이동마다 배치를 기다리다 실패하므로 세대를 섞지 않는다.
  버전 단언·Windows 빌드 manifest·session/roster/disconnect/export 계약·Monster Editor 계약을 22 로 올렸다.
  `tools/test_quest_v21_compat.py` 는 현재-현재 조합의 퀘스트 여정과, v21(`8c458c9`, `06bfb8e`)이 섞인 네 조합의 양방향
  handshake 거절을 확인한다. RPC 를 바꾸지 않았으므로 배포 EXE↔에디터 ENet 은 원격 CI 의 EXE 단계로 확인했다(아래).

## 3단계 — 측정과 조정

`tools/measure_multiplayer_traffic.py --players 4`(호스트+3 클라이언트, 숲, 단계별 5 s, 로컬 ENet). 호스트 송신은
`ENetConnection.HOST_TOTAL_SENT_DATA/PACKETS`, RPC 호출 수는 클라이언트가 받은 NetworkManager 신호 수다. 결과 JSON:
`D:/Godot_Project/ReturnToCage/validation/mp4-simplify-3/before-*.json`, `after-*.json`.

| 단계 | 변경 전 호스트 송신 | 변경 후 | 클라이언트 수신 RPC/s 전→후 | 이동 중 player transform/s 전→후 |
|---|---|---|---|---|
| idle | 96.5 KiB/s, 518 pkt/s | 56.3 KiB/s, 227 pkt/s | 511 → 220 | 0 → 0 |
| moving | 97.3–98.0 KiB/s | 72.8–73.1 KiB/s | 515–518 → 428 | 78.7 → 78.0–78.6 (생성), 수신 241 → 236–238 |
| combat | 102.8–103.2 KiB/s | 57.6–58.3 KiB/s | 593 → 288–290 | — |
| scope(1명 정착지) | 50.3 KiB/s | 22.9–23.1 KiB/s | 279–280 → 95 | — |

- **수신 범위:** scope 단계에서 정착지 클라이언트는 자기 transform 과 자기 스태미나만 받았고 숲 적·숲 플레이어 데이터는 0건이었다.
  준비 중 peer 는 `replication_ready_remote_peer_ids` 로 제외된다(기존 회귀가 확인).
- **recipient 목록:** 1회 약 20 µs, 측정 속도에서 한 코어의 약 0.4%. 의미 있는 비용이 아니라 재사용 캐시는 넣지 않았다.
- **정지 transform:** idle 에서 player transform 240/s 가 전부 반복이었고, 적은 36–55% 시간 정지해 있었다. `StationarySnapshotGate` 가
  20 Hz 슬롯을 유지하되 양자화된 내용(위치·속도 0.1, facing, 이동 mode 또는 적 상태·체력)과 수신자(`snapshot_audience`)가 그대로면
  슬롯을 건너뛰고 0.5 s 마다 다시 보낸다. 출발·정지·회전·mode·상태 변화와 새 수신자(늦은 합류, 호스트 표현)는 그 슬롯에 바로 나간다.
  유실된 마지막 정지는 0.5 s 안에 복구된다(`test_stationary_snapshot_gate`). wire 형식·프로토콜 변경 없음.

## 검증 결과

### 로컬 (Windows 11, 같은 D: worktree, 로컬 루프백 ENet)

| 검사 | 1단계 | 2단계 | 3단계 |
|---|---|---|---|
| 전체 runner / Project Check | runner 8,930 | Project Check PASS 8,930 | Project Check PASS 8,945 |
| local 2·3·4 | 4 PASS | 2·3·4 PASS | 2·3·4 PASS |
| quest GUI ENet 2·3·4 / `--host-change` 3 | — | PASS(왕복 기준선 1회·전환 중 live 업적·4인 race 1회 지급) | PASS |
| quest v21 compat(5조합) | — | 최초 FAIL: 기능은 다섯 조합 모두 통과, `gui:plain` v21 클라이언트가 마커 뒤 `0xC0000005` → 재실행 PASS | PASS |
| restart 2 valid·2 invalid·3 valid | — | 3 valid 최초 FAIL(클라이언트 B 마커 뒤 `0xC0000005`) → 재실행 PASS | PASS |
| authority 2·3 | 3 PASS | PASS | PASS |
| protocol mismatch 2 | — | PASS | 최초 FAIL(클라이언트 마커 뒤 `0xC0000005`) → 재실행 PASS |
| worlds 2·3, world runtime 2·3 | worlds 3, runtime 2·3 PASS | PASS | worlds 3 최초 FAIL(호스트 마커 뒤 `0xC0000005`) → 재실행 PASS |
| forest 2·3 | 3 최초 FAIL(마커 뒤 종료 timeout·`0xC0000005`) → 재실행 PASS | 2 최초 FAIL(같은 유형) → 재실행 PASS | PASS |
| roster 2·3 | — | PASS | PASS |
| disconnect | — | PASS | 최초 FAIL(D 마커 뒤 `0xC0000005`) → 재실행 PASS |
| session lifecycle headless | — | 최초 FAIL: `tools/test_session_recovery.py` 의 프로토콜 계약이 21 로 고정(수정) → PASS | PASS |
| session lifecycle rendered | — | — | FAIL(아래, `master` 와 동일) |
| 4인 측정 | — | — | 전후 각 2회 이상, 모든 프로세스 정상 종료 |

최초 실패 로그는 `validation/mp4-simplify-{1,2,3}/*-run1-first-failure.log` 에 보존했다. `0xC0000005` 는 모두 해당 프로세스가 성공
마커를 낸 뒤의 종료 단계였다([known_issues.md](known_issues.md) 의 KNOWN_ENGINE_CRASH). 마커 뒤 종료 timeout 은 TIMEOUT 으로 따로 셌다.

### 원격 CI

| run · attempt | SHA | Godot validation | 비고 |
|---|---|---|---|
| 49496047627 a1 | `c5b6813`(1단계) | success | |
| 49498550423 a1 | `cfeb6a5`(2단계) | success | 7개 job 모두 성공(EXE content·ENet, EXE lifecycle 포함) |
| 49498550423 a2 | `cfeb6a5`(2단계, 비교용 전체 재실행) | **failure** | windows-source restart: seed-client-B 가 `SEED COMPLETE` 뒤 `0xC0000005` |
| 49501415659 a1 | `c7847d0`(3단계) | **failure** | windows-source restart: seed-client-B 가 `SEED COMPLETE` 뒤 `0xC0000005`, 호스트 로그에 `Unable to send packet on channel 0, max channels: 0` |
| 49502281377 a1 | `f116de5`(최종) | **failure** | windows-source restart: seed-host 가 `SEED SAVED` 뒤 `0xC0000005`, 같은 호스트 ENet 오류 |
| 49502281377 a2 | `f116de5` | **failure** | windows-source restart(2인): seed-client-B 가 `SEED COMPLETE` 뒤 `0xC0000005` |
| 49502281377 a3 | `f116de5` | **failure** | restart 통과, quest GUI ENet host-change: peer 1 이 마커 뒤 `0xC0000005`(하네스가 KNOWN_ENGINE_CRASH 로 표시) |

모든 실패가 해당 프로세스의 성공 마커 뒤 종료 단계의 `0xC0000005` 다. 같은 시각 2단계 기준(`cfeb6a5`)도 재실행에서 같은 방식으로 실패했고,
로컬에서 같은 D: 위치의 `cfeb6a5`/`f116de5` export 로 restart 3인 valid 를 번갈아 8회씩 돌린 결과는 16회 모두 통과였다
(`validation/mp4-simplify-restart-compare/`). 3단계 코드는 클라이언트 쪽 실행 경로를 바꾸지 않는다(gate 는 호스트 송신만 건너뛴다).
따라서 이 실패들을 3단계의 회귀로 보지 않지만, 새로 생긴 windows-source job 이 CI 러너에서 엔진 종료 crash 로 자주 떨어지는 것은
사실이며 **최종 SHA `f116de5` 의 원격 전체 conclusion 은 failure** 로 남는다. 첫 시도와 재실행 로그는 위 폴더에 보존했다.

Python Monster Editor: `c5b6813`, `cfeb6a5`, `f116de5` 모두 `test_step3_s2.py` "an evidence image is larger than 1 MiB" 1건만 실패
(master `a2ccb63` 이 `[skip ci]` 로 넣은 `docs/quest_achievement_step6_1_screens/04`, `08`, `09` PNG, 1.08–1.94 MB. 이 브랜치는 그 파일을
건드리지 않았다). `c7847d0` 에서는 몬스터 예제의 소스 binding hash(`network_enemy_component.gd`)가 어긋나 계약 2건과 pytest 28건이
추가로 실패했고, `f116de5` 에서 `check_godot_contract.py --refresh-bindings`(값 검사 205건 통과 후 hash 두 줄만 갱신)로 해결했다.
로컬에는 pytest 가 없어 Monster Editor pytest 는 원격으로만 확인했다.

### 외부 네트워크

**실행하지 않았다.** 모든 ENet 검증은 한 PC 의 루프백(127.0.0.1, IPv6 자동 확인 포함)과 GitHub Actions 러너 안의 프로세스 분리였다.
실제 인터넷·LAN 지연·손실, NAT 는 검증 범위 밖이다. 3단계의 heartbeat 복구는 단위 테스트로 유실을 모사했다.

## 알려진 문제(이번 변경과 무관, 기준선에서 재현)

- **rendered session lifecycle:** `master` export(`a2ccb63`)에서도 같은 단계(A `field_gear_craft`)에서 실패한다. 인벤토리 슬롯이
  EquipmentWindow 의 Stats 패널에 가려 synthetic pointer 가 닿지 않는다(`FIXTURE_FAIL`). 원격 CI 의 rendered lifecycle 은 통과한다.
- **Monster Editor CI:** 위 evidence PNG 크기.

## master 통합 (2026-12-19)

`integration/master-update-20261219` 에서 master `a2ccb63` 위에 순서대로 병합했다:
`fix/docs-evidence-png-size`(STEP 6.1 증거 PNG), `fix/lifecycle-craft-under-item-window`(rendered lifecycle 의 HUD 클릭),
`feature/quest-achievement-step6-production-content`(STEP 6.2), 이 브랜치.

- **충돌:** `tools/test_quest_v21_compat.py` 하나. STEP 6.2 의 `--content`(같은 프로토콜, 다른 콘텐츠)는 STEP 6.1 과 비교했는데,
  STEP 6.1 은 v21 이라 이제 handshake 에서 거절된다. 상대를 STEP 6.2 콘텐츠 이전의 마지막 v22 빌드 `73df441` 로 바꿨다.
- **STEP 6.2 증거 PNG:** 세 장(02, 09, 11)이 docs 1 MiB 제한을 넘어 RGB 256색 팔레트(dithering 없음)로 다시 저장했다.
- **로컬 검증:** Monster Editor 계약 PASS(205), `check_project.py` PASS(콘텐츠 55, 9,195 assertions). ENet 순차 실행
  27개 하네스와 4인 측정 모두 최종 PASS. 최초 실패는 2건이며 둘 다 성공 마커 뒤 종료 단계 `0xC0000005` 였다
  (local 2인 client-1, v21 compat 의 `gui:structured` 클라이언트). 재실행 PASS. 처음으로 rendered session lifecycle 도 PASS.
- **측정(통합 후, 같은 조건):** idle 55.9, moving 73.5, combat 58.6, scope 23.1 KiB/s — 3단계 결과와 같다.
- 로그: `D:/Godot_Project/ReturnToCage/validation/integration-20261219/`.
