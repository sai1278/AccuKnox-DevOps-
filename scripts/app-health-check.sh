#!/usr/bin/env bash
# ==============================================================================
# Script: app-health-check.sh
# Purpose: Verifies Wisecow application availability over HTTP/HTTPS with
#          configurable endpoint, timeout, retry count, and diagnostic logging.
#
# Exit Codes:
#   0 - Application responded with expected HTTP status (Healthy)
#   1 - Application unreachable, timed out, or returned unexpected status (Failed)
#   2 - Invalid arguments or missing required dependencies
# ==============================================================================

set -u

# Configurable defaults (override via env vars or CLI options)
APP_URL="${APP_URL:-}"
APP_HOST="${APP_HOST:-127.0.0.1}"
APP_PORT="${APP_PORT:-4499}"
APP_SCHEME="${APP_SCHEME:-http}"
APP_PATH="${APP_PATH:-/}"
EXPECTED_STATUS="${EXPECTED_STATUS:-200}"
TIMEOUT="${TIMEOUT:-5}"
RETRIES="${RETRIES:-3}"
RETRY_DELAY="${RETRY_DELAY:-2}"
LOG_FILE="${LOG_FILE:-}"

usage() {
  cat <<EOF
Usage: $(basename "$0") [OPTIONS]

Check Wisecow HTTP/HTTPS endpoint availability with timeout and retry support.

Options:
  -u, --url URL           Full target URL (e.g. https://wisecow.example.com/)
  -H, --host HOST         Target hostname or IP (default: ${APP_HOST})
  -p, --port PORT         Target TCP port (default: ${APP_PORT})
  -s, --scheme SCHEME     http or https when building URL from host/port (default: ${APP_SCHEME})
  -P, --path PATH         Request path (default: ${APP_PATH})
  -e, --expected CODE     Expected HTTP status code (default: ${EXPECTED_STATUS})
  -t, --timeout SECONDS   Connection and request timeout in seconds (default: ${TIMEOUT})
  -r, --retries COUNT     Number of attempts before failing (default: ${RETRIES})
  -d, --delay SECONDS     Delay between retries in seconds (default: ${RETRY_DELAY})
  -l, --log FILE          Append diagnostic output to log file
  -h, --help              Show this help message and exit
EOF
}

log_msg() {
  local level="$1"
  local message="$2"
  local ts line
  ts="$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
  line="[${ts}] [${level}] ${message}"
  printf '%s\n' "$line"
  if [[ -n "$LOG_FILE" ]]; then
    printf '%s\n' "$line" >> "$LOG_FILE" 2>/dev/null || true
  fi
}

validate_pos_int() {
  local name="$1"
  local value="$2"
  if ! [[ "$value" =~ ^[1-9][0-9]*$ ]]; then
    printf 'ERROR: %s must be a positive integer (got "%s").\n' "$name" "$value" >&2
    exit 2
  fi
}

parse_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      -u|--url)
        [[ $# -lt 2 ]] && { echo "ERROR: Missing value for $1" >&2; exit 2; }
        APP_URL="$2"
        shift 2
        ;;
      -H|--host)
        [[ $# -lt 2 ]] && { echo "ERROR: Missing value for $1" >&2; exit 2; }
        APP_HOST="$2"
        shift 2
        ;;
      -p|--port)
        [[ $# -lt 2 ]] && { echo "ERROR: Missing value for $1" >&2; exit 2; }
        APP_PORT="$2"
        shift 2
        ;;
      -s|--scheme)
        [[ $# -lt 2 ]] && { echo "ERROR: Missing value for $1" >&2; exit 2; }
        APP_SCHEME="$2"
        shift 2
        ;;
      -P|--path)
        [[ $# -lt 2 ]] && { echo "ERROR: Missing value for $1" >&2; exit 2; }
        APP_PATH="$2"
        shift 2
        ;;
      -e|--expected)
        [[ $# -lt 2 ]] && { echo "ERROR: Missing value for $1" >&2; exit 2; }
        EXPECTED_STATUS="$2"
        shift 2
        ;;
      -t|--timeout)
        [[ $# -lt 2 ]] && { echo "ERROR: Missing value for $1" >&2; exit 2; }
        TIMEOUT="$2"
        shift 2
        ;;
      -r|--retries)
        [[ $# -lt 2 ]] && { echo "ERROR: Missing value for $1" >&2; exit 2; }
        RETRIES="$2"
        shift 2
        ;;
      -d|--delay)
        [[ $# -lt 2 ]] && { echo "ERROR: Missing value for $1" >&2; exit 2; }
        RETRY_DELAY="$2"
        shift 2
        ;;
      -l|--log)
        [[ $# -lt 2 ]] && { echo "ERROR: Missing value for $1" >&2; exit 2; }
        LOG_FILE="$2"
        shift 2
        ;;
      -h|--help)
        usage
        exit 0
        ;;
      *)
        printf 'ERROR: Unknown option "%s"\n' "$1" >&2
        usage >&2
        exit 2
        ;;
    esac
  done

  validate_pos_int "Timeout" "$TIMEOUT"
  validate_pos_int "Retries" "$RETRIES"
  if ! [[ "$RETRY_DELAY" =~ ^[0-9]+$ ]]; then
    printf 'ERROR: Retry delay must be a non-negative integer (got "%s").\n' "$RETRY_DELAY" >&2
    exit 2
  fi
  if ! [[ "$EXPECTED_STATUS" =~ ^[0-9]{3}$ ]]; then
    printf 'ERROR: Expected HTTP status must be a 3-digit code (got "%s").\n' "$EXPECTED_STATUS" >&2
    exit 2
  fi

  if [[ -z "$APP_URL" ]]; then
    validate_pos_int "Port" "$APP_PORT"
    # Ensure path starts with /
    [[ "$APP_PATH" != /* ]] && APP_PATH="/${APP_PATH}"
    APP_URL="${APP_SCHEME}://${APP_HOST}:${APP_PORT}${APP_PATH}"
  fi
}

check_dependencies() {
  if ! command -v curl >/dev/null 2>&1; then
    printf 'ERROR: Required command "curl" is not installed.\n' >&2
    exit 2
  fi

  if [[ -n "$LOG_FILE" ]]; then
    if ! touch "$LOG_FILE" 2>/dev/null; then
      printf 'ERROR: Cannot write to log file "%s".\n' "$LOG_FILE" >&2
      exit 2
    fi
  fi
}

main() {
  parse_args "$@"
  check_dependencies

  log_msg "INFO" "Checking application health at ${APP_URL} (expected=${EXPECTED_STATUS}, timeout=${TIMEOUT}s, retries=${RETRIES})"

  local attempt=1
  local tmp_body
  tmp_body="$(mktemp)"
  trap 'rm -f "${tmp_body:-}"' EXIT

  while [[ "$attempt" -le "$RETRIES" ]]; do
    local result curl_exit http_code total_time remote_ip err_file err_msg
    err_file="$(mktemp)"

    result="$(curl -sS \
      --connect-timeout "$TIMEOUT" \
      --max-time "$TIMEOUT" \
      -o "$tmp_body" \
      -w '%{http_code} %{time_total} %{remote_ip}' \
      "$APP_URL" 2>"$err_file")"
    curl_exit=$?
    err_msg="$(tr '\n' ' ' < "$err_file" | sed 's/[[:space:]]*$//')"
    rm -f "$err_file"

    if [[ "$curl_exit" -eq 0 ]]; then
      read -r http_code total_time remote_ip <<< "$result"
      if [[ "$http_code" == "$EXPECTED_STATUS" ]]; then
        local payload_note="body_bytes=$(wc -c < "$tmp_body" | awk '{print $1}')"
        if grep -q "<pre>" "$tmp_body" 2>/dev/null; then
          payload_note="${payload_note}, wisecow_ascii=detected"
        fi
        log_msg "OK" "Attempt ${attempt}/${RETRIES} succeeded: HTTP ${http_code} from ${remote_ip:-target} in ${total_time}s (${payload_note})"
        exit 0
      else
        log_msg "WARN" "Attempt ${attempt}/${RETRIES} returned unexpected HTTP ${http_code} (expected ${EXPECTED_STATUS}, time=${total_time}s)"
      fi
    else
      log_msg "WARN" "Attempt ${attempt}/${RETRIES} connection failed (curl_exit=${curl_exit}): ${err_msg:-unable to reach endpoint}"
    fi

    if [[ "$attempt" -lt "$RETRIES" ]]; then
      log_msg "INFO" "Waiting ${RETRY_DELAY}s before retry..."
      sleep "$RETRY_DELAY"
    fi

    attempt=$((attempt + 1))
  done

  log_msg "ERROR" "Application health check FAILED for ${APP_URL} after ${RETRIES} attempt(s)."
  exit 1
}

main "$@"
