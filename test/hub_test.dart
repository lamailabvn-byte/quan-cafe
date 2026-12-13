import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:quan_cafe/auth/auth_service.dart';
import 'package:quan_cafe/data/database.dart';
import 'package:quan_cafe/hub/hub_remote.dart';
import 'package:quan_cafe/hub/hub_server_io.dart';
import 'package:quan_cafe/sync/sync_engine.dart';
import 'package:quan_cafe/sync/sync_service.dart';
import 'package:quan_cafe/ui/sync_banner.dart';

/// Bản 1.25: máy POS làm máy chủ trong quán, điện thoại đồng bộ qua wifi.
void main() {
  late AppDatabase pos;
  late AppDatabase phone;
  late HubServer hub;
  late Directory web;
  late String base;
  const port = 18731;

  setUp(() async {
    pos = AppDatabase(NativeDatabase.memory());
    phone = AppDatabase(NativeDatabase.memory());
    await pos.setSetting('remote_shop_id', 'shop1');
    await pos.setSetting('shop_name', 'Quán thử');
    await AuthService(pos).createStaff(
      name: 'An',
      pin: '1111',
      role: Role.staff,
      username: 'an.nv',
      password: 'matkhau1',
    );
    web = await Directory.systemTemp.createTemp('hub_web');
    await File('${web.path}/index.html').writeAsString('<html>APP</html>');
    hub = HubServer(pos, port: port, webRoot: web.path);
    await hub.start();
    expect(hub.error, isNull);
    base = 'http://127.0.0.1:$port';
  });

  tearDown(() async {
    await hub.stop();
    await pos.close();
    await phone.close();
    await web.delete(recursive: true);
  });

  SyncEngine engineFor(String token) => SyncEngine(
    phone,
    HubRemote(base, token),
    'shop1',
    cursorPrefix: 'hub_cursor_',
    inclusiveCursor: false,
  );

  test('phát app web, chặn API khi chưa đăng nhập', () async {
    final r = await http.get(Uri.parse('$base/'));
    expect(r.body, contains('APP'));
    final r2 = await http.get(Uri.parse('$base/ban/7'));
    expect(r2.body, contains('APP')); // đường dẫn của app -> trang chính
    final r3 = await http.get(Uri.parse('$base/api/hub/changes/orders'));
    expect(r3.statusCode, 401);
    await File('${web.parent.path}/hub_secret_test.txt').writeAsString('BIMAT');
    final r4 = await http.get(Uri.parse('$base/%2e%2e/hub_secret_test.txt'));
    expect(r4.body, isNot(contains('BIMAT')));
    await File('${web.parent.path}/hub_secret_test.txt').delete();
    final info = jsonDecode(
      (await http.get(Uri.parse('$base/api/hub/info'))).body,
    );
    expect(info['has_shop'], true);
  });

  test('đăng nhập: sai mật khẩu bị từ chối', () async {
    expect(
      () => HubRemote.login(base, 'an.nv', 'sai'),
      throwsA(isA<HubException>()),
    );
    final ok = await HubRemote.login(base, 'AN.NV', 'matkhau1');
    expect(ok.shopId, 'shop1');
    expect(ok.shopName, 'Quán thử');
  });

  test('điện thoại kéo dữ liệu, gọi món; máy POS thấy và ngược lại', () async {
    final login = await HubRemote.login(base, 'an.nv', 'matkhau1');
    final eng = engineFor(login.token);
    await eng.run();
    // Điện thoại có nhân viên + danh mục của máy POS.
    expect(await phone.staffByUsername('an.nv'), isNotNull);
    final an = (await phone.staffByUsername('an.nv'))!;

    // Máy POS thêm món.
    final drinks = (await pos.rootCategories()).first.id;
    final pid = await pos.saveProduct(
      categoryId: drinks,
      name: 'Cà phê sữa',
      price: 25000,
    );
    final waiter = HubRemote(base, login.token);
    final before = await waiter.waitChanges(0);
    await eng.run();
    final p = await (phone.select(
      phone.products,
    )..where((x) => x.id.equals(pid))).getSingle();
    expect(p.name, 'Cà phê sữa');

    // Điện thoại mở bàn 5, gọi 2 ly -> đẩy lên máy POS.
    final oid = await phone.openOrderFor('Bàn 5', an.id);
    await phone.addItem(oid, p);
    await phone.addItem(oid, p);
    await eng.run();
    final items = await (pos.select(
      pos.orderItems,
    )..where((x) => x.orderId.equals(oid))).get();
    expect(items, hasLength(1));
    expect(items.first.quantity, 2);
    // Máy POS còn phải đẩy đơn này lên Supabase.
    final o = await (pos.select(
      pos.orders,
    )..where((x) => x.id.equals(oid))).getSingle();
    expect(o.synced, false);

    // Có thay đổi mới -> máy chủ báo ngay.
    final after = await waiter.waitChanges(before.seq);
    expect(after.seq, greaterThan(before.seq));
    expect(after.tables, containsAll(['orders', 'order_items']));

    // Máy POS thêm 1 ly nữa vào bàn 5 -> điện thoại thấy 3 ly, không bị nhân đôi.
    final posP = await (pos.select(
      pos.products,
    )..where((x) => x.id.equals(pid))).getSingle();
    await pos.addItem(oid, posP);
    await eng.run();
    final phoneItems = await (phone.select(
      phone.orderItems,
    )..where((x) => x.orderId.equals(oid))).get();
    expect(phoneItems, hasLength(1));
    expect(phoneItems.first.quantity, 3);

    // Điện thoại sửa đơn đã có trên máy POS (ghi đè dòng cũ) -> vẫn đẩy được.
    await (phone.update(phone.orders)..where((x) => x.id.equals(oid))).write(
      OrdersCompanion(
        discount: const Value(5000),
        updatedAt: Value(DateTime.now().add(const Duration(seconds: 2))),
        synced: const Value(false),
      ),
    );
    await eng.run();
    final o2 = await (pos.select(
      pos.orders,
    )..where((x) => x.id.equals(oid))).getSingle();
    expect(o2.discount, 5000);

    // Chạy lại đồng bộ không làm đổi số lượng.
    await eng.run();
    await eng.run();
    final again = await (pos.select(
      pos.orderItems,
    )..where((x) => x.orderId.equals(oid))).get();
    expect(again.single.quantity, 3);
  });

  test(
    'SyncService: đăng nhập qua máy POS, tự thấy bàn mới trong vài giây',
    () async {
      await phone.setSetting('hub_url', base);
      final sync = SyncService(phone);
      await sync.start();
      expect(sync.hubMode, true);
      expect(sync.connected, false);
      expect(await sync.staffLogin('an.nv', 'sai'), isNotNull);
      expect(await sync.staffLogin('an.nv', 'matkhau1'), isNull);
      expect(sync.connected, true);
      expect(await phone.getSetting('remote_shop_id'), 'shop1');
      final an = (await pos.staffByUsername('an.nv'))!;
      await Future<void>.delayed(const Duration(milliseconds: 500));
      final oid = await pos.openOrderFor('Bàn 9', an.id);
      Order? seen;
      for (var i = 0; i < 40 && seen == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        seen = await (phone.select(
          phone.orders,
        )..where((x) => x.id.equals(oid))).getSingleOrNull();
      }
      expect(
        seen,
        isNotNull,
        reason: 'điện thoại phải thấy bàn 9 trong 4 giây',
      );
      // Điện thoại mở bàn -> máy POS thấy.
      final oid2 = await phone.openOrderFor('Bàn 10', an.id);
      Order? atPos;
      for (var i = 0; i < 40 && atPos == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        atPos = await (pos.select(
          pos.orders,
        )..where((x) => x.id.equals(oid2))).getSingleOrNull();
      }
      expect(atPos, isNotNull, reason: 'máy POS phải thấy bàn 10 trong 4 giây');
      await sync.disconnect();
      sync.dispose();
    },
  );

  test('máy chủ chưa vào quán thì không cho đăng nhập', () async {
    await pos.setSetting('remote_shop_id', '');
    expect(
      () => HubRemote.login(base, 'an.nv', 'matkhau1'),
      throwsA(isA<HubException>().having((e) => e.status, 'status', 409)),
    );
  });

  test('bàn có 2 đơn mở thì báo, không tự gộp', () async {
    final an = (await pos.staffByUsername('an.nv'))!;
    await pos.openOrderFor('Bàn 3', an.id);
    final open1 = await pos.watchOpenOrders().first;
    expect(DuplicateTablesBanner.duplicates(open1), isEmpty);
    // Đơn thứ 2 (gọi ở nơi khác lúc mất mạng) về tới máy POS.
    await pos
        .into(pos.orders)
        .insert(
          OrdersCompanion.insert(
            id: newId(),
            code: 'X-1',
            staffId: an.id,
            tableLabel: const Value('Bàn 3'),
          ),
        );
    final open2 = await pos.watchOpenOrders().first;
    expect(DuplicateTablesBanner.duplicates(open2), ['Bàn 3']);
  });

  test('nhận ra địa chỉ máy chủ trong quán', () {
    expect(HubRemote.isHubHost('192.168.1.50'), true);
    expect(HubRemote.isHubHost('10.0.0.2'), true);
    expect(HubRemote.isHubHost('172.20.1.1'), true);
    expect(HubRemote.isHubHost('may-pos.local'), true);
    expect(HubRemote.isHubHost('yenlancoffee.9-an-au.workers.dev'), false);
    expect(HubRemote.isHubHost('localhost'), false);
    expect(HubRemote.isHubHost('8.8.8.8'), false);
    expect(HubRemote.isHubHost('yenlan.lamphongtro.vn'), false);
    expect(HubRemote.isHubHost('pos.lamphongtro.vn'), false);
  });

  // ---------- Bản 1.28: link chung ----------

  test('link chung: cho trang khác gọi vào (CORS + mạng nội bộ)', () async {
    final c = HttpClient();
    final req = await c.openUrl('OPTIONS', Uri.parse('$base/api/hub/info'));
    req.headers
      ..set('origin', 'https://yenlan.lamphongtro.vn')
      ..set('access-control-request-method', 'POST')
      ..set('access-control-request-headers', 'content-type, x-hub-token')
      ..set('access-control-request-private-network', 'true');
    final res = await req.close();
    await res.drain<void>();
    expect(res.statusCode, 204);
    expect(res.headers.value('access-control-allow-origin'), '*');
    expect(
      res.headers.value('access-control-allow-headers'),
      contains('x-hub-token'),
    );
    expect(res.headers.value('access-control-allow-private-network'), 'true');
    c.close();
    final info = await HubRemote.info(base);
    expect(info['shop_id'], 'shop1');
  });

  test('link chung: xin vé bằng mã băm mật khẩu có sẵn trong máy', () async {
    final s = (await pos.staffByUsername('an.nv'))!;
    final r = await HubRemote.loginWithHash(base, s.id, s.passwordHash!);
    expect(r.shopId, 'shop1');
    await engineFor(r.token).run(); // vé dùng được
    expect(
      () => HubRemote.loginWithHash(base, s.id, 'sai'),
      throwsA(isA<HubException>()),
    );
    expect(
      () => HubRemote.loginWithHash(base, 'khong-co', s.passwordHash!),
      throwsA(isA<HubException>()),
    );
  });

  test('link chung: mở cổng https khi có chứng chỉ', () async {
    final dir = await Directory.systemTemp.createTemp('hub_cert');
    final p = await Process.run('openssl', [
      'req', '-x509', '-newkey', 'ec', '-pkeyopt', 'ec_paramgen_curve:P-256',
      '-nodes', '-days', '2', '-subj', '/CN=localhost',
      '-keyout', '${dir.path}/k.pem', '-out', '${dir.path}/c.pem',
    ]);
    expect(p.exitCode, 0, reason: '${p.stderr}');
    await pos.setSetting(
      'hub_cert_chain',
      await File('${dir.path}/c.pem').readAsString(),
    );
    await pos.setSetting(
      'hub_cert_key',
      await File('${dir.path}/k.pem').readAsString(),
    );
    await hub.startSecure();
    expect(hub.secureError, isNull);
    expect(hub.secureRunning, true);
    final c = HttpClient()..badCertificateCallback = (_, _, _) => true;
    final req = await c.getUrl(
      Uri.parse('https://127.0.0.1:${HubServer.securePort}/api/hub/info'),
    );
    final res = await req.close();
    final body = await utf8.decodeStream(res);
    expect(jsonDecode(body)['secure'], true);
    c.close();
    await dir.delete(recursive: true);
  });
}
