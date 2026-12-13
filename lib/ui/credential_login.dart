import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth/auth_service.dart';
import '../sync/sync_service.dart';

/// Đăng nhập bằng Tên đăng nhập + Mật khẩu (mỗi người một tài khoản do Admin tạo).
/// Admin đăng nhập bằng email của quán. Trả về null nếu vào được, hoặc câu báo lỗi.
Future<String?> signInWithCredentials(
  AuthService auth,
  SyncService sync,
  String id,
  String password,
) async {
  final user = id.trim();
  if (user.contains('@')) {
    // Admin: email tài khoản quán.
    final msg = await sync.connect(user, password, '');
    if (sync.connected &&
        sync.accountEmail?.toLowerCase() == user.toLowerCase() &&
        await auth.loginAdminByAccount()) {
      return null;
    }
    return msg ?? 'Không vào được tài khoản Admin';
  }
  if (!AuthService.isValidUsername(user)) {
    return 'Sai tên đăng nhập hoặc mật khẩu';
  }
  // Máy đã có dữ liệu quán: kiểm tra ngay trên máy (không cần mạng).
  if (await auth.loginWithPassword(user, password)) {
    // Máy nhân viên: gắn máy với người vừa đăng nhập (khi có mạng).
    // Máy đã vào quán mà mất phiếu đăng nhập (vd. 1.27.2 đổi tên app): gắn lại luôn.
    if (sync.isStaffDevice || (sync.configured && !sync.connected)) {
      sync.staffLogin(user, password).ignore();
    }
    return null;
  }
  // Có người này trên máy mà sai mật khẩu: chỉ hỏi lại server khi máy đã vào quán
  // (có thể Admin vừa đổi mật khẩu ở máy khác).
  final known = await auth.db.staffByUsername(user) != null;
  if (!sync.configured || (known && !sync.connected)) {
    return 'Sai tên đăng nhập hoặc mật khẩu';
  }
  String? err;
  if (sync.connected && !sync.isStaffDevice) {
    // Máy của Admin: tải dữ liệu mới (có thể Admin vừa tạo tài khoản ở máy khác).
    await sync.syncNow();
  } else {
    err = await sync.staffLogin(user, password);
  }
  if (await auth.loginWithPassword(user, password)) return null;
  return err ?? 'Sai tên đăng nhập hoặc mật khẩu';
}

class CredentialLoginForm extends StatefulWidget {
  const CredentialLoginForm({super.key, this.onDone});

  /// Gọi khi đăng nhập thành công.
  final VoidCallback? onDone;

  @override
  State<CredentialLoginForm> createState() => _CredentialLoginFormState();
}

class _CredentialLoginFormState extends State<CredentialLoginForm> {
  final _form = GlobalKey<FormState>();
  final _user = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _showPw = false;
  String? _error;
  String? _info;

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    final auth = context.read<AuthService>();
    final sync = context.read<SyncService>();
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    final err = await signInWithCredentials(
      auth,
      sync,
      _user.text,
      _password.text,
    );
    if (!mounted) return;
    if (err == null) {
      widget.onDone?.call();
      return;
    }
    setState(() {
      _busy = false;
      _error = err.startsWith('CONFIRM:') ? err.substring(8) : err;
    });
  }

  Future<void> _forgot() async {
    final u = _user.text.trim();
    if (!u.contains('@')) {
      setState(
        () => _info =
            'Quên mật khẩu: nhờ Admin đặt lại trong mục Nhân viên. '
            'Admin quên mật khẩu thì nhập email rồi bấm lại nút này.',
      );
      return;
    }
    final err = await context.read<SyncService>().resetPassword(u);
    if (mounted) {
      setState(
        () => err == null
            ? _info = 'Đã gửi email đặt lại mật khẩu tới $u'
            : _error = err,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Đăng nhập',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: Color(0xFF1E2A44),
            ),
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _user,
            autocorrect: false,
            enableSuggestions: false,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: 'Tên đăng nhập',
              prefixIcon: Icon(Icons.person_outline),
            ),
            validator: (v) =>
                (v ?? '').trim().isEmpty ? 'Nhập tên đăng nhập' : null,
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _password,
            obscureText: !_showPw,
            textInputAction: TextInputAction.done,
            onFieldSubmitted: (_) => _busy ? null : _submit(),
            decoration: InputDecoration(
              labelText: 'Mật khẩu',
              prefixIcon: const Icon(Icons.lock_outline),
              suffixIcon: IconButton(
                icon: Icon(_showPw ? Icons.visibility_off : Icons.visibility),
                onPressed: () => setState(() => _showPw = !_showPw),
              ),
            ),
            validator: (v) => (v ?? '').isEmpty ? 'Nhập mật khẩu' : null,
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                _error!,
                style: const TextStyle(color: Color(0xFFE53935)),
              ),
            ),
          if (_info != null)
            Container(
              margin: const EdgeInsets.only(top: 12),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFE9EEF8),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(_info!),
            ),
          const SizedBox(height: 16),
          SizedBox(
            height: 48,
            child: FilledButton(
              onPressed: _busy ? null : _submit,
              child: Text(_busy ? 'Đang đăng nhập...' : 'Đăng nhập'),
            ),
          ),
          TextButton(onPressed: _forgot, child: const Text('Quên mật khẩu?')),
        ],
      ),
    );
  }
}
