import 'dart:async';

import 'package:drift/drift.dart' as drift show TableUpdate;
import 'package:drift/drift.dart' show BooleanExpressionOperators;
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config.dart';
import '../data/database.dart';
import '../diag/diag.dart';
import '../hub/hub_remote.dart';
import '../ui/hub_section.dart' show hubHostPlatform;
import 'supabase_remote.dart';
import 'sync_engine.dart';

/// Chạy đồng bộ định kỳ và cho giao diện biết trạng thái.
class SyncService extends ChangeNotifier {
  SyncService(this.db);

  final AppDatabase db;
  Timer? _timer;
  bool _running = false;
  DateTime? lastSyncAt;
  String? lastError;
  SyncResult? lastResult;
  String? shopId;

  static const interval = Duration(minutes: 1);

  // ---------- Chế độ máy chủ trong quán (bản 1.25) ----------
  /// Địa chỉ máy chủ POS (vd. http://192.168.1.50:8080) khi app được mở từ máy POS.
  /// Khi có địa chỉ này, máy đồng bộ với máy POS thay vì Supabase.
  String? hubUrl;
  String? _hubToken;
  bool get hubMode => hubUrl != null;
  int _hubSeq = 0;
  bool _hubPolling = false;

  /// Đặt địa chỉ máy chủ (cho app Android / máy không mở từ trang của máy POS).
  /// null = thôi dùng máy chủ, quay về Supabase.
  Future<void> setHubUrl(String? url) async {
    url = url?.trim();
    if (url != null && url.isEmpty) url = null;
    if (url != null && !url.startsWith('http')) url = 'http://$url';
    if (url != null && url.endsWith('/'))
      url = url.substring(0, url.length - 1);
    await db.setSetting('hub_url', url ?? '');
    if (url != hubUrl) {
      hubUrl = url;
      _hubToken = null;
      _hubSeq = 0;
      await db.setSetting('hub_token', '');
      _stopRealtime();
    }
    notifyListeners();
  }

  // ---------- Tự chọn đường đồng bộ (bản 1.28) ----------
  // Máy mở app bằng link chung (vd. https://yenlan.lamphongtro.vn) vẫn đăng nhập
  // tài khoản quán trên Supabase như cũ. Cứ ~20 giây máy thử gọi máy POS
  // (https://pos.lamphongtro.vn:8443, chỉ thấy được khi bắt wifi quán):
  // - thấy máy POS: mọi đồng bộ đi qua máy POS (máy POS lo đẩy lên Supabase);
  // - không thấy (4G/5G, máy POS tắt, lỗi): đồng bộ thẳng Supabase như cũ.
  // Đơn chưa gửi được đi theo đường nào đang thông. Mỗi dòng có id riêng nên
  // không bị nhân đôi; mỗi đường có mốc kéo riêng.

  /// Địa chỉ máy POS để tự dò. null = không dò (tắt trong Cài đặt / máy POS).
  String? autoHubBase;
  String? _autoToken;

  /// Đang đồng bộ qua máy POS (tự dò thấy).
  bool viaHub = false;
  Timer? _probeTimer;
  bool _probing = false;

  /// Lần dò gần nhất: null = chưa dò, chuỗi = lý do không dùng được.
  String? autoHubStatus;

  bool get _useHub => hubMode || viaHub;
  String? get _hubBase => hubMode ? hubUrl : (viaHub ? autoHubBase : null);
  String? get _hubTok => hubMode ? _hubToken : (viaHub ? _autoToken : null);

  static const probeEvery = Duration(seconds: 20);

  Future<void> _loadAutoHub() async {
    if (hubMode || hubHostPlatform) {
      autoHubBase = null;
      return;
    }
    final v = (await db.getSetting('hub_auto_url'))?.trim() ?? '';
    autoHubBase = v == 'off'
        ? null
        : (v.isEmpty
              ? (defaultHubAutoUrl.isEmpty ? null : defaultHubAutoUrl)
              : v);
    final t = await db.getSetting('hub_auto_token');
    _autoToken = t == null || t.isEmpty ? null : t;
    _probeTimer?.cancel();
    if (autoHubBase != null) {
      _probeTimer = Timer.periodic(probeEvery, (_) => _probe());
      Timer(const Duration(seconds: 2), _probe);
    }
  }

  /// Đổi địa chỉ máy POS để tự dò ('' = mặc định, 'off' = tắt).
  Future<void> setAutoHubUrl(String v) async {
    v = v.trim();
    if (v.endsWith('/')) v = v.substring(0, v.length - 1);
    await db.setSetting('hub_auto_url', v);
    await db.setSetting('hub_auto_token', '');
    if (viaHub) _leaveHub('đổi địa chỉ');
    await _loadAutoHub();
    notifyListeners();
  }

  /// Thử gọi máy POS. Thấy (và đúng quán) thì chuyển sang đồng bộ qua máy POS.
  Future<void> _probe() async {
    final base = autoHubBase;
    if (_probing || base == null || hubMode || !connected) return;
    _probing = true;
    try {
      final info = await HubRemote.info(base);
      if (autoHubBase != base) return;
      final sid = '${info['shop_id'] ?? ''}';
      if (sid.isEmpty || sid != shopId) {
        autoHubStatus = 'Máy POS chưa vào đúng quán';
        if (viaHub) _leaveHub(autoHubStatus!);
        return;
      }
      if (_autoToken == null && !await _autoLogin(base)) return;
      if (!viaHub) _enterHub();
      autoHubStatus = null;
    } catch (e) {
      // Không thấy máy POS: bình thường khi dùng 4G/5G hoặc ở ngoài quán.
      autoHubStatus = 'Không thấy máy POS';
      if (viaHub) _leaveHub('$e');
    } finally {
      _probing = false;
    }
  }

  /// Xin vé máy chủ bằng mã băm mật khẩu có sẵn trong máy: ưu tiên người đang
  /// dùng máy; Admin đăng nhập bằng email (không có mật khẩu riêng) thì mượn
  /// tài khoản chủ quán / nhân viên còn làm có mật khẩu (máy POS chỉ cần biết
  /// máy này thuộc quán, mọi máy trong quán vốn đã có dữ liệu này).
  Future<bool> _autoLogin(String base) async {
    final cur = await db.getSetting('session_staff') ?? '';
    final all =
        await (db.select(db.staff)..where(
              (x) =>
                  x.active.equals(true) &
                  x.deleted.equals(false) &
                  x.passwordHash.isNotNull(),
            ))
            .get();
    int rank(StaffData s) => s.id == cur
        ? 0
        : (s.role == 'owner' || s.role == 'admin')
        ? 1
        : 2;
    all.sort((a, b) => rank(a).compareTo(rank(b)));
    if (all.isEmpty) {
      autoHubStatus = 'Quán chưa có ai đặt mật khẩu';
      return false;
    }
    for (final s in all.take(3)) {
      try {
        final r = await HubRemote.loginWithHash(base, s.id, s.passwordHash!);
        if (r.shopId != shopId) {
          autoHubStatus = 'Máy POS chưa vào đúng quán';
          return false;
        }
        _autoToken = r.token;
        await db.setSetting('hub_auto_token', r.token);
        return true;
      } on HubException catch (e) {
        // Máy POS chưa kịp nhận mật khẩu mới của người này: thử người khác.
        autoHubStatus = e.message;
      }
    }
    return false;
  }

  void _enterHub() {
    viaHub = true;
    _hubSeq = 0;
    _stopRealtime(); // tắt kênh Supabase, nghe máy POS thay
    debugPrint('Đồng bộ qua máy POS ($autoHubBase)');
    notifyListeners();
    _kick(const Duration(milliseconds: 100), full: true);
  }

  void _leaveHub(String why) {
    if (!viaHub) return;
    viaHub = false;
    _hubSeq = 0;
    realtimeOn = false;
    debugPrint('Thôi đồng bộ qua máy POS: $why');
    notifyListeners();
    _startFast(); // mở lại kênh Supabase (vừa nối là kéo đủ một lượt)
    _kick(const Duration(milliseconds: 100), full: true);
  }

  Future<String?> _hubLogin(String username, String password) async {
    try {
      final r = await HubRemote.login(hubUrl!, username.trim(), password);
      final old = await db.getSetting('remote_shop_id');
      if (old != null && old.isNotEmpty && old != r.shopId) {
        await db.resetLocalShopData();
      }
      if (r.shopName.isNotEmpty &&
          (await db.getSetting('shop_name') ?? '').isEmpty) {
        await db.setSetting('shop_name', r.shopName);
      }
      await db.setSetting('remote_shop_id', r.shopId);
      await db.setSetting('hub_token', r.token);
      _hubToken = r.token;
      shopId = r.shopId;
      accountMode = null;
      await db.setSetting('account_mode', '');
      notifyListeners();
      await syncNow();
      return lastError;
    } on HubException catch (e) {
      return e.message;
    } catch (e) {
      return 'Không nối được máy POS ($hubUrl). Kiểm tra máy POS đã bật app '
          'và điện thoại đang dùng wifi của quán. ($e)';
    }
  }

  /// Nghe máy POS báo thay đổi (gọi chờ ~25 giây một lần) rồi kéo các bảng đã đổi.
  Future<void> _hubPoll() async {
    if (_hubPolling) return;
    _hubPolling = true;
    try {
      while (_useHub && connected && _hubTok != null) {
        final url = _hubBase!, token = _hubTok!;
        try {
          final r = await HubRemote(url, token).waitChanges(_hubSeq);
          if (_hubBase != url || _hubTok != token) continue;
          if (!realtimeOn) {
            realtimeOn = true;
            notifyListeners();
          }
          final first = _hubSeq == 0;
          if (r.seq < _hubSeq) {
            // Máy POS cài lại / dữ liệu mới: kéo đủ lại từ đầu.
            _hubSeq = 0;
            await _resetHubCursors();
            _kick(const Duration(milliseconds: 200), full: true);
            continue;
          }
          _hubSeq = r.seq;
          if (first) continue;
          for (final t in r.tables) {
            _queuedPull.add(t);
          }
          if (r.tables.isNotEmpty) _kick(const Duration(milliseconds: 150));
        } catch (e) {
          if (realtimeOn) {
            realtimeOn = false;
            notifyListeners();
          }
          if (viaHub) {
            // Đang tự dùng máy POS mà máy POS không trả lời: về Supabase ngay.
            if (e is HubException && e.status == 401) {
              _autoToken = null;
              await db.setSetting('hub_auto_token', '');
            }
            _leaveHub('$e');
            break;
          }
          if (e is HubException && e.status == 401) {
            lastError = '$e';
            notifyListeners();
          }
          await Future<void>.delayed(const Duration(seconds: 5));
        }
      }
    } finally {
      _hubPolling = false;
    }
  }

  Future<void> _resetHubCursors() async {
    await db.customStatement(
      "DELETE FROM app_settings WHERE key LIKE 'hub_cursor_%'",
    );
  }

  // ---------- Đồng bộ nhanh ----------
  // Có thay đổi trên máy: đẩy lên sau ~1 giây. Máy khác thay đổi: Supabase báo
  // qua kênh thời gian thực, kéo về ngay. Vẫn giữ đồng bộ 1 phút/lần để dự phòng.
  static const fastTables = [
    'orders',
    'order_items',
    'products',
    'stock_entries',
    'attendance',
    'cash_closings',
    'expenses',
    'staff',
    'item_voids',
    'shop_config',
    'shifts',
    'shift_registrations',
    'categories',
    'pay_adjustments',
    'ingredients',
    'recipe_items',
    'ingredient_entries',
  ];
  StreamSubscription<Set<drift.TableUpdate>>? _localSub;
  RealtimeChannel? _channel;
  String? _channelShop;
  Timer? _kickTimer;
  bool _again = false;
  final _queuedPull = <String>{};
  bool _queuedFull = false;

  /// Kênh thời gian thực đang chạy (máy khác đổi gì thấy ngay trong 1-2 giây).
  bool realtimeOn = false;

  void _startFast() {
    _localSub ??= db.tableUpdates().listen((_) {
      if (!connected) return;
      _kick(const Duration(milliseconds: 300), onlyIfUnsynced: true);
    });
    if (_useHub) {
      if (connected) unawaited(_hubPoll());
      return;
    }
    final client = _client;
    final sid = shopId;
    if (client == null || sid == null || !connected) return;
    if (_channel != null && _channelShop == sid) return;
    _stopRealtime();
    try {
      var ch = client.channel('shop-$sid');
      for (final t in fastTables) {
        ch = ch.onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: t,
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'shop_id',
            value: sid,
          ),
          callback: (p) => _onRemote(t, p.newRecord),
        );
      }
      _channel = ch
        ..subscribe((status, err) {
          final on = status == RealtimeSubscribeStatus.subscribed;
          if (on != realtimeOn) {
            realtimeOn = on;
            notifyListeners();
          }
          // Vừa nối lại kênh: kéo đủ một lượt để không sót thay đổi lúc mất kết nối.
          if (on) _kick(const Duration(milliseconds: 500), full: true);
        });
      _channelShop = sid;
    } catch (e) {
      debugPrint('Không mở được kênh thời gian thực: $e');
    }
  }

  /// Máy khác vừa lưu: ghi thẳng dòng đó vào máy cho màn hình đổi ngay,
  /// rồi kéo riêng bảng đó để chắc chắn đủ dữ liệu.
  Future<void> _onRemote(String table, Map<String, dynamic> row) async {
    final client = _client;
    final sid = shopId;
    if (_useHub) return;
    if (client != null && sid != null && row.isNotEmpty) {
      await SyncEngine(db, SupabaseRemote(client), sid).applyRow(table, row);
    }
    _kick(const Duration(milliseconds: 600), pullTable: table);
  }

  void _stopRealtime() {
    final ch = _channel;
    // Vòng nghe máy POS tự dừng khi mất token / đổi địa chỉ.
    _channel = null;
    _channelShop = null;
    realtimeOn = false;
    if (ch != null) {
      try {
        _client?.removeChannel(ch);
      } catch (_) {}
    }
  }

  /// Hẹn một lượt đồng bộ nhanh. Nhiều lần gọi sát nhau gộp thành một lượt:
  /// chỉ đẩy lên (máy này vừa đổi), kéo vài bảng (máy khác vừa đổi) hoặc đầy đủ.
  void _kick(
    Duration delay, {
    bool onlyIfUnsynced = false,
    String? pullTable,
    bool full = false,
  }) {
    if (full) _queuedFull = true;
    if (pullTable != null) _queuedPull.add(pullTable);
    _kickTimer?.cancel();
    _kickTimer = Timer(delay, () async {
      if (!connected) return;
      if (_running) {
        _again = true;
        return;
      }
      final fullNow = _queuedFull;
      final pulls = {..._queuedPull};
      _queuedFull = false;
      _queuedPull.clear();
      if (!fullNow && pulls.isEmpty) {
        if (onlyIfUnsynced && await db.unsyncedCount() == 0) return;
        await _sync(pushOnly: true);
      } else {
        await _sync(pullOnly: fullNow ? null : pulls);
      }
    });
  }

  /// Kết nối Supabase (null khi chưa cấu hình / đang chạy thử / đang dùng máy chủ POS).
  SupabaseClient? get client => hubMode ? null : _client;

  /// Gửi lệnh in thẳng sang máy POS được (mở từ máy POS hoặc đang tự dùng máy POS).
  bool get canHubPrint => _useHub && connected && _hubTok != null;

  /// Gửi lệnh in sang máy POS (chế độ máy chủ trong quán).
  Future<String> hubPrint(String kind, Map<String, dynamic> data) async {
    await syncAndWait();
    return HubRemote(_hubBase!, _hubTok!).print(kind, data);
  }

  /// Đồng bộ ngay và chờ xong (đợi lượt đang chạy xong trước). Dùng trước khi gửi lệnh in.
  Future<void> syncAndWait({
    Duration timeout = const Duration(seconds: 12),
  }) async {
    final end = DateTime.now().add(timeout);
    while (_running && DateTime.now().isBefore(end)) {
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
    if (_running) return;
    await syncNow().timeout(
      end.difference(DateTime.now()) + const Duration(seconds: 1),
      onTimeout: () {},
    );
  }

  bool get configured => supabaseConfigured || hubMode;
  bool get running => _running;
  SupabaseClient? get _client {
    if (!supabaseConfigured) return null;
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null; // chưa khởi tạo (chạy thử / test)
    }
  }

  String? get accountEmail {
    final e = _client?.auth.currentUser?.email;
    return e == null || e.isEmpty ? null : e;
  }

  /// Máy vào quán bằng tên đăng nhập của nhân viên / chủ quán (không phải email Admin).
  bool get isStaffDevice =>
      hubMode || (_client?.auth.currentUser != null && accountEmail == null);

  /// Dòng mô tả tài khoản đang dùng trên máy.
  String? get accountLabel => hubMode
      ? 'máy chủ POS trong quán ($hubUrl)'
      : accountEmail ??
            (isStaffDevice ? 'máy nhân viên (tên đăng nhập)' : null);

  bool get connected => hubMode
      ? (_hubToken != null && shopId != null)
      : _client?.auth.currentUser != null && shopId != null;

  /// 'offline' khi người dùng chọn dùng không cần tài khoản.
  String? accountMode;
  bool get offlineMode => accountMode == 'offline';

  Future<void> setOfflineMode(bool offline) async {
    accountMode = offline ? 'offline' : null;
    await db.setSetting('account_mode', offline ? 'offline' : '');
    notifyListeners();
  }

  /// Đăng ký tài khoản quán mới. Trả về null nếu thành công và đã kết nối,
  /// hoặc câu thông báo (cần xác nhận email, lỗi...).
  Future<String?> signUp(String email, String password, String shopName) async {
    if (hubMode) return hubEmailMsg;
    if (!configured) return 'App chưa được cấu hình Supabase';
    try {
      final res = await _client!.auth.signUp(
        email: email.trim(),
        password: password,
        data: {'shop_name': shopName.trim()},
      );
      if (res.session == null) {
        return 'CONFIRM:Đã gửi email xác nhận tới ${email.trim()}. '
            'Mở email, bấm vào link xác nhận rồi quay lại chọn Đăng nhập.';
      }
      return await _afterSignIn(shopName);
    } on AuthException catch (e) {
      final m = e.message.toLowerCase();
      if (m.contains('already registered') ||
          m.contains('already been registered')) {
        return 'Email này đã có tài khoản, hãy chọn Đăng nhập';
      }
      if (m.contains('password')) return 'Mật khẩu cần ít nhất 6 ký tự';
      return e.message;
    } catch (e) {
      return 'Không kết nối được, kiểm tra mạng: $e';
    }
  }

  Future<String?> _afterSignIn(String shopName) async {
    // Tên quán nhập lúc đăng ký được lưu kèm tài khoản (dùng khi phải xác nhận email rồi mới đăng nhập).
    if (shopName.trim().isEmpty) {
      shopName =
          (_client!.auth.currentUser?.userMetadata?['shop_name'] as String?) ??
          '';
    }
    if (shopName.trim().isNotEmpty &&
        (await db.getSetting('shop_name') ?? '').isEmpty) {
      await db.setSetting('shop_name', shopName.trim());
    }
    final id = await _client!.rpc(
      'ensure_shop',
      params: {'p_name': shopName},
    ) as String;
    await db.setSetting('remote_shop_id', id);
    shopId = id;
    accountMode = null;
    await db.setSetting('account_mode', '');
    notifyListeners();
    await syncNow();
    return lastError;
  }

  Future<String?> resetPassword(String email) async {
    try {
      await _client!.auth.resetPasswordForEmail(email.trim());
      return null;
    } catch (e) {
      return '$e';
    }
  }

  static const hubEmailMsg =
      'Đang mở app từ máy POS (mạng trong quán): đăng nhập bằng tên đăng nhập '
      'nhân viên. Tài khoản email chỉ dùng ở link Cloudflare.';

  Future<void> start() async {
    accountMode = await db.getSetting('account_mode');
    final savedHub = await db.getSetting('hub_url');
    hubUrl =
        HubRemote.detectFromPage() ??
        (savedHub == null || savedHub.isEmpty ? null : savedHub);
    if (hubMode) {
      final t = await db.getSetting('hub_token');
      _hubToken = t == null || t.isEmpty ? null : t;
    }
    if (!configured) return;
    shopId = await db.getSetting('remote_shop_id');
    await _loadAutoHub();
    // Bản 1.23: máy đã có dữ liệu thì để app vẽ màn hình trước, vài giây sau mới đồng bộ
    // (máy POS yếu, đồng bộ đầy đủ lúc mở làm app mở chậm). Máy mới thì đồng bộ liền.
    var hasData = false;
    try {
      hasData = await db.hasOwner();
    } catch (_) {}
    if (hasData) await Future<void>.delayed(const Duration(seconds: 4));
    _timer?.cancel();
    _timer = Timer.periodic(interval, (_) => syncNow());
    notifyListeners();
    unawaited(syncNow());
    _startFast();
  }

  Future<String?> connect(
    String email,
    String password,
    String shopName,
  ) async {
    if (hubMode) return hubEmailMsg;
    if (!configured) return 'App chưa được cấu hình Supabase';
    try {
      await _client!.auth.signInWithPassword(
        email: email.trim(),
        password: password,
      );
      return await _afterSignIn(shopName);
    } on AuthException catch (e) {
      if (e.message.contains('Invalid login')) return 'Sai email hoặc mật khẩu';
      if (e.message.toLowerCase().contains('not confirmed')) {
        return 'Email chưa được xác nhận. Mở email và bấm link xác nhận trước.';
      }
      return e.message;
    } catch (e) {
      return 'Không kết nối được: $e';
    }
  }

  /// Nhân viên / chủ quán đăng nhập bằng tên đăng nhập + mật khẩu trên máy chưa vào quán
  /// (hoặc để gắn máy với người vừa đăng nhập). Server kiểm tra mật khẩu rồi cho máy
  /// vào quán. Trả về null nếu thành công, hoặc câu báo lỗi.
  Future<String?> staffLogin(String username, String password) async {
    if (hubMode) return _hubLogin(username, password);
    final client = _client;
    if (!configured || client == null) {
      return 'App chưa được cấu hình Supabase';
    }
    try {
      if (client.auth.currentUser == null) {
        await client.auth.signInAnonymously();
      }
      final res = await client.rpc(
        'staff_login',
        params: {'p_username': username.trim(), 'p_password': password},
      );
      final row =
          (res is List ? (res.isEmpty ? null : res.first) : res) as Map?;
      if (row == null || row['shop_id'] == null) {
        return 'Sai tên đăng nhập hoặc mật khẩu';
      }
      final sid = row['shop_id'] as String;
      final old = await db.getSetting('remote_shop_id');
      if (old != null && old.isNotEmpty && old != sid) {
        // Máy đang chứa dữ liệu quán khác: đẩy nốt rồi xóa để không trộn dữ liệu.
        await syncNow();
        await db.resetLocalShopData();
      }
      await db.setSetting('remote_shop_id', sid);
      shopId = sid;
      accountMode = null;
      await db.setSetting('account_mode', '');
      notifyListeners();
      await syncNow();
      return lastError;
    } on AuthException catch (e) {
      if (e.message.toLowerCase().contains('anonymous')) {
        return 'Server chưa bật đăng nhập cho nhân viên. Admin vào Supabase > '
            'Authentication > Sign In / Providers, bật "Allow anonymous sign-ins".';
      }
      return e.message;
    } on PostgrestException catch (e) {
      if (e.message.contains('staff_login') || e.code == 'PGRST202') {
        return 'Server chưa cập nhật. Admin cần chạy file nâng cấp SQL mới nhất.';
      }
      if (e.message.contains('SAI_DANG_NHAP')) {
        return 'Sai tên đăng nhập hoặc mật khẩu';
      }
      if (e.message.contains('DA_NGHI')) {
        return 'Tài khoản này đã bị khóa. Liên hệ Admin.';
      }
      return e.message;
    } catch (e) {
      return 'Không kết nối được, kiểm tra mạng: $e';
    }
  }

  /// Hỏi server xem tên đăng nhập đã có người dùng chưa (ở mọi quán). null = không hỏi được.
  Future<bool?> usernameTaken(String username, String staffId) async {
    if (!connected || hubMode) return null;
    try {
      final r = await _client!.rpc(
        'username_taken',
        params: {'p_username': username.trim(), 'p_staff_id': staffId},
      );
      return r == true;
    } catch (_) {
      return null;
    }
  }

  Future<void> disconnect() async {
    _stopRealtime();
    if (hubMode) {
      _hubToken = null;
      await db.setSetting('hub_token', '');
      notifyListeners();
      return;
    }
    await _client?.auth.signOut();
    notifyListeners();
  }

  /// Đổi tài khoản quán: đẩy nốt dữ liệu lên, thoát tài khoản, xóa dữ liệu quán cũ trên máy
  /// để không bị trộn sang quán mới. Sau đó app hiện màn Đăng nhập / Đăng ký tài khoản quán.
  Future<void> switchShopAccount() async {
    await syncNow();
    viaHub = false;
    _autoToken = null;
    await db.setSetting('hub_auto_token', '');
    if (hubMode) {
      _hubToken = null;
      await db.setSetting('hub_token', '');
    }
    try {
      await _client?.auth.signOut();
    } catch (_) {}
    _stopRealtime();
    shopId = null;
    accountMode = null;
    lastSyncAt = null;
    lastError = null;
    await db.resetLocalShopData();
    notifyListeners();
  }

  /// Đồng bộ đầy đủ (đẩy lên + kéo tất cả bảng).
  Future<void> syncNow() async {
    if (_running) {
      _queuedFull = true;
      _again = true;
      return;
    }
    await _sync();
  }

  Future<void> _sync({Set<String>? pullOnly, bool pushOnly = false}) async {
    if (_running) {
      if (pullOnly == null && !pushOnly) _queuedFull = true;
      if (pullOnly != null) _queuedPull.addAll(pullOnly);
      _again = true;
      return;
    }
    if (!connected) return;
    _startFast();
    _running = true;
    notifyListeners();
    Diag.step(
      _useHub ? 'đồng bộ qua máy chủ trong quán' : 'đồng bộ với server',
    );
    try {
      lastResult =
          await (_useHub && _hubTok != null
                  ? SyncEngine(
                      db,
                      HubRemote(_hubBase!, _hubTok!),
                      shopId!,
                      cursorPrefix: 'hub_cursor_',
                      inclusiveCursor: false,
                    )
                  : SyncEngine(db, SupabaseRemote(_client!), shopId!))
              .run(pullOnly: pullOnly, pushOnly: pushOnly);
      lastSyncAt = DateTime.now();
      lastError = null;
      Diag.step('đồng bộ xong');
    } catch (e) {
      Diag.step('đồng bộ lỗi');
      if (viaHub) {
        // Máy POS lỗi / mất wifi: chuyển về Supabase và thử lại ngay, không báo lỗi.
        if (e is HubException && e.status == 401) {
          _autoToken = null;
          await db.setSetting('hub_auto_token', '');
        }
        _leaveHub('$e');
        return;
      }
      lastError = '$e';
      debugPrint('Đồng bộ lỗi: $e');
    } finally {
      _running = false;
      notifyListeners();
      if (_again) {
        _again = false;
        _kick(const Duration(milliseconds: 200), onlyIfUnsynced: true);
      } else if (lastError != null) {
        // Bản 1.24: đang mất kết nối thì 15 giây thử lại một lần, có mạng là
        // thanh "MẤT KẾT NỐI" tắt ngay và đơn trên máy được gửi lên liền.
        _kick(const Duration(seconds: 15), full: true);
      }
    }
  }

  @override
  void dispose() {
    _probeTimer?.cancel();
    _timer?.cancel();
    _kickTimer?.cancel();
    _localSub?.cancel();
    _stopRealtime();
    super.dispose();
  }
}
