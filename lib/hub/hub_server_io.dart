import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;

import '../auth/auth_service.dart';
import '../config.dart';
import '../data/database.dart';
import '../printing/printer_service.dart';
import '../sync/remote.dart';
import '../sync/sync_engine.dart';

/// Máy chủ trong quán, chạy trong app Windows trên máy POS.
///
/// - Phát luôn app web (thư mục data/hub_web cạnh file .exe): điện thoại mở
///   http://<IP máy POS>:8080 là dùng được, không cần internet.
/// - Điện thoại gửi / lấy dữ liệu qua /api/hub/... Dữ liệu ghi thẳng vào cơ sở dữ liệu
///   của máy POS, rồi máy POS đẩy lên Supabase như mọi thay đổi khác.
/// - Mỗi dòng đổi (ở máy POS, từ điện thoại, hay kéo từ Supabase) được ghi số thứ tự
///   vào bảng hub_log (bằng trigger), điện thoại kéo theo số thứ tự này.
class HubServer extends ChangeNotifier {
  HubServer(this.db, {this.port = defaultPort, String? webRoot})
    : _webRoot = webRoot;

  static const defaultPort = 8080;

  final AppDatabase db;
  final int port;
  final String? _webRoot;

  HttpServer? _server;

  /// Cổng https (bản 1.28) cho app mở từ link chung gọi vào, dùng chứng chỉ thật
  /// của tên pos.<tên miền> (lấy từ Supabase, tự gia hạn).
  HttpServer? _secure;
  static const securePort = 8443;
  String? secureError;
  bool get secureRunning => _secure != null;
  String? error;
  bool get running => _server != null;

  /// Số máy đã gọi vào trong 2 phút gần nhất (hiện ở Cài đặt).
  final _clients = <String, DateTime>{};
  int get activeClients {
    final since = DateTime.now().subtract(const Duration(minutes: 2));
    _clients.removeWhere((_, t) => t.isBefore(since));
    return _clients.length;
  }

  int _seq = 0;
  final _waiters = <Completer<void>>[];
  StreamSubscription<Object?>? _dbSub;
  Timer? _stockTimer;
  String _secret = '';

  SyncEngine get _engine => SyncEngine(db, _NoRemote(), '');

  String get webRoot =>
      _webRoot ??
      '${File(Platform.resolvedExecutable).parent.path}'
          '${Platform.pathSeparator}data${Platform.pathSeparator}hub_web';

  Future<void> start() async {
    if (_server != null) return;
    try {
      await ensureLog(db);
      _seq = await _maxSeq();
      _secret = await db.getSetting('hub_secret') ?? '';
      if (_secret.isEmpty) {
        final r = Random.secure();
        _secret = base64Url.encode(List.generate(24, (_) => r.nextInt(256)));
        await db.setSetting('hub_secret', _secret);
      }
      _dbSub ??= db.tableUpdates().listen((_) => _onDbChange());
      _server = await HttpServer.bind(
        InternetAddress.anyIPv4,
        port,
        shared: true,
      );
      _server!.autoCompress = true;
      _server!.listen(_handle, onError: (Object e) => debugPrint('Hub: $e'));
      error = null;
      await startSecure();
      _scheduleCert();
    } catch (e) {
      error = '$e';
      debugPrint('Không mở được máy chủ trong quán: $e');
    }
    notifyListeners();
  }

  /// Mở (hoặc mở lại khi có chứng chỉ mới) cổng https. Chưa có chứng chỉ thì thôi.
  Future<void> startSecure() async {
    await _secure?.close(force: true);
    _secure = null;
    if (_server == null) return;
    final chain = await db.getSetting('hub_cert_chain') ?? '';
    final key = await db.getSetting('hub_cert_key') ?? '';
    if (chain.isEmpty || key.isEmpty) {
      secureError = null;
      notifyListeners();
      return;
    }
    try {
      final ctx = SecurityContext()
        ..useCertificateChainBytes(utf8.encode(chain))
        ..usePrivateKeyBytes(utf8.encode(key));
      _secure = await HttpServer.bindSecure(
        InternetAddress.anyIPv4,
        securePort,
        ctx,
        shared: true,
      );
      _secure!.autoCompress = true;
      _secure!.listen(
        _handle,
        onError: (Object e) => debugPrint('Hub https: $e'),
      );
      secureError = null;
    } catch (e) {
      secureError = '$e';
      debugPrint('Không mở được cổng https: $e');
    }
    notifyListeners();
  }

  /// Hạn chứng chỉ https đang dùng (hiện ở Cài đặt).
  DateTime? certExpires;
  Timer? _certTimer;

  /// Lấy chứng chỉ mới nhất trên Supabase (máy chủ GitHub tự xin / gia hạn
  /// Let's Encrypt hằng tuần). Có bản mới thì lưu vào máy và mở lại cổng https.
  Future<void> refreshCert() async {
    try {
      final rows = await Supabase.instance.client.rpc('hub_cert') as List;
      if (rows.isEmpty) return;
      final r = rows.first as Map;
      certExpires = DateTime.tryParse('${r['expires_at']}');
      final chain = '${r['fullchain'] ?? ''}', key = '${r['privkey'] ?? ''}';
      if (chain.isEmpty || key.isEmpty) return;
      if (chain != (await db.getSetting('hub_cert_chain') ?? '') ||
          _secure == null) {
        await db.setSetting('hub_cert_chain', chain);
        await db.setSetting('hub_cert_key', key);
        await db.setSetting('hub_cert_host', '${r['host'] ?? ''}');
        await startSecure();
      }
      notifyListeners();
    } catch (e) {
      // Chưa chạy file SQL 1.28 / chưa có mạng: dùng chứng chỉ đã lưu.
      debugPrint('Không lấy được chứng chỉ máy chủ: $e');
    }
  }

  void _scheduleCert() {
    _certTimer ??= Timer.periodic(
      const Duration(hours: 6),
      (_) => refreshCert(),
    );
    Timer(const Duration(seconds: 20), refreshCert);
  }

  Future<void> stop() async {
    _certTimer?.cancel();
    _certTimer = null;
    _stockTimer?.cancel();
    await _secure?.close(force: true);
    _secure = null;
    await _server?.close(force: true);
    _server = null;
    await _dbSub?.cancel();
    _dbSub = null;
    _wakeAll();
    notifyListeners();
  }

  /// Địa chỉ để điện thoại mở (mỗi card mạng một địa chỉ).
  Future<List<String>> addresses() async {
    final out = <String>[];
    try {
      for (final i in await NetworkInterface.list(
        type: InternetAddressType.IPv4,
      )) {
        for (final a in i.addresses) {
          if (a.isLoopback || a.address.startsWith('169.254.')) continue;
          out.add('http://${a.address}:$port');
        }
      }
    } catch (_) {}
    return out;
  }

  // ---------- Nhật ký thay đổi ----------

  /// Tạo bảng hub_log + trigger cho mọi bảng đồng bộ (chạy lại không sao).
  static Future<void> ensureLog(AppDatabase db) async {
    await db.customStatement('''
CREATE TABLE IF NOT EXISTS hub_log (
  seq INTEGER PRIMARY KEY AUTOINCREMENT,
  tbl TEXT NOT NULL,
  row_id TEXT NOT NULL,
  UNIQUE (tbl, row_id)
)''');
    for (final t in SyncEngine(db, _NoRemote(), '').tables) {
      final n = t.actualTableName;
      // Không dùng INSERT OR REPLACE trong trigger: khi câu lệnh ngoài là UPSERT
      // (đồng bộ ghi dòng), SQLite lấy cách xử lý trùng của câu ngoài -> lỗi UNIQUE.
      const body = '''
  DELETE FROM hub_log WHERE tbl = '%T' AND row_id = NEW.id;
  INSERT INTO hub_log (tbl, row_id) VALUES ('%T', NEW.id);''';
      final log = body.replaceAll('%T', n);
      await db.customStatement('DROP TRIGGER IF EXISTS hub_ai_$n');
      await db.customStatement('''
CREATE TRIGGER hub_ai_$n AFTER INSERT ON $n BEGIN$log
END''');
      // Ghi khi dòng được sửa, trừ khi app chỉ đánh dấu đã đồng bộ hay tính lại
      // tồn kho (UPDATE OF chỉ chạy khi câu lệnh có sửa một trong các cột này).
      final cols = [
        for (final c in t.$columns)
          if (c.name != 'synced' && c.name != 'stock_qty') c.name,
      ].join(', ');
      await db.customStatement('DROP TRIGGER IF EXISTS hub_au_$n');
      await db.customStatement('''
CREATE TRIGGER hub_au_$n AFTER UPDATE OF $cols ON $n BEGIN$log
END''');
      // Dòng có từ trước khi bật máy chủ.
      await db.customStatement(
        "INSERT OR IGNORE INTO hub_log (tbl, row_id) SELECT '$n', id FROM $n",
      );
    }
  }

  Future<int> _maxSeq() async {
    final r = await db
        .customSelect('SELECT COALESCE(MAX(seq), 0) AS s FROM hub_log')
        .getSingle();
    return r.read<int>('s');
  }

  Future<void> _onDbChange() async {
    try {
      final s = await _maxSeq();
      if (s != _seq) {
        _seq = s;
        _wakeAll();
      }
    } catch (_) {}
  }

  void _wakeAll() {
    for (final w in _waiters) {
      if (!w.isCompleted) w.complete();
    }
    _waiters.clear();
  }

  // ---------- Đăng nhập ----------

  String _sign(String staffId) =>
      sha256.convert(utf8.encode('$_secret:$staffId')).toString();

  String _token(String staffId) => '$staffId.${_sign(staffId)}';

  /// Người gọi (id nhân viên) nếu token đúng và người đó còn làm.
  Future<StaffData?> _who(HttpRequest req) async {
    final t = req.headers.value('x-hub-token') ?? '';
    final i = t.lastIndexOf('.');
    if (i <= 0) return null;
    final id = t.substring(0, i);
    if (t.substring(i + 1) != _sign(id)) return null;
    final s = await (db.select(
      db.staff,
    )..where((x) => x.id.equals(id))).getSingleOrNull();
    if (s == null || s.deleted || !s.active) return null;
    return s;
  }

  // ---------- Xử lý yêu cầu ----------

  Future<void> _handle(HttpRequest req) async {
    final res = req.response;
    final path = req.uri.path;
    try {
      _clients[req.connectionInfo?.remoteAddress.address ?? '?'] =
          DateTime.now();
      if (path.startsWith('/api/hub/')) {
        _cors(req);
        if (req.method == 'OPTIONS') {
          res.statusCode = HttpStatus.noContent;
          return;
        }
        await _api(req, path.substring('/api/hub/'.length));
      } else if (req.method == 'GET' || req.method == 'HEAD') {
        await _static(req, path);
      } else {
        _json(res, 405, {'error': 'Không hỗ trợ'});
      }
    } catch (e) {
      debugPrint('Hub lỗi $path: $e');
      try {
        _json(res, 500, {'error': '$e'});
      } catch (_) {}
    } finally {
      try {
        await res.close();
      } catch (_) {}
    }
  }

  /// Bản 1.28: app mở từ link chung (https://yenlan...) gọi sang máy POS
  /// (https://pos...:8443) là khác trang nên cần cho phép. Không dùng cookie,
  /// vé đăng nhập nằm trong header nên cho mọi trang gọi cũng không sao.
  void _cors(HttpRequest req) {
    final h = req.response.headers;
    h.set('access-control-allow-origin', '*');
    h.set('access-control-allow-methods', 'GET, POST, OPTIONS');
    h.set('access-control-allow-headers', 'content-type, x-hub-token');
    h.set('access-control-max-age', '86400');
    // Chrome hỏi trước khi trang ngoài internet gọi vào máy trong mạng nội bộ.
    if (req.headers.value('access-control-request-private-network') != null) {
      h.set('access-control-allow-private-network', 'true');
    }
  }

  void _json(HttpResponse res, int status, Object body) {
    res.statusCode = status;
    res.headers.contentType = ContentType.json;
    res.headers.set('cache-control', 'no-store');
    res.add(utf8.encode(jsonEncode(body)));
  }

  Future<Object?> _body(HttpRequest req) async =>
      jsonDecode(await utf8.decoder.bind(req).join());

  Future<void> _api(HttpRequest req, String route) async {
    final res = req.response;
    if (route == 'info') {
      final sid = await db.getSetting('remote_shop_id');
      return _json(res, 200, {
        'ok': true,
        'version': appVersion,
        'has_shop': sid != null && sid.isNotEmpty,
        'shop_id': sid ?? '',
        'secure': _secure != null,
        'shop_name': await db.getSetting('shop_name') ?? '',
      });
    }
    if (route == 'login' && req.method == 'POST') {
      final b = await _body(req) as Map;
      final user = AuthService.normalizeUsername('${b['username'] ?? ''}');
      final pw = '${b['password'] ?? ''}';
      final sid = await db.getSetting('remote_shop_id');
      if (sid == null || sid.isEmpty) {
        return _json(res, 409, {
          'error': 'Máy POS chưa vào quán (chưa đăng nhập tài khoản quán)',
        });
      }
      // Bản 1.28: máy đã vào quán qua mạng (link chung) tự xin vé bằng mã băm
      // mật khẩu của người đang dùng máy (đã có sẵn trong dữ liệu đồng bộ),
      // khỏi bắt nhân viên gõ lại mật khẩu khi điện thoại bắt wifi quán.
      final hashIn = '${b['password_hash'] ?? ''}';
      final s = hashIn.isNotEmpty
          ? await (db.select(db.staff)
                  ..where((x) => x.id.equals('${b['staff_id'] ?? ''}')))
                .getSingleOrNull()
          : await db.staffByUsername(user);
      final ok =
          s != null &&
          !s.deleted &&
          s.passwordHash != null &&
          (hashIn.isNotEmpty
              ? s.passwordHash == hashIn
              : s.passwordHash == AuthService.hashPin(s.id, pw));
      if (!ok) {
        return _json(res, 401, {'error': 'Sai tên đăng nhập hoặc mật khẩu'});
      }
      if (!s.active) {
        return _json(res, 403, {
          'error': 'Tài khoản này đã bị khóa. Liên hệ Admin.',
        });
      }
      return _json(res, 200, {
        'shop_id': sid,
        'token': _token(s.id),
        'shop_name': await db.getSetting('shop_name') ?? '',
      });
    }

    final who = await _who(req);
    if (who == null) {
      return _json(res, 401, {
        'error': 'Phiên đăng nhập máy chủ hết hạn, đăng nhập lại',
      });
    }

    if (route == 'wait') {
      final since = int.tryParse(req.uri.queryParameters['since'] ?? '') ?? 0;
      if (_seq <= since) {
        final w = Completer<void>();
        _waiters.add(w);
        await w.future.timeout(const Duration(seconds: 25), onTimeout: () {});
        _waiters.remove(w);
      }
      final tables = _seq > since
          ? [
              for (final r
                  in await db
                      .customSelect(
                        'SELECT DISTINCT tbl FROM hub_log WHERE seq > ?',
                        variables: [Variable.withInt(since)],
                      )
                      .get())
                r.read<String>('tbl'),
            ]
          : const <String>[];
      return _json(res, 200, {'seq': _seq, 'tables': tables});
    }

    if (route.startsWith('changes/')) {
      final name = route.substring('changes/'.length);
      final t = _engine.tableByName(name);
      if (t == null) return _json(res, 404, {'error': 'Không có bảng $name'});
      final q = req.uri.queryParameters;
      final since = int.tryParse(q['since'] ?? '') ?? 0;
      final limit = (int.tryParse(q['limit'] ?? '') ?? 500).clamp(1, 2000);
      final sid = await db.getSetting('remote_shop_id') ?? '';
      final rows = await db
          .customSelect(
            'SELECT t.*, l.seq AS hub_seq FROM hub_log l JOIN $name t ON t.id = l.row_id '
            'WHERE l.tbl = ? AND l.seq > ? ORDER BY l.seq LIMIT ?',
            variables: [
              Variable.withString(name),
              Variable.withInt(since),
              Variable.withInt(limit),
            ],
            readsFrom: {t},
          )
          .get();
      final engine = SyncEngine(db, _NoRemote(), sid);
      return _json(res, 200, [
        for (final r in rows)
          {
            ...engine.toRemote(t, r.data),
            'server_updated_at': '${r.data['hub_seq']}',
          },
      ]);
    }

    if (route.startsWith('upsert/') && req.method == 'POST') {
      final name = route.substring('upsert/'.length);
      final t = _engine.tableByName(name);
      if (t == null) return _json(res, 404, {'error': 'Không có bảng $name'});
      final sid = await db.getSetting('remote_shop_id') ?? '';
      final rows = [
        for (final r in await _body(req) as List)
          Map<String, dynamic>.from(r as Map),
      ];
      final engine = SyncEngine(db, _NoRemote(), sid);
      var local = [
        for (final r in rows)
          if (r['shop_id'] == null || r['shop_id'] == sid)
            engine.toLocal(t, r, synced: false),
      ];
      if (name == 'categories') {
        // Danh mục cha trước danh mục con.
        final ids = {for (final r in local) r['id']};
        local.sort(
          (a, b) =>
              (ids.contains(a['parent_id']) ? 1 : 0) -
              (ids.contains(b['parent_id']) ? 1 : 0),
        );
      }
      // Ghi từng dòng: một dòng lỗi (vd. thiếu dòng cha) không làm hỏng cả lượt.
      final failed = <String>[];
      for (final r in local) {
        try {
          await engine.upsertLocal(t, [r]);
        } catch (e) {
          failed.add('${r['id']}: $e');
        }
      }
      if (SyncEngine.stockTables.contains(name)) {
        _stockTimer?.cancel();
        _stockTimer = Timer(
          const Duration(milliseconds: 800),
          () => db.recomputeStock(),
        );
      }
      if (failed.isNotEmpty) {
        return _json(res, 422, {
          'error': 'Không ghi được ${failed.length} dòng: ${failed.first}',
        });
      }
      return _json(res, 200, {'ok': true, 'count': local.length});
    }

    if (route == 'print' && req.method == 'POST') {
      final b = await _body(req) as Map;
      await PrinterService(db).runJob(
        '${b['kind']}',
        Map<String, dynamic>.from(b['data'] as Map? ?? const {}),
      );
      return _json(res, 200, {'ok': true});
    }

    _json(res, 404, {'error': 'Không có $route'});
  }

  // ---------- Phát app web ----------

  static const _types = {
    'html': 'text/html; charset=utf-8',
    'js': 'application/javascript',
    'mjs': 'application/javascript',
    'json': 'application/json',
    'css': 'text/css',
    'wasm': 'application/wasm',
    'png': 'image/png',
    'jpg': 'image/jpeg',
    'svg': 'image/svg+xml',
    'ico': 'image/x-icon',
    'ttf': 'font/ttf',
    'otf': 'font/otf',
    'woff2': 'font/woff2',
    'bin': 'application/octet-stream',
    'frag': 'text/plain',
    'zip': 'application/zip',
  };

  Future<void> _static(HttpRequest req, String path) async {
    final res = req.response;
    var rel = Uri.decodeComponent(path);
    if (rel.isEmpty || rel.endsWith('/')) rel = '${rel}index.html';
    final parts = rel.split('/').where((p) => p.isNotEmpty).toList();
    if (parts.any((p) => p == '..' || p.contains('\\') || p.contains(':'))) {
      res.statusCode = 400;
      return;
    }
    var f = File([webRoot, ...parts].join(Platform.pathSeparator));
    if (!await f.exists()) {
      // Đường dẫn của app (không phải file): trả trang chính.
      if (parts.isNotEmpty && parts.last.contains('.')) {
        res.statusCode = 404;
        res.write('Không có file');
        return;
      }
      f = File('$webRoot${Platform.pathSeparator}index.html');
      if (!await f.exists()) {
        res.statusCode = 503;
        res.headers.contentType = ContentType.html;
        res.write(
          '<meta charset="utf-8"><h3>Máy chủ POS đang chạy nhưng thiếu thư mục '
          'app web (data/hub_web). Cài lại bản Windows đầy đủ.</h3>',
        );
        return;
      }
    }
    final ext = f.path.split('.').last.toLowerCase();
    res.headers.set('content-type', _types[ext] ?? 'application/octet-stream');
    final name = f.uri.pathSegments.last;
    final fresh =
        ext == 'html' ||
        name == 'flutter_bootstrap.js' ||
        name == 'version.json' ||
        name == 'qc_sw.js' ||
        name == 'manifest.json';
    res.headers.set('cache-control', fresh ? 'no-cache' : 'max-age=86400');
    if (req.method == 'HEAD') return;
    await res.addStream(f.openRead());
  }
}

class _NoRemote implements SyncRemote {
  @override
  Future<List<Map<String, dynamic>>> fetchChanges(
    String table,
    String shopId,
    String? since,
    int limit,
  ) async => const [];

  @override
  Future<void> upsert(String table, List<Map<String, dynamic>> rows) async {}
}
