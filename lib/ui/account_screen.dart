import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth/auth_service.dart';
import '../sync/sync_service.dart';
import 'theme.dart';

/// Màn hình đầu tiên: đăng ký / đăng nhập tài khoản quán để dữ liệu được lưu lên mạng
/// (đổi máy, cài lại app vẫn còn dữ liệu).
class AccountScreen extends StatefulWidget {
  const AccountScreen({super.key, this.allowSkip = true});
  final bool allowSkip;

  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends State<AccountScreen> {
  bool _register = false;
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _password2 = TextEditingController();
  final _shop = TextEditingController();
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
    final msg = _register
        ? await sync.signUp(_email.text, _password.text, _shop.text)
        : await sync.connect(_email.text, _password.text, _shop.text);
    if (!mounted) return;
    // Đã vào được tài khoản quán: vào thẳng với quyền chủ quán, không hỏi PIN nữa.
    if (sync.connected && await auth.loginOwnerByAccount()) {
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
      if (msg != null && msg.startsWith('CONFIRM:')) {
        _info = msg.substring(8);
        _register = false;
      } else {
        _error = msg;
      }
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
                            SegmentedButton<bool>(
                              showSelectedIcon: false,
                              segments: const [
                                ButtonSegment(
                                  value: false,
                                  label: Text('Đăng nhập'),
                                ),
                                ButtonSegment(
                                  value: true,
                                  label: Text('Đăng ký mới'),
                                ),
                              ],
                              selected: {_register},
                              onSelectionChanged: (s) => setState(() {
                                _register = s.first;
                                _error = null;
                              }),
                            ),
                            const SizedBox(height: 16),
                            if (_register) ...[
                              TextFormField(
                                controller: _shop,
                                decoration: const InputDecoration(
                                  labelText: 'Tên quán',
                                  prefixIcon: Icon(Icons.storefront),
                                ),
                                validator: (v) => (v ?? '').trim().isEmpty
                                    ? 'Nhập tên quán'
                                    : null,
                              ),
                              const SizedBox(height: 12),
                            ],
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
                            if (_register) ...[
                              const SizedBox(height: 12),
                              TextFormField(
                                controller: _password2,
                                obscureText: !_showPw,
                                decoration: const InputDecoration(
                                  labelText: 'Nhập lại mật khẩu',
                                  prefixIcon: Icon(Icons.lock_outline),
                                ),
                                validator: (v) => v == _password.text
                                    ? null
                                    : 'Mật khẩu không khớp',
                              ),
                            ],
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
                                _busy
                                    ? 'Đang xử lý...'
                                    : _register
                                    ? 'Tạo tài khoản'
                                    : 'Đăng nhập',
                              ),
                            ),
                            if (!_register)
                              TextButton(
                                onPressed: _forgot,
                                child: const Text('Quên mật khẩu?'),
                              ),
                            const SizedBox(height: 4),
                            Text(
                              _register
                                  ? 'Mỗi quán một tài khoản. Các máy khác của quán đăng nhập cùng tài khoản để dùng chung dữ liệu.'
                                  : 'Đăng nhập để lấy lại dữ liệu quán khi cài lại app hoặc dùng máy mới.',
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
                  if (widget.allowSkip)
                    TextButton(
                      onPressed: () =>
                          context.read<SyncService>().setOfflineMode(true),
                      child: const Text(
                        'Dùng thử không cần tài khoản (dữ liệu chỉ lưu trên máy này)',
                        style: TextStyle(color: Colors.white),
                        textAlign: TextAlign.center,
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
