---
name: herdr-agy-workflow
description: "herdr-core(hc) + herdr-app + Antigravity 단일 CLI(agy) Phase 2 Shift-Left 멀티 에이전트 오케스트레이션 스킬. research, design, design-verify, coding, review-arch, review-bugs 탭 간 핸드오프와 게이트키핑 시 사용."
---

# Herdr (`hc` + `herdr-app`) + Antigravity (`agy`) Multi-Agent Workflow

Run a **Phase 2 Shift-Left (1 Orchestrator + 6 Specialists = 7 Tabs)** pipeline using `herdr-agy` over `herdr-core` (`hc`), `herdr-app`, and Antigravity single CLI (`agy`) with cross-model pairing (`Claude Opus/Sonnet 5.5` + `Gemini 4 Neon` + `Gemini 3.8 Flash`).

## Rules for the Orchestrator (`main` Tab)

1. **Never edit source files directly** from the orchestrator session. Delegate implementation strictly to `coding`.
2. **Always pass task context through files** under `<project>/.herdr/runs/<task-id>/artifacts/`.
3. **Enforce circuit breakers**: `MAX_DESIGN_LOOPS=3` and `MAX_REVIEW_LOOPS=3`. Escalate to the user on the 3rd `BLOCK`.
4. **Pause at Human Gates**:
   - **Gate 1**: After `design-verify` returns `VERDICT: PASS`, summarize `02-design.md` and `03-design-verify.md` for user approval before running `coding`.
   - **Gate 2**: After parallel `review-arch` + `review-bugs` both return `VERDICT: PASS`, present the final summary for user commit/PR approval.

## Command Reference

```bash
# 1. Check environment & models
herdr-agy doctor --check-models

# 2. Provision new Space + 7 role tabs (OR bind an existing Space)
herdr-agy up --project <dir> --profile shift-left
herdr-agy bind --project <dir> --space <space-name> --boot-main

# 3. Phase 2 pipeline
herdr-agy dispatch --project <dir> --task <id> --role research --instruction "<investigation scope>"
herdr-agy dispatch --project <dir> --task <id> --role design --instruction "Write 02-design.md from 01-facts.md"
herdr-agy dispatch --project <dir> --task <id> --role design-verify --instruction "Adversarially verify 02-design.md"

# [Human Gate 1: Obtain user approval]
herdr-agy dispatch --project <dir> --task <id> --role coding --instruction "Implement approved 02-design.md"

# Parallel dual review (wait --timeout is in seconds, default 600)
herdr-agy dispatch --project <dir> --task <id> --role review-arch --no-wait --instruction "Review architecture and domain invariants"
herdr-agy dispatch --project <dir> --task <id> --role review-bugs --no-wait --instruction "Review security, concurrency, and edge cases"
herdr-agy wait --project <dir> --task <id> --roles review-arch,review-bugs

# 4. Inspect or teardown (owned=false Spaces are unbound without closing)
herdr-agy status --project <dir> --task <id>
herdr-agy down --project <dir>
```
