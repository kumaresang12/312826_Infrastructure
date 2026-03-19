#!/usr/bin/env bash

derive_status() {
  local effective="success"

  for outcome in "$@"; do
    case "$outcome" in
      failure)
        echo "failure"
        return 0
        ;;
      cancelled)
        [ "$effective" != "failure" ] && effective="cancelled"
        ;;
      skipped)
        [ "$effective" == "success" ] && effective="skipped"
        ;;
    esac
  done

  echo "$effective"
}

status_badge() {
  case "$1" in
    success)   echo "✅ PASS" ;;
    failure)   echo "❌ FAILED" ;;
    skipped)   echo "⏭️ SKIPPED" ;;
    cancelled) echo "⚪ CANCELLED" ;;
    *)         echo "$1" ;;
  esac
}

format_duration() {
  local status="$1"
  local raw="$2"

  if [ "$status" == "skipped" ]; then
    echo "-"
  else
    echo "${raw:-N/A}"
  fi
}