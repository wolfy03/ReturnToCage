# STEP 3-5 — v6 이관 준비, 최종 회귀 검증, STEP 3 통합 보고서

공통 규칙은 [README.md](README.md). 선행 조건: 3-1 ~ 3-4 완료.

## 1. v5 목표 순서 이관표 (원본 TASK N-1)

- 실제로 배포된 v5 퀘스트 정의를 git 이력에서 조사한다(`git log -p -- data/content/quests/`).
  현재 정의의 순서를 과거 모든 저장에 그대로 적용하지 않는다 — 배포 시점별 순서가 달랐는지 확인한다.
- quest_id 별: 기존 index, 이벤트 종류, target_id, 요구량, 신규 objective_id. 최소
  `sewer_supplies: 0 → collect_rusty_scrap, 1 → upgrade_workbench`.
- 이관표는 데이터 파일(예: `tests/fixtures/save_v5_objective_map.json` 또는 GDScript 상수)로 두고,
  현재 정의와 대조하는 테스트를 둔다. 실제 SaveManager 마이그레이션은 변경하지 않는다.

## 2. 회차 이관 정책 fixture (원본 TASK N-2, N-3)

v5 에서 알 수 있는 정보만 사용: 레코드 존재 → run_id=1, completed → completion_count=1,
reward_claimed → claimed_count=1, 완료·미수령은 종전 수령 계약 보존(보고 충족으로 간주), 수령 완료는 신규 지급 없음,
업적 통계는 빈 상태. 과거 반복 횟수·처치 수·달성 시각을 추측하지 않는다.

`tests/fixtures/` 에 v5 입력 + 기대 결과 쌍: 미완료 공유, 완료·미수령, 완료·수령, 개인 퀘스트,
서로 다른 owner 의 동일 퀘스트, 목표 재정렬, 목표 제거, 목표 추가, 삭제된 정의, 길이가 다른 진행 배열,
잘못된 보상 상태(claimed ∧ ¬completed 등), 중복 레코드. 기대 결과는 STEP 4 가 쓸 자료이며, 이번 단계는
순수 함수 형태의 이관 계산(운영 미연결)으로 fixture 가 자기 일관적임만 검증한다. 3-2 의
`is_v5_representable` 과 왕복(v5 → 확장 → v5)이 같은지도 확인한다.

## 3. 테스트 등록 점검 (원본 TASK P)

3-1 ~ 3-4 의 신규 테스트가 전부 기본 `run_all()` 에 있는지, `.uid` 커밋, 집중 옵션 이름 충돌 없음,
기존 assertion 삭제·완화 없음(diff 로 확인)을 점검한다.

## 4. 최종 회귀 (원본 TASK R)

| 영역 | 내용 |
|---|---|
| Project Check | 전체 7 프로세스, 3-0 기준선 대비 assertion 수 변화 설명 |
| Windows 실제 창 | Compatibility·Forward+ D3D12: `--quest-journey-only`, `--inventory-ui-only`. 기존 Quest HUD, Milo, ESC/pause, 정착지↔원정, 습득·채집, 보상 수령 |
| ENet | local 2·3·4, worlds 2·3, world_runtime 2·3, forest 2·3, authority 2·3, restart 2 valid/invalid·3 valid, protocol 2, disconnect `--ipv6 require` (순차) |
| Save | v1~v5 migration, PERSONAL/PARTY/WORLD, ItemInstance ID, backup/identity 복구, detached, Host Saved Game, 실패 Load 시 live 유지, 신규 상태가 v5 세이브에 섞이지 않음 |
| Python | `tools/tests`, Map/Monster Editor(EnemyDefinition 변경 영향) |
| 원격 CI | 최종 코드 SHA 의 Godot validation 7 job + 경로 조건에 걸린 Python workflow. 하나라도 실패면 원격 게이트 PASS 금지 |

엔진 종료 판정은 known_issues 기준. rendered lifecycle 이동 snapshot 간헐 실패는 원인 미확정 이슈로 유지.

## 5. 통합 보고서

`docs/quest_achievement_step3_report.md` — 원본 지시문 24절의 24개 항목 전부, 각 하위 단계 보고서 링크,
완료 매트릭스 S3-01 ~ S3-58(PASS/FAIL/NOT_RUN/N/A + 근거 링크), 최종 판정
(PASS / PASS_WITH_KNOWN_ENGINE_ISSUES / FAIL / BLOCKED), STEP 4 준비 상태(READY / READY_WITH_CONDITIONS /
NOT_READY) 와 원본 READY 조건 대조. 설계 결정은 `docs/quest_achievement_system_design.md` 끝에 변경 이력으로
추가하고 STEP 1/2 당시 기록은 지우지 않는다.

## 종료

STEP 3 결과 보고 후 종료한다. STEP 4(저장·복구)로 자동 진행하지 않는다. master 에 자동 병합하지 않는다.
