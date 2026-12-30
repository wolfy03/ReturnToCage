# 저장 형식 v8

시골쥐 마을의 조약돌과 물품은 개인 가방에, 보리의 의뢰 회차와 지급 여부는 기존 개인 퀘스트 레코드에 저장한다.
판매 대금과 전리품에서 옮긴 조약돌은 일반 가방 아이템이다. 귀환 시 남은 전리품만 정산한다. 상점의 전리품 목록은 저장하지 않는다.
새 게임의 `resident_states`에는 `podo`와 `bori`가 추가된다. 해당 기록이 없는 기존 저장에서도 숲에 진입할 수 있으면 두 주민과 대화할 수 있다. 원정 중 저장 제한은 유지한다.

기본 경로는 `user://return_to_cage_save.json`이다. Save v6(STEP 4)은 v5의 envelope를 그대로 두고 퀘스트 회차 이력, 도전과제, 비활성 보존 기록을 더했다. Save v7(플레이어 스킬 S3)은 v6에 플레이어별 스킬 쿨다운(`player_state.skill_cooldowns`)을, Save v8(`SaveManager.CURRENT_VERSION = 8`, 별자리 퍽 P4)은 개인 퍽 등급(`personal_progression.perks`)을 더했다. transient ENet 연결 상태와 persistent domain state를 분리하는 원칙은 같다. 읽기는 v1–v8, 쓰기는 v8만 한다. 아래에서 "v6 레코드"·"엄격한 v6 reader"는 v7에서도 그대로인 퀘스트·도전과제 형식을 가리킨다.

```text
format_version: 8
saved_at
shared
  session
  settlement
  progression
    quests[]            PARTY/WORLD 퀘스트 (v6 레코드)
    archived_quests[]   현재 콘텐츠로 활성화할 수 없는 공유 퀘스트 기록
    unlocked_regions / unlocked_exits / unlocked_flags / discovered_escape_points
  difficulty
  adventure
players
  <persistent player_id>
    player_state
      player_stats      {스탯 ID: 기본값}, 마나 포션을 쓴 뒤에는 현재 마나 `mana` 포함
      skill_cooldowns[] {skill_id, remaining} 스킬 ID 순 (v7)
      skill_hotbar[8]   1~8번 키에 놓인 스킬·소비 아이템 ID, 빈 키는 "" (v8, 선택)
    personal_progression
      quests[]          그 플레이어의 PERSONAL 퀘스트 (v6 레코드)
      archived_quests[]
      achievements      {stats[], seen[], unlocked[]}
      perks[]           {perk_id, rank} 별 ID 순 (v8)
```

`shared.progression`에는 PARTY/WORLD 퀘스트와 공용 unlock이 들어간다. `players[player_id].personal_progression`에는 그 플레이어의 PERSONAL 퀘스트와 도전과제가 들어간다. 레코드의 소유자는 필드가 아니라 레코드가 놓인 위치(공유 영역 또는 부모 `player_id`)가 정한다. `player_state`는 stats, health, survival, effects, last-safe position, inventory, protected inventory, equipment를 기존 typed model의 저장 API로 직렬화한다. `peer_id`, world-ready 상태, command sequence, actor/runtime ID, replication revision/cache는 저장하지 않는다.

`shared.settlement`에는 storage, pending loot, facility level, resident domain state를 저장한다. `shared.adventure`는 활성 원정을 재개하지 않고 persistent death-drop record만 보존한다. Death drop 소유권은 선택적 stable `owner_player_id`로 저장하며 transient `owner_peer_id`는 저장하지 않는다. 기존 owner 없는 v1–v3 record는 shared recovery 호환성을 유지한다. 원정 중 프로세스 종료 복귀는 아직 지원하지 않는다.

## 저장 및 로드 권위

권위 GameplayEvent의 현재 상태 적용이 진행 중이거나 후속 사건이 대기 중이면 파일 저장과 직접 상태 export를 거절한다. 같은 사건의 상태 적용이 모두 끝나고 다음 사건이 대기하지 않으면 기존 변경 신호에서도 동기 저장이 가능하다. 파일 로드로 세션을 교체하는 요청은 현재 이벤트의 전체 전달이 끝난 뒤에 허용한다.

Offline은 동일한 v6 schema에 local profile player 하나를 저장한다. Multiplayer client는 파일을 쓸 수 없다. Host는 모든 active player가 Settlement safe boundary에 있을 때 canonical registry의 attached 및 detached PlayerState를 모두 저장할 수 있다. 어느 한 player라도 Adventure world에 참여 중이면 runtime world state와 unsecured loot가 Save에 포함되지 않으므로 Save를 거부한다. Load는 offline 또는 remote peer가 아직 없는 host에서만 허용하며, ADVENTURE/RESPAWNING 중에는 거부한다.

`Host Save`는 offline `Load Game` 뒤에 fresh Host를 실행하지 않는다. 아래 후보 선정 정책으로 고른 Save(primary 우선, 무효일 때만 검증된 backup)를 read/migrate/full-stage한 뒤에만 ENet transport를 `HOSTING_RESTORING` 상태로 열며, 이 상태에서는 protocol handshake가 canonical state를 변경할 수 없다. Transport bind가 성공한 뒤 staged snapshot을 적용하여 모든 `players[player_id]`를 복원하고 local profile player만 peer `1`에 attach한다. Network roster와 host world-ready invariant가 확인된 후에만 handshake gate를 열고 `hosting_started`를 emit한다. Saved remote records는 peer ID 없이 detached 상태로 남는다. Staging 실패는 transport를 열지 않고, bind 실패는 live session을 변경하지 않으며, post-open 실패는 transport를 닫고 offline local identity로 복귀한다.

Loader는 독립 `SessionSnapshot`에 shared와 모든 player record를 먼저 복원하고 전체 검증이 성공한 경우에만 live `GameSession`을 교체한다. Local profile의 player record가 없거나 player ID가 형식에 맞지 않으면 load를 거부한다. 복원된 remote player는 persistent registry에 detached 상태로 남고 local profile player만 peer 1에 attach한다.

## Item instance 검증

장비는 기존 숫자 키 사전을 사용한다. `0`은 무기, `1`은 몸통이며 5단계에서
`2` 머리, `3` 첫 장신구, `4` 두 번째 장신구를 추가했다. 슬롯이 없는 기존
Save v5 및 마이그레이션된 저장은 해당 칸을 빈 상태로 복원한다.

하나의 global instance registry가 settlement storage/pending loot, 모든 player inventory/protected inventory/equipment, death drops를 함께 검사한다. 비어 있지 않은 `instance_id`가 두 container나 두 player에 중복되면 Save 전체를 거부한다. Stack 수량, max stack, durability, equipment slot 검증은 기존 `StackValidation`을 재사용한다. Player item runtime revision과 settlement/quest replication revision은 load 후 다시 시작한다.

## Migration

Migration은 입력 envelope를 deep-copy한 뒤 순차 수행한다.

1. v1 → v2: difficulty overrides와 protected inventory 기본값 추가.
2. v2 → v3: active effects, death drops, pending loot 기본값 추가.
3. v3 → v4: flat shared fields를 `shared`로 이동하고 기존 단일 player를 현재 유효한 `LocalPlayerProfile.player_id` 아래에 배치.
4. v4 → v5: 일반·보호 인벤토리와 보관함을 `{capacity, slots:[{index, stack}]}`로 감싼다. 기존 순서·수량·instance ID를 유지하고 용량은 기본값과 기존 레코드 수 중 큰 값으로 추정한다.

v3에는 PERSONAL progression이 없으므로 migration은 빈 personal quest collection을 만든다. 임시 player ID를 발급해 migration하지 않는다. Local profile identity를 확보하지 못하면 migration을 실패시킨다. 기존 v1/v2 fixture는 수정하지 않고 v5까지 실제 load하는 회귀 테스트에 사용한다. 미래 버전과 malformed version은 거부한다.

5. v5 → v6 (`SaveV6Migration`, STEP 4): 아래 "v5 → v6 이관" 참고.
6. v6 → v7 (S3): 모든 player record의 `player_state.skill_cooldowns`를 빈 배열로 만든다. 다른 값은 그대로다.
7. v7 → v8 (P4): 모든 player record(접속하지 않은 플레이어 포함)의 `personal_progression.perks`를 빈 배열로 만든다. 업적·퀘스트·보관
   기록·인벤토리·스킬 쿨다운은 그대로다. v8 입력은 깊은 복사만 한다.

### v8 퍽 등급 (P4)

`PerkSaveCodec`이 `GameSession.export_persistent_state()`와 `SessionSnapshot.build_persistent()` 양쪽을 맡는다. 형식은
`[{"perk_id": "perk_first_breath", "rank": 1}]`, 별 ID 순이고 0등급은 쓰지 않는다. 파생 스탯, 총점·잔여점, 해금 스킬 목록, UI 위치,
런타임 revision은 저장하지 않는다(포인트는 업적에서 매번 계산한다).

v8 개인 섹션은 v6의 세 키(`quests`, `archived_quests`, `achievements`)와 `perks`만 허용한다. `ProgressionState.V6_PERSONAL_KEYS`와
`_v6_section_error()`는 그대로 세 키만 허용하며, v8 읽기가 전체 키를 먼저 검사한 뒤 세 키만 복제해 `restore_personal_v6()`에 넘긴다.
그다음 업적이 읽힌 상태에서 퍽을 검사한다. 다음은 그 저장 후보 전체의 오류다(기존 세션 유지, 정상 백업 선택):

- `perks` 누락·배열 아님, 레코드 형식·필드 누락·추가 필드, 빈·중복·미등록 ID, `PerkDefinition`이 아닌 ID.
- 정수가 아니거나 1 미만·최대 등급 초과 등급, 선행 등급을 채우지 못한 기록, 업적이 주는 총점을 넘는 지출.

한 파일의 플레이어 중 하나라도 오류면 파일 전체가 거절되므로 일부 플레이어만 적용되는 일이 없다. 나중에 별 ID를 지우거나
비용·선행 관계를 바꾸면 기존 투자자를 위한 명시적 변환과 환급 규칙을 함께 마련해야 한다(이 읽기는 보정하지 않는다).

### v8 단축키와 현재 마나

8칸 단축키와 포션은 P10 이후에 v8에 들어왔다. 이미 배포된 v8 파일과 섞여 있으므로 버전은 올리지 않았고, 두 값 모두
없으면 이전 동작으로 읽는다.

- **`player_state.skill_hotbar`**: `GameSession.export_persistent_state()`가 `SkillHotbar.to_array()`를 그대로 쓴다. 항상
  문자열 8개이고 빈 키는 `""`이며, 같은 ID가 두 번 나오지 않는다. 아이템은 스택이 아니라 종류(ID)로 묶는다.
  - 필드가 없으면 P10 이전의 v8 파일이다. 기본 배치(스킬 정의의 `slot`)로 시작하고 오류가 아니다.
  - 필드가 있으면 엄격하다. 배열이 아니거나 8칸이 아니거나 문자열이 아닌 항목이 있거나, 빈 문자열이 아닌 같은 ID가
    두 번 나오면 그 저장 후보 전체를 거절한다(`SkillHotbar.save_error()`, `SessionSnapshot.build_persistent()`).
  - 콘텐츠에서 사라졌거나 더 이상 묶을 수 없는 ID(해당 슬롯의 스킬이 아니거나, 소비 아이템이 아니거나, 귀환 아이템)는
    손상이 아니다. 콘텐츠는 바뀔 수 있으므로 그 키만 비운다.
  - 멀티플레이 클라이언트는 호스트 저장에 쓰지 않는다. 자기 배치는 `user://client_skill_hotbars.cfg`에 `player_id` 섹션,
    URI 인코딩한 세션 ID 키로 따로 둔다. 호스트 저장에 기록된 다른 플레이어의 배치는 호스트 쪽 기본값일 뿐 쓰이지 않는다.
- **`player_stats.mana`**: 현재 마나는 `StatBlock` 기본값 `mana`로 들어간다. 키가 없으면 최대 마나로 가득 찬 상태다.
  최대 마나는 `max_mana` 키가 있으면 그 값, 없으면 100이다. 아직 마나를 쓰는 스킬은 없으므로 이 키는 마나 포션 경로에서만
  생긴다(사용 설계는 후속 작업이다).

### v7 스킬 쿨다운 (S3)

`SkillCooldownSaveCodec`이 `GameSession.export_persistent_state()`와 `SessionSnapshot.build_persistent()` 양쪽을 맡는다.
형식은 `[{"skill_id": "skill_sprint", "remaining": 8.0}]`이고 스킬 ID 순으로 쓴다. 남은 초만 저장하며 스태미나,
peer ID, 네트워크 sequence는 쓰지 않는다. 스킬이 건 효과는 기존 `active_effects`에 `source_id = "skill:<skill_id>"`로
남고 기존 효과 경로로 복원된다. 따라서 질주 2초 뒤 정착지에서 저장한 파일은 효과 2초·쿨다운 10초로 복원된다.

v7 reader는 효과를 복원한 뒤 쿨다운을 엄격하게 읽는다. 다음은 **손상**이며 그 후보 전체를 거절한다(live 세션은 유지되고
기존 primary → backup 선택이 그대로 적용된다).

- `skill_cooldowns` 누락·배열 아님, 레코드가 Dictionary 아님, `skill_id`/`remaining` 누락, 그 밖의 필드.
- 빈·중복·미등록 ID, `SkillDefinition`이 아닌 ID.
- 숫자가 아니거나 비유한·0 이하·정의의 `cooldown_seconds` 초과 시간.
- `skill:` 출처 효과의 스킬이 없거나, 효과 ID가 그 스킬의 `effect_id`와 다르거나, 그 스킬의 쿨다운이 없거나 효과 잔여
  시간보다 짧은 경우. 두 시간은 S2의 같은 게이트로 함께 줄어들므로 정상 세션에서는 항상 쿨다운이 효과 이상이다.

v6 이하 파일은 효과에 `skill:` 출처가 있을 수 없다. 그런 파일은 이관 후 쿨다운이 비어 있으므로 위 규칙으로 거절된다.
v5 형태의 flat export(`export_state`)에는 쿨다운 자리가 없으므로, 쿨다운이 하나라도 남아 있으면 효과만 남기고 쿨다운을
잃지 않도록 내보내기를 거절한다. 보존 퀘스트 기록의 `source_format_version`은 레코드 형식 버전이라 v7 파일에서도 6이다.

### v6 퀘스트 레코드

```text
{quest_id, run_id, completion_count, claimed_count, completed, reported, reward_claimed,
 progress_by_objective_id: {objective_id: int}}
```

`QuestSaveCodec`가 쓰고 읽는다. 배열은 `quest_id` 순으로 정렬해 같은 상태가 항상 같은 파일을 만든다. 진행은 안정 `objective_id`로 키를 잡으며 index 배열(`progress`)은 v5와 v20 전용 view로만 남는다. stage는 진행에서 유도하므로 저장하지 않는다.

### v6 도전과제 레코드

```text
achievements:
  stats[]    {event_type, target_id, all_targets, value}
  seen[]     {event_type, target_id, all_targets}
  unlocked[] {achievement_id, unlocked_at_utc, reward_status, cause}
```

`AchievementSaveCodec`가 쓰고 읽는다. 런타임 통계 키 `"<type>:<target>"`와 전체 대상 버킷 `"<type>:*"`는 문자열이 아니라 부분으로 쓴다. `event_type`은 `QuestObjectiveDefinition.ObjectiveType` 값이고 버킷은 `all_targets = true`, `target_id = ""`이다. 통계와 단발 사실(`seen`)은 분리한다. `reward_status`(`NONE`/`PENDING`/`CLAIMED`)와 `cause`(`LIVE_EVENT`/`REEVALUATION`)는 이름으로 쓴다. 정의가 삭제된 도전과제의 달성·수령 기록도 그대로 보존한다. revision, 게시 revision, 수령 잠금은 저장하지 않는다.

### 비활성 보존 영역 (`archived_quests`)

```text
{quest_id, reason, source_format_version, record: <원본 레코드>}
```

현재 콘텐츠로 안전하게 활성화할 수 없는 과거 기록을 그 도메인(공유 또는 그 플레이어)에 원본 그대로 남긴다. `reason`은 `definition_removed`(정의 삭제), `unmapped_v5_order`(v5 목표 순서 기록 없음), `objective_removed`(목표 삭제. 활성 레코드는 남은 목표로 계속되고 원본이 증거로 남는다), `duplicate_v5_record`(살아남지 못한 v5 중복 레코드)다. 보존 기록은 쓸 때마다 그대로 다시 쓰고(정수 JSON 숫자는 정수로 정규화), 명시적 매핑 없이는 진행·보고·수령·v5/v20 출력으로 돌아오지 않는다.

보존 기록이 읽히는 유일한 곳은 **지급 증거**다(STEP 5.1, `QuestSaveCodec.archive_shows_payment`). 출처가 v6 이면 원본이 v6 레코드
구조 검사를 통과하고 `reward_claimed` 이거나 `claimed_count > 0` 일 때, v5 이하이면 원본의 `reward_claimed` 가 bool `true` 일 때만
지급으로 본다. 존재만으로는 아무것도 증명하지 않는다. 같은 ID·같은 소유 도메인에 지급 증거가 있고 활성 상태가 없으면 비반복 퀘스트를
다시 수락할 수 없다(정의를 지웠다가 복원해도 같은 보상이 두 번 나가지 않는다). 형식은 그대로이며 보존 기록을 바꾸지 않는다.

### 엄격한 v6 reader

`ProgressionState.restore_v6()`/`restore_personal_v6()`가 detached staging(`SessionSnapshot.build_persistent`)에서 읽는다. 다음은 **손상**이며 save 전체를 거절한다. 구버전 호환 보정으로 정상화하지 않는다.

- 알 수 없는 필드, 빠진 필드, 잘못된 타입(정수 자리의 소수·문자열·bool 자리의 숫자), 0..2^31-1 밖의 값
- 회차·누계·완료·보고·수령의 모순: `reported → completed`, `reward_claimed → completed ∧ reported`, `completion_count = run_id − 1 + completed`, `claimed_count = run_id − 1 + reward_claimed`, 정의 변경이 없는데 `completed`가 진행과 다름
- 한 도메인 안의 중복 `quest_id`, 중복 통계·사실 키, 중복 달성 ID
- 소유 도메인 위반(PERSONAL 퀘스트가 공유 영역에, PARTY/WORLD가 개인 영역에)
- 통계 불변식 위반: 통계에는 그 사실이, 대상 통계에는 그 이상의 버킷이, 대상 사실에는 버킷 사실이 있어야 한다
- 잘못된 보존 기록(reason·출처 버전·원본 형식), 전역 ItemInstance 중복, 미래 버전(7 이상)

반대로 형식은 맞지만 현재 콘텐츠와 어긋나는 **콘텐츠 변화**는 경고와 함께 활성화한다: 정의가 사라진 기록은 보존 영역으로, 사라진 목표는 원본을 보존 영역에 남기고 활성 레코드에서 뺀다. 새 목표는 0에서 시작하고, 현재 요구량보다 큰 진행은 잘라낸다. 이때 완료는 다음 규칙으로 다시 판단한다. 수령한 회차는 진행을 채워 닫힌 상태로 두므로 다시 지급할 수 없다. 미수령 회차는 진행을 따른다.

**보고 요건 변화(STEP 5.1).** 저장된 회차가 완료·미보고인데 현재 정의가 보고를 요구하지 않으면 그 회차를 보고 충족으로 읽고
경고("quest report requirement removed")를 남긴다. 그 정의로 완료된 회차가 갖는 상태와 같다. 회차·누계·지급 이력은 그대로이고,
`TALK_TO_NPC`·`COMPLETE_QUEST` 같은 과거 사실을 다시 보고하거나 보상을 자동 지급하지 않으며 load 가 파일을 다시 쓰지도 않는다.
보고가 여전히 필요한 회차는 보고 전 수령할 수 없고, 미완료 회차는 보고 충족으로 바뀌지 않는다. 구조가 잘못된 v6 는 여전히 거절이다.

### 호환 경계

- **v5 출력.** `has_v5_export_blockers()`/`v5_unrepresentable_*`는 v6 writer를 막지 않는다. v5 형태의 flat export(`export_state`)만 이것으로 거절한다. protocol v21 퀘스트 snapshot은 v6 레코드를 그대로 싣으므로 이 경계를 쓰지 않는다.
- **Host 경계 제거(STEP 5-3).** STEP 4 에서는 v20 으로 표현할 수 없는 활성 퀘스트 상태가 있는 save 를 Host Saved Game 과 serving host 의 Load 가 거절했다. protocol v21 은 회차·이력·보고 대기를 모두 싣으므로 이 거절은 없어졌다. 보존 기록은 wire 에 실리지 않고, 개인 도전과제는 소유자 peer 에게만 간다. 재접속한 플레이어는 자기 기록에 다시 연결되고 ready baseline 으로 자기 퀘스트·도전과제를 다시 받는다.
- **legacy 규칙 보호.** 운영 `GameSession`은 STEP 5-2 부터 확장 규칙이다. legacy 규칙(`extended_rules = false`) 인스턴스가 만들 수 없는 상태를 v6 파일에서 읽으면 `QuestSystem.is_protected()`가 그 상태를 보호한다. 진행을 받지 않고 시작·수령을 거절하므로, legacy 규칙이 회차 이력을 초기화하거나 보고·수령 플래그를 덮지 못한다. 오프라인에서 읽고 다시 저장해도 그대로 남는다.
- **부작용 없음.** 파일 읽기·staging, 이관, backup 선택, 신원 검사는 달성 재평가, AUTO 시작, 완료 사건, 아이템 지급, 알림을 만들지 않는다.
- **새 업적과 기존 통계(STEP 6.2).** 검증된 저장이 세션을 교체한 뒤 `GameSession`이 저장된 `stats`/`seen`을 현재 업적 정의와 한 번 비교한다. 새로 충족된 업적은 `cause = REEVALUATION`(보상이 있으면 `PENDING`)으로 `unlocked`에 추가되고 다음 저장에 기록된다. 통계와 기존 달성은 바꾸지 않는다. 형식은 v6 그대로다. 통계가 없는 v1–v5 이관본에서는 아무것도 추가하지 않는다.

### v5 → v6 이관

v1→v2→v3→v4→v5 단계를 그대로 거친 뒤 한 단계를 더한다(`SaveManager.migrate_with_warnings()` → `SaveV6Migration.migrate()`). 결과는 일반 v6 envelope이며 v6 파일과 같은 엄격한 reader를 통과해야 한다. 이관 진단은 load 결과의 경고 맨 앞에 붙는다. v6 입력은 깊은 복사만 하고 바꾸지 않는다.

- 목표 순서는 배포된 `SaveV5ObjectiveMap.ORDER`(`sewer_supplies`: index 0 → `collect_rusty_scrap`, 1 → `upgrade_workbench`)를 쓴다. 현재 정의의 배열 순서는 쓰지 않는다. 표는 `tests/fixtures/save_v5_objective_map.json`과 같아야 한다(테스트).
- v5가 증명하는 것만 옮긴다: run 1, `completion_count = completed`, `claimed_count = reward_claimed`, 완료 회차는 보고 충족(구 계약에서 수령할 수 있었으므로), 도전과제는 빈 상태. 과거 반복 횟수, 기여자, 달성 시각은 추정하지 않는다.
- 미수령 레코드의 완료는 매핑된 진행을 따른다(구 로더와 같음). **목표가 추가된** 완료·미수령 레코드는 새 목표가 0에서 시작하므로 미완료로 돌아가고, 새 목표를 채울 때까지 수령 자격을 잃는다. 수령한 레코드는 진행을 채운 닫힌 상태로 남아 재지급되지 않는다.
- 빠지거나 잘못된 unlock 목록은 v5 로더처럼 빈 목록으로, 문자열이 아닌 항목은 빼고 경고한다.
- 형식 불명 레코드(Dictionary가 아니거나 `quest_id` 없음)와 잘못된 스코프 컬렉션의 레코드는 STEP 3 fixture처럼 활성 결과에서 버리고 경고한다. 소유권과 형식이 확인되는 과거 기록은 위의 보존 영역에 남긴다.

STEP 3 fixture 16개(`tests/fixtures/save_v6_migration_cases.json`)는 실제 v5 파일로 써서 `SaveManager.prepare_load()`를 거쳐 검증한다(`test_save_v6_migration_production.gd`). 그중 구 v5 로더와 결과가 **의도적으로 다른** 네 사례는 다음과 같다.

| 사례 | 구 v5 로더 | v6 이관 |
|---|---|---|
| `objectives_reordered` | 현재 index로 읽어 진행이 다른 목표로 간다 | 역사적 v5 index 순서로 매핑 |
| `objective_added_after_claim` | 새 목표가 0이라 수령 완료 회차가 미완료가 된다 | 진행을 채워 수령 완료 상태 유지 |
| `claimed_without_completion` | `reward_claimed ∧ ¬completed`를 그대로 받아 불변식이 깨진다 | 수령 사실을 보존해 완료·보고·수령 회차로 보정 |
| `duplicate_records` | 공유는 마지막이 조용히 이기고 개인은 첫 것이 이긴다 | 수령 > 완료 > 진행, 동률은 첫 항목. 진행 합산·공유/개인 병합 없음. 나머지는 보존 영역 |

## Profile과 Save 분리

`user://local_player_profile.json`은 “이 설치의 player identity가 무엇인가”를 저장한다. `user://local_player_profile.json.bak`은 이전 세대 history가 아니라 같은 identity의 검증 가능한 redundant copy다. 쓰기는 `.tmp`를 flush하고 다시 검증한 후 backup과 primary를 안전하게 교체한다. 두 파일의 호출 전 raw bytes/존재 상태는 별도 transaction rollback copy로 보존되며, 어느 설치 또는 최종 검증 단계가 실패해도 둘 다 호출 전 상태로 되돌린다. 두 disk copy의 commit이 모두 성공한 뒤에만 선택한 identity를 memory에서 활성화한다. 유효한 primary는 missing/stale backup을 보강하고, primary가 손상됐지만 backup이 유효하면 같은 ID로 primary를 복구한다. 두 파일이 모두 처음부터 없을 때만 새 ID를 만들며, 파일이 있었지만 둘 다 invalid이면 `IDENTITY_RECOVERY_REQUIRED` 상태를 유지한다.

개발/테스트용 `--local-profile-path=X` override는 primary `X`, backup `X.bak`, temporary `X.tmp`를 사용한다. Profile version과 game save version은 서로 독립이다.

## Primary/Backup 후보 선정과 저장 트랜잭션

`SaveManager.resolve_save_candidate(path)`가 Load, `prepare_load()`, Host Saved Game, identity inspection/validation/recovery의 유일한 파일 선택 경로다. 후보는 primary `path`와 backup `path.bak` 둘뿐이며 `.tmp`, `.bak.rollback`, `.corrupt`는 어떤 경우에도 후보가 아니다. 각 후보는 존재 → 읽기 → JSON parse → Dictionary → `format_version`(1–7 정수) → v1–v7 migration → `GameSession.prepare_persistent_restore()` full staging 순서로 검증한다. 슬롯 호환 보정(`legacy_repairs`)은 원본 버전이 v5 미만일 때만 켠다. v5 파일은 퀘스트만 이관되고 슬롯은 예전처럼 엄격하게 읽는다. Full staging은 save 안의 **모든** player record를 복원하므로(첫 번째 player ID로 probe) 결과가 요청 identity와 무관하다. 즉 primary가 이 검증을 통과하면 local profile player가 없거나 다른 사람의 identity만 있어도 primary가 선택되고, 그 identity 오류는 그대로 보고된다. backup으로 다른 identity를 자동 선택하지 않는다. Primary가 없거나 검증에 실패할 때만 backup을 같은 파이프라인으로 검증하며, 그것도 실패하면 load는 실패하고 live `GameSession`은 변경되지 않는다.

Backup으로 load에 성공하면 결과(`last_load_result`, `prepare_load()`의 `source`/`recovered_from_backup`/`primary_error`/`notice`)와 메시지에 `Primary save is missing or corrupted. A valid backup was found.`가 포함되고, 같은 문장이 `GameSession.last_message`로 HUD status에 표시된다. Load와 Host Saved Game은 복구 후 파일을 쓰지 않는다. 복구된 세션은 다음 정상 Save 때 기존 정책대로 primary로 기록된다. v1–v5 파일을 읽거나 이관하는 것도 파일을 쓰지 않는다. 다음 정상 Save가 v7 primary를 설치하면, 유효했던 구버전 primary의 원본 bytes가 그대로 `.bak`이 된다. 실패한 v6 저장은 구버전 primary bytes와 live 세션을 바꾸지 않는다(`test_save_v6_recovery.gd`).

Writer(`save_game`)는 다음 불변식을 지킨다.

1. 새 데이터는 `.tmp`에 write/flush/close한 뒤 다시 읽어 byte 일치와 위 full validation을 통과해야 한다. 이 단계까지는 기존 primary/backup을 전혀 건드리지 않는다.
2. 기존 primary가 **유효**하면: 기존 `.bak`을 삭제하지 않고 `.bak.rollback`으로 옮기고, primary를 `.bak`으로, `.tmp`를 primary로 rename한다. 성공 후에만 `.bak.rollback`을 지운다(실패 시 다음 저장에서 정리).
3. 기존 primary가 **무효**하면: 그것을 `.bak`으로 회전하지 않는다(유일한 정상 사본일 수 있는 backup을 덮지 않기 위해). 무효 primary는 `.corrupt`로 보존하고(이전 `.corrupt`는 교체) `.bak`은 그대로 둔 채 `.tmp`를 primary로 설치한다.
4. Primary가 없으면 `.bak`을 그대로 두고 `.tmp`만 설치한다.
5. 어느 rename이 실패해도 옮겼던 파일을 원래 자리로 되돌린다. 되돌리기 자체가 실패해도 이전 정상 primary는 `.bak`에 남아 있으므로 다음 Load가 backup으로 복구한다.

모든 단계는 rename 대상이 비어 있는 상태에서만 rename하므로 Windows와 POSIX에서 같은 의미다.

**디스크 내구성의 한계.** `FileAccess.flush()`는 Godot/C 버퍼를 운영체제로 넘길 뿐 `fsync`가 아니며, rename 이후 디렉터리 entry도 fsync하지 않는다. 따라서 위 보장은 프로세스 crash, 강제 종료, 개별 파일 작업 실패에 대한 것이다. 정전이나 OS crash 시에는 OS가 아직 디스크에 쓰지 않은 내용이 사라지거나 rename 순서가 재배열될 수 있어 primary/backup이 모두 비거나 잘린 상태가 될 수 있다. 이 경우 loader는 손상을 검출해 실패를 보고할 뿐 데이터를 복원하지 못한다. Godot 4.7 API에는 파일·디렉터리 fsync가 없어 이 단계에서는 문서화된 잔여 위험으로 남긴다.

Identity recovery backend는 Load와 같은 후보 선정 정책으로 고른 Save의 원본 버전이 v4 이상일 때 `players` key를 persistent identity candidate로 읽는다. Inspection은 후보 Save를 detached `SessionSnapshot`으로 full staging해 검증하고 candidate를 문자열 사전순으로 반환하지만 Save, profile, live `GameSession`을 변경하지 않는다. 결과에는 출처(`source`: primary/backup)와 파일 내용 fingerprint가 포함되며, AppRoot는 이 값을 `recover_identity_from_save(..., expected)`에 그대로 넘긴다. 그 사이 Save가 바뀌었거나 다른 파일이 선택되면 복구를 거절하고 dialog를 다시 inspection으로 채운다. 빈 `players`는 candidate 0개인 정상 Save가 아니라 invalid Save다. Legacy v1–v3은 identity source로 사용하지 않는다. 선택된 ID를 실제로 복구할 때는 같은 후보를 다시 확인하고 모든 shared/player state, global item instance registry, death drop, quest를 기존 `SessionSnapshot`에 full staging한 뒤에만 `NetworkManager`의 identity commit 경계를 호출한다.

`LocalPlayerProfile`은 profile file validation과 transactional persistence를 담당하고 mutable object로 일반 production caller에 노출되지 않는다. `NetworkManager`가 active local logical identity와 commit precondition을 소유하며, `SaveManager`는 Save inspection/staging과 commit 요청만 orchestration한다. Profile recovery 성공은 live Save snapshot을 암묵적으로 적용하지 않으며, startup gate가 별도 offline identity activation을 완료한 뒤 menu action을 연다.

Startup에서는 `AppRoot`가 profile load status를 검사한다. 정상 primary, 신규 생성, backup 복구는 즉시 ready다. `IDENTITY_RECOVERY_REQUIRED`만 modal selection UI를 열며 single candidate도 사용자 확인이 필요하고 multiple candidate는 full player ID를 selection key로 명시 선택한다. 표시는 ID 마지막 12자리 fingerprint와 optional root `saved_at`만 사용한다. Cancel은 파일과 session을 변경하지 않고 모든 session action을 계속 잠그며, Create New Player는 별도 경고 확인 뒤 동일 transactional profile writer로 새 ID를 만든다.

Candidate recovery 또는 새 ID commit이 성공하면 Save snapshot을 apply하지 않는다. 대신 `GameSession.activate_offline_local_identity()`가 fresh menu-domain local state를 하나만 만들고 profile ID와 일치하는지 확인한다. 그 검증 후에만 New Game, Load, Host Save, Host, Join이 활성화된다. Profile commit 이후 activation만 실패한 경우 dialog는 candidate recovery와 분리된 activation-only mode/signal을 사용한다. 따라서 candidate 선택이 없는 Create New 경로에서도 profile이나 Save를 다시 검증·기록하지 않고 activation만 반복 재시도한다. Profile v1은 그대로 유지되며, Protocol v12에서 도입된 owner-private/network-world DTO는 Save의 player-state Dictionary를 그대로 전송하지 않는다. Protocol v13이 추가한 stamina 복제도 transient runtime state이며 Save에 포함되지 않는다.

`PlayerWorldState`는 active runtime participation이며 Save에 기록하지 않는다. Save와 Saved Host는 Settlement safe boundary에서 모든 canonical player의 world state를 `settlement`로 다시 초기화한다. Persistent identity/state는 `player_id`와 Save v6이 담당하고, 현재 scene/world revision/readiness는 transport lifetime에만 존재한다.

`last_safe_position`은 서버 또는 offline authority가 승인한 마지막 Settlement-domain 위치다. 매 프레임 transform이나 Adventure 좌표를 기록하지 않는다. Reconnect 때 이 값은 후보일 뿐이며 live Settlement spawn policy가 bounds, collision clearance, walkable support를 다시 검증한다. World-invalid 값은 configured fallback으로 대체되어 self-heal된다. Fresh spawn slot 배정은 runtime-only라 Save schema에 추가되지 않는다.

Process-restart E2E는 primary profile과 `.bak`, primary Save v6을 역할별 독립 `user://`에서 실제 재사용한다. 새 Host process는 저장된 `session_id`, `play_time_seconds`, host state와 detached remote records를 복원하고, 새 client process는 같은 persistent `player_id`로 기존 canonical record에 attach된다. 후속 Save에서 fallback으로 치유된 safe position이 기록되는 것도 검증한다. 이 흐름에서도 Save에는 active peer mapping, world-ready, spawn slot/assignment, replication cache가 추가되지 않는다.

슬롯 인덱스·용량의 검증, 이전 배열과의 차이, 원본 파일 보존 정책은 [슬롯 저장 및 복제](inventory_persistence.md)를 참고한다.

## 3D 공원 저장

3D 공원은 이 문서의 Save와 분리된 `user://park3d_save.json`을 쓴다. 형식은 [3D 공원](park3d.md#저장)을 참고한다.
