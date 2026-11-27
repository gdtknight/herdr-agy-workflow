# Herdr AGY Workflow

`herdr-core`(`hc`) + `herdr-app` 런타임과 단일 Antigravity CLI(`agy`) 이종 모델 조합을 결합한 **Phase 2 Shift-Left(1 Orchestrator + 6 Specialists = 7 Tabs)** 자동화 멀티 에이전트 오케스트레이션 툴킷.

---

## 핵심 설계 원칙

- **단일 명령 자동화(`herdr-agy run`)**: `research → design ↔ design-verify(자동 재설계 최대 3회) → [Human Gate 1] → coding ↔ 병렬(review-arch, review-bugs)(자동 수정 최대 3회)` 전체 파이프라인을 무인 오케스트레이션으로 구동.
- **실시간 스트리밍 가시화**: 워커별 `agy --output-format stream-json` 출력을 [stream_view.py](./lib/stream_view.py)로 실시간 렌더링해 각 Herdr 탭에서 도구 호출과 진행 상황 즉시 확인 가능.
- **권한 프롬프트 없는 격리 실행**: 워커 배치 실행 시 `--sandbox --dangerously-skip-permissions` + `GIT_CONFIG_GLOBAL=/dev/null` 적용으로 읽기·편집·테스트 중 멈춤 방지 및 작업공간 격리 유지.
- **즉각 실패 감지**: `<<<HANDOFF:<role>:<task-id>:DONE|BLOCKED>>>` 공통 접두사 + `.exit` 코드 파일로 실패 시 타임아웃 대기 없이 즉시 종료 및 `.jsonl` 로그 경로 안내.
- **기존 Space 바인딩 지원**: `herdr-agy bind`로 이미 열어둔 `herdr-app` Space(`1st-review`, `2nd-review` 등 별칭 탭 포함)에 즉시 연결 가능.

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

| 탭 이름 (`bind` 별칭) | 역할 | 담당 모델 (`agy --model`) | 쓰기 권한 |
| :--- | :--- | :--- | :--- |
| `main` | 오케스트레이터 실행 탭 (`run` 실행) | `claude-sonnet-5-5-high` *(선택 `--boot-main`)* | 상태·스킬 제어 전용 |
| `research` | 코드베이스 실측 · `01-facts.md` 산출 | `gemini-3.8-flash-high` | 읽기 전용 (아티팩트만 기록) |
| `design` | 아키텍처 상세 설계 · `02-design.md` 산출 | `claude-opus-5-5-high` | 설계 아티팩트 전용 |
| `design-verify` (`design-verity`) | 적대적 설계 결함 검증 (`PASS`/`BLOCK`) | `gemini-4-neon-high` | 읽기 전용 (검증 아티팩트만 기록) |
| `coding` | 승인된 설계 구현 · 빌드/테스트 실행 | `gemini-3.8-flash-high` | 유일한 소스 코드 수정 권한 |
| `review-arch` (`1st-review`) | 1차 리뷰 (아키텍처 · 결합도 · 불변식) | `claude-sonnet-5-5-high` | 읽기 전용 (리뷰 아티팩트만 기록) |
| `review-bugs` (`2nd-review`) | 2차 리뷰 (보안 · 버그 · 경계값 · 동시성) | `gemini-4-neon-high` | 읽기 전용 (리뷰 아티팩트만 기록) |

---

## 시스템 전역 설치

- 필수 도구: `bash` (3.2+), `jq`, `python3`, `git`, `agy`, `hc` (`herdr-core`), `herdr-app`

```bash
./bin/herdr-agy install-all
herdr-agy doctor --check-models
```

---

## 빠른 시작 (`herdr-agy run` 중심)

```bash
# 1. Space 연결 (새로 생성: up / 기존 창 연결: bind)
herdr-agy up --project /path/to/target-repo
# 또는
herdr-agy bind --project /path/to/target-repo --space agents-usage-mac

# 2. 전체 파이프라인 자동 실행 (설계 승인 후 자동 코딩 + 병렬 이중 리뷰)
herdr-agy run --project /path/to/target-repo --task feat-01 \
  --goal "요구사항 및 완료 기준 설명"

# 3. 부분 재개 / 무인 연속 실행 옵션
herdr-agy run --project /path/to/target-repo --task feat-01 \
  --from design --auto-approve

herdr-agy run --project /path/to/target-repo --task feat-01 \
  --from coding --until review --no-yolo

# 4. 상태 조회 및 종료 (bind로 연결한 Space는 닫지 않고 연결만 해제)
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
| `--from` / `--until` | `research`, `design`, `design-verify`, `coding`, `review`, `test` 구간 지정 실행 |
| `--auto-approve` | Human Gate 1 확인 프롬프트 생략 후 `coding` + 병렬 리뷰 자동 진행 |
| `--no-yolo` | `AGY_WORKER_FLAGS` (`--sandbox --dangerously-skip-permissions`) 비활성화 |

상세 아키텍처·아티팩트 스키마·서킷 브레이커 규칙은 [docs/WORKFLOW.md](./docs/WORKFLOW.md) 참조.
