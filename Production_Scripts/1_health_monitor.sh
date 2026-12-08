#!/usr/bin/env bash
set -euo pipefail

DISK_THRESHOLD=85
MEM_THRESHOLD=90
SERVICES=("sshd")
WEBHOOK_URL=""
LOG_FILE="/var/log/health-monitor.log"

usage() {
    echo "Usage: $0 [--disk-threshold PCT] [--mem-threshold PCT] [--services \"svc1 svc2\"] [--webhook URL]"
    exit 1
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --disk-threshold) DISK_THRESHOLD="$2"; shift 2 ;;
        --mem-threshold)  MEM_THRESHOLD="$2"; shift 2 ;;
        --services)       IFS=' ' read -r -a SERVICES <<< "$2"; shift 2 ;;
        --webhook)        WEBHOOK_URL="$2"; shift 2 ;;
        -h|--help)        usage ;;
        *)                echo "Unknown option: $1"; usage ;;
    esac
done

log_msg() {
    local level="$1"
    local msg="$2"
    local ts
    ts=$(date -u +"%Y-%m-%dT%H:%M:%SZ")
    echo "[$ts] [$level] $msg" | tee -a "$LOG_FILE"
}

send_alert() {
    local msg="$1"
    if [[ -n "$WEBHOOK_URL" ]]; then
        curl -s -X POST -H "Content-Type: application/json" \
            -d "{\"content\": \"**[$(hostname)] ALERT:** $msg\"}" \
            "$WEBHOOK_URL" >/dev/null || true
    fi
}

check_disk() {
    local usage
    usage=$(df -P / | awk 'NR==2 {gsub("%",""); print $5}')
    if (( usage >= DISK_THRESHOLD )); then
        log_msg "WARN" "Root disk usage at ${usage}% (threshold: ${DISK_THRESHOLD}%)"
        send_alert "Root disk usage at ${usage}% on $(hostname)"
    else
        log_msg "INFO" "Disk usage OK (${usage}%)"
    fi
}

check_memory() {
    local mem_pct
    mem_pct=$(free | awk '/Mem:/ {printf("%.0f", $3/$2 * 100)}')
    if (( mem_pct >= MEM_THRESHOLD )); then
        log_msg "WARN" "Memory usage at ${mem_pct}% (threshold: ${MEM_THRESHOLD}%)"
        send_alert "Memory usage at ${mem_pct}% on $(hostname)"
    else
        log_msg "INFO" "Memory usage OK (${mem_pct}%)"
    fi
}

check_services() {
    for svc in "${SERVICES[@]}"; do
        if systemctl is-active --quiet "$svc"; then
            log_msg "INFO" "Service '$svc' is active"
        else
            log_msg "ERROR" "Service '$svc' is down. Attempting restart..."
            if systemctl restart "$svc"; then
                log_msg "INFO" "Service '$svc' recovered successfully"
                send_alert "Service '$svc' crashed and was auto-restarted on $(hostname)"
            else
                log_msg "CRITICAL" "Failed to restart service '$svc'"
                send_alert "CRITICAL: Service '$svc' failed to restart on $(hostname)"
            fi
        fi
    done
}

main() {
    check_disk
    check_memory
    check_services
}

main
