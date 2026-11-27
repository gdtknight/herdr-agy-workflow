#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT=$(cd "$(dirname "$0")/.." && pwd)
CLI="$REPO_ROOT/bin/herdr-agy"

PASS_COUNT=0
FAIL_COUNT=0

assert_eq() {
  local expected="$1"
  local actual="$2"
  local msg="$3"
  if [ "$expected" = "$actual" ]; then
    printf '[PASS] %s\n' "$msg"
    PASS_COUNT=$((PASS_COUNT + 1))
  else
    printf '[FAIL] %s (expected=%s, actual=%s)\n' "$msg" "$expected" "$actual" >&2
    FAIL_COUNT=$((FAIL_COUNT + 1))
  fi
}

assert_file_exists() {
  local path="$1"
  local msg="$2"
  if [ -f "$path" ]; then
    printf '[PASS] %s\n' "$msg"
    PASS_COUNT=$((PASS_COUNT + 1))
  else
    printf '[FAIL] %s (missing: %s)\n' "$msg" "$path" >&2
    FAIL_COUNT=$((FAIL_COUNT + 1))
  fi
}

assert_contains() {
  local file="$1"
  local pattern="$2"
  local msg="$3"
  if grep -Fq "$pattern" "$file"; then
    printf '[PASS] %s\n' "$msg"
    PASS_COUNT=$((PASS_COUNT + 1))
  else
    printf '[FAIL] %s (pattern not found: %s in %s)\n' "$msg" "$pattern" "$file" >&2
    FAIL_COUNT=$((FAIL_COUNT + 1))
  fi
}

TMP_DIR=$(mktemp -d)
trap 'rm -rf "$TMP_DIR"' EXIT

MOCK_BIN="$TMP_DIR/mock_bin"
MOCK_STATE="$TMP_DIR/mock_state"
TMP_PROJ="$TMP_DIR/proj_batch"
TMP_PROJ_INT="$TMP_DIR/proj_interactive"
mkdir -p "$MOCK_BIN" "$MOCK_STATE" "$TMP_PROJ" "$TMP_PROJ_INT"
printf '1\n' > "$MOCK_STATE/pane_seq"

# Mock agy CLI
cat > "$MOCK_BIN/agy" <<'EOF'
#!/usr/bin/env bash
if [ "${1:-}" = "models" ]; then
  cat <<'MODELS'
claude-sonnet-5-5-high
claude-opus-5-5-high
gemini-4-neon-high
gemini-3.8-flash-high
MODELS
  exit 0
fi
printf 'mock agy invoked: %s\n' "$*"
EOF
chmod +x "$MOCK_BIN/agy"

export MOCK_STATE

# Mock herdr CLI
cat > "$MOCK_BIN/herdr" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
STATE_DIR="$MOCK_STATE"
LOG_FILE="$STATE_DIR/herdr_calls.log"
printf '%s\n' "$*" >> "$LOG_FILE"

cmd="${1:-}"
sub="${2:-}"
shift 2 || true

case "$cmd:$sub" in
  workspace:create)
    printf '{"ok":true,"result":{"workspace":{"workspace_id":"ws-1"},"root_pane":{"pane_id":"ws-1:p1"}}}\n'
    ;;
  workspace:close)
    printf '{"ok":true}\n'
    ;;
  pane:split)
    seq=$(cat "$STATE_DIR/pane_seq")
    seq=$((seq + 1))
    printf '%s\n' "$seq" > "$STATE_DIR/pane_seq"
    printf '{"ok":true,"result":{"pane":{"pane_id":"ws-1:p%s"}}}\n' "$seq"
    ;;
  pane:rename)
    printf '{"ok":true}\n'
    ;;
  pane:run)
    pane_id="${1:-}"
    run_cmd="${2:-}"
    if [ ! -f "$STATE_DIR/skip_artifact" ]; then
      prompt_path=$(printf '%s' "$run_cmd" | sed -nE "s/.*cat '([^']+)'.*/\1/p")
      if [ -n "$prompt_path" ] && [ -f "$prompt_path" ]; then
        artifact_path=$(sed -nE 's/^- \*\*Output Artifact Path\*\*: `([^`]+)`.*/\1/p' "$prompt_path" | head -n 1)
        if [ -n "$artifact_path" ]; then
          mkdir -p "$(dirname "$artifact_path")"
          verdict="PASS"
          if [ -f "$STATE_DIR/verdict" ]; then
            verdict=$(cat "$STATE_DIR/verdict")
          fi
          printf 'VERDICT: %s\n\nMock artifact for %s\n' "$verdict" "$pane_id" > "$artifact_path"
        fi
      fi
    fi
    printf '{"ok":true}\n'
    ;;
  pane:send-text)
    pane_id="${1:-}"
    text="${2:-}"
    if [ ! -f "$STATE_DIR/skip_artifact" ]; then
      artifact_path=$(printf '%s' "$text" | sed -nE 's/.*Write output to ([^ ]+) .*/\1/p')
      if [ -n "$artifact_path" ]; then
        mkdir -p "$(dirname "$artifact_path")"
        printf 'VERDICT: PASS\n\nMock interactive artifact\n' > "$artifact_path"
      fi
    fi
    printf '{"ok":true}\n'
    ;;
  pane:send-keys)
    printf '{"ok":true}\n'
    ;;
  pane:wait-output)
    if [ -f "$STATE_DIR/force_timeout" ]; then
      exit 1
    fi
    printf '{"ok":true}\n'
    ;;
  *)
    printf 'mock herdr unexpected: %s %s\n' "$cmd" "$sub" >&2
    exit 1
    ;;
esac
EOF
chmod +x "$MOCK_BIN/herdr"

export PATH="$MOCK_BIN:$PATH"

printf '=== 1. Syntax Validation ===\n'
bash -n "$REPO_ROOT/bin/herdr-agy" "$REPO_ROOT/lib/common.sh" "$REPO_ROOT/lib/herdr_adapter.sh" "$REPO_ROOT/tests/test_cli.sh"
printf '[PASS] bash -n syntax check\n'
PASS_COUNT=$((PASS_COUNT + 1))

printf '=== 2. Doctor Check ===\n'
doc_out=$("$CLI" doctor --profile shift-left --check-models)
printf '%s\n' "$doc_out"
assert_eq "0" "$?" "doctor --check-models exits 0 with mock tools"

printf '=== 3. Dry-Run Up Check ===\n'
"$CLI" up --project "$TMP_PROJ" --dry-run >/dev/null 2>&1
if [ ! -d "$TMP_PROJ/.herdr" ]; then
  printf '[PASS] up --dry-run did not create .herdr directory\n'
  PASS_COUNT=$((PASS_COUNT + 1))
else
  printf '[FAIL] up --dry-run created .herdr directory\n' >&2
  FAIL_COUNT=$((FAIL_COUNT + 1))
fi

printf '=== 4. Full Phase 2 Provisioning (shift-left) ===\n'
"$CLI" up --project "$TMP_PROJ" --profile shift-left >/dev/null
ws_file="$TMP_PROJ/.herdr/workspace.json"
assert_file_exists "$ws_file" "workspace.json created"
assert_eq "shift-left" "$(jq -r '.profile' "$ws_file")" "profile is shift-left"
assert_eq "batch" "$(jq -r '.worker_mode' "$ws_file")" "worker_mode defaults to batch"
assert_eq "7" "$(jq -r '.panes | length' "$ws_file")" "all 7 panes provisioned"
assert_eq "claude-sonnet-5-5-high" "$(jq -r '.panes.main.model' "$ws_file")" "main model verified"
assert_eq "claude-opus-5-5-high" "$(jq -r '.panes.design.model' "$ws_file")" "design model verified"
assert_eq "gemini-4-neon-high" "$(jq -r '.panes["design-verify"].model' "$ws_file")" "design-verify model verified"
assert_eq "gemini-3.8-flash-high" "$(jq -r '.panes.coding.model' "$ws_file")" "coding model verified"
assert_eq "claude-sonnet-5-5-high" "$(jq -r '.panes["review-arch"].model' "$ws_file")" "review-arch model verified"
assert_eq "gemini-4-neon-high" "$(jq -r '.panes["review-bugs"].model' "$ws_file")" "review-bugs model verified"

for role in main research design design-verify coding review-arch review-bugs; do
  assert_contains "$MOCK_STATE/herdr_calls.log" "pane rename" "pane rename logged ($role)"
done
assert_contains "$MOCK_STATE/herdr_calls.log" "agy --model 'claude-sonnet-5-5-high'" "main boots orchestrator model"

printf '=== 5. Batch Dispatch & Parallel Dual Review Wait ===\n'
"$CLI" dispatch --project "$TMP_PROJ" --task t-01 --role research --instruction "Investigate auth module" >/dev/null
assert_file_exists "$TMP_PROJ/.herdr/runs/t-01/prompts/research.md" "research prompt rendered"
assert_file_exists "$TMP_PROJ/.herdr/runs/t-01/artifacts/01-facts.md" "01-facts.md created"

"$CLI" dispatch --project "$TMP_PROJ" --task t-01 --role review-arch --no-wait --instruction "Check architecture" >/dev/null
"$CLI" dispatch --project "$TMP_PROJ" --task t-01 --role review-bugs --no-wait --instruction "Check bugs" >/dev/null
wait_out=$("$CLI" wait --project "$TMP_PROJ" --task t-01 --roles review-arch,review-bugs)
printf '%s\n' "$wait_out"
assert_eq "0" "$?" "parallel wait succeeds for review-arch,review-bugs"

printf '=== 6. Circuit Breaker & Missing Artifact Guards ===\n'
"$CLI" dispatch --project "$TMP_PROJ" --task t-01 --role design-verify --instruction "Round 1" >/dev/null
"$CLI" dispatch --project "$TMP_PROJ" --task t-01 --role design-verify --instruction "Round 2" >/dev/null
"$CLI" dispatch --project "$TMP_PROJ" --task t-01 --role design-verify --instruction "Round 3" >/dev/null
if "$CLI" dispatch --project "$TMP_PROJ" --task t-01 --role design-verify --instruction "Round 4" >/dev/null 2>&1; then
  printf '[FAIL] circuit breaker did not block 4th design-verify loop\n' >&2
  FAIL_COUNT=$((FAIL_COUNT + 1))
else
  printf '[PASS] circuit breaker blocked 4th design-verify loop\n'
  PASS_COUNT=$((PASS_COUNT + 1))
fi
"$CLI" dispatch --project "$TMP_PROJ" --task t-01 --role design-verify --force --instruction "Forced round 4" >/dev/null
assert_eq "0" "$?" "circuit breaker allows --force override"

touch "$MOCK_STATE/skip_artifact"
"$CLI" dispatch --project "$TMP_PROJ" --task t-01 --role coding --no-wait --instruction "Missing artifact test" >/dev/null
if "$CLI" wait --project "$TMP_PROJ" --task t-01 --roles coding >/dev/null 2>&1; then
  printf '[FAIL] wait did not fail when artifact missing\n' >&2
  FAIL_COUNT=$((FAIL_COUNT + 1))
else
  printf '[PASS] wait failed cleanly when artifact missing\n'
  PASS_COUNT=$((PASS_COUNT + 1))
fi
rm -f "$MOCK_STATE/skip_artifact"

printf '=== 7. Interactive Worker Mode Check ===\n'
"$CLI" up --project "$TMP_PROJ_INT" --profile mvp-4 --worker-mode interactive >/dev/null
assert_eq "interactive" "$(jq -r '.worker_mode' "$TMP_PROJ_INT/.herdr/workspace.json")" "interactive worker_mode recorded"
"$CLI" dispatch --project "$TMP_PROJ_INT" --task t-int --role research --instruction "Interactive research" >/dev/null
assert_contains "$MOCK_STATE/herdr_calls.log" "pane send-text" "interactive dispatch used send-text"
assert_contains "$MOCK_STATE/herdr_calls.log" "pane send-keys" "interactive dispatch used send-keys"

printf '=== 8. Status, Teardown & Skill Installation ===\n'
status_out=$("$CLI" status --project "$TMP_PROJ" --task t-01)
assert_eq "0" "$?" "status command succeeds"
"$CLI" down --project "$TMP_PROJ" >/dev/null
assert_contains "$MOCK_STATE/herdr_calls.log" "workspace close ws-1" "down invoked workspace close"
if [ ! -f "$ws_file" ] && [ -d "$TMP_PROJ/.herdr/runs/t-01" ]; then
  printf '[PASS] down removed workspace.json while preserving run history\n'
  PASS_COUNT=$((PASS_COUNT + 1))
else
  printf '[FAIL] down state cleanup mismatch\n' >&2
  FAIL_COUNT=$((FAIL_COUNT + 1))
fi

"$CLI" install-skill --target "$TMP_PROJ" >/dev/null
if [ -L "$TMP_PROJ/.agents/skills/herdr-agy-workflow/SKILL.md" ] && [ -f "$TMP_PROJ/.agents/skills/herdr-agy-workflow/SKILL.md" ]; then
  printf '[PASS] install-skill created valid symlink\n'
  PASS_COUNT=$((PASS_COUNT + 1))
else
  printf '[FAIL] install-skill symlink missing or broken\n' >&2
  FAIL_COUNT=$((FAIL_COUNT + 1))
fi

printf '\nSummary: %s passed, %s failed\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
