# STEP 3-3 결과 — 도전과제 도메인 모델: 상태, 집계·평가, 보상 거래

작성 2026-12-05 KST. 지시문: [step3-3_achievement_domain_model.md](step3-3_achievement_domain_model.md).

## 1. 기준

| 항목 | 값 |
|---|---|
| 시작 | `56059a3` (3-2, 원격 Godot CI success 확인) |
| 코드 커밋 | `40a299e` AchievementState·v5 차단 → `c8f6e7b` AchievementSystem → `b6c546e` 테스트 |
| 저장 / 통신 | Save v5, Protocol v20 (변경 없음) |
| 운영 연결 | 없음. GameSession·boot 씬은 AchievementSystem 을 만들지 않는다 |

## 2. AchievementState (`core/models/session/achievement_state.gd`)

- **소유**: 영속 `player_id` 하나. `PersonalProgressionState.achievements` 가 최종 소유자이며 운영 경로에서는 null 로 남는다.
  peer_id·entity·actor instance·연결 번호는 키로 쓰지 않는다.
- **stats**: 키 `"<type>:<target>"`(3-1 의 `AchievementConditionDefinition.make_key`). 전체 대상 합계는 별도 버킷
  `"<type>:*"` 에 저장하고, 대상별 합계와 **같은 `record_event()` 호출에서만** 올린다 — 조회 시 합산하는 방식 대신 이 방식을 택한
  이유는 조건 평가가 키 하나를 읽으면 되고, 두 값을 바꾸는 경로가 하나뿐이라 불일치가 생길 수 없기 때문이다.
- **상한**: 2,147,483,647 에서 포화. 더하기 전에 남은 여유로 계산한다. 값·사실 모두 변화가 없으면 false 를 반환하고 revision 을
  올리지 않는다.
- **seen**: 같은 키 모양의 사실 집합("이 종류·대상의 승인된 사건이 한 번이라도 있었다"). amount 와 무관하고 한 번 들어가면
  변하지 않는다. 누적 통계와 달리 EVENT_OCCURRED 조건만 읽는다. 개별 GameplayEvent 이력은 저장하지 않는다.
- **unlocked**: `achievement_id → Unlock{unlocked_at_utc, reward_status(NONE/PENDING/CLAIMED), cause(LIVE_EVENT/REEVALUATION)}`.
  최초 기록만 남고, 통계 변화·정의 삭제·보상 실패로 취소되지 않는다.
- **revision**: 실제 변경마다 1 증가(STEP 5 복제용).
- **v5 경계**: 비어 있지 않은 기록이 하나라도 있으면 `SaveManager.can_save()` 가
  `Achievement records cannot be saved in format v5: <player>` 로 거절, 두 export 는 빈 값,
  `personal_to_save_dict()` 는 `push_error` 후 빈 값(`ProgressionState.has_v5_export_blockers()`). 빈 기록은 막지 않는다.

## 3. AchievementSystem (`core/services/achievement_system.gd`)

- QuestSystem 을 참조하지 않는다. 승인된 사건은 퀘스트가 없거나, 무관하거나, 완료·포화되었거나, 해당 통계를 읽는 업적이 아직
  정의되지 않았어도 기여자의 통계로 집계된다(시나리오 5: 퀘스트 없이 7처치 → 이후 3처치로 10처치 업적).
- 기여자가 없는 사건(환경 사망, ownerless 공유 사실)과 개인 진행이 없는 player_id 는 개인 기록을 만들지 않는다.
- **인덱스**: 조건의 stat key → 업적 목록. 같은 업적이 한 키에 조건 두 개를 가져도 한 번만 등록된다. 사건은 자기 키와 그 종류의
  전체 대상 키에 걸린 업적만 평가한다(`Changes.candidates_checked` 로 측정). `rebuild_index()` 로 콘텐츠 변경을 반영한다.
- **평가**: 모든 조건 AND. STAT_THRESHOLD 는 통계 ≥ threshold, EVENT_OCCURRED 는 사실 존재. 소유자별 1회, 동시에 만족한
  여러 업적은 각각 달성, 플레이어별 독립(시나리오 6, 7).
- **재평가**(시나리오 10): `reevaluate_owner()` 가 저장된 통계로 아직 달성하지 않은 업적을 평가하고 cause=REEVALUATION 으로
  기록한다. 기존 달성은 반복하지 않고 아무것도 지급하지 않는다. 보상이 있으면 PENDING 으로 두어 수동 수령을 기다린다
  (재평가 달성에도 보상을 줄지는 제품 정책으로 남긴다 — 현재는 "수령 가능" 으로 둠).
- **단계 분리**: `apply_gameplay_event()` 는 canonical 상태만 바꾸고 신호를 내지 않는다. `publish_changes()` 가
  `achievement_unlocked`/`achievement_state_changed` 를 낸다 — 3-4 에서 dispatch 의 APPLYING / PUBLISHING 에 각각 연결한다.
- **숨김**: 도메인 평가는 동일. `presentation_for()` 가 미달성 숨김 업적의 제목·설명·조건을 비운 표시 값을 돌려준다(STEP 6 저널용).
  설치된 Resource 는 비밀로 취급하지 않는다.

## 4. 보상 거래

- 달성은 자동, 수령은 수동. 보상 없음 → NONE, 있음 → PENDING, 성공 → CLAIMED.
- `claim_reward(owner, achievement_id, requester)`: requester 가 owner 가 아니면 거절. 미달성·보상 없음·이미 수령·진행 중
  거절. 지급처는 owner 의 `PlayerState.inventory`(개인 일반 가방)뿐이다 — 다른 가방, 공용 창고, 보호칸, 미확보 전리품, 필드 드롭,
  pending loot 로 가지 않는다.
- `begin_update` → `exchange` → 성공이면 `end_update` **전에** CLAIMED 확정 → `end_update`. 가방 관찰자는 아이템과 CLAIMED 를
  함께 보고, 그 신호 안의 재요청은 "already claimed" 로 거절된다. 공간 부족이면 PENDING 유지·잠금 해제(시나리오 8).
- 지급은 GameplayEvent 를 만들지 않는다(구독자 0건, 퀘스트·업적 통계 불변을 테스트로 확인).

## 5. 테스트

| 파일 | 범위 |
|---|---|
| `tests/unit/test_achievement_state.gd` | 대상·전체 버킷 동시 증가, 사실, 무시 입력, 포화·overflow 방지·무변경 revision, 최대 단일 amount, unlock 1회·최초 시각·cause, 수령 잠금, 영구 달성 |
| `tests/unit/test_achievement_system.gd` | 시나리오 5·6·7·10, 동시 달성, 환경 사망·미지 플레이어 무시, 인덱스 중복 제거와 후보 수, 숨김 표시, 운영 세션의 기록 부재와 v5 차단 |
| `tests/unit/test_achievement_reward.gd` | 시나리오 8, 미달성·보상 없음·타인 요청 거절, 동기 관찰·재진입, 지급 1회·수량, 지급처, 지급으로 인한 사건 없음 |

`QuestDomainHarness` 에 고정 clock 을 가진 AchievementSystem 을 추가했다. 기본 `run_all()` 등록, 집중 실행 `--achievement-only`.

## 6. 검증 결과

로그: `D:/Godot_Project/ReturnToCage/validation/quest-step3-3/summary.txt` (대상 `b6c546e`). 공식
`4.7.2.stable.official.ed1daf0bf`, Windows 11, 하네스 순차 실행. 모든 항목 최초 실행에서 exit 0.

| 검증 | 결과 |
|---|---|
| Content validation | PASS, 37 resources (production 업적 없음) |
| 전체 Project Check | PASS, Test Runner **7,684** assertions (3-2 의 7,608 + 신규 76), restart 1/25 |
| `--achievement-only` / `--quest-domain-only` / `--quest-content-only` | 76 / 150 / 204 |
| `--quest-events-only` / `--event-transactions-only` / `--quest-journey-only` | 30 / 32 / 68 (이전과 동일) |
| Python `tools/tests` | 62 tests OK |
| ENet local 2·3·4, world_runtime 2·3, forest 2·3, authority 2, worlds 2·3, restart 2 valid·2 invalid·3 valid | PASS |

개발 중 메모: 저장 경계 조건을 고칠 때 Bash heredoc 안의 파이썬 문자열이 `\n` 을 줄바꿈이 아닌 글자로 남겨
`game_session.gd` 두 줄이 깨졌다(이 저장소 세션의 알려진 셸 특성). 컴파일 전에 발견해 Edit 도구로 고쳤고, 조건은
`ProgressionState.has_v5_export_blockers()` 하나로 묶었다.

### 6.1 원격 CI와 authority 3인 간헐 실패

[47484174086](https://github.com/wolfy03/ReturnToCage/actions/runs/47484174086) Godot validation(`a198716`) attempt 1 은 Linux
`headless` job 에서 실패했다: `test_multiplayer_authority.py --players 3` 의 host 가
`WORLD RUNTIME PROBE FAIL: server channel completion did not consume exactly once`(귀환 씨앗 채널 완료 단계 `COMPLETE_ITEM`),
클라이언트가 `client world transition did not become ready: COMPLETE_ITEM`. 이후 Windows job 은 skip.

- **검증 공백**: 3-1 이후 로컬 검증 스크립트가 authority 를 2인만 돌리고 있었다(3-0 은 2·3인 모두). 이 실패는 그래서 로컬에서
  먼저 잡히지 않았다. 3-4 지시문의 게이트에 authority 2·3인을 명시했다.
- **로컬 재현과 비교** (같은 PC, 순차, 로그 `validation/quest-step3-3/`, `bisect/`):

  | 대상 | 결과 |
  |---|---|
  | 현재 HEAD `a198716`, 재부팅 직후 첫 묶음 | 15회 중 3회 실패 — 같은 채널 완료 실패 2회(run1, run8), host 가 성공 marker 전에 `0xC0000005` 1회(run11, UNKNOWN_NATIVE_CRASH) |
  | 통합 기준선 master `5a200d7` | 20회 모두 통과 |
  | 3-2 끝 `56059a3` | 15회 모두 통과 |
  | 현재 HEAD `a198716`, 같은 조건 재측정 | 15회 모두 통과 |

- **코드 경로**: 귀환 완료(`complete_return_item` → `finish_player_adventure`)는 3-3 이 바꾼 코드(도전과제 기록, v5 차단 조건)를
  지나지 않는다. HUD 가 `can_save()` 를 주기적으로 읽는 것이 유일한 접점이며 비용은 작은 사전 순회뿐이다.
- **판단**: 실패가 재부팅 직후 첫 측정 묶음에만 몰렸고 같은 조건의 재측정에서 재현되지 않았다. 부하에 민감한 간헐 실패로 보이나
  **원인은 확정하지 못했다** — 3-3 의 회귀라는 증거도, 아니라는 증명도 없다. 해결로 기록하지 않고 미확정 이슈로 남긴다.
  probe 는 0.6 초 채널을 물리 tick 으로 진행시키므로 프레임 지연에 민감한 구조다(`multiplayer_authority_probe.gd:136-141`).
- 실패한 job 만 같은 SHA 로 1회 재실행: attempt 2 는 7 job(headless, windows-build, windows-editor-e2e,
  windows-exe-content-enet, windows-exe-lifecycle-headless/rendered, windows-demo) 모두 **success**. attempt 1 실패는 보존한다.

판정: **PASS_WITH_KNOWN_ENGINE_ISSUES** — 기능 검증은 모두 통과. authority 3인 간헐 실패(원인 미확정)와 host
UNKNOWN_NATIVE_CRASH 1회를 미해결 관측으로 남긴다. 3-4 에서 authority 3인을 매 게이트에 포함해 계속 관찰한다.

## 7. 3-4 로 넘길 것

- dispatch 연결: 현재 `register_state_consumer` 는 Callable 하나만 받는다. AchievementSystem 은 apply/publish 두 단계를 가지므로
  3-4 지시문대로 게시 Callable 을 함께 등록하는 최소 확장이 필요하다.
- COMPLETE_QUEST / DEFEAT_BOSS 파생 사실은 아직 만들지 않는다(3-4).
- 재평가 달성의 보상 정책, hidden 업적 개수 표시 방식은 제품 결정으로 남는다.
