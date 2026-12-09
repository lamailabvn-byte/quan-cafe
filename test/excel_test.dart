import 'package:drift/native.dart';
import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quan_cafe/auth/auth_service.dart';
import 'package:quan_cafe/data/database.dart';
import 'package:quan_cafe/reports/excel_export.dart';

void main() {
  test('xuất Excel báo cáo quán và nhân viên', () async {
    final db = AppDatabase(NativeDatabase.memory());
    final an = await AuthService(
      db,
    ).createStaff(name: 'An', pin: '1111', role: Role.staff, hourlyRate: 25000);
    final cat = (await db.rootCategories()).first;
    final pid = await db.saveProduct(
      categoryId: cat.id,
      name: 'Cà phê sữa',
      price: 25000,
      trackStock: true,
      stockQty: 50,
    );
    final p = await (db.select(
      db.products,
    )..where((t) => t.id.equals(pid))).getSingle();
    final o = await db.openOrderFor('Bàn 3', an.id);
    await db.setItemQuantity(o, p, 4);
    await db.payOrder(o, discount: 10000);
    final now = DateTime.now();
    await db.checkIn(an.id, at: now.subtract(const Duration(hours: 3)));
    await db.checkOut(an.id, at: now.subtract(const Duration(hours: 1)));

    final from = dayOnly(now.subtract(const Duration(days: 1)));
    final to = dayOnly(now).add(const Duration(days: 1));
    final hist = Excel.decodeBytes(
      await ExcelExport(db).salesHistory(from, to),
    );
    final hrows = hist.tables['Lịch sử bán hàng']!.rows
        .map((r) => r.map((c) => c?.value?.toString() ?? '').toList())
        .toList();
    final line = hrows.firstWhere((r) => r.contains('Cà phê sữa'));
    expect(line, containsAll(['Bàn 3', 'An', 'Tiền mặt', 'Đã thu']));
    expect(line.contains('4') || line.contains('4.0'), isTrue);
    expect(line.contains('90000') || line.contains('90000.0'), isTrue);

    final shop = Excel.decodeBytes(await ExcelExport(db).shopReport(from, to));
    expect(
      shop.tables.keys,
      containsAll([
        'Tổng quan',
        'Món bán chạy',
        'Đơn hàng',
        'Nhập kho',
        'Tồn kho',
      ]),
    );
    final overview = shop.tables['Tổng quan']!.rows;
    final rev = overview.firstWhere(
      (r) => r.isNotEmpty && r[0]?.value.toString() == 'Doanh thu (đ)',
    );
    expect(rev[1]!.value.toString(), '90000');
    final orders = shop.tables['Đơn hàng']!.rows;
    expect(orders, hasLength(2));
    expect(orders[1][2]!.value.toString(), 'Bàn 3');
    expect(orders[1][3]!.value.toString(), 'An');
    expect(
      shop.tables['Tồn kho']!.rows[1][1]!.value.toString(),
      anyOf('46', '46.0'),
    );

    final staff = Excel.decodeBytes(
      await ExcelExport(db).staffReport(from, to),
    );
    final sum = staff.tables['Tổng hợp']!.rows;
    final anRow = sum.firstWhere(
      (r) => r.isNotEmpty && r[0]?.value.toString() == 'An',
    );
    expect(anRow[3]!.value.toString(), anyOf('2', '2.0')); // 2 giờ
    expect(anRow[11]!.value.toString(), '50000'); // tiền công
    expect(anRow[13]!.value.toString(), '90000'); // doanh số thu
    expect(staff.tables['Chi tiết chấm công']!.rows, hasLength(2));
    await db.close();
  });
}
