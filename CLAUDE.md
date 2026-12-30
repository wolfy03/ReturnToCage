# ReturnToCage 3D 작업 규칙

- 저장소 작업 완료 절차는 AGENTS.md를 따른다. 구조와 조작은 README.md, docs/maps.md와 docs/park3d.md에서 확인한다.
- Godot 4.8의 시작 씬은 game/app/game_app.tscn이다. 게임 규칙은 GameRules, 진행 상태는 GameState, 월드 상호작용은 GameWorld에서 관리한다.
- 협동에서는 호스트가 명령을 판정한다. 네트워크 변경 시 CoopSession과 tests/integration/park3d_net_probe.gd를 함께 확인한다.
- 기존 user://park3d_save.json과 settings.cfg를 보존한다. 저장 형식 변경 시 이전 버전 불러오기와 손상된 파일 검사를 유지한다.
- 화면 문구는 localization/translations.csv에 한국어와 영어를 함께 추가한다. 새 리소스의 .uid 또는 .import도 확인한다.
- 검증은 python tools/check_project.py --godot <실행 파일>로 실행한다. 렌더링 변경 시 docs/park3d.md에 있는 화면 검증도 수행한다.
