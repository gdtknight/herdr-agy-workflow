#!/usr/bin/env bash
# Deterministic Shift-Left pipeline runner (`herdr-agy run`, Bash 3.2+ compatible).

stage_index() {
  case "$1" in
    research) printf '1' ;;
    design) printf '2' ;;
    design-verify) printf '3' ;;
    coding) printf '4' ;;
    review) printf '5' ;;
    test) printf '6' ;;
    *) die "Unknown pipeline stage: $1" ;;
  esac
}

notify_macos() {
  local title="$1"
  local body="$2"
  if [ "$DRY_RUN" = "1" ] || [ "${HERDR_AGY_NO_NOTIFY:-0}" = "1" ]; then
    return 0
  fi
  if command -v osascript >/dev/null 2>&1; then
    osascript -e "display notification \"${body//\"/\\\"}\" with title \"${title//\"/\\\"}\"" >/dev/null 2>&1 || true
  fi
}

summarize_artifact_head() {
  local path="$1"
  local max_lines="${2:-20}"
  if [ -f "$path" ]; then
    printf '\n--- %s ---\n' "$(basename "$path")"
    head -n "$max_lines" "$path"
  fi
}

cmd_run() {
  local project="."
  local project_set="0"
  local task_id=""
  local goal=""
  local goal_file=""
  local from_stage="research"
  local until_stage=""
  local auto_approve="0"
  local timeout_sec=""
  local no_yolo="0"
  local profile_opt=""
  local ui_mode_opt=""
  local label_opt=""
  local boot_main=""
  local no_attach="0"

  while [ "$#" -gt 0 ]; do
    case "$1" in
      --project) project="$2"; project_set="1"; shift 2 ;;
      --profile) profile_opt="$2"; shift 2 ;;
      --tui) ui_mode_opt="tui"; shift ;;
      --headless) ui_mode_opt="headless"; shift ;;
      --gui) ui_mode_opt="gui"; shift ;;
      --label) label_opt="$2"; shift 2 ;;
      --boot-main) boot_main="1"; shift ;;
      --no-boot-main) boot_main="0"; shift ;;
      --no-attach) no_attach="1"; shift ;;
      --task) task_id="$2"; shift 2 ;;
      --goal) goal="$2"; shift 2 ;;
      --goal-file) goal_file="$2"; shift 2 ;;
      --from) from_stage="$2"; shift 2 ;;
      --until) until_stage="$2"; shift 2 ;;
      --auto-approve) auto_approve="1"; shift ;;
      --timeout) timeout_sec="$2"; shift 2 ;;
      --no-yolo) no_yolo="1"; shift ;;
      --dry-run) DRY_RUN="1"; shift ;;
      -h|--help)
        cat <<'EOF'
Usage: herdr-agy run [project-dir] [--project <dir>] [--task <id>] [--goal "<text>"] [options]

Automatically launches Herdr and sets up the project workspace if none is active.
When --goal is omitted, opens Herdr TUI/GUI or attaches directly into Herdr's main terminal.

Options:
  --profile <name>        Workspace profile on auto-setup: shift-left|mvp-4|full-8 (default: shift-left)
  --tui | --gui | --headless  Force Herdr TUI, herdr-app GUI, or headless hc-only mode on auto-setup
  --label <name>       Space/session label on auto-setup (default: project directory name)
  --boot-main          Boot interactive agy orchestrator in main tab (default when --goal is omitted)
  --no-boot-main       Keep main tab as a plain shell without booting interactive agy
  --no-attach          Do not auto-attach to Herdr main terminal in headless mode when --goal is omitted
  --task <id>          Task id (auto-generated if omitted)
  --goal "<text>"      Task goal to run Shift-Left pipeline immediately
  --goal-file <path>   Read task goal from file
  --from <stage>       Start stage: research|design|design-verify|coding|review|test (default: research)
  --until <stage>      Stop after:  research|design-verify|coding|review|test
  --auto-approve       Skip interactive Human Gate 1 prompt after design-verify PASS
  --timeout <sec>      Per-stage wait timeout in seconds (overrides profile default)
  --no-yolo            Disable AGY_WORKER_FLAGS (--sandbox --dangerously-skip-permissions)
  --dry-run            Print planned pipeline steps without executing workers
EOF
        return 0
        ;;
      -*)
        die "Unknown option for run: $1"
        ;;
      *)
        if [ "$project_set" = "0" ] && [ -d "$1" ]; then
          project="$1"
          project_set="1"
          shift
        else
          die "Unknown option or directory not found for run: $1"
        fi
        ;;
    esac
  done

  require_cmd jq

  local project_dir
  project_dir=$(abspath_dir "$project")
  local ws_file
  ws_file=$(workspace_file_for "$project_dir")

  if [ ! -f "$ws_file" ]; then
    log_info "No active workspace in $project_dir; launching Herdr and setting up workspace..."
    local effective_boot_main="$boot_main"
    if [ -z "$effective_boot_main" ]; then
      if [ -z "$goal" ] && [ -z "$goal_file" ] && [ -z "$task_id" ] && [ "$from_stage" = "research" ]; then
        effective_boot_main="1"
      else
        effective_boot_main="0"
      fi
    fi
    set -- --project "$project_dir"
    if [ -n "$profile_opt" ]; then set -- "$@" --profile "$profile_opt"; fi
    if [ "$ui_mode_opt" = "tui" ]; then set -- "$@" --tui; fi
    if [ "$ui_mode_opt" = "headless" ]; then set -- "$@" --headless; fi
    if [ "$ui_mode_opt" = "gui" ]; then set -- "$@" --gui; fi
    if [ -n "$label_opt" ]; then set -- "$@" --label "$label_opt"; fi
    if [ "$effective_boot_main" = "1" ]; then set -- "$@" --boot-main; fi
    if [ "$DRY_RUN" = "1" ]; then set -- "$@" --dry-run; fi
    cmd_up "$@"

    if [ "$DRY_RUN" = "1" ] && [ ! -f "$ws_file" ]; then
      log_info "[dry-run] Workspace would be auto-provisioned; pipeline ready for project=$project_dir (profile=${profile_opt:-shift-left})"
      return 0
    fi
  fi

  local profile
  profile=$(jq -r '.profile' "$ws_file")
  load_profile "$REPO_ROOT" "$profile"

  local from_idx until_idx
  from_idx=$(stage_index "$from_stage")

  if [ -z "$until_stage" ]; then
    if role_in_profile "test"; then
      until_stage="test"
    elif role_in_profile "review-arch" || role_in_profile "review-bugs"; then
      until_stage="review"
    else
      until_stage="coding"
    fi
  fi
  until_idx=$(stage_index "$until_stage")
  [ "$from_idx" -le "$until_idx" ] || die "--from ($from_stage) cannot come after --until ($until_stage)"

  if [ -n "$goal_file" ]; then
    [ -f "$goal_file" ] || die "Goal file not found: $goal_file"
    goal=$(cat "$goal_file")
  fi
  if [ -z "$goal" ]; then
    if [ "$from_idx" -gt 1 ]; then
      [ -n "$task_id" ] || die "--task is required when resuming from stage $from_stage"
      goal="Resume task $task_id from stage $from_stage using existing artifacts."
    elif [ -z "$task_id" ]; then
      local runtime ui_mode sp_id main_term main_tab
      runtime=$(jq -r '.runtime // "herdr-core"' "$ws_file")
      ui_mode=$(jq -r '.ui_mode // "gui"' "$ws_file")
      sp_id=$(jq -r '.space_id // ""' "$ws_file")
      main_term=$(jq -r '.panes.main.terminal_id // ""' "$ws_file")
      main_tab=$(jq -r '.panes.main.tab_id // ""' "$ws_file")
      if [ "$ui_mode" = "tui" ] || [ "$runtime" = "herdr-tui" ]; then
        ensure_herdr_tui_server
        if [ -n "${HERDR_PANE_ID:-}" ]; then
          herdr_tui_focus "$sp_id" "$main_tab"
          printf 'Already inside Herdr TUI (focused workspace %s at %s).\n' "$sp_id" "$project_dir"
          cmd_status --project "$project_dir"
          printf '\nStart pipeline: herdr-agy run --goal "<goal>"\n'
          return 0
        fi
        if [ "$no_attach" = "0" ] && [ "$DRY_RUN" != "1" ] && { { [ -t 0 ] && [ -t 1 ]; } || [ "${HERDR_AGY_FORCE_ATTACH:-0}" = "1" ]; }; then
          log_info "Opening Herdr TUI for workspace $sp_id at $project_dir (detach: ctrl+b d)..."
          herdr_tui_enter "$sp_id" "$main_tab"
        fi
        herdr_tui_focus "$sp_id" "$main_tab"
        printf 'Herdr TUI workspace ready at %s (workspace=%s). Open TUI with: herdr\n' "$project_dir" "$sp_id"
        return 0
      fi
      if [ "$ui_mode" = "gui" ]; then
        ensure_herdr_app_running >/dev/null 2>&1 || true
        herdr_focus_workspace "$sp_id" "$main_term"
        printf 'Herdr workspace is open and ready at %s (space=%s, ui_mode=gui).\n' "$project_dir" "$sp_id"
        return 0
      fi
      if [ -n "${HC_TERMINAL_ID:-}" ] && [ "$HC_TERMINAL_ID" = "$main_term" ]; then
        printf 'Already inside Herdr workspace terminal (%s) at %s.\n' "$main_term" "$project_dir"
        cmd_status --project "$project_dir"
        printf '\nStart pipeline: herdr-agy run --goal "<goal>"\n'
        return 0
      fi
      if [ "$no_attach" = "0" ] && [ "$DRY_RUN" != "1" ] && { { [ -t 0 ] && [ -t 1 ]; } || [ "${HERDR_AGY_FORCE_ATTACH:-0}" = "1" ]; }; then
        log_info "Entering Herdr workspace ($main_term) at $project_dir (ctrl+\\ detaches)..."
        hc_attach_terminal "$main_term" 30
      fi
      printf 'Herdr workspace ready at %s (ui_mode=headless, main=%s). Attach with: herdr-agy attach main --project %s\n' "$project_dir" "$main_term" "$project_dir"
      return 0
    else
      die "--goal or --goal-file is required when starting from research"
    fi
  fi

  if [ -z "$task_id" ]; then
    task_id="task-$(date -u +%Y%m%d-%H%M%S)"
    log_info "Auto-generated task id: $task_id"
  fi

  local extra_flags=""
  if [ -n "$timeout_sec" ]; then
    extra_flags="$extra_flags --timeout $timeout_sec"
  fi
  if [ "$no_yolo" = "1" ]; then
    extra_flags="$extra_flags --no-yolo"
  fi
  if [ "$DRY_RUN" = "1" ]; then
    extra_flags="$extra_flags --dry-run"
  fi

  local run_dir="$project_dir/.herdr/runs/$task_id"
  local artifacts_dir="$run_dir/artifacts"

  # 1. Research stage
  if [ "$from_idx" -le 1 ] && [ "$until_idx" -ge 1 ] && role_in_profile "research"; then
    log_info "[pipeline] Stage 1/4: research"
    # shellcheck disable=SC2086
    cmd_dispatch --project "$project_dir" --task "$task_id" --role research \
      --instruction "Investigate the codebase strictly read-only for this task goal and cite exact path:line evidence. Goal: $goal" \
      $extra_flags
  fi

  # 2. Design <-> Design-Verify auto-loop
  if role_in_profile "design" && role_in_profile "design-verify" && [ "$from_idx" -le 3 ] && [ "$until_idx" -ge 2 ]; then
    local dv_round=1
    local dv_passed="0"
    while [ "$dv_round" -le "$MAX_DESIGN_LOOPS" ]; do
      if [ "$dv_round" -eq 1 ] && [ "$from_idx" -le 2 ]; then
        log_info "[pipeline] Stage 2/4: design (round $dv_round/$MAX_DESIGN_LOOPS)"
        # shellcheck disable=SC2086
        cmd_dispatch --project "$project_dir" --task "$task_id" --role design \
          --instruction "Create 02-design.md strictly grounded in 01-facts.md for goal: $goal" \
          $extra_flags
      elif [ "$dv_round" -gt 1 ]; then
        log_info "[pipeline] Stage 2/4: design revision (round $dv_round/$MAX_DESIGN_LOOPS)"
        # shellcheck disable=SC2086
        cmd_dispatch --project "$project_dir" --task "$task_id" --role design \
          --instruction "Revise 02-design.md to resolve every BLOCK finding in $artifacts_dir/03-design-verify.md. Goal: $goal" \
          $extra_flags
      fi

      if [ "$until_idx" -lt 3 ]; then
        dv_passed="1"
        break
      fi

      log_info "[pipeline] Stage 2/4: design-verify (round $dv_round/$MAX_DESIGN_LOOPS)"
      # shellcheck disable=SC2086
      cmd_dispatch --project "$project_dir" --task "$task_id" --role design-verify \
        --instruction "Adversarially verify 02-design.md against actual codebase files. Goal: $goal" \
        $extra_flags

      if [ "$DRY_RUN" = "1" ]; then
        log_info "[pipeline] [dry-run] Assuming design-verify PASS"
        dv_passed="1"
        break
      fi

      local dv_verdict
      dv_verdict=$(extract_verdict "$artifacts_dir/03-design-verify.md" || true)
      if [ "$dv_verdict" = "PASS" ]; then
        log_info "[pipeline] design-verify VERDICT: PASS"
        dv_passed="1"
        break
      fi

      log_warn "[pipeline] design-verify VERDICT: ${dv_verdict:-MISSING} (round $dv_round/$MAX_DESIGN_LOOPS)"
      dv_round=$((dv_round + 1))
    done

    if [ "$dv_passed" != "1" ]; then
      notify_macos "herdr-agy ($task_id)" "Escalation: design-verify blocked after $MAX_DESIGN_LOOPS rounds"
      die "Escalation required: design-verify did not PASS after $MAX_DESIGN_LOOPS rounds. Inspect $artifacts_dir/03-design-verify.md"
    fi
  fi

  # Human Gate 1 before coding (only when transitioning across design -> coding)
  if [ "$until_idx" -ge 4 ] && [ "$from_idx" -le 3 ] && role_in_profile "design"; then
    if [ "$DRY_RUN" != "1" ]; then
      summarize_artifact_head "$artifacts_dir/01-facts.md" 15
      summarize_artifact_head "$artifacts_dir/02-design.md" 20
      summarize_artifact_head "$artifacts_dir/03-design-verify.md" 15
      if [ "$auto_approve" != "1" ]; then
        printf '\n[Human Gate 1] Approve design and proceed to coding + review? [y/N]: '
        local reply=""
        read -r reply || true
        case "$reply" in
          y|Y|yes|YES) ;;
          *)
            printf 'Paused at Human Gate 1. Resume later with:\n  herdr-agy run --project %s --task %s --from coding\n' "$project_dir" "$task_id"
            return 0
            ;;
        esac
      fi
    fi
  fi

  # 3. Coding <-> Parallel Review auto-loop
  if [ "$from_idx" -le 5 ] && [ "$until_idx" -ge 4 ]; then
    local review_roles=""
    if role_in_profile "review-arch" && role_in_profile "review-bugs"; then
      review_roles="review-arch,review-bugs"
    elif role_in_profile "review-bugs"; then
      review_roles="review-bugs"
    elif role_in_profile "review-arch"; then
      review_roles="review-arch"
    fi

    local rv_round=1
    local rv_passed="0"
    while [ "$rv_round" -le "$MAX_REVIEW_LOOPS" ]; do
      if [ "$rv_round" -eq 1 ] && [ "$from_idx" -le 4 ] && role_in_profile "coding"; then
        log_info "[pipeline] Stage 3/4: coding (round $rv_round/$MAX_REVIEW_LOOPS)"
        # shellcheck disable=SC2086
        cmd_dispatch --project "$project_dir" --task "$task_id" --role coding \
          --instruction "Implement the approved design (or goal if mvp-4) and verify build/tests. Goal: $goal" \
          $extra_flags
      elif [ "$rv_round" -gt 1 ] && role_in_profile "coding"; then
        log_info "[pipeline] Stage 3/4: coding fix (round $rv_round/$MAX_REVIEW_LOOPS)"
        # shellcheck disable=SC2086
        cmd_dispatch --project "$project_dir" --task "$task_id" --role coding \
          --instruction "Fix every BLOCK finding reported in $artifacts_dir/04-review-*.md and re-verify tests." \
          $extra_flags
      fi

      if [ "$until_idx" -lt 5 ] || [ -z "$review_roles" ]; then
        rv_passed="1"
        break
      fi

      log_info "[pipeline] Stage 3/4: parallel review ($review_roles, round $rv_round/$MAX_REVIEW_LOOPS)"
      local rr
      local saved_ifs="$IFS"
      IFS=','
      for rr in $review_roles; do
        IFS="$saved_ifs"
        # shellcheck disable=SC2086
        cmd_dispatch --project "$project_dir" --task "$task_id" --role "$rr" --no-wait \
          --instruction "Adversarially review the changes made for task $task_id. Goal: $goal" \
          $extra_flags
      done
      IFS="$saved_ifs"

      local wait_flags=""
      if [ -n "$timeout_sec" ]; then
        wait_flags="--timeout $timeout_sec"
      fi
      if [ "$DRY_RUN" = "1" ]; then
        wait_flags="$wait_flags --dry-run"
      fi
      # shellcheck disable=SC2086
      cmd_wait --project "$project_dir" --task "$task_id" --roles "$review_roles" $wait_flags

      if [ "$DRY_RUN" = "1" ]; then
        log_info "[pipeline] [dry-run] Assuming parallel review PASS"
        rv_passed="1"
        break
      fi

      local all_pass="1"
      IFS=','
      for rr in $review_roles; do
        IFS="$saved_ifs"
        local art="$artifacts_dir/$(role_artifact "$rr")"
        local v
        v=$(extract_verdict "$art" || true)
        if [ "$v" != "PASS" ]; then
          log_warn "[pipeline] $rr VERDICT: ${v:-MISSING}"
          all_pass="0"
        fi
      done
      IFS="$saved_ifs"

      if [ "$all_pass" = "1" ]; then
        log_info "[pipeline] Parallel review PASS"
        rv_passed="1"
        break
      fi

      log_warn "[pipeline] Review blocked (round $rv_round/$MAX_REVIEW_LOOPS)"
      rv_round=$((rv_round + 1))
    done

    if [ "$rv_passed" != "1" ]; then
      notify_macos "herdr-agy ($task_id)" "Escalation: review blocked after $MAX_REVIEW_LOOPS rounds"
      die "Escalation required: review did not PASS after $MAX_REVIEW_LOOPS rounds. Inspect $artifacts_dir/04-review-*.md"
    fi
  fi

  # 4. Optional isolated test stage (full-8)
  if [ "$until_idx" -ge 6 ] && role_in_profile "test"; then
    log_info "[pipeline] Stage 4/4: test"
    # shellcheck disable=SC2086
    cmd_dispatch --project "$project_dir" --task "$task_id" --role test \
      --instruction "Run the repository test suite and write concise 05-test-report.md. Goal: $goal" \
      $extra_flags
    if [ "$DRY_RUN" != "1" ]; then
      local tv
      tv=$(extract_verdict "$artifacts_dir/05-test-report.md" || true)
      if [ "$tv" != "PASS" ]; then
        notify_macos "herdr-agy ($task_id)" "Test stage failed (VERDICT: ${tv:-MISSING})"
        die "Test stage failed (VERDICT: ${tv:-MISSING}). Inspect $artifacts_dir/05-test-report.md"
      fi
    fi
  fi

  if [ "$DRY_RUN" != "1" ]; then
    printf '\n'
    cmd_status --project "$project_dir" --task "$task_id"
  fi
  notify_macos "herdr-agy ($task_id)" "Pipeline finished successfully ($until_stage)"
  log_info "[pipeline] Completed task '$task_id' (from=$from_stage, until=$until_stage)"
}
