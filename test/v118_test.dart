import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:quan_cafe/auth/auth_service.dart';
import 'package:quan_cafe/data/database.dart';
import 'package:quan_cafe/sync/sync_service.dart';
import 'package:quan_cafe/ui/home_screen.dart';
import 'package:quan_cafe/ui/shift_lock_watcher.dart';
import 'package:quan_cafe/ui/tables_screen.dart';

/// v1.18: quên chấm công về thì khóa sau giờ hết ca (theo lịch) 30 phút.
void main() {
  final day = DateTime(2026, 1, 5); // thứ 2
  DateTime t(int h, [int m = 0, int plusDays = 0]) =>
      DateTime(day.year, day.month, day.day + plusDays, h, m);

  test(
    'tính giờ khóa: 1 ca, ca liền nhau, ca qua đêm, không đăng ký',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      final auth = AuthService(db);
      final nv = await auth.createStaff(
        name: 'Hoa',
        pin: '5678',
        role: Role.staff,
      );
      final sang = await db.saveShift(
        name: 'Sáng',
        start: '06:00',
        end: '12:00',
      );
      final chieu = await db.saveShift(
        name: 'Chiều',
        start: '12:00',
        end: '18:00',
      );
      final toi = await db.saveShift(name: 'Tối', start: '18:00', end: '23:00');
      final dem = await db.saveShift(name: 'Đêm', start: '22:00', end: '02:00');

      Future<DateTime?> lockFor(DateTime ci) async {
        final id = await db.checkIn(nv.id, at: ci);
        final a = await (db.select(
          db.attendance,
        )..where((x) => x.id.equals(id))).getSingle();
        final r = await db.shiftLockAt(a);
        await db.checkOut(nv.id, at: ci.add(const Duration(minutes: 1)));
        return r;
      }

      // Đăng ký ca sáng: khóa lúc 12:30.
      await db.registerShift(nv.id, sang, day);
      expect(await lockFor(t(5, 50)), t(12, 30));
      expect(await lockFor(t(7)), t(12, 30));

      // Thêm ca chiều liền sau: làm tới 18:00, khóa 18:30.
      await db.registerShift(nv.id, chieu, day);
      expect(await lockFor(t(6)), t(18, 30));

      // Ngày sau: ca đêm 22:00-02:00 → khóa 02:30 hôm sau nữa.
      await db.registerShift(nv.id, dem, day.add(const Duration(days: 1)));
      expect(await lockFor(t(21, 55, 1)), t(2, 30, 2));

      // Ngày không đăng ký: lấy ca của quán gần giờ vào nhất (ca tối 18-23).
      expect(await lockFor(t(17, 50, 3)), t(23, 30, 3));
      expect(toi, isNotEmpty);

      // Chủ quán đổi thành 0 phút = tắt khóa.
      await db.setConfig('lock_after_shift_minutes', '0');
      expect(await lockFor(t(7)), isNull);
      await db.setConfig('lock_after_shift_minutes', '45');
      expect(await lockFor(t(7)), t(18, 45));
    },
  );

  test(
    'tự chấm công về: giờ về = giờ hết ca, có chữ Tự động, chạy lại không đổi',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      final auth = AuthService(db);
      final chu = await auth.createStaff(
        name: 'Chủ',
        pin: '1234',
        role: Role.owner,
      );
      final nv = await auth.createStaff(
        name: 'Hoa',
        pin: '5678',
        role: Role.staff,
      );
      final sang = await db.saveShift(
        name: 'Sáng',
        start: '06:00',
        end: '12:00',
      );
      await db.registerShift(nv.id, sang, day);
      await db.registerShift(chu.id, sang, day);
      await db.checkIn(nv.id, at: t(6));
      await db.checkIn(chu.id, at: t(6));
      // 12:29 chưa tới giờ.
      expect(await db.autoCheckOutOverdue(now: t(12, 29)), 0);
      expect(await db.openAttendance(nv.id), isNotNull);
      expect(await db.autoCheckOutOverdue(now: t(12, 30)), 1);
      expect(await db.openAttendance(nv.id), isNull);
      final a = await (db.select(
        db.attendance,
      )..where((x) => x.staffId.equals(nv.id))).getSingle();
      expect(a.checkOut, t(12));
      expect(AppDatabase.isAutoCheckout(a), isTrue);
      expect(await db.autoCheckOutOverdue(now: t(13)), 0);
      // Chủ quán không bị tự chấm.
      expect(await db.openAttendance(chu.id), isNotNull);
      // Lương tính đủ ca sáng.
      final ev = await db.sessionEvals(day, day.add(const Duration(days: 1)));
      expect(ev[a.id]!.shiftUnits, 1);
      // Chủ quán sửa giờ về thực tế.
      expect(
        await db.editAttendance(
          a.id,
          checkIn: a.checkIn,
          checkOut: t(12, 20),
          reason: 'về trễ dọn quán',
          editorName: 'Chủ',
        ),
        isNull,
      );
    },
  );

  test('ca cách nhau ít hơn giờ khóa thì nối luôn, cách xa thì không', () {
    Shift s(String id, String a, String b) => Shift(
      id: id,
      name: id,
      startTime: a,
      endTime: b,
      updatedAt: day,
      deleted: false,
      synced: true,
    );
    final a = s('a', '06:00', '11:00');
    final b = s('b', '11:20', '14:00');
    final c = s('c', '17:00', '22:00');
    expect(
      AppDatabase.computeShiftLockAt(
        checkIn: t(6),
        registered: [(a, day), (b, day), (c, day)],
        dayShifts: const [],
        lockMinutes: 30,
      ),
      t(14, 30),
    );
    // Vào ca chiều tối: khóa theo ca c.
    expect(
      AppDatabase.computeShiftLockAt(
        checkIn: t(16, 55),
        registered: [(a, day), (b, day), (c, day)],
        dayShifts: const [],
        lockMinutes: 30,
      ),
      t(22, 30),
    );
    // Không có ca nào → không khóa.
    expect(
      AppDatabase.computeShiftLockAt(
        checkIn: t(9),
        registered: const [],
        dayShifts: const [],
        lockMinutes: 30,
      ),
      isNull,
    );
  });

  testWidgets('quá giờ: app tự chấm về, đang bán thì đóng về trang chính', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(400, 860));
    tester.view.physicalSize = const Size(400, 860);
    tester.view.devicePixelRatio = 1;
    final db = AppDatabase(NativeDatabase.memory());
    final auth = AuthService(db);
    late StaffData an;
    late String sid;
    await tester.runAsync(() async {
      await auth.createStaff(name: 'Lâm', pin: '9999', role: Role.admin);
      an = await auth.createStaff(name: 'An', pin: '1111', role: Role.staff);
      await auth.login(an.id, '1111');
      // Ca đang chạy bây giờ để vào được Bán hàng.
      final now = DateTime.now();
      final st = now.subtract(const Duration(hours: 1));
      final en = now.add(const Duration(hours: 2));
      String hm(DateTime x) =>
          '${x.hour.toString().padLeft(2, '0')}:${x.minute.toString().padLeft(2, '0')}';
      sid = await db.saveShift(name: 'Ca', start: hm(st), end: hm(en));
      await db.registerShift(an.id, sid, dayOnly(st));
      await db.checkIn(an.id, at: st);
    });
    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(
          () => Future.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<AppDatabase>.value(value: db),
          ChangeNotifierProvider.value(value: auth),
          ChangeNotifierProvider(create: (_) => SyncService(db)),
        ],
        child: MaterialApp(
          navigatorKey: key,
          navigatorObservers: [shiftRouteTracker],
          builder: (c, child) => ShiftLockWatcher(
            navigatorKey: key,
            interval: const Duration(seconds: 1),
            child: child!,
          ),
          home: const HomeScreen(),
        ),
      ),
    );
    await settle();
    await tester.tap(find.text('Bán hàng'));
    await settle();
    expect(find.byType(TablesScreen), findsOneWidget);

    // Chủ quán sửa ca kết thúc sớm: đã quá giờ khóa.
    await tester.runAsync(() async {
      final now = DateTime.now();
      final st = now.subtract(const Duration(hours: 3));
      final en = now.subtract(const Duration(minutes: 50));
      String hm(DateTime x) =>
          '${x.hour.toString().padLeft(2, '0')}:${x.minute.toString().padLeft(2, '0')}';
      await db.saveShift(id: sid, name: 'Ca', start: hm(st), end: hm(en));
    });
    await tester.pump(const Duration(seconds: 1));
    await settle();
    // App tự chấm về (giờ về = giờ hết ca), đóng màn bán hàng về trang chính.
    expect(find.byType(TablesScreen), findsNothing);
    expect(find.textContaining('tự chấm công về cho An'), findsOneWidget);
    final a = await tester.runAsync(
      () => (db.select(
        db.attendance,
      )..where((x) => x.staffId.equals(an.id))).getSingle(),
    );
    expect(a!.checkOut, isNotNull);
    expect(AppDatabase.isAutoCheckout(a), isTrue);

    // Bấm Bán hàng lại: chưa vào ca.
    await tester.pump(const Duration(seconds: 10)); // snackbar tắt
    await settle();
    await tester.tap(find.text('Bán hàng'));
    for (var i = 0; i < 10; i++) {
      await settle();
    }
    expect(find.text('Chưa vào ca'), findsOneWidget);
    expect(find.byType(TablesScreen), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
