// ignore_for_file: deprecated_member_use
import 'package:drift/drift.dart';
import 'package:drift/web.dart';

/// Bản web: SQLite (sql.js) chạy trong trình duyệt, dữ liệu lưu ở IndexedDB.
QueryExecutor openConnection() => LazyDatabase(() async {
      final storage = await DriftWebStorage.indexedDbIfSupported('quan_cafe');
      return WebDatabase.withStorage(storage);
    });
