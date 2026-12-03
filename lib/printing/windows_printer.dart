// Gửi lệnh ESC/POS thẳng tới máy in đã cài trên Windows (máy in USB có driver).
// Dùng API winspool ở chế độ RAW để máy in nhận nguyên lệnh, không qua trình điều khiển đồ họa.
import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

final class _DocInfo1 extends Struct {
  external Pointer<Utf16> pDocName;
  external Pointer<Utf16> pOutputFile;
  external Pointer<Utf16> pDatatype;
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
      _enum = lib.lookupFunction<_EnumNative, _EnumDart>('EnumPrintersW');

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
