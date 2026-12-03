import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth/auth_service.dart';
import '../data/database.dart';

/// Chọn tên mình rồi nhập PIN. Hợp với máy tính tiền dùng chung.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  StaffData? _selected;
  final _pin = TextEditingController();
  String? _error;
  late final Future<List<StaffData>> _staff = context
      .read<AppDatabase>()
      .activeStaff();

  Future<void> _login() async {
    final ok = await context.read<AuthService>().login(
      _selected!.id,
      _pin.text,
    );
    if (!ok && mounted) {
      setState(() => _error = 'Sai mã PIN');
      _pin.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Đăng nhập')),
      body: FutureBuilder<List<StaffData>>(
        future: _staff,
        builder: (context, snap) {
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          if (_selected == null) {
            return GridView.extent(
              maxCrossAxisExtent: 180,
              padding: const EdgeInsets.all(16),
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              children: [
                for (final s in snap.data!)
                  Card(
                    child: InkWell(
                      onTap: () => setState(() => _selected = s),
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              s.role == 'owner' ? Icons.store : Icons.person,
                              size: 40,
                            ),
                            const SizedBox(height: 8),
                            Text(s.name, textAlign: TextAlign.center),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            );
          }
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 320),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _selected!.name,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _pin,
                    autofocus: true,
                    obscureText: true,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: 'Mã PIN',
                      errorText: _error,
                    ),
                    onSubmitted: (_) => _login(),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      TextButton(
                        onPressed: () => setState(() {
                          _selected = null;
                          _error = null;
                          _pin.clear();
                        }),
                        child: const Text('Đổi người'),
                      ),
                      FilledButton(onPressed: _login, child: const Text('Vào')),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
