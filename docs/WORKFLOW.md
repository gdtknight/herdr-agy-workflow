# Workflow Specification

`herdr-agy`의 자동화 파이프라인(`run`), `stream_view.py` 실시간 스트리밍, 파일 핸드오프 계약, 서킷 브레이커 및 장애 대응 규칙 명세.

---

## 1. 상태 저장 구조 (`.herdr/`)

대상 프로젝트 루트 하위에 런타임 상태를 격리 저장 (`.gitignore` 등록 권장).

```text
<project>/.herdr/
├── workspace.json                 # 활성 Space/Tab/Terminal(t1..tN) 매핑 및 owned 여부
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

## 2. 자동화 파이프라인 (`herdr-agy run`)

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

## 3. 실시간 스트리밍 및 핸드오프 계약

1. **워커 실행 명령 (`batch` 모드 기본값)**:
   - `GIT_CONFIG_GLOBAL=/dev/null agy --sandbox --dangerously-skip-permissions --model <model> --output-format stream-json -p "$(cat '<prompt_file>')" 2>&1 | python3 lib/stream_view.py --role <role> --log <log_file>`
   - `--no-yolo` 전달 시 `AGY_WORKER_FLAGS` 생략.
2. **완료·실패 마커 (즉시 대기 해제)**:
   - 공통 대기 접두사: `<<<HANDOFF:<role>:<task-id>:`
   - 성공 마커: `<<<HANDOFF:<role>:<task-id>:DONE>>>` (`logs/<role>.exit` = `0`)
   - 실패 마커: `<<<HANDOFF:<role>:<task-id>:BLOCKED>>>` (`logs/<role>.exit` = `1`)
3. **이중 게이트 검증 (`wait`)**:
   - `hc wait`가 공통 접두사를 감지한 즉시 `logs/<role>.exit` 확인 (0이 아니면 `.jsonl` 경로 안내 후 즉시 실패).
   - 대상 아티팩트 파일 존재 및 비어 있지 않음(`-s`) 검증 후 `VERDICT: PASS|BLOCK` 추출.

---

## 4. 트러블슈팅

| 증상 | 원인 | 조치 |
| :--- | :--- | :--- |
| `wait`가 즉시 실패하며 `.jsonl` 확인 안내 출력 | 워커 `agy`가 0이 아닌 코드로 종료 | `<project>/.herdr/runs/<task>/logs/<role>.jsonl` 마지막 `result`/에러 라인 확인 |
| `hc wait` 타임아웃 발생 | 모델 응답 지연 | `--timeout 1200` (초 단위)으로 상향 후 `--from <stage>`로 재개 |
| Human Gate 1에서 보류 후 재개 필요 | 사용자 `N` 선택 | `herdr-agy run --project <dir> --task <id> --from coding` 실행 |
| `Active workspace already exists` 오류 | 이전 `workspace.json` 잔존 | `herdr-agy down --project <dir>` 실행 후 재바인딩 |
