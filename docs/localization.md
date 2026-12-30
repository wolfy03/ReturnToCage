# 다국어(Localization)

오솔길과 나무꼭대기의 표지판과 이동 안내는 목적지의 `REGION_FOREST_PATH_1_NAME`부터
`REGION_FOREST_PATH_3_NAME`까지와 `REGION_FOREST_TREETOP_NAME`을 사용한다.

마을의 상점과 의뢰 대화는 `DIALOGUE_*`, 가격과 잔액은 해당 키의 숫자 치환을 쓴다.
전리품 판매와 주운 조약돌 이동은 `DIALOGUE_LOOT_*`로 구분한다.
수량 창은 `DIALOGUE_QUANTITY_*`로 단가와 최대 수량(`{price}`, `{limit}`), 선택 수량과 총액(`{count}`, `{total}`),
거래 전후 잔액(`{before}`, `{after}`)을 표시한다.
일괄 구매와 판매 창의 `DIALOGUE_BATCH_*`는 항목별 보유 수량과 단가, 선택 항목 수(`{rows}`), 총수량(`{count}`), 대금(`{total}`)을 표시한다. 일괄 구매에서 조약돌이 부족하면 `DIALOGUE_BATCH_SHORT`에 부족한 수량(`{missing}`)을 표시한다.
`LocalizationAudit`은 퀘스트 수락·보고 주민과 `TALK_TO_NPC` 목표 주민의 이름 키를 모두 검사한다.

화면에 보이는 글은 Godot 기본 Localization(CSV → `Translation`)으로 번역한다. 지원 언어는 **영어(`en`)와
한국어(`ko`)** 이고, 기본 언어이자 fallback locale 은 기존 작성 언어인 **영어**다. 언어는 이 설치본의 표시
설정일 뿐이다. 세션·Save·복제 payload·게임플레이는 언어를 모르고, 언어를 바꿔도 진행 중인 게임 상태는
그대로다.

타이틀과 게임 안의 음향 설정은 `SETTINGS_MUSIC`으로 배경 음악 음량 항목을 표시한다.
오디오 버스 이름과 설정 파일의 키는 두 언어 모두 `Music`을 사용한다.

## 구성 요소

| 위치 | 역할 |
|---|---|
| `localization/translations.csv` | 번역 원본. UTF-8(BOM 없음), LF, `keys,?plural,en,ko` |
| `localization/translations.{en,ko}.translation` | editor import 결과. **commit 한다**(새 checkout 의 첫 실행이 import 전에 이 파일을 연다) |
| `project.godot` `[internationalization]` | `locale/translations` 에 두 파일 등록, `locale/fallback="en"` |
| `core/localization/localization_manager.gd` | `LocalizationManager`(static). 언어 선택·감지·저장·복원, `text()`/`text_n()` |
| `core/localization/content_text.gd` | `ContentText`. 콘텐츠 정의의 이름·설명을 키 규약으로 번역 |
| `core/localization/localization_audit.gd` | `LocalizationAudit`. 번역 품질·사용 검사 |
| `core/validation/validate_localization.tscn` | 검사 진입 씬. `check_project.py` 가 실행(`LOCALIZATION VALIDATION PASS`) |
| `ui/settings/settings_panel.tscn`, `language_option_button.gd` | 설정 화면과 언어 선택 |

`LocalizationManager` 는 **autoload 가 아니다**(CLAUDE.md §1: 새 autoload 금지). 현재 locale 은
`TranslationServer` 가, 사용자 선택은 `user://settings.cfg` 가 가진다. 화면 갱신 이벤트는 엔진이 모든 노드에
보내는 `NOTIFICATION_TRANSLATION_CHANGED` 하나다.

## 시작 시 언어 결정

`AppRoot._enter_tree()` 가 첫 화면을 만들기 전에 `LocalizationManager.initialize()` 를 한 번 호출한다.

1. `user://settings.cfg` 의 `[localization] language` 를 읽는다.
2. 지원 언어(예: `ko`)가 저장돼 있으면 그 언어를 쓴다.
3. 없거나 `"system"` 이면 OS 언어를 감지한다: `OS.get_locale()`(예: `ko_KR`) → 안 되면
   `OS.get_locale_language()`(예: `ko`).
4. 지역 코드는 엔진 locale 비교(`TranslationServer.standardize_locale` + `compare_locales`)로 지원 언어에
   맞춘다: `ko-KR`→`ko`, `en-US`/`en_GB`→`en`.
5. 감지하지 못했거나 지원하지 않는 언어(`fr`, `ja` 등)면 **영어**를 쓴다.
6. 저장된 언어가 더 이상 지원되지 않으면(열을 지운 경우) "system" 처럼 다룬다. 읽을 수 없는 설정 파일은
   첫 실행으로 본다.

`initialize()` 는 프로세스당 한 번만 적용한다. 테스트 러너는 시작 시 `set_language("en", false)` 로 영어를
고정하고 저장하지 않는다 — 영어 문구를 기대하는 기존 테스트가 개발자 PC 의 OS 언어나 저장된 선택에 흔들리지
않게 하기 위해서다.

## 언어 변경

메인 메뉴 **설정 → 언어**와 게임 중 **Tab → 시스템 → 언어**는 같은 `SettingsTabs`와
`LanguageOptionButton` 구현을 사용한다. 언어 설정은 같은 파일의 개인 설정을 보존한다.
키설정이 바뀌면 메인 메뉴와 HUD 안내의 키 이름도 새 입력 배치에 맞춰 바뀐다.
목록은 "시스템 기본 언어 (현재 감지 언어)" 다음에 지원 언어를 **각 언어의 고유 표기**(`English`, `한국어`)로
보여 준다. 고르면 즉시 `TranslationServer.set_locale()` 하고 `user://settings.cfg` 에 저장한다(같은 파일의
다른 설정은 보존). 재시작은 필요 없다. 열려 있는 메뉴·HUD·인벤토리·장비·퀘스트 일지·대화·트래커·월드 표지판·
상호작용 프롬프트가 바로 바뀐다. 이미 떠 있는 토스트(3초)는 받은 때의 언어로 끝까지 보인다.

## 화면 텍스트 작성 규칙

- **고정 문구는 키를 그대로 넣는다.** `label.text = "INVENTORY_TITLE"`, `.tscn` 의 `text = "MENU_NEW_GAME"`.
  Control 의 자동 번역(`auto_translate_mode` 상속)이 표시와 언어 변경 갱신을 함께 처리한다. 이렇게 하면
  `text` 프로퍼티에는 키가 남으므로 테스트는 언어와 무관하게 키로 비교한다.
- **값이 들어가는 문구는 `LocalizationManager.text(key, {name: value})`** 로 번역한 **뒤** 값을 넣는다.
  자리표시자는 `{name}` 만 쓴다(`%d` 금지). 문장을 이어 붙이지 말고 완성된 문장 하나를 키로 만든다.
  이 텍스트를 가진 화면은 `_notification(NOTIFICATION_TRANSLATION_CHANGED)` 에서 다시 그린다.
- **수량 문구는 `LocalizationManager.text_n(key, plural_key, count, args)`.** CSV 의 `?plural` 열과 이어지는
  행(키가 빈 행)이 복수형이다. 언어별 형태 개수는 엔진 plural rule 을 따른다(영어 2, 한국어 1).
- **콘텐츠 이름·설명은 `ContentText`** 로 읽는다(`display_name`/`title`/`description` 직접 표시 금지).
  키는 종류와 id 에서 만든다: `ITEM_<ID>_NAME/_DESC`, `QUEST_<ID>_TITLE/_DESC`, `QUEST_<ID>_OBJ_<OBJECTIVE_ID>`,
  `ACHIEVEMENT_<ID>_TITLE/_DESC`, `ENEMY_<ID>_NAME`, `FACILITY_<ID>_NAME/_DESC`, `REGION_<ID>_NAME/_DESC/_GEAR`,
  `EXIT_<ID>_NAME/_PROMPT`, `EFFECT_<ID>_NAME/_DESC`, `SKILL_<ID>_NAME/_DESC`, `PERK_<ID>_NAME/_DESC`, `CONSTELLATION_<ID>_NAME/_DESC`, `DIFFICULTY_<ID>_NAME`, 주민은 `NPC_<ID>_NAME`.
  ID 전체를 유지하므로 질주의 스킬 이름 키는 `SKILL_SKILL_SPRINT_NAME`, 효과 이름 키는 `EFFECT_EFFECT_SKILL_SPRINT_NAME`이다.
  `.tres` 의 영어 문구는 그대로 원본이고, CSV 의 `en` 값은 그것과 같아야 한다(검사가 강제).
  키가 없는 콘텐츠(테스트 전용 정의 등)는 작성된 문구가 그대로 보인다.
- **상호작용 프롬프트**는 `InteractionTarget.prompt` 에 키, `prompt_args` 에 값을 둔다. `StringName` 값은
  콘텐츠·주민 id 로 보고 표시 시점에 이름으로 바꾸고, 키인 `String` 값은 번역한다. 그래서 언어를 바꾸면
  다음 표시부터 바로 반영된다(PlayerActor 가 알림을 받아 프롬프트를 다시 낸다).
- **결과 코드가 있는 실패 사유**는 `LocalizationManager.result_text(result)` 로 보인다: `REASON_<CODE>` 키가
  있으면 번역, 없으면 메시지 그대로.
- 번역하지 않는 것: 저장 데이터·id·노드 이름·경로·로그(`push_error`)·플레이어 입력(LineEdit 값)·디버그 패널.

키 형식은 `^[A-Z][A-Z0-9]*(_[A-Z0-9]+)+$`, 첫 단어는 용도 접두사다:
`UI MENU HUD SETTINGS LANGUAGE IDENTITY MULTIPLAYER QUEST ACHIEVEMENT DIALOGUE INVENTORY EQUIPMENT ITEM STAT
PROMPT SIGN SYSTEM REASON NPC ENEMY FACILITY REGION EXIT EFFECT SKILL DIFFICULTY PERK CONSTELLATION`. 키를 바꾸면 그 키를 쓰는 코드와
씬도 같은 커밋에서 바꾼다.

### 스킬 슬롯 HUD (S6)

`ui/skills/skill_slot_bar.gd`는 줄마다 `HUD_SKILL_SLOT`(`{key}`, `{name}`, `{cost}`, `{status}`)를 쓰고 `{status}` 에는
`HUD_SKILL_READY / LOCKED / ACTIVE / ACTIVE_COOLDOWN / COOLDOWN / NO_STAMINA` 중 하나를 번역해 넣는다. 거절 사유는
`HUD_SKILL_REFUSED_LOCKED / COOLDOWN / NO_STAMINA / BUSY / UNAVAILABLE`, 성공 확인은 `HUD_SKILL_USED`다. 스킬 이름은
`ContentText`로 읽는다. 언어가 바뀌면 `NOTIFICATION_TRANSLATION_CHANGED`에서 다시 그리고 떠 있던 사유는 지운다.
`SkillUseResult` 코드는 문자열을 갖지 않으며 번역은 HUD만 한다.

### 별자리 화면 (P8)

`ui/perks/constellation_view.gd`는 `UI_PERK_POINTS`(`{available}`, `{total}`), `UI_PERK_RANK`(`{rank}`, `{max}`), `UI_PERK_NOW`·
`UI_PERK_NEXT`(`{effect}`), `UI_PERK_COST`(`{cost}`), `UI_PERK_MAX`, `UI_PERK_NEEDS`(`{name}`, `{rank}`, `{current}`),
`UI_PERK_NO_POINTS`, `UI_PERK_AVAILABLE`, `UI_PERK_NOTHING`와 효과 문구 `UI_PERK_EFFECT_STAT`(`{stat}`, `{amount}`, 스탯 이름은
기존 `STAT_*`), `UI_PERK_EFFECT_UNLOCK`·`UI_PERK_EFFECT_COST`(`{skill}`, `{amount}`)를 쓴다. 별자리·별 이름과 설명은 `ContentText`로
읽고, 언어가 바뀌면 `NOTIFICATION_TRANSLATION_CHANGED`에서 다시 그린다. 제목·포인트 줄은 줄바꿈하지 않는다.

## 아직 번역되지 않는 텍스트 (서비스·네트워크 메시지)

`GameSession.last_message`, `CommandResult.message`, `InventoryResult`, `NetworkManager.last_error`,
`SaveManager` 결과 문구, 호스트가 `notify_player()` 로 보내는 알림은 게임 서비스와 호스트가 **영어 문장**으로
만든다. 이 중 일부는 호스트에서 만들어져 그대로 클라이언트로 전송되므로, 클라이언트 언어로 보이려면 문장 대신
`(key, args)` 를 보내는 payload 변경과 `NetworkProtocol.VERSION` 상향이 필요하다(CLAUDE.md §2). 현재는:

- 화면은 이 문자열을 `LocalizationManager.display_message()` 로 거친다. **키 모양이면 번역하고 아니면 그대로**
  보이므로, 생산자를 하나씩 키로 옮기면 화면 코드는 바꿀 필요가 없다(예: HUD 일시정지 `HUD_PAUSED`).
- 결과 코드가 있는 퀘스트 시작 거절 사유는 `REASON_*` 로 이미 번역된다.
- 나머지 영어 문장은 영어로 보인다. 이 전환은 별도 작업이다.

## 폰트

프로젝트에는 별도 폰트가 없고 Godot 기본 폰트를 쓴다. 기본 폰트에 없는 한글 글리프는 엔진의 **시스템 폰트
fallback** 이 OS 폰트(Windows: 맑은 고딕 등)로 그린다. 한국어 Windows 에서 메뉴·HUD·일지·인벤토리가 깨지거나
잘리지 않는 것을 실제 렌더링으로 확인했다. CJK 폰트가 없는 OS 에서는 한글이 □ 로 보일 수 있으므로, 배포
범위를 넓힐 때 라이선스를 확인한 폰트(예: SIL OFL 인 Noto Sans KR/CJK)를 테마 fallback 으로 추가하는 것을
검토한다. 아직 지원하지 않는 언어를 위해 폰트를 미리 넣지 않는다.

## 품질 검사 (`LocalizationAudit`)

`check_project.py` 의 `validate_localization.tscn` 단계가 실패로 보는 것:

- BOM, 잘못된 UTF-8, CR 줄바꿈, 헤더(`keys`, 표준 locale 열) 오류, 칸 수 불일치
- 키 형식·접두사 위반, **중복 키**
- 언어별 **빈 번역**, 부족한 복수형, 앞뒤 공백
- 자리표시자 불일치(`{name}` 집합이 `en` 과 다름), 짝이 안 맞는 중괄호, `%d` 형식 사용
- Project Settings 미등록 언어, fallback 이 `en` 이 아님
- **import 결과가 CSV 와 다름**(CSV 를 고치고 다시 import 하지 않은 상태)
- 표시되는 콘텐츠에 키가 없거나 `en` 값이 `.tres` 원문과 다름, 퀘스트가 부르는 주민에 이름 키가 없음
- 코드(`autoload core data gameplay presentation ui world devtools` 의 `.gd/.tscn/.tres`)가 쓰는 키가 CSV 에 없음

CSV 에만 있고 아무도 쓰지 않는 키는 **삭제하지 않고** `LOCALIZATION UNUSED KEY <키>` 로 보고만 한다.
`REASON_*` 처럼 이름을 조합해 찾는 키는 미사용으로 세지 않는다.

```sh
godot --headless --path . res://core/validation/validate_localization.tscn
```

## 새 언어 추가 (예: 일본어 `ja`)

1. `translations.csv` 에 `ja` 열을 추가하고 모든 행을 채운다. `LANGUAGE_NATIVE_NAME` 은 `日本語`.
   복수형이 여러 개인 언어는 이어지는 행에 나머지 형태를 넣는다.
2. 에디터에서 import(또는 `godot --headless --path . --editor --quit`)해 `translations.ja.translation` 을 만든다.
3. Project Settings > Localization > Translations 에 `res://localization/translations.ja.translation` 을 추가한다.
4. `validate_localization.tscn` 이 통과하는지 확인하고, 생성된 `.translation` 과 함께 commit 한다.
5. CJK 언어면 위 "폰트" 절을 확인한다.

게임 코드는 고치지 않는다. 지원 목록·설정 화면·OS 감지가 등록된 번역에서 언어를 읽는다.

## 3D 공원의 키

접두사는 `PARK_`이다. ID로 조합하는 키는 `ParkRules.text_keys()`가 모두 나열하며 번역 검사가 이 목록의 누락을 실패로 처리한다.
