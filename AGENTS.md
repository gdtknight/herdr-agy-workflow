# Herdr AGY Workflow Guidelines

단일 Antigravity CLI(`agy`)와 `herdr` 기반 Phase 2 Shift-Left 멀티 에이전트 오케스트레이션 저장소 지침.

---

## 1. 구현 규칙

- **macOS Bash 3.2+ 호환 유지**: `declare -A`, `mapfile`, `readarray`, `${var,,}` 등 Bash 4+ 전용 문법 금지.
- **JSON 입출력 일원화**: 모든 JSON 생성·파싱·갱신은 `jq` 사용 (`sed`/`awk` 문자열 치환 금지).
- **문서 문체**: 모든 마크다운 문서는 서술형 종결어미 및 1인칭 표현을 배제한 명사형·개조식 문장 유지.
- **외부 의존성 설치 금지**: `herdr` 미설치 시 자동 설치하지 않고 `herdr-agy doctor` 및 안내 메시지로 위임.

---

## 2. 디렉터리 구조

```text
herdr-agy-workflow/
├── bin/herdr-agy          # CLI 진입점 (doctor|up|dispatch|wait|status|down|install-skill)
├── lib/                   # 공용 유틸(common.sh) 및 herdr 래퍼(herdr_adapter.sh)
├── profiles/              # 프로파일 정의 (shift-left, mvp-4, full-8)
├── roles/                 # 역할별 단일 책임 프롬프트 템플릿
├── skills/                # Antigravity 오케스트레이터 스킬 (SKILL.md)
├── docs/WORKFLOW.md       # 상태 머신·핸드오프 계약·트러블슈팅 명세
└── tests/test_cli.sh      # Mock herdr/agy 기반 오프라인 E2E 테스트
```

---

## 3. 변경 검증 기준

- 정적 구문 검사: `bash -n bin/herdr-agy lib/common.sh lib/herdr_adapter.sh tests/test_cli.sh`
- E2E 테스트: `./tests/test_cli.sh` 전체 통과 확인 후 커밋
