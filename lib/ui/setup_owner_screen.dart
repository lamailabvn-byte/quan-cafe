import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth/auth_service.dart';

/// Lần đầu mở app: tạo tài khoản chủ quán.
class SetupOwnerScreen extends StatefulWidget {
  const SetupOwnerScreen({super.key});

  @override
  State<SetupOwnerScreen> createState() => _SetupOwnerScreenState();
}

class _SetupOwnerScreenState extends State<SetupOwnerScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _pin = TextEditingController();
  final _pin2 = TextEditingController();
  bool _saving = false;

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    final auth = context.read<AuthService>();
    final owner = await auth.createStaff(
      name: _name.text,
      pin: _pin.text,
      role: Role.admin,
    );
    // Máy tạo tài khoản chủ quán là máy của quán: cho phép nhân viên chấm công tại đây.
    await auth.db.setSetting('attendance_device', '1');
    await auth.login(owner.id, _pin.text);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: Form(
            key: _form,
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.all(24),
              children: [
                Text(
                  'Chào mừng! Tạo tài khoản Admin (quản trị viên)',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 24),
                TextFormField(
                  controller: _name,
                  decoration: const InputDecoration(labelText: 'Tên Admin'),
                  validator: (v) =>
                      (v == null || v.trim().isEmpty) ? 'Nhập tên' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _pin,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Mã PIN (4-6 số)',
                  ),
                  validator: (v) => AuthService.isValidPin(v ?? '')
                      ? null
                      : 'PIN phải gồm 4 đến 6 chữ số',
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _pin2,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Nhập lại PIN'),
                  validator: (v) => v == _pin.text ? null : 'PIN không khớp',
                ),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: _saving ? null : _submit,
                  child: const Text('Bắt đầu'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
