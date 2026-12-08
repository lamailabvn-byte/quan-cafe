import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth/auth_service.dart';
import '../sync/sync_service.dart';
import 'theme.dart';

/// Màn hình đầu tiên: đăng nhập tài khoản quán (do Admin cấp) để dữ liệu được lưu lên mạng
/// (đổi máy, cài lại app vẫn còn dữ liệu).
class AccountScreen extends StatefulWidget {
  const AccountScreen({super.key, this.allowSkip = true});
  final bool allowSkip;

  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends State<AccountScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _showPw = false;
  String? _error;
  String? _info;

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    final sync = context.read<SyncService>();
    final auth = context.read<AuthService>();
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    final msg = await sync.connect(_email.text, _password.text, '');
    if (!mounted) return;
    // Đã vào được tài khoản quán: vào thẳng với quyền Admin, không hỏi PIN nữa.
    if (sync.connected && await auth.loginAdminByAccount()) {
      if (mounted && Navigator.canPop(context)) {
        Navigator.of(context).popUntil((r) => r.isFirst);
      }
      return;
    }
    if (!mounted) return;
    if (msg == null && !widget.allowSkip && Navigator.canPop(context)) {
      Navigator.pop(context);
      return;
    }
    setState(() {
      _busy = false;
      _error = msg?.startsWith('CONFIRM:') == true ? msg!.substring(8) : msg;
    });
  }

  Future<void> _forgot() async {
    if (!_email.text.contains('@')) {
      setState(() => _error = 'Nhập email trước rồi bấm Quên mật khẩu');
      return;
    }
    final err = await context.read<SyncService>().resetPassword(_email.text);
    if (mounted) {
      setState(
        () => err == null
            ? _info = 'Đã gửi email đặt lại mật khẩu tới ${_email.text.trim()}'
            : _error = err,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(gradient: AppColors.headerGradient),
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                children: [
                  if (!widget.allowSkip)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: IconButton(
                        icon: const Icon(Icons.arrow_back, color: Colors.white),
                        onPressed: () => Navigator.maybePop(context),
                      ),
                    ),
                  const Icon(Icons.local_cafe, size: 64, color: Colors.white),
                  const SizedBox(height: 8),
                  const Text(
                    'Quán Cafe',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 28,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const Text(
                    'Quản lý bán hàng, kho, nhân viên',
                    style: TextStyle(color: Colors.white70),
                  ),
                  const SizedBox(height: 20),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Form(
                        key: _form,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Text(
                              'Đăng nhập tài khoản quán',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 16),
                            TextFormField(
                              controller: _email,
                              keyboardType: TextInputType.emailAddress,
                              decoration: const InputDecoration(
                                labelText: 'Email',
                                prefixIcon: Icon(Icons.email_outlined),
                              ),
                              validator: (v) =>
                                  RegExp(r'^\S+@\S+\.\S+$')
                                      .hasMatch((v ?? '').trim())
                                  ? null
                                  : 'Email không hợp lệ',
                            ),
                            const SizedBox(height: 12),
                            TextFormField(
                              controller: _password,
                              obscureText: !_showPw,
                              decoration: InputDecoration(
                                labelText: 'Mật khẩu',
                                prefixIcon: const Icon(Icons.lock_outline),
                                suffixIcon: IconButton(
                                  icon: Icon(
                                    _showPw
                                        ? Icons.visibility_off
                                        : Icons.visibility,
                                  ),
                                  onPressed: () =>
                                      setState(() => _showPw = !_showPw),
                                ),
                              ),
                              validator: (v) => (v ?? '').length < 6
                                  ? 'Mật khẩu ít nhất 6 ký tự'
                                  : null,
                            ),
                            if (_error != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 12),
                                child: Text(
                                  _error!,
                                  style: const TextStyle(
                                    color: AppColors.danger,
                                  ),
                                ),
                              ),
                            if (_info != null)
                              Container(
                                margin: const EdgeInsets.only(top: 12),
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: AppColors.tableFree,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(_info!),
                              ),
                            const SizedBox(height: 16),
                            FilledButton(
                              onPressed: _busy ? null : _submit,
                              child: Text(
                                _busy ? 'Đang xử lý...' : 'Đăng nhập',
                              ),
                            ),
                            TextButton(
                              onPressed: _forgot,
                              child: const Text('Quên mật khẩu?'),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Tài khoản quán do Admin cấp. Đăng nhập xong vào thẳng quyền Admin; '
                              'nhân viên, chủ quán dùng tên + mã PIN Admin tạo trong mục Nhân viên.',
                              style: TextStyle(
                                fontSize: 12,
                                color: Colors.grey.shade700,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
