# Workflow Specification

`herdr-agy`의 상태 전이, 파일 핸드오프 계약, 서킷 브레이커 및 장애 대응 규칙 명세.

---

## 1. 상태 저장 구조 (`.herdr/`)

대상 프로젝트 루트 하위에 런타임 상태를 격리 저장 (`.gitignore` 등록 권장).

```text
<project>/.herdr/
├── workspace.json                 # 현재 활성 Herdr workspace_id, profile, worker_mode, pane 매핑
└── runs/
    └── <task-id>/
        ├── state.json             # 루프 카운터(design_verify, review) 및 위임 이력
        ├── prompts/
        │   └── <role>.md          # 역할 템플릿 + 런타임 컨텍스트가 합성된 최종 프롬프트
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

## 2. 핸드오프 및 완료 계약

1. **프롬프트 렌더링**: `herdr-agy dispatch` 실행 시 `roles/<template>.md` 본문 뒤에 `Task ID`, `Output Artifact Path`, 기존 업스트림 아티팩트 목록, 완료 마커 규칙을 결합해 `prompts/<role>.md` 생성.
2. **완료 마커**:
   - 정상 완료: `<<<HANDOFF:DONE:<role>:<task-id>>>>`
   - 차단/실패: `<<<HANDOFF:BLOCKED:<role>:<task-id>>>>`
3. **판정(Verdict) 파싱**: `design-verify`, `review-arch`, `review-bugs`, `test` 아티팩트 첫 줄의 `VERDICT: PASS` 또는 `VERDICT: BLOCK` 추출.
4. **이중 게이트 검증 (`wait`)**:
   - `herdr pane wait-output`으로 완료 마커 수신 확인.
   - 대상 아티팩트 파일 존재 및 비어 있지 않음(`-s`) 확인. 아티팩트 누락 시 비정상 종료(exit code 1).

---

## 3. 서킷 브레이커 (무한 루프 방지)

- **`MAX_DESIGN_LOOPS=3`**: `design-verify` 누적 위임 횟수가 3회를 초과하면 `dispatch` 단계에서 차단 및 사용자 에스컬레이션 요구.
- **`MAX_REVIEW_LOOPS=3`**: `review-arch`(또는 `mvp-4`의 `review-bugs`) 누적 위임 횟수가 3회를 초과하면 차단.
- 예외 재시도 필요 시 `--force` 플래그로 일시 해제 가능.

---

## 4. 트러블슈팅

| 증상 | 원인 | 조치 |
| :--- | :--- | :--- |
| `herdr-agy doctor`에서 `herdr` 누락 | `herdr` CLI 미설치 | `brew install herdr` 또는 `curl -fsSL https://herdr.dev/install.sh \| sh` 실행 |
| `Active workspace already exists` 오류 | 이전 세션의 `workspace.json` 잔존 | `herdr-agy down --project <dir>` 실행 후 재기동 |
| `wait` 타임아웃 발생 | 대상 모델 응답 지연 또는 프롬프트 대기 상태 | `--timeout 1200000`으로 상향 후 재대기 또는 해당 Pane 직접 확인 |
| 아티팩트 누락 오류 | 모델이 지정 경로 대신 stdout에만 출력 | `prompts/<role>.md`의 Output Path 확인 후 해당 역할 재위임 |
