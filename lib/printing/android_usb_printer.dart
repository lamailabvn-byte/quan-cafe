import 'package:flutter/services.dart';

class UsbPrinterInfo {
  const UsbPrinterInfo(this.key, this.name, this.isPrinter);
  final String key; // "vendorId:productId", giữ nguyên khi rút ra cắm lại
  final String name;
  final bool isPrinter;
}

/// Máy in USB cắm vào Android qua cáp OTG (phần gửi dữ liệu nằm trong MainActivity.kt).
class AndroidUsbPrinter {
  static const _ch = MethodChannel('quan_cafe/usb_printer');

  static Future<List<UsbPrinterInfo>> list() async {
    final raw = await _ch.invokeListMethod<Map<dynamic, dynamic>>('list') ?? [];
    return [
      for (final m in raw)
        UsbPrinterInfo(
          m['key'] as String,
          m['name'] as String,
          m['isPrinter'] == true,
        ),
    ];
  }

  static Future<void> printRaw(String key, List<int> data) async {
    try {
      await _ch.invokeMethod('print', {
        'key': key,
        'data': Uint8List.fromList(data),
      });
    } on PlatformException catch (e) {
      throw StateError(e.message ?? e.code);
    }
  }
}
