#!/usr/bin/env bash
set -euo pipefail


SRC_DIR=""
BACKUP_DIR="/var/backups/custom"
S3_BUCKET=""
REMOTE_SSH=""
RETENTION_DAYS=7

usage() {
    echo "Usage: $0 --src DIR [--dest DIR] [--s3-bucket s3://bucket/path] [--remote user@host:/path] [--retention-days 7]"
    exit 1
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --src)            SRC_DIR="$2"; shift 2 ;;
        --dest)           BACKUP_DIR="$2"; shift 2 ;;
        --s3-bucket)      S3_BUCKET="$2"; shift 2 ;;
        --remote)         REMOTE_SSH="$2"; shift 2 ;;
        --retention-days) RETENTION_DAYS="$2"; shift 2 ;;
        -h|--help)        usage ;;
        *)                echo "Unknown option: $1"; usage ;;
    esac
done

[[ -z "$SRC_DIR" || ! -d "$SRC_DIR" ]] && { echo "Error: Valid --src directory required."; exit 1; }

mkdir -p "$BACKUP_DIR"
TS=$(date +"%Y%m%d_%H%M%S")
BASENAME=$(basename "$SRC_DIR")
ARCHIVE="$BACKUP_DIR/${BASENAME}_${TS}.tar.gz"
CHECKSUM="${ARCHIVE}.sha256"

echo "[1/4] Creating archive: $ARCHIVE"
tar -czf "$ARCHIVE" -C "$(dirname "$SRC_DIR")" "$BASENAME"

echo "[2/4] Generating SHA-256 checksum..."
sha256sum "$ARCHIVE" > "$CHECKSUM"

if [[ -n "$S3_BUCKET" ]]; then
    echo "[3/4] Uploading to AWS S3: $S3_BUCKET"
    aws s3 cp "$ARCHIVE" "$S3_BUCKET/"
    aws s3 cp "$CHECKSUM" "$S3_BUCKET/"
elif [[ -n "$REMOTE_SSH" ]]; then
    echo "[3/4] Syncing over SSH to: $REMOTE_SSH"
    rsync -avz "$ARCHIVE" "$CHECKSUM" "$REMOTE_SSH/"
else
    echo "[3/4] Local backup only (no remote target specified)"
fi

echo "[4/4] Pruning backups older than $RETENTION_DAYS days..."
find "$BACKUP_DIR" -type f -name "${BASENAME}_*.tar.gz*" -mtime +"$RETENTION_DAYS" -delete

echo "Backup completed successfully."
