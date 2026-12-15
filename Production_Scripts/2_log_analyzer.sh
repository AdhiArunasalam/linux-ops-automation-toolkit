#!/usr/bin/env bash
set -euo pipefail

ACCESS_LOG=""
AUTH_LOG=""
BAN_THRESHOLD=10
APPLY_BAN=false

usage() {
    echo "Usage: $0 --access-log FILE [--auth-log FILE] [--ban-threshold N] [--apply-ban]"
    exit 1
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --access-log)    ACCESS_LOG="$2"; shift 2 ;;
        --auth-log)      AUTH_LOG="$2"; shift 2 ;;
        --ban-threshold) BAN_THRESHOLD="$2"; shift 2 ;;
        --apply-ban)     APPLY_BAN=true; shift ;;
        -h|--help)       usage ;;
        *)               echo "Unknown option: $1"; usage ;;
    esac
done

[[ -z "$ACCESS_LOG" || ! -f "$ACCESS_LOG" ]] && { echo "Error: Valid --access-log required."; exit 1; }

echo "=========================================="
echo " WEB ACCESS LOG SUMMARY: $ACCESS_LOG"
echo "=========================================="

TOTAL_REQ=$(wc -l < "$ACCESS_LOG")
ERR_4XX=$(awk '$9 ~ /^4[0-9]{2}$/ {count++} END {print count+0}' "$ACCESS_LOG")
ERR_5XX=$(awk '$9 ~ /^5[0-9]{2}$/ {count++} END {print count+0}' "$ACCESS_LOG")

echo "Total Requests : $TOTAL_REQ"
echo "4xx Client Err : $ERR_4XX"
echo "5xx Server Err : $ERR_5XX"

echo -e "\n--- Top 10 Requesting IPs ---"
awk '{print $1}' "$ACCESS_LOG" | sort | uniq -c | sort -rn | head -n 10

echo -e "\n--- Top 10 Requested Endpoints ---"
awk '{print $7}' "$ACCESS_LOG" | sort | uniq -c | sort -rn | head -n 10

echo -e "\n--- HTTP Status Code Breakdown ---"
awk '{print $9}' "$ACCESS_LOG" | sort | uniq -c | sort -rn

if [[ -n "$AUTH_LOG" && -f "$AUTH_LOG" ]]; then
    echo -e "\n=========================================="
    echo " SSH BRUTE-FORCE ANALYSIS: $AUTH_LOG"
    echo "=========================================="

    grep "Failed password" "$AUTH_LOG" \
        | grep -oE '([0-9]{1,3}\.){3}[0-9]{1,3}' \
        | sort | uniq -c | sort -rn \
        | while read -r count ip; do
            if (( count >= BAN_THRESHOLD )); then
                echo "[SUSPICIOUS] IP $ip had $count failed attempts"
                if [[ "$APPLY_BAN" == true ]] && command -v ufw >/dev/null 2>&1; then
                    ufw deny from "$ip" to any >/dev/null
                    echo "  -> Blocked $ip via UFW"
                else
                    echo "  -> Dry-run mode (pass --apply-ban to block via UFW)"
                fi
            fi
        done
fi
