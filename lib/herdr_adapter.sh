#!/usr/bin/env bash
# Native adapter for herdr-core (hc) + herdr-app with DRY_RUN support (Bash 3.2+ compatible).

DRY_RUN="${DRY_RUN:-0}"
_DRY_TERM_SEQ=1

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
