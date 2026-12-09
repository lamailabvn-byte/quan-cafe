# Quán Cafe

App bán hàng và quản lý quán cà phê (đồ uống, cơm, đồ ăn vặt) cho Windows, Android, iOS.
Viết bằng Flutter, dữ liệu lưu SQLite trên máy (chạy được khi mất mạng), đồng bộ lên Supabase.

## Tiến độ
- [x] Bước 1: Nền móng: cơ sở dữ liệu, đăng nhập PIN, phân quyền chủ quán / nhân viên, schema Supabase
- [x] Bước 2: Bán hàng, in hóa đơn USB, nhập món, cài đặt máy in
- [x] Bước 3: Kho (trừ theo số lượng, cảnh báo hết hàng), lịch làm, chấm công, báo cáo
- [x] Bước 4: Đồng bộ Supabase, hướng dẫn build Windows/Android/iOS
- [ ] Chạy thử ở quán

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
3. URL và khóa publishable của quán đã gắn sẵn trong `lib/config.dart`. Muốn đổi sang project khác thì build kèm
   `--dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...`.
4. Trong app: Cài đặt > Đồng bộ dữ liệu > nhập email, mật khẩu tài khoản quán > Kết nối.
   App tự đồng bộ mỗi phút, mất mạng vẫn bán bình thường, có mạng lại sẽ tự gửi lên.

## Đóng gói cài đặt

Trước khi build lần nào cũng chạy `flutter pub get` và `dart run build_runner build`.

### Windows (máy tính tiền)
Cần Windows 10/11, Flutter và Visual Studio 2022 (gói "Desktop development with C++").
```
flutter build windows --release
```
Thư mục `build\windows\x64\runner\Release\` là app hoàn chỉnh: chép cả thư mục sang máy tính tiền,
chạy `quan_cafe.exe` (tạo shortcut ra Desktop cho tiện). Máy in USB cần cài driver trước để hiện trong danh sách.

### Android (điện thoại, máy tính bảng)
Cần Android Studio (để có Android SDK).
```
flutter build apk --release
```
File cài: `build/app/outputs/flutter-apk/app-release.apk`. Gửi qua Zalo/USB vào máy, mở ra cài
(cho phép "Cài ứng dụng không rõ nguồn gốc"). Muốn đưa lên Google Play thì cần tạo khóa ký riêng.

### iOS (iPhone, iPad)
Bắt buộc có máy Mac + Xcode và tài khoản Apple Developer (99 USD/năm) để cài lên máy thật hoặc TestFlight.
```
flutter build ipa --release
```
Sau đó mở Xcode > Organizer để tải lên TestFlight, nhân viên cài qua app TestFlight.
iPhone/iPad không in được qua USB, chỉ dùng để gọi món, chấm công, xem lịch.

## Kiểm thử
```
flutter test
```
Thử đồng bộ với Supabase thật (nên dùng tài khoản thử):
```
QC_EMAIL=... QC_PASSWORD=... flutter test test/live_supabase_test.dart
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

## Tài khoản quán & giữ dữ liệu (v1.2)
- Mở app lần đầu: **Đăng ký mới** (tên quán, email, mật khẩu) hoặc **Đăng nhập** nếu quán đã có tài khoản. Đăng nhập trên máy mới / sau khi cài lại sẽ tải toàn bộ dữ liệu quán về.
- "Dùng thử không cần tài khoản": dữ liệu chỉ nằm trên máy; trang chính sẽ nhắc tạo tài khoản.
- Ký APK: `android/key.properties` (không đưa lên git) trỏ tới khoá cố định. **Mọi bản cập nhật phải ký cùng khoá** thì cài đè mới giữ dữ liệu. Không có file này thì build dùng khoá debug của máy build.

## Bản web (iPhone, máy tính có trình duyệt)
- Build: `flutter build web --release --no-web-resources-cdn`. Thư mục `build/web` chép lên bất kỳ chỗ host tĩnh có HTTPS (Netlify, Cloudflare Pages, server riêng).

### Đưa web lên Cloudflare tự động

Workflow `.github/workflows/web-cloudflare.yml` build web và đưa lên Worker `yenlancoffee`
(https://yenlancoffee.9-an-au.workers.dev/). Không tự chạy khi đẩy code (quán đang bán, chỉ
cập nhật buổi tối): vào tab **Actions > Đưa web lên Cloudflare > Run workflow**.
Cần secret `CLOUDFLARE_API_TOKEN` (mẫu "Edit Cloudflare Workers") và `CLOUDFLARE_ACCOUNT_ID`.
App in `QuanCafe-In.zip` nằm ở `web/tools/` nên tự có trong bản web.
- Dữ liệu trên web lưu trong trình duyệt (sql.js + IndexedDB, file `web/sql-wasm.js` + `web/sql-wasm.wasm` từ npm sql.js 1.13.0) và đồng bộ qua tài khoản quán.
- iPhone: mở bằng Safari, bấm Chia sẻ > "Thêm vào MH chính".
- Bản web chưa in trực tiếp ra máy in.

## Bản iOS (.ipa chưa ký)
Đẩy code lên nhánh `release-ios` → GitHub Actions build trên Mac, file `QuanCafe.ipa` nằm ở trang Releases.
