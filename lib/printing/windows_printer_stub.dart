/// Bản thay thế cho nền tảng không có dart:ffi (web): không in trực tiếp được.
class WindowsPrinter {
  WindowsPrinter._();
  static final instance = WindowsPrinter._();
  List<String> listPrinters() => const [];
  void printRaw(
    String printerName,
    List<int> data, {
    String jobName = 'Hoa don',
  }) => throw UnsupportedError('Không in trực tiếp được trên thiết bị này');
}
