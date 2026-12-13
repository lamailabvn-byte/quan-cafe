import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';

import '../data/database.dart';

enum Role { admin, owner, staff, pos }

/// Tên vai trò hiển thị.
String roleLabel(String role) => switch (role) {
  'admin' => 'Quản trị viên (Admin)',
  'owner' => 'Chủ quán',
  'pos' => 'Máy bán hàng',
  _ => 'Nhân viên',
};

/// Đăng nhập bằng PIN, chạy hoàn toàn trên máy (không cần mạng).
class AuthService extends ChangeNotifier {
  AuthService(this.db);

  final AppDatabase db;
  StaffData? _cur;

  StaffData? get _current => _cur;
  set _current(StaffData? s) {
    _cur = s;
    db.actorId = s?.id; // ghi nhật ký thao tác theo người đang dùng máy
  }

  StaffData? get current => _cur;

  /// Đang đọc lại phiên đăng nhập cũ khi mở app.
  bool restoring = false;

  /// Mở app lại thì vào thẳng tài khoản đã đăng nhập trước đó (tới khi bấm Đăng xuất).
  Future<void> restore() async {
    restoring = true;
    notifyListeners();
    try {
      final id = await db.getSetting('session_staff');
      await db.ensureAdmin();
      if (id != null && id.isNotEmpty) {
        _current =
            await (db.select(db.staff)..where(
                  (t) =>
                      t.id.equals(id) &
                      t.active.equals(true) &
                      t.deleted.equals(false),
                ))
                .getSingleOrNull();
      }
    } catch (_) {
      _current = null;
    } finally {
      restoring = false;
      notifyListeners();
    }
  }

  bool get isLoggedIn => _current != null;
  bool get isAdmin => _current?.role == 'admin';

  /// Admin hoặc chủ quán: xem được dữ liệu của mọi người (chấm công, lịch).
  bool get isOwner => isAdmin || _current?.role == 'owner';

  /// PIN được băm kèm id nhân viên làm "muối" nên 2 người cùng PIN vẫn khác hash.
  static String hashPin(String staffId, String pin) =>
      sha256.convert(utf8.encode('$staffId:$pin')).toString();

  /// Mật khẩu mặc định: ai còn dùng mật khẩu này thì phải đổi ngay khi đăng nhập.
  static const defaultPassword = '123456';

  /// Người đang đăng nhập có mật khẩu riêng (tên đăng nhập + mật khẩu).
  bool get hasPassword => _current?.passwordHash != null;

  /// Còn dùng mật khẩu mặc định 123456 -> bắt đổi trước khi vào app.
  bool get mustChangePassword {
    final c = _current;
    return c != null &&
        c.passwordHash != null &&
        c.passwordHash == hashPin(c.id, defaultPassword);
  }

  /// Tự đổi mật khẩu của mình. Trả về null nếu xong, hoặc câu báo lỗi.
  Future<String?> changePassword(String oldPw, String newPw) async {
    final c = _current;
    if (c == null || c.passwordHash == null)
      return 'Tài khoản này chưa có mật khẩu';
    if (c.passwordHash != hashPin(c.id, oldPw)) return 'Mật khẩu cũ không đúng';
    if (!isValidPassword(newPw)) return 'Mật khẩu mới ít nhất 6 ký tự';
    if (newPw == defaultPassword)
      return 'Không dùng lại mật khẩu mặc định 123456';
    if (newPw == oldPw) return 'Mật khẩu mới phải khác mật khẩu cũ';
    await db.setStaffPassword(c.id, hashPin(c.id, newPw));
    await db.log('password', 'Tự đổi mật khẩu');
    await refreshCurrent();
    return null;
  }

  static bool isValidPin(String pin) => RegExp(r'^\d{4,6}$').hasMatch(pin);

  /// Tên đăng nhập: 3-30 ký tự chữ thường không dấu, số, dấu chấm hoặc gạch dưới.
  static String normalizeUsername(String u) => u.trim().toLowerCase();
  static bool isValidUsername(String u) =>
      RegExp(r'^[a-z0-9._]{3,30}$').hasMatch(normalizeUsername(u));
  static bool isValidPassword(String p) => p.length >= 6;

  Future<StaffData> createStaff({
    required String name,
    String? pin,
    required Role role,
    String? phone,
    int hourlyRate = 0,
    String? username,
    String? password,
  }) async {
    if (pin != null && pin.isNotEmpty && !isValidPin(pin)) {
      throw ArgumentError('Mã PIN phải gồm 4 đến 6 chữ số');
    }
    if (pin == null || pin.isEmpty) {
      if (username == null || password == null) {
        throw ArgumentError('Cần mã PIN hoặc tên đăng nhập + mật khẩu');
      }
    }
    if (username != null) {
      if (!isValidUsername(username)) {
        throw ArgumentError('Tên đăng nhập không hợp lệ');
      }
      if (await db.staffByUsername(username) != null) {
        throw ArgumentError('Tên đăng nhập "$username" đã có người dùng');
      }
      if (password == null || !isValidPassword(password)) {
        throw ArgumentError('Mật khẩu ít nhất 6 ký tự');
      }
    }
    final id = newId();
    await db
        .into(db.staff)
        .insert(
          StaffCompanion.insert(
            id: id,
            name: name.trim(),
            role: role.name,
            pinHash: pin == null || pin.isEmpty ? '' : hashPin(id, pin),
            phone: Value(phone),
            hourlyRate: Value(hourlyRate),
            username: Value(
              username == null ? null : normalizeUsername(username),
            ),
            passwordHash: Value(
              password == null ? null : hashPin(id, password),
            ),
          ),
        );
    return (db.select(db.staff)..where((s) => s.id.equals(id))).getSingle();
  }

  Future<bool> login(String staffId, String pin) async {
    final s =
        await (db.select(db.staff)..where(
              (t) =>
                  t.id.equals(staffId) &
                  t.active.equals(true) &
                  t.deleted.equals(false),
            ))
            .getSingleOrNull();
    if (s == null || s.pinHash.isEmpty || s.pinHash != hashPin(s.id, pin)) {
      return false;
    }
    _current = s;
    await db.setSetting('session_staff', s.id);
    await _deviceRole(s);
    notifyListeners();
    return true;
  }

  /// Tài khoản "Máy bán hàng": máy này tự thành máy in giúp + máy hiện mã QR chấm công.
  Future<void> _deviceRole(StaffData s) async {
    if (s.role != 'pos') return;
    await db.setSetting('print_host', '1');
    await db.setSetting('attendance_device', '1');
  }

  /// Máy đang đăng nhập bằng tài khoản "Máy bán hàng".
  bool get isPosMachine => _current?.role == 'pos';

  /// Đăng nhập bằng tên đăng nhập + mật khẩu (kiểm tra trên máy, không cần mạng
  /// nếu máy đã có dữ liệu quán).
  Future<bool> loginWithPassword(String username, String password) async {
    final s = await db.staffByUsername(username);
    if (s == null || !s.active || s.passwordHash == null) return false;
    if (s.passwordHash != hashPin(s.id, password)) return false;
    _current = s;
    await db.setSetting('session_staff', s.id);
    await _deviceRole(s);
    notifyListeners();
    return true;
  }

  /// Vừa đăng nhập tài khoản quán (email + mật khẩu) thì vào luôn với quyền Admin,
  /// không hỏi chọn người / PIN nữa. Trả về false nếu quán chưa có ai quản lý.
  Future<bool> loginAdminByAccount() async {
    final admin = await db.ensureAdmin();
    if (admin == null) return false;
    _current = admin;
    await db.setSetting('session_staff', admin.id);
    notifyListeners();
    return true;
  }

  /// Nạp lại thông tin người đang đăng nhập (sau khi Admin sửa quyền).
  Future<void> refreshCurrent() async {
    final id = _current?.id;
    if (id == null) return;
    final s = await (db.select(
      db.staff,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    if (s == null || !s.active || s.deleted) {
      logout();
      return;
    }
    _current = s;
    notifyListeners();
  }

  void logout() {
    _current = null;
    db.setSetting('session_staff', '');
    notifyListeners();
  }

  bool can(Permission p) {
    final c = _current;
    if (c == null) return false;
    return permissionsOf(c).contains(p);
  }

  /// Quyền mặc định theo vai trò (Admin có tất cả).
  static Set<Permission> defaultPermissions(String role) => switch (role) {
    'admin' => Permission.values.toSet(),
    'owner' => const {
      Permission.sell,
      Permission.cancelOrder,
      Permission.discount,
      Permission.checkIn,
      Permission.pickShift,
      Permission.manageMenu,
      Permission.manageStock,
      Permission.viewReports,
      Permission.cashBook,
    },
    'pos' => const {Permission.sell, Permission.discount, Permission.checkIn},
    _ => const {
      Permission.sell,
      Permission.discount,
      Permission.checkIn,
      Permission.pickShift,
    },
  };

  /// Quyền thực tế của một người: Admin luôn đủ quyền; người khác theo danh sách riêng
  /// Admin đã chọn, chưa chọn thì theo vai trò.
  static Set<Permission> permissionsOf(StaffData s) {
    if (s.role == 'admin') return Permission.values.toSet();
    final raw = s.permissions;
    if (raw == null || raw.trim().isEmpty) return defaultPermissions(s.role);
    final names = raw.split(',').map((e) => e.trim()).toSet();
    return {
      for (final p in Permission.values)
        if (names.contains(p.name)) p,
    };
  }

  static String encodePermissions(Set<Permission> ps) => [
    for (final p in Permission.values)
      if (ps.contains(p)) p.name,
  ].join(',');
}

enum Permission {
  sell('Bán hàng'),
  cancelOrder('Bớt / xóa món đã gọi, hủy hóa đơn'),
  discount('Giảm giá'),
  checkIn('Chấm công'),
  pickShift('Xem / đăng ký lịch làm'),
  manageMenu('Sửa món, giá và công thức (không có thì chỉ xem)'),
  manageStock('Nhập kho'),
  viewReports('Xem doanh thu, báo cáo'),
  cashBook('Sổ thu chi, xem lời lỗ'),
  manageStaff('Quản lý nhân sự'),
  manageSettings('Cài đặt máy in, tài khoản quán');

  const Permission(this.label);
  final String label;
}
