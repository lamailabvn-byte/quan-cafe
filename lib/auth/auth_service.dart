import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';

import '../data/database.dart';

enum Role { owner, staff }

/// Đăng nhập bằng PIN, chạy hoàn toàn trên máy (không cần mạng).
class AuthService extends ChangeNotifier {
  AuthService(this.db);

  final AppDatabase db;
  StaffData? _current;

  StaffData? get current => _current;

  /// Đang đọc lại phiên đăng nhập cũ khi mở app.
  bool restoring = false;

  /// Mở app lại thì vào thẳng tài khoản đã đăng nhập trước đó (tới khi bấm Đăng xuất).
  Future<void> restore() async {
    restoring = true;
    notifyListeners();
    try {
      final id = await db.getSetting('session_staff');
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
  bool get isOwner => _current?.role == 'owner';

  /// PIN được băm kèm id nhân viên làm "muối" nên 2 người cùng PIN vẫn khác hash.
  static String hashPin(String staffId, String pin) =>
      sha256.convert(utf8.encode('$staffId:$pin')).toString();

  static bool isValidPin(String pin) => RegExp(r'^\d{4,6}$').hasMatch(pin);

  Future<StaffData> createStaff({
    required String name,
    required String pin,
    required Role role,
    String? phone,
    int hourlyRate = 0,
  }) async {
    if (!isValidPin(pin)) {
      throw ArgumentError('Mã PIN phải gồm 4 đến 6 chữ số');
    }
    final id = newId();
    await db
        .into(db.staff)
        .insert(
          StaffCompanion.insert(
            id: id,
            name: name.trim(),
            role: role.name,
            pinHash: hashPin(id, pin),
            phone: Value(phone),
            hourlyRate: Value(hourlyRate),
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
    if (s == null || s.pinHash != hashPin(s.id, pin)) return false;
    _current = s;
    await db.setSetting('session_staff', s.id);
    notifyListeners();
    return true;
  }

  /// Vừa đăng nhập tài khoản quán (email + mật khẩu) thì vào luôn với quyền chủ quán,
  /// không hỏi chọn người / PIN nữa. Trả về false nếu quán chưa có chủ quán.
  Future<bool> loginOwnerByAccount() async {
    final owner =
        await (db.select(db.staff)
              ..where(
                (t) =>
                    t.role.equals('owner') &
                    t.active.equals(true) &
                    t.deleted.equals(false),
              )
              ..limit(1))
            .getSingleOrNull();
    if (owner == null) return false;
    _current = owner;
    await db.setSetting('session_staff', owner.id);
    notifyListeners();
    return true;
  }

  void logout() {
    _current = null;
    db.setSetting('session_staff', '');
    notifyListeners();
  }

  /// Chỉ chủ quán được vào các màn hình quản lý (nhập món, nhân viên, báo cáo).
  bool can(Permission p) {
    if (_current == null) return false;
    if (isOwner) return true;
    return const {
      Permission.sell,
      Permission.checkIn,
      Permission.pickShift,
    }.contains(p);
  }
}

enum Permission {
  sell,
  checkIn,
  pickShift,
  manageMenu,
  manageStock,
  manageStaff,
  viewReports,
  manageSettings,
}
