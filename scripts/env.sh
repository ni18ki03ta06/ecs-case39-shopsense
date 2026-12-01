#!/usr/bin/env bash
# Shared settings + tiny state store. Source this from every script.
export MSYS_NO_PATHCONV=1
export AWS_PAGER=""
export REGION="${REGION:-ap-southeast-2}"
export AWS_DEFAULT_REGION="$REGION"
DEVNULL="/dev/null"; case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*) DEVNULL="NUL";; esac; export DEVNULL
aws() { command aws "$@" | tr -d '\r'; }
winpath() { cygpath -m "$1" 2>/dev/null || printf '%s' "$1"; }
SCRIPTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(dirname "$SCRIPTS_DIR")"
STATE_FILE="$SCRIPTS_DIR/.state"
export ACCOUNT_ID="$(aws sts get-caller-identity --query Account --output text)"
export ECR="$ACCOUNT_ID.dkr.ecr.$REGION.amazonaws.com"
[ -f "$STATE_FILE" ] && . "$STATE_FILE"
save() { # save NAME VALUE
  touch "$STATE_FILE"
  grep -v "^$1=" "$STATE_FILE" > "$STATE_FILE.tmp" 2>/dev/null || true
  echo "$1=\"$2\"" >> "$STATE_FILE.tmp"
  mv "$STATE_FILE.tmp" "$STATE_FILE"
  export "$1=$2"
}
ago() { date -u -d "$1 minutes ago" +%FT%TZ 2>/dev/null || date -u -v-"$1"M +%FT%TZ; }
