# Quán Cafe

App bán hàng và quản lý quán cà phê (đồ uống, cơm, đồ ăn vặt) cho Windows, Android, iOS.
Viết bằng Flutter, dữ liệu lưu SQLite trên máy (chạy được khi mất mạng), đồng bộ lên Supabase.

## Tiến độ
- [x] Bước 1: Nền móng: cơ sở dữ liệu, đăng nhập PIN, phân quyền chủ quán / nhân viên, schema Supabase
- [x] Bước 2: Bán hàng, in hóa đơn USB, nhập món, cài đặt máy in
- [x] Bước 3: Kho (trừ theo số lượng, cảnh báo hết hàng), lịch làm, chấm công, báo cáo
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

## Đồng bộ dữ liệu (Supabase)
1. Trong Supabase > SQL Editor, chạy toàn bộ `supabase/schema.sql` (chạy lại nhiều lần không sao).
2. Authentication > Users > **Add user** > Create new user: nhập email + mật khẩu của quán, tick **Auto Confirm User**.
   Đây là tài khoản chung của quán, mọi máy (máy tính tiền, điện thoại) đăng nhập cùng tài khoản này.
3. Build app kèm thông tin Supabase:
   ```
   flutter run -d windows --dart-define=SUPABASE_URL=https://xxxx.supabase.co --dart-define=SUPABASE_ANON_KEY=eyJ...
   ```
4. Trong app: Cài đặt > Đồng bộ dữ liệu > nhập email, mật khẩu tài khoản quán > Kết nối.
   App tự đồng bộ mỗi phút, mất mạng vẫn bán bình thường, có mạng lại sẽ tự gửi lên.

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
