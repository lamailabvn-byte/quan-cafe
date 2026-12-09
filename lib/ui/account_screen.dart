import '../config.dart';

import 'package:flutter/material.dart';

import 'credential_login.dart';
import 'logo.dart';
import 'theme.dart';

/// Máy chưa vào quán: đăng nhập bằng Tên đăng nhập + Mật khẩu (Admin tạo cho từng người),
/// hoặc email của Admin. Dữ liệu quán được tải về máy.
class AccountScreen extends StatelessWidget {
  const AccountScreen({super.key, this.allowSkip = true});

  /// false khi mở từ trong app (có nút quay lại).
  final bool allowSkip;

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
                  if (!allowSkip)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: IconButton(
                        icon: const Icon(Icons.arrow_back, color: Colors.white),
                        onPressed: () => Navigator.maybePop(context),
                      ),
                    ),
                  const AppLogo(size: 120),
                  const SizedBox(height: 8),
                  const Text(
                    appName,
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
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          CredentialLoginForm(
                            onDone: () {
                              if (Navigator.canPop(context)) {
                                Navigator.of(context)
                                    .popUntil((r) => r.isFirst);
                              }
                            },
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Tên đăng nhập và mật khẩu do Admin cấp. '
                            'Admin đăng nhập bằng email của quán.',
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
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
