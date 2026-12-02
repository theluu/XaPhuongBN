#!/usr/bin/env bash
# Cài đặt từ gói dữ liệu bàn giao (deploy/db/) vào một máy MỚI (CSDL trống).
#   ./scripts/import-db.sh [local|staging]        (mặc định: local)
# Thực hiện: khởi động CSDL → nạp ioc-xp.dump → build + chạy backend/frontend
#            → nạp tệp đính kèm → đặt mật khẩu mọi tài khoản = SEED_PASSWORD trong .env.
set -euo pipefail
cd "$(dirname "$0")/.."
ENV="${1:-local}"
[[ "$ENV" =~ ^(local|staging)$ ]] || { echo "Dùng: $0 local|staging"; exit 1; }
[[ -f .env ]] || { echo "Thiếu .env (cp .env.example .env rồi đặt mật khẩu/bí mật riêng)"; exit 1; }
source .env
: "${SEED_PASSWORD:?Đặt SEED_PASSWORD trong .env (mật khẩu đăng nhập của các tài khoản sau khi nạp)}"
DUMP=deploy/db/ioc-xp.dump; FILES_TGZ=deploy/db/filestore.tar.gz
[[ -f "$DUMP" ]] || { echo "Không thấy $DUMP"; exit 1; }
U="${POSTGRES_USER:-ioc}"; DB="${POSTGRES_DB:-ioc}"
if [[ "$ENV" == local ]]; then F=(-f docker-compose.yml -f docker-compose.dev.yml); else F=(-f docker-compose.yml -f docker-compose.prod.yml); fi
dc() { docker compose "${F[@]}" "$@"; }

echo "==> Khởi động CSDL"
dc up -d db
# lần đầu, image postgis chạy một máy chủ tạm để khởi tạo rồi khởi động lại → chờ khởi tạo xong hẳn
for i in $(seq 1 90); do dc logs db 2>&1 | grep -qE 'init process complete|Skipping initialization' && break; sleep 2; done
for i in $(seq 1 60); do dc exec -T db psql -U "$U" -d "$DB" -Atc 'SELECT 1' >/dev/null 2>&1 && break; sleep 2; done
N=$(dc exec -T db psql -U "$U" -d "$DB" -Atc "SELECT count(*) FROM pg_tables WHERE schemaname='public' AND tablename <> 'spatial_ref_sys'")
if [[ "$N" != 0 ]]; then
  echo "CSDL '$DB' đã có $N bảng. Script này chỉ nạp vào CSDL trống."
  echo "Muốn làm lại từ đầu (XÓA HẾT dữ liệu): docker compose down -v   rồi chạy lại."
  exit 1
fi

echo "==> Nạp CSDL từ $DUMP"
dc exec -T db pg_restore -U "$U" -d "$DB" --no-owner --no-acl < "$DUMP" 2>&1 | grep -vE 'already exists|CREATE SCHEMA|spatial_ref_sys|errors ignored|^$' || true
dc exec -T db psql -U "$U" -d "$DB" -Atc "SELECT 'Đã nạp: '||count(*)||' tài khoản, Alembic '||(SELECT version_num FROM alembic_version) FROM app_user"

echo "==> Build và khởi động backend, frontend (tạo vai trò ioc_app, phân quyền, RLS)"
dc up -d --build
for i in $(seq 1 90); do curl -fsS localhost:6680/api/health >/dev/null 2>&1 && break; sleep 2; done
curl -fsS localhost:6680/api/health || { echo; echo "Hệ thống chưa sẵn sàng: docker compose logs backend"; exit 1; }
echo

if [[ -f "$FILES_TGZ" ]]; then
  echo "==> Nạp tệp đính kèm"
  dc exec -T backend sh -c 'tar xzf - -C /data/storage' < "$FILES_TGZ"
fi

echo "==> Đặt mật khẩu mọi tài khoản = SEED_PASSWORD"
dc exec -T backend python - <<'PY'
import asyncio, os
from sqlalchemy import text
from app.auth.security import hash_password
from app.core.db import engine
async def main():
    async with engine("admin").begin() as c:
        n = (await c.execute(text("UPDATE app_user SET password_hash=:h, totp_secret=NULL, totp_last=NULL, failed_count=0, locked_until=NULL"),
                             {"h": hash_password(os.environ["SEED_PASSWORD"])})).rowcount
    print(f"Đã đặt mật khẩu cho {n} tài khoản")
asyncio.run(main())
PY
echo "==> Xong: http://localhost:6680  (tài khoản: xem README, mật khẩu = SEED_PASSWORD trong .env)"
