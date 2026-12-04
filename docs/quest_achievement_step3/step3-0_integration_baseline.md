# STEP 3-0 — STEP 2.1 병합 및 통합 기준선 확보 (PHASE 0)

STEP 3 기능 구현과 분리된 선행 작업이다. 공통 규칙은 [README.md](README.md).

## 목표

최신 `origin/master` 와 `feature/quest-achievement-step2-event-foundation`(STEP 2.1)을 통합한 후보를
임시 통합 브랜치에서 검증하고, 예상 병합 SHA 와 검증 결과를 보고한 뒤 사용자 병합 승인을 기다린다.

## 1. Git 상태 확인

- 현재 `origin/master` SHA, STEP 2 feature 브랜치 최신 SHA
- STEP 2.1 코드(`9190932`)와 결과 문서(`2d82aa3`) 포함 여부
- 공통 조상, 양쪽 변경 파일, 양쪽이 함께 건드린 파일, 실제 충돌
- 기존 worktree 목록, 사용자 master 작업 폴더의 미커밋·미추적 파일(읽기만 한다)

사용자 작업 폴더의 export preset, 테스트 지역, 아트, 미추적 파일을 보존한다.
강제 reset, clean, stash, force push 금지.

## 2. 원격 게이트 확인

- Godot validation run `47143773979`: 최종 유효 attempt, 7개 필수 job, 게시 EXE 대상 SHA·manifest
- STEP 2 브랜치 끝(보고서 커밋)의 Godot run 결과
- 현재 master 의 Godot validation, Python Map Editor, Python Monster Editor workflow 상태
- STEP 2 의 Monster Editor provenance fixture 실패와 master 의 native crash 기록을 구분한다.
- STEP 2.1 Godot CI 성공을 저장소 전체 workflow 성공으로 간주하지 않는다.

## 3. 통합 브랜치

`integration/quest-step3-baseline` 을 `origin/master` 에서 만들고 STEP 2.1 브랜치를 `--no-ff` 병합한다.
유지할 것: master 의 정착지 공원 아트·무당벌레 연출, 최신 스프라이트 변경, STEP 2 오프라인 채집 수정,
STEP 2.1 거래 경계, STEP 2.1 CI evidence 선택, Map/Monster Editor 기능. 충돌 시 양쪽 의도와 테스트를
확인하고 한쪽 파일 전체를 덮어쓰지 않는다.

## 4. 필수 검증 (통합 후보 커밋에서, 순차 실행)

| 영역 | 명령 |
|---|---|
| 전체 Project Check | `python tools/check_project.py --godot <godot>` |
| GameplayEvent 집중 | `godot --headless --path . res://tests/test_runner.tscn -- --quest-events-only` |
| transaction | `... -- --event-transactions-only` |
| Quest Journey | `... -- --quest-journey-only` (headless) + Windows 실제 창 Compatibility(`--rendering-method gl_compatibility`)·Forward+ D3D12 |
| Inventory UI | `... -- --inventory-ui-only` 실제 창 두 렌더러 |
| Save / Host Saved Game | 전체 Test Runner 포함분 + restart write/read |
| ENet | local 2·3·4, worlds 2·3, world_runtime 2·3, forest 2·3, authority 2·3, restart 2 valid/2 invalid/3 valid, protocol 2, disconnect `--ipv6 require` |
| Map/Monster Editor | `tools/python_map_editor`, `tools/python_monster_editor`, `tools/monster_bridge` 의 기존 Python 테스트(venv 필요 시 그 사실을 기록) |
| Python release | `python -m unittest discover -s tools/tests` |
| 원격 CI | 통합 브랜치 push 로 Godot validation 및 경로 조건에 걸리는 Python workflow |

통합 후 assertion 수는 7,191 과 달라질 수 있다. master 변경(애니메이션·환경 테스트 추가)에 따른 정상
변화와 신규 회귀를 구분해 보고한다. 실제 창 테스트는 사용자 데스크톱에 창을 띄우므로 실행 사실을 알린다.

## 5. 병합 승인 경계

- 결과 문서: `docs/quest_achievement_step3/step3-0_report.md`
  (기준 SHA, 통합 SHA, 변경 파일, 검증 표, 원격 run 링크, 엔진 종료 분류, 최초 실패·재실행)
- 예상 병합 SHA 를 보고한다. 사용자가 master 병합을 별도로 승인하기 전에는 원격 master 에 push 하지 않는다.
  통합 브랜치(`integration/quest-step3-baseline`) push 는 원격 CI 검증 목적이므로 허용한다.
- 해결되지 않은 **신규 기능 회귀**가 있으면 STEP 3-1 을 시작하지 않는다. 기존에 기록된 간헐 native
  crash·rendered lifecycle 이동 관찰 실패는 기존 이슈로 분리해 기록한다.

## 종료

결과 보고 후 멈춘다. 3-1 로 자동 진행하지 않는다.
