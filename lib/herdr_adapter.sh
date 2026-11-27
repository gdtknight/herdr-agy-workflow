#!/usr/bin/env bash
# Native adapter for herdr-core (hc) + herdr-app with DRY_RUN support (Bash 3.2+ compatible).

DRY_RUN="${DRY_RUN:-0}"
_DRY_TERM_SEQ=1

herdr_app_available() {
  command -v herdr-app >/dev/null 2>&1 || return 1
  herdr-app ls >/dev/null 2>&1 || return 1
  return 0
}

ensure_herdr_app_running() {
  if herdr_app_available; then
    return 0
  fi
  command -v herdr-app >/dev/null 2>&1 || return 1
  if [ "$DRY_RUN" = "1" ]; then
    log_info "[dry-run] Would launch herdr-app"
    return 0
  fi
  log_info "Launching herdr-app..."
  nohup herdr-app >/dev/null 2>&1 </dev/null &
  local attempt=0
  while [ "$attempt" -lt 25 ]; do
    if herdr-app ls >/dev/null 2>&1; then
      return 0
    fi
    attempt=$((attempt + 1))
    sleep 0.2
  done
  return 1
}

hc_sanitize_name() {
  local max_len="${2:-32}"
  local out
  out=$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | sed -E 's/[^a-z0-9_-]+/-/g; s/^-+//; s/-+$//' | cut -c1-"$max_len" | sed -E 's/-+$//')
  if [ -z "$out" ]; then
    out="ws"
  fi
  printf '%s' "$out"
}

hc_spawn_shell() {
  local cwd="$1"
  local term_name="$2"
  local space_label="$3"
  local role="$4"

  if [ "$DRY_RUN" = "1" ]; then
    _DRY_TERM_SEQ=$((_DRY_TERM_SEQ + 1))
    log_info "[dry-run] hc run --bg --json --name \"$term_name\" --cwd \"$cwd\" --no-parent --outlive-parent --label \"herdr_agy_space=$space_label\" --label \"herdr_agy_role=$role\""
    printf 'dry-t%s\n' "$_DRY_TERM_SEQ"
    return 0
  fi

  local out tid
  out=$(hc run --bg --json \
    --name "$term_name" \
    --cwd "$cwd" \
    --no-parent \
    --outlive-parent \
    --label "herdr_agy_space=$space_label" \
    --label "herdr_agy_role=$role") || die "Failed to spawn hc terminal '$term_name'"
  tid=$(printf '%s\n' "$out" | jq -r '.address // .terminal // empty')
  [ -n "$tid" ] || die "Unexpected JSON from hc run: $out"
  printf '%s\n' "$tid"
}

hc_kill_and_rm() {
  local terminal_id="$1"
  if [ "$DRY_RUN" = "1" ]; then
    log_info "[dry-run] hc kill \"$terminal_id\" && hc rm \"$terminal_id\""
    return 0
  fi
  hc kill "$terminal_id" >/dev/null 2>&1 || true
  hc rm "$terminal_id" >/dev/null 2>&1 || true
}

hc_attach_terminal() {
  local terminal_id="$1"
  local history_lines="${2:-}"
  if [ "$DRY_RUN" = "1" ]; then
    if [ -n "$history_lines" ]; then
      log_info "[dry-run] hc attach --history \"$history_lines\" \"$terminal_id\""
    else
      log_info "[dry-run] hc attach \"$terminal_id\""
    fi
    return 0
  fi
  if [ -n "${HC_TERMINAL_ID:-}" ] && [ "$HC_TERMINAL_ID" = "$terminal_id" ]; then
    log_info "Already inside terminal $terminal_id; skipping self-attach."
    return 0
  fi
  if [ -n "$history_lines" ]; then
    exec hc attach --history "$history_lines" "$terminal_id"
  else
    exec hc attach "$terminal_id"
  fi
}

hc_read_terminal() {
  local terminal_id="$1"
  local lines="${2:-80}"
  if [ "$DRY_RUN" = "1" ]; then
    log_info "[dry-run] hc read --lines \"$lines\" \"$terminal_id\""
    return 0
  fi
  hc read --lines "$lines" "$terminal_id" || die "Failed to read terminal $terminal_id"
}

herdr_app_ls() {
  if [ "$DRY_RUN" = "1" ]; then
    printf '{"spaces":[],"recent":[]}\n'
    return 0
  fi
  herdr-app ls || die "Failed to query 'herdr-app ls'"
}

herdr_create_space() {
  local folder="$1"
  local space_name="$2"
  local first_tab="$3"

  if [ "$DRY_RUN" = "1" ]; then
    log_info "[dry-run] herdr-app do space.new --name \"$space_name\" --folder \"$folder\" --tab \"$first_tab\" --focus true"
    printf '%s\t%s\t%s\n' "dry-sp1" "dry-t1" "dry-p1"
    return 0
  fi

  herdr-app do space.new \
    --name "$space_name" \
    --folder "$folder" \
    --tab "$first_tab" \
    --focus true >/dev/null || die "Failed to create herdr-app space '$space_name'"

  local attempt=0
  local ls_out info sp_id term_id pane_id
  while [ "$attempt" -lt 10 ]; do
    ls_out=$(herdr-app ls 2>/dev/null || true)
    info=$(printf '%s\n' "$ls_out" | jq -r \
      --arg name "$space_name" \
      --arg folder "$folder" \
      --arg tab "$first_tab" '
      ([.spaces[] | select(.name == $name and .folder == $folder)] | last) as $sp
      | if $sp == null then empty
        else
          (($sp.tabs[] | select(.name == $tab)) // $sp.tabs[0]) as $tb
          | if ($tb == null or ($tb.terminals | length) == 0) then empty
            else [$sp.id, $tb.terminals[0].terminal, $tb.terminals[0].pane] | @tsv
            end
        end
      ' 2>/dev/null || true)

    if [ -n "$info" ]; then
      sp_id=$(printf '%s' "$info" | cut -f1)
      term_id=$(printf '%s' "$info" | cut -f2)
      pane_id=$(printf '%s' "$info" | cut -f3)
      if [ -n "$sp_id" ] && [ -n "$term_id" ] && [ -n "$pane_id" ]; then
        printf '%s\t%s\t%s\n' "$sp_id" "$term_id" "$pane_id"
        return 0
      fi
    fi
    attempt=$((attempt + 1))
    sleep 0.2
  done

  die "Timed out waiting for space '$space_name' and tab '$first_tab' in herdr-app ls"
}

herdr_create_tab() {
  local space_id="$1"
  local folder="$2"
  local tab_name="$3"

  if [ "$DRY_RUN" = "1" ]; then
    _DRY_TERM_SEQ=$((_DRY_TERM_SEQ + 1))
    log_info "[dry-run] herdr-app do tab.new --space \"$space_id\" --name \"$tab_name\" --folder \"$folder\" --focus false"
    printf 'dry-t%s\tdry-p%s\n' "$_DRY_TERM_SEQ" "$_DRY_TERM_SEQ"
    return 0
  fi

  herdr-app do tab.new \
    --space "$space_id" \
    --name "$tab_name" \
    --folder "$folder" \
    --focus false >/dev/null || die "Failed to create tab '$tab_name' in space $space_id"

  local attempt=0
  local ls_out info term_id pane_id
  while [ "$attempt" -lt 10 ]; do
    ls_out=$(herdr-app ls 2>/dev/null || true)
    info=$(printf '%s\n' "$ls_out" | jq -r \
      --arg sid "$space_id" \
      --arg tab "$tab_name" '
      (.spaces[] | select(.id == $sid)) as $sp
      | if $sp == null then empty
        else
          ([$sp.tabs[] | select(.name == $tab)] | last) as $tb
          | if ($tb == null or ($tb.terminals | length) == 0) then empty
            else [$tb.terminals[0].terminal, $tb.terminals[0].pane] | @tsv
            end
        end
      ' 2>/dev/null || true)

    if [ -n "$info" ]; then
      term_id=$(printf '%s' "$info" | cut -f1)
      pane_id=$(printf '%s' "$info" | cut -f2)
      if [ -n "$term_id" ] && [ -n "$pane_id" ]; then
        printf '%s\t%s\n' "$term_id" "$pane_id"
        return 0
      fi
    fi
    attempt=$((attempt + 1))
    sleep 0.2
  done

  die "Timed out waiting for tab '$tab_name' in space $space_id"
}

herdr_close_space() {
  local space_id="$1"
  if [ "$DRY_RUN" = "1" ]; then
    log_info "[dry-run] herdr-app do space.close --id \"$space_id\" --confirmed true"
    return 0
  fi
  herdr-app do space.close --id "$space_id" --confirmed true >/dev/null || die "Failed to close space $space_id"
}

herdr_focus_workspace() {
  local space_id="$1"
  local main_term="$2"
  if [ "$DRY_RUN" = "1" ]; then
    log_info "[dry-run] herdr-app do space.select --id \"$space_id\" && herdr-app do pane.focus --terminal \"$main_term\""
    return 0
  fi
  herdr-app do space.select --id "$space_id" >/dev/null 2>&1 || true
  if [ -n "$main_term" ]; then
    herdr-app do pane.focus --terminal "$main_term" >/dev/null 2>&1 || true
  fi
}

hc_send_command() {
  local terminal_id="$1"
  local text="$2"
  if [ "$DRY_RUN" = "1" ]; then
    log_info "[dry-run] hc send \"$terminal_id\" \"$text\""
    return 0
  fi
  hc send "$terminal_id" "$text" >/dev/null || die "Failed to send command to terminal $terminal_id"
}

hc_wait_output() {
  local terminal_id="$1"
  local pattern="$2"
  local timeout_sec="$3"
  if [ "$DRY_RUN" = "1" ]; then
    log_info "[dry-run] hc wait \"$terminal_id\" --output \"$pattern\" --timeout \"$timeout_sec\""
    return 0
  fi
  hc wait "$terminal_id" --output "$pattern" --timeout "$timeout_sec" >/dev/null
}

# ==============================================================================
# Herdr TUI (`herdr` — https://herdr.dev/tui/) adapter + runtime dispatchers
# ==============================================================================

herdr_tui_available() {
  command -v herdr >/dev/null 2>&1
}

ensure_herdr_tui_server() {
  if herdr workspace list >/dev/null 2>&1; then
    return 0
  fi
  command -v herdr >/dev/null 2>&1 || return 1
  if [ "$DRY_RUN" = "1" ]; then
    log_info "[dry-run] Would start 'herdr server'"
    return 0
  fi
  log_info "Starting Herdr TUI server..."
  nohup herdr server >/dev/null 2>&1 </dev/null &
  local attempt=0
  while [ "$attempt" -lt 25 ]; do
    if herdr workspace list >/dev/null 2>&1; then
      return 0
    fi
    attempt=$((attempt + 1))
    sleep 0.2
  done
  die "Failed to start Herdr TUI server ('herdr server')"
}

herdr_tui_create_workspace() {
  local folder="$1"
  local label="$2"
  local first_tab="$3"

  if [ "$DRY_RUN" = "1" ]; then
    log_info "[dry-run] herdr workspace create --cwd \"$folder\" --label \"$label\" --focus && herdr tab rename <tab_id> \"$first_tab\""
    printf '%s\t%s\t%s\n' "dry-w1" "dry-tab1" "dry-w1:p1"
    return 0
  fi

  local out ws_id tab_id pane_id
  out=$(herdr workspace create --cwd "$folder" --label "$label" --focus) \
    || die "Failed to create Herdr TUI workspace '$label'"
  ws_id=$(printf '%s\n' "$out" | jq -r '.result.workspace.workspace_id // empty')
  tab_id=$(printf '%s\n' "$out" | jq -r '.result.tab.tab_id // empty')
  pane_id=$(printf '%s\n' "$out" | jq -r '.result.root_pane.pane_id // empty')
  [ -n "$ws_id" ] && [ -n "$tab_id" ] && [ -n "$pane_id" ] \
    || die "Unexpected JSON from 'herdr workspace create': $out"

  herdr tab rename "$tab_id" "$first_tab" >/dev/null 2>&1 || true
  printf '%s\t%s\t%s\n' "$ws_id" "$tab_id" "$pane_id"
}

herdr_tui_create_tab() {
  local ws_id="$1"
  local folder="$2"
  local tab_name="$3"

  if [ "$DRY_RUN" = "1" ]; then
    _DRY_TERM_SEQ=$((_DRY_TERM_SEQ + 1))
    log_info "[dry-run] herdr tab create --workspace \"$ws_id\" --cwd \"$folder\" --label \"$tab_name\" --no-focus"
    printf 'dry-tab%s\tdry-w1:p%s\n' "$_DRY_TERM_SEQ" "$_DRY_TERM_SEQ"
    return 0
  fi

  local out tab_id pane_id
  out=$(herdr tab create --workspace "$ws_id" --cwd "$folder" --label "$tab_name" --no-focus) \
    || die "Failed to create Herdr TUI tab '$tab_name' in workspace $ws_id"
  tab_id=$(printf '%s\n' "$out" | jq -r '.result.tab.tab_id // empty')
  pane_id=$(printf '%s\n' "$out" | jq -r '.result.root_pane.pane_id // empty')
  [ -n "$tab_id" ] && [ -n "$pane_id" ] \
    || die "Unexpected JSON from 'herdr tab create': $out"

  printf '%s\t%s\n' "$tab_id" "$pane_id"
}

herdr_tui_focus() {
  local ws_id="$1"
  local tab_id="${2:-}"
  if [ "$DRY_RUN" = "1" ]; then
    log_info "[dry-run] herdr workspace focus \"$ws_id\" && herdr tab focus \"$tab_id\""
    return 0
  fi
  if [ -n "$ws_id" ]; then
    herdr workspace focus "$ws_id" >/dev/null 2>&1 || true
  fi
  if [ -n "$tab_id" ]; then
    herdr tab focus "$tab_id" >/dev/null 2>&1 || true
  fi
}

herdr_tui_enter() {
  local ws_id="$1"
  local tab_id="${2:-}"
  herdr_tui_focus "$ws_id" "$tab_id"
  if [ -n "${HERDR_PANE_ID:-}" ]; then
    log_info "Already inside Herdr TUI; focused workspace ${ws_id:-current}."
    return 0
  fi
  if [ "$DRY_RUN" = "1" ]; then
    log_info "[dry-run] exec herdr"
    return 0
  fi
  exec herdr
}

herdr_tui_send_command() {
  local pane_id="$1"
  local cmd="$2"
  if [ "$DRY_RUN" = "1" ]; then
    log_info "[dry-run] herdr pane run \"$pane_id\" \"$cmd\""
    return 0
  fi
  herdr pane run "$pane_id" "$cmd" >/dev/null || die "Failed to run command in Herdr pane $pane_id"
}

herdr_tui_wait_output() {
  local pane_id="$1"
  local pattern="$2"
  local timeout_sec="$3"
  local timeout_ms=$((timeout_sec * 1000))
  if [ "$DRY_RUN" = "1" ]; then
    log_info "[dry-run] herdr pane wait-output \"$pane_id\" --match \"$pattern\" --timeout \"$timeout_ms\""
    return 0
  fi
  herdr pane wait-output "$pane_id" --match "$pattern" --timeout "$timeout_ms" >/dev/null
}

herdr_tui_read_pane() {
  local pane_id="$1"
  local lines="${2:-80}"
  if [ "$DRY_RUN" = "1" ]; then
    log_info "[dry-run] herdr pane read \"$pane_id\" --source recent-unwrapped --lines \"$lines\""
    return 0
  fi
  herdr pane read "$pane_id" --source recent-unwrapped --lines "$lines" || die "Failed to read Herdr pane $pane_id"
}

herdr_tui_close_workspace() {
  local ws_id="$1"
  if [ "$DRY_RUN" = "1" ]; then
    log_info "[dry-run] herdr workspace close \"$ws_id\""
    return 0
  fi
  herdr workspace close "$ws_id" >/dev/null || die "Failed to close Herdr workspace $ws_id"
}

runtime_send_command() {
  local runtime="$1"
  local target="$2"
  local cmd="$3"
  if [ "$runtime" = "herdr-tui" ]; then
    herdr_tui_send_command "$target" "$cmd"
  else
    hc_send_command "$target" "$cmd"
  fi
}

runtime_wait_output() {
  local runtime="$1"
  local target="$2"
  local pattern="$3"
  local timeout_sec="$4"
  if [ "$runtime" = "herdr-tui" ]; then
    herdr_tui_wait_output "$target" "$pattern" "$timeout_sec"
  else
    hc_wait_output "$target" "$pattern" "$timeout_sec"
  fi
}

runtime_read_output() {
  local runtime="$1"
  local target="$2"
  local lines="$3"
  if [ "$runtime" = "herdr-tui" ]; then
    herdr_tui_read_pane "$target" "$lines"
  else
    hc_read_terminal "$target" "$lines"
  fi
}
