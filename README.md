# Herdr AGY Workflow

단일 Antigravity CLI(`agy`) 내 이종 모델 조합과 터미널 멀티플렉서 **Herdr**를 결합한 **Phase 2 Shift-Left(1 Orchestrator + 6 Specialists = 7 Panes)** 멀티 에이전트 오케스트레이션 툴킷.

---

## 핵심 설계 원칙

- **역할 순수성**: 조사(`research`) · 설계(`design`) · 설계 검증(`design-verify`) · 구현(`coding`) · 이중 리뷰(`review-arch`, `review-bugs`) 분리 및 컨텍스트 격리.
- **Shift-Left 결함 차단**: 코드 작성 전 적대적 설계 검증(`design-verify`)으로 아키텍처·엣지 케이스 결함 조기 제거.
- **이종 모델 교차 검증**: `Claude Opus/Sonnet 5.5` + `Gemini 4 Neon` + `Gemini 3.8 Flash` 조합으로 자가 확증 편향 상쇄.
- **파일 기반 핸드오프**: `.herdr/runs/<task-id>/artifacts/` 정제 산출물 + 고정 완료 마커(`<<<HANDOFF:DONE:...>>>`) 기반 결정론적 대기.
- **인간 통제점(Human Gate) 유지**: 설계 승인(Gate 1)과 최종 머지 전 검토(Gate 2) 지점에서 사용자 승인 필수.

---

## Phase 2 Shift-Left 파이프라인

```mermaid
flowchart TD
    User["사용자 요청"] --> Main["main (Orchestrator)"]
    Main --> Research["1. research (Gemini 3.8 Flash)"]
    Research --> Design["2. design (Claude Opus 5.5)"]
    Design --> Verify["3. design-verify (Gemini 4 Neon)"]
    Verify -- "VERDICT: BLOCK (최대 3회)" --> Design
    Verify -- "VERDICT: PASS" --> Gate1["Human Gate 1: 설계 승인"]
    Gate1 --> Coding["4. coding (Gemini 3.8 Flash)"]
    Coding --> RevA["5a. review-arch (Claude Sonnet 5.5)"]
    Coding --> RevB["5b. review-bugs (Gemini 4 Neon)"]
    RevA --> Join["병렬 Wait & Gate 판정"]
    RevB --> Join
    Join -- "VERDICT: BLOCK (최대 3회)" --> Coding
    Join -- "모두 PASS" --> Gate2["Human Gate 2: 최종 승인 및 커밋"]
```

---

## 모델 매핑 (`shift-left` 기본 프로파일)

| Pane 이름 | 역할 | 담당 모델 (`agy --model`) | 쓰기 권한 |
| :--- | :--- | :--- | :--- |
| `main` | 파이프라인 지휘 · 게이트키핑 | `claude-sonnet-5-5-high` | 상태·스킬 제어 전용 (소스 수정 금지) |
| `research` | 코드베이스 실측 · `01-facts.md` 산출 | `gemini-3.8-flash-high` | 읽기 전용 (아티팩트만 기록) |
| `design` | 아키텍처 상세 설계 · `02-design.md` 산출 | `claude-opus-5-5-high` | 설계 아티팩트 전용 |
| `design-verify` | 적대적 설계 결함 검증 (`PASS`/`BLOCK`) | `gemini-4-neon-high` | 읽기 전용 (검증 아티팩트만 기록) |
| `coding` | 승인된 설계 구현 · 빌드/테스트 실행 | `gemini-3.8-flash-high` | 유일한 소스 코드 수정 권한 |
| `review-arch` | 1차 리뷰 (아키텍처 · 결합도 · 불변식) | `claude-sonnet-5-5-high` | 읽기 전용 (리뷰 아티팩트만 기록) |
| `review-bugs` | 2차 리뷰 (보안 · 버그 · 경계값 · 동시성) | `gemini-4-neon-high` | 읽기 전용 (리뷰 아티팩트만 기록) |

---

## 사전 준비 및 설치

- 필수 도구: `bash` (3.2+), `jq`, `git`, `agy`, `herdr`
- `herdr` 미설치 환경 설치 명령:

```bash
# Homebrew
brew install herdr

# 또는 공식 설치 스크립트
curl -fsSL https://herdr.dev/install.sh | sh
```

- 환경 점검 및 Antigravity 스킬 연결:

```bash
./bin/herdr-agy doctor --check-models
./bin/herdr-agy install-skill
```

---

## 빠른 시작 (Quickstart)

```bash
# 1. 7-Pane Shift-Left 워크스페이스 생성 (실제 실행 전 --dry-run 확인 가능)
./bin/herdr-agy up --project /path/to/target-repo --dry-run
./bin/herdr-agy up --project /path/to/target-repo

# 2. 단계별 위임 실행 (또는 main Pane에서 /herdr-agy-workflow 활용)
./bin/herdr-agy dispatch --project /path/to/target-repo --task feat-01 --role research \
  --instruction "관련 모듈과 호출 경로 조사"

./bin/herdr-agy dispatch --project /path/to/target-repo --task feat-01 --role design \
  --instruction "01-facts.md 기반 상세 설계 작성"

./bin/herdr-agy dispatch --project /path/to/target-repo --task feat-01 --role design-verify \
  --instruction "02-design.md의 가정과 엣지 케이스 적대적 검증"

# [Human Gate 1 승인 후 구현 및 병렬 이중 리뷰]
./bin/herdr-agy dispatch --project /path/to/target-repo --task feat-01 --role coding \
  --instruction "승인된 02-design.md 구현 및 테스트"

./bin/herdr-agy dispatch --project /path/to/target-repo --task feat-01 --role review-arch --no-wait \
  --instruction "아키텍처 및 도메인 불변식 리뷰"
./bin/herdr-agy dispatch --project /path/to/target-repo --task feat-01 --role review-bugs --no-wait \
  --instruction "보안, 동시성, 경계값 버그 리뷰"
./bin/herdr-agy wait --project /path/to/target-repo --task feat-01 --roles review-arch,review-bugs

# 3. 상태 조회 및 워크스페이스 종료
./bin/herdr-agy status --project /path/to/target-repo --task feat-01
./bin/herdr-agy down --project /path/to/target-repo
```

---

## 프로파일 및 워커 모드

### 프로파일 (`profiles/`)

| 프로파일 | Pane 수 | 구성 역할 | 권장 용도 |
| :--- | :---: | :--- | :--- |
| `shift-left` *(기본값)* | 7 | `main`, `research`, `design`, `design-verify`, `coding`, `review-arch`, `review-bugs` | 일반 기능 개발 · 리팩토링 기본형 |
| `mvp-4` | 4 | `main`, `research`, `coding`, `review-bugs` | 소규모 수정 · 빠른 프로토타이핑 |
| `full-8` | 8 | `shift-left` + `test` (`gemini-3.8-flash-high`) | 대규모 빌드/테스트 로그 격리가 필요한 프로젝트 |

### 워커 모드 (`--worker-mode`)

- **`batch` *(기본값)***: 작업마다 `agy -p` 단발 호출 실행. 이전 대화 잔여물 없는 깨끗한 컨텍스트 보장 및 안정적 완료 감지.
- **`interactive`**: 각 Specialist Pane에 `agy -i` 상주 세션 유지 후 `send-text` + `enter` 전달. Pane 화면에서 실시간 대화 이력 관찰 용도.

상세 아키텍처·아티팩트 스키마·서킷 브레이커 규칙은 [docs/WORKFLOW.md](./docs/WORKFLOW.md) 참조.
