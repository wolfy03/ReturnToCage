# 조작

| 액션 | 기본 입력 | 동작 |
|---|---|---|
| move_left / move_right | A / D, ← / →, 왼쪽 스틱 X | 좌우 이동 |
| move_up / move_down | W / S, ↑ / ↓, 왼쪽 스틱 Y | 겹친 사다리·밧줄에서 등반·하강 |
| jump | Space | 지상 점프, 등반 중 뛰어내리기 |
| interact | E | 우선순위가 가장 높은 상호작용 |
| primary_attack | J | 장착 무기 공격; 연타하면 무기별 콤보로 이어진다. 등반/귀환 중 불가 |
| dodge | Left Shift | 지상 회피 롤; 시작 시 스태미나 소모, 초반 구간만 무적 |
| use_quick_item | Q | 정착지 Berry, 원정 귀환 씨앗 채널링 |
| use_skill_1 | 1 (숫자 행) | 스킬 슬롯 1 질주 |
| use_skill_2 | 2 (숫자 행) | 스킬 슬롯 2 수비 태세. 기본 잠김 |
| open_status | Tab | 상태창 열기/닫기 |
| open_quest_journal | K | 퀘스트 일지 |
| open_achievement_journal | L | 업적 일지 |
| open_inventory | I | 인벤토리 창 열기/닫기 |
| open_equipment | P | 장비창 열기/닫기 |
| open_perks | U | 별자리(퍽) 창 열기/닫기 |
| pause | Esc | 열린 창 닫기, 창이 없으면 싱글플레이 일시정지/재개 |
| debug_panel | F10 | Debug 빌드 개발 패널 |

숫자 행 1·2는 스킬 슬롯이다(S5). 새로 누른 순간에만 한 번 요청하며, 길게 눌러 생기는 키 반복은 무시한다.
다시 쓰려면 키를 떼었다가 눌러야 한다. 창이 열려 있으면 막히고, 창을 닫을 때 누르고 있던 키는 떼기 전까지
발동하지 않는다(액터가 바뀌어도 같다). 발동은 `IDLE`이고 피격·회피·등반·귀환 채널·예약 입력이 없을 때만 되며
공중에서는 쓸 수 있다. 거절돼도 공격 콤보와 회피 예약은 그대로다. 질주는 기력 20·쿨다운 12초로 4초간 이동 속도
+45, 수비 태세는 기력 25·쿨다운 18초로 5초간 방어 +4다. 수비 태세는 퍽으로 열기 전까지 잠겨 있다. 멀티플레이에서는
호스트가 판정한다(S8). 접속 직후 첫 스킬 상태를 받기 전과 월드 이동 중에는 키가 무시되고, HUD는 호스트가 보낸 값을
표시하며 그 사이 남은 시간은 화면에서만 줄어든다.

화면 하단에는 체력·마나·스태미너 게이지와 허기·갈증 수치가 표시된다. 마나 능력치가 없는 캐릭터는 100/100으로 시작한다.
현재 두 스킬은 모두 스태미너를 소모한다. 오른쪽 슬롯에는 단축키와 아이콘, 스킬명, 비용, 사용 가능 여부가 표시된다.
스킬을 사용하면 지속 시간과 재사용 대기 시간이 올라오며, 실패하면 슬롯 위에 사유가 1.6초간 표시된다.

**Tab** 또는 왼쪽 아래 책 버튼으로 상태창을 연다. 상단 탭을 클릭하거나 Page Up·Page Down으로 이동하고 **Tab** 또는 **Esc**로 닫는다.
창을 열어 둔 동안 이동과 전투 입력은 차단되며 게임 시간은 계속 흐른다.

- **상태**에서 현재 능력치와 효과를 확인하고 베리와 물을 사용할 수 있다.
- **장비(P)**, **인벤토리(I)**, **스킬**, **퍽(U)**에서 착용 장비, 가방, 등록된 스킬과 별자리를 확인한다.
- **일지(L)**는 업적과 보상, **퀘스트(K)**는 의뢰와 추적을 관리한다.
- **보관**에서 창고와 미확보 전리품을 확인하고 보관 대기 중인 전리품을 받는다. **제작**에서 재료와 작업대 요구 레벨을 확인하고 제작·강화를 진행한다.
- **시스템**에서 저장·불러오기, 난이도, 전리품 손실 규칙, 언어 설정, 멀티플레이에 접근한다.
- 상태창 밖에서는 기존 단축키로 개별 창을 열 수 있다. 장비와 인벤토리를 함께 열려면 P와 I를 차례로 누른다.

U는 별자리(퍽) 창을 연다(P9). 왼쪽은 귀환새자리 지도, 오른쪽은 선택한 별의 이름·등급·현재/다음 효과·비용·미충족 조건, 위는
포인트 잔액이다. 마우스나 방향키로 별을 고르는 것은 무료다. **투자…**를 누르면 비용·투자 후 잔액·효과 변화·되돌릴 수 없다는
안내가 담긴 확인창이 뜨고, **투자**를 눌러야 한 번 요청한다. 정착지 밖(원정 중), 동기화 중, 조건·포인트 부족, 응답 대기 중에는
버튼이 꺼지고 이유가 표시된다. 결과가 오기 전에는 포인트를 줄이거나 성공을 표시하지 않으며, 5초 안에 응답이 없으면 요청을 버리고
최신 상태를 보여 준다(자동 재시도 없음). Esc는 확인창 → 창 순으로 닫고, U로도 닫는다. 창이 열려 있으면 게임 입력이 막히고, 창에서
누르고 있던 공격·회피·스킬 키는 닫은 뒤 떼기 전까지 무시된다. 사망·세션 종료는 창을 닫는다. 창을 닫은 뒤 도착한 결과도 모델과
HUD에 반영된다.

인벤토리에서 아이템을 좌클릭하면 선택하고, 빈 칸을 클릭하면 선택을 해제한다. 같은 가방 안에서
드래그하면 이동·교환·병합한다. Shift를 누르고 빈 슬롯으로 드래그하면 분할 수량을 선택한다.
인벤토리 위에서는 Shift가 분할 입력으로 쓰인다. **Sort whole bag**은 현재 가방의 모든 탭을 정렬한다.
일반 가방의 장비·소비 아이템은 더블클릭으로 장착·사용한다. 장비를 해당 장비 슬롯에 드래그해도
장착할 수 있다. 착용한 장비를 더블클릭하거나 일반 가방으로 드래그하면 첫 빈 칸으로 해제한다.
가방의 장비를 선택하면 같은 슬롯의 착용 장비와 장착 후 능력치를 비교한다. 장비창 하단에는
현재 버프와 착용 효과를 포함한 최종 능력치가 표시된다.

등반 영역 밖에서 W/S는 공중 이동을 만들지 않는다. 등반 중 입력을 놓으면 높이를 유지한다. HUD는 상호작용 대상이 없을 때 `[W/S] Climb`과 `[Space] Jump off`를 표시한다. 상호작용 필요 Resource는 E로 잡은 뒤 W/S로 이동한다.

하수구 시작 입구는 기존처럼 E로 탈출한다. 오른쪽 비상 사다리는 직접 올라가 상단 플랫폼에 선 뒤 E로 탈출한다. 사다리 아래 E로 즉시 탈출할 수 없다. 원정 중 Q는 이동·피격 시 취소되며 등반과 동시에 실행할 수 없다.

회피는 실제로 바닥에 서 있고 `IDLE`일 때만 시작한다. 공중·등반 중이거나 공격·피격 경직 중에는
시작할 수 없고, 반대로 회피 중에는 공격·상호작용·아이템 사용이 모두 막힌다. 무적은 회피 전체가
아니라 앞부분 구간에만 적용되므로 후반부는 그대로 맞는다. 스태미나는 시작 시 한 번 빠지고 벽에
막히거나 낭떠러지로 떨어지거나 도중에 피격돼도 돌려받지 않는다. 회피 중 낭떠러지를 벗어나면
그대로 낙하하며, 벽은 통과하지 못한다. 굶주림·탈수 피해는 무적으로 막을 수 없다.

공격은 무기가 authoring한 콤보를 따른다. Sharpened Twig는 3타이며, 각 타격의 후딜 중 정해진
구간에서 J를 다시 누르면 다음 타격으로 이어진다. 선딜과 판정 구간은 취소할 수 없다 — 한 번
휘두르기 시작하면 그 타격은 끝까지 간다. 마지막 타격 뒤에는 콤보가 끝나고, 다음 공격은 다시
1타부터 시작한다. 스태미나는 타격마다 따로 빠진다.

입력이 조금 이르면 버려지지 않는다. 0.15초 안의 공격·회피 입력은 서버가 들고 있다가 가능해지는
순간 실행한다. 다만 버퍼는 한 칸이라 가장 최근 입력만 남고, 그보다 오래 기다린 입력은 사라진다.
불가능한 행동(스태미나 부족 등)을 나중에 가능하게 만들어 주지는 않는다.

후딜 중 정해진 구간에서는 Shift로 공격을 끊고 회피할 수 있다. 이미 쓴 공격 스태미나는 돌려받지
못하고 회피 비용이 따로 빠진다. 회피로 끊으면 콤보도 거기서 끝난다.

회피 방향은 Shift를 누른 그 순간 누르고 있던 A/D를 따른다. 오른쪽을 보고 있어도 A와 Shift를 같이
누르면 왼쪽으로 구른다. 좌우 입력이 없으면 현재 바라보는 방향으로 구른다. 회피가 끝나면 구르기
속도는 즉시 사라지므로 관성으로 더 미끄러지지 않는다(낙하 속도는 유지된다).

귀환 씨앗 채널링 중에도 회피할 수 있다. 회피가 실제로 시작되면 채널링이 취소되고 이동이 다시
가능해지며, 스태미나 부족 등으로 회피가 거절되면 채널링은 그대로 이어진다.

메인 메뉴와 게임 중 HUD의 **Settings / 설정** 버튼은 설정 창을 연다. 언어(시스템 기본 언어, English, 한국어)를
고르면 재시작 없이 즉시 바뀌고 다음 실행에도 유지된다. 설정 창이 열려 있는 동안 게임 입력은 막히며 Esc로
닫는다. 자세한 동작은 [다국어](localization.md).

Save/Load/난이도 UI는 원정·부활 중 잠기며 툴팁에 이유를 표시한다. 정착지에서 pending loot 수령과 제작 버튼을 사용할 수 있다. 입력 키는 project.godot에만 정의한다.

플레이어 visual은 실제 velocity와 서버가 확정한 combat presentation event를 표현한다. 공격 중
방향은 해당 타격 시작 시 확정된 facing, 회피 중 방향은 회피 시작 방향으로 고정된다. 애니메이션
길이·완료 시그널은 공격 판정, 스태미나, HURT/Dodge 종료 시점을 바꾸지 않는다.


## Quest Journal, Achievements and residents

- **K** opens the Quest Journal. **L** opens Achievements. The HUD also has buttons for both journals.
- Pick an active quest and select **Track quest** to show its active objectives on the HUD. The first newly accepted quest is tracked when the tracker is empty.
- Interact with Milo to open his conversation. Select an available quest action to accept, report, or claim. A resident conversation is required for a quest reward. The authority has no separate reward NPC field.
- Claim an achievement reward in Achievements. A failed inventory transaction leaves the reward pending.
- Opening a journal or a conversation closes the inventory, equipment and tooltip. **I** and **P** do nothing until it is closed; **K** and **L** switch between the journals but never replace a conversation. Typing in a text field keeps every shortcut off.
- **Esc** closes only the front screen: the split amount, the inventory, the active journal or the dialogue. Journals and dialogue suppress local gameplay input while open and leave the simulation running.
