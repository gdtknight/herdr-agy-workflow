---
name: herdr-agy-workflow
description: "herdr-core(hc) + optional herdr-app + Antigravity 단일 CLI(agy) Phase 2 Shift-Left 자동화 멀티 에이전트 파이프라인 스킬. `herdr-agy run`으로 research → design ↔ design-verify → coding ↔ parallel review 자동 오케스트레이션 실행 시 사용."
---

# Herdr (`hc` + optional `herdr-app`) + Antigravity (`agy`) Multi-Agent Workflow

Run the **Phase 2 Shift-Left (1 Orchestrator + 6 Specialists = 7 Terminals)** pipeline automatically via `herdr-agy run` over `herdr-core` (`hc`), optional `herdr-app` GUI, and Antigravity single CLI (`agy`).

## Preferred Entrypoint (`herdr-agy run`)

`herdr-agy up` automatically selects **headless `hc`-only mode** when `herdr-app` is absent (or when `--headless` is passed). Use `herdr-agy run` for fully automated loops (`design <-> design-verify`, `coding <-> parallel review`), live streaming (`stream_view.py`), and instant error detection:

```bash
# 1. Create workspace (auto headless/gui) or bind existing GUI Space
herdr-agy up --project <dir> --profile shift-left
# OR force headless / bind GUI space:
herdr-agy up --project <dir> --headless
herdr-agy bind --project <dir> --space <space-name>

# 2. Run automated pipeline (pauses once at Human Gate 1 before coding unless --auto-approve)
herdr-agy run --project <dir> --task <id> --goal "<task goal>"

# 3. Resume from a stage or run fully unattended
herdr-agy run --project <dir> --task <id> --from design --auto-approve
herdr-agy run --project <dir> --task <id> --from coding --until review

# 4. Inspect workers in pure terminal mode or teardown
herdr-agy logs research --project <dir> --lines 80
herdr-agy attach research --project <dir>
herdr-agy status --project <dir> --task <id>
herdr-agy down --project <dir>
```

## Single-Role Debug Dispatch

```bash
herdr-agy dispatch --project <dir> --task <id> --role <role> --instruction "<scope>"
herdr-agy wait --project <dir> --task <id> --roles review-arch,review-bugs
```
