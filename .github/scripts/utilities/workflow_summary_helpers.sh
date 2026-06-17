#!/usr/bin/env bash

derive_status() {
  local effective="success"
  local has_warning="false"

  for outcome in "$@"; do
    case "$outcome" in
      failed|failure)
        echo "failure"
        return 0
        ;;
      warning|warned|true)
        has_warning="true"
        ;;
      cancelled)
        [ "$effective" != "failure" ] && effective="cancelled"
        ;;
      skipped)
        [ "$effective" == "success" ] && effective="skipped"
        ;;
    esac
  done

  if [ "$effective" = "success" ] && [ "$has_warning" = "true" ]; then
    effective="warning"
  fi

  echo "$effective"
}

status_badge() {
  case "$1" in
    passed|success)   echo "✅ PASS" ;;
    warning|warned)   echo "⚠️ PASS WITH WARNINGS" ;;
    failed|failure)   echo "❌ FAILED" ;;
    skipped)   echo "⏭️ SKIPPED" ;;
    cancelled) echo "⚪ CANCELLED" ;;
    *)         echo "❓ UNKNOWN ($1)" ;;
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