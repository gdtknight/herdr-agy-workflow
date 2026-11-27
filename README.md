# Herdr AGY Workflow

`herdr-core`(`hc`) + `herdr-app` 런타임과 단일 Antigravity CLI(`agy`) 이종 모델 조합을 결합한 **Phase 2 Shift-Left(1 Orchestrator + 6 Specialists = 7 Tabs)** 멀티 에이전트 오케스트레이션 툴킷.

---

## 핵심 설계 원칙

- **역할 순수성**: 조사(`research`) · 설계(`design`) · 설계 검증(`design-verify`) · 구현(`coding`) · 이중 리뷰(`review-arch`, `review-bugs`) 분리 및 탭/터미널 컨텍스트 격리.
- **Shift-Left 결함 차단**: 코드 작성 전 적대적 설계 검증(`design-verify`)으로 아키텍처·엣지 케이스 결함 조기 제거.
- **이종 모델 교차 검증**: `Claude Opus/Sonnet 5.5` + `Gemini 4 Neon` + `Gemini 3.8 Flash` 조합으로 자가 확증 편향 상쇄.
- **네이티브 `hc` + `herdr-app` 통합**: `herdr-app`으로 Space/Tab 가시화 제어, `hc send` / `hc wait --output`으로 결정론적 에이전트 핸드오프 수행.
- **기존 Space 바인딩 지원**: `herdr-agy bind`로 이미 열어둔 `herdr-app` Space(`1st-review`, `2nd-review` 등 별칭 탭 포함)에 즉시 연결 가능.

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

| 탭 이름 (`bind` 별칭) | 역할 | 담당 모델 (`agy --model`) | 쓰기 권한 |
| :--- | :--- | :--- | :--- |
| `main` | 파이프라인 지휘 · 게이트키핑 | `claude-sonnet-5-5-high` | 상태·스킬 제어 전용 (소스 수정 금지) |
| `research` | 코드베이스 실측 · `01-facts.md` 산출 | `gemini-3.8-flash-high` | 읽기 전용 (아티팩트만 기록) |
| `design` | 아키텍처 상세 설계 · `02-design.md` 산출 | `claude-opus-5-5-high` | 설계 아티팩트 전용 |
| `design-verify` (`design-verity`) | 적대적 설계 결함 검증 (`PASS`/`BLOCK`) | `gemini-4-neon-high` | 읽기 전용 (검증 아티팩트만 기록) |
| `coding` | 승인된 설계 구현 · 빌드/테스트 실행 | `gemini-3.8-flash-high` | 유일한 소스 코드 수정 권한 |
| `review-arch` (`1st-review`) | 1차 리뷰 (아키텍처 · 결합도 · 불변식) | `claude-sonnet-5-5-high` | 읽기 전용 (리뷰 아티팩트만 기록) |
| `review-bugs` (`2nd-review`) | 2차 리뷰 (보안 · 버그 · 경계값 · 동시성) | `gemini-4-neon-high` | 읽기 전용 (리뷰 아티팩트만 기록) |

---

## 시스템 전역 설치

- 필수 도구: `bash` (3.2+), `jq`, `git`, `agy`, `hc` (`herdr-core`), `herdr-app`

```bash
# CLI(~/.local/bin/herdr-agy) + Antigravity 스킬 + hc 템플릿 일괄 설치
./bin/herdr-agy install-all

# 환경 및 모델 가용성 확인
herdr-agy doctor --check-models
```

---

## 빠른 시작 (Quickstart)

```bash
# 방법 A: 새 Herdr Space + 7개 역할 탭 생성 후 main 실행
herdr-agy up --project /path/to/target-repo --dry-run
herdr-agy up --project /path/to/target-repo

# 방법 B: 이미 열린 Herdr Space(예: agents-usage-mac)에 바인딩
herdr-agy bind --project /path/to/target-repo --space agents-usage-mac --boot-main

# 단계별 위임 실행 (또는 main 탭의 /herdr-agy-workflow 스킬 활용)
herdr-agy dispatch --project /path/to/target-repo --task feat-01 --role research \
  --instruction "관련 모듈과 호출 경로 조사"

herdr-agy dispatch --project /path/to/target-repo --task feat-01 --role design \
  --instruction "01-facts.md 기반 상세 설계 작성"

herdr-agy dispatch --project /path/to/target-repo --task feat-01 --role design-verify \
  --instruction "02-design.md의 가정과 엣지 케이스 적대적 검증"

# [Human Gate 1 승인 후 구현 및 병렬 이중 리뷰]
herdr-agy dispatch --project /path/to/target-repo --task feat-01 --role coding \
  --instruction "승인된 02-design.md 구현 및 테스트"

herdr-agy dispatch --project /path/to/target-repo --task feat-01 --role review-arch --no-wait \
  --instruction "아키텍처 및 도메인 불변식 리뷰"
herdr-agy dispatch --project /path/to/target-repo --task feat-01 --role review-bugs --no-wait \
  --instruction "보안, 동시성, 경계값 버그 리뷰"
herdr-agy wait --project /path/to/target-repo --task feat-01 --roles review-arch,review-bugs

# 상태 조회 및 종료 (bind로 연결한 Space는 닫지 않고 연결만 해제)
herdr-agy status --project /path/to/target-repo --task feat-01
herdr-agy down --project /path/to/target-repo
```

---

## 프로파일 및 워커 모드

### 프로파일 (`profiles/`)

| 프로파일 | 탭 수 | 구성 역할 | 권장 용도 |
| :--- | :---: | :--- | :--- |
| `shift-left` *(기본값)* | 7 | `main`, `research`, `design`, `design-verify`, `coding`, `review-arch`, `review-bugs` | 일반 기능 개발 · 리팩토링 기본형 |
| `mvp-4` | 4 | `main`, `research`, `coding`, `review-bugs` | 소규모 수정 · 빠른 프로토타이핑 |
| `full-8` | 8 | `shift-left` + `test` (`gemini-3.8-flash-high`) | 대규모 빌드/테스트 로그 격리가 필요한 프로젝트 |

### 워커 모드 (`--worker-mode`)

- **`batch` *(기본값)***: 작업마다 `cd <project> && agy -p` 단발 호출 실행. 이전 대화 잔여물 없는 깨끗한 컨텍스트 보장 및 안정적 완료 감지.
- **`interactive`**: 각 Specialist 터미널에 `agy -i` 상주 세션 유지 후 `hc send` 전달.

상세 아키텍처·아티팩트 스키마·서킷 브레이커 규칙은 [docs/WORKFLOW.md](./docs/WORKFLOW.md) 참조.
