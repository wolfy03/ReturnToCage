# Quest & Achievement STEP 5 — 단계 분할

지시문: [quest_achievement_step5_instructions.md](../quest_achievement_step5_instructions.md) (설계 4·8절 기반 초안, 9절 정책 기본값 확인 필요).
브랜치: `feature/quest-achievement-step5-results-network` (STEP 4 HEAD `4585b2f` 에서 분기).

| 단계 | 내용 | wire | 상태 |
|---|---|---|---|
| 5-0 | 기준선, 생산자·복제·의도 현황, 정책 기본값 | v20 | 완료 — [step5-0_report.md](step5-0_report.md) |
| 5-1 | 신규 생산자 5종(CRAFT_ITEM, COMPLETE_ADVENTURE, PLAYER_DEATH, SURVIVE_DURATION, USE_ITEM)과 기존 4종 회귀 | v20 | 완료 — [step5-1_report.md](step5-1_report.md) |
| 5-2 | 배포 세션 확장 규칙·업적 소비자·AUTO·해금 flag·보호 상태 재개 | v20 | 완료 — [step5-2_report.md](step5-2_report.md) |
| 5-3 | Protocol v21: 회차 DTO, owner 업적 DTO, ready 기준선 배치 | **v21** | 완료 — [step5-3_report.md](step5-3_report.md) |
| 5-4 | 원격 의도: Milo 대화(TALK_TO_NPC)·수락·보고·수령, 업적 보상 재시도 | v21 | 완료 — [step5-4_report.md](step5-4_report.md) |
| 5-5 | 최종 검증(ENet 1–4인, Windows, CI)과 통합 보고 | v21 | 완료 — [통합 보고서](../quest_achievement_step5_report.md) |
| 5.1 | 리뷰 결함 6건 수정(제작·귀환 거래, 보존 지급, 보고 요건, 업적 순서, 기준선) | v21 | 완료 — [안정화 보고서](../quest_achievement_step5_stabilization_report.md) |

5-3 과 5-4 는 한 릴리스 경계로 VERSION 을 한 번만 올린다. 각 단계는 Project Check 와 해당 ENet 하네스를 통과한 뒤 다음으로 넘어간다.
