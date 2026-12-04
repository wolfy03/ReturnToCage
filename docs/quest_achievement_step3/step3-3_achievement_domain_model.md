# STEP 3-3 — 도전과제 도메인 모델: 상태, 집계·평가, 보상 거래

공통 규칙은 [README.md](README.md). 선행 조건: 3-1 완료. 3-2 와는 독립이지만 동시에 진행하지 않는다.

## 목표

QuestSystem 과 독립된 개인 도전과제 상태·서비스를 **메모리 모델로만** 구현한다. 운영 세션에 연결하지
않고(boot·GameSession 자동 생성 금지), 영속화·복제도 하지 않는다.

## 1. AchievementState (원본 TASK H)

경로 권장: `core/models/session/achievement_state.gd` (RefCounted).

- 소유: 저장 세계의 영속 `player_id` 하나. peer_id·entity ID·actor instance ID·연결 번호를 키로 쓰지 않는다.
- 최종 소유 관계 설계: `PersonalProgressionState` 가 `achievements: AchievementState` 를 갖는 형태를
  목표로 한다. 단 이번 단계에서는 필드를 추가하더라도 **운영 경로에서 생성·저장하지 않는다**(테스트가
  직접 구성). 필드를 추가한다면 `personal_to_save_dict()` 가 비어 있지 않은 업적 상태를 만나면 실패하도록
  3-2 의 fail-closed 규칙과 같은 방식으로 막는다.
- `stats`: 키 = (event_type, target_id) → 비음수 int. 전체 대상 합계는 별도 저장 경로를 두지 않고
  같은 갱신 함수 안에서 (event_type, ALL) 키를 함께 증가시키거나 조회 시 합산한다 — 한 가지로 정하고
  개별/전체가 어긋날 수 있는 독립 수정 경로를 만들지 않는다. 정한 방식과 이유를 보고한다.
- 상한 2,147,483,647 포화. 덧셈 전에 남은 여유로 계산해 overflow 를 만들지 않는다. 포화로 값 변화가
  없으면 변경 없음으로 반환한다(signal·revision 없음).
- `seen`: (event_type, target_id) 집합. 단발 조건의 "발생 사실" 만 기록하며 GameplayEvent 이력을 저장하지
  않는다. 누적 통계와의 의미 차이(예: amount 와 무관, 최초 1회)를 문서화한다.
- `unlocked[achievement_id] = {unlocked_at_utc, reward_status(NONE/PENDING/CLAIMED)}`. 최초 시각 유지,
  자동 취소 없음. 시각은 주입 가능한 clock Callable 로 얻어 테스트가 고정값을 쓸 수 있게 한다.
- 변경 신호는 상태 객체가 직접 외부로 내보내지 않거나, 내보내더라도 3-4 의 게시 단계에서만 호출되도록
  설계한다(APPLYING 중 외부 signal 금지 계약).

## 2. AchievementSystem (원본 TASK I)

경로 권장: `core/services/achievement_system.gd` (RefCounted).

- 생성자 주입: registry(overlay 가능), owner → AchievementState resolver, clock, 보상 가방 resolver.
- `apply_gameplay_event(event) -> AchievementChanges`: owner 조회 → stats/seen 갱신 → 관련 정의만 평가 →
  미달성→달성 전이 → 변경 목록 반환. 외부 signal 없음(게시는 3-4).
- `publish_changes(changes)`: 게시 단계에서 호출될 함수. 3-4 에서 dispatch 에 연결한다.
- 항상 집계: 수락 퀘스트 없음, 무관한 퀘스트, 완료·포화된 퀘스트, 관련 업적 미정의 — 모두 정상 집계.
  퀘스트 상태를 승인 조건으로 쓰지 않는다.
- owner 없는 사건(ownerless)은 개인 통계를 만들지 않는다.
- 인덱스: (event_type, target_id) 와 (event_type, ALL) → 정의 목록. registry 변경 시 재구성 함수 제공,
  중복 조건 제거. 매 사건 전체 정의×전체 플레이어 순회 금지.
- 자동 달성: 모든 조건 AND. 소유자별 1회, 기존 시각 불변, 동시 충족 복수 업적 각각 달성, 플레이어 독립.
- 재평가: `reevaluate_owner(player_id, reason)` — 새 정의 추가 후 기존 통계로 평가. 결과에 원인
  (LIVE_EVENT / REEVALUATION)을 담아 향후 알림 정책이 구별할 수 있게 한다. 재평가는 보상을 지급하지 않는다
  (보상 상태 PENDING 생성은 정책으로 정하고 보고).
- hidden 은 표시 정책. 도메인 평가는 동일. 표시 계약(예: `presentation_for(achievement_id, state)` 가
  미달성 숨김이면 제목·설명·조건을 가린 값을 반환)을 준비한다. 정적 Resource 의 비밀성은 전제하지 않는다.

## 3. 보상 거래 (원본 TASK J)

- 달성 자동, 수령 수동. 보상 없음 → NONE, 있음 → PENDING, 수령 성공 → CLAIMED.
- `claim_reward(player_id, achievement_id) -> CommandResult`: 지급처는 해당 player_id 의 **개인 일반 가방**만
  (`PlayerState.inventory`). 타인 가방·공용 창고·보호 슬롯·미확보 전리품·필드 드롭·pending loot 금지.
- 거절: 미달성, 보상 없음, 이미 CLAIMED, 다른 owner, 진행 중 거래(재진입).
- `begin_update` → `exchange([], ItemStack.issue_grant_instances(...))` → 상태 CLAIMED 확정 → `end_update`.
  공간 부족은 PENDING 유지. 가방 signal 콜백에서 재요청해도 1회만 지급. 지급 아이템 수 = 성공 수령 수 × 정의 수량.
- 보상 지급으로 COLLECT_ITEM 을 만들지 않는다(GameplayEvent 생성 없음).

## 비범위

dispatch 연결과 거래 phase 검증(3-4), COMPLETE_QUEST/DEFEAT_BOSS 파생(3-4), 저장·복제, 운영 생산자, UI.

## 테스트

`test_achievement_state.gd`, `test_achievement_system.gd`, `test_achievement_reward.gd`.
원본 F-4 fixture 10종(첫 수집, 고철 100, 첫 처치, 처치 100, 첫 발견, 첫 개량, 수집+처치 복합, 숨김,
보상 없음, 보상 있음)을 overlay registry 로 구성. 원본 시나리오 5(퀘스트 없이 통계 집계 — 퀘스트 부분은
3-4 통합에서 재검증), 6(복합 AND), 7(B 만 증가, A·C 불변), 8(공간 부족→PENDING→재수령→중복 거절),
10(정의 추가 재평가, 중복 달성·지급 없음). 포화 경계(2^31-2 + 5), 최초 시각 고정, 인덱스 중복 제거,
ownerless 무시.

## 검증 게이트

전체 Project Check. production `data/content` 등록 수 37 유지 확인. `GameSession`·boot 씬에서
AchievementSystem 이 생성되지 않음을 grep/테스트로 확인.

## 산출물

`docs/quest_achievement_step3/step3-3_report.md`: 상태 구조, 키 정규화, 전체 대상 집계 방식, 재평가 정책,
보상 상태 규칙, STEP 4 저장 형태 제안(`players[id].personal_progression.achievements`).

## 종료

보고 후 멈춘다.
