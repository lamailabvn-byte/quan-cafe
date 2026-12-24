import 'package:flutter/foundation.dart';

import '../data/database.dart';
import 'android_usb_printer.dart';
import 'bridge_printer.dart';
import 'escpos.dart';
import '../diag/diag.dart';
import 'windows_printer_stub.dart' if (dart.library.ffi) 'windows_printer.dart';

export 'windows_printer_stub.dart'
    if (dart.library.ffi) 'windows_printer.dart'
    show PrintQueueStuck;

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

  /// Gửi lệnh in sang máy tính tiền qua cloud (gán khi app chạy, xem PrintRelay).
  /// Dùng khi máy này chưa chọn máy in. Trả về câu báo cho người dùng.
  static Future<String> Function(String kind, Map<String, dynamic> data)?
  remote;

  /// Có gửi được lệnh in sang máy tính tiền lúc này không (máy đang nối với quán).
  static bool Function()? remoteReady;
  static bool get _remoteOk => remote != null && (remoteReady?.call() ?? true);

  /// Máy này có in được không: có máy in riêng, hoặc gửi được sang máy tính tiền.
  Future<bool> ready() async {
    final name = await db.getSetting('printer_name');
    return (supported && (name?.isNotEmpty ?? false)) || _remoteOk;
  }

  Future<bool> _viaRemote({bool label = false}) async {
    if (!_remoteOk) return false;
    final s = await db.allSettings();
    final has =
        (s['printer_name'] ?? '').isNotEmpty ||
        (label && (s['label_printer_name'] ?? '').isNotEmpty);
    return !supported || !has;
  }

  /// Máy tính tiền nhận lệnh in từ máy khác: in bằng máy in của chính nó.
  Future<void> runJob(String kind, Map<String, dynamic> d) async {
    switch (kind) {
      case 'receipt':
        await _receipt(
          d['order_id'] as String,
          provisional: d['provisional'] == true,
          guests: (d['guests'] as num?)?.toInt(),
          customer: d['customer'] as String?,
        );
      case 'labels':
        await _labels([
          for (final l in (d['labels'] as List? ?? const []))
            CupLabel.fromJson(Map<String, dynamic>.from(l as Map)),
        ]);
      case 'closing':
        final c = await (db.select(
          db.cashClosings,
        )..where((t) => t.id.equals(d['closing_id'] as String))).getSingle();
        await _send(
          buildShiftClosing(
            await shopInfo(),
            c,
            d['staff'] as String? ?? '',
            items: await db.closingExpenses(c),
            momo: await db.closingMomo(c),
          ),
        );
      case 'test':
        await _send(buildTestPage(await shopInfo()));
      default:
        throw StateError('Lệnh in lạ: $kind (hãy cập nhật app máy tính tiền)');
    }
  }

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
        for (final n in await WindowsPrinter.listPrintersAsync())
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
      Diag.step('in phiếu ra máy in "$name"');
      try {
        await WindowsPrinter.printRawAsync(name, bytes);
        Diag.step('in xong');
      } catch (e) {
        Diag.step('in lỗi');
        Diag.write('In lỗi ("$name"): $e');
        rethrow;
      }
    }
  }

  /// Các máy in đang dùng trên máy này (hóa đơn và tem).
  Future<Set<String>> _printerNames() async => {
    for (final k in ['printer_name', 'label_printer_name'])
      if ((await db.getSetting(k) ?? '').isNotEmpty) (await db.getSetting(k))!,
  };

  /// Có xem / xóa được hàng chờ in của máy này không (chỉ app Windows).
  static bool get canClearQueue => _isWindows;

  /// Xóa lệnh in đang chờ trên máy này. Trả về câu báo cho người dùng.
  Future<String> clearQueue() async {
    var deleted = 0, left = 0;
    for (final n in await _printerNames()) {
      final (d, l) = await WindowsPrinter.clearQueueAsync(n);
      deleted += d;
      left += l;
    }
    Diag.write('Xóa hàng chờ in: đã xóa $deleted, còn $left');
    if (left > 0) {
      return 'Đã xóa $deleted lệnh, còn $left lệnh chưa xóa được. '
          'Tắt máy in, khởi động lại máy tính rồi xóa lại';
    }
    return deleted == 0
        ? 'Không có lệnh in nào đang chờ'
        : 'Đã xóa $deleted lệnh in cũ';
  }

  /// App Windows: vài giây sau khi in, xem lệnh in còn kẹt trong hàng chờ của
  /// Windows không (phiếu không ra giấy, khởi động lại máy mới ra hết).
  /// Trả về câu cảnh báo, hoặc null nếu bình thường / không kiểm tra được.
  Future<String?> stuckWarning({
    Duration after = const Duration(seconds: 12),
  }) async {
    if (!_isWindows) return null;
    final name = await db.getSetting('printer_name');
    if (name == null || name.isEmpty) return null;
    await Future<void>.delayed(after);
    final q = await WindowsPrinter.queueInfoAsync(name);
    if (q == null) return null;
    final (jobs, status) = q;
    if (jobs == 0) return null;
    final why = WindowsPrinter.statusText(status);
    Diag.write(
      'Máy in "$name" còn $jobs lệnh chưa in (trạng thái $status $why)',
    );
    return 'Máy in chưa in ra: còn $jobs phiếu kẹt trong máy'
        '${why.isEmpty ? '' : ' ($why)'}. Kiểm tra nguồn, giấy, cáp USB của máy in';
  }

  /// In phiếu: [provisional] = phiếu tạm tính cho khách xem trước khi trả tiền.
  Future<String> printReceipt(
    String orderId, {
    bool provisional = false,
  }) async {
    if (await _viaRemote()) {
      final ex = await db.orderExtraOf(orderId);
      return remote!('receipt', {
        'order_id': orderId,
        'provisional': provisional,
        'guests': ex?.guests,
        'customer': ex?.customer,
      });
    }
    await _receipt(orderId, provisional: provisional);
    return 'Đã in';
  }

  Future<void> _receipt(
    String orderId, {
    bool provisional = false,
    int? guests,
    String? customer,
  }) async {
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
        guests: guests ?? ex?.guests,
        customer: customer ?? ex?.customer,
      ),
    );
  }

  /// In tem dán ly. Máy in tem chọn riêng trong Cài đặt; chưa chọn thì in ra máy in hóa đơn.
  Future<String> printCupLabels(List<CupLabel> labels) async {
    if (labels.isEmpty) return '';
    if (await _viaRemote(label: true)) {
      return remote!('labels', {
        'labels': [for (final l in labels) l.toJson()],
      });
    }
    await _labels(labels);
    return 'Đã in';
  }

  Future<void> _labels(List<CupLabel> labels) async {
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

  Future<String> printTestLabel() async => printCupLabels([
    CupLabel(
      product: 'Cà phê sữa đá',
      table: 'Bàn 1',
      index: 1,
      count: 1,
      time: DateTime.now(),
      note: 'In thử tem',
    ),
  ]);

  Future<String> printShiftClosing(CashClosing c, String staffName) async {
    if (await _viaRemote()) {
      return remote!('closing', {'closing_id': c.id, 'staff': staffName});
    }
    await _send(
      buildShiftClosing(
        await shopInfo(),
        c,
        staffName,
        items: await db.closingExpenses(c),
        momo: await db.closingMomo(c),
      ),
    );
    return 'Đã in';
  }

  /// In thử luôn in ở máy này (để kiểm tra máy in đã chọn).
  Future<void> printTest() async => _send(buildTestPage(await shopInfo()));

  /// In thử qua máy tính tiền (máy này chưa có máy in).
  Future<String> printTestRemote() async {
    if (remote == null) throw StateError('Máy chưa nối mạng với quán');
    return remote!('test', const {});
  }
}
