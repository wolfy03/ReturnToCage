# STEP 3-0 결과 — STEP 2.1 통합 기준선

작성 2026-12-04 KST. 지시문: [step3-0_integration_baseline.md](step3-0_integration_baseline.md).

## 1. Git 기준

| 항목 | 값 |
|---|---|
| origin/master | `3599938fbc6da0724c5397c9aa463cb4d2918a90` (Animate the settlement park ladybug) |
| STEP 2 feature 최신 | `2d82aa32fe04f592611516251fc8e2f7b686b3d7` (STEP 2.1 보고서 커밋) |
| STEP 2.1 코드 | `9190932` 포함, 결과 문서 `2d82aa3` 포함 |
| 공통 조상 | `6a4979dc058f7826299ac63c444cb3e0b6388ab2` |
| 통합 브랜치 | `integration/quest-step3-baseline` (origin/master 에서 생성, `--no-ff` 병합) |
| 병합 커밋 | `6ec047b` |
| 지시문 문서 커밋(로컬 검증 대상) | `19d1914` |
| Monster Editor provenance 갱신(원격 검증 최종 코드) | `27f0fde` |

- master 쪽(공통 조상 이후 3커밋): 정착지 공원 아트·잔디 타일·포털, 무당벌레 연출, 플레이어 애니메이션
  프로필·presenter·sprite 빌더 조정 등 44파일. STEP 2.1 쪽: 47파일.
- **양쪽이 함께 변경한 파일 0개, 병합 충돌 0개.** master 의 `world/settlement/settlement.gd` 변경은 공원 표현이며
  STEP 2.1 은 이 파일을 건드리지 않는다.
- 사용자 master 작업 폴더(`D:/Godot_Project/ReturnToCage/return-to-cage`, HEAD `6a4979d`)의 미커밋 상태:
  `M export_presets.cfg`, `?? data/content/regions/test_region.tres`, `?? docs/quest_achievement_system_design.md`,
  `?? world/adventure/test_region.tscn`. 읽기만 했고 변경하지 않았다. 해당 폴더의 로컬 `master` 브랜치는
  origin 보다 3커밋 뒤(`6a4979d`)다.
- reset/clean/stash/force push 미사용.

## 2. 원격 게이트 (기존 run)

| run | 대상 | 결과 |
|---|---|---|
| [47143773979](https://github.com/wolfy03/ReturnToCage/actions/runs/47143773979) Godot | `9190932` STEP 2.1 코드 | attempt 2 최종 **success**, 7 job(headless, windows-build, windows-editor-e2e, windows-exe-content-enet, windows-exe-lifecycle-headless/rendered, windows-demo) 모두 success. windows-demo 가 대상 SHA `9190932` 를 fetch 하고 attempt 별 artifact ID(후보 `15743404989`, content-enet `15747865313`, lifecycle `15746435356`/`15747010492`)를 digest 대조 후 사용. 게시 EXE artifact `15746891166`. |
| [47146571105](https://github.com/wolfy03/ReturnToCage/actions/runs/47146571105) Godot | `2d82aa3` STEP 2.1 보고서(문서만) | **failure** (attempt 1): windows-editor-e2e 의 roster3 `transform/run animation missing`, windows-exe-lifecycle-rendered `FIXTURE_FAIL`(관찰자 프레임에 수평 속도 snapshot 0, 최대 간격 278 ms), 그 결과 windows-demo 실패. 코드 변경 없는 커밋이므로 기존 간헐 이슈(`runtime_stabilization.md` 7.10)와 같은 계열로 분류. STEP 2.1 보고서에는 이 run 이 기록돼 있지 않다. |
| [47122769212](https://github.com/wolfy03/ReturnToCage/actions/runs/47122769212) Godot | master `3599938` | **failure**: windows-build 의 `--headless --editor --quit` 가 `0xC0000005`(성공 marker 이전 → UNKNOWN_NATIVE_CRASH), windows-editor-e2e disconnect-recovery 프로세스 `3221225477`, 이후 job skip. |
| [47118989065](https://github.com/wolfy03/ReturnToCage/actions/runs/47118989065) Godot | master `1e910c2` | **failure**: windows-exe-content-enet import `NATIVE_CRASH 0xC0000005`, 후속 content-enet-rendered 는 PASS. |
| 47117158608 Godot | master `8569474` | success |
| Python Map Editor | master `8569474`, `1e910c2` | success |
| Python Monster Editor | master `709356e`(최근 master 실행) | success. STEP 2 브랜치 `9b1f773` 의 [47102951600](https://github.com/wolfy03/ReturnToCage/actions/runs/47102951600) 은 frog·sewer_beetle provenance fixture 실패 — master 의 native crash 와 별개 원인 |

결론: STEP 2.1 Godot CI 의 성공은 그 코드 SHA 에 대한 것이다. 현재 master 자체도 Windows editor import 의
간헐 native crash 로 최근 2회 Godot validation 이 실패한 상태다.

## 3. 통합 후보 검증

로그: `D:/Godot_Project/ReturnToCage/validation/quest-step3-0-19d1914/` (`summary.txt` 와 단계별 `.log`).
환경: Windows 11, 공식 `4.7.2.stable.official.ed1daf0bf`, RTX 3070 Laptop. 하네스는 순차 실행, 직접 실행한
Test Runner 는 단계별 격리 APPDATA.

### 3.1 로컬 결과 (대상 `19d1914`)

| 검증 | 결과 | 근거 |
|---|---|---|
| 전체 Project Check | PASS | `ALL PROJECT CHECKS PASS`, content 37, Test Runner **7,254** assertions, restart 1/25, 82 s |
| `--quest-events-only` | PASS | 30 assertions |
| `--event-transactions-only` | PASS | 32 assertions |
| `--quest-journey-only` headless | PASS | 68 assertions |
| Quest Journey 실제 창 | PASS | Compatibility(OpenGL 3.3) 68, Forward+ D3D12 68 |
| Inventory UI 실제 창 | PASS | Compatibility 169, Forward+ D3D12 169 |
| Save / Host Saved Game / 신원·백업 복구 | PASS | 전체 Test Runner 포함 suite + restart write/read |
| ENet local 2·3·4 | PASS | 각 하네스 exit 0 |
| ENet worlds 2·3, world_runtime 2·3, forest 2·3, authority 2 | PASS | 각 exit 0 |
| ENet authority 3 | 최초 FAIL → 재실행 PASS | 아래 3.3 |
| ENet restart 2 valid, 2 invalid, 3 valid | PASS | 각 exit 0 |
| ENet protocol 2, disconnect `--ipv6 require` | PASS | 각 exit 0 |
| Python release (`tools/tests`) | PASS | 62 tests OK. 최초 실행은 제 명령 인자 오류(`-t .` 로 discover 실패, 테스트 미실행)였고 CI 와 같은 `-p "test_*.py"` 로 재실행 |
| Monster Editor 계약 | 수정 후 PASS | 아래 3.4 |
| Map/Monster Editor pytest | 로컬 NOT_RUN | 이 PC 에 pytest·PySide6 환경이 없다. 원격 workflow 로 대체 |

### 3.2 assertion 수 변화의 출처

같은 PC·엔진에서 각 기준을 `git archive` 로 풀어 기본 Test Runner 를 실행했다.

| 기준 | assertions |
|---|---|
| 공통 조상 `6a4979d` (STEP 2 보고서 기준선) | 7,055 |
| master `3599938` | 7,118 (+63: 환경 표현·플레이어 애니메이션·sprite pipeline 테스트) |
| STEP 2.1 `2d82aa3` | 7,191 (+136) |
| 통합 `19d1914` | **7,254** = 7,055 + 63 + 136 |

증감이 정확히 양쪽 추가분의 합이므로 병합으로 사라지거나 중복된 테스트는 없다.

### 3.3 엔진 종료 분류

- `enet-authority-3.log`: client-2 가 `WORLD RUNTIME PROBE PASS client=2` 를 출력한 뒤 `3221225477`
  (`0xC0000005`)로 종료. 해당 프로세스에 error·assertion·timeout·leak 출력 없음 → 이 프로세스는
  **KNOWN_ENGINE_CRASH**, 하네스 실행은 **FAIL(1)**. 동일 명령 1회 재실행(`enet-authority-3-rerun1.log`)은
  host·client 1·2 모두 exit 0 으로 PASS. 재실행 성공을 최초 실패의 해결로 기록하지 않는다.
- `monster-contract-refresh.log`: `contract_probe.tscn` 이 `MONSTER CONTRACT PROBE PASS (2 enemies)` 출력 후
  `0xC0000005` → KNOWN_ENGINE_CRASH, 도구 실행 FAIL(1). 재실행(`...-rerun1.log`) PASS.

### 3.4 통합으로 드러난 회귀와 수정 — Monster Editor provenance

- 첫 push(`19d1914`)의 Python Monster Editor workflow([47337425170](https://github.com/wolfy03/ReturnToCage/actions/runs/47337425170))
  4 job 실패. `check_godot_contract.py`: `legacy / frog`, `legacy / sewer_beetle` 의 "source files are the ones the
  example was derived from :: changed: gameplay/actors/enemies/enemy_agent.gd", `test_bridge.py:161` 의
  `source_binding.files` 비교 실패. STEP 2 브랜치 run 47102951600 의 실패와 같은 원인이며, master 에는 STEP 2 의
  `enemy_agent.gd` 변경이 없어서 master 에서는 통과해 왔다.
- 원인: 예제 `.rtcmonster` 가 원본 파일 SHA-256 을 기록하는데 STEP 2 가 `enemy_agent.gd` 에
  `last_damage_attachment_id` 추적과 `_death_resolved` 가드를 추가했다. 스탯·상태·애니메이션·판정 값과 무관하다.
- 조치: `docs/monster_editor_compatibility.md` 의 절차대로 값 비교가 모두 통과한 상태에서
  `check_godot_contract.py --refresh-bindings` 실행 → 두 예제의 해당 해시 1줄씩만 갱신(새 값은 현재 파일의
  SHA-256 과 일치), `MONSTER CONTRACT CHECK PASS (205 checks, 3 not evaluated)`. 커밋 `27f0fde`.

### 3.5 원격 CI (통합 브랜치)

| run | SHA | 결과 |
|---|---|---|
| [47337425520](https://github.com/wolfy03/ReturnToCage/actions/runs/47337425520) Godot validation | `19d1914` | **success**, 7 job 모두 attempt 1 성공 |
| [47337425440](https://github.com/wolfy03/ReturnToCage/actions/runs/47337425440) Python Map Editor | `19d1914` | success (document-links, windows; design-stability·stability 는 경로 조건으로 skip). `27f0fde` 는 경로 조건에 걸리지 않아 재실행 없음 |
| [47337425170](https://github.com/wolfy03/ReturnToCage/actions/runs/47337425170) Python Monster Editor | `19d1914` | **failure** 4 job — 3.4 의 provenance 해시 |
| [47338938897](https://github.com/wolfy03/ReturnToCage/actions/runs/47338938897) Python Monster Editor | `27f0fde` | **success**, 4 job(godot-contract, core ubuntu/windows, gui-windows) |
| [47338938919](https://github.com/wolfy03/ReturnToCage/actions/runs/47338938919) Godot validation | `27f0fde` | attempt 1 **failure** → attempt 2 **success** |

`47338938919` attempt 1: `windows-exe-lifecycle-headless`(job 145065241300)이 `LIFECYCLE FAILURE CLASS: FUNCTIONAL_FAIL`,
`failed_step = A input_authority`(dodge 후 `ready_action`, "authoritative input mismatch")로 실패하고 그 결과
`windows-demo` 실패. 이는 `docs/runtime_stabilization.md` 1.5 의 **미해결** 간헐 이슈(릴리스 1/10)와 같은 지점이다.
`27f0fde` 는 `19d1914`(같은 job 성공)에 게임이 읽지 않는 `.rtcmonster` 예제 해시 2줄만 더한 커밋이다.
실패 job 만 같은 SHA 로 1회 재실행(attempt 2): 7 job success. `windows-demo` 가 대상 SHA `27f0fde` 를 확인하고
후보 `15844270895`(attempt 1), lifecycle-headless `15842903423`(**attempt 2**), content-enet `15843147520`,
lifecycle-rendered `15844297717` 의 digest 를 대조해 사용, 게시 EXE artifact `15845295677`.
attempt 1 실패는 해결이 아니라 재현되지 않은 기존 이슈로 유지한다.

## 4. 판정과 병합 승인 경계

- 판정: **PASS_WITH_KNOWN_ENGINE_ISSUES.** 신규 기능 회귀 없음. 통합으로 드러난 Monster Editor provenance
  불일치는 `27f0fde` 로 해소. 남은 것은 기존 이슈(Godot 4.7.2 종료 시 `0xC0000005`, `input_authority` 간헐 실패,
  rendered lifecycle 이동 관찰 실패)뿐이다.
- 검증된 코드 SHA: `27f0fde60cb8bbe01a955b8043ed9c4bd473ebe9` (로컬 전체 검증은 `19d1914` 에서, 이후 변경은
  예제 JSON 2줄과 이 문서).
- 이 보고서 커밋은 통합 브랜치 위의 문서 전용 커밋이다. `integration/quest-step3-baseline` 은 `origin/master`
  에서 갈라졌으므로 master 반영은 **fast-forward** 로 가능하며 예상 병합 SHA 는 이 보고서 커밋의 SHA 다
  (보고 메시지에 명시).
- 원격 master 에는 push 하지 않았다. 사용자 승인 후 master 를 fast-forward 하고 master 의 원격 CI 를 확인한 뒤,
  통합된 master 를 STEP 3-1 의 기준으로 쓴다.
## 5. master 반영 결과

- 사용자 승인 후 2026-12-04 `origin/master` 를 `3599938..3f97971` fast-forward 로 갱신(force 없음).
  통합 브랜치도 `3f97971`. 사용자 master 작업 폴더(로컬 `master` = `6a4979d`, 미커밋 파일)는 건드리지 않았다.
- [47342684184](https://github.com/wolfy03/ReturnToCage/actions/runs/47342684184) Python Monster Editor: **success**, 4 job.
- [47342684258](https://github.com/wolfy03/ReturnToCage/actions/runs/47342684258) Godot validation: attempt 1·2 모두
  **failure**. 두 번 모두 `windows-build` 의 `--headless --editor --quit` 가 `0xC0000005`(13~14 s)로 끝나 후속
  Windows job 3개 skip, windows-demo 실패. headless(Linux)·windows-editor-e2e 는 두 attempt 모두 success.
  - Windows-Build-Logs(`15846099039`, `15846128105`)의 `import.log` 는 두 번 모두 `reimport ... DONE`,
    `Started (Re)Importing Assets (57 steps) ... DONE`, `loading_editor_layout ... DONE` 까지 출력한 뒤 끝난다.
    즉 에셋 import 와 에디터 로딩이 완료된 후 종료 단계에서 crash 했다. 이 프로세스에는 정의된 성공 marker 가
    없으므로 판정 규칙상 **UNKNOWN_NATIVE_CRASH** 로 기록한다(STEP 1 의 `--editor --quit` 기록과 같은 양상).
  - 같은 트리(`27f0fde` 와 `3f97971` 은 문서만 다름)는 통합 브랜치에서 windows-build 를 2회 연속 통과했고,
    workflow 에 브랜치별 분기·캐시가 없다. master 에서는 `3599938` attempt 1 포함 3회 연속 같은 지점에서 실패했다.
    코드 회귀의 증거는 없지만 빈도가 `runtime_stabilization.md` 의 릴리스 1/10 보다 높게 관측됐다.
  - 원격 게이트: master `3f97971` 의 Godot validation 은 **PASS 로 기록하지 않는다**. 통합 기준선 판정
    (PASS_WITH_KNOWN_ENGINE_ISSUES)은 통합 브랜치 CI 와 로컬 검증에 근거한다.

- 3-1 에 넘길 조건: 3-1 의 `EnemyDefinition` 보스 필드 추가는 Monster Editor 의 경로 조건
  (`data/definitions/enemy_definition.gd`)에 걸리므로 같은 provenance/스키마 검사를 함께 돌린다.
