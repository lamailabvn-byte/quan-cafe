import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth/auth_service.dart';

/// Tự đổi mật khẩu. [forced]: còn dùng mật khẩu mặc định 123456 nên phải đổi
/// mới được vào app (chỉ có nút Đăng xuất, không quay lại được).
class ChangePasswordScreen extends StatefulWidget {
  const ChangePasswordScreen({super.key, this.forced = false});
  final bool forced;

  @override
  State<ChangePasswordScreen> createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends State<ChangePasswordScreen> {
  final _form = GlobalKey<FormState>();
  final _old = TextEditingController();
  final _new = TextEditingController();
  final _again = TextEditingController();
  bool _show = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.forced) _old.text = AuthService.defaultPassword;
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final auth = context.read<AuthService>();
    final nav = Navigator.of(context);
    final m = ScaffoldMessenger.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    final err = await auth.changePassword(_old.text, _new.text);
    if (!mounted) return;
    if (err != null) {
      setState(() {
        _busy = false;
        _error = err;
      });
      return;
    }
    m.showSnackBar(const SnackBar(content: Text('Đã đổi mật khẩu')));
    if (!widget.forced) nav.pop();
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthService>();
    InputDecoration deco(String label) => InputDecoration(
      labelText: label,
      suffixIcon: IconButton(
        icon: Icon(_show ? Icons.visibility_off : Icons.visibility),
        onPressed: () => setState(() => _show = !_show),
      ),
    );
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: !widget.forced,
        title: const Text('Đổi mật khẩu'),
        actions: [
          if (widget.forced)
            TextButton.icon(
              onPressed: auth.logout,
              icon: const Icon(Icons.logout, color: Colors.white),
              label: const Text(
                'Đăng xuất',
                style: TextStyle(color: Colors.white),
              ),
            ),
        ],
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Form(
              key: _form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    auth.current?.name ?? '',
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  if (widget.forced) ...[
                    const SizedBox(height: 8),
                    const Text(
                      'Bạn đang dùng mật khẩu mặc định 123456. '
                      'Hãy đặt mật khẩu mới (ít nhất 6 ký tự) để tiếp tục.',
                      style: TextStyle(
                        color: Color(0xFFD84315),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  if (!widget.forced)
                    TextFormField(
                      controller: _old,
                      obscureText: !_show,
                      decoration: deco('Mật khẩu cũ'),
                      validator: (v) =>
                          (v ?? '').isEmpty ? 'Nhập mật khẩu cũ' : null,
                    ),
                  TextFormField(
                    controller: _new,
                    obscureText: !_show,
                    autofocus: widget.forced,
                    decoration: deco('Mật khẩu mới (ít nhất 6 ký tự)'),
                    validator: (v) => AuthService.isValidPassword(v ?? '')
                        ? null
                        : 'Mật khẩu ít nhất 6 ký tự',
                  ),
                  TextFormField(
                    controller: _again,
                    obscureText: !_show,
                    decoration: deco('Nhập lại mật khẩu mới'),
                    validator: (v) =>
                        v == _new.text ? null : 'Hai lần nhập không giống nhau',
                    onFieldSubmitted: (_) => _save(),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 10),
                    Text(_error!, style: const TextStyle(color: Colors.red)),
                  ],
                  const SizedBox(height: 18),
                  FilledButton(
                    onPressed: _busy ? null : _save,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(_busy ? 'Đang lưu...' : 'Lưu mật khẩu mới'),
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
