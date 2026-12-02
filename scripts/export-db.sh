#!/usr/bin/env bash
# Xuất CSDL + tệp đính kèm thành gói bàn giao trong deploy/db/ (để đưa lên git).
#   ./scripts/export-db.sh
# Kho git công khai → gói xuất ĐÃ XÓA băm mật khẩu và khóa 2 lớp của mọi tài khoản.
# Bên nhận đặt mật khẩu mới bằng ./scripts/import-db.sh (lấy SEED_PASSWORD trong .env của họ).
# Bản sao lưu đầy đủ (kể cả mật khẩu) dùng ./scripts/backup.sh (mã hóa, không đưa lên git).
set -euo pipefail
cd "$(dirname "$0")/.."
source .env
U="${POSTGRES_USER:-ioc}"; DB="${POSTGRES_DB:-ioc}"; TMPDB="${DB}_export_tmp"
OUT=deploy/db; mkdir -p "$OUT"
dc() { docker compose "$@"; }
psql_() { dc exec -T db psql -U "$U" -v ON_ERROR_STOP=1 -q "$@"; }

echo "==> Sao chép CSDL sang bản tạm và xóa thông tin xác thực"
psql_ -d postgres -c "DROP DATABASE IF EXISTS $TMPDB" -c "CREATE DATABASE $TMPDB TEMPLATE template_postgis"
dc exec -T -e U="$U" -e DB="$DB" -e TMPDB="$TMPDB" db sh -ec '
  pg_dump -U "$U" -d "$DB" -n public -Fc --no-owner --no-acl -f /tmp/full.dump
  pg_restore -l /tmp/full.dump | grep -vE "SCHEMA - public|TABLE DATA public spatial_ref_sys" > /tmp/full.list
  pg_restore -U "$U" -d "$TMPDB" --no-owner --no-acl --exit-on-error -L /tmp/full.list /tmp/full.dump
  rm -f /tmp/full.dump /tmp/full.list'
psql_ -d "$TMPDB" -c "UPDATE app_user SET password_hash='!dat-lai-bang-import-db', totp_secret=NULL, totp_last=NULL, token_version=token_version+1"

echo "==> Xuất CSDL"
dc exec -T db pg_dump -U "$U" -d "$TMPDB" -n public -Fc --no-owner --no-acl > "$OUT/ioc-xp.dump"
psql_ -d postgres -c "DROP DATABASE $TMPDB"

echo "==> Xuất tệp đính kèm"
dc exec -T backend tar czf - -C /data/storage . > "$OUT/filestore.tar.gz"

REV=$(dc exec -T db psql -U "$U" -d "$DB" -Atc "SELECT version_num FROM alembic_version" 2>/dev/null || echo "?")
{
  echo "Xuất lúc: $(date '+%Y-%m-%d %H:%M:%S %z')"
  echo "Mã nguồn: $(git rev-parse --short HEAD)"
  echo "Alembic: $REV"
  echo "Kích thước: $(du -h "$OUT/ioc-xp.dump" | cut -f1) CSDL, $(du -h "$OUT/filestore.tar.gz" | cut -f1) tệp"
  echo "Số dòng các bảng chính:"
  dc exec -T db psql -U "$U" -d "$DB" -Atc "SELECT '  '||t||': '||n FROM (VALUES
    ('tenant',(SELECT count(*) FROM tenant)),('app_user',(SELECT count(*) FROM app_user)),
    ('feedback_ticket',(SELECT count(*) FROM feedback_ticket)),('indicator_value',(SELECT count(*) FROM indicator_value)),
    ('stored_file',(SELECT count(*) FROM stored_file)),('audit_log',(SELECT count(*) FROM audit_log))) v(t,n)"
} > "$OUT/MANIFEST.txt"
cat "$OUT/MANIFEST.txt"
echo "==> Xong: $OUT/ioc-xp.dump, $OUT/filestore.tar.gz"
