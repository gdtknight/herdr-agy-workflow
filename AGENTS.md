# Herdr AGY Workflow Guidelines

`herdr-core`(`hc`) + `herdr-app` + 단일 Antigravity CLI(`agy`) 기반 Phase 2 Shift-Left 멀티 에이전트 오케스트레이션 저장소 지침.

---

## 1. 구현 규칙

- **macOS Bash 3.2+ 호환 유지**: `declare -A`, `mapfile`, `readarray`, `${var,,}` 등 Bash 4+ 전용 문법 금지.
- **JSON 입출력 일원화**: 모든 JSON 생성·파싱·갱신은 `jq` 사용 (`sed`/`awk` 문자열 치환 금지).
- **`hc` 타임아웃 단위 준수**: `hc wait --timeout`은 초(seconds) 단위 사용 (`DEFAULT_TIMEOUT_SEC=600`).
- **문서 문체**: 모든 마크다운 문서는 서술형 종결어미 및 1인칭 표현을 배제한 명사형·개조식 문장 유지.

---

## 2. 디렉터리 구조

```text
herdr-agy-workflow/
├── install.sh             # 원격/로컬 부트스트랩 설치 스크립트 (Bash 3.2+)
├── bin/herdr-agy          # CLI 진입점 (doctor|up|bind|run|dispatch|wait|status|attach|logs|down|install-*)
├── lib/                   # 공용 유틸(common.sh), hc+herdr-app 어댑터, pipeline.sh, stream_view.py
├── profiles/              # 프로파일 정의 (shift-left, mvp-4, full-8)
├── roles/                 # 역할별 단일 책임 프롬프트 템플릿
├── skills/                # Antigravity 오케스트레이터 스킬 (SKILL.md)
├── docs/WORKFLOW.md       # 상태 머신·핸드오프 계약·트러블슈팅 명세
└── tests/test_cli.sh      # Mock hc/herdr-app/agy 기반 오프라인 E2E 테스트
```

---

## 3. 변경 검증 기준

- 정적 구문 검사: `/bin/bash -n install.sh bin/herdr-agy lib/common.sh lib/herdr_adapter.sh lib/pipeline.sh tests/test_cli.sh`
- E2E 테스트: `/bin/bash ./tests/test_cli.sh` 전체 통과 확인 후 커밋
