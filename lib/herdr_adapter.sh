#!/usr/bin/env bash
# Thin adapter around the herdr CLI with DRY_RUN support (Bash 3.2+ compatible).

DRY_RUN="${DRY_RUN:-0}"
_DRY_PANE_SEQ=1

herdr_create_workspace() {
  local cwd="$1"
  local label="$2"
  if [ "$DRY_RUN" = "1" ]; then
    log_info "[dry-run] herdr workspace create --cwd \"$cwd\" --label \"$label\" --no-focus"
    printf '%s\t%s\n' "dry-ws" "dry-ws:p1"
    return 0
  fi

  local out
  out=$(herdr workspace create --cwd "$cwd" --label "$label" --no-focus) || die "Failed to create herdr workspace"
  local ws_id pane_id
  ws_id=$(printf '%s\n' "$out" | jq -r '.result.workspace.workspace_id // .result.workspace_id // empty')
  pane_id=$(printf '%s\n' "$out" | jq -r '.result.root_pane.pane_id // .result.pane_id // empty')
  [ -n "$ws_id" ] && [ -n "$pane_id" ] || die "Unexpected JSON from herdr workspace create: $out"
  printf '%s\t%s\n' "$ws_id" "$pane_id"
}

herdr_split_pane() {
  local parent_pane_id="$1"
  local direction="$2"
  if [ "$DRY_RUN" = "1" ]; then
    _DRY_PANE_SEQ=$((_DRY_PANE_SEQ + 1))
    log_info "[dry-run] herdr pane split \"$parent_pane_id\" --direction \"$direction\" --no-focus"
    printf 'dry-ws:p%s\n' "$_DRY_PANE_SEQ"
    return 0
  fi

  local out
  out=$(herdr pane split "$parent_pane_id" --direction "$direction" --no-focus) || die "Failed to split pane $parent_pane_id ($direction)"
  local pane_id
  pane_id=$(printf '%s\n' "$out" | jq -r '.result.pane.pane_id // .result.pane_id // empty')
  [ -n "$pane_id" ] || die "Unexpected JSON from herdr pane split: $out"
  printf '%s\n' "$pane_id"
}

herdr_rename_pane() {
  local pane_id="$1"
  local label="$2"
  if [ "$DRY_RUN" = "1" ]; then
    log_info "[dry-run] herdr pane rename \"$pane_id\" \"$label\""
    return 0
  fi
  herdr pane rename "$pane_id" "$label" >/dev/null || die "Failed to rename pane $pane_id to $label"
}

herdr_pane_run() {
  local pane_id="$1"
  local cmd="$2"
  if [ "$DRY_RUN" = "1" ]; then
    log_info "[dry-run] herdr pane run \"$pane_id\" \"$cmd\""
    return 0
  fi
  herdr pane run "$pane_id" "$cmd" >/dev/null || die "Failed to run command in pane $pane_id"
}

herdr_pane_send_interactive() {
  local pane_id="$1"
  local text="$2"
  if [ "$DRY_RUN" = "1" ]; then
    log_info "[dry-run] herdr pane send-text \"$pane_id\" \"$text\" && herdr pane send-keys \"$pane_id\" enter"
    return 0
  fi
  herdr pane send-text "$pane_id" "$text" >/dev/null || die "Failed to send text to pane $pane_id"
  herdr pane send-keys "$pane_id" enter >/dev/null || die "Failed to send enter key to pane $pane_id"
}

herdr_pane_wait_output() {
  local pane_id="$1"
  local pattern="$2"
  local timeout_ms="$3"
  if [ "$DRY_RUN" = "1" ]; then
    log_info "[dry-run] herdr pane wait-output \"$pane_id\" --match \"$pattern\" --source recent-unwrapped --lines 80 --timeout \"$timeout_ms\""
    return 0
  fi
  herdr pane wait-output "$pane_id" \
    --match "$pattern" \
    --source recent-unwrapped \
    --lines 80 \
    --timeout "$timeout_ms" >/dev/null
}

herdr_close_workspace() {
  local ws_id="$1"
  if [ "$DRY_RUN" = "1" ]; then
    log_info "[dry-run] herdr workspace close \"$ws_id\""
    return 0
  fi
  herdr workspace close "$ws_id" >/dev/null || die "Failed to close workspace $ws_id"
}
