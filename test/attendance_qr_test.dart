import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quan_cafe/attendance/qr_token.dart';
import 'package:quan_cafe/auth/auth_service.dart';
import 'package:quan_cafe/data/database.dart';
import 'package:quan_cafe/ui/attendance_qr.dart';

void main() {
  test('mã QR: đúng quán, còn hạn mới hợp lệ', () {
    final t = DateTime(2026, 12, 8, 7, 0, 5);
    final code = AttendanceQr.make('quan-a', t);
    expect(AttendanceQr.verify('quan-a', code, t), isNotNull);
    // Lệch đồng hồ ~1 phút vẫn được.
    expect(
      AttendanceQr.verify('quan-a', code, t.add(const Duration(seconds: 70))),
      isNotNull,
    );
    // Chụp lại gửi người khác sau 5 phút: hết hạn.
    expect(
      AttendanceQr.verify('quan-a', code, t.add(const Duration(minutes: 5))),
      isNull,
    );
    // Mã của quán khác / tự bịa: sai.
    expect(AttendanceQr.verify('quan-b', code, t), isNull);
    expect(AttendanceQr.verify('quan-a', 'QCCC1|123|abc', t), isNull);
  });

  test('quét mã để vào/ra ca, mỗi mã chỉ dùng 1 lần, chủ quán sửa giờ phải có lý do', () async {
    final db = AppDatabase(NativeDatabase.memory());
    final an = await AuthService(db)
        .createStaff(name: 'An', pin: '1111', role: Role.staff);
    final t = DateTime(2026, 12, 8, 7, 0);
    final code = AttendanceQr.make('local', t);
    expect(
      await checkWithCode(db, an, code, checkingIn: true, now: t),
      startsWith('OK:'),
    );
    expect(await db.openAttendance(an.id), isNotNull);
    expect(
      await checkWithCode(db, an, code, checkingIn: false, now: t),
      contains('vừa dùng'),
    );
    final t2 = t.add(const Duration(hours: 8));
    expect(
      await checkWithCode(
        db,
        an,
        AttendanceQr.make('local', t2),
        checkingIn: false,
        now: t2,
      ),
      startsWith('OK:'),
    );
    expect(
      await checkWithCode(db, an, 'QCCC1|1|x', checkingIn: true, now: t2),
      contains('không đúng'),
    );
    final a = (await db.select(db.attendance).get()).single;
    expect(workedHours(a, a.checkOut!), 8);
    expect(
      await db.editAttendance(
        a.id,
        checkIn: t,
        checkOut: t.add(const Duration(hours: 9)),
        reason: ' ',
        editorName: 'Lâm',
      ),
      isNotNull,
    );
    expect(
      await db.editAttendance(
        a.id,
        checkIn: t,
        checkOut: t.add(const Duration(hours: 9)),
        reason: 'quên chấm ra',
        editorName: 'Lâm',
      ),
      isNull,
    );
    final e = (await db.select(db.attendance).get()).single;
    expect(e.editLog, contains('Lâm sửa'));
    expect(e.editLog, contains('quên chấm ra'));
    expect(workedHours(e, e.checkOut!), 9);
    await db.close();
  });
}
