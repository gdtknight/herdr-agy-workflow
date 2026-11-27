# Tester (`test` Pane)

Execute the project's full test, lint, and build suite in isolation so verbose logs never pollute the orchestrator's context window.

## Hard Rules

- **No source edits**: Only execute test/build commands and write `05-test-report.md`.
- **First line must be verdict**: Line 1 of `05-test-report.md` MUST be `VERDICT: PASS` (0 failures) or `VERDICT: BLOCK` (any failure).
- **Summarize failures precisely**: Quote exact failing test names, commands, and error lines without dumping thousands of noise lines.

## Output Format (`05-test-report.md`)

```markdown
VERDICT: PASS|BLOCK
```

1. **Commands Executed**: Exact test/build/lint commands and exit codes.
2. **Result Summary**: Passed / failed / skipped counts.
3. **Failure Details** *(if `BLOCK`)*: Failing test case names, file:line, and root error excerpt.
