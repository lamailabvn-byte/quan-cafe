import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth/auth_service.dart';
import '../data/database.dart';
import '../printing/money.dart';
import 'attendance_qr.dart';
import 'common.dart';
import 'theme.dart';

DateTime monthStart(DateTime d) => DateTime(d.year, d.month);
DateTime nextMonth(DateTime d) => DateTime(d.year, d.month + 1);

/// Chấm công: đồng hồ lớn, ca hôm nay, nút Vào/Ra ca, giờ công hôm nay và trong tháng.
class AttendanceScreen extends StatefulWidget {
  const AttendanceScreen({super.key});

  @override
  State<AttendanceScreen> createState() => _AttendanceScreenState();
}

class _AttendanceScreenState extends State<AttendanceScreen> {
  late Timer _tick;
  DateTime _now = DateTime.now();
  bool? _deviceAllowed;
  List<Shift> _todayShifts = [];

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(
      const Duration(seconds: 1),
      (_) => setState(() => _now = DateTime.now()),
    );
    final db = context.read<AppDatabase>();
    final me = context.read<AuthService>().current!;
    db.isAttendanceDevice().then(
      (v) => mounted ? setState(() => _deviceAllowed = v) : null,
    );
    db
        .todayShifts(me.id)
        .then((v) => mounted ? setState(() => _todayShifts = v) : null);
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthService>();
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Chấm công'),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Hôm nay'),
              Tab(text: 'Giờ công tháng'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _today(context, auth),
            MonthlyHoursView(staffId: auth.isOwner ? null : auth.current!.id),
          ],
        ),
      ),
    );
  }

  Widget _today(BuildContext context, AuthService auth) {
    final db = context.read<AppDatabase>();
    final me = auth.current!;
    final today = dayOnly(_now);
    final shopDevice = _deviceAllowed ?? false;
    return StreamBuilder<List<(AttendanceData, StaffData)>>(
      stream: db.watchAttendance(today, today.add(const Duration(days: 1))),
      builder: (context, snap) {
        final rows = snap.data ?? [];
        final mine = rows.where((r) => r.$2.id == me.id).toList();
        final open = mine.where((r) => r.$1.checkOut == null).firstOrNull;
        final todayHours = mine.fold<double>(
          0,
          (s, r) => s + workedHours(r.$1, r.$1.checkOut ?? _now),
        );
        final others = auth.isOwner ? rows : mine;
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                gradient: AppColors.headerGradient,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      CircleAvatar(
                        radius: 26,
                        backgroundColor: Colors.white,
                        child: Text(
                          me.name.characters.first.toUpperCase(),
                          style: const TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.bold,
                            color: AppColors.primary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              me.name,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 20,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Text(
                              _todayShifts.isEmpty
                                  ? 'Hôm nay chưa đăng ký ca'
                                  : _todayShifts
                                        .map(
                                          (s) =>
                                              '${s.name} ${s.startTime}-${s.endTime}',
                                        )
                                        .join(', '),
                              style: const TextStyle(color: Colors.white70),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    '${fmtTime(_now)}:${two(_now.second)}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 52,
                      fontWeight: FontWeight.w300,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  Text(
                    '${_weekday(_now)}, ${fmtDate(_now)}',
                    style: const TextStyle(color: Colors.white70, fontSize: 16),
                  ),
                  const SizedBox(height: 20),
                  if (shopDevice)
                    const AttendanceQrPanel()
                  else
                    SizedBox(
                      width: 260,
                      height: 64,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: open == null
                              ? Colors.white
                              : AppColors.danger,
                          foregroundColor: open == null
                              ? AppColors.primary
                              : Colors.white,
                          shape: const StadiumBorder(),
                        ),
                        icon: const Icon(Icons.qr_code_scanner, size: 28),
                        label: Text(
                          open == null ? 'Quét mã Vào ca' : 'Quét mã Ra ca',
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        onPressed: () async {
                          final m = ScaffoldMessenger.of(context);
                          final msg = await scanAndCheck(
                            context,
                            db,
                            me,
                            checkingIn: open == null,
                          );
                          if (msg == null) return;
                          final ok = msg.startsWith('OK:');
                          m.showSnackBar(
                            SnackBar(
                              backgroundColor: ok
                                  ? AppColors.success
                                  : AppColors.danger,
                              content: Text(ok ? msg.substring(3) : msg),
                            ),
                          );
                        },
                      ),
                    ),
                  if (open != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text(
                        'Vào lúc ${fmtTime(open.$1.checkIn)} · đã làm ${fmtHours(hoursBetween(open.$1.checkIn, _now))}',
                        style: const TextStyle(color: Colors.white),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            FutureBuilder<List<StaffHours>>(
              future: db.staffHours(monthStart(_now), nextMonth(_now)),
              builder: (context, snap) {
                final h = (snap.data ?? [])
                    .where((x) => x.staff.id == me.id)
                    .firstOrNull;
                return Row(
                  children: [
                    _statCard('Hôm nay', fmtHours(todayHours), Icons.today),
                    const SizedBox(width: 10),
                    _statCard(
                      'Tháng ${_now.month}',
                      fmtHours(h?.hours ?? 0),
                      Icons.calendar_month,
                    ),
                    const SizedBox(width: 10),
                    _statCard(
                      'Lương tạm tính',
                      '${formatMoney(h?.pay ?? 0)}đ',
                      Icons.payments,
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 20),
            Text(
              auth.isOwner
                  ? 'Chấm công hôm nay của cả quán'
                  : 'Lượt chấm công hôm nay',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            if (others.isEmpty)
              const Card(
                child: ListTile(title: Text('Chưa có lượt chấm công nào')),
              ),
            for (final (a, s) in others)
              Card(
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: a.checkOut == null
                        ? AppColors.success
                        : AppColors.tableFree,
                    child: Text(
                      s.name.characters.first.toUpperCase(),
                      style: TextStyle(
                        color: a.checkOut == null
                            ? Colors.white
                            : AppColors.primary,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  title: Text(
                    s.name,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    '${fmtTime(a.checkIn)} - ${a.checkOut == null ? 'đang làm' : fmtTime(a.checkOut!)}'
                    '${(a.editLog ?? '').isNotEmpty ? ' · đã sửa giờ' : ''}',
                  ),
                  onTap: auth.isOwner
                      ? () => editAttendanceDialog(context, a, s)
                      : null,
                  trailing: Text(
                    fmtHours(workedHours(a, a.checkOut ?? _now)),
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: AppColors.primary,
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _statCard(String label, String value, IconData icon) => Expanded(
    child: Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: AppColors.secondary),
            const SizedBox(height: 6),
            Text(
              label,
              style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                value,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF0B2260),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  static String _weekday(DateTime d) => const [
    'Thứ Hai',
    'Thứ Ba',
    'Thứ Tư',
    'Thứ Năm',
    'Thứ Sáu',
    'Thứ Bảy',
    'Chủ Nhật',
  ][d.weekday - 1];
}

/// Giờ công theo tháng. staffId = null: chủ quán xem cả quán.
class MonthlyHoursView extends StatefulWidget {
  const MonthlyHoursView({super.key, this.staffId});
  final String? staffId;

  @override
  State<MonthlyHoursView> createState() => _MonthlyHoursViewState();
}

class _MonthlyHoursViewState extends State<MonthlyHoursView> {
  DateTime _month = monthStart(DateTime.now());

  @override
  Widget build(BuildContext context) {
    final db = context.read<AppDatabase>();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                icon: const Icon(Icons.chevron_left),
                onPressed: () => setState(
                  () => _month = DateTime(_month.year, _month.month - 1),
                ),
              ),
              Text(
                'Tháng ${_month.month}/${_month.year}',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              IconButton(
                icon: const Icon(Icons.chevron_right),
                onPressed: () => setState(
                  () => _month = DateTime(_month.year, _month.month + 1),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: FutureBuilder<
            (
              List<StaffHours>,
              List<(AttendanceData, StaffData)>,
              Map<String, SessionEval>,
            )
          >(
            future: () async {
              final h = await db.staffHours(_month, nextMonth(_month));
              final rows = await db
                  .watchAttendance(_month, nextMonth(_month))
                  .first;
              final ev = await db.sessionEvals(_month, nextMonth(_month));
              return (h, rows, ev);
            }(),
            builder: (context, snap) {
              if (!snap.hasData)
                return const Center(child: CircularProgressIndicator());
              var (hours, rows, _) = snap.data!;
              if (widget.staffId != null) {
                hours = hours
                    .where((h) => h.staff.id == widget.staffId)
                    .toList();
                rows = rows.where((r) => r.$2.id == widget.staffId).toList();
              }
              final totalPay = hours.fold<int>(0, (s, h) => s + h.pay);
              final totalHours = hours.fold<double>(0, (s, h) => s + h.hours);
              final evals = snap.data!.$3;
              return ListView(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                children: [
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      gradient: AppColors.headerGradient,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: _big('Tổng giờ công', fmtHours(totalHours)),
                        ),
                        Expanded(
                          child: _big(
                            'Tổng lương',
                            '${formatMoney(totalPay)}đ',
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (widget.staffId == null) ...[
                    if (hours.isEmpty)
                      const Card(
                        child: ListTile(title: Text('Chưa có giờ công')),
                      ),
                    for (final h in hours)
                      Card(
                        child: ListTile(
                          leading: CircleAvatar(
                            child: Text(
                              h.staff.name.characters.first.toUpperCase(),
                            ),
                          ),
                          title: Text(
                            h.staff.name,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(staffHoursLine(h)),
                          isThreeLine: h.lateCount > 0 || h.earlyCount > 0,
                          trailing: Text(
                            '${formatMoney(h.pay)}đ',
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              color: AppColors.primary,
                            ),
                          ),
                        ),
                      ),
                  ] else ...[
                    if (rows.isEmpty)
                      const Card(
                        child: ListTile(title: Text('Chưa có lượt chấm công')),
                      ),
                    for (final (a, _) in rows)
                      Card(
                        child: ListTile(
                          leading: const Icon(
                            Icons.event_available,
                            color: AppColors.secondary,
                          ),
                          title: Text(fmtDate(a.checkIn)),
                          subtitle: Text(
                            '${fmtTime(a.checkIn)} - ${a.checkOut == null ? 'chưa ra ca' : fmtTime(a.checkOut!)}'
                            '${sessionNote(evals[a.id])}',
                            style: TextStyle(
                              color: (evals[a.id]?.late ?? false) ||
                                      (evals[a.id]?.early ?? false)
                                  ? AppColors.danger
                                  : null,
                            ),
                          ),
                          trailing: Text(
                            a.checkOut == null
                                ? '-'
                                : fmtHours(
                                    evals[a.id]?.hours ??
                                        workedHours(a, a.checkOut!),
                                  ),
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                      ),
                  ],
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _big(String label, String v) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: const TextStyle(color: Colors.white70)),
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          v,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 22,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    ],
  );
}

/// Chủ quán sửa giờ vào / ra của một lượt chấm công: bắt buộc ghi lý do, có lưu lịch sử.
Future<void> editAttendanceDialog(
  BuildContext context,
  AttendanceData a,
  StaffData s,
) async {
  final db = context.read<AppDatabase>();
  final editor = context.read<AuthService>().current!.name;
  var inAt = a.checkIn;
  var outAt = a.checkOut;
  final reason = TextEditingController();
  String? error;
  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        Future<DateTime?> pick(DateTime base) async {
          final t = await showTimePicker(
            context: ctx,
            initialTime: TimeOfDay.fromDateTime(base),
          );
          if (t == null) return null;
          return DateTime(base.year, base.month, base.day, t.hour, t.minute);
        }

        return AlertDialog(
          title: Text('Sửa giờ ${s.name} ngày ${fmtDate(a.checkIn)}'),
          content: SizedBox(
            width: 400,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.login),
                    title: const Text('Giờ vào'),
                    trailing: OutlinedButton(
                      onPressed: () async {
                        final d = await pick(inAt);
                        if (d != null) setState(() => inAt = d);
                      },
                      child: Text(fmtTime(inAt)),
                    ),
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.logout),
                    title: const Text('Giờ ra'),
                    trailing: OutlinedButton(
                      onPressed: () async {
                        final d = await pick(outAt ?? DateTime.now());
                        if (d != null) setState(() => outAt = d);
                      },
                      child: Text(outAt == null ? 'đang làm' : fmtTime(outAt!)),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: reason,
                    decoration: const InputDecoration(
                      labelText: 'Lý do sửa (bắt buộc)',
                      hintText: 'VD: quên chấm ra, điện thoại hết pin',
                    ),
                  ),
                  if ((a.editLog ?? '').isNotEmpty) ...[
                    const SizedBox(height: 12),
                    const Text(
                      'Lịch sử sửa',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      a.editLog!,
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.grey.shade700,
                      ),
                    ),
                  ],
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        error!,
                        style: const TextStyle(color: AppColors.danger),
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Đóng'),
            ),
            FilledButton(
              onPressed: () async {
                final err = await db.editAttendance(
                  a.id,
                  checkIn: inAt,
                  checkOut: outAt,
                  reason: reason.text,
                  editorName: editor,
                );
                if (err != null) {
                  setState(() => error = err);
                  return;
                }
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('Lưu'),
            ),
          ],
        );
      },
    ),
  );
}

/// Một dòng tóm tắt giờ công tháng của nhân viên: lượt, giờ / ca, đi trễ, về sớm.
String staffHoursLine(StaffHours h) {
  final st = h.staff;
  final pay = h.byShift
      ? '${fmtShifts(h.shiftUnits)} ca'
            '${st.shiftRate > 0 ? ' × ${formatMoney(st.shiftRate)}đ/ca' : ''}'
            '${h.extraHours > 0.01 ? ' + ${fmtHours(h.extraHours)} ngoài ca' : ''}'
      : '${fmtHours(h.hours)}'
            '${st.hourlyRate > 0 ? ' × ${formatMoney(st.hourlyRate)}đ/giờ' : ''}';
  final late = [
    if (h.lateCount > 0) 'Trễ ${h.lateCount} lần (${h.lateMinutes} phút)',
    if (h.earlyCount > 0) 'Về sớm ${h.earlyCount} lần (${h.earlyMinutes} phút)',
  ].join(' · ');
  return '${h.sessions} lượt · $pay${late.isEmpty ? '' : '\n$late'}';
}

/// Ghi chú cho một lượt chấm công: ca nào, trễ / về sớm, tròn ca.
String sessionNote(SessionEval? e) {
  if (e == null) return '';
  final parts = [
    if (e.shifts.isNotEmpty) e.shifts.map((s) => s.name).join(' + '),
    if (e.late) 'trễ ${e.lateMinutes} phút',
    if (e.early) 'về sớm ${e.earlyMinutes} phút',
    if (e.rounded) 'tính tròn ca',
  ];
  return parts.isEmpty ? '' : '\n${parts.join(' · ')}';
}
