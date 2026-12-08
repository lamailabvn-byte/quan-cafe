// Soát giao diện điện thoại: chụp mọi màn hình + hộp thoại ở 360px, cỡ chữ 100% và 130%,
// ghi lại lỗi tràn chữ. Chạy: AUDIT=1 flutter test test/shots/phone_audit_test.dart --update-goldens
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:quan_cafe/auth/auth_service.dart';
import 'package:quan_cafe/data/database.dart';
import 'package:quan_cafe/sync/sync_service.dart';
import 'package:quan_cafe/ui/account_screen.dart';
import 'package:quan_cafe/ui/sales_history_screen.dart';
import 'package:quan_cafe/ui/attendance_screen.dart';
import 'package:quan_cafe/ui/home_screen.dart';
import 'package:quan_cafe/ui/order_screen.dart';
import 'package:quan_cafe/ui/report_screen.dart';
import 'package:quan_cafe/ui/tables_screen.dart';
import 'package:quan_cafe/ui/theme.dart';
import 'package:quan_cafe/ui/login_screen.dart';
import 'package:quan_cafe/ui/menu_screen.dart';
import 'package:quan_cafe/ui/schedule_screen.dart';
import 'package:quan_cafe/ui/settings_screen.dart';
import 'package:quan_cafe/ui/setup_owner_screen.dart';
import 'package:quan_cafe/ui/staff_screen.dart';
import 'package:quan_cafe/ui/stock_screen.dart';

Future<void> _loadFonts() async {
  final cache = '/home/user/flutter/bin/cache/artifacts/material_fonts';
  ByteData bytes(String f) =>
      ByteData.view(File('$cache/$f').readAsBytesSync().buffer);
  final roboto = FontLoader('Roboto');
  for (final w in ['Regular', 'Medium', 'Bold', 'Light']) {
    roboto.addFont(Future.value(bytes('Roboto-$w.ttf')));
  }
  await roboto.load();
  await (FontLoader(
    'MaterialIcons',
  )..addFont(Future.value(bytes('MaterialIcons-Regular.otf')))).load();
}

void main() {
  final enabled = Platform.environment['AUDIT'] == '1';
  final problems = <String>[];
  late AppDatabase db;
  late AuthService auth;
  late String order7;

  Future<void> seed(WidgetTester tester) async {
    await tester.runAsync(() async {
      await _loadFonts();
      db = AppDatabase(NativeDatabase.memory());
      auth = AuthService(db);
      final owner = await auth.createStaff(
        name: 'Lâm',
        pin: '1234',
        role: Role.owner,
        hourlyRate: 0,
      );
      final an = await auth.createStaff(
        name: 'An',
        pin: '1111',
        role: Role.staff,
        hourlyRate: 25000,
      );
      final binh = await auth.createStaff(
        name: 'Bình',
        pin: '2222',
        role: Role.staff,
        hourlyRate: 23000,
      );
      final roots = await db.rootCategories();
      final cf = await db.addCategory('Cà phê', parentId: roots[0].id);
      final tra = await db.addCategory('Trà', parentId: roots[0].id);
      final ids = <String, String>{};
      for (final (cat, name, price, track, qty) in [
        (cf, 'Cà phê đen', 18000, false, 0.0),
        (cf, 'Cà phê sữa đá', 22000, false, 0.0),
        (cf, 'Bạc xỉu', 25000, false, 0.0),
        (cf, 'Cà phê muối', 30000, false, 0.0),
        (tra, 'Trà đào cam sả', 35000, false, 0.0),
        (tra, 'Trà tắc', 15000, false, 0.0),
        (roots[0].id, 'Coca', 15000, true, 4.0),
        (roots[0].id, 'Sting', 15000, true, 24.0),
        (roots[1].id, 'Cơm gà xối mỡ', 45000, false, 0.0),
        (roots[2].id, 'Hướng dương', 15000, true, 30.0),
      ]) {
        ids[name] = await db.saveProduct(
          categoryId: cat,
          name: name,
          price: price,
          trackStock: track,
          stockQty: qty,
          unit: 'ly',
        );
      }
      Future<Product> p(String n) => (db.select(
        db.products,
      )..where((t) => t.id.equals(ids[n]!))).getSingle();
      Future<String> table(String label, Map<String, int> items) async {
        final id = await db.openOrderFor(label, an.id);
        for (final e in items.entries) {
          await db.setItemQuantity(id, await p(e.key), e.value);
        }
        return id;
      }

      final paid = await table('Bàn 2', {'Cà phê sữa đá': 3, 'Bạc xỉu': 2});
      await db.payOrder(paid);
      final paid2 = await table('Bàn 9', {
        'Trà đào cam sả': 2,
        'Cơm gà xối mỡ': 2,
        'Coca': 1,
      });
      await db.payOrder(paid2, paymentMethod: 'transfer');
      order7 = await table('Bàn 7', {
        'Cà phê sữa đá': 2,
        'Trà đào cam sả': 1,
        'Hướng dương': 1,
      });
      await table('Bàn 3', {'Cà phê đen': 2});
      await table('Bàn 12', {'Cơm gà xối mỡ': 3, 'Trà tắc': 3});
      await table('Bàn 18', {'Bạc xỉu': 1});
      await table('Mang về 1', {'Cà phê muối': 2});
      final now = DateTime.now();
      await db.checkIn(an.id, at: now.subtract(const Duration(hours: 5)));
      await db.checkIn(binh.id, at: now.subtract(const Duration(hours: 9)));
      await db.checkOut(binh.id, at: now.subtract(const Duration(hours: 2)));
      await db.setSetting('attendance_device', '1');
      await auth.login(owner.id, '1234');
    });
  }

  Future<void> shot(
    WidgetTester tester,
    String name,
    Widget screen,
    double scale,
    Future<void> Function(WidgetTester t)? action,
  ) async {
    debugDisableShadows = false;
    const size = Size(360, 740);
    await tester.binding.setSurfaceSize(size);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    final old = FlutterError.onError;
    FlutterError.onError = (d) =>
        problems.add('$name: ${d.exceptionAsString().split('\n').first}');
    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(
          () => Future.delayed(const Duration(milliseconds: 60)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<AppDatabase>.value(value: db),
          ChangeNotifierProvider.value(value: auth),
          ChangeNotifierProvider(create: (_) => SyncService(db)),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildTheme().copyWith(
            textTheme: buildTheme().textTheme.apply(fontFamily: 'Roboto'),
          ),
          builder: (c, child) => MediaQuery(
            data: MediaQuery.of(c)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: screen,
        ),
      ),
    );
    await settle();
    try {
      if (action != null) {
        await action(tester);
        await settle();
      }
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('audit/$name.png'),
      );
    } catch (e) {
      problems.add('$name: LỖI KỊCH BẢN $e');
    } finally {
      FlutterError.onError = old;
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
    debugDisableShadows = true;
  }

  Future<void> tapText(WidgetTester t, String s) async {
    final f = find.text(s);
    if (f.evaluate().isNotEmpty) await t.tap(f.last, warnIfMissed: false);
  }

  Future<void> fab(WidgetTester t) async {
    final f = find.byType(FloatingActionButton);
    if (f.evaluate().isNotEmpty) await t.tap(f.first, warnIfMissed: false);
  }

  final cases =
      <String, (Widget Function(), Future<void> Function(WidgetTester)?)>{
        'dang_ky': (
          () => const AccountScreen(),
          (t) => tapText(t, 'Đăng ký mới'),
        ),
        'dang_nhap_tk': (() => const AccountScreen(), null),
        'tao_chu_quan': (() => const SetupOwnerScreen(), null),
        'chon_nguoi_pin': (() => const LoginScreen(), null),
        'trang_chinh': (() => const HomeScreen(), null),
        'so_do_ban': (() => const TablesScreen(), null),
        'goi_mon': (() => OrderScreen(orderId: order7), null),
        'goi_mon_bill': (
          () => OrderScreen(orderId: order7),
          (t) async {
            final f = find.textContaining('TỔNG');
            if (f.evaluate().isNotEmpty)
              await t.tap(f.first, warnIfMissed: false);
          },
        ),
        'tinh_tien': (
          () => OrderScreen(orderId: order7),
          (t) => tapText(t, 'Tính tiền'),
        ),
        'nhap_mon': (() => const MenuScreen(), null),
        'nhap_mon_them': (() => const MenuScreen(), fab),
        'nhap_kho': (() => const StockScreen(), null),
        'nhap_kho_lich_su': (
          () => const StockScreen(),
          (t) => tapText(t, 'Lịch sử nhập'),
        ),
        'nhap_kho_them': (() => const StockScreen(), fab),
        'nhan_vien': (() => const StaffScreen(), null),
        'nhan_vien_them': (() => const StaffScreen(), fab),
        'lich_lam': (() => const ScheduleScreen(), null),
        'lich_lam_them': (() => const ScheduleScreen(), fab),
        'ca_lam': (() => const ShiftsScreen(), null),
        'cham_cong': (() => const AttendanceScreen(), null),
        'cham_cong_thang': (
          () => const AttendanceScreen(),
          (t) => tapText(t, 'Giờ công tháng'),
        ),
        'bao_cao': (() => const ReportScreen(), null),
        'bao_cao_nv': (
          () => const ReportScreen(),
          (t) => tapText(t, 'Nhân viên'),
        ),
        'lich_su_ban': (() => const SalesHistoryScreen(), null),
        'lich_su_ban_chi_tiet': (
          () => const SalesHistoryScreen(),
          (t) => t.tap(find.byType(Card).at(1), warnIfMissed: false),
        ),
        'cai_dat': (() => const SettingsScreen(), null),
      };
  for (final scale in [1.0, 1.3]) {
    for (final e in cases.entries) {
      final name = '${e.key}_${(scale * 100).round()}';
      testWidgets(
        name,
        (tester) async {
          await seed(tester);
          await shot(tester, name, e.value.$1(), scale, e.value.$2);
        },
        skip: !enabled,
        timeout: const Timeout(Duration(seconds: 60)),
      );
    }
  }
  tearDownAll(() {
    if (!enabled) return;
    File('test/shots/audit/problems.txt')
        .writeAsStringSync(problems.join('\n'));
  });
}
