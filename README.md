# Quán Cafe

App bán hàng và quản lý quán cà phê (đồ uống, cơm, đồ ăn vặt) cho Windows, Android, iOS.
Viết bằng Flutter, dữ liệu lưu SQLite trên máy (chạy được khi mất mạng), đồng bộ lên Supabase.

## Tiến độ
- [x] Bước 1: Nền móng: cơ sở dữ liệu, đăng nhập PIN, phân quyền chủ quán / nhân viên, schema Supabase
- [x] Bước 2: Bán hàng, in hóa đơn USB, nhập món, cài đặt máy in
- [ ] Bước 3: Kho (trừ theo số lượng, cảnh báo hết hàng), lịch làm, chấm công, báo cáo
- [ ] Bước 4: Đồng bộ Supabase, build Android/iOS, chạy thử ở quán

## Chạy thử trên Windows
1. Cài Flutter: https://docs.flutter.dev/get-started/install/windows (kèm Visual Studio "Desktop development with C++").
2. Trong thư mục này chạy:
   ```
   flutter pub get
   dart run build_runner build
   flutter run -d windows
   ```
3. Lần đầu mở app sẽ yêu cầu tạo tài khoản chủ quán và mã PIN.

## Kiểm thử
```
flutter test
```

## Cấu trúc
- `lib/data/tables.dart`: các bảng (danh mục nhiều cấp, món, kho, nhân viên, ca, chấm công, đơn hàng)
- `lib/data/database.dart`: truy vấn, dữ liệu mặc định, nhập kho
- `lib/auth/auth_service.dart`: đăng nhập PIN và phân quyền
- `lib/ui/`: màn hình
- `supabase/schema.sql`: chạy trong Supabase SQL Editor để tạo bảng trên server

## Ghi chú
- Giá lưu bằng số nguyên (đồng).
- Mọi bảng có `id` UUID, `updated_at`, `deleted` (xóa mềm) và `synced` để đồng bộ.
- iPhone/iPad không in qua USB; in hóa đơn ở máy tính tiền Windows.
