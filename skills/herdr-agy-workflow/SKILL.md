---
name: herdr-agy-workflow
description: "Herdr TUI(herdr) + optional herdr-app/hc + Antigravity 단일 CLI(agy) Phase 2 Shift-Left 자동화 멀티 에이전트 파이프라인 스킬. `herdr-agy run`으로 research → design ↔ design-verify → coding ↔ parallel review 자동 오케스트레이션 실행 시 사용."
---

# Herdr (`herdr` TUI / `herdr-app` / `hc`) + Antigravity (`agy`) Multi-Agent Workflow

Run the **Phase 2 Shift-Left (1 Orchestrator + 6 Specialists = 7 Tabs)** pipeline automatically via `herdr-agy run` over Herdr TUI (`herdr`), optional `herdr-app` GUI / `hc`, and Antigravity single CLI (`agy`).

## Preferred Entrypoint (`herdr-agy run`)

`herdr-agy run` automatically launches Herdr (`herdr` TUI on terminal/SSH, `herdr-app` GUI when already open/local desktop, or `hc`-only fallback) and provisions the 7-tab project workspace if none exists yet:

```bash
# 1. One-shot: auto-launch Herdr, setup workspace in <dir>, and run pipeline or open Herdr TUI
herdr-agy run <dir> --goal "<task goal>"
# Without --goal: auto-boots orchestrator `agy` in `main` tab (`--no-boot-main` to keep plain shell) and opens Herdr TUI/GUI:
herdr-agy run <dir>

# 2. Optional explicit workspace setup or GUI Space binding
herdr-agy up --project <dir> --profile shift-left   # or --tui / --gui / --headless
herdr-agy bind --project <dir> --space <space-name>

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
