# ReturnToCage · 검은띠 햄스터 v04 동작 원본 10종

이 폴더에는 Aseprite에서 편집할 고해상도 투명 PNG 시트를 보관합니다. `.gdignore`로 Godot 자동 임포트에서 제외했습니다. 게임에 반영할 때는 [캐릭터 애니메이션 규격](../character_animation_assets.md)에 따라 별도로 정규화하고 검증하세요.

## Aseprite 분할

1. PNG 파일을 열고 **File → Import Sprite Sheet**를 선택합니다.
2. **Rows**를 선택하고 X와 Y를 모두 0, 너비를 512, 높이를 448로 지정합니다. 간격은 가로와 세로 모두 0으로 설정하고 부분 타일은 제외합니다.
3. 2048 × 1344 시트에서 가로 4칸, 세로 3칸이 나오는지 확인합니다. 왼쪽 위부터 오른쪽으로 총 12컷입니다.
4. 각 동작의 프레임별 권장 시간을 적용한 뒤 `.aseprite`로 저장합니다. 아래 시간은 동작 검토용이며 게임의 공격 판정이나 이동 속도를 바꾸지 않습니다.

등반 3종은 몸통과 머리, 팔다리를 합한 불투명 영역의 무게중심을 (256, 232)에 맞췄습니다. 나머지 7종은 발이나 몸통이 바닥에 닿는 부분을 Y 400에 맞췄습니다. 가는 털의 반투명 가장자리는 기준선 아래로 조금 내려올 수 있습니다. 장비와 소품은 별도 레이어에서 작업합니다.

| 동작 | 파일 | 재생 | 1–12컷 시간(ms) |
|---|---|---|---|
| 사다리 오르기 | [rtc_hamster_climb_black_banded_master_12f.png](rtc_hamster_climb_black_banded_master_12f.png) | 반복 | 각 80 |
| 사다리 대기 | [rtc_hamster_climb_idle_black_banded_master_12f.png](rtc_hamster_climb_idle_black_banded_master_12f.png) | 반복 | 각 150 |
| 밧줄 오르기 | [rtc_hamster_climb2_black_banded_master_12f.png](rtc_hamster_climb2_black_banded_master_12f.png) | 반복 | 90, 80, 75, 70, 80, 90, 90, 80, 75, 70, 80, 90 |
| 연속 공격 3타 | [rtc_hamster_attack_3_black_banded_master_12f.png](rtc_hamster_attack_3_black_banded_master_12f.png) | 1회 | 85, 70, 60, 90, 50, 40, 40, 50, 75, 75, 85, 110 |
| 활 사격 | [rtc_hamster_shoot_black_banded_master_12f.png](rtc_hamster_shoot_black_banded_master_12f.png) | 1회 | 100, 85, 80, 75, 90, 105, 145, 45, 75, 85, 90, 110 |
| 상호작용 | [rtc_hamster_interact_black_banded_master_12f.png](rtc_hamster_interact_black_banded_master_12f.png) | 1회 | 100, 80, 80, 80, 70, 65, 105, 75, 75, 80, 85, 100 |
| 아이템 사용 | [rtc_hamster_use_item_black_banded_master_12f.png](rtc_hamster_use_item_black_banded_master_12f.png) | 1회 | 105, 95, 85, 80, 80, 95, 120, 100, 130, 90, 85, 110 |
| 물건 운반 | [rtc_hamster_carry_black_banded_master_12f.png](rtc_hamster_carry_black_banded_master_12f.png) | 반복 | 각 85 |
| 채집 | [rtc_hamster_gather_black_banded_master_12f.png](rtc_hamster_gather_black_banded_master_12f.png) | 1회 | 100, 80, 80, 80, 85, 115, 95, 85, 85, 90, 100, 100 |
| 저장 잠들기 | [rtc_hamster_save_sleep_black_banded_master_12f.png](rtc_hamster_save_sleep_black_banded_master_12f.png) | 1회 | 150, 145, 210, 130, 135, 125, 130, 135, 165, 185, 200, 450 |
