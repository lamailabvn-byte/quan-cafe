// Gửi lệnh ESC/POS thẳng tới máy in đã cài trên Windows (máy in USB có driver).
// Dùng API winspool ở chế độ RAW để máy in nhận nguyên lệnh, không qua trình điều khiển đồ họa.
import 'dart:async';
import 'dart:ffi';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

/// Máy in không trả lời trong thời gian chờ.
class PrinterTimeout implements Exception {
  PrinterTimeout(this.message);
  final String message;
  @override
  String toString() => message;
}

final class _DocInfo1 extends Struct {
  external Pointer<Utf16> pDocName;
  external Pointer<Utf16> pOutputFile;
  external Pointer<Utf16> pDatatype;
}

final class _PrinterInfo2 extends Struct {
  external Pointer<Utf16> pServerName;
  external Pointer<Utf16> pPrinterName;
  external Pointer<Utf16> pShareName;
  external Pointer<Utf16> pPortName;
  external Pointer<Utf16> pDriverName;
  external Pointer<Utf16> pComment;
  external Pointer<Utf16> pLocation;
  external Pointer<Void> pDevMode;
  external Pointer<Utf16> pSepFile;
  external Pointer<Utf16> pPrintProcessor;
  external Pointer<Utf16> pDatatype;
  external Pointer<Utf16> pParameters;
  external Pointer<Void> pSecurityDescriptor;
  @Uint32()
  external int attributes;
  @Uint32()
  external int priority;
  @Uint32()
  external int defaultPriority;
  @Uint32()
  external int startTime;
  @Uint32()
  external int untilTime;
  @Uint32()
  external int status;
  @Uint32()
  external int cJobs;
  @Uint32()
  external int averagePPM;
}

final class _PrinterInfo4 extends Struct {
  external Pointer<Utf16> pPrinterName;
  external Pointer<Utf16> pServerName;
  @Uint32()
  external int attributes;
}

typedef _OpenNative = Int32 Function(Pointer<Utf16>, Pointer<IntPtr>, Pointer);
typedef _OpenDart = int Function(Pointer<Utf16>, Pointer<IntPtr>, Pointer);
typedef _StartDocNative = Uint32 Function(IntPtr, Uint32, Pointer<_DocInfo1>);
typedef _StartDocDart = int Function(int, int, Pointer<_DocInfo1>);
typedef _GetPrinterNative = Int32 Function(
  IntPtr,
  Uint32,
  Pointer<Uint8>,
  Uint32,
  Pointer<Uint32>,
);
typedef _GetPrinterDart = int Function(
  int,
  int,
  Pointer<Uint8>,
  int,
  Pointer<Uint32>,
);
typedef _HNative = Int32 Function(IntPtr);
typedef _HDart = int Function(int);
typedef _WriteNative = Int32 Function(
  IntPtr,
  Pointer<Uint8>,
  Uint32,
  Pointer<Uint32>,
);
typedef _WriteDart = int Function(int, Pointer<Uint8>, int, Pointer<Uint32>);
typedef _EnumNative = Int32 Function(
  Uint32,
  Pointer<Utf16>,
  Uint32,
  Pointer<Uint8>,
  Uint32,
  Pointer<Uint32>,
  Pointer<Uint32>,
);
typedef _EnumDart = int Function(
  int,
  Pointer<Utf16>,
  int,
  Pointer<Uint8>,
  int,
  Pointer<Uint32>,
  Pointer<Uint32>,
);

class WindowsPrinter {
  WindowsPrinter._(DynamicLibrary lib)
    : _open = lib.lookupFunction<_OpenNative, _OpenDart>('OpenPrinterW'),
      _startDoc = lib.lookupFunction<_StartDocNative, _StartDocDart>(
        'StartDocPrinterW',
      ),
      _startPage = lib.lookupFunction<_HNative, _HDart>('StartPagePrinter'),
      _write = lib.lookupFunction<_WriteNative, _WriteDart>('WritePrinter'),
      _endPage = lib.lookupFunction<_HNative, _HDart>('EndPagePrinter'),
      _endDoc = lib.lookupFunction<_HNative, _HDart>('EndDocPrinter'),
      _close = lib.lookupFunction<_HNative, _HDart>('ClosePrinter'),
      _enum = lib.lookupFunction<_EnumNative, _EnumDart>('EnumPrintersW'),
      _getPrinter = lib.lookupFunction<_GetPrinterNative, _GetPrinterDart>(
        'GetPrinterW',
      );

  static WindowsPrinter? _instance;
  static WindowsPrinter get instance =>
      _instance ??= WindowsPrinter._(DynamicLibrary.open('winspool.drv'));

  final _OpenDart _open;
  final _StartDocDart _startDoc;
  final _HDart _startPage;
  final _WriteDart _write;
  final _HDart _endPage;
  final _HDart _endDoc;
  final _HDart _close;
  final _EnumDart _enum;
  final _GetPrinterDart _getPrinter;

  /// Số lệnh in còn nằm trong hàng chờ của Windows và mã trạng thái máy in
  /// (0 = bình thường). Chạy ở luồng riêng. Lỗi / quá giờ thì trả về null.
  static Future<(int jobs, int status)?> queueInfoAsync(String printerName) =>
      Isolate.run(() => WindowsPrinter.instance.queueInfo(printerName))
          .timeout(const Duration(seconds: 10), onTimeout: () => null);

  (int, int)? queueInfo(String printerName) {
    return using((arena) {
      final handle = arena<IntPtr>();
      if (_open(printerName.toNativeUtf16(allocator: arena), handle, nullptr) ==
          0) {
        return null;
      }
      final h = handle.value;
      try {
        final needed = arena<Uint32>();
        _getPrinter(h, 2, nullptr, 0, needed);
        if (needed.value == 0) return null;
        final buf = arena<Uint8>(needed.value);
        if (_getPrinter(h, 2, buf, needed.value, needed) == 0) return null;
        final info = buf.cast<_PrinterInfo2>().ref;
        return (info.cJobs, info.status);
      } finally {
        _close(h);
      }
    });
  }

  /// Mô tả ngắn trạng thái máy in Windows (PRINTER_STATUS_*).
  static String statusText(int s) {
    final parts = <String>[
      if (s & 0x80 != 0) 'máy in đang ngắt (Offline)',
      if (s & 0x10 != 0 || s & 0x40 != 0) 'hết giấy / kẹt giấy',
      if (s & 0x8 != 0) 'kẹt giấy',
      if (s & 0x1 != 0) 'đang tạm dừng (Pause)',
      if (s & 0x2 != 0) 'báo lỗi',
      if (s & 0x400000 != 0) 'mở nắp',
      if (s & 0x100000 != 0) 'cần người kiểm tra',
    ];
    return parts.join(', ');
  }

  /// In ở luồng riêng (không làm đứng màn hình nếu máy in / hàng chờ in của
  /// Windows bị kẹt). Quá [timeout] thì báo lỗi để nhân viên kiểm tra máy in rồi in lại.
  static Future<void> printRawAsync(
    String printerName,
    List<int> data, {
    String jobName = 'Hoa don',
    Duration timeout = const Duration(seconds: 20),
  }) {
    final bytes = Uint8List.fromList(data);
    return Isolate.run(
      () => WindowsPrinter.instance.printRaw(
        printerName,
        bytes,
        jobName: jobName,
      ),
    ).timeout(
      timeout,
      onTimeout: () => throw PrinterTimeout(
        'Máy in "$printerName" không phản hồi. Kiểm tra máy in (bật nguồn, '
        'giấy, cáp USB) rồi bấm In lại',
      ),
    );
  }

  /// Như [listPrinters] nhưng chạy ở luồng riêng (dịch vụ in của Windows treo
  /// thì không kéo màn hình đứng theo).
  static Future<List<String>> listPrintersAsync() => Isolate.run(
    () => WindowsPrinter.instance.listPrinters(),
  ).timeout(const Duration(seconds: 10), onTimeout: () => const <String>[]);

  /// Danh sách máy in đã cài trên máy (cục bộ và qua mạng).
  List<String> listPrinters() {
    const flags = 0x2 | 0x4; // PRINTER_ENUM_LOCAL | PRINTER_ENUM_CONNECTIONS
    return using((arena) {
      final needed = arena<Uint32>();
      final count = arena<Uint32>();
      _enum(flags, nullptr, 4, nullptr, 0, needed, count);
      if (needed.value == 0) return <String>[];
      final buf = arena<Uint8>(needed.value);
      if (_enum(flags, nullptr, 4, buf, needed.value, needed, count) == 0) {
        return <String>[];
      }
      final infos = buf.cast<_PrinterInfo4>();
      return [
        for (var i = 0; i < count.value; i++)
          infos[i].pPrinterName.toDartString(),
      ];
    });
  }

  /// Gửi dữ liệu thô. Ném lỗi nếu không mở được máy in.
  void printRaw(
    String printerName,
    List<int> data, {
    String jobName = 'Hoa don',
  }) {
    using((arena) {
      final handle = arena<IntPtr>();
      if (_open(printerName.toNativeUtf16(allocator: arena), handle, nullptr) ==
          0) {
        throw StateError('Không mở được máy in "$printerName"');
      }
      final h = handle.value;
      try {
        final doc = arena<_DocInfo1>();
        doc.ref
          ..pDocName = jobName.toNativeUtf16(allocator: arena)
          ..pOutputFile = nullptr
          ..pDatatype = 'RAW'.toNativeUtf16(allocator: arena);
        if (_startDoc(h, 1, doc) == 0) {
          throw StateError('Máy in từ chối lệnh in');
        }
        _startPage(h);
        final buf = arena<Uint8>(data.length);
        buf.asTypedList(data.length).setAll(0, Uint8List.fromList(data));
        final written = arena<Uint32>();
        final ok = _write(h, buf, data.length, written);
        _endPage(h);
        _endDoc(h);
        if (ok == 0 || written.value != data.length) {
          throw StateError('Gửi dữ liệu tới máy in bị lỗi');
        }
      } finally {
        _close(h);
      }
    });
  }
}
