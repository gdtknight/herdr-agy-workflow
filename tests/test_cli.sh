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
  if grep -Fq -- "$pattern" "$file"; then
    printf '[PASS] %s\n' "$msg"
    PASS_COUNT=$((PASS_COUNT + 1))
  else
    printf '[FAIL] %s (pattern not found: %s in %s)\n' "$msg" "$pattern" "$file" >&2
    FAIL_COUNT=$((FAIL_COUNT + 1))
  fi
}

assert_not_contains() {
  local file="$1"
  local pattern="$2"
  local msg="$3"
  if ! grep -Fq -- "$pattern" "$file"; then
    printf '[PASS] %s\n' "$msg"
    PASS_COUNT=$((PASS_COUNT + 1))
  else
    printf '[FAIL] %s (unexpected pattern found: %s in %s)\n' "$msg" "$pattern" "$file" >&2
    FAIL_COUNT=$((FAIL_COUNT + 1))
  fi
}

TMP_DIR=$(mktemp -d)
trap 'rm -rf "$TMP_DIR"' EXIT

MOCK_BIN="$TMP_DIR/mock_bin"
MOCK_STATE="$TMP_DIR/mock_state"
TMP_PROJ="$TMP_DIR/proj_batch"
TMP_PROJ_BIND="$TMP_DIR/proj_bind"
TMP_PROJ_INT="$TMP_DIR/proj_interactive"
TMP_INSTALL_BIN="$TMP_DIR/bin_out"
TMP_INSTALL_TPL="$TMP_DIR/tpl_out"
mkdir -p "$MOCK_BIN" "$MOCK_STATE" "$TMP_PROJ" "$TMP_PROJ_BIND" "$TMP_PROJ_INT" "$TMP_INSTALL_BIN" "$TMP_INSTALL_TPL"
export MOCK_STATE

# Initial herdr-app ls state containing an existing user space with alias tab names
cat > "$MOCK_STATE/spaces.json" <<'EOF'
{
  "spaces": [
    {
      "id": "sp_existing",
      "name": "agents-usage-mac",
      "folder": "/Users/yong",
      "active": true,
      "tabs": [
        { "id": "tb1", "name": "main", "terminals": [{ "terminal": "t1", "pane": "p1" }] },
        { "id": "tb2", "name": "research", "terminals": [{ "terminal": "t2", "pane": "p2" }] },
        { "id": "tb3", "name": "design", "terminals": [{ "terminal": "t3", "pane": "p3" }] },
        { "id": "tb4", "name": "design-verity", "terminals": [{ "terminal": "t4", "pane": "p4" }] },
        { "id": "tb5", "name": "coding", "terminals": [{ "terminal": "t5", "pane": "p5" }] },
        { "id": "tb6", "name": "1st-review", "terminals": [{ "terminal": "t6", "pane": "p6" }] },
        { "id": "tb7", "name": "2nd-review", "terminals": [{ "terminal": "t7", "pane": "p7" }] },
        { "id": "tb8", "name": "test", "terminals": [{ "terminal": "t8", "pane": "p8" }] }
      ]
    }
  ],
  "recent": []
}
EOF
printf '10\n' > "$MOCK_STATE/seq"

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

# Mock herdr-app CLI
cat > "$MOCK_BIN/herdr-app" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
STATE_DIR="$MOCK_STATE"
LOG_FILE="$STATE_DIR/herdr_app.log"
printf '%s\n' "$*" >> "$LOG_FILE"

sub="${1:-}"
shift || true

case "$sub" in
  ls)
    cat "$STATE_DIR/spaces.json"
    ;;
  do)
    action="${1:-}"
    shift || true
    case "$action" in
      space.new)
        name="" folder="" tab="main"
        while [ "$#" -gt 0 ]; do
          case "$1" in
            --name) name="$2"; shift 2 ;;
            --folder) folder="$2"; shift 2 ;;
            --tab) tab="$2"; shift 2 ;;
            --focus) shift 2 ;;
            *) shift ;;
          esac
        done
        seq=$(cat "$STATE_DIR/seq")
        seq=$((seq + 1))
        printf '%s\n' "$seq" > "$STATE_DIR/seq"
        sp_id="sp_${seq}"
        tid="t${seq}"
        pid="p${seq}"
        printf '%s\n' "$sp_id" > "$STATE_DIR/last_space_id"
        jq \
          --arg sid "$sp_id" \
          --arg name "$name" \
          --arg folder "$folder" \
          --arg tab "$tab" \
          --arg tid "$tid" \
          --arg pid "$pid" \
          '.spaces += [{
            id: $sid,
            name: $name,
            folder: $folder,
            active: true,
            tabs: [{ id: ("tb_" + $tid), name: $tab, terminals: [{ terminal: $tid, pane: $pid }] }]
          }]' "$STATE_DIR/spaces.json" > "$STATE_DIR/spaces.json.tmp"
        mv "$STATE_DIR/spaces.json.tmp" "$STATE_DIR/spaces.json"
        printf '{"ok":true}\n'
        ;;
      tab.new)
        space="" name=""
        while [ "$#" -gt 0 ]; do
          case "$1" in
            --space) space="$2"; shift 2 ;;
            --name) name="$2"; shift 2 ;;
            --folder|--focus) shift 2 ;;
            *) shift ;;
          esac
        done
        seq=$(cat "$STATE_DIR/seq")
        seq=$((seq + 1))
        printf '%s\n' "$seq" > "$STATE_DIR/seq"
        tid="t${seq}"
        pid="p${seq}"
        jq \
          --arg sid "$space" \
          --arg name "$name" \
          --arg tid "$tid" \
          --arg pid "$pid" \
          '(.spaces[] | select(.id == $sid) | .tabs) += [{
            id: ("tb_" + $tid),
            name: $name,
            terminals: [{ terminal: $tid, pane: $pid }]
          }]' "$STATE_DIR/spaces.json" > "$STATE_DIR/spaces.json.tmp"
        mv "$STATE_DIR/spaces.json.tmp" "$STATE_DIR/spaces.json"
        printf '{"ok":true}\n'
        ;;
      space.close)
        printf '{"ok":true}\n'
        ;;
      *)
        printf 'mock herdr-app unknown action: %s\n' "$action" >&2
        exit 1
        ;;
    esac
    ;;
  *)
    printf 'mock herdr-app unknown cmd: %s\n' "$sub" >&2
    exit 1
    ;;
esac
EOF
chmod +x "$MOCK_BIN/herdr-app"

# Mock hc CLI
cat > "$MOCK_BIN/hc" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
STATE_DIR="$MOCK_STATE"
LOG_FILE="$STATE_DIR/hc.log"
printf '%s\n' "$*" >> "$LOG_FILE"

sub="${1:-}"
shift || true

case "$sub" in
  server)
    printf 'core mock-host running, pid 1234, up 10s\n'
    ;;
  send)
    term="${1:-}"
    text="${2:-}"
    if [ ! -f "$STATE_DIR/skip_artifact" ]; then
      prompt_path=$(printf '%s' "$text" | sed -nE "s/.*cat '([^']+)'.*/\1/p")
      if [ -n "$prompt_path" ] && [ -f "$prompt_path" ]; then
        artifact_path=$(sed -nE 's/^- \*\*Output Artifact Path\*\*: `([^`]+)`.*/\1/p' "$prompt_path" | head -n 1)
      else
        artifact_path=$(printf '%s' "$text" | sed -nE 's/.*Write output to ([^ ]+) .*/\1/p')
      fi
      if [ -n "${artifact_path:-}" ]; then
        mkdir -p "$(dirname "$artifact_path")"
        verdict="PASS"
        if [ -f "$STATE_DIR/verdict" ]; then
          verdict=$(cat "$STATE_DIR/verdict")
        fi
        printf 'VERDICT: %s\n\nMock artifact from %s\n' "$verdict" "$term" > "$artifact_path"
      fi
    fi
    printf '{"ok":true}\n'
    ;;
  wait)
    if [ -f "$STATE_DIR/force_timeout" ]; then
      exit 1
    fi
    printf '{"ok":true}\n'
    ;;
  *)
    printf 'mock hc unknown cmd: %s\n' "$sub" >&2
    exit 1
    ;;
esac
EOF
chmod +x "$MOCK_BIN/hc"

export PATH="$MOCK_BIN:$PATH"

printf '=== 1. Syntax Validation ===\n'
/bin/bash -n "$REPO_ROOT/bin/herdr-agy" "$REPO_ROOT/lib/common.sh" "$REPO_ROOT/lib/herdr_adapter.sh" "$REPO_ROOT/tests/test_cli.sh"
printf '[PASS] bash -n syntax check\n'
PASS_COUNT=$((PASS_COUNT + 1))

printf '=== 2. Doctor Check ===\n'
"$CLI" doctor --profile shift-left --check-models >/dev/null
assert_eq "0" "$?" "doctor --check-models exits 0 with mock hc/herdr-app/agy"

printf '=== 3. Dry-Run Up Check ===\n'
"$CLI" up --project "$TMP_PROJ" --dry-run >/dev/null 2>&1
if [ ! -d "$TMP_PROJ/.herdr" ]; then
  printf '[PASS] up --dry-run did not create .herdr directory\n'
  PASS_COUNT=$((PASS_COUNT + 1))
else
  printf '[FAIL] up --dry-run created .herdr directory\n' >&2
  FAIL_COUNT=$((FAIL_COUNT + 1))
fi

printf '=== 4. Full Phase 2 Provisioning (up) ===\n'
"$CLI" up --project "$TMP_PROJ" --profile shift-left >/dev/null
ws_file="$TMP_PROJ/.herdr/workspace.json"
assert_file_exists "$ws_file" "workspace.json created"
assert_eq "2" "$(jq -r '.version' "$ws_file")" "workspace schema version is 2"
assert_eq "herdr-core" "$(jq -r '.runtime' "$ws_file")" "runtime is herdr-core"
assert_eq "true" "$(jq -r '.owned' "$ws_file")" "up sets owned=true"
assert_eq "shift-left" "$(jq -r '.profile' "$ws_file")" "profile is shift-left"
assert_eq "7" "$(jq -r '.panes | length' "$ws_file")" "all 7 tabs provisioned"
assert_eq "t11" "$(jq -r '.panes.main.terminal_id' "$ws_file")" "main mapped to terminal t11"
assert_eq "claude-opus-5-5-high" "$(jq -r '.panes.design.model' "$ws_file")" "design model verified"
assert_eq "gemini-4-neon-high" "$(jq -r '.panes["review-bugs"].model' "$ws_file")" "review-bugs model verified"
assert_contains "$MOCK_STATE/hc.log" "agy --model 'claude-sonnet-5-5-high'" "main boots orchestrator via hc send"

printf '=== 5. Bind Existing Space (agents-usage-mac) ===\n'
"$CLI" bind --project "$TMP_PROJ_BIND" --space agents-usage-mac --profile shift-left --boot-main >/dev/null
bind_ws="$TMP_PROJ_BIND/.herdr/workspace.json"
assert_file_exists "$bind_ws" "bind created workspace.json"
assert_eq "false" "$(jq -r '.owned' "$bind_ws")" "bind sets owned=false"
assert_eq "sp_existing" "$(jq -r '.space_id' "$bind_ws")" "bind matched sp_existing"
assert_eq "t4" "$(jq -r '.panes["design-verify"].terminal_id' "$bind_ws")" "alias design-verity mapped to t4"
assert_eq "t6" "$(jq -r '.panes["review-arch"].terminal_id' "$bind_ws")" "alias 1st-review mapped to t6"
assert_eq "t7" "$(jq -r '.panes["review-bugs"].terminal_id' "$bind_ws")" "alias 2nd-review mapped to t7"

printf '=== 6. Batch Dispatch & Parallel Dual Review Wait ===\n'
"$CLI" dispatch --project "$TMP_PROJ" --task t-01 --role research --instruction "Investigate auth module" >/dev/null
assert_file_exists "$TMP_PROJ/.herdr/runs/t-01/prompts/research.md" "research prompt rendered"
assert_file_exists "$TMP_PROJ/.herdr/runs/t-01/artifacts/01-facts.md" "01-facts.md created"

"$CLI" dispatch --project "$TMP_PROJ" --task t-01 --role review-arch --no-wait --instruction "Check architecture" >/dev/null
"$CLI" dispatch --project "$TMP_PROJ" --task t-01 --role review-bugs --no-wait --instruction "Check bugs" >/dev/null
"$CLI" wait --project "$TMP_PROJ" --task t-01 --roles review-arch,review-bugs >/dev/null
assert_eq "0" "$?" "parallel wait succeeds for review-arch,review-bugs"
assert_contains "$MOCK_STATE/hc.log" "--timeout 600" "hc wait uses seconds timeout"

printf '=== 7. Circuit Breaker & Missing Artifact Guards ===\n'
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

printf '=== 8. Interactive Worker Mode Check ===\n'
"$CLI" up --project "$TMP_PROJ_INT" --profile mvp-4 --worker-mode interactive >/dev/null
assert_eq "interactive" "$(jq -r '.worker_mode' "$TMP_PROJ_INT/.herdr/workspace.json")" "interactive worker_mode recorded"
"$CLI" dispatch --project "$TMP_PROJ_INT" --task t-int --role research --instruction "Interactive research" >/dev/null
assert_contains "$MOCK_STATE/hc.log" "Read and execute" "interactive dispatch sent instruction via hc send"

printf '=== 9. Status & Down Ownership Guards ===\n'
"$CLI" status --project "$TMP_PROJ" --task t-01 >/dev/null
assert_eq "0" "$?" "status command succeeds"

"$CLI" down --project "$TMP_PROJ_BIND" >/dev/null
assert_not_contains "$MOCK_STATE/herdr_app.log" "space.close --id sp_existing" "down on owned=false did not close existing space"

"$CLI" down --project "$TMP_PROJ" >/dev/null
assert_contains "$MOCK_STATE/herdr_app.log" "space.close --id sp_11" "down on owned=true closed owned space"
if [ ! -f "$ws_file" ] && [ -d "$TMP_PROJ/.herdr/runs/t-01" ]; then
  printf '[PASS] down removed workspace.json while preserving run history\n'
  PASS_COUNT=$((PASS_COUNT + 1))
else
  printf '[FAIL] down state cleanup mismatch\n' >&2
  FAIL_COUNT=$((FAIL_COUNT + 1))
fi

printf '=== 10. Installers Check ===\n'
"$CLI" install-bin --dir "$TMP_INSTALL_BIN" >/dev/null
assert_eq "0" "$?" "install-bin exits 0"
if [ -L "$TMP_INSTALL_BIN/herdr-agy" ] && [ -x "$TMP_INSTALL_BIN/herdr-agy" ]; then
  printf '[PASS] install-bin created executable symlink\n'
  PASS_COUNT=$((PASS_COUNT + 1))
else
  printf '[FAIL] install-bin symlink missing or not executable\n' >&2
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

"$CLI" install-templates --profile full-8 --dir "$TMP_INSTALL_TPL" >/dev/null
for tpl in research design design-verify coding review-arch review-bugs test; do
  assert_file_exists "$TMP_INSTALL_TPL/${tpl}.md" "template installed (${tpl}.md)"
done
assert_contains "$TMP_INSTALL_TPL/design.md" "command: agy --model claude-opus-5-5-high" "design template embeds model command"

printf '\nSummary: %s passed, %s failed\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
