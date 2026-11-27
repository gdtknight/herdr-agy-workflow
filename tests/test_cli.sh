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
MOCK_BIN_HL="$TMP_DIR/mock_bin_headless"
MOCK_STATE="$TMP_DIR/mock_state"
TMP_PROJ="$TMP_DIR/proj_batch"
TMP_PROJ_BIND="$TMP_DIR/proj_bind"
TMP_PROJ_INT="$TMP_DIR/proj_interactive"
TMP_PROJ_PIPE="$TMP_DIR/proj_pipeline"
TMP_PROJ_RETRY="$TMP_DIR/proj_retry"
TMP_PROJ_HL="$TMP_DIR/proj_headless"
TMP_INSTALL_BIN="$TMP_DIR/bin_out"
TMP_INSTALL_TPL="$TMP_DIR/tpl_out"
mkdir -p "$MOCK_BIN" "$MOCK_BIN_HL" "$MOCK_STATE" "$TMP_PROJ" "$TMP_PROJ_BIND" "$TMP_PROJ_INT" "$TMP_PROJ_PIPE" "$TMP_PROJ_RETRY" "$TMP_PROJ_HL" "$TMP_INSTALL_BIN" "$TMP_INSTALL_TPL"
export MOCK_STATE
export HERDR_AGY_NO_NOTIFY=1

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

# Mock agy CLI emitting valid stream-json when requested
cat > "$MOCK_BIN/agy" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
if [ "${1:-}" = "models" ]; then
  cat <<'MODELS'
claude-sonnet-5-5-high
claude-opus-5-5-high
gemini-4-neon-high
gemini-3.8-flash-high
MODELS
  exit 0
fi

STATE_DIR="$MOCK_STATE"
model="mock"
prompt=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    --model) model="$2"; shift 2 ;;
    --output-format|--mode) shift 2 ;;
    -p) prompt="$2"; shift 2 ;;
    --sandbox|--dangerously-skip-permissions) shift ;;
    -i) shift 2 ;;
    *) shift ;;
  esac
done

printf '{"event":"init","init":{"model":"%s","cwd":"%s"}}\n' "$model" "$(pwd)"
printf '{"event":"step_update","step_update":{"step_type":"tool","state":"ACTIVE","tool_name":"write_file","tool_info":{"parameters":{"Path":"artifact.md"}}}}\n'
printf '{"event":"step_update","step_update":{"step_type":"tool","state":"DONE","tool_name":"write_file","duration_seconds":0.1}}\n'

if [ -f "$STATE_DIR/fail_worker" ]; then
  printf '{"event":"result","result":{"status":"FAILED","num_turns":1,"duration_seconds":0.2,"usage":{"total_tokens":42}}}\n'
  exit 1
fi

if [ ! -f "$STATE_DIR/skip_artifact" ]; then
  artifact_path=$(printf '%s\n' "$prompt" | sed -nE 's/^- \*\*Output Artifact Path\*\*: `([^`]+)`.*/\1/p' | head -n 1)
  role=$(printf '%s\n' "$prompt" | sed -nE 's/^- \*\*Role\*\*: `([^`]+)`.*/\1/p' | head -n 1)
  if [ -n "$artifact_path" ]; then
    mkdir -p "$(dirname "$artifact_path")"
    count_file="$STATE_DIR/count_${role}"
    cnt=0
    if [ -f "$count_file" ]; then
      cnt=$(cat "$count_file")
    fi
    cnt=$((cnt + 1))
    printf '%s\n' "$cnt" > "$count_file"

    verdict="PASS"
    if [ -f "$STATE_DIR/block_once_${role}" ]; then
      verdict="BLOCK"
      rm -f "$STATE_DIR/block_once_${role}"
    elif [ -f "$STATE_DIR/verdict" ]; then
      verdict=$(cat "$STATE_DIR/verdict")
    fi
    printf 'VERDICT: %s\n\nMock artifact for %s (run #%s)\n' "$verdict" "$role" "$cnt" > "$artifact_path"
  fi
fi

printf '{"event":"step_update","step_update":{"step_type":"agent_response","state":"ACTIVE","text_delta":"done\n"}}\n'
printf '{"event":"result","result":{"status":"SUCCESS","num_turns":2,"duration_seconds":0.3,"usage":{"total_tokens":100}}}\n'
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
      space.close|space.select|pane.focus)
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

# Mock hc CLI: executes batch commands realistically via zsh/bash so stream_view.py and .exit files run end-to-end!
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
  run)
    seq=$(cat "$STATE_DIR/seq")
    seq=$((seq + 1))
    printf '%s\n' "$seq" > "$STATE_DIR/seq"
    printf '{"address":"t%s","state":"live"}\n' "$seq"
    ;;
  kill|rm|attach)
    printf '{"ok":true}\n'
    ;;
  read)
    term="${1:-}"
    shift || true
    while [ "$#" -gt 0 ]; do
      case "$1" in
        --lines) shift 2 ;;
        *) term="$1"; shift ;;
      esac
    done
    if [ -f "$STATE_DIR/term_${term}.out" ]; then
      cat "$STATE_DIR/term_${term}.out"
    else
      printf 'mock screen for %s\n' "$term"
    fi
    ;;
  send)
    term="${1:-}"
    text="${2:-}"
    case "$text" in
      *"--output-format stream-json"*)
        # Execute the real worker pipeline (mock agy -> real stream_view.py -> real .exit file)
        /bin/bash -c "$text" > "$STATE_DIR/term_${term}.out" 2>&1 || true
        ;;
      *"Read and execute"*)
        if [ ! -f "$STATE_DIR/skip_artifact" ]; then
          artifact_path=$(printf '%s' "$text" | sed -nE 's/.*Write output to ([^ ]+) .*/\1/p')
          if [ -n "$artifact_path" ]; then
            mkdir -p "$(dirname "$artifact_path")"
            printf 'VERDICT: PASS\n\nMock interactive artifact\n' > "$artifact_path"
          fi
        fi
        printf 'DONE\n' > "$STATE_DIR/term_${term}.out"
        ;;
      *)
        printf '%s\n' "$text" > "$STATE_DIR/term_${term}.out"
        ;;
    esac
    printf '{"ok":true}\n'
    ;;
  wait)
    term="${1:-}"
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

printf '=== 1. Syntax & Python Compilation ===\n'
/bin/bash -n "$REPO_ROOT/install.sh" "$REPO_ROOT/bin/herdr-agy" "$REPO_ROOT/lib/common.sh" "$REPO_ROOT/lib/herdr_adapter.sh" "$REPO_ROOT/lib/pipeline.sh" "$REPO_ROOT/tests/test_cli.sh"
python3 -m py_compile "$REPO_ROOT/lib/stream_view.py"
printf '[PASS] syntax and py_compile checks\n'
PASS_COUNT=$((PASS_COUNT + 1))

printf '=== 2. stream_view.py Unit Tests ===\n'
sv_ok=$(printf '%s\n%s\n%s\n' \
  '{"event":"init","init":{"model":"gemini-3.8-flash-high","cwd":"/tmp"}}' \
  '{"event":"step_update","step_update":{"step_type":"tool","state":"ACTIVE","tool_name":"read_file","tool_info":{"parameters":{"Path":"a.md"}}}}' \
  '{"event":"result","result":{"status":"SUCCESS","num_turns":1,"duration_seconds":1.2,"usage":{"total_tokens":50}}}' \
  | python3 "$REPO_ROOT/lib/stream_view.py" --role research --log "$TMP_DIR/sv_ok.jsonl")
assert_eq "0" "$?" "stream_view.py exits 0 on SUCCESS"
printf '%s\n' "$sv_ok" > "$TMP_DIR/sv_ok.txt"
assert_contains "$TMP_DIR/sv_ok.txt" "[research] > read_file: a.md" "stream_view.py prints active tool preview"
assert_contains "$TMP_DIR/sv_ok.txt" "RESULT status=SUCCESS" "stream_view.py prints result summary"
assert_file_exists "$TMP_DIR/sv_ok.jsonl" "stream_view.py writes raw NDJSON log"

if printf '{"event":"result","result":{"status":"FAILED","num_turns":1}}\n' \
  | python3 "$REPO_ROOT/lib/stream_view.py" --role coding >/dev/null; then
  printf '[FAIL] stream_view.py should exit non-zero on FAILED result\n' >&2
  FAIL_COUNT=$((FAIL_COUNT + 1))
else
  printf '[PASS] stream_view.py exits 1 on FAILED result\n'
  PASS_COUNT=$((PASS_COUNT + 1))
fi

printf '=== 3. Doctor & Dry-Run Up Checks ===\n'
"$CLI" doctor --profile shift-left --check-models >/dev/null
assert_eq "0" "$?" "doctor --check-models exits 0"
"$CLI" up --project "$TMP_PROJ" --dry-run >/dev/null 2>&1
if [ ! -d "$TMP_PROJ/.herdr" ]; then
  printf '[PASS] up --dry-run did not create .herdr directory\n'
  PASS_COUNT=$((PASS_COUNT + 1))
else
  printf '[FAIL] up --dry-run created .herdr directory\n' >&2
  FAIL_COUNT=$((FAIL_COUNT + 1))
fi

printf '=== 4. Full Phase 2 Provisioning (up) & Bind ===\n'
"$CLI" up --project "$TMP_PROJ" --profile shift-left >/dev/null
ws_file="$TMP_PROJ/.herdr/workspace.json"
assert_file_exists "$ws_file" "workspace.json created"
assert_eq "7" "$(jq -r '.panes | length' "$ws_file")" "all 7 tabs provisioned"
assert_not_contains "$MOCK_STATE/hc.log" "agy --model 'claude-sonnet-5-5-high' --mode" "up default prints run hint instead of blocking interactive agy"

"$CLI" bind --project "$TMP_PROJ_BIND" --space agents-usage-mac --profile shift-left >/dev/null
assert_eq "false" "$(jq -r '.owned' "$TMP_PROJ_BIND/.herdr/workspace.json")" "bind sets owned=false"

printf '=== 5. Automated Pipeline Happy Path (herdr-agy run --auto-approve) ===\n'
"$CLI" up --project "$TMP_PROJ_PIPE" --profile shift-left >/dev/null
"$CLI" run --project "$TMP_PROJ_PIPE" --task p-happy --goal "Implement feature X" --auto-approve >/dev/null
assert_eq "0" "$?" "herdr-agy run happy path exits 0"
for art in 01-facts.md 02-design.md 03-design-verify.md 04-coding-summary.md 04-review-arch.md 04-review-bugs.md; do
  assert_file_exists "$TMP_PROJ_PIPE/.herdr/runs/p-happy/artifacts/$art" "pipeline generated $art"
done
assert_file_exists "$TMP_PROJ_PIPE/.herdr/runs/p-happy/logs/research.jsonl" "stream log saved (research.jsonl)"
assert_eq "0" "$(cat "$TMP_PROJ_PIPE/.herdr/runs/p-happy/logs/research.exit")" "exit code file recorded 0"

printf '=== 6. Auto-Retry Loops (design-verify BLOCK -> PASS, review-bugs BLOCK -> PASS) ===\n'
rm -f "$MOCK_STATE"/count_*
touch "$MOCK_STATE/block_once_design-verify" "$MOCK_STATE/block_once_review-bugs"
"$CLI" up --project "$TMP_PROJ_RETRY" --profile shift-left >/dev/null
"$CLI" run --project "$TMP_PROJ_RETRY" --task p-retry --goal "Test auto-retry loops" --auto-approve >/dev/null
assert_eq "0" "$?" "pipeline recovered from design-verify and review-bugs BLOCKs"
assert_eq "2" "$(cat "$MOCK_STATE/count_design")" "design auto-revised to 2 runs"
assert_eq "2" "$(cat "$MOCK_STATE/count_design-verify")" "design-verify ran twice"
assert_eq "2" "$(cat "$MOCK_STATE/count_coding")" "coding auto-fixed to 2 runs"
assert_eq "2" "$(cat "$MOCK_STATE/count_review-bugs")" "review-bugs ran twice"

printf '=== 7. Partial Resume (--from design --until design-verify) ===\n'
rm -f "$MOCK_STATE"/count_*
"$CLI" run --project "$TMP_PROJ_RETRY" --task p-partial --from design --until design-verify >/dev/null
assert_eq "0" "$?" "partial run (--from design --until design-verify) exits 0"
if [ ! -f "$MOCK_STATE/count_research" ] && [ ! -f "$MOCK_STATE/count_coding" ]; then
  printf '[PASS] partial run skipped research and coding\n'
  PASS_COUNT=$((PASS_COUNT + 1))
else
  printf '[FAIL] partial run executed out-of-range stages\n' >&2
  FAIL_COUNT=$((FAIL_COUNT + 1))
fi

printf '=== 8. Instant BLOCKED Failure Detection & Circuit Breaker ===\n'
touch "$MOCK_STATE/fail_worker"
if "$CLI" dispatch --project "$TMP_PROJ" --task t-fail --role research --instruction "Should fail fast" >/dev/null 2>&1; then
  printf '[FAIL] dispatch should fail when worker exits 1\n' >&2
  FAIL_COUNT=$((FAIL_COUNT + 1))
else
  printf '[PASS] dispatch failed immediately on worker exit 1\n'
  PASS_COUNT=$((PASS_COUNT + 1))
fi
assert_eq "1" "$(cat "$TMP_PROJ/.herdr/runs/t-fail/logs/research.exit")" "exit file captured 1 on failure"
rm -f "$MOCK_STATE/fail_worker"

"$CLI" dispatch --project "$TMP_PROJ" --task t-cb --role design-verify --instruction "R1" >/dev/null
"$CLI" dispatch --project "$TMP_PROJ" --task t-cb --role design-verify --instruction "R2" >/dev/null
"$CLI" dispatch --project "$TMP_PROJ" --task t-cb --role design-verify --instruction "R3" >/dev/null
if "$CLI" dispatch --project "$TMP_PROJ" --task t-cb --role design-verify --instruction "R4" >/dev/null 2>&1; then
  printf '[FAIL] circuit breaker did not block 4th design-verify loop\n' >&2
  FAIL_COUNT=$((FAIL_COUNT + 1))
else
  printf '[PASS] circuit breaker blocked 4th design-verify loop\n'
  PASS_COUNT=$((PASS_COUNT + 1))
fi

printf '=== 9. Down Ownership & Installers ===\n'
"$CLI" down --project "$TMP_PROJ_BIND" >/dev/null
assert_not_contains "$MOCK_STATE/herdr_app.log" "space.close --id sp_existing" "down on owned=false preserved existing space"
"$CLI" down --project "$TMP_PROJ" >/dev/null
assert_contains "$MOCK_STATE/herdr_app.log" "space.close --id sp_11" "down on owned=true closed owned space"

"$CLI" install-bin --dir "$TMP_INSTALL_BIN" >/dev/null
"$CLI" install-skill --target "$TMP_PROJ" >/dev/null
"$CLI" install-templates --profile full-8 --dir "$TMP_INSTALL_TPL" >/dev/null
assert_file_exists "$TMP_INSTALL_TPL/design.md" "template installed (design.md)"

printf '=== 10. Zero-GUI Headless Mode (hc-only, no herdr-app in PATH) ===\n'
TMP_HOME_HL="$TMP_DIR/home_hl"
mkdir -p "$TMP_HOME_HL"
ln -sf "$MOCK_BIN/hc" "$MOCK_BIN_HL/hc"
ln -sf "$MOCK_BIN/agy" "$MOCK_BIN_HL/agy"
ln -sf "$(command -v git)" "$MOCK_BIN_HL/git"
HL_PATH="$MOCK_BIN_HL:/usr/bin:/bin"

hl_doc=$(HOME="$TMP_HOME_HL" PATH="$HL_PATH" "$CLI" doctor --profile shift-left --check-models)
assert_eq "0" "$?" "headless doctor --check-models exits 0 without herdr-app"
printf '%s\n' "$hl_doc" > "$TMP_DIR/hl_doc.txt"
assert_contains "$TMP_DIR/hl_doc.txt" "[OPT]  herdr-app" "headless doctor marks herdr-app optional"

HOME="$TMP_HOME_HL" PATH="$HL_PATH" "$CLI" up --project "$TMP_PROJ_HL" >/dev/null
hl_ws="$TMP_PROJ_HL/.herdr/workspace.json"
assert_file_exists "$hl_ws" "headless up created workspace.json"
assert_eq "headless" "$(jq -r '.ui_mode' "$hl_ws")" "headless up auto-selected ui_mode=headless"
assert_eq "7" "$(jq -r '.panes | length' "$hl_ws")" "headless up spawned 7 hc terminals"

HOME="$TMP_HOME_HL" PATH="$HL_PATH" "$CLI" run --project "$TMP_PROJ_HL" --task hl-01 --goal "Headless pipeline test" --auto-approve >/dev/null
assert_eq "0" "$?" "headless pipeline run exits 0"
for art in 01-facts.md 02-design.md 03-design-verify.md 04-coding-summary.md 04-review-arch.md 04-review-bugs.md; do
  assert_file_exists "$TMP_PROJ_HL/.herdr/runs/hl-01/artifacts/$art" "headless pipeline generated $art"
done

hl_logs=$(HOME="$TMP_HOME_HL" PATH="$HL_PATH" "$CLI" logs research --project "$TMP_PROJ_HL" --lines 20)
assert_eq "0" "$?" "headless logs command succeeds"
printf '%s\n' "$hl_logs" > "$TMP_DIR/hl_logs.txt"
assert_contains "$TMP_DIR/hl_logs.txt" "[research] > write_file" "headless logs shows live stream_view output"

HOME="$TMP_HOME_HL" PATH="$HL_PATH" "$CLI" down --project "$TMP_PROJ_HL" >/dev/null
assert_contains "$MOCK_STATE/hc.log" "kill " "headless down invoked hc kill"
assert_contains "$MOCK_STATE/hc.log" "rm " "headless down invoked hc rm"
if [ ! -f "$hl_ws" ] && [ -d "$TMP_PROJ_HL/.herdr/runs/hl-01" ]; then
  printf '[PASS] headless down removed workspace.json and preserved run history\n'
  PASS_COUNT=$((PASS_COUNT + 1))
else
  printf '[FAIL] headless down cleanup mismatch\n' >&2
  FAIL_COUNT=$((FAIL_COUNT + 1))
fi

printf '=== 11. install.sh Dry-Run, PATH Fallback & Isolated HOME Test ===\n'
TMP_HOME_DRY="$TMP_DIR/home_dry"
TMP_HOME_LIVE="$TMP_DIR/home_live"
mkdir -p "$TMP_HOME_DRY" "$TMP_HOME_LIVE"

HOME="$TMP_HOME_DRY" PATH="/usr/bin:/bin" /bin/bash "$REPO_ROOT/install.sh" --dry-run > "$TMP_DIR/install_dry_nohc.txt"
assert_eq "0" "$?" "install.sh --dry-run exits 0 when herdr and agy are missing"
assert_contains "$TMP_DIR/install_dry_nohc.txt" "https://herdr.dev/install.sh" "install.sh --dry-run uses herdr.dev/install.sh for Herdr TUI"
assert_contains "$TMP_DIR/install_dry_nohc.txt" "https://antigravity.google/cli/install.sh" "install.sh --dry-run uses antigravity.google/cli/install.sh"

HOME="$TMP_HOME_DRY" PATH="/usr/bin:/bin" /bin/bash "$REPO_ROOT/install.sh" --dry-run --with-hc > "$TMP_DIR/install_dry_with_hc.txt"
assert_eq "0" "$?" "install.sh --dry-run --with-hc exits 0"
assert_contains "$TMP_DIR/install_dry_with_hc.txt" "https://releases.herdr.dev/core/install.sh" "install.sh --dry-run --with-hc uses releases.herdr.dev/core/install.sh"

HOME="$TMP_HOME_DRY" PATH="/usr/bin:/bin" /bin/bash "$REPO_ROOT/install.sh" --dry-run --skip-agy > "$TMP_DIR/install_dry_skip_agy.txt"
assert_eq "0" "$?" "install.sh --dry-run --skip-agy exits 0"
assert_not_contains "$TMP_DIR/install_dry_skip_agy.txt" "https://antigravity.google/cli/install.sh" "install.sh --dry-run --skip-agy skips agy install"

if [ -z "$(ls -A "$TMP_HOME_DRY")" ]; then
  printf '[PASS] install.sh --dry-run made zero disk changes\n'
  PASS_COUNT=$((PASS_COUNT + 1))
else
  printf '[FAIL] install.sh --dry-run modified HOME\n' >&2
  FAIL_COUNT=$((FAIL_COUNT + 1))
fi

HOME="$TMP_HOME_DRY" PATH="/usr/bin:/bin" "$CLI" doctor --warn-only > "$TMP_DIR/doc_nohc.txt" || true
assert_contains "$TMP_DIR/doc_nohc.txt" "https://herdr.dev/install.sh" "doctor prints herdr.dev/install.sh hint when herdr is missing"
assert_contains "$TMP_DIR/doc_nohc.txt" "https://releases.herdr.dev/core/install.sh" "doctor prints releases.herdr.dev/core/install.sh hint when hc is missing"
assert_contains "$TMP_DIR/doc_nohc.txt" "https://antigravity.google/cli/install.sh" "doctor prints antigravity.google/cli/install.sh hint when agy is missing"

if HOME="$TMP_HOME_DRY" PATH="/usr/bin:/bin" "$CLI" up --project "$TMP_PROJ_HL" --tui > "$TMP_DIR/up_notui.txt" 2>&1; then
  printf '[FAIL] up --tui should fail when herdr is missing\n' >&2
  FAIL_COUNT=$((FAIL_COUNT + 1))
else
  printf '[PASS] up --tui failed as expected when herdr is missing\n'
  PASS_COUNT=$((PASS_COUNT + 1))
fi
assert_contains "$TMP_DIR/up_notui.txt" "https://herdr.dev/install.sh" "require_cmd herdr prints herdr.dev/install.sh install hint"

if HOME="$TMP_HOME_DRY" PATH="/usr/bin:/bin" "$CLI" up --project "$TMP_PROJ_HL" --headless > "$TMP_DIR/up_nohc.txt" 2>&1; then
  printf '[FAIL] up --headless should fail when hc is missing\n' >&2
  FAIL_COUNT=$((FAIL_COUNT + 1))
else
  printf '[PASS] up --headless failed as expected when hc is missing\n'
  PASS_COUNT=$((PASS_COUNT + 1))
fi
assert_contains "$TMP_DIR/up_nohc.txt" "https://releases.herdr.dev/core/install.sh" "require_cmd hc prints releases.herdr.dev/core/install.sh install hint"

MOCK_BIN_NOAGY="$TMP_DIR/mock_bin_noagy"
mkdir -p "$MOCK_BIN_NOAGY"
ln -sf "$MOCK_BIN/hc" "$MOCK_BIN_NOAGY/hc"
if HOME="$TMP_HOME_DRY" PATH="$MOCK_BIN_NOAGY:/usr/bin:/bin" "$CLI" up --project "$TMP_PROJ_HL" > "$TMP_DIR/up_noagy.txt" 2>&1; then
  printf '[FAIL] up should fail when agy is missing\n' >&2
  FAIL_COUNT=$((FAIL_COUNT + 1))
else
  printf '[PASS] up failed as expected when agy is missing\n'
  PASS_COUNT=$((PASS_COUNT + 1))
fi
assert_contains "$TMP_DIR/up_noagy.txt" "https://antigravity.google/cli/install.sh" "require_cmd agy prints antigravity.google/cli/install.sh install hint"

HOME="$TMP_HOME_LIVE" /bin/bash "$REPO_ROOT/install.sh" --skip-herdr --skip-agy --skip-doctor >/dev/null
assert_eq "0" "$?" "install.sh --skip-herdr --skip-agy --skip-doctor exits 0 in isolated HOME"
assert_file_exists "$TMP_HOME_LIVE/.local/bin/herdr-agy" "install.sh linked ~/.local/bin/herdr-agy"
assert_file_exists "$TMP_HOME_LIVE/.gemini/config/skills/herdr-agy-workflow/SKILL.md" "install.sh linked Antigravity SKILL.md"
assert_file_exists "$TMP_HOME_LIVE/.config/herdr-core/templates/design.md" "install.sh installed hc templates"

ln -sf "$MOCK_BIN/hc" "$TMP_HOME_LIVE/.local/bin/hc"
ln -sf "$MOCK_BIN/agy" "$TMP_HOME_LIVE/.local/bin/agy"
fallback_doc=$(HOME="$TMP_HOME_LIVE" PATH="/usr/bin:/bin" "$TMP_HOME_LIVE/.local/bin/herdr-agy" doctor --profile shift-left)
assert_eq "0" "$?" "herdr-agy finds hc and agy in ~/.local/bin even when omitted from PATH"
printf '%s\n' "$fallback_doc" > "$TMP_DIR/fallback_doc.txt"
assert_contains "$TMP_DIR/fallback_doc.txt" "[OK]   hc         $TMP_HOME_LIVE/.local/bin/hc" "PATH fallback resolved ~/.local/bin/hc"

printf '=== 12. One-Shot herdr-agy run Auto-Setup & Auto-Launch herdr-app ===\n'
TMP_PROJ_ONESHOT="$TMP_DIR/proj_oneshot"
TMP_PROJ_POS="$TMP_DIR/proj_pos"
TMP_PROJ_AUTOGUI="$TMP_DIR/proj_autogui"
MOCK_BIN_AUTOGUI="$TMP_DIR/mock_bin_autogui"
mkdir -p "$TMP_PROJ_ONESHOT" "$TMP_PROJ_POS" "$TMP_PROJ_AUTOGUI" "$MOCK_BIN_AUTOGUI"

HOME="$TMP_HOME_HL" PATH="$HL_PATH" "$CLI" run --project "$TMP_PROJ_ONESHOT" --goal "One-shot auto setup" --auto-approve >/dev/null
assert_eq "0" "$?" "one-shot herdr-agy run auto-provisioned workspace and completed pipeline"
assert_file_exists "$TMP_PROJ_ONESHOT/.herdr/workspace.json" "one-shot run created workspace.json"
assert_eq "headless" "$(jq -r '.ui_mode' "$TMP_PROJ_ONESHOT/.herdr/workspace.json")" "one-shot run set ui_mode=headless"
assert_eq "7" "$(jq -r '.panes | length' "$TMP_PROJ_ONESHOT/.herdr/workspace.json")" "one-shot run provisioned 7 panes"
if find "$TMP_PROJ_ONESHOT/.herdr/runs" -path "*/task-*/artifacts/04-review-bugs.md" -type f | grep -q .; then
  printf '[PASS] one-shot run auto-generated task-* id and completed review artifact\n'
  PASS_COUNT=$((PASS_COUNT + 1))
else
  printf '[FAIL] one-shot run missing auto-generated task-* review artifact\n' >&2
  FAIL_COUNT=$((FAIL_COUNT + 1))
fi

pos_out=$(HOME="$TMP_HOME_HL" HERDR_AGY_FORCE_ATTACH=1 PATH="$HL_PATH" "$CLI" run "$TMP_PROJ_POS" </dev/null)
assert_eq "0" "$?" "positional herdr-agy run <dir> without --task/--goal exits 0"
printf '%s\n' "$pos_out" > "$TMP_DIR/pos_out.txt"
assert_not_contains "$TMP_DIR/pos_out.txt" "Enter task goal" "positional run has no shell goal prompt"
assert_contains "$MOCK_STATE/hc.log" "attach --history 30" "positional headless run enters Herdr directly via hc attach"
assert_file_exists "$TMP_PROJ_POS/.herdr/workspace.json" "positional run created workspace.json"
assert_eq "7" "$(jq -r '.panes | length' "$TMP_PROJ_POS/.herdr/workspace.json")" "positional run provisioned 7 panes"

pos_main_tid=$(jq -r '.panes.main.terminal_id' "$TMP_PROJ_POS/.herdr/workspace.json")
attach_before=$(grep -c '^attach ' "$MOCK_STATE/hc.log" || true)
self_out=$(HOME="$TMP_HOME_HL" HC_TERMINAL_ID="$pos_main_tid" HERDR_AGY_FORCE_ATTACH=1 PATH="$HL_PATH" "$CLI" run "$TMP_PROJ_POS" </dev/null)
assert_eq "0" "$?" "herdr-agy run inside HC_TERMINAL_ID exits 0 without self-attach error"
printf '%s\n' "$self_out" > "$TMP_DIR/self_out.txt"
assert_contains "$TMP_DIR/self_out.txt" "Already inside Herdr workspace terminal ($pos_main_tid)" "self-run prints active workspace message"
attach_after=$(grep -c '^attach ' "$MOCK_STATE/hc.log" || true)
assert_eq "$attach_before" "$attach_after" "self-run did not invoke hc attach on itself"

self_attach_out=$(HOME="$TMP_HOME_HL" HC_TERMINAL_ID="$pos_main_tid" PATH="$HL_PATH" "$CLI" attach main --project "$TMP_PROJ_POS")
assert_eq "0" "$?" "herdr-agy attach inside same HC_TERMINAL_ID exits 0"
printf '%s\n' "$self_attach_out" > "$TMP_DIR/self_attach_out.txt"
assert_contains "$TMP_DIR/self_attach_out.txt" "Already inside role main terminal ($pos_main_tid)" "self-attach prints friendly notice"

ln -sf "$MOCK_BIN/hc" "$MOCK_BIN_AUTOGUI/hc"
ln -sf "$MOCK_BIN/agy" "$MOCK_BIN_AUTOGUI/agy"
ln -sf "$(command -v git)" "$MOCK_BIN_AUTOGUI/git"
cat > "$MOCK_BIN_AUTOGUI/herdr-app" <<EOF
#!/usr/bin/env bash
set -euo pipefail
if [ "\$#" -eq 0 ]; then
  touch "\$MOCK_STATE/herdr_app_launched"
  exit 0
fi
if [ "\${1:-}" = "ls" ] && [ ! -f "\$MOCK_STATE/herdr_app_launched" ]; then
  exit 1
fi
exec "$MOCK_BIN/herdr-app" "\$@"
EOF
chmod +x "$MOCK_BIN_AUTOGUI/herdr-app"

rm -f "$MOCK_STATE/herdr_app_launched"
autogui_out=$(HOME="$TMP_HOME_HL" SSH_CONNECTION="" SSH_TTY="" PATH="$MOCK_BIN_AUTOGUI:/usr/bin:/bin" "$CLI" run "$TMP_PROJ_AUTOGUI" </dev/null)
assert_eq "0" "$?" "herdr-agy run auto-launched herdr-app when installed and not running"
printf '%s\n' "$autogui_out" > "$TMP_DIR/autogui_out.txt"
assert_not_contains "$TMP_DIR/autogui_out.txt" "Enter task goal" "auto-GUI run has no shell goal prompt"
assert_file_exists "$MOCK_STATE/herdr_app_launched" "herdr-app binary was launched automatically"
assert_contains "$MOCK_STATE/herdr_app.log" "space.select --id" "auto-GUI run selected workspace Space in Herdr"
assert_contains "$MOCK_STATE/herdr_app.log" "pane.focus --terminal" "auto-GUI run focused main pane in Herdr"
assert_file_exists "$TMP_PROJ_AUTOGUI/.herdr/workspace.json" "auto-GUI run created workspace.json"
assert_eq "gui" "$(jq -r '.ui_mode' "$TMP_PROJ_AUTOGUI/.herdr/workspace.json")" "auto-GUI run selected ui_mode=gui"
assert_eq "7" "$(jq -r '.panes | length' "$TMP_PROJ_AUTOGUI/.herdr/workspace.json")" "auto-GUI run provisioned 7 tabs"

printf '=== 13. Herdr TUI Mode (herdr.dev/tui) Auto-Server, Workspace, Direct Launch & Pipeline ===\n'
MOCK_BIN_TUI="$TMP_DIR/mock_bin_tui"
TMP_PROJ_TUI="$TMP_DIR/proj_tui"
TMP_PROJ_TUI_NOBOOT="$TMP_DIR/proj_tui_noboot"
TMP_PROJ_TUI_PIPE="$TMP_DIR/proj_tui_pipe"
mkdir -p "$MOCK_BIN_TUI" "$TMP_PROJ_TUI" "$TMP_PROJ_TUI_NOBOOT" "$TMP_PROJ_TUI_PIPE"
printf '0\n' > "$MOCK_STATE/tui_seq"

ln -sf "$MOCK_BIN/agy" "$MOCK_BIN_TUI/agy"
ln -sf "$(command -v git)" "$MOCK_BIN_TUI/git"
cat > "$MOCK_BIN_TUI/herdr" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
STATE_DIR="$MOCK_STATE"
LOG_FILE="$STATE_DIR/herdr_tui.log"

if [ "$#" -eq 0 ]; then
  printf 'TUI_LAUNCH\n' >> "$LOG_FILE"
  exit 0
fi

printf '%s\n' "$*" >> "$LOG_FILE"
group="${1:-}"
shift || true

case "$group" in
  server)
    touch "$STATE_DIR/tui_server_up"
    printf '{"ok":true}\n'
    ;;
  workspace)
    [ -f "$STATE_DIR/tui_server_up" ] || { printf '{"error":"server_not_running"}\n' >&2; exit 1; }
    sub="${1:-}"
    shift || true
    case "$sub" in
      list)
        printf '{"result":{"workspaces":[]}}\n'
        ;;
      create)
        printf '{"result":{"workspace":{"workspace_id":"w1"},"tab":{"tab_id":"tab1"},"root_pane":{"pane_id":"w1:p1"}}}\n'
        ;;
      focus|close)
        printf '{"ok":true}\n'
        ;;
      *)
        printf 'mock herdr workspace unknown: %s\n' "$sub" >&2
        exit 1
        ;;
    esac
    ;;
  tab)
    [ -f "$STATE_DIR/tui_server_up" ] || { printf '{"error":"server_not_running"}\n' >&2; exit 1; }
    sub="${1:-}"
    shift || true
    case "$sub" in
      rename|focus)
        printf '{"ok":true}\n'
        ;;
      create)
        seq=$(cat "$STATE_DIR/tui_seq")
        seq=$((seq + 1))
        printf '%s\n' "$seq" > "$STATE_DIR/tui_seq"
        n=$((seq + 1))
        printf '{"result":{"tab":{"tab_id":"tab%s"},"root_pane":{"pane_id":"w1:p%s"}}}\n' "$n" "$n"
        ;;
      *)
        printf 'mock herdr tab unknown: %s\n' "$sub" >&2
        exit 1
        ;;
    esac
    ;;
  pane)
    [ -f "$STATE_DIR/tui_server_up" ] || { printf '{"error":"server_not_running"}\n' >&2; exit 1; }
    sub="${1:-}"
    shift || true
    case "$sub" in
      run)
        pane_id="${1:-}"
        cmd_text="${2:-}"
        p_safe=$(printf '%s' "$pane_id" | tr ':' '_')
        case "$cmd_text" in
          *"--output-format stream-json"*)
            /bin/bash -c "$cmd_text" > "$STATE_DIR/tui_pane_${p_safe}.out" 2>&1 || true
            ;;
          *)
            printf '%s\n' "$cmd_text" > "$STATE_DIR/tui_pane_${p_safe}.out"
            ;;
        esac
        printf '{"ok":true}\n'
        ;;
      wait-output)
        pane_id="${1:-}"
        shift || true
        match_pat=""
        timeout_ms=""
        while [ "$#" -gt 0 ]; do
          case "$1" in
            --match) match_pat="$2"; shift 2 ;;
            --timeout) timeout_ms="$2"; shift 2 ;;
            *) shift ;;
          esac
        done
        if [ -z "$timeout_ms" ] || [ "$timeout_ms" -lt 1000 ]; then
          printf '{"error":"invalid_timeout_ms"}\n' >&2
          exit 1
        fi
        p_safe=$(printf '%s' "$pane_id" | tr ':' '_')
        out_file="$STATE_DIR/tui_pane_${p_safe}.out"
        if [ -f "$out_file" ] && grep -Fq -- "$match_pat" "$out_file"; then
          printf '{"result":{"pane_id":"%s","matched_line":"%s"}}\n' "$pane_id" "$match_pat"
        else
          printf '{"error":"wait_output_pattern_missing"}\n' >&2
          exit 1
        fi
        ;;
      read)
        pane_id="${1:-}"
        p_safe=$(printf '%s' "$pane_id" | tr ':' '_')
        if [ -f "$STATE_DIR/tui_pane_${p_safe}.out" ]; then
          cat "$STATE_DIR/tui_pane_${p_safe}.out"
        else
          printf 'mock tui pane %s\n' "$pane_id"
        fi
        ;;
      *)
        printf 'mock herdr pane unknown: %s\n' "$sub" >&2
        exit 1
        ;;
    esac
    ;;
  *)
    printf 'mock herdr unknown: %s\n' "$group" >&2
    exit 1
    ;;
esac
EOF
chmod +x "$MOCK_BIN_TUI/herdr"
TUI_PATH="$MOCK_BIN_TUI:/usr/bin:/bin"

HOME="$TMP_HOME_HL" PATH="$TUI_PATH" "$CLI" doctor --profile shift-left --check-models >/dev/null
assert_eq "0" "$?" "doctor --check-models passes with only Herdr TUI (no hc/herdr-app)"

tui_run_out=$(HOME="$TMP_HOME_HL" HERDR_AGY_FORCE_ATTACH=1 PATH="$TUI_PATH" "$CLI" run "$TMP_PROJ_TUI" </dev/null)
assert_eq "0" "$?" "herdr-agy run <dir> with Herdr TUI auto-starts server, creates 7 tabs, and launches TUI"
assert_file_exists "$MOCK_STATE/tui_server_up" "Herdr TUI server was auto-started"
assert_contains "$MOCK_STATE/herdr_tui.log" "workspace create" "Herdr TUI created workspace"
assert_contains "$MOCK_STATE/herdr_tui.log" "tab create --workspace w1" "Herdr TUI created specialist tabs"
assert_contains "$MOCK_STATE/herdr_tui.log" "TUI_LAUNCH" "Herdr TUI launched exec herdr"
assert_contains "$MOCK_STATE/tui_pane_w1_p1.out" "agy --model 'claude-sonnet-5-5-high' --mode 'accept-edits'" "herdr-agy run without --goal auto-booted main agy orchestrator"
assert_file_exists "$TMP_PROJ_TUI/.herdr/workspace.json" "TUI run created workspace.json"
assert_eq "herdr-tui" "$(jq -r '.runtime' "$TMP_PROJ_TUI/.herdr/workspace.json")" "TUI run recorded runtime=herdr-tui"
assert_eq "tui" "$(jq -r '.ui_mode' "$TMP_PROJ_TUI/.herdr/workspace.json")" "TUI run recorded ui_mode=tui"
assert_eq "7" "$(jq -r '.panes | length' "$TMP_PROJ_TUI/.herdr/workspace.json")" "TUI run provisioned 7 tabs"

HOME="$TMP_HOME_HL" HERDR_AGY_FORCE_ATTACH=1 PATH="$TUI_PATH" "$CLI" run "$TMP_PROJ_TUI_NOBOOT" --no-boot-main </dev/null >/dev/null
assert_eq "0" "$?" "herdr-agy run --no-boot-main exits 0"
assert_not_contains "$MOCK_STATE/tui_pane_w1_p1.out" "agy --model 'claude-sonnet-5-5-high'" "herdr-agy run --no-boot-main kept main tab as plain shell"

tui_launch_before=$(grep -c '^TUI_LAUNCH$' "$MOCK_STATE/herdr_tui.log" || true)
tui_inside_out=$(HOME="$TMP_HOME_HL" HERDR_PANE_ID="w1:p1" HERDR_AGY_FORCE_ATTACH=1 PATH="$TUI_PATH" "$CLI" run "$TMP_PROJ_TUI" </dev/null)
assert_eq "0" "$?" "herdr-agy run inside HERDR_PANE_ID exits 0 without nested TUI launch"
tui_launch_after=$(grep -c '^TUI_LAUNCH$' "$MOCK_STATE/herdr_tui.log" || true)
assert_eq "$tui_launch_before" "$tui_launch_after" "inside-TUI run did not launch nested herdr"

HOME="$TMP_HOME_HL" PATH="$TUI_PATH" "$CLI" run --project "$TMP_PROJ_TUI_PIPE" --task tui-01 --goal "TUI Shift-Left test" --auto-approve >/dev/null
assert_eq "0" "$?" "full Shift-Left pipeline succeeds over Herdr TUI runtime"
for art in 01-facts.md 02-design.md 03-design-verify.md 04-coding-summary.md 04-review-arch.md 04-review-bugs.md; do
  assert_file_exists "$TMP_PROJ_TUI_PIPE/.herdr/runs/tui-01/artifacts/$art" "TUI pipeline generated $art"
done

tui_logs_out=$(HOME="$TMP_HOME_HL" PATH="$TUI_PATH" "$CLI" logs research --project "$TMP_PROJ_TUI_PIPE" --lines 20)
assert_eq "0" "$?" "TUI logs command succeeds via herdr pane read"
printf '%s\n' "$tui_logs_out" > "$TMP_DIR/tui_logs_out.txt"
assert_contains "$TMP_DIR/tui_logs_out.txt" "[research] > write_file" "TUI logs shows stream_view output"

HOME="$TMP_HOME_HL" PATH="$TUI_PATH" "$CLI" down --project "$TMP_PROJ_TUI_PIPE" >/dev/null
assert_contains "$MOCK_STATE/herdr_tui.log" "workspace close w1" "down closed Herdr TUI workspace"

printf '=== 14. Herdr TUI Keymap Preset Selection & Backup ===\n'
preset_list_out=$("$CLI" install-herdr-config --list)
assert_eq "0" "$?" "install-herdr-config --list exits 0"
printf '%s\n' "$preset_list_out" > "$TMP_DIR/preset_list.txt"
assert_contains "$TMP_DIR/preset_list.txt" "tmux" "preset list includes tmux"

HOME="$TMP_HOME_DRY" PATH="/usr/bin:/bin" /bin/bash "$REPO_ROOT/install.sh" --dry-run --herdr-preset tmux > "$TMP_DIR/install_dry_preset.txt"
assert_eq "0" "$?" "install.sh --dry-run --herdr-preset tmux exits 0"
assert_contains "$TMP_DIR/install_dry_preset.txt" "preset 'tmux'" "install.sh --dry-run prints preset 'tmux'"
if [ -z "$(ls -A "$TMP_HOME_DRY")" ]; then
  printf '[PASS] install.sh --dry-run --herdr-preset made zero disk changes\n'
  PASS_COUNT=$((PASS_COUNT + 1))
else
  printf '[FAIL] install.sh --dry-run --herdr-preset modified HOME\n' >&2
  FAIL_COUNT=$((FAIL_COUNT + 1))
fi

TMP_HOME_PRESET="$TMP_DIR/home_preset"
mkdir -p "$TMP_HOME_PRESET"
HOME="$TMP_HOME_PRESET" /bin/bash "$REPO_ROOT/install.sh" --skip-herdr --skip-agy --skip-doctor --herdr-preset tmux >/dev/null
assert_eq "0" "$?" "install.sh --herdr-preset tmux installs config.toml"
assert_file_exists "$TMP_HOME_PRESET/.config/herdr/config.toml" "preset created ~/.config/herdr/config.toml"
assert_contains "$TMP_HOME_PRESET/.config/herdr/config.toml" 'prefix = "ctrl+a"' "tmux preset configured ctrl+a prefix"
assert_contains "$TMP_HOME_PRESET/.config/herdr/config.toml" 'ctrl+alt+h' "tmux preset configured ctrl+alt+h direct tab prev"

printf '# old config\n' > "$TMP_HOME_PRESET/.config/herdr/config.toml"
HOME="$TMP_HOME_PRESET" PATH="$TUI_PATH" "$CLI" install-herdr-config --preset tmux >/dev/null
assert_eq "0" "$?" "install-herdr-config --preset tmux overwrites with backup and reloads server"
if ls "$TMP_HOME_PRESET/.config/herdr/config.toml.bak."* >/dev/null 2>&1; then
  printf '[PASS] existing config.toml backed up to config.toml.bak.*\n'
  PASS_COUNT=$((PASS_COUNT + 1))
else
  printf '[FAIL] backup file config.toml.bak.* not created\n' >&2
  FAIL_COUNT=$((FAIL_COUNT + 1))
fi
assert_contains "$TMP_HOME_PRESET/.config/herdr/config.toml" 'prefix = "ctrl+a"' "reapplied tmux preset restored ctrl+a prefix"
assert_contains "$MOCK_STATE/herdr_tui.log" "server reload-config" "install-herdr-config reloaded running Herdr server"

printf '\nSummary: %s passed, %s failed\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
