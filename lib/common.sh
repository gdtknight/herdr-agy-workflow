#!/usr/bin/env bash
# Common utilities for herdr-agy-workflow (Bash 3.2+ compatible).

log_info() {
  printf '[herdr-agy] %s\n' "$*" >&2
}

log_warn() {
  printf '[herdr-agy] WARN: %s\n' "$*" >&2
}

log_error() {
  printf '[herdr-agy] ERROR: %s\n' "$*" >&2
}

die() {
  log_error "$*"
  exit 1
}

require_cmd() {
  local cmd="$1"
  if ! command -v "$cmd" >/dev/null 2>&1; then
    if [ "$cmd" = "herdr" ]; then
      die "Required command not found: herdr (install Herdr TUI: brew install herdr or curl -fsSL https://herdr.dev/install.sh | sh)"
    elif [ "$cmd" = "hc" ]; then
      die "Required command not found: hc (install herdr-core: curl -fsSL https://releases.herdr.dev/core/install.sh | sh)"
    elif [ "$cmd" = "agy" ]; then
      die "Required command not found: agy (install Antigravity CLI: curl -fsSL https://antigravity.google/cli/install.sh | bash)"
    fi
    die "Required command not found: $cmd"
  fi
}

abspath_dir() {
  local target="$1"
  [ -d "$target" ] || die "Directory does not exist: $target"
  (cd "$target" && pwd)
}

iso_now() {
  date -u +"%Y-%m-%dT%H:%M:%SZ"
}

load_profile() {
  local repo_root="$1"
  local profile_name="$2"
  local profile_file="$repo_root/profiles/${profile_name}.env"
  [ -f "$profile_file" ] || die "Profile not found: $profile_file"
  # shellcheck disable=SC1090
  . "$profile_file"
}

role_to_key() {
  printf '%s' "$1" | tr '-' '_'
}

role_in_profile() {
  local target="$1"
  local r
  for r in $ROLES; do
    if [ "$r" = "$target" ]; then
      return 0
    fi
  done
  return 1
}

role_model() {
  local role="$1"
  local key
  local val=""
  key=$(role_to_key "$role")
  eval "val=\"\${MODEL_${key}:-}\""
  [ -n "$val" ] || die "No model configured for role: $role"
  printf '%s' "$val"
}

role_artifact() {
  local role="$1"
  case "$role" in
    research) printf '%s' "01-facts.md" ;;
    design) printf '%s' "02-design.md" ;;
    design-verify) printf '%s' "03-design-verify.md" ;;
    coding) printf '%s' "04-coding-summary.md" ;;
    review-arch) printf '%s' "04-review-arch.md" ;;
    review-bugs) printf '%s' "04-review-bugs.md" ;;
    test) printf '%s' "05-test-report.md" ;;
    *) die "Role does not produce a handoff artifact: $role" ;;
  esac
}

role_prompt_template() {
  local repo_root="$1"
  local role="$2"
  local filename=""
  case "$role" in
    main) filename="orchestrator.md" ;;
    research) filename="researcher.md" ;;
    design) filename="designer.md" ;;
    design-verify) filename="design-verifier.md" ;;
    coding) filename="coder.md" ;;
    review-arch) filename="review-arch.md" ;;
    review-bugs) filename="review-bugs.md" ;;
    test) filename="tester.md" ;;
    *) die "Unknown role: $role" ;;
  esac
  local path="$repo_root/roles/$filename"
  [ -f "$path" ] || die "Role template missing: $path"
  printf '%s' "$path"
}

handoff_wait_prefix() {
  local role="$1"
  local task_id="$2"
  printf '<<<HANDOFF:%s:%s:' "$role" "$task_id"
}

handoff_done_marker() {
  local role="$1"
  local task_id="$2"
  printf '<<<HANDOFF:%s:%s:DONE>>>' "$role" "$task_id"
}

handoff_blocked_marker() {
  local role="$1"
  local task_id="$2"
  printf '<<<HANDOFF:%s:%s:BLOCKED>>>' "$role" "$task_id"
}

ensure_run_dir() {
  local project_dir="$1"
  local task_id="$2"
  local run_dir="$project_dir/.herdr/runs/$task_id"
  mkdir -p "$run_dir/prompts" "$run_dir/artifacts" "$run_dir/logs"
  local state_file="$run_dir/state.json"
  if [ ! -f "$state_file" ]; then
    jq -n \
      --arg task_id "$task_id" \
      --arg created_at "$(iso_now)" \
      '{
        task_id: $task_id,
        created_at: $created_at,
        loops: { design_verify: 0, review: 0 },
        history: []
      }' > "$state_file"
  fi
  printf '%s' "$run_dir"
}

render_role_prompt() {
  local repo_root="$1"
  local project_dir="$2"
  local task_id="$3"
  local role="$4"
  local extra_instruction="$5"

  local run_dir
  run_dir=$(ensure_run_dir "$project_dir" "$task_id")

  local template_file
  template_file=$(role_prompt_template "$repo_root" "$role")

  local artifact_name
  artifact_name=$(role_artifact "$role")
  local artifact_path="$run_dir/artifacts/$artifact_name"
  local prompt_path="$run_dir/prompts/${role}.md"
  local done_marker
  done_marker=$(handoff_done_marker "$role" "$task_id")
  local blocked_marker
  blocked_marker=$(handoff_blocked_marker "$role" "$task_id")

  {
    cat "$template_file"
    printf '\n---\n\n'
    printf '## Runtime Task Context\n\n'
    printf -- '- **Task ID**: `%s`\n' "$task_id"
    printf -- '- **Role**: `%s`\n' "$role"
    printf -- '- **Project Directory**: `%s`\n' "$project_dir"
    printf -- '- **Output Artifact Path**: `%s`\n\n' "$artifact_path"

    printf '### Available Upstream Artifacts\n'
    local found_any="0"
    local f
    for f in "$run_dir/artifacts"/*.md; do
      if [ -f "$f" ]; then
        printf -- '- `%s`\n' "$f"
        found_any="1"
      fi
    done
    if [ "$found_any" = "0" ]; then
      printf -- '- (none yet)\n'
    fi
    printf '\n'

    printf '### Task Instruction\n\n'
    printf '%s\n\n' "$extra_instruction"

    printf '### Mandatory Completion Contract\n\n'
    printf '1. Write your complete report to `%s`.\n' "$artifact_path"
    printf '2. On the final line of stdout, print exactly: `%s`\n' "$done_marker"
    printf '3. If blocked by missing prerequisites or unrecoverable errors, write the reason to `%s` and print: `%s`\n' "$artifact_path" "$blocked_marker"
  } > "$prompt_path"

  printf '%s' "$prompt_path"
}

extract_verdict() {
  local artifact_file="$1"
  [ -f "$artifact_file" ] || return 1
  local line
  line=$(grep -E '^VERDICT:[[:space:]]*(PASS|BLOCK)\b' "$artifact_file" | head -n 1 || true)
  if [ -n "$line" ]; then
    printf '%s' "$line" | sed -E 's/^VERDICT:[[:space:]]*(PASS|BLOCK).*/\1/'
  fi
}
