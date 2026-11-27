# Workflow Specification

`herdr-agy`의 실행 모드(`tui` / `gui` / `headless`), 자동화 파이프라인(`run`), `stream_view.py` 실시간 스트리밍, 파일 핸드오프 계약 및 장애 대응 규칙 명세.

---

## 1. 상태 저장 구조 (`.herdr/`)

대상 프로젝트 루트 하위에 런타임 상태를 격리 저장 (`.gitignore` 등록 권장).

```text
<project>/.herdr/
├── workspace.json                 # ui_mode(headless|gui), owned 여부, role -> terminal_id 매핑
└── runs/
    └── <task-id>/
        ├── state.json             # 루프 카운터(design_verify, review) 및 위임 이력
        ├── prompts/
        │   └── <role>.md          # 역할 템플릿 + 런타임 컨텍스트가 합성된 최종 프롬프트
        ├── logs/
        │   ├── <role>.jsonl       # agy --output-format stream-json 원본 NDJSON 로그
        │   └── <role>.exit        # 워커 프로세스 종료 코드 (0=성공, 1=실패)
        └── artifacts/
            ├── 01-facts.md
            ├── 02-design.md
            ├── 03-design-verify.md
            ├── 04-coding-summary.md
            ├── 04-review-arch.md
            ├── 04-review-bugs.md
            └── 05-test-report.md  # full-8 프로파일 전용
```

---

## 2. 실행 모드 (`tui` vs `gui` vs `headless` vs `bind`)

- **자동 감지 우선순위**: 로컬 데스크톱 `herdr-app` 실행 중(SSH·TUI 내부 아님) → `gui` / `herdr` CLI 가용 → `tui` / `herdr-app` 미실행 상태 자동 기동 성공 → `gui` / 그 외 → `headless`(`hc` 단독).
- **`run` 단일 진입점 자동 셋업**: 활성 `.herdr/workspace.json`이 없으면 `herdr-agy run`이 자동으로 `cmd_up`을 호출해 프로젝트 디렉토리 기준 7개 역할 워크스페이스 생성. `--task` 미지정 시 `task-YYYYMMDD-HHMMSS` 자동 생성. `--goal` 미지정 시 기본적으로 `main` 탭에 대화형 `agy` 오케스트레이터를 자동 기동(`--no-boot-main`으로 일반 셸 유지 가능)하며, `tui` 모드는 `exec herdr`로 Herdr TUI 화면 즉시 진입(`$HERDR_PANE_ID` 내부에서는 포커스 전환만 수행), `gui` 모드는 Space/`main` 탭 포커스, `headless` 모드는 `hc attach --history 30` 진입(`--no-attach`로 생략 가능).
- **`up` (`ui_mode: tui`, `runtime: herdr-tui`)**: `herdr server` 자동 기동 후 `herdr workspace create` 및 `herdr tab create`로 7개 탭 생성. `down` 시 `herdr workspace close` 호출. (`herdr-agy install-herdr-config --preset tmux` 또는 `install.sh --herdr-preset tmux`로 [tmux.toml](../presets/herdr-tui/tmux.toml) 키맵 적용, 기존 `config.toml` 자동 `.bak.<timestamp>` 백업 및 `herdr server reload-config` 수행.)
- **`up` (`ui_mode: headless`, `runtime: herdr-core`)**: `hc server status` 확인(미실행 시 `hc server start`) 후 `hc run --bg --json`으로 백그라운드 터미널 생성. `down` 시 `hc kill` + `hc rm` 정리.
- **`up` (`ui_mode: gui`, `runtime: herdr-core`)**: `herdr-app` 자동 기동 후 Space와 역할 탭 생성(`owned: true`). `down` 시 Space 종료.
- **`bind` (`owned: false`)**: 기존 `herdr-app` Space에 탭 매핑. `down` 시 창을 닫지 않고 `workspace.json`만 해제 (`--close-space` 지정 시 종료).

---

## 3. 자동화 파이프라인 (`herdr-agy run`)

1. **Stage 1 (`research`)**: `--goal` 기반으로 코드베이스 사실관계(`01-facts.md`) 조사.
2. **Stage 2 (`design` ↔ `design-verify`)**:
   - `design`이 `02-design.md` 작성 후 `design-verify`가 적대적 검증 수행.
   - `VERDICT: BLOCK` 반환 시 `MAX_DESIGN_LOOPS` (`3`) 한도 내에서 자동으로 `design` 재위임.
   - 3회 연속 `BLOCK` 시 macOS 알림 후 종료 코드 `2`로 에스컬레이션.
3. **Human Gate 1**: `01-facts.md`, `02-design.md`, `03-design-verify.md` 요약 출력 후 `coding` 진입 승인 대기 (`--auto-approve` 시 생략).
4. **Stage 3 (`coding` ↔ 병렬 `review-arch`, `review-bugs`)**:
   - `coding` 구현 완료 후 활성 리뷰어들을 `--no-wait`로 동시 실행하고 `herdr-agy wait`로 병렬 대기.
   - 하나라도 `VERDICT: BLOCK`이면 `MAX_REVIEW_LOOPS` (`3`) 한도 내에서 자동으로 `coding` 수정 루프 재실행.
5. **Stage 4 (`test`, 선택)**: `full-8` 프로파일에서 `05-test-report.md` 검증 수행.

---

## 4. 실시간 스트리밍 · 터미널 조회 · 핸드오프 계약

1. **워커 실행 명령 (`batch` 모드 기본값)**:
   - `GIT_CONFIG_GLOBAL=/dev/null agy --sandbox --dangerously-skip-permissions --model <model> --output-format stream-json -p "$(cat '<prompt_file>')" 2>&1 | python3 lib/stream_view.py --role <role> --log <log_file>`
   - `--no-yolo` 전달 시 `AGY_WORKER_FLAGS` 생략.
2. **터미널 모니터링**:
   - 화면 스냅샷/스크롤백 출력: `herdr-agy logs <role> --project <dir> --lines 80` (`herdr pane read` 또는 `hc read` 래퍼)
   - 실시간 연결: `herdr-agy attach <role> --project <dir>` (`tui`에서는 `herdr` TUI 해당 탭 포커스/진입, `headless`에서는 `hc attach` `ctrl+\` 분리)
3. **완료·실패 마커 및 이중 게이트 (`wait`)**:
   - 디스패치별 증가 시퀀스 `<<<HANDOFF:<role>:<task-id>:<seq>:` (`logs/<role>.seq`, `logs/<role>.marker`) 사용으로 `herdr pane wait-output` (`--timeout` ms 단위) 이전 라운드 오매칭 및 셸 에코 오탐 차단, 감지 즉시 `logs/<role>.exit` 및 아티팩트(`-s`) 검증.

---

## 5. 트러블슈팅

| 증상 | 원인 | 조치 |
| :--- | :--- | :--- |
| `herdr-agy doctor`에서 `herdr` / `hc` 누락 | Herdr TUI(`herdr`) 또는 `herdr-core`(`hc`) 미설치 | `brew install herdr` / `curl -fsSL https://herdr.dev/install.sh \| sh` (`tui`) 또는 `https://releases.herdr.dev/core/install.sh` (`hc`) 실행 |
| `herdr-agy doctor` 또는 `up`에서 `agy` 누락 | Antigravity CLI 미설치 또는 PATH 누락 | `curl -fsSL https://antigravity.google/cli/install.sh | bash` 실행 후 최초 1회 `agy` 로그인 |
| `wait`가 즉시 실패하며 `.jsonl` 확인 안내 출력 | 워커 `agy`가 0이 아닌 코드로 종료 | `<project>/.herdr/runs/<task>/logs/<role>.jsonl` 마지막 `result`/에러 라인 확인 |
| `wait` 타임아웃 발생 | 모델 응답 지연 | `--timeout 1200` (초 단위; `tui` 모드는 ms 변환 전달)으로 상향 후 `--from <stage>`로 재개 |
| `Active workspace already exists` 오류 | 이전 `workspace.json` 잔존 | `herdr-agy down --project <dir>` 실행 후 재기동 |
