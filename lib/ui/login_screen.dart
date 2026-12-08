import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth/auth_service.dart';
import '../data/database.dart';
import '../sync/sync_service.dart';
import 'account_screen.dart';
import 'credential_login.dart';

/// Đăng nhập: Tên đăng nhập + Mật khẩu của từng người. Trên máy của quán có thể
/// đổi người nhanh: chọn người (ảnh đại diện) rồi bấm mã PIN.
/// Đăng nhập xong app nhớ phiên tới khi bấm Đăng xuất.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

const _bgTop = Color(0xFF0F2744);
const _bgBottom = Color(0xFF1565C0);
const _avatarColors = [
  Color(0xFF1E88E5),
  Color(0xFF8E24AA),
  Color(0xFF43A047),
  Color(0xFFF4511E),
  Color(0xFF00897B),
  Color(0xFF6D4C41),
  Color(0xFF3949AB),
  Color(0xFFD81B60),
];

String _initials(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
  if (parts.isEmpty) return '?';
  final last = parts.last;
  return last.substring(0, 1).toUpperCase();
}

class _LoginScreenState extends State<LoginScreen>
    with SingleTickerProviderStateMixin {
  StaffData? _selected;
  bool _pinMode = false;
  String _pin = '';
  String? _error;
  bool _busy = false;
  late final AnimationController _shake = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 360),
  );
  late final Future<(List<StaffData>, String)> _data = (() async {
    final db = context.read<AppDatabase>();
    return (await db.activeStaff(), await db.getSetting('shop_name') ?? '');
  })();

  @override
  void dispose() {
    _shake.dispose();
    super.dispose();
  }

  Color _colorOf(List<StaffData> all, StaffData s) =>
      _avatarColors[all.indexOf(s) % _avatarColors.length];

  Future<void> _tryLogin({bool explicit = false}) async {
    if (_busy || _selected == null || _pin.length < 4) return;
    setState(() => _busy = true);
    final ok = await context.read<AuthService>().login(_selected!.id, _pin);
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) return;
    // PIN có thể dài 4-6 số: chỉ báo sai khi đã đủ 6 số hoặc khi bấm nút Vào.
    if (explicit || _pin.length >= 6) {
      setState(() {
        _error = 'Sai mã PIN, thử lại';
        _pin = '';
      });
      _shake.forward(from: 0);
    }
  }

  void _press(String d) {
    if (_pin.length >= 6) return;
    setState(() {
      _pin += d;
      _error = null;
    });
    _tryLogin();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [_bgTop, _bgBottom],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
        ),
        child: SafeArea(
          child: FutureBuilder<(List<StaffData>, String)>(
            future: _data,
            builder: (context, snap) {
              if (!snap.hasData) {
                return const Center(
                  child: CircularProgressIndicator(color: Colors.white),
                );
              }
              final (all, shop) = snap.data!;
              final staff = all.where((s) => s.pinHash.isNotEmpty).toList();
              return Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _brand(shop),
                        const SizedBox(height: 24),
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 220),
                          child: !_pinMode
                              ? _card(
                                  key: const ValueKey('pw'),
                                  child: const CredentialLoginForm(),
                                )
                              : _selected == null
                              ? _pickPerson(staff)
                              : _pinCard(staff),
                        ),
                        if (staff.isNotEmpty && _selected == null) ...[
                          const SizedBox(height: 10),
                          TextButton.icon(
                            style: TextButton.styleFrom(
                              foregroundColor: Colors.white,
                            ),
                            icon: Icon(
                              _pinMode ? Icons.person_outline : Icons.dialpad,
                            ),
                            label: Text(
                              _pinMode
                                  ? 'Đăng nhập bằng tên đăng nhập'
                                  : 'Đổi người nhanh bằng mã PIN',
                            ),
                            onPressed: () =>
                                setState(() => _pinMode = !_pinMode),
                          ),
                        ],
                        if (_selected == null) ...[
                          const SizedBox(height: 18),
                          _shopAccount(),
                        ],
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  /// Tài khoản quán (email) đang dùng trên máy + nút đổi tài khoản.
  Widget _shopAccount() {
    final sync = context.watch<SyncService>();
    if (!sync.configured) return const SizedBox.shrink();
    final email = sync.connected ? sync.accountLabel : null;
    // Chưa vào quán thì ô Tên đăng nhập ở trên đã làm việc này.
    if (email == null) return const SizedBox.shrink();
    return Column(
      children: [
        Text(
          email != null
              ? 'Tài khoản quán: $email'
              : 'Máy này chưa đăng nhập tài khoản quán',
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.white70),
        ),
        const SizedBox(height: 6),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: Colors.white,
            side: const BorderSide(color: Colors.white54),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
            ),
          ),
          icon: const Icon(Icons.swap_horiz),
          label: Text(
            email != null
                ? (sync.isStaffDevice
                      ? 'Gỡ máy này khỏi quán'
                      : 'Đăng xuất / đổi tài khoản quán')
                : 'Đăng nhập tài khoản quán',
          ),
          onPressed: () => _switchAccount(sync, email != null),
        ),
      ],
    );
  }

  Future<void> _switchAccount(SyncService sync, bool connected) async {
    if (!connected) {
      // Chưa có tài khoản: đăng nhập, dữ liệu trên máy được đưa lên tài khoản đó.
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => const AccountScreen(allowSkip: false),
        ),
      );
      return;
    }
    final db = context.read<AppDatabase>();
    final pending = await db.unsyncedCount();
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.logout, size: 36),
        title: Text(
          connected
              ? 'Đăng xuất tài khoản quán?'
              : 'Chuyển sang tài khoản quán?',
        ),
        content: Text(
          connected
              ? 'Dữ liệu quán đã lưu trên server, đăng nhập lại là có lại. '
                    'Máy này sẽ xóa dữ liệu quán hiện tại rồi về màn Đăng nhập.'
                    '${pending > 0 ? '\n\nCòn $pending thay đổi chưa đồng bộ, app sẽ thử đẩy lên trước. Nếu đang mất mạng, các thay đổi này sẽ mất.' : ''}'
              : 'Máy này đang dùng không có tài khoản: dữ liệu chỉ nằm trên máy. '
                    'Đăng nhập tài khoản quán khác sẽ XÓA dữ liệu hiện tại trên máy.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Thôi'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(connected ? 'Đăng xuất' : 'Xóa và tiếp tục'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await sync.switchShopAccount();
  }

  Widget _brand(String shop) => Column(
    children: [
      Container(
        width: 76,
        height: 76,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(22),
          boxShadow: const [
            BoxShadow(color: Color(0x33000000), blurRadius: 16),
          ],
        ),
        child: const Icon(Icons.local_cafe, size: 42, color: _bgBottom),
      ),
      const SizedBox(height: 14),
      Text(
        shop.isEmpty ? 'Quán Cafe' : shop,
        textAlign: TextAlign.center,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 26,
          fontWeight: FontWeight.w800,
        ),
      ),
      const SizedBox(height: 4),
      const Text(
        'Quản lý bán hàng',
        style: TextStyle(color: Colors.white70, fontSize: 14),
      ),
    ],
  );

  Widget _card({required Widget child, Key? key}) => Container(
    key: key,
    width: double.infinity,
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(24),
      boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 24)],
    ),
    child: child,
  );

  Widget _pickPerson(List<StaffData> staff) => _card(
    key: const ValueKey('pick'),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Ai đang đăng nhập?',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: Color(0xFF1B2B41),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Chọn tên của bạn',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.grey.shade600),
        ),
        const SizedBox(height: 18),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 14,
          runSpacing: 16,
          children: [
            for (final s in staff)
              InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () => setState(() {
                  _selected = s;
                  _pin = '';
                  _error = null;
                }),
                child: SizedBox(
                  width: 88,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Column(
                      children: [
                        Stack(
                          clipBehavior: Clip.none,
                          children: [
                            CircleAvatar(
                              radius: 32,
                              backgroundColor: _colorOf(staff, s),
                              child: Text(
                                _initials(s.name),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 26,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            if (s.role != 'staff')
                              Positioned(
                                right: -2,
                                bottom: -2,
                                child: CircleAvatar(
                                  radius: 11,
                                  backgroundColor: s.role == 'admin'
                                      ? const Color(0xFFD32F2F)
                                      : const Color(0xFFFFC107),
                                  child: Icon(
                                    s.role == 'admin'
                                        ? Icons.shield
                                        : Icons.star,
                                    size: 14,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          s.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF1B2B41),
                          ),
                        ),
                        Text(
                          s.role == 'admin' ? 'Admin' : roleLabel(s.role),
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.grey.shade600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    ),
  );

  Widget _pinCard(List<StaffData> staff) {
    final s = _selected!;
    return _card(
      key: const ValueKey('pin'),
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                tooltip: 'Đổi người',
                icon: const Icon(Icons.arrow_back),
                onPressed: () => setState(() {
                  _selected = null;
                  _pin = '';
                  _error = null;
                }),
              ),
              const Spacer(),
              const SizedBox(width: 48),
            ],
          ),
          CircleAvatar(
            radius: 34,
            backgroundColor: _colorOf(staff, s),
            child: Text(
              _initials(s.name),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 28,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            s.name,
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: Color(0xFF1B2B41),
            ),
          ),
          const SizedBox(height: 4),
          Text('Nhập mã PIN', style: TextStyle(color: Colors.grey.shade600)),
          const SizedBox(height: 16),
          AnimatedBuilder(
            animation: _shake,
            builder: (context, child) {
              final t = _shake.value;
              final dx = t == 0 || t == 1
                  ? 0.0
                  : 10 * (1 - t) * (((t * 8).floor().isEven) ? 1 : -1);
              return Transform.translate(offset: Offset(dx, 0), child: child);
            },
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < (_pin.length > 4 ? 6 : 4); i++)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 120),
                    margin: const EdgeInsets.symmetric(horizontal: 8),
                    width: 16,
                    height: 16,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: i < _pin.length
                          ? (_error != null ? Colors.red : _bgBottom)
                          : Colors.transparent,
                      border: Border.all(
                        color: _error != null
                            ? Colors.red
                            : const Color(0xFF90A4BE),
                        width: 2,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          SizedBox(
            height: 28,
            child: Center(
              child: Text(
                _error ?? '',
                style: const TextStyle(
                  color: Colors.red,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          _keypad(),
        ],
      ),
    );
  }

  Widget _keypad() {
    Widget key(Widget child, VoidCallback? onTap, {Color? color}) => Padding(
      padding: const EdgeInsets.all(6),
      child: Material(
        color: color ?? const Color(0xFFF0F4FA),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(width: 70, height: 70, child: Center(child: child)),
        ),
      ),
    );
    Widget digit(String d) => key(
      Text(
        d,
        style: const TextStyle(
          fontSize: 28,
          fontWeight: FontWeight.w600,
          color: Color(0xFF1B2B41),
        ),
      ),
      () => _press(d),
    );
    return Column(
      children: [
        for (final row in const [
          ['1', '2', '3'],
          ['4', '5', '6'],
          ['7', '8', '9'],
        ])
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [for (final d in row) digit(d)],
          ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            key(
              const Icon(Icons.backspace_outlined, color: Color(0xFF6B7A90)),
              _pin.isEmpty
                  ? null
                  : () => setState(() {
                      _pin = _pin.substring(0, _pin.length - 1);
                      _error = null;
                    }),
              color: Colors.transparent,
            ),
            digit('0'),
            key(
              _busy
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.arrow_forward, color: Colors.white),
              _pin.length >= 4 ? () => _tryLogin(explicit: true) : null,
              color: _pin.length >= 4 ? _bgBottom : const Color(0xFFB8C6DA),
            ),
          ],
        ),
      ],
    );
  }
}
