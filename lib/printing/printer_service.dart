import 'dart:io';

import '../data/database.dart';
import 'android_usb_printer.dart';
import 'escpos.dart';
import 'windows_printer.dart';

class PrinterChoice {
  const PrinterChoice(this.key, this.label);
  final String key; // giá trị lưu trong cài đặt
  final String label; // tên hiện cho người dùng
}

/// In hóa đơn: máy tính tiền Windows (máy in đã cài driver) hoặc
/// máy tính bảng / điện thoại Android (máy in USB cắm qua cáp OTG).
class PrinterService {
  PrinterService(this.db);
  final AppDatabase db;

  bool get supported => Platform.isWindows || Platform.isAndroid;

  String get hint => Platform.isAndroid
      ? 'Cắm máy in vào máy bằng cáp OTG, bật nguồn máy in rồi bấm làm mới.'
      : 'Không thấy máy in nào. Hãy cài driver máy in USB trên Windows trước.';

  Future<List<PrinterChoice>> listPrinters() async {
    if (Platform.isWindows) {
      return [
        for (final n in WindowsPrinter.instance.listPrinters())
          PrinterChoice(n, n),
      ];
    }
    if (Platform.isAndroid) {
      final list = await AndroidUsbPrinter.list();
      list.sort((a, b) => (b.isPrinter ? 1 : 0) - (a.isPrinter ? 1 : 0));
      return [for (final p in list) PrinterChoice(p.key, p.name)];
    }
    return const [];
  }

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
    if (Platform.isAndroid) {
      await AndroidUsbPrinter.printRaw(name, bytes);
    } else {
      WindowsPrinter.instance.printRaw(name, bytes);
    }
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
