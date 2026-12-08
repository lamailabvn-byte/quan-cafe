import 'package:flutter/foundation.dart';

import '../data/database.dart';
import 'android_usb_printer.dart';
import 'bridge_printer.dart';
import 'escpos.dart';
import 'windows_printer_stub.dart' if (dart.library.ffi) 'windows_printer.dart';

class PrinterChoice {
  const PrinterChoice(this.key, this.label);
  final String key; // giá trị lưu trong cài đặt
  final String label; // tên hiện cho người dùng
}

/// In hóa đơn: máy tính tiền Windows (máy in đã cài driver) hoặc
/// máy tính bảng / điện thoại Android (máy in USB cắm qua cáp OTG).
bool get _isWindows =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;
bool get _isAndroid =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

class PrinterService {
  PrinterService(this.db);
  final AppDatabase db;

  /// Bản web in qua app QuanCafe-In trên máy tính tiền Windows.
  bool get supported => _isWindows || _isAndroid || kIsWeb;

  String get hint => _isAndroid
      ? 'Cắm máy in vào máy bằng cáp OTG, bật nguồn máy in rồi bấm làm mới.'
      : kIsWeb
      ? 'Không thấy máy in. Trên máy tính tiền hãy mở app QuanCafe-In.exe '
            '(cài 1 lần bằng CaiDat.bat) rồi bấm làm mới.'
      : 'Không thấy máy in nào. Hãy cài driver máy in USB trên Windows trước.';

  Future<List<PrinterChoice>> listPrinters() async {
    if (_isWindows) {
      return [
        for (final n in WindowsPrinter.instance.listPrinters())
          PrinterChoice(n, n),
      ];
    }
    if (kIsWeb) {
      return [for (final n in await BridgePrinter.list()) PrinterChoice(n, n)];
    }
    if (_isAndroid) {
      final list = await AndroidUsbPrinter.list();
      list.sort((a, b) => (b.isPrinter ? 1 : 0) - (a.isPrinter ? 1 : 0));
      return [for (final p in list) PrinterChoice(p.key, p.name)];
    }
    return const [];
  }

  Future<ShopInfo> shopInfo() async =>
      ShopInfo.fromSettings(await db.allSettings());

  Future<void> _send(List<int> bytes, {String? printer}) async {
    if (!supported) {
      throw UnsupportedError(
        'Thiết bị này không in được, hãy in ở máy tính tiền',
      );
    }
    final name = printer ?? await db.getSetting('printer_name');
    if (name == null || name.isEmpty) {
      throw StateError('Chưa chọn máy in trong Cài đặt');
    }
    if (kIsWeb) {
      await BridgePrinter.printRaw(name, bytes);
    } else if (_isAndroid) {
      await AndroidUsbPrinter.printRaw(name, bytes);
    } else {
      WindowsPrinter.instance.printRaw(name, bytes);
    }
  }

  /// In phiếu: [provisional] = phiếu tạm tính cho khách xem trước khi trả tiền.
  Future<void> printReceipt(String orderId, {bool provisional = false}) async {
    final (order, items) = await db.orderWithItems(orderId);
    final ex = await db.orderExtraOf(orderId);
    final staff = await (db.select(
      db.staff,
    )..where((s) => s.id.equals(order.staffId))).getSingleOrNull();
    await _send(
      buildReceipt(
        shop: await shopInfo(),
        order: order,
        items: items.where((i) => !i.deleted).toList(),
        staffName: staff?.name,
        provisional: provisional,
        guests: ex?.guests,
        customer: ex?.customer,
      ),
    );
  }

  /// In tem dán ly. Máy in tem chọn riêng trong Cài đặt; chưa chọn thì in ra máy in hóa đơn.
  Future<void> printCupLabels(List<CupLabel> labels) async {
    if (labels.isEmpty) return;
    final s = await db.allSettings();
    final shop = ShopInfo.fromSettings(s);
    final labelPrinter = s['label_printer_name'] ?? '';
    final useLabelPrinter = labelPrinter.isNotEmpty;
    final tspl = useLabelPrinter && (s['label_mode'] ?? 'tspl') == 'tspl';
    final bytes = tspl
        ? buildCupLabelsTspl(
            shop,
            labels,
            widthMm: int.tryParse(s['label_width'] ?? '') ?? 40,
            heightMm: int.tryParse(s['label_height'] ?? '') ?? 30,
          )
        : buildCupLabelsEscPos(shop, labels);
    await _send(bytes, printer: useLabelPrinter ? labelPrinter : null);
  }

  Future<void> printTestLabel() async => printCupLabels([
    CupLabel(
      product: 'Cà phê sữa đá',
      table: 'Bàn 1',
      index: 1,
      count: 1,
      time: DateTime.now(),
      note: 'In thử tem',
    ),
  ]);

  Future<void> printShiftClosing(CashClosing c, String staffName) async =>
      _send(buildShiftClosing(await shopInfo(), c, staffName));

  Future<void> printTest() async => _send(buildTestPage(await shopInfo()));
}
