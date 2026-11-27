#!/usr/bin/env bash
# ==============================================================================
# herdr-agy-workflow web & local bootstrap installer (Bash 3.2+ compatible)
# ==============================================================================
set -euo pipefail

SCRIPT_PATH="${BASH_SOURCE[0]:-}"
REPO_DIR=""
if [ -n "$SCRIPT_PATH" ] && [ -f "$SCRIPT_PATH" ]; then
  REPO_DIR="$(cd "$(dirname "$SCRIPT_PATH")" 2>/dev/null && pwd || echo "")"
fi

HERDR_AGY_DIR="${HERDR_AGY_DIR:-${HOME}/.herdr-agy-workflow}"
HERDR_AGY_BRANCH="${HERDR_AGY_BRANCH:-main}"
HERDR_AGY_REMOTE_URL="${HERDR_AGY_REMOTE_URL:-https://github.com/gdtknight/herdr-agy-workflow.git}"

DRY_RUN=false
SKIP_HERDR=false
SKIP_DOCTOR=false

log_info() { printf '[INFO] %s\n' "$*"; }
log_ok()   { printf '[OK]   %s\n' "$*"; }
log_dry()  { printf '[DRY-RUN] %s\n' "$*"; }
log_warn() { printf '[WARN] %s\n' "$*" >&2; }
die()      { printf '[ERR]  %s\n' "$*" >&2; exit 1; }

usage() {
  local raw_url="https://raw.githubusercontent.com/gdtknight/herdr-agy-workflow/${HERDR_AGY_BRANCH}/install.sh"
  cat <<EOF
Usage: install.sh [OPTIONS]

Remote One-Line Quickstart:
  curl -fsSL ${raw_url} | bash
  curl -fsSL ${raw_url} | bash -s -- --dry-run
  curl -fsSL ${raw_url} | bash -s -- --skip-herdr

Options:
  -n, --dry-run     Preview planned actions without modifying files or installing packages
  --skip-herdr      Skip automatic installation of herdr-core (hc)
  --skip-doctor     Skip final 'herdr-agy doctor --warn-only' check
  --branch <name>   Git branch to clone/pull (default: ${HERDR_AGY_BRANCH})
  --dir <path>      Target clone directory for remote install (default: ${HERDR_AGY_DIR})
  -h, --help        Show this help message and exit
EOF
}

parse_args() {
  while [ "$#" -gt 0 ]; do
    case "$1" in
      -n|--dry-run) DRY_RUN=true; shift ;;
      --skip-herdr) SKIP_HERDR=true; shift ;;
      --skip-doctor) SKIP_DOCTOR=true; shift ;;
      --branch)
        [ "$#" -ge 2 ] || die "--branch requires a value"
        HERDR_AGY_BRANCH="$2"
        shift 2
        ;;
      --dir)
        [ "$#" -ge 2 ] || die "--dir requires a value"
        HERDR_AGY_DIR="$2"
        shift 2
        ;;
      -h|--help)
        usage
        exit 0
        ;;
      *)
        die "Unknown option: $1 (run with --help for usage)"
        ;;
    esac
  done
}

bootstrap_remote_repo() {
  log_info "Running via remote bootstrapper (${HERDR_AGY_BRANCH})..."

  if ! command -v git >/dev/null 2>&1; then
    die "'git' is required to clone herdr-agy-workflow but was not found in PATH."
  fi

  if [ "$DRY_RUN" = true ]; then
    if [ -d "${HERDR_AGY_DIR}/.git" ]; then
      log_dry "Would update existing checkout: git -C \"$HERDR_AGY_DIR\" pull --ff-only"
    else
      log_dry "Would clone ${HERDR_AGY_REMOTE_URL} (${HERDR_AGY_BRANCH}) into ${HERDR_AGY_DIR}"
    fi
    if [ "$SKIP_HERDR" = false ]; then
      if command -v hc >/dev/null 2>&1 || [ -x "${HOME}/.local/bin/hc" ]; then
        log_dry "hc already installed; would keep existing binary"
      elif command -v brew >/dev/null 2>&1; then
        log_dry "Would install herdr via 'brew install herdr' (fallback: https://herdr.dev/install.sh)"
      else
        log_dry "Would install herdr via 'curl -fsSL https://herdr.dev/install.sh | sh'"
      fi
    fi
    log_dry "Would run ${HERDR_AGY_DIR}/bin/herdr-agy install-all"
    exit 0
  fi

  if [ -d "${HERDR_AGY_DIR}/.git" ]; then
    log_info "Updating existing repository at ${HERDR_AGY_DIR}..."
    git -C "$HERDR_AGY_DIR" pull --ff-only || log_warn "Could not fast-forward ${HERDR_AGY_DIR}; continuing with current checkout."
  elif [ -e "$HERDR_AGY_DIR" ] && [ -n "$(ls -A "$HERDR_AGY_DIR" 2>/dev/null || true)" ]; then
    die "Target directory exists and is not a git repo: ${HERDR_AGY_DIR}. Set --dir or HERDR_AGY_DIR to an alternate path."
  else
    log_info "Cloning ${HERDR_AGY_REMOTE_URL} (${HERDR_AGY_BRANCH}) into ${HERDR_AGY_DIR}..."
    mkdir -p "$(dirname "$HERDR_AGY_DIR")"
    git clone --branch "$HERDR_AGY_BRANCH" --single-branch "$HERDR_AGY_REMOTE_URL" "$HERDR_AGY_DIR"
    log_ok "Cloned repository into ${HERDR_AGY_DIR}"
  fi

  set -- --dir "$HERDR_AGY_DIR" --branch "$HERDR_AGY_BRANCH"
  if [ "$SKIP_HERDR" = true ]; then
    set -- "$@" --skip-herdr
  fi
  if [ "$SKIP_DOCTOR" = true ]; then
    set -- "$@" --skip-doctor
  fi

  log_info "Handoff to local installer: ${HERDR_AGY_DIR}/install.sh"
  exec /bin/bash "${HERDR_AGY_DIR}/install.sh" "$@"
}

ensure_herdr() {
  if [ "$SKIP_HERDR" = true ]; then
    log_info "Skipping herdr-core (hc) installation (--skip-herdr)"
    return 0
  fi

  if command -v hc >/dev/null 2>&1 || [ -x "${HOME}/.local/bin/hc" ]; then
    log_ok "herdr-core (hc) already installed"
    return 0
  fi

  if [ "$DRY_RUN" = true ]; then
    if command -v brew >/dev/null 2>&1; then
      log_dry "Would install herdr via 'brew install herdr' (fallback: curl -fsSL https://herdr.dev/install.sh | sh)"
    else
      log_dry "Would install herdr via 'curl -fsSL https://herdr.dev/install.sh | sh'"
    fi
    return 0
  fi

  local installed="0"
  if command -v brew >/dev/null 2>&1; then
    log_info "Installing herdr via Homebrew..."
    if brew install herdr; then
      installed="1"
    else
      log_warn "'brew install herdr' failed; falling back to https://herdr.dev/install.sh"
    fi
  fi

  if [ "$installed" = "0" ]; then
    command -v curl >/dev/null 2>&1 || die "'curl' is required to install herdr from https://herdr.dev/install.sh"
    log_info "Installing herdr via https://herdr.dev/install.sh..."
    curl -fsSL https://herdr.dev/install.sh | sh
  fi

  if [ -d "${HOME}/.local/bin" ]; then
    PATH="${HOME}/.local/bin:${PATH}"
    export PATH
  fi

  if command -v hc >/dev/null 2>&1; then
    log_ok "herdr-core (hc) installed: $(command -v hc)"
  else
    log_warn "herdr installation finished, but 'hc' is not yet on PATH"
  fi
}

install_local() {
  local cli="$REPO_DIR/bin/herdr-agy"
  [ -x "$cli" ] || chmod +x "$cli"

  if [ "$DRY_RUN" = true ]; then
    log_dry "Would symlink ${HOME}/.local/bin/herdr-agy -> $cli"
    log_dry "Would symlink ${HOME}/.gemini/config/skills/herdr-agy-workflow/SKILL.md -> $REPO_DIR/skills/herdr-agy-workflow/SKILL.md"
    log_dry "Would install hc role templates into ${HOME}/.config/herdr-core/templates/"
    return 0
  fi

  "$cli" install-all

  if [ -d "${HOME}/.local/bin" ]; then
    case ":${PATH}:" in
      *":${HOME}/.local/bin:"*) ;;
      *)
        printf '\n[HINT] Add ~/.local/bin to PATH in your shell profile:\n'
        printf '  export PATH="$HOME/.local/bin:$PATH"\n\n'
        ;;
    esac
  fi

  if [ "$SKIP_DOCTOR" = false ]; then
    "$cli" doctor --warn-only || true
  fi
}

main() {
  parse_args "$@"

  if [ -z "$REPO_DIR" ] || [ ! -f "$REPO_DIR/bin/herdr-agy" ]; then
    bootstrap_remote_repo
  fi

  ensure_herdr
  install_local
  log_ok "herdr-agy-workflow setup complete"
}

main "$@"
