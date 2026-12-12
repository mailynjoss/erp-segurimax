#!/usr/bin/env bash
# Respaldo diario: Gitea (repos+config) y Postgres dev. Conserva 14 días.
# Cron:  0 3 * * *  /opt/serlogin-dev/backup/backup.sh
set -euo pipefail
cd /opt/serlogin-dev
DEST=/opt/backups; mkdir -p "$DEST"
TS=$(date +%F)

docker compose exec -T -u git gitea gitea dump -c /data/gitea/conf/app.ini -f - \
  > "$DEST/gitea-$TS.zip"
docker compose exec -T postgres-dev pg_dump -U serlogin_dev -Fc serlogin_dev \
  > "$DEST/pg-dev-$TS.dump"

find "$DEST" -type f -mtime +14 -delete
# Recomendado: copiar $DEST a otro lugar (rclone/rsync a otro disco o máquina)
