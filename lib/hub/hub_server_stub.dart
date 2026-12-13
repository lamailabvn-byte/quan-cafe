import 'package:flutter/foundation.dart';

import '../data/database.dart';

/// Bản web không chạy được máy chủ (chỉ app Windows trên máy POS mới chạy).
class HubServer extends ChangeNotifier {
  HubServer(this.db, {this.port = defaultPort, String? webRoot});
  static const defaultPort = 8080;
  final AppDatabase db;
  final int port;
  String? error;
  bool get running => false;
  static const securePort = 8443;
  String? secureError;
  bool get secureRunning => false;
  DateTime? certExpires;
  Future<void> startSecure() async {}
  Future<void> refreshCert() async {}
  int get activeClients => 0;
  String get webRoot => '';
  Future<void> start() async {}
  Future<void> stop() async {}
  Future<List<String>> addresses() async => const [];
}
