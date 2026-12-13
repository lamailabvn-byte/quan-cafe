// Chụp ảnh màn hình để xem giao diện. Chạy: SHOTS=1 flutter test test/shots --update-goldens
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:quan_cafe/auth/auth_service.dart';
import 'package:quan_cafe/data/database.dart';
import 'package:quan_cafe/data/ingredient_store.dart';
import 'package:quan_cafe/ui/recipe_dialog.dart';
import 'package:quan_cafe/sync/sync_service.dart';
import 'package:quan_cafe/ui/account_screen.dart';
import 'package:quan_cafe/ui/sales_history_screen.dart';
import 'package:quan_cafe/ui/attendance_screen.dart';
import 'package:quan_cafe/ui/home_screen.dart';
import 'package:quan_cafe/ui/staff_screen.dart';
import 'package:quan_cafe/ui/stock_screen.dart';
import 'package:quan_cafe/ui/login_screen.dart';
import 'package:quan_cafe/ui/order_screen.dart';
import 'package:quan_cafe/ui/report_screen.dart';
import 'package:quan_cafe/ui/cash_book_screen.dart';
import 'package:quan_cafe/ui/close_shift_screen.dart';
import 'package:quan_cafe/ui/wipe_test_data.dart';
import 'package:quan_cafe/ui/stock_alert_listener.dart';
import 'package:quan_cafe/ui/schedule_screen.dart';
import 'package:quan_cafe/ui/order_actions.dart' show showAddDialog;
import 'package:quan_cafe/ui/tables_screen.dart';
import 'package:quan_cafe/ui/sync_banner.dart';
import 'package:quan_cafe/ui/theme.dart';

Future<void> _loadFonts() async {
  final root = Platform.environment['FLUTTER_ROOT'] ?? '/home/user/flutter';
  final cache = '$root/bin/cache/artifacts/material_fonts';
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

Future<Product> p0(AppDatabase db, String id) =>
    (db.select(db.products)..where((t) => t.id.equals(id))).getSingle();

class _DialogHost extends StatefulWidget {
  const _DialogHost(this.open);
  final void Function(BuildContext) open;
  @override
  State<_DialogHost> createState() => _DialogHostState();
}

class _DialogHostState extends State<_DialogHost> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => widget.open(context));
  }

  @override
  Widget build(BuildContext context) => const Scaffold();
}

void main() {
  final enabled = Platform.environment['SHOTS'] == '1';
  late AppDatabase db;
  late AuthService auth;
  late String order7;
  late String anId;
  late String binhId;
  late String takeaway2;
  late Product traSua;
  late List<Product> tops;

  Future<void> seed(WidgetTester tester) async {
    await tester.runAsync(() async {
      await _loadFonts();
      db = AppDatabase(NativeDatabase.memory());
      auth = AuthService(db);
      final owner = await auth.createStaff(
        name: 'Lâm',
        pin: '1234',
        role: Role.admin,
        hourlyRate: 0,
      );
      final an = await auth.createStaff(
        name: 'An',
        pin: '1111',
        role: Role.staff,
        username: 'an.nv',
        password: 'matkhau1',
        hourlyRate: 25000,
      );
      anId = an.id;
      await auth.createStaff(name: 'Chị Yến', pin: '3333', role: Role.owner);
      final binh = await auth.createStaff(
        name: 'Bình',
        pin: '2222',
        role: Role.staff,
        hourlyRate: 23000,
      );
      binhId = binh.id;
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
        (roots[0].id, 'Sữa tươi', 15000, true, 0.0),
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
      await db.setOrderGuests(order7, 3);
      await db.setOrderCustomer(order7, 'Anh Tuấn');
      await db.setOrderDiscount(order7, percent: 10);
      await table('Bàn 3', {'Cà phê đen': 2});
      await table('Bàn 12', {'Cơm gà xối mỡ': 3, 'Trà tắc': 3});
      await table('Bàn 18', {'Bạc xỉu': 1});
      await table('Mang về 1', {'Cà phê muối': 2});
      final ts = await db.saveProduct(
        categoryId: tra,
        name: 'Trà sữa',
        price: 25000,
        priceM: 28000,
        priceL: 35000,
      );
      traSua = await p0(db, ts);
      for (final (n, pr) in [
        ('Trân châu', 5000),
        ('Thạch', 5000),
        ('Kem cheese', 10000),
      ]) {
        await db.saveProduct(
          categoryId: tra,
          name: n,
          price: pr,
          isTopping: true,
        );
      }
      tops = await db.toppings();
      takeaway2 = await db.openOrderFor('Mang về 2', an.id);
      await db.addVariant(
        takeaway2,
        traSua,
        size: 'L',
        toppings: [tops[2], tops[1]],
        quantity: 2,
      );
      await db.addVariant(takeaway2, traSua, size: 'M');
      await db.addVariant(takeaway2, await p('Bạc xỉu'), toppings: [tops[0]]);
      for (final (k, c, a) in [
        ('chi', 'Đá', 60000),
        ('chi', 'Sữa', 250000),
        ('chi', 'Điện', 450000),
        ('thu', 'Bán ve chai', 35000),
      ]) {
        await db.addExpense(kind: k, category: c, amount: a);
      }
      await db.addStock(productId: ids['Coca']!, quantity: 24, unitCost: 8000);
      await db.saveShift(
        name: 'Cuối tuần',
        start: '07:00',
        end: '22:00',
        days: '6,7',
      );
      final now = DateTime.now();
      await db.checkIn(an.id, at: now.subtract(const Duration(hours: 5)));
      await db.checkIn(binh.id, at: now.subtract(const Duration(hours: 9)));
      await db.checkOut(binh.id, at: now.subtract(const Duration(hours: 2)));
      await db.addAdjustment(
        staffId: binh.id,
        month: now,
        kind: 'thuong',
        amount: 100000,
        note: 'Chăm chỉ',
      );
      await db.addAdjustment(
        staffId: binh.id,
        month: now,
        kind: 'ung',
        amount: 50000,
      );
      final cfI = await db.saveIngredient(
        name: 'Cà phê pha sẵn',
        unit: 'ml',
        lowThreshold: 500,
      );
      final milkI = await db.saveIngredient(
        name: 'Sữa đặc',
        unit: 'ml',
        lowThreshold: 400,
        packName: 'hộp',
        packSize: 380,
      );
      final teaI = await db.saveIngredient(
        name: 'Trà ô long',
        unit: 'ml',
        lowThreshold: 300,
      );
      final pearlI = await db.saveIngredient(name: 'Trân châu', unit: 'gam');
      await db.saveIngredient(name: 'Dâu tây', unit: 'trái', lowThreshold: 10);
      await db.saveRecipe(ids['Cà phê sữa đá']!, {
        '': [(cfI, 40), (milkI, 20)],
      });
      await db.saveRecipe(traSua.id, {
        '': [(teaI, 150), (milkI, 30)],
        'L': [(teaI, 220), (milkI, 45)],
      });
      await db.saveRecipe(tops[2].id, {
        '': [(pearlI, 30)],
      });
      await db.addIngredientStock(
        ingredientId: cfI,
        quantity: 2000,
        totalCost: 300000,
      );
      await db.addIngredientStock(
        ingredientId: milkI,
        quantity: 380 * 1,
        totalCost: 25000,
        note: '1 hộp',
      );
      await db.addIngredientStock(
        ingredientId: teaI,
        quantity: 250,
        totalCost: 30000,
      );
      final o9 = await table('Bàn 20', {'Cà phê sữa đá': 2});
      await db.payOrder(o9);
      await db.addIngredientUnit('gói');
      await db.setSetting('attendance_device', '1');
      await auth.login(owner.id, '1234');
    });
  }

  Future<void> shot(
    WidgetTester tester,
    String name,
    Size size,
    Widget screen,
  ) async {
    debugDisableShadows = false;
    await tester.binding.setSurfaceSize(size);
    tester.view.physicalSize = size;
    SyncBanner.debugState = name.contains('icon_cloud')
        ? SyncState.cloud
        : name.contains('icon_wifi')
        ? SyncState.hub
        : name.contains('icon_xoay')
        ? SyncState.connecting
        : name.startsWith('n_mat_mang')
        ? SyncState.offline
        : null;
    tester.view.devicePixelRatio = 1;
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
          home: screen,
        ),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('$name.png'));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
    debugDisableShadows = true;
  }

  const tablet = Size(1280, 800);
  const phone = Size(400, 860);
  final cases = <String, (Size, Widget Function())>{
    '0_dang_nhap_dien_thoai': (phone, () => const LoginScreen()),
    '1_trang_chinh': (tablet, () => const HomeScreen()),
    '2_so_do_ban': (tablet, () => const TablesScreen()),
    '3_goi_mon_ban7': (tablet, () => OrderScreen(orderId: order7)),
    '3b_goi_mon_pos_1024': (
      const Size(1024, 768),
      () => OrderScreen(orderId: order7),
    ),
    '2b_so_do_ban_1024': (const Size(1024, 768), () => const TablesScreen()),
    '4_goi_mon_dien_thoai': (phone, () => OrderScreen(orderId: order7)),
    '5_cham_cong': (tablet, () => const AttendanceScreen()),
    '6_bao_cao': (tablet, () => const ReportScreen()),
    '7_dang_ky_tai_khoan': (phone, () => const AccountScreen()),
    '8_lich_su_ban': (tablet, () => const SalesHistoryScreen()),
    '9_lich_su_ban_dien_thoai': (phone, () => const SalesHistoryScreen()),
    '2c_so_do_ban_1900': (const Size(1900, 930), () => const TablesScreen()),
    'm_mat_ket_noi_1900': (
      const Size(1900, 930),
      () => const SyncBanner(debugOffline: true, child: TablesScreen()),
    ),
    'm_mat_ket_noi_dien_thoai': (
      phone,
      () => const SyncBanner(debugOffline: true, child: TablesScreen()),
    ),
    'n_mat_mang_1900': (
      const Size(1900, 930),
      () => const SyncBanner(debugOffline: true, child: TablesScreen()),
    ),
    'n_mat_mang_trang_chinh_dt': (
      phone,
      () => const SyncBanner(debugOffline: true, child: HomeScreen()),
    ),
    'n_icon_cloud_trang_chinh_dt': (phone, () => const HomeScreen()),
    'n_icon_wifi_trang_chinh_dt': (phone, () => const HomeScreen()),
    'n_icon_xoay_trang_chinh_dt': (phone, () => const HomeScreen()),
    '3c_goi_mon_1900': (
      const Size(1900, 930),
      () => OrderScreen(orderId: order7),
    ),
    'a_nhan_su': (phone, () => const StaffScreen()),
    'b_ho_so_nhan_vien': (phone, () => StaffDetailScreen(staffId: anId)),
    'c_nhap_kho': (phone, () => const StockScreen()),
    'n_nguyen_lieu': (tablet, () => const StockScreen()),
    'n_kiem_kho': (phone, () => const StockCountScreen()),
    'n_cong_thuc_dt': (
      phone,
      () => _DialogHost((c) => showRecipeDialog(c, traSua)),
    ),
    'n_cong_thuc_xem': (
      phone,
      () => _DialogHost((c) => showRecipeDialog(c, traSua, readOnly: true)),
    ),
    'n_them_nguyen_lieu': (
      phone,
      () => _DialogHost((c) => showIngredientDialog(c)),
    ),
    'n_cong_thuc': (
      const Size(1024, 768),
      () => _DialogHost((c) => showRecipeDialog(c, traSua)),
    ),
    'd_trang_chinh_dt': (phone, () => const HomeScreen()),
    'e_dang_nhap_tk': (phone, () => const AccountScreen()),
    'f_so_thu_chi': (phone, () => const CashBookScreen()),
    'j_bao_het_hang': (
      const Size(1024, 768),
      () => _DialogHost(
        (c) => showDialog(
          context: c,
          builder: (_) => StockAlertDialog(
            items: [
              Ingredient(
                id: 'x',
                name: 'Sữa đặc',
                unit: 'ml',
                lowThreshold: 500,
                stockQty: 0,
                active: true,
                sortOrder: 0,
                updatedAt: DateTime(2026),
                deleted: false,
                synced: false,
              ),
            ],
          ),
        ),
      ),
    ),
    'k_lich_lam': (phone, () => const ScheduleScreen()),
    'l_so_thu_chi_ds': (phone, () => const CashBookScreen(initialTab: 1)),
    'i_xoa_du_lieu_thu': (phone, () => _DialogHost((c) => showWipeDialog(c))),
    'g_mang_ve_size': (tablet, () => OrderScreen(orderId: takeaway2)),
    'm_them_mon_tai_cho': (
      phone,
      () => _DialogHost(
        (c) => showAddDialog(c, traSua, tops, tableLabel: 'Bàn 3'),
      ),
    ),
    'n_bang_luong': (
      const Size(1024, 768),
      () => const Scaffold(body: MonthlyHoursView()),
    ),
    'n2_phieu_luong': (
      phone,
      () => Scaffold(body: MonthlyHoursView(staffId: binhId)),
    ),
    'o_len_lich': (
      phone,
      () => const Scaffold(body: ShiftsPanel(showSchedule: true)),
    ),
    'h_chon_size': (
      phone,
      () => _DialogHost((c) => showAddDialog(c, traSua, tops, takeaway: true)),
    ),
  };
  for (final e in cases.entries) {
    testWidgets(e.key, (tester) async {
      await seed(tester);
      await shot(tester, e.key, e.value.$1, e.value.$2());
    }, skip: !enabled);
  }

  for (final (name, size) in [
    ('q_chot_ca', const Size(560, 1700)),
    ('q2_chot_ca_may_tinh', const Size(1280, 1500)),
  ]) {
    testWidgets(name, (tester) async {
      await seed(tester);
      await tester.runAsync(() async {
        final t = DateTime.now();
        final day = DateTime(t.year, t.month, t.day);
        await db.addExpense(
          kind: 'chi',
          category: 'Đá',
          amount: 30000,
          staffId: anId,
          at: day.add(const Duration(minutes: 1)),
        );
        await db.closeShift(
          staffId: anId,
          data: await db.currentShiftCash(
            now: day.add(const Duration(minutes: 2)),
          ),
          openingCash: 500000,
          counted: 470000,
          withdrawn: 0,
          now: day.add(const Duration(minutes: 2)),
        );
        await db.addExpense(
          kind: 'chi',
          category: 'Sữa',
          amount: 120000,
          note: '4 hộp Ông Thọ',
          staffId: binhId,
        );
        await db.addExpense(
          kind: 'chi',
          category: 'Gas',
          amount: 350000,
          staffId: anId,
        );
        await db.addExpense(
          kind: 'thu',
          category: 'Bán ve chai',
          amount: 25000,
          staffId: binhId,
        );
      });
      await shot(tester, name, size, const CloseShiftScreen());
    }, skip: !enabled);
  }

  testWidgets('p_thanh_toan_momo', (tester) async {
    await seed(tester);
    await tester.runAsync(() async {
      await db.setPaymentSetting('bank_bin', '970436');
      await db.setPaymentSetting('bank_account', '0123456789');
      await db.setPaymentSetting('momo_account', '99MM25291M22007658');
      await db.setPaymentSetting('momo_holder', 'COFFEE YEN LAN');
    });
    final o = await tester.runAsync(
      () =>
          (db.select(db.orders)..where((t) => t.id.equals(order7))).getSingle(),
    );
    debugDisableShadows = false;
    const size = Size(1024, 900);
    await tester.binding.setSurfaceSize(size);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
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
          home: _DialogHost((c) => showPayment(c, o!)),
        ),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(
          () => Future.delayed(const Duration(milliseconds: 60)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await settle();
    await tester.tap(find.text('CHUYỂN KHOẢN'));
    await settle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('p_thanh_toan_ngan_hang.png'),
    );
    await tester.tap(find.text('MOMO'));
    await settle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('p_thanh_toan_momo.png'),
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
    debugDisableShadows = true;
  }, skip: !enabled);
}
