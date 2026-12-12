import 'dart:js_interop';

@JS('qcResetLocalDb')
external JSPromise<JSBoolean> _qcResetLocalDb();

/// Lưu bản sao dữ liệu hỏng, xóa dữ liệu trên máy rồi tải lại trang (web/index.html).
Future<bool> resetLocalDatabase() async =>
    (await _qcResetLocalDb().toDart).toDart;

bool get canResetLocalDatabase => true;
