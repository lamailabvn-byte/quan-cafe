import 'dart:async';

import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:provider/provider.dart';

import '../auth/auth_service.dart';
import '../data/database.dart';
import '../printing/money.dart';
import '../reports/excel_export.dart';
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
              Tab(text: 'Bảng lương'),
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

/// Bảng lương tháng. staffId = null: Admin / chủ quán xem cả quán;
/// có staffId: chỉ lương và chi tiết từng ngày của người đó.
class MonthlyHoursView extends StatefulWidget {
  const MonthlyHoursView({super.key, this.staffId, this.month});
  final String? staffId;
  final DateTime? month;

  @override
  State<MonthlyHoursView> createState() => _MonthlyHoursViewState();
}

class _MonthlyHoursViewState extends State<MonthlyHoursView> {
  late DateTime _month = monthStart(widget.month ?? DateTime.now());
  bool _exporting = false;

  Future<void> _export() async {
    final db = context.read<AppDatabase>();
    final m = ScaffoldMessenger.of(context);
    setState(() => _exporting = true);
    try {
      final bytes = await ExcelExport(db)
          .payroll(_month, nextMonth(_month), staffId: widget.staffId);
      final name = 'BangLuong_${_month.year}-${two(_month.month)}.xlsx';
      final uri = await FilePicker.saveFile(
        fileName: name,
        bytes: bytes,
        mimeType:
            'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        dialogTitle: 'Lưu bảng lương',
      );
      if (uri != null) m.showSnackBar(SnackBar(content: Text('Đã lưu $name')));
    } catch (e) {
      m.showSnackBar(SnackBar(content: Text('Không xuất được Excel: $e')));
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final db = context.read<AppDatabase>();
    final from = _month, to = nextMonth(_month);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: Row(
            children: [
              const SizedBox(width: 40),
              const Spacer(),
              IconButton(
                icon: const Icon(Icons.chevron_left),
                onPressed: () => setState(
                  () => _month = DateTime(_month.year, _month.month - 1),
                ),
              ),
              Text(
                'Bảng lương ${_month.month}/${_month.year}',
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
              const Spacer(),
              IconButton(
                tooltip: 'Xuất Excel bảng lương',
                onPressed: _exporting ? null : _export,
                icon: _exporting
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.download, color: AppColors.primary),
              ),
            ],
          ),
        ),
        Expanded(
          child:
              FutureBuilder<
                (
                  List<StaffHours>,
                  List<(AttendanceData, StaffData)>,
                  Map<String, SessionEval>,
                )
              >(
                future: (() async => (
                  await db.staffHours(from, to),
                  await db.watchAttendance(from, to).first,
                  await db.sessionEvals(from, to),
                ))(),
                builder: (context, snap) {
                  if (!snap.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  var (hours, rows, evals) = snap.data!;
                  final one = widget.staffId;
                  if (one != null) {
                    hours = hours.where((h) => h.staff.id == one).toList();
                    rows = rows.where((r) => r.$2.id == one).toList();
                  }
                  final totalPay = hours.fold<int>(0, (s, h) => s + h.pay);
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
                              child: _big(
                                one == null ? 'Số nhân viên' : 'Số lượt',
                                one == null
                                    ? '${hours.length}'
                                    : '${hours.firstOrNull?.sessions ?? 0}',
                              ),
                            ),
                            Expanded(
                              child: _big(
                                one == null ? 'Tổng lương' : 'Lương tháng',
                                '${formatMoney(totalPay)}đ',
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (hours.isEmpty)
                        const Card(
                          child: ListTile(
                            title: Text('Tháng này chưa có giờ công'),
                          ),
                        )
                      else if (one == null)
                        _PayrollTable(
                          hours: hours,
                          onOpen: (h) => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => Scaffold(
                                appBar: AppBar(
                                  title: Text('Lương ${h.staff.name}'),
                                ),
                                body: MonthlyHoursView(
                                  staffId: h.staff.id,
                                  month: _month,
                                ),
                              ),
                            ),
                          ),
                        )
                      else
                        _PaySlip(h: hours.first),
                      if (one != null) ...[
                        const SizedBox(height: 16),
                        const Text(
                          'Chi tiết từng ngày',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                        const SizedBox(height: 6),
                        if (rows.isEmpty)
                          const Card(
                            child: ListTile(
                              title: Text('Chưa có lượt chấm công'),
                            ),
                          ),
                        for (final (a, _) in rows) _sessionCard(a, evals[a.id]),
                      ],
                    ],
                  );
                },
              ),
        ),
      ],
    );
  }

  Widget _sessionCard(AttendanceData a, SessionEval? e) {
    final bad = (e?.late ?? false) || (e?.early ?? false);
    return Card(
      child: ListTile(
        leading: Icon(
          bad ? Icons.warning_amber : Icons.event_available,
          color: bad ? AppColors.danger : AppColors.secondary,
        ),
        title: Text(fmtDate(a.checkIn)),
        subtitle: Text(
          '${fmtTime(a.checkIn)} - ${a.checkOut == null ? 'chưa ra ca' : fmtTime(a.checkOut!)}'
          '${sessionNote(e)}',
          style: TextStyle(color: bad ? AppColors.danger : null),
        ),
        trailing: Text(
          a.checkOut == null
              ? '-'
              : fmtHours(e?.hours ?? workedHours(a, a.checkOut!)),
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
      ),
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

/// Bảng lương cả quán: mỗi người một dòng, cuối bảng là dòng tổng. Bấm dòng để xem chi tiết.
class _PayrollTable extends StatelessWidget {
  const _PayrollTable({required this.hours, required this.onOpen});
  final List<StaffHours> hours;
  final void Function(StaffHours) onOpen;

  static String _unit(StaffHours h) => h.byShift
      ? '${formatMoney(h.staff.shiftRate)}/ca'
      : '${formatMoney(h.staff.hourlyRate)}/giờ';

  static String _late(int n, int m) => n == 0 ? '-' : '$n lần\n$m phút';

  @override
  Widget build(BuildContext context) {
    const head = TextStyle(fontWeight: FontWeight.bold, color: Colors.white);
    const bold = TextStyle(fontWeight: FontWeight.bold);
    DataCell c(String t, {TextStyle? st, Color? color}) => DataCell(
      Text(t, style: (st ?? const TextStyle()).copyWith(color: color)),
    );
    final total = hours.fold<int>(0, (s, h) => s + h.pay);
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF0F2C78), width: 2),
      ),
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          showCheckboxColumn: false,
          headingRowColor: const WidgetStatePropertyAll(Color(0xFF163A96)),
          dataRowMinHeight: 52,
          dataRowMaxHeight: 64,
          columnSpacing: 18,
          border: const TableBorder(
            horizontalInside: BorderSide(color: Color(0xFFC9D6F2)),
          ),
          columns: const [
            DataColumn(label: Text('Nhân viên', style: head)),
            DataColumn(label: Text('Tính theo', style: head)),
            DataColumn(label: Text('Lượt', style: head), numeric: true),
            DataColumn(label: Text('Giờ công', style: head), numeric: true),
            DataColumn(label: Text('Số ca', style: head), numeric: true),
            DataColumn(label: Text('Đơn giá', style: head), numeric: true),
            DataColumn(label: Text('Đi trễ', style: head)),
            DataColumn(label: Text('Về sớm', style: head)),
            DataColumn(label: Text('Thành tiền', style: head), numeric: true),
          ],
          rows: [
            for (final h in hours)
              DataRow(
                onSelectChanged: (_) => onOpen(h),
                cells: [
                  c(h.staff.name, st: bold),
                  c(h.byShift ? 'Ca' : 'Giờ'),
                  c('${h.sessions}'),
                  c(fmtHours(h.hours)),
                  c(h.byShift ? fmtShifts(h.shiftUnits) : '-'),
                  c(_unit(h)),
                  c(
                    _late(h.lateCount, h.lateMinutes),
                    color: h.lateCount > 0 ? AppColors.danger : null,
                  ),
                  c(
                    _late(h.earlyCount, h.earlyMinutes),
                    color: h.earlyCount > 0 ? AppColors.danger : null,
                  ),
                  c(
                    '${formatMoney(h.pay)}đ',
                    st: bold,
                    color: AppColors.primary,
                  ),
                ],
              ),
            DataRow(
              color: const WidgetStatePropertyAll(Color(0xFFEAF0FC)),
              cells: [
                c('TỔNG', st: bold),
                c(''),
                c('${hours.fold<int>(0, (s, h) => s + h.sessions)}', st: bold),
                c(
                  fmtHours(hours.fold<double>(0, (s, h) => s + h.hours)),
                  st: bold,
                ),
                c(''),
                c(''),
                c(
                  '${hours.fold<int>(0, (s, h) => s + h.lateCount)} lần',
                  st: bold,
                ),
                c(
                  '${hours.fold<int>(0, (s, h) => s + h.earlyCount)} lần',
                  st: bold,
                ),
                c('${formatMoney(total)}đ', st: bold, color: AppColors.primary),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Phiếu lương của một người (nhân viên tự xem).
class _PaySlip extends StatelessWidget {
  const _PaySlip({required this.h});
  final StaffHours h;

  @override
  Widget build(BuildContext context) {
    final st = h.staff;
    Widget line(String a, String b, {bool strong = false, Color? color}) =>
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(
            children: [
              Text(a, style: TextStyle(fontSize: strong ? 17 : 15)),
              const Spacer(),
              Text(
                b,
                style: TextStyle(
                  fontSize: strong ? 19 : 15,
                  fontWeight: FontWeight.bold,
                  color: color,
                ),
              ),
            ],
          ),
        );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            line('Tính lương theo', h.byShift ? 'Ca' : 'Giờ'),
            line('Số lượt chấm công', '${h.sessions}'),
            line('Giờ công', fmtHours(h.hours)),
            if (h.byShift) ...[
              line('Số ca', fmtShifts(h.shiftUnits)),
              line('Lương 1 ca', '${formatMoney(st.shiftRate)}đ'),
              if (h.extraHours > 0.01)
                line(
                  'Giờ ngoài ca',
                  '${fmtHours(h.extraHours)} × ${formatMoney(st.hourlyRate)}đ',
                ),
            ] else
              line('Lương 1 giờ', '${formatMoney(st.hourlyRate)}đ'),
            line(
              'Đi trễ',
              h.lateCount == 0
                  ? 'Không'
                  : '${h.lateCount} lần (${h.lateMinutes} phút)',
              color: h.lateCount > 0 ? AppColors.danger : null,
            ),
            line(
              'Về sớm',
              h.earlyCount == 0
                  ? 'Không'
                  : '${h.earlyCount} lần (${h.earlyMinutes} phút)',
              color: h.earlyCount > 0 ? AppColors.danger : null,
            ),
            const Divider(height: 20),
            line(
              'Thành tiền',
              '${formatMoney(h.pay)}đ',
              strong: true,
              color: AppColors.primary,
            ),
          ],
        ),
      ),
    );
  }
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
