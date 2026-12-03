import 'dart:io';

import '../data/database.dart';
import 'escpos.dart';
import 'windows_printer.dart';

/// In hóa đơn. Hiện chỉ hỗ trợ máy tính tiền Windows nối máy in USB.
class PrinterService {
  PrinterService(this.db);
  final AppDatabase db;

  bool get supported => Platform.isWindows;

  List<String> listPrinters() =>
      supported ? WindowsPrinter.instance.listPrinters() : const [];

  Future<ShopInfo> shopInfo() async =>
      ShopInfo.fromSettings(await db.allSettings());

  Future<void> _send(List<int> bytes) async {
    if (!supported) {
      throw UnsupportedError(
        'Thiết bị này không in được, hãy in ở máy tính tiền',
      );
    }
    final name = await db.getSetting('printer_name');
    if (name == null || name.isEmpty) {
      throw StateError('Chưa chọn máy in trong Cài đặt');
    }
    WindowsPrinter.instance.printRaw(name, bytes);
  }

  Future<void> printReceipt(String orderId) async {
    final (order, items) = await db.orderWithItems(orderId);
    final staff = await (db.select(
      db.staff,
    )..where((s) => s.id.equals(order.staffId))).getSingleOrNull();
    await _send(
      buildReceipt(
        shop: await shopInfo(),
        order: order,
        items: items,
        staffName: staff?.name,
      ),
    );
  }

  Future<void> printTest() async => _send(buildTestPage(await shopInfo()));
}
