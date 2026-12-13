import 'dart:typed_data';

import 'package:excel/excel.dart';

import '../auth/auth_service.dart' show roleLabel;
import '../data/database.dart';
import '../printing/escpos.dart' show paymentLabels;
import '../ui/common.dart';

/// Tạo file Excel (.xlsx) cho báo cáo quán và báo cáo nhân viên.
class ExcelExport {
  ExcelExport(this.db);
  final AppDatabase db;

  static CellValue _t(String s) => TextCellValue(s);
  static CellValue _i(int v) => IntCellValue(v);
  static CellValue _d(double v) =>
      DoubleCellValue(double.parse(v.toStringAsFixed(2)));
  static String _dt(DateTime d) => '${fmtDate(d)} ${fmtTime(d)}';

  static String period(DateTime from, DateTime to) =>
      '${fmtDate(from)} - ${fmtDate(to.subtract(const Duration(days: 1)))}';

  Excel _newBook(String firstSheet) {
    final x = Excel.createExcel();
    final def = x.getDefaultSheet()!;
    x.rename(def, firstSheet);
    return x;
  }

  void _header(Sheet s, List<String> cols) {
    s.appendRow([for (final c in cols) _t(c)]);
    final row = s.maxRows - 1;
    for (var i = 0; i < cols.length; i++) {
      s
          .cell(CellIndex.indexByColumnRow(columnIndex: i, rowIndex: row))
          .cellStyle = CellStyle(
        bold: true,
        backgroundColorHex: ExcelColor.fromHexString('#BBDEFB'),
      );
      s.setColumnWidth(i, 18);
    }
  }

  /// Báo cáo quán: tổng quan, món bán chạy, danh sách đơn, nhập kho, tồn kho.
  Future<Uint8List> shopReport(DateTime from, DateTime to) async {
    final r = await db.salesReport(from, to);
    final x = _newBook('Tổng quan');

    final s1 = x['Tổng quan'];
    s1.appendRow([_t('BÁO CÁO QUÁN'), _t(period(from, to))]);
    s1.appendRow([]);
    _header(s1, ['Chỉ số', 'Giá trị']);
    s1.appendRow([_t('Doanh thu (đ)'), _i(r.revenue)]);
    s1.appendRow([_t('Số đơn'), _i(r.orderCount)]);
    s1.appendRow([
      _t('Trung bình/đơn (đ)'),
      _i(r.orderCount == 0 ? 0 : r.revenue ~/ r.orderCount),
    ]);
    s1.appendRow([_t('Giảm giá (đ)'), _i(r.discount)]);
    for (final e in r.byMethod.entries) {
      s1.appendRow([
        _t('Thu bằng ${paymentLabels[e.key] ?? e.key} (đ)'),
        _i(e.value),
      ]);
    }
    s1.setColumnWidth(0, 28);

    // Tiền thu theo ngày và theo tháng (tiền mặt / chuyển khoản) để kiểm két.
    void cashSheet(
      String title,
      List<CashRow> rows,
      String Function(DateTime) label,
    ) {
      final sh = x[title];
      _header(sh, [
        title == 'Theo ngày' ? 'Ngày' : 'Tháng',
        'Số đơn',
        'Tiền mặt',
        'CK ngân hàng',
        'MoMo',
        'Khác',
        'Giảm giá',
        'Tổng thu',
      ]);
      for (final r in rows) {
        sh.appendRow([
          _t(label(r.period)),
          _i(r.count),
          _i(r.cash),
          _i(r.transfer),
          _i(r.momo),
          _i(r.other),
          _i(r.discount),
          _i(r.total),
        ]);
      }
      int sum(int Function(CashRow) f) => rows.fold(0, (a, r) => a + f(r));
      sh.appendRow([
        _t('TỔNG'),
        _i(sum((r) => r.count)),
        _i(sum((r) => r.cash)),
        _i(sum((r) => r.transfer)),
        _i(sum((r) => r.momo)),
        _i(sum((r) => r.other)),
        _i(sum((r) => r.discount)),
        _i(sum((r) => r.total)),
      ]);
    }

    cashSheet('Theo ngày', await db.revenueByPeriod(from, to), fmtDate);
    cashSheet(
      'Theo tháng',
      await db.revenueByPeriod(from, to, monthly: true),
      (d) => '${two(d.month)}/${d.year}',
    );

    final s2 = x['Món bán chạy'];
    _header(s2, ['Món', 'Số lượng', 'Doanh thu (đ)']);
    for (final (name, qty, amount) in r.topProducts) {
      s2.appendRow([_t(name), _i(qty), _i(amount)]);
    }

    final s3 = x['Đơn hàng'];
    _header(s3, [
      'Mã đơn',
      'Thời gian',
      'Bàn',
      'Thu ngân',
      'Tạm tính',
      'Giảm giá',
      'Tổng',
      'Thanh toán',
    ]);
    for (final (o, staffName) in await db.paidOrders(from, to)) {
      s3.appendRow([
        _t(o.code),
        _t(_dt(o.paidAt ?? o.createdAt)),
        _t(o.tableLabel ?? ''),
        _t(staffName),
        _i(o.subtotal),
        _i(o.discount),
        _i(o.total),
        _t(paymentLabels[o.paymentMethod] ?? o.paymentMethod ?? ''),
      ]);
    }

    final s4 = x['Nhập kho'];
    _header(s4, [
      'Thời gian',
      'Hàng',
      'Số lượng',
      'Đơn vị',
      'Giá nhập',
      'Thành tiền',
      'Nhà cung cấp',
      'Ghi chú',
    ]);
    for (final (e, p) in await db.stockEntriesBetween(from, to)) {
      s4.appendRow([
        _t(_dt(e.createdAt)),
        _t(p.name),
        _d(e.quantity),
        _t(p.unit),
        _i(e.unitCost),
        _i((e.unitCost * e.quantity).round()),
        _t(e.supplier ?? ''),
        _t(e.note ?? ''),
      ]);
    }

    final s5 = x['Tồn kho'];
    _header(s5, [
      'Hàng',
      'Tồn hiện tại',
      'Đơn vị',
      'Ngưỡng cảnh báo',
      'Trạng thái',
    ]);
    for (final p in await db.stockProducts()) {
      s5.appendRow([
        _t(p.name),
        _d(p.stockQty),
        _t(p.unit),
        _d(p.lowStockThreshold),
        _t(
          p.stockQty <= 0
              ? 'Hết hàng'
              : (p.stockQty <= p.lowStockThreshold ? 'Sắp hết' : 'Đủ'),
        ),
      ]);
    }
    return Uint8List.fromList(x.encode()!);
  }

  /// Báo cáo nhân viên: tổng hợp giờ công/lương/doanh số, chi tiết chấm công.
  Future<Uint8List> staffReport(DateTime from, DateTime to) async {
    final hours = {
      for (final h in await db.staffHours(from, to)) h.staff.id: h,
    };
    final sales = await db.salesByStaff(from, to);
    final allStaff = await db.watchAllStaff().first;
    final x = _newBook('Tổng hợp');

    final s1 = x['Tổng hợp'];
    s1.appendRow([_t('BÁO CÁO NHÂN VIÊN'), _t(period(from, to))]);
    s1.appendRow([]);
    _header(s1, [
      'Nhân viên',
      'Vai trò',
      'Số lượt',
      'Giờ công',
      'Cách tính',
      'Số ca',
      'Lương/giờ',
      'Lương/ca',
      'Đi trễ (lần)',
      'Trễ (phút)',
      'Về sớm (lần)',
      'Tiền công',
      'Số đơn thu',
      'Doanh số thu',
    ]);
    for (final st in allStaff) {
      final h = hours[st.id];
      final sl = sales[st.id];
      if (h == null && sl == null && !st.active) continue;
      s1.appendRow([
        _t(st.name),
        _t(roleLabel(st.role)),
        _i(h?.sessions ?? 0),
        _d(h?.hours ?? 0),
        _t(st.payMode == 'shift' ? 'Theo ca' : 'Theo giờ'),
        _d(h?.shiftUnits ?? 0),
        _i(st.hourlyRate),
        _i(st.shiftRate),
        _i(h?.lateCount ?? 0),
        _i(h?.lateMinutes ?? 0),
        _i(h?.earlyCount ?? 0),
        _i(h?.pay ?? 0),
        _i(sl?.$1 ?? 0),
        _i(sl?.$2 ?? 0),
      ]);
    }

    await _attendanceDetail(x['Chi tiết chấm công'], from, to);
    return Uint8List.fromList(x.encode()!);
  }

  Future<void> _attendanceDetail(
    Sheet s2,
    DateTime from,
    DateTime to, {
    String? staffId,
  }) async {
    _header(s2, [
      'Nhân viên',
      'Ngày',
      'Giờ vào',
      'Giờ ra',
      'Ca',
      'Trễ (phút)',
      'Về sớm (phút)',
      'Tròn ca',
      'Số giờ tính công',
    ]);
    final rows = await db.watchAttendance(from, to).first;
    final evals = await db.sessionEvals(from, to);
    for (final (a, st) in rows.reversed) {
      if (staffId != null && st.id != staffId) continue;
      final e = evals[a.id];
      s2.appendRow([
        _t(st.name),
        _t(fmtDate(a.checkIn)),
        _t(fmtTime(a.checkIn)),
        _t(
          a.checkOut == null
              ? 'chưa ra ca'
              : '${fmtTime(a.checkOut!)}'
                    '${AppDatabase.isAutoCheckout(a) ? ' (tự động)' : ''}',
        ),
        _t(e?.shifts.map((x) => x.name).join(' + ') ?? ''),
        _i(e?.lateMinutes ?? 0),
        _i(e?.earlyMinutes ?? 0),
        _t(e?.rounded ?? false ? 'Có' : ''),
        _d(e?.hours ?? 0),
      ]);
    }
  }

  /// Bảng lương tháng: mỗi nhân viên một dòng + dòng tổng, kèm chi tiết chấm công.
  /// [staffId]: chỉ một người (nhân viên tự xem lương của mình).
  Future<Uint8List> payroll(
    DateTime from,
    DateTime to, {
    String? staffId,
  }) async {
    final list = [
      for (final h in await db.staffHours(from, to))
        if (staffId == null || h.staff.id == staffId) h,
    ];
    final x = _newBook('Bảng lương');
    final s = x['Bảng lương'];
    s.appendRow([_t('BẢNG LƯƠNG'), _t(period(from, to))]);
    s.appendRow([]);
    _header(s, [
      'Nhân viên',
      'Tính theo',
      'Số lượt',
      'Giờ công',
      'Số ca',
      'Lương/giờ',
      'Lương/ca',
      'Đi trễ (lần)',
      'Trễ (phút)',
      'Về sớm (lần)',
      'Về sớm (phút)',
      'Lương',
      'Thưởng',
      'Phạt',
      'Ứng lương',
      'Thực lãnh',
    ]);
    var total = 0;
    for (final h in list) {
      total += h.pay;
      s.appendRow([
        _t(h.staff.name),
        _t(h.byShift ? 'Ca' : 'Giờ'),
        _i(h.sessions),
        _d(h.hours),
        _d(h.shiftUnits),
        _i(h.staff.hourlyRate),
        _i(h.staff.shiftRate),
        _i(h.lateCount),
        _i(h.lateMinutes),
        _i(h.earlyCount),
        _i(h.earlyMinutes),
        _i(h.pay),
        _i(h.bonus),
        _i(h.penalty),
        _i(h.advance),
        _i(h.net),
      ]);
    }
    s.appendRow([
      _t('TỔNG'),
      _t(''),
      _i(list.fold(0, (a, h) => a + h.sessions)),
      _d(list.fold(0.0, (a, h) => a + h.hours)),
      _d(list.fold(0.0, (a, h) => a + h.shiftUnits)),
      _t(''),
      _t(''),
      _i(list.fold(0, (a, h) => a + h.lateCount)),
      _i(list.fold(0, (a, h) => a + h.lateMinutes)),
      _i(list.fold(0, (a, h) => a + h.earlyCount)),
      _i(list.fold(0, (a, h) => a + h.earlyMinutes)),
      _i(total),
      _i(list.fold(0, (a, h) => a + h.bonus)),
      _i(list.fold(0, (a, h) => a + h.penalty)),
      _i(list.fold(0, (a, h) => a + h.advance)),
      _i(list.fold(0, (a, h) => a + h.net)),
    ]);
    await _attendanceDetail(
      x['Chi tiết chấm công'],
      from,
      to,
      staffId: staffId,
    );
    return Uint8List.fromList(x.encode()!);
  }

  /// Lịch sử bán hàng: mỗi dòng một món, kèm thông tin đơn.
  Future<Uint8List> salesHistory(
    DateTime from,
    DateTime to, {
    bool includeCancelled = false,
  }) async {
    final list = await db.salesHistory(
      from,
      to,
      includeCancelled: includeCancelled,
    );
    final x = _newBook('Lịch sử bán hàng');
    final s = x['Lịch sử bán hàng'];
    s.appendRow([_t('LỊCH SỬ BÁN HÀNG'), _t(period(from, to))]);
    s.appendRow([]);
    _header(s, [
      'Mã đơn',
      'Ngày',
      'Giờ',
      'Bàn',
      'Nhân viên',
      'Món',
      'SL',
      'Đơn giá',
      'Thành tiền',
      'Giảm giá đơn',
      'Tổng đơn',
      'Thanh toán',
      'Trạng thái',
      'Lý do hủy',
      'Người hủy',
    ]);
    for (final r in list.reversed) {
      final o = r.order;
      final lines = r.items.isEmpty ? <OrderItem?>[null] : r.items;
      for (final it in lines) {
        s.appendRow([
          _t(o.code),
          _t(fmtDate(r.time)),
          _t(fmtTime(r.time)),
          _t(o.tableLabel ?? ''),
          _t(r.staffName),
          _t(it?.productName ?? ''),
          _i(it?.quantity ?? 0),
          _i(it?.unitPrice ?? 0),
          _i((it?.unitPrice ?? 0) * (it?.quantity ?? 0)),
          _i(o.discount),
          _i(o.total),
          _t(paymentLabels[o.paymentMethod] ?? o.paymentMethod ?? ''),
          _t(r.cancelled ? 'Đã huỷ' : 'Đã thu'),
          _t(r.cancelled ? (o.cancelReason ?? '') : ''),
          _t(r.cancelledByName ?? ''),
        ]);
      }
    }
    return Uint8List.fromList(x.encode()!);
  }

  /// Sổ thu chi: lời lỗ theo ngày, theo tháng và danh sách khoản thu / chi.
  Future<Uint8List> cashBook(DateTime from, DateTime to) async {
    final x = _newBook('Lời lỗ theo ngày');
    void profitSheet(String title, List<ProfitRow> rows, bool monthly) {
      final sh = x[title];
      sh.appendRow([_t('SỔ THU CHI'), _t(period(from, to))]);
      sh.appendRow([]);
      _header(sh, [
        monthly ? 'Tháng' : 'Ngày',
        'Doanh thu bán',
        'Thu khác',
        'Chi',
        'Giá vốn hàng bán',
        'Lời / lỗ',
      ]);
      var tot = ProfitRow(from);
      for (final r in rows.reversed) {
        sh.appendRow([
          _t(
            monthly
                ? '${two(r.period.month)}/${r.period.year}'
                : fmtDate(r.period),
          ),
          _i(r.revenue),
          _i(r.otherIncome),
          _i(r.expense),
          _i(r.stockCost),
          _i(r.profit),
        ]);
        tot
          ..revenue += r.revenue
          ..otherIncome += r.otherIncome
          ..expense += r.expense
          ..stockCost += r.stockCost;
      }
      sh.appendRow([
        _t('TỔNG'),
        _i(tot.revenue),
        _i(tot.otherIncome),
        _i(tot.expense),
        _i(tot.stockCost),
        _i(tot.profit),
      ]);
    }

    profitSheet('Lời lỗ theo ngày', await db.profitByPeriod(from, to), false);
    profitSheet(
      'Theo tháng',
      await db.profitByPeriod(from, to, monthly: true),
      true,
    );
    final sh = x['Các khoản thu chi'];
    _header(sh, [
      'Thời gian',
      'Loại',
      'Khoản',
      'Số tiền',
      'Ghi chú',
      'Người nhập',
    ]);
    final who = {for (final s in await db.watchAllStaff().first) s.id: s.name};
    for (final e in await db.watchExpenses(from, to).first) {
      sh.appendRow([
        _t(_dt(e.at)),
        _t(e.kind == 'thu' ? 'Thu' : 'Chi'),
        _t(e.category),
        _i(e.kind == 'thu' ? e.amount : -e.amount),
        _t(e.note ?? ''),
        _t(who[e.staffId] ?? ''),
      ]);
    }
    return Uint8List.fromList(x.encode()!);
  }
}
