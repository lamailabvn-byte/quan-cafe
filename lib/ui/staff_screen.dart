import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../auth/auth_service.dart';
import '../data/database.dart';
import '../printing/money.dart';
import '../sync/sync_service.dart';
import 'attendance_screen.dart' show MonthlyHoursView, staffHoursLine;

/// Quản trị nhân sự: Admin tạo tài khoản (tên + mã PIN) cho chủ quán và nhân viên,
/// phân quyền từng người, cho nghỉ / đi làm lại, xem giờ công.
class StaffScreen extends StatelessWidget {
  const StaffScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final db = context.read<AppDatabase>();
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Nhân sự'),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Tài khoản & quyền'),
              Tab(text: 'Giờ công tháng'),
            ],
          ),
        ),
        floatingActionButton: FloatingActionButton.extended(
          icon: const Icon(Icons.person_add),
          label: const Text('Tạo tài khoản'),
          onPressed: () => showStaffDialog(context),
        ),
        body: TabBarView(
          children: [
            StreamBuilder<List<StaffData>>(
              stream: db.watchAllStaff(),
              builder: (context, snap) =>
                  _StaffList(staff: snap.data ?? const []),
            ),
            const MonthlyHoursView(),
          ],
        ),
      ),
    );
  }
}

const _roleColors = {
  'admin': Color(0xFFC62828),
  'owner': Color(0xFFF9A825),
  'staff': Color(0xFF163A96),
  'pos': Color(0xFF2E7D32),
};

String _initials(String name) {
  final parts = name.trim().split(RegExp(r'\s+'));
  if (parts.isEmpty || parts.first.isEmpty) return '?';
  return parts.last.characters.first.toUpperCase();
}

class _StaffList extends StatelessWidget {
  const _StaffList({required this.staff});
  final List<StaffData> staff;

  @override
  Widget build(BuildContext context) {
    final working = staff.where((s) => s.active).toList();
    final groups = <(String, List<StaffData>)>[
      ('Quản trị viên', working.where((s) => s.role == 'admin').toList()),
      ('Chủ quán', working.where((s) => s.role == 'owner').toList()),
      ('Nhân viên', working.where((s) => s.role == 'staff').toList()),
      ('Máy bán hàng', working.where((s) => s.role == 'pos').toList()),
      ('Đã nghỉ', staff.where((s) => !s.active).toList()),
    ];
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
      children: [
        Row(
          children: [
            _Stat('Đang làm', '${working.length}', const Color(0xFF2E7D32)),
            _Stat('Chủ quán', '${groups[1].$2.length}', _roleColors['owner']!),
            _Stat('Nhân viên', '${groups[2].$2.length}', _roleColors['staff']!),
            _Stat('Đã nghỉ', '${groups[4].$2.length}', Colors.grey),
          ],
        ),
        for (final (title, list) in groups)
          if (list.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 16, 4, 6),
              child: Text(
                title.toUpperCase(),
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 12,
                  letterSpacing: 0.8,
                  color: Colors.grey.shade700,
                ),
              ),
            ),
            for (final s in list) _StaffCard(s),
          ],
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value, this.color);
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Card(
      margin: const EdgeInsets.symmetric(horizontal: 3),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        child: Column(
          children: [
            Text(
              value,
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: color,
              ),
            ),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12),
            ),
          ],
        ),
      ),
    ),
  );
}

class _StaffCard extends StatelessWidget {
  const _StaffCard(this.s);
  final StaffData s;

  @override
  Widget build(BuildContext context) {
    final color = s.active ? _roleColors[s.role]! : Colors.grey;
    final custom = s.role != 'admin' && (s.permissions ?? '').isNotEmpty;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        leading: CircleAvatar(
          backgroundColor: color,
          foregroundColor: Colors.white,
          child: s.role == 'admin'
              ? const Icon(Icons.shield)
              : Text(
                  _initials(s.name),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
        ),
        title: Text(
          s.name,
          style: TextStyle(
            fontWeight: FontWeight.w700,
            color: s.active ? null : Colors.grey,
          ),
        ),
        subtitle: Text(
          [
            roleLabel(s.role),
            if ((s.username ?? '').isNotEmpty) '@${s.username}',
            if (s.payMode == 'shift')
              s.shiftRate > 0 ? '${formatMoney(s.shiftRate)}đ/ca' : 'theo ca'
            else if (s.hourlyRate > 0)
              '${formatMoney(s.hourlyRate)}đ/giờ',
            if (s.phone != null && s.phone!.isNotEmpty) s.phone!,
            if (custom) 'quyền riêng',
          ].join(' · '),
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => StaffDetailScreen(staffId: s.id)),
        ),
      ),
    );
  }
}

/// Hồ sơ một người: thông tin, giờ công tháng này, quyền, các thao tác quản lý.
class StaffDetailScreen extends StatelessWidget {
  const StaffDetailScreen({super.key, required this.staffId});
  final String staffId;

  @override
  Widget build(BuildContext context) {
    final db = context.read<AppDatabase>();
    final me = context.watch<AuthService>();
    return StreamBuilder<List<StaffData>>(
      stream: db.watchAllStaff(),
      builder: (context, snap) {
        final s = (snap.data ?? const <StaffData>[])
            .where((e) => e.id == staffId)
            .firstOrNull;
        if (s == null) {
          return Scaffold(
            appBar: AppBar(),
            body: const Center(child: CircularProgressIndicator()),
          );
        }
        final canEdit = _canEdit(me, s);
        final perms = AuthService.permissionsOf(s);
        final color = s.active ? _roleColors[s.role]! : Colors.grey;
        return Scaffold(
          appBar: AppBar(title: Text(s.name)),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 32,
                    backgroundColor: color,
                    foregroundColor: Colors.white,
                    child: s.role == 'admin'
                        ? const Icon(Icons.shield, size: 30)
                        : Text(
                            _initials(s.name),
                            style: const TextStyle(
                              fontSize: 26,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          s.name,
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          s.active ? roleLabel(s.role) : 'Đã nghỉ',
                          style: TextStyle(
                            color: color,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Card(
                child: Column(
                  children: [
                    ListTile(
                      leading: const Icon(Icons.account_circle_outlined),
                      title: Text(
                        s.role == 'admin'
                            ? 'Đăng nhập bằng email tài khoản quán'
                            : (s.username ?? '').isEmpty
                            ? 'Chưa có tên đăng nhập'
                            : s.username!,
                        style: TextStyle(
                          color: s.role != 'admin' && (s.username ?? '').isEmpty
                              ? Colors.red.shade700
                              : null,
                        ),
                      ),
                      subtitle: const Text('Tên đăng nhập'),
                    ),
                    ListTile(
                      leading: const Icon(Icons.phone),
                      title: Text(
                        (s.phone ?? '').isEmpty ? 'Chưa có số' : s.phone!,
                      ),
                      subtitle: const Text('Số điện thoại'),
                    ),
                    ListTile(
                      leading: const Icon(Icons.payments_outlined),
                      title: Text(
                        s.payMode == 'shift'
                            ? '${formatMoney(s.shiftRate)}đ/ca'
                                  '${s.hourlyRate > 0 ? ' · ngoài ca ${formatMoney(s.hourlyRate)}đ/giờ' : ''}'
                            : s.hourlyRate > 0
                            ? '${formatMoney(s.hourlyRate)}đ/giờ'
                            : 'Chưa đặt',
                      ),
                      subtitle: Text(
                        s.payMode == 'shift'
                            ? 'Lương theo ca'
                            : 'Lương theo giờ',
                      ),
                    ),
                    _MonthHours(staff: s),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                        child: Text(
                          s.role == 'admin'
                              ? 'Quyền: Admin có tất cả quyền'
                              : (s.permissions ?? '').isEmpty
                              ? 'Quyền (mặc định theo vai trò)'
                              : 'Quyền (Admin chọn riêng)',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      for (final p in Permission.values)
                        ListTile(
                          dense: true,
                          visualDensity: VisualDensity.compact,
                          leading: Icon(
                            perms.contains(p)
                                ? Icons.check_circle
                                : Icons.block,
                            color: perms.contains(p)
                                ? const Color(0xFF2E7D32)
                                : Colors.grey,
                          ),
                          title: Text(
                            p.label,
                            style: TextStyle(
                              color: perms.contains(p) ? null : Colors.grey,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              if (canEdit) ...[
                FilledButton.icon(
                  icon: const Icon(Icons.edit),
                  label: const Text('Sửa thông tin & phân quyền'),
                  onPressed: () => showStaffDialog(context, staff: s),
                ),
                const SizedBox(height: 8),
                if (s.role != 'admin' && (s.username ?? '').isNotEmpty) ...[
                  OutlinedButton.icon(
                    icon: const Icon(Icons.password),
                    label: const Text('Đặt lại mật khẩu'),
                    onPressed: () => _resetPin(context, s, password: true),
                  ),
                  const SizedBox(height: 8),
                ],
                OutlinedButton.icon(
                  icon: const Icon(Icons.pin),
                  label: const Text('Đặt lại mã PIN (đổi người nhanh)'),
                  onPressed: () => _resetPin(context, s),
                ),
                if (s.role != 'admin') ...[
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: s.active
                          ? Colors.red.shade700
                          : const Color(0xFF2E7D32),
                    ),
                    icon: Icon(s.active ? Icons.person_off : Icons.person),
                    label: Text(
                      s.active ? 'Cho nghỉ (khóa tài khoản)' : 'Cho đi làm lại',
                    ),
                    onPressed: () => _toggleActive(context, s),
                  ),
                ],
              ] else
                Text(
                  'Chỉ Admin mới sửa được tài khoản này.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.grey.shade700),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Admin sửa được mọi người. Người khác có quyền Quản lý nhân sự chỉ sửa được nhân viên.
bool _canEdit(AuthService me, StaffData s) {
  if (me.isAdmin) return true;
  if (!me.can(Permission.manageStaff)) return false;
  return s.role == 'staff' || s.role == 'pos';
}

class _MonthHours extends StatelessWidget {
  const _MonthHours({required this.staff});
  final StaffData staff;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final from = DateTime(now.year, now.month);
    final to = DateTime(now.year, now.month + 1);
    return FutureBuilder<List<StaffHours>>(
      future: context.read<AppDatabase>().staffHours(from, to),
      builder: (context, snap) {
        final h = (snap.data ?? const <StaffHours>[])
            .where((e) => e.staff.id == staff.id)
            .firstOrNull;
        return ListTile(
          leading: const Icon(Icons.schedule),
          title: Text(
            h == null
                ? 'Chưa có giờ công'
                : '${staffHoursLine(h)}'
                      '${h.pay > 0 ? '\nLương tạm tính ~${formatMoney(h.pay)}đ' : ''}',
          ),
          subtitle: Text('Giờ công tháng ${now.month}/${now.year}'),
        );
      },
    );
  }
}

Future<void> _resetPin(
  BuildContext context,
  StaffData s, {
  bool password = false,
}) async {
  final db = context.read<AppDatabase>();
  final pin = TextEditingController();
  final form = GlobalKey<FormState>();
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('${password ? 'Mật khẩu' : 'Mã PIN'} mới cho ${s.name}'),
      content: Form(
        key: form,
        child: TextFormField(
          controller: pin,
          autofocus: true,
          obscureText: !password,
          keyboardType: password ? TextInputType.text : TextInputType.number,
          inputFormatters: password
              ? null
              : [FilteringTextInputFormatter.digitsOnly],
          decoration: InputDecoration(
            labelText: password
                ? 'Mật khẩu (ít nhất 6 ký tự)'
                : 'Mã PIN (4-6 số)',
          ),
          validator: (v) => password
              ? (AuthService.isValidPassword(v ?? '')
                    ? null
                    : 'Mật khẩu ít nhất 6 ký tự')
              : (AuthService.isValidPin(v ?? '')
                    ? null
                    : 'PIN phải gồm 4 đến 6 chữ số'),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Hủy'),
        ),
        FilledButton(
          onPressed: () {
            if (form.currentState!.validate()) Navigator.pop(ctx, true);
          },
          child: const Text('Lưu'),
        ),
      ],
    ),
  );
  if (ok != true) return;
  await db.updateStaff(
    s.id,
    name: s.name,
    phone: s.phone,
    role: s.role,
    hourlyRate: s.hourlyRate,
    active: s.active,
    newPinHash: AuthService.hashPin(s.id, pin.text),
  );
  if (context.mounted) {
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Đã đổi mã PIN')));
  }
}

Future<void> _toggleActive(BuildContext context, StaffData s) async {
  final db = context.read<AppDatabase>();
  final messenger = ScaffoldMessenger.of(context);
  if (s.active) {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Cho ${s.name} nghỉ?'),
        content: const Text(
          'Tài khoản bị khóa, không đăng nhập được nữa. '
          'Lịch sử bán hàng, chấm công vẫn giữ nguyên.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Thôi'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Cho nghỉ'),
          ),
        ],
      ),
    );
    if (ok != true) return;
  }
  final err = await db.updateStaff(
    s.id,
    name: s.name,
    phone: s.phone,
    role: s.role,
    hourlyRate: s.hourlyRate,
    active: !s.active,
  );
  if (err != null) messenger.showSnackBar(SnackBar(content: Text(err)));
}

/// Tạo / sửa tài khoản: thông tin, vai trò, mã PIN, quyền.
Future<void> showStaffDialog(BuildContext context, {StaffData? staff}) {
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
  final shiftRate = TextEditingController(
    text: staff == null || staff.shiftRate == 0
        ? ''
        : staff.shiftRate.toString(),
  );
  var payMode = staff?.payMode == 'shift' ? 'shift' : 'hour';
  final pin = TextEditingController();
  final username = TextEditingController(text: staff?.username);
  final password = TextEditingController();
  final sync = context.read<SyncService>();
  var role = staff?.role ?? 'staff';
  var custom = (staff?.permissions ?? '').isNotEmpty;
  var perms = staff == null
      ? AuthService.defaultPermissions(role).toSet()
      : AuthService.permissionsOf(staff).toSet();
  String? error;
  final isAdminRow = staff?.role == 'admin';

  return showDialog(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        title: Text(staff == null ? 'Tạo tài khoản' : 'Sửa ${staff.name}'),
        content: SizedBox(
          width: 440,
          child: Form(
            key: form,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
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
                  if (role != 'pos') ...[
                    const SizedBox(height: 12),
                    const Text(
                      'Cách tính lương',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 6),
                    SegmentedButton<String>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(value: 'hour', label: Text('Theo giờ')),
                        ButtonSegment(value: 'shift', label: Text('Theo ca')),
                      ],
                      selected: {payMode},
                      onSelectionChanged: (v) =>
                          setState(() => payMode = v.first),
                    ),
                    const SizedBox(height: 12),
                    if (payMode == 'shift') ...[
                      TextFormField(
                        controller: shiftRate,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        decoration: const InputDecoration(
                          labelText: 'Lương 1 ca (đ)',
                          helperText: 'Đủ ca (kể cả trễ trong mức tròn ca) được trọn lương ca',
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    TextFormField(
                      controller: rate,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: InputDecoration(
                        labelText: 'Lương theo giờ (đ)',
                        helperText: payMode == 'shift'
                            ? 'Dùng cho giờ làm ngoài ca, làm thêm'
                            : null,
                      ),
                    ),
                  ],
                  if (!isAdminRow) ...[
                    const SizedBox(height: 16),
                    const Text(
                      'Tài khoản đăng nhập',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 6),
                    TextFormField(
                      controller: username,
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: const InputDecoration(
                        labelText: 'Tên đăng nhập',
                        hintText: 'VD: an.nv (chữ thường không dấu, số, . _)',
                      ),
                      validator: (v) =>
                          AuthService.isValidUsername(v ?? '') ? null : 'Từ 3-30 ký tự: chữ thường không dấu, số, dấu . hoặc _',
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: password,
                      decoration: InputDecoration(
                        labelText: staff?.passwordHash == null
                            ? 'Mật khẩu (ít nhất 6 ký tự)'
                            : 'Mật khẩu mới',
                        hintText: staff?.passwordHash == null
                            ? null
                            : 'Để trống nếu giữ nguyên',
                      ),
                      validator: (v) {
                        if (staff?.passwordHash != null && (v ?? '').isEmpty) {
                          return null;
                        }
                        return AuthService.isValidPassword(v ?? '')
                            ? null
                            : 'Mật khẩu ít nhất 6 ký tự';
                      },
                    ),
                  ],
                  if (staff == null) ...[
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: pin,
                      obscureText: true,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(
                        labelText: 'Mã PIN đổi người nhanh (không bắt buộc)',
                        hintText: '4-6 số, dùng trên máy tính tiền',
                      ),
                      validator: (v) =>
                          (v ?? '').isEmpty || AuthService.isValidPin(v!)
                          ? null
                          : 'PIN phải gồm 4 đến 6 chữ số',
                    ),
                  ],
                  const SizedBox(height: 16),
                  if (isAdminRow)
                    const Text(
                      'Vai trò: Quản trị viên (Admin) — có tất cả quyền.',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    )
                  else ...[
                    const Text(
                      'Vai trò',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 6),
                    SegmentedButton<String>(
                      showSelectedIcon: false,
                      segments: [
                        const ButtonSegment(
                          value: 'staff',
                          label: Text('Nhân viên'),
                        ),
                        const ButtonSegment(
                          value: 'pos',
                          label: Text('Máy bán hàng'),
                        ),
                        ButtonSegment(
                          value: 'owner',
                          label: const Text('Chủ quán'),
                          enabled: auth.isAdmin,
                        ),
                      ],
                      selected: {role},
                      onSelectionChanged: (s) => setState(() {
                        role = s.first;
                        if (!custom) {
                          perms = AuthService.defaultPermissions(role).toSet();
                        }
                      }),
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Chọn quyền riêng'),
                      subtitle: Text(
                        custom
                            ? 'Đánh dấu những việc người này được làm'
                            : 'Đang dùng quyền mặc định của ${roleLabel(role)}',
                      ),
                      value: custom,
                      onChanged: (v) => setState(() {
                        custom = v;
                        if (!v) {
                          perms = AuthService.defaultPermissions(role).toSet();
                        }
                      }),
                    ),
                    for (final p in Permission.values)
                      CheckboxListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        title: Text(p.label),
                        value: perms.contains(p),
                        onChanged:
                            !custom ||
                                (p == Permission.manageStaff && !auth.isAdmin)
                            ? null
                            : (v) => setState(() {
                                if (v == true) {
                                  perms.add(p);
                                } else {
                                  perms.remove(p);
                                }
                              }),
                      ),
                  ],
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        error!,
                        style: const TextStyle(color: Colors.red),
                      ),
                    ),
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
              final permText = isAdminRow || !custom
                  ? ''
                  : AuthService.encodePermissions(perms);
              final ph = phone.text.trim().isEmpty ? null : phone.text.trim();
              final u = AuthService.normalizeUsername(username.text);
              if (!isAdminRow) {
                final taken =
                    await db.staffByUsername(u, exceptId: staff?.id) != null ||
                    await sync.usernameTaken(u, staff?.id ?? newId()) == true;
                if (taken) {
                  setState(
                    () => error =
                        'Tên đăng nhập "$u" đã có người dùng, chọn tên khác',
                  );
                  return;
                }
              }
              if (staff == null) {
                final created = await auth.createStaff(
                  name: name.text,
                  pin: pin.text,
                  role: switch (role) {
                    'owner' => Role.owner,
                    'pos' => Role.pos,
                    _ => Role.staff,
                  },
                  phone: ph,
                  hourlyRate: r,
                  username: u,
                  password: password.text,
                );
                await db.setPayMode(
                  created.id,
                  payMode,
                  int.tryParse(shiftRate.text) ?? 0,
                );
                if (permText.isNotEmpty) {
                  await db.updateStaff(
                    created.id,
                    name: created.name,
                    phone: created.phone,
                    role: created.role,
                    hourlyRate: created.hourlyRate,
                    active: true,
                    permissions: permText,
                  );
                }
              } else {
                final err = await db.updateStaff(
                  staff.id,
                  name: name.text,
                  phone: ph,
                  role: role,
                  hourlyRate: r,
                  active: staff.active,
                  permissions: permText,
                  username: isAdminRow ? null : u,
                  newPasswordHash: isAdminRow || password.text.isEmpty
                      ? null
                      : AuthService.hashPin(staff.id, password.text),
                );
                if (err != null) {
                  setState(() => error = err);
                  return;
                }
                await db.setPayMode(
                  staff.id,
                  payMode,
                  int.tryParse(shiftRate.text) ?? 0,
                );
              }
              await auth.refreshCurrent();
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: Text(staff == null ? 'Tạo' : 'Lưu'),
          ),
        ],
      ),
    ),
  );
}
