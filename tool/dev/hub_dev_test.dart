// Chạy thử máy chủ POS với dữ liệu mẫu để mở bằng trình duyệt (không chạy trong CI).
// HUB_WEB=build/web flutter test tool/dev/hub_dev_test.dart
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quan_cafe/auth/auth_service.dart';
import 'package:quan_cafe/data/database.dart';
import 'package:quan_cafe/hub/hub_server_io.dart';

void main() {
  test('máy chủ thử', () async {
    final db = AppDatabase(NativeDatabase.memory());
    await db.setSetting('remote_shop_id', 'shop-dev');
    await db.setSetting('shop_name', 'Coffee Yến Lan');
    final auth = AuthService(db);
    await auth.createStaff(
      name: 'Chủ quán',
      pin: '1234',
      role: Role.owner,
      username: 'chuquan',
      password: 'matkhau1',
    );
    await auth.createStaff(
      name: 'An',
      pin: '1111',
      role: Role.staff,
      username: 'an.nv',
      password: 'matkhau1',
    );
    final drinks = (await db.rootCategories()).first.id;
    await db.saveProduct(categoryId: drinks, name: 'Cà phê sữa', price: 25000);
    await db.saveProduct(categoryId: drinks, name: 'Bạc xỉu', price: 29000);
    final hub = HubServer(
      db,
      port: int.parse(Platform.environment['HUB_PORT'] ?? '18080'),
      webRoot: Platform.environment['HUB_WEB'] ?? 'build/web',
    );
    await hub.start();
    stdout.writeln('HUB READY ${hub.error}');
    final owner = (await db.staffByUsername('chuquan'))!;
    // Máy POS mở bàn 2 sau 40 giây (xem điện thoại có tự thấy không).
    await Future<void>.delayed(const Duration(seconds: 40));
    final o = await db.openOrderFor('Bàn 2', owner.id);
    final p = (await db.select(db.products).get()).first;
    await db.addItem(o, p);
    stdout.writeln('POS OPENED BAN 2');
    await Future<void>.delayed(
      Duration(seconds: int.parse(Platform.environment['HUB_SECS'] ?? '400')),
    );
    final orders = await db.select(db.orders).get();
    stdout.writeln('POS ORDERS: ${orders.map((o) => o.tableLabel).toList()}');
  }, timeout: const Timeout(Duration(minutes: 15)));
}
