#!/usr/bin/env bash
# ==============================================================================
# Script: system-health.sh
# Purpose: Monitors Linux/WSL system health metrics (CPU, Memory, Disk, Uptime,
#          Load Average, and Top Processes) and alerts when configurable
#          thresholds are exceeded.
#
# Exit Codes:
#   0 - All checked resource thresholds are healthy (OK)
#   1 - One or more resource thresholds exceeded (WARNING)
#   2 - Invalid usage or unsupported operating environment
# ==============================================================================

set -u

# Default configurable thresholds (can be overridden via env vars or CLI flags)
CPU_THRESHOLD="${CPU_THRESHOLD:-80}"
MEM_THRESHOLD="${MEM_THRESHOLD:-80}"
DISK_THRESHOLD="${DISK_THRESHOLD:-80}"
DISK_PATH="${DISK_PATH:-/}"
PROCESS_LIMIT="${PROCESS_LIMIT:-5}"
LOG_FILE="${LOG_FILE:-}"

WARNINGS=0

usage() {
  cat <<EOF
Usage: $(basename "$0") [OPTIONS]

Monitor CPU, memory, disk usage, uptime, load average, and top processes.

Options:
  -c, --cpu PERCENT      CPU usage warning threshold (default: ${CPU_THRESHOLD}%)
  -m, --mem PERCENT      Memory usage warning threshold (default: ${MEM_THRESHOLD}%)
  -d, --disk PERCENT     Disk usage warning threshold (default: ${DISK_THRESHOLD}%)
  -p, --path PATH        Filesystem path to monitor (default: ${DISK_PATH})
  -n, --procs COUNT      Number of top processes to display (default: ${PROCESS_LIMIT})
  -l, --log FILE         Append output to a log file as well as stdout
  -h, --help             Show this help message and exit
EOF
}

log_msg() {
  local line="$1"
  printf '%s\n' "$line"
  if [[ -n "$LOG_FILE" ]]; then
    printf '%s\n' "$line" >> "$LOG_FILE" 2>/dev/null || true
  fi
}

log_warn() {
  local line="$1"
  WARNINGS=$((WARNINGS + 1))
  log_msg "[ALERT] $line"
}

validate_uint() {
  local name="$1"
  local value="$2"
  if ! [[ "$value" =~ ^[0-9]+$ ]]; then
    printf 'ERROR: %s must be a non-negative integer (got "%s").\n' "$name" "$value" >&2
    exit 2
  fi
}

parse_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      -c|--cpu)
        [[ $# -lt 2 ]] && { echo "ERROR: Missing value for $1" >&2; exit 2; }
        CPU_THRESHOLD="$2"
        shift 2
        ;;
      -m|--mem)
        [[ $# -lt 2 ]] && { echo "ERROR: Missing value for $1" >&2; exit 2; }
        MEM_THRESHOLD="$2"
        shift 2
        ;;
      -d|--disk)
        [[ $# -lt 2 ]] && { echo "ERROR: Missing value for $1" >&2; exit 2; }
        DISK_THRESHOLD="$2"
        shift 2
        ;;
      -p|--path)
        [[ $# -lt 2 ]] && { echo "ERROR: Missing value for $1" >&2; exit 2; }
        DISK_PATH="$2"
        shift 2
        ;;
      -n|--procs)
        [[ $# -lt 2 ]] && { echo "ERROR: Missing value for $1" >&2; exit 2; }
        PROCESS_LIMIT="$2"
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

  validate_uint "CPU threshold" "$CPU_THRESHOLD"
  validate_uint "Memory threshold" "$MEM_THRESHOLD"
  validate_uint "Disk threshold" "$DISK_THRESHOLD"
  validate_uint "Process count" "$PROCESS_LIMIT"
}

check_environment() {
  if [[ "$(uname -s)" != "Linux" ]]; then
    printf 'ERROR: Unsupported OS "%s". This script requires Linux or WSL2.\n' "$(uname -s)" >&2
    exit 2
  fi

  local missing=0
  for cmd in awk df ps uname; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
      printf 'ERROR: Required command "%s" is not installed.\n' "$cmd" >&2
      missing=1
    fi
  done

  if [[ "$missing" -ne 0 ]]; then
    exit 2
  fi

  if [[ -n "$LOG_FILE" ]]; then
    if ! touch "$LOG_FILE" 2>/dev/null; then
      printf 'ERROR: Cannot write to log file "%s".\n' "$LOG_FILE" >&2
      exit 2
    fi
  fi
}

# Measure total CPU utilization over a 1-second sample using /proc/stat
get_cpu_usage() {
  if [[ ! -r /proc/stat ]]; then
    echo "N/A"
    return
  fi

  local cpu_line1 cpu_line2
  read -r cpu_line1 < /proc/stat
  sleep 1
  read -r cpu_line2 < /proc/stat

  awk -v l1="$cpu_line1" -v l2="$cpu_line2" '
    BEGIN {
      split(l1, a, /[ \t]+/)
      split(l2, b, /[ \t]+/)
      # Fields: 1="cpu", 2=user, 3=nice, 4=system, 5=idle, 6=iowait, 7=irq, 8=softirq, 9=steal
      idle1 = a[5] + a[6]
      idle2 = b[5] + b[6]
      total1 = a[2] + a[3] + a[4] + a[5] + a[6] + a[7] + a[8] + a[9]
      total2 = b[2] + b[3] + b[4] + b[5] + b[6] + b[7] + b[8] + b[9]
      dt = total2 - total1
      di = idle2 - idle1
      if (dt <= 0) {
        printf "0"
      } else {
        printf "%.0f", ((dt - di) / dt) * 100
      }
    }
  '
}

# Calculate memory utilization percentage and MB summary from /proc/meminfo
check_memory() {
  if [[ ! -r /proc/meminfo ]]; then
    log_msg "Memory Usage   : Unavailable (/proc/meminfo not readable)"
    return
  fi

  local mem_stats mem_pct mem_used_mb mem_total_mb
  mem_stats="$(awk '
    /^MemTotal:/     { total = $2 }
    /^MemAvailable:/ { avail = $2 }
    END {
      if (total > 0) {
        used = total - avail
        pct = (used / total) * 100
        printf "%.0f %d %d", pct, int(used / 1024), int(total / 1024)
      } else {
        printf "0 0 0"
      }
    }
  ' /proc/meminfo)"

  read -r mem_pct mem_used_mb mem_total_mb <<< "$mem_stats"
  log_msg "Memory Usage   : ${mem_pct}% (${mem_used_mb} MiB / ${mem_total_mb} MiB) [Threshold: ${MEM_THRESHOLD}%]"

  if [[ "$mem_pct" -ge "$MEM_THRESHOLD" ]]; then
    log_warn "Memory usage (${mem_pct}%) reached/exceeded threshold (${MEM_THRESHOLD}%)"
  fi
}

check_disk() {
  if [[ ! -e "$DISK_PATH" ]]; then
    log_warn "Configured disk path '$DISK_PATH' does not exist."
    return
  fi

  local disk_info disk_pct disk_used disk_total
  disk_info="$(df -Ph "$DISK_PATH" 2>/dev/null | awk 'NR==2 { gsub(/%/, "", $5); print $5, $3, $2 }')"

  if [[ -z "$disk_info" ]]; then
    log_warn "Unable to inspect disk usage for '$DISK_PATH'."
    return
  fi

  read -r disk_pct disk_used disk_total <<< "$disk_info"
  log_msg "Disk Usage ($DISK_PATH): ${disk_pct}% (${disk_used} / ${disk_total}) [Threshold: ${DISK_THRESHOLD}%]"

  if [[ "$disk_pct" -ge "$DISK_THRESHOLD" ]]; then
    log_warn "Disk usage on '$DISK_PATH' (${disk_pct}%) reached/exceeded threshold (${DISK_THRESHOLD}%)"
  fi
}

check_uptime_and_load() {
  local up_str load_str
  if command -v uptime >/dev/null 2>&1; then
    up_str="$(uptime -p 2>/dev/null || uptime)"
  elif [[ -r /proc/uptime ]]; then
    up_str="$(awk '{ printf "%d seconds", int($1) }' /proc/uptime)"
  else
    up_str="Unavailable"
  fi

  if [[ -r /proc/loadavg ]]; then
    load_str="$(awk '{ printf "%s %s %s (1m 5m 15m)", $1, $2, $3 }' /proc/loadavg)"
  else
    load_str="Unavailable"
  fi

  log_msg "System Uptime  : ${up_str}"
  log_msg "Load Average   : ${load_str}"
}

check_processes() {
  local proc_count
  proc_count="$(ps -e --no-headers 2>/dev/null | wc -l | awk '{print $1}')"
  log_msg "Running Procs  : ${proc_count}"

  # Highlight whether wisecow.sh is running locally if present
  if pgrep -af "wisecow\.sh" >/dev/null 2>&1; then
    log_msg "Wisecow Status : Running locally"
  else
    log_msg "Wisecow Status : Not running as a local host process"
  fi

  log_msg ""
  log_msg "Top ${PROCESS_LIMIT} Processes by CPU:"
  while IFS= read -r line; do
    log_msg "  $line"
  done < <(ps -eo pid,comm,%cpu,%mem --sort=-%cpu | head -n $((PROCESS_LIMIT + 1)))
}

main() {
  parse_args "$@"
  check_environment

  local timestamp host cpu_pct
  timestamp="$(date -u '+%Y-%m-%d %H:%M:%S UTC')"
  host="$(hostname 2>/dev/null || echo 'unknown-host')"

  log_msg "============================================================"
  log_msg "System Health Report | Host: ${host} | Time: ${timestamp}"
  log_msg "============================================================"

  cpu_pct="$(get_cpu_usage)"
  if [[ "$cpu_pct" == "N/A" ]]; then
    log_msg "CPU Usage      : Unavailable (/proc/stat not readable)"
  else
    log_msg "CPU Usage      : ${cpu_pct}% [Threshold: ${CPU_THRESHOLD}%]"
    if [[ "$cpu_pct" -ge "$CPU_THRESHOLD" ]]; then
      log_warn "CPU usage (${cpu_pct}%) reached/exceeded threshold (${CPU_THRESHOLD}%)"
    fi
  fi

  check_memory
  check_disk
  check_uptime_and_load
  check_processes

  log_msg "============================================================"
  if [[ "$WARNINGS" -gt 0 ]]; then
    log_msg "SUMMARY: UNHEALTHY / WARNINGS DETECTED (${WARNINGS} alert(s))"
    exit 1
  else
    log_msg "SUMMARY: HEALTHY (all metrics within thresholds)"
    exit 0
  fi
}

main "$@"
