import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../auth/auth_service.dart';
import '../data/database.dart';
import '../printing/money.dart';

/// Quản lý nhân viên (chỉ chủ quán).
class StaffScreen extends StatelessWidget {
  const StaffScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final db = context.read<AppDatabase>();
    return Scaffold(
      appBar: AppBar(title: const Text('Nhân viên')),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.person_add),
        label: const Text('Thêm nhân viên'),
        onPressed: () => _showStaffDialog(context),
      ),
      body: StreamBuilder<List<StaffData>>(
        stream: db.watchAllStaff(),
        builder: (context, snap) => ListView(
          padding: const EdgeInsets.only(bottom: 96),
          children: [
            for (final s in snap.data ?? <StaffData>[])
              ListTile(
                leading: CircleAvatar(
                  child: Icon(s.role == 'owner' ? Icons.store : Icons.person),
                ),
                title: Text(
                  s.name,
                  style: TextStyle(color: s.active ? null : Colors.grey),
                ),
                subtitle: Text(
                  [
                    s.role == 'owner' ? 'Chủ quán' : 'Nhân viên',
                    if (s.hourlyRate > 0) '${formatMoney(s.hourlyRate)}đ/giờ',
                    if (s.phone != null && s.phone!.isNotEmpty) s.phone!,
                    if (!s.active) 'đã nghỉ',
                  ].join(' · '),
                ),
                trailing: const Icon(Icons.edit),
                onTap: () => _showStaffDialog(context, staff: s),
              ),
          ],
        ),
      ),
    );
  }
}

Future<void> _showStaffDialog(BuildContext context, {StaffData? staff}) {
  final db = context.read<AppDatabase>();
  final auth = context.read<AuthService>();
  final form = GlobalKey<FormState>();
  final name = TextEditingController(text: staff?.name);
  final phone = TextEditingController(text: staff?.phone);
  final rate = TextEditingController(
    text: staff == null || staff.hourlyRate == 0
        ? ''
        : staff.hourlyRate.toString(),
  );
  final pin = TextEditingController();
  var role = staff?.role ?? 'staff';
  var active = staff?.active ?? true;
  String? error;

  return showDialog(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        title: Text(staff == null ? 'Thêm nhân viên' : 'Sửa nhân viên'),
        content: SizedBox(
          width: 400,
          child: Form(
            key: form,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    controller: name,
                    decoration: const InputDecoration(labelText: 'Họ tên'),
                    validator: (v) =>
                        (v ?? '').trim().isEmpty ? 'Nhập tên' : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: phone,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                      labelText: 'Số điện thoại',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: rate,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(
                      labelText: 'Lương theo giờ (đ)',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: pin,
                    obscureText: true,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: staff == null ? 'Mã PIN (4-6 số)' : 'PIN mới',
                      hintText: staff == null
                          ? null
                          : 'Để trống nếu giữ nguyên',
                    ),
                    validator: (v) {
                      if (staff != null && (v ?? '').isEmpty) return null;
                      return AuthService.isValidPin(v ?? '')
                          ? null
                          : 'PIN phải gồm 4 đến 6 chữ số';
                    },
                  ),
                  const SizedBox(height: 12),
                  SegmentedButton<String>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: 'staff', label: Text('Nhân viên')),
                      ButtonSegment(value: 'owner', label: Text('Chủ quán')),
                    ],
                    selected: {role},
                    onSelectionChanged: (s) => setState(() => role = s.first),
                  ),
                  if (staff != null)
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Đang làm việc'),
                      value: active,
                      onChanged: (v) => setState(() => active = v),
                    ),
                  if (error != null)
                    Text(error!, style: const TextStyle(color: Colors.red)),
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () async {
              if (!form.currentState!.validate()) return;
              final r = int.tryParse(rate.text) ?? 0;
              if (staff == null) {
                await auth.createStaff(
                  name: name.text,
                  pin: pin.text,
                  role: role == 'owner' ? Role.owner : Role.staff,
                  phone: phone.text.trim().isEmpty ? null : phone.text.trim(),
                  hourlyRate: r,
                );
              } else {
                final err = await db.updateStaff(
                  staff.id,
                  name: name.text,
                  phone: phone.text.trim().isEmpty ? null : phone.text.trim(),
                  role: role,
                  hourlyRate: r,
                  active: active,
                  newPinHash: pin.text.isEmpty
                      ? null
                      : AuthService.hashPin(staff.id, pin.text),
                );
                if (err != null) {
                  setState(() => error = err);
                  return;
                }
              }
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Lưu'),
          ),
        ],
      ),
    ),
  );
}
