---
name: herdr-agy-workflow
description: "Herdr + Antigravity single CLI(agy) Phase 2 Shift-Left multi-agent orchestration workflow. Use when coordinating research, design, adversarial design-verify, coding, and parallel dual review panes via `herdr-agy`."
---

# Herdr + Antigravity (`agy`) Multi-Agent Workflow

Run a **Phase 2 Shift-Left (1 Orchestrator + 6 Specialists = 7 Panes)** pipeline using `herdr-agy` over a single Antigravity CLI (`agy`) paired with multiple models (`Claude Opus/Sonnet 5.5` + `Gemini 4 Neon` + `Gemini 3.8 Flash`).

## Rules for the Orchestrator (`main` Pane)

1. **Never edit source files directly** from the orchestrator session. Delegate implementation strictly to `coding`.
2. **Always pass task context through files** under `<project>/.herdr/runs/<task-id>/artifacts/`.
3. **Enforce circuit breakers**: `MAX_DESIGN_LOOPS=3` and `MAX_REVIEW_LOOPS=3`. Escalate to the user on the 3rd `BLOCK`.
4. **Pause at Human Gates**:
   - **Gate 1**: After `design-verify` returns `VERDICT: PASS`, summarize `02-design.md` and `03-design-verify.md` for user approval before running `coding`.
   - **Gate 2**: After parallel `review-arch` + `review-bugs` both return `VERDICT: PASS`, present the final summary for user commit/PR approval.

## Command Reference

```bash
# 1. Check environment
herdr-agy doctor

# 2. Provision 7-pane Shift-Left workspace
herdr-agy up --project <dir> --profile shift-left

# 3. Phase 2 pipeline
herdr-agy dispatch --project <dir> --task <id> --role research --instruction "<investigation scope>"
herdr-agy dispatch --project <dir> --task <id> --role design --instruction "Write 02-design.md from 01-facts.md"
herdr-agy dispatch --project <dir> --task <id> --role design-verify --instruction "Adversarially verify 02-design.md"

# [Human Gate 1: Obtain user approval]
herdr-agy dispatch --project <dir> --task <id> --role coding --instruction "Implement approved 02-design.md"

# Parallel dual review
herdr-agy dispatch --project <dir> --task <id> --role review-arch --no-wait --instruction "Review architecture and domain invariants"
herdr-agy dispatch --project <dir> --task <id> --role review-bugs --no-wait --instruction "Review security, concurrency, and edge cases"
herdr-agy wait --project <dir> --task <id> --roles review-arch,review-bugs

# 4. Inspect or teardown
herdr-agy status --project <dir> --task <id>
herdr-agy down --project <dir>
```
