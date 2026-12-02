# IOC-XP — Nền tảng điều hành số xã/phường

Nền tảng dùng chung cho các xã/phường theo **Dự thảo Kịch bản IOC phường Việt Yên** (`docs/spec/`).
Tài liệu: [Tổng quan](docs/01_Tong_quan.md) · [Kiến trúc](docs/04_Kien_truc.md) · [Vận hành](docs/05_Van_hanh.md) · [Kịch bản demo](docs/DEMO_SCRIPT.md) · [Truy vết yêu cầu](docs/TRUY_VET_YEU_CAU.md)

**Công nghệ:** Backend Python 3.12 / FastAPI / SQLAlchemy (async) / Alembic · CSDL PostgreSQL 16 + PostGIS 3.4 (Row-Level Security theo đơn vị) · Frontend Vue 3 + Vite, phục vụ qua nginx · Đóng gói Docker Compose.

---

## 1. Yêu cầu

| Thành phần | Phiên bản | Ghi chú |
|---|---|---|
| Docker + Docker Compose v2 | Docker 24+ | Bắt buộc. macOS/Windows: Docker Desktop; Linux: docker-ce + compose plugin |
| Git | bất kỳ | |
| Node.js | 20+ | Chỉ cần nếu chạy kiểm thử giao diện / `deploy.sh` |
| Cổng trống | 6680 (web), 5442 & 8090 (chỉ chế độ local) | Mạng Docker dùng dải `10.89.0.0/24` — không được trùng mạng khác trên máy |

## 2. Cài đặt nhanh với dữ liệu bàn giao (khuyến nghị)

Kho có sẵn gói dữ liệu bàn giao trong `deploy/db/` (xem `deploy/db/MANIFEST.txt`):
- `ioc-xp.dump` — CSDL (pg_dump, schema `public`, Alembic `0010`): 4 đơn vị (Nền tảng, Tỉnh Bắc Ninh, Phường Việt Yên, Phường Nếnh), 35 tài khoản, dữ liệu minh họa đầy đủ.
- `filestore.tar.gz` — tệp đính kèm (ảnh, văn bản, minh chứng).

```bash
git clone https://github.com/theluu/XaPhuongBN.git ioc-xp && cd ioc-xp
cp .env.example .env
#   Sửa .env: đặt POSTGRES_PASSWORD, APP_DB_PASSWORD, JWT_SECRET (≥ 32 ký tự), BACKUP_PASSPHRASE
#   và SEED_PASSWORD = mật khẩu đăng nhập chung cho các tài khoản sau khi nạp (VD: Demo@2026xp)
#   Sinh chuỗi ngẫu nhiên: openssl rand -hex 32
./scripts/import-db.sh local       # hoặc: ./scripts/import-db.sh staging  (cấu hình như thật: 2FA, Alembic, 4 worker)
```

Script sẽ: khởi động CSDL → nạp `ioc-xp.dump` → build & chạy backend + frontend (tự tạo vai trò `ioc_app`, phân quyền, RLS) → nạp tệp đính kèm → đặt mật khẩu **mọi** tài khoản = `SEED_PASSWORD`.
Chỉ chạy trên CSDL trống; muốn làm lại từ đầu: `docker compose down -v` (**xóa hết dữ liệu**) rồi chạy lại.

Mở **http://localhost:6680** và đăng nhập (mật khẩu = `SEED_PASSWORD`):

| Nhóm | Tài khoản |
|---|---|
| Quản trị nền tảng | `nentang` (quản lý mọi xã/phường, tài khoản; "Vào quản trị nội dung" để sửa dữ liệu từng phường) |
| Phường Việt Yên | `bithu`, `chutich`, `ketoan`, `xacnhan`, `canbo1`, `qtphuong`, `xem` |
| Phường Nếnh | `nenh.bithu`, `nenh.chutich`, `nenh.ketoan`, `nenh.xacnhan`, `nenh.canbo1`, `nenh.qtphuong`, `nenh.xem`, `nenh.thue` |
| Cơ quan chuyên ngành | `sotaichinh`, `khobac`, `thue`, `congan`, `soxaydung`, `banqlda`, `sogddt`, `bhxh`, `moitruong`, `thongke` (Nếnh: thêm tiền tố `nenh.`) |

> Gói dữ liệu trên git **đã xóa băm mật khẩu và khóa 2 lớp** (kho công khai). Ở chế độ `staging` (bật 2FA), mỗi tài khoản sẽ được yêu cầu đăng ký lại mã 2 lớp ở lần đăng nhập đầu.

## 3. Cài đặt trống (không dùng dữ liệu bàn giao)

```bash
cp .env.example .env              # đổi toàn bộ mật khẩu, bí mật
(cd frontend && npm ci)           # cần cho bước kiểm thử giao diện
./scripts/deploy.sh local         # kiểm thử → build → nạp dữ liệu mẫu (seed) Việt Yên + Nếnh
```
- `./scripts/deploy.sh staging` — cấu hình như thật + dữ liệu minh họa (để demo).
- `./scripts/deploy.sh live` — môi trường thật, **không** nạp dữ liệu minh họa; tạo quản trị đầu tiên:
  `docker compose exec backend python -m app.cli create-platform-admin <ten_dang_nhap> "<Họ tên>"`.
- Máy chủ không có Docker (systemd + nginx): xem [Vận hành](docs/05_Van_hanh.md) mục "Máy chủ dùng chung" và `scripts/deploy-server.sh`.
- HTTPS / tên miền: Caddy theo `deploy/Caddyfile.snippet` (môi trường thật chỉ mở `127.0.0.1:6680`).

## 4. Cấu hình `.env`

| Biến | Ý nghĩa |
|---|---|
| `POSTGRES_USER`, `POSTGRES_PASSWORD`, `POSTGRES_DB` | Tài khoản chủ sở hữu CSDL (dùng cho khởi tạo, Alembic) |
| `APP_DB_PASSWORD` | Mật khẩu vai trò `ioc_app` mà ứng dụng dùng (không phải superuser, chịu RLS) |
| `JWT_SECRET` | Khóa ký phiên đăng nhập, ≥ 32 ký tự ngẫu nhiên |
| `REQUIRE_2FA` | Bắt buộc xác thực 2 lớp (môi trường thật luôn bật) |
| `SEED_PASSWORD` | Mật khẩu tài khoản demo khi seed / khi `import-db.sh` |
| `APP_ENV` | `local` / `production` |
| `RECAPTCHA_SITE_KEY`, `RECAPTCHA_SECRET`, `RECAPTCHA_HOSTNAMES` | reCAPTCHA v2 cho trang đăng nhập; để trống để tắt |
| `BACKUP_PASSPHRASE` | Khóa mã hóa bản sao lưu (`scripts/backup.sh`) |

`.env` **không** đưa lên git.

## 5. Dữ liệu: xuất, sao lưu, khôi phục

| Việc | Lệnh |
|---|---|
| Xuất lại gói bàn giao (xóa mật khẩu, đưa lên git được) | `./scripts/export-db.sh` → `deploy/db/` |
| Nạp gói bàn giao vào máy mới | `./scripts/import-db.sh local\|staging` |
| Sao lưu đầy đủ, mã hóa GPG (giữ 30 bản, **không** đưa lên git) | `./scripts/backup.sh` → `backups/` |
| Khôi phục bản sao lưu (ghi đè) | `./scripts/restore.sh backups/ioc-xp-YYYYmmdd-HHMMSS.tar.gpg` |
| Nạp thủ công bằng psql/pg_restore | `pg_restore -U ioc -d ioc --no-owner --no-acl deploy/db/ioc-xp.dump` vào CSDL PostGIS trống, rồi khởi động backend (tự tạo `ioc_app` + RLS) |

## 6. Lệnh thường dùng

```bash
docker compose ps                                   # trạng thái
docker compose logs -f backend                      # nhật ký backend
docker compose -f docker-compose.yml -f docker-compose.dev.yml up -d   # chạy lại (local)
docker compose down                                 # dừng (giữ dữ liệu)
docker compose exec db psql -U ioc -d ioc           # vào CSDL
curl -fsS http://localhost:6680/api/health          # {"status":"ok","db":"ok"}
```

## 7. Kiểm thử

```bash
./scripts/test-be.sh              # backend: pytest trong container
cd frontend && npm ci && npx vitest run     # giao diện
```

## 8. Cấu trúc thư mục

```
backend/        FastAPI: app/ (mã nguồn), migrations/ (Alembic), seeds/ (danh mục, gói chỉ tiêu, dữ liệu minh họa), tests/
frontend/       Vue 3 + Vite, nginx.conf
deploy/         Caddyfile.snippet, db/ (gói dữ liệu bàn giao)
scripts/        deploy, import-db/export-db, backup/restore, deploy-server, test-be
docs/           Tài liệu tổng quan, kiến trúc, vận hành, demo, đặc tả (spec/)
```

## 9. Sự cố thường gặp

- **"Pool overlaps with other one on this host"**: dải `10.89.0.0/24` đã bị mạng Docker khác dùng → `docker network ls`, xóa mạng trùng hoặc đổi dải trong `docker-compose.yml` (đồng thời đổi `FORWARDED_ALLOW_IPS`, `TRUSTED_PROXY`).
- **Cổng 6680 bận**: đổi `ports` của `frontend` trong `docker-compose.yml`.
- **Backend không lên** ("Nâng cấp CSDL (alembic) thất bại", sai mật khẩu): xem `docker compose logs backend`; kiểm tra `.env`. Đổi mật khẩu trong `.env` sau khi CSDL đã tạo thì phải `docker compose down -v` rồi cài lại (hoặc đổi mật khẩu trong PostgreSQL).
- **Môi trường thật từ chối khởi động**: `JWT_SECRET` còn mặc định hoặc `REQUIRE_2FA` chưa bật.
- **Quên mật khẩu tài khoản**: quản trị đơn vị đặt lại ở Quản trị đơn vị → Người dùng; hoặc chạy lại bước đặt mật khẩu cuối trong `scripts/import-db.sh`.
