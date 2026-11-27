# Workflow Specification

`herdr-agy`의 실행 모드(`headless` / `gui`), 자동화 파이프라인(`run`), `stream_view.py` 실시간 스트리밍, 파일 핸드오프 계약 및 장애 대응 규칙 명세.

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

## 2. 실행 모드 (`headless` vs `gui` vs `bind`)

- **`run` 단일 진입점 자동 셋업**: 활성 `.herdr/workspace.json`이 없으면 `herdr-agy run`이 자동으로 `cmd_up`을 호출해 Herdr(`herdr-app` 미실행 시 자동 기동, 미설치/SSH 환경은 `hc server start`)와 7개 역할 터미널을 프로젝트 디렉토리 기준으로 생성. `--task` 미지정 시 `task-YYYYMMDD-HHMMSS` 자동 생성, `--goal` 미지정 시 GUI는 해당 Space·`main` 탭 포커스, 헤드리스 터미널은 `hc attach --history 30`으로 즉시 Herdr 내부 진입(`--no-attach`로 생략 가능).
- **`up` (`ui_mode: headless`, GUI 불필요)**: `herdr-app`이 없으면 자동 선택. `hc server status` 확인(미실행 시 `hc server start`) 후 `hc run --bg --json --name <prefix>-<role>`로 백그라운드 터미널 생성. `down` 시 `hc kill` + `hc rm` 정리.
- **`up` (`ui_mode: gui`)**: `herdr-app` 미실행 시 `nohup herdr-app`으로 자동 기동 후 Space와 역할 탭 생성(`owned: true`). `down` 시 Space 종료.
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
2. **순수 터미널 모니터링**:
   - 화면 스냅샷/스크롤백 출력: `herdr-agy logs <role> --project <dir> --lines 80` (`hc read` 래퍼)
   - 실시간 TTY 연결: `herdr-agy attach <role> --project <dir>` (`hc attach` 래퍼, `ctrl+\` 분리)
3. **완료·실패 마커 및 이중 게이트 (`wait`)**:
   - 공통 대기 접두사 `<<<HANDOFF:<role>:<task-id>:` 감지 즉시 `logs/<role>.exit` 및 아티팩트(`-s`) 검증.

---

## 5. 트러블슈팅

| 증상 | 원인 | 조치 |
| :--- | :--- | :--- |
| `herdr-agy doctor`에서 `hc` 누락 | `herdr-core` 미설치 또는 PATH 누락 | `curl -fsSL https://releases.herdr.dev/core/install.sh | sh` 실행 및 `~/.local/bin` PATH 등록 확인 |
| `herdr-agy doctor` 또는 `up`에서 `agy` 누락 | Antigravity CLI 미설치 또는 PATH 누락 | `curl -fsSL https://antigravity.google/cli/install.sh | bash` 실행 후 최초 1회 `agy` 로그인 |
| `wait`가 즉시 실패하며 `.jsonl` 확인 안내 출력 | 워커 `agy`가 0이 아닌 코드로 종료 | `<project>/.herdr/runs/<task>/logs/<role>.jsonl` 마지막 `result`/에러 라인 확인 |
| `hc wait` 타임아웃 발생 | 모델 응답 지연 | `--timeout 1200` (초 단위)으로 상향 후 `--from <stage>`로 재개 |
| `Active workspace already exists` 오류 | 이전 `workspace.json` 잔존 | `herdr-agy down --project <dir>` 실행 후 재기동 |
