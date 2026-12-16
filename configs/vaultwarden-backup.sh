#!/usr/bin/env bash
# /usr/local/sbin/vaultwarden-backup.sh (chmod 700, root:root)
# Backup atomico a quente (SQLite WAL) + criptografia em fluxo AES-256-CBC + retencao de 14 dias.

set -euo pipefail

DATA_DIR="/var/lib/vaultwarden/data"
BACKUP_DIR="/var/backups/vaultwarden"
KEY_FILE="/etc/homesrv/vw-backup.key"
STAMP="$(date +%Y-%m-%d_%H%M%S)"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT

sqlite3 "$DATA_DIR/db.sqlite3" ".backup '$STAGE/db.sqlite3'"

for item in rsa_key.pem rsa_key.pub.pem rsa_key.der rsa_key.pub.der attachments sends config.json; do
  if [ -e "$DATA_DIR/$item" ]; then
    cp -a "$DATA_DIR/$item" "$STAGE/"
  fi
done

tar -C "$STAGE" -czf - . | openssl enc -aes-256-cbc -pbkdf2 -iter 600000 -salt -pass "file:$KEY_FILE" -out "$BACKUP_DIR/vw-$STAMP.tar.gz.enc"
chmod 600 "$BACKUP_DIR/vw-$STAMP.tar.gz.enc"

find "$BACKUP_DIR" -maxdepth 1 -name 'vw-*.tar.gz.enc' -mtime +14 -delete
