# Herdr AGY Workflow

`herdr` TUI(`https://herdr.dev/tui/`) · `herdr-app` GUI · `herdr-core`(`hc`)와 단일 Antigravity CLI(`agy`) 이종 모델 조합을 결합한 **Phase 2 Shift-Left(1 Orchestrator + 6 Specialists = 7 Tabs)** 자동화 멀티 에이전트 오케스트레이션 툴킷.

---

## 핵심 설계 원칙

- **Herdr TUI 네이티브 연동 (`--tui` 자동 감지, GUI 불필요)**: 순수 터미널·SSH 환경에서 `herdr-agy run` 한 줄로 `herdr server` 기동 → 프로젝트 워크스페이스 및 7개 역할 탭 생성 → `herdr` TUI 화면 즉시 진입 (`ctrl+b d` 분리, `herdr-app`·`hc` 단독 모드도 지원).
- **단일 명령 자동화(`herdr-agy run`)**: `research → design ↔ design-verify(자동 재설계 최대 3회) → [Human Gate 1] → coding ↔ 병렬(review-arch, review-bugs)(자동 수정 최대 3회)` 전체 파이프라인 무인 구동.
- **실시간 스트리밍 가시화**: 워커별 `agy --output-format stream-json` 출력을 [stream_view.py](./lib/stream_view.py)로 실시간 렌더링 (`logs/<role>.jsonl` 원본 보존, 터미널에서 `herdr-agy logs` / `attach`로 즉시 열람).
- **권한 프롬프트 없는 격리 실행**: 워커 배치 실행 시 `--sandbox --dangerously-skip-permissions` + `GIT_CONFIG_GLOBAL=/dev/null` 적용으로 멈춤 방지 및 작업공간 격리 유지.
- **즉각 실패 감지**: `<<<HANDOFF:<role>:<task-id>:DONE|BLOCKED>>>` 공통 접두사 + `.exit` 코드 파일로 실패 시 타임아웃 대기 없이 즉시 종료.

---

## Phase 2 Shift-Left 파이프라인

```mermaid
flowchart TD
    User["herdr-agy run"] --> Research["1. research (Gemini 3.8 Flash)"]
    Research --> Design["2. design (Claude Opus 5.5)"]
    Design --> Verify["3. design-verify (Gemini 4 Neon)"]
    Verify -- "VERDICT: BLOCK (자동 재설계, 최대 3회)" --> Design
    Verify -- "VERDICT: PASS" --> Gate1["Human Gate 1: 1회 승인 또는 --auto-approve"]
    Gate1 --> Coding["4. coding (Gemini 3.8 Flash)"]
    Coding --> RevA["5a. review-arch (Claude Sonnet 5.5)"]
    Coding --> RevB["5b. review-bugs (Gemini 4 Neon)"]
    RevA --> Join["병렬 Wait & Gate 판정"]
    RevB --> Join
    Join -- "VERDICT: BLOCK (자동 수정, 최대 3회)" --> Coding
    Join -- "모두 PASS" --> Done["완료 요약 및 macOS 알림"]
```

---

## 모델 매핑 (`shift-left` 기본 프로파일)

| 역할 (`bind` 별칭) | 임무 | 담당 모델 (`agy --model`) | 쓰기 권한 |
| :--- | :--- | :--- | :--- |
| `main` | 오케스트레이터 실행 탭/터미널 | `claude-sonnet-5-5-high` *(`--goal` 없는 `run` 시 기본 자동 기동, `--no-boot-main` 생략)* | 상태·스킬 제어 전용 |
| `research` | 코드베이스 실측 · `01-facts.md` 산출 | `gemini-3.8-flash-high` | 읽기 전용 (아티팩트만 기록) |
| `design` | 아키텍처 상세 설계 · `02-design.md` 산출 | `claude-opus-5-5-high` | 설계 아티팩트 전용 |
| `design-verify` (`design-verity`) | 적대적 설계 결함 검증 (`PASS`/`BLOCK`) | `gemini-4-neon-high` | 읽기 전용 (검증 아티팩트만 기록) |
| `coding` | 승인된 설계 구현 · 빌드/테스트 실행 | `gemini-3.8-flash-high` | 유일한 소스 코드 수정 권한 |
| `review-arch` (`1st-review`) | 1차 리뷰 (아키텍처 · 결합도 · 불변식) | `claude-sonnet-5-5-high` | 읽기 전용 (리뷰 아티팩트만 기록) |
| `review-bugs` (`2nd-review`) | 2차 리뷰 (보안 · 버그 · 경계값 · 동시성) | `gemini-4-neon-high` | 읽기 전용 (리뷰 아티팩트만 기록) |

---

## 신규 터미널 환경 설치 (GUI 불필요)

- 필수 도구: `bash` (3.2+), `jq`, `python3`, `git`, `agy`, `herdr` (`install.sh` 실행 시 Herdr TUI `herdr`(`https://herdr.dev/install.sh`) 및 `agy`(`https://antigravity.google/cli/install.sh`) 자동 설치; 최초 환경에서는 `agy` 1회 로그인 필요)
- 선택 도구: `hc` (`herdr-core` — `install.sh --with-hc`로 추가 설치 가능, `herdr-app` GUI 및 헤드리스 전용 모드에 필요), `herdr-app` (데스크톱 GUI 사용 시 `brew install --cask herdr-app`)

### 원격 1줄 설치 (`curl | bash`)

```bash
# 기본 원격 설치 (Herdr TUI + Antigravity CLI 자동 설치 + ~/.herdr-agy-workflow 클론 + CLI·스킬·템플릿 연결)
curl -fsSL https://raw.githubusercontent.com/gdtknight/herdr-agy-workflow/main/install.sh | bash

# herdr-core (hc)까지 함께 설치
curl -fsSL https://raw.githubusercontent.com/gdtknight/herdr-agy-workflow/main/install.sh | bash -s -- --with-hc

# Herdr TUI tmux 단축키 프리셋 함께 적용 (`ctrl+a` / `|` / `-` / `H/J/K/L` / `m`)
curl -fsSL https://raw.githubusercontent.com/gdtknight/herdr-agy-workflow/main/install.sh | bash -s -- --herdr-preset tmux

# 사전 드라이런 (디스크 변경 없음)
curl -fsSL https://raw.githubusercontent.com/gdtknight/herdr-agy-workflow/main/install.sh | bash -s -- --dry-run

# Herdr TUI 또는 Antigravity CLI 자동 설치 제외
curl -fsSL https://raw.githubusercontent.com/gdtknight/herdr-agy-workflow/main/install.sh | bash -s -- --skip-herdr
curl -fsSL https://raw.githubusercontent.com/gdtknight/herdr-agy-workflow/main/install.sh | bash -s -- --skip-agy
```

### 로컬 저장소 설치

```bash
git clone https://github.com/gdtknight/herdr-agy-workflow.git ~/herdr-agy-workflow
cd ~/herdr-agy-workflow
./install.sh
herdr-agy install-herdr-config --list           # 사용 가능한 Herdr TUI 키맵 프리셋 조회
herdr-agy install-herdr-config --preset tmux    # tmux 호환 ~/.config/herdr/config.toml 적용
herdr-agy doctor --check-models
```

---

## 빠른 시작 (`herdr-agy run` 단일 진입점)

```bash
# 1. Herdr 자동 기동 + 프로젝트 디렉토리 이동·7개 역할 탭 셋업 + main 탭 agy 자동 실행 후 Herdr TUI 진입
#    (터미널/SSH: `herdr` TUI 실행 [ctrl+b d 분리] / 데스크톱 GUI: `herdr-app` 포커스 / 셸만 유지: `--no-boot-main`)
herdr-agy run /path/to/target-repo

# 2. 셋업과 동시에 Shift-Left 파이프라인까지 한 번에 실행
cd /path/to/target-repo
herdr-agy run --goal "요구사항 및 완료 기준 설명"
herdr-agy run --project /path/to/target-repo --task feat-01 --goal "요구사항 및 완료 기준 설명"

# (선택) 워크스페이스만 수동 준비 또는 기존 GUI Space 바인딩
herdr-agy up --project /path/to/target-repo          # 강제: --tui | --gui | --headless
herdr-agy bind --project /path/to/target-repo --space <space-name>

# 2. 순수 터미널에서 실시간 진행 화면 확인 (GUI 없이도 열람 가능)
herdr-agy logs research --project /path/to/target-repo --lines 80
herdr-agy attach research --project /path/to/target-repo   # ctrl+\ 로 분리(detach)

# 3. 부분 재개 / 무인 연속 실행 / 종료
herdr-agy run --project /path/to/target-repo --task feat-01 --from design --auto-approve
herdr-agy status --project /path/to/target-repo --task feat-01
herdr-agy down --project /path/to/target-repo
```

---

## 프로파일 및 실행 옵션

| 옵션 / 프로파일 | 설명 |
| :--- | :--- |
| `shift-left` *(기본)* | 7개 역할 (`main`, `research`, `design`, `design-verify`, `coding`, `review-arch`, `review-bugs`) |
| `mvp-4` | 4개 역할 (`main`, `research`, `coding`, `review-bugs`) — 경량 기능/빠른 수정용 |
| `full-8` | `shift-left` + `test` (`gemini-3.8-flash-high`) — 전체 테스트 로그 격리 |
| `--tui` / `--gui` / `--headless` | `up`/`run` 시 실행 모드 강제 지정 (`tui` 기본 터미널 UI, `gui` 데스크톱, `headless` `hc` 단독) |
| `--from` / `--until` | `research`, `design`, `design-verify`, `coding`, `review`, `test` 구간 지정 실행 |
| `--auto-approve` | Human Gate 1 확인 프롬프트 생략 후 `coding` + 병렬 리뷰 자동 진행 |
| `--no-yolo` | `AGY_WORKER_FLAGS` (`--sandbox --dangerously-skip-permissions`) 비활성화 |

상세 아키텍처·아티팩트 스키마·서킷 브레이커 규칙은 [docs/WORKFLOW.md](./docs/WORKFLOW.md) 참조.
