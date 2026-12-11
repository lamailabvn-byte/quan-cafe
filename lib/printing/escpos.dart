import '../config.dart';

import 'dart:convert';

import '../data/database.dart';
import '../payment/vietqr.dart';
import 'money.dart';

/// Bỏ dấu tiếng Việt vì đa số máy in nhiệt không có bảng mã tiếng Việt.
String removeDiacritics(String s) {
  const groups = {
    'a': 'àáạảãâầấậẩẫăằắặẳẵ',
    'e': 'èéẹẻẽêềếệểễ',
    'i': 'ìíịỉĩ',
    'o': 'òóọỏõôồốộổỗơờớợởỡ',
    'u': 'ùúụủũưừứựửữ',
    'y': 'ỳýỵỷỹ',
    'd': 'đ',
    'A': 'ÀÁẠẢÃÂẦẤẬẨẪĂẰẮẶẲẴ',
    'E': 'ÈÉẸẺẼÊỀẾỆỂỄ',
    'I': 'ÌÍỊỈĨ',
    'O': 'ÒÓỌỎÕÔỒỐỘỔỖƠỜỚỢỞỠ',
    'U': 'ÙÚỤỦŨƯỪỨỰỬỮ',
    'Y': 'ỲÝỴỶỸ',
    'D': 'Đ',
  };
  final map = <int, String>{};
  groups.forEach((plain, chars) {
    for (final r in chars.runes) {
      map[r] = plain;
    }
  });
  final b = StringBuffer();
  for (final r in s.runes) {
    final m = map[r];
    if (m != null) {
      b.write(m);
    } else if (r < 128) {
      b.writeCharCode(r);
    } else if (r >= 0x300 && r <= 0x36F) {
      // dấu tổ hợp (Unicode dạng NFD): bỏ
    } else {
      b.write('?');
    }
  }
  return b.toString();
}

/// Bộ tạo lệnh ESC/POS cho máy in hóa đơn nhiệt.
class EscPos {
  EscPos({this.columns = 32, this.dark = false}) {
    // In đậm toàn phiếu: ESC E 1 (chữ đậm) + ESC G 1 (in chồng 2 lần) cho mực rõ hơn.
    if (dark) _raw([0x1B, 0x45, 1, 0x1B, 0x47, 1]);
  }

  /// Số ký tự mỗi dòng: khổ 58mm = 32, khổ 80mm = 48.
  final int columns;

  /// In đậm cả phiếu (máy in nhiệt bị mờ).
  final bool dark;
  final List<int> _bytes = [0x1B, 0x40]; // ESC @: khởi tạo

  List<int> get bytes => List.unmodifiable(_bytes);

  void _raw(List<int> b) => _bytes.addAll(b);

  void align(String a) =>
      _raw([0x1B, 0x61, a == 'center' ? 1 : (a == 'right' ? 2 : 0)]);
  void bold(bool on) => _raw([0x1B, 0x45, on || dark ? 1 : 0]);
  void size({bool big = false}) => _raw([0x1D, 0x21, big ? 0x11 : 0x00]);

  void text(String s) {
    _raw(latin1.encode(removeDiacritics(s)));
    _raw([0x0A]);
  }

  /// Hai cột: chữ bên trái, số bên phải, tự xuống dòng nếu tên quá dài.
  void row(String left, String right) {
    final l = removeDiacritics(left);
    final r = removeDiacritics(right);
    final room = columns - r.length - 1;
    if (l.length <= room) {
      text(l + ' ' * (columns - l.length - r.length) + r);
    } else {
      text(l);
      text(' ' * (columns - r.length) + r);
    }
  }

  /// Dòng chữ to gấp đôi (VD: TỔNG CỘNG), mỗi dòng chỉ chứa được nửa số ký tự.
  void bigRow(String left, String right) {
    size(big: true);
    final l = removeDiacritics(left);
    final r = removeDiacritics(right);
    final half = columns ~/ 2;
    if (l.length + r.length + 1 <= half) {
      text(l + ' ' * (half - l.length - r.length) + r);
    } else {
      text(l);
      text(' ' * (half - r.length).clamp(0, half) + r);
    }
    size();
  }

  void line() => text('-' * columns);
  void feed(int n) => _raw([0x1B, 0x64, n]);

  /// Đẩy giấy và cắt (máy không có dao cắt sẽ bỏ qua lệnh này).
  void cut() {
    feed(3);
    _raw([0x1D, 0x56, 0x42, 0x00]);
  }

  /// In mã QR (lệnh GS ( k, máy in bill ESC/POS đời mới đều hỗ trợ).
  void qr(String data, {int size = 6}) {
    final d = latin1.encode(data);
    final n = d.length + 3;
    _raw([0x1D, 0x28, 0x6B, 4, 0, 0x31, 0x41, 0x32, 0x00]); // model 2
    _raw([0x1D, 0x28, 0x6B, 3, 0, 0x31, 0x43, size]); // cỡ ô
    _raw([0x1D, 0x28, 0x6B, 3, 0, 0x31, 0x45, 0x31]); // sửa lỗi mức M
    _raw([0x1D, 0x28, 0x6B, n & 0xFF, n >> 8, 0x31, 0x50, 0x30, ...d]);
    _raw([0x1D, 0x28, 0x6B, 3, 0, 0x31, 0x51, 0x30]); // in
    _raw([0x0A]);
  }

  /// Mở ngăn kéo đựng tiền nối với máy in.
  void openDrawer() => _raw([0x1B, 0x70, 0x00, 0x19, 0xFA]);
}

class ShopInfo {
  const ShopInfo({
    this.name = appName,
    this.address = '',
    this.phone = '',
    this.footer = 'Cảm ơn quý khách, hẹn gặp lại!',
    this.columns = 32,
    this.openDrawer = false,
    this.bankBin = '',
    this.bankAccount = '',
    this.bankHolder = '',
    this.dark = true,
  });

  /// In đậm cả phiếu (mặc định bật, tắt trong Cài đặt nếu máy in quá đậm).
  final bool dark;

  /// Tài khoản nhận chuyển khoản (in mã VietQR trên phiếu tạm tính).
  final String bankBin;
  final String bankAccount;
  final String bankHolder;
  bool get hasBank => bankBin.isNotEmpty && bankAccount.isNotEmpty;

  final String name;
  final String address;
  final String phone;
  final String footer;
  final int columns;
  final bool openDrawer;

  static ShopInfo fromSettings(Map<String, String> s) => ShopInfo(
    name: shopDisplayName(s['shop_name']),
    address: s['shop_address'] ?? '',
    phone: s['shop_phone'] ?? '',
    footer: s['receipt_footer'] ?? 'Cảm ơn quý khách, hẹn gặp lại!',
    columns: s['paper_width'] == '80' ? 48 : 32,
    openDrawer: s['open_drawer'] == '1',
    bankBin: s['bank_bin'] ?? '',
    bankAccount: s['bank_account'] ?? '',
    bankHolder: s['bank_holder'] ?? '',
    dark: s['print_dark'] != '0',
  );
}

const paymentLabels = {
  'cash': 'Tiền mặt',
  'transfer': 'CK ngân hàng',
  'momo': 'MoMo',
  'card': 'Thẻ',
};

/// Tạo nội dung phiếu tính tiền cho khách.
List<int> buildReceipt({
  required ShopInfo shop,
  required Order order,
  required List<OrderItem> items,
  String? staffName,
  bool provisional = false,
  int? guests,
  String? customer,
}) {
  final p = EscPos(columns: shop.columns, dark: shop.dark);
  String two(int v) => v.toString().padLeft(2, '0');
  final t = order.paidAt ?? order.createdAt;

  p.align('center');
  p.bold(true);
  p.size(big: true);
  p.text(shop.name);
  p.size();
  p.bold(false);
  if (shop.address.isNotEmpty) p.text(shop.address);
  if (shop.phone.isNotEmpty) p.text('DT: ${shop.phone}');
  p.line();
  p.bold(true);
  p.text(provisional ? 'PHIẾU TẠM TÍNH' : 'PHIẾU TÍNH TIỀN');
  p.bold(false);
  p.align('left');
  p.text('Số: ${order.code}');
  p.text(
    'Ngày: ${two(t.day)}/${two(t.month)}/${t.year} ${two(t.hour)}:${two(t.minute)}',
  );
  if (order.tableLabel != null) p.text('Bàn: ${order.tableLabel}');
  if (guests != null && guests > 1) p.text('Số khách: $guests');
  if (customer != null && customer.isNotEmpty) p.text('Khách hàng: $customer');
  if (staffName != null) p.text('Thu ngân: $staffName');
  p.line();
  for (final i in items) {
    p.row(i.productName, formatMoney(i.unitPrice * i.quantity));
    p.text('  ${i.quantity} x ${formatMoney(i.unitPrice)}');
    if (i.note != null && i.note!.isNotEmpty) p.text('  (${i.note})');
  }
  p.line();
  p.row('Tạm tính', formatMoney(order.subtotal));
  if (order.discount > 0) p.row('Giảm giá', '-${formatMoney(order.discount)}');
  p.bold(true);
  p.bigRow('TỔNG', formatMoney(order.total));
  p.bold(false);
  if (!provisional) {
    p.row(
      'Thanh toán',
      paymentLabels[order.paymentMethod] ?? order.paymentMethod ?? '',
    );
  }
  p.line();
  p.align('center');
  if (provisional && shop.hasBank && order.total > 0) {
    p.text('Quét mã để chuyển khoản');
    p.qr(
      VietQr.build(
        bin: shop.bankBin,
        account: shop.bankAccount,
        amount: order.total,
        info: removeDiacritics('${order.tableLabel ?? ''} ${order.code}'),
      ),
      size: shop.columns >= 48 ? 7 : 5,
    );
    p.text('${VietQr.bankName(shop.bankBin)} ${shop.bankAccount}');
    if (shop.bankHolder.isNotEmpty) p.text(shop.bankHolder.toUpperCase());
    p.line();
  }
  if (shop.footer.isNotEmpty) p.text(shop.footer);
  p.cut();
  if (!provisional && shop.openDrawer && order.paymentMethod == 'cash') {
    p.openDrawer();
  }
  return p.bytes;
}

/// Phiếu chốt ca: tiền mặt bán được, tiền đếm trong két, thừa / thiếu.
List<int> buildShiftClosing(
  ShopInfo shop,
  CashClosing c,
  String staffName, {
  List<(Expense, String)> items = const [],
  int momo = 0,
}) {
  final p = EscPos(columns: shop.columns, dark: shop.dark);
  String two(int v) => v.toString().padLeft(2, '0');
  String dt(DateTime t) =>
      '${two(t.day)}/${two(t.month)} ${two(t.hour)}:${two(t.minute)}';
  final expected = c.expected;
  final diff = c.diff;
  p.align('center');
  p.bold(true);
  p.text(shop.name);
  p.text('PHIẾU CHỐT CA');
  p.bold(false);
  p.align('left');
  p.text('Từ: ${dt(c.fromTime)}  Đến: ${dt(c.closedAt)}');
  p.text('Người chốt: $staffName');
  p.line();
  p.row('Số đơn', '${c.orderCount}');
  p.row('Tiền đầu ca', formatMoney(c.openingCash));
  p.row('Bán tiền mặt', formatMoney(c.cashSales));
  p.row('CK ngân hàng', formatMoney(c.transferSales - momo));
  p.row('MoMo', formatMoney(momo));
  p.row('Tổng doanh thu', formatMoney(c.cashSales + c.transferSales));
  p.line();
  final chi = items.where((x) => x.$1.kind == 'chi').toList();
  final thu = items.where((x) => x.$1.kind == 'thu').toList();
  if (chi.isNotEmpty) {
    p.text('CHI TRONG CA:');
    for (final (e, name) in chi) {
      p.row(
        '${two(e.at.hour)}:${two(e.at.minute)} ${e.category} ($name)',
        formatMoney(e.amount),
      );
    }
  }
  if (thu.isNotEmpty) {
    p.text('THU KHÁC:');
    for (final (e, name) in thu) {
      p.row(
        '${two(e.at.hour)}:${two(e.at.minute)} ${e.category} ($name)',
        formatMoney(e.amount),
      );
    }
  }
  if (c.otherIncome > 0) p.row('Tổng thu khác', formatMoney(c.otherIncome));
  p.row('Tổng chi', formatMoney(c.expenseTotal));
  p.line();
  p.row('Két phải có', formatMoney(expected));
  p.row('Đếm được', formatMoney(c.counted));
  p.bold(true);
  p.row(
    diff == 0 ? 'Khớp' : (diff > 0 ? 'Dư' : 'Thiếu'),
    formatMoney(diff.abs()),
  );
  p.bold(false);
  p.row('Rút nộp chủ quán', formatMoney(c.withdrawn));
  p.row('Để lại két', formatMoney(c.counted - c.withdrawn));
  p.line();
  p.text('TỔNG KẾT CA:');
  p.row('Tiền mặt trong két', formatMoney(c.counted));
  p.row('CK ngân hàng', formatMoney(c.transferSales - momo));
  p.row('MoMo', formatMoney(momo));
  p.bigRow('TỔNG TIỀN CA', formatMoney(c.totalMoney));
  if ((c.note ?? '').isNotEmpty) p.text('Ghi chú: ${c.note}');
  p.line();
  p.text('Ký tên:');
  p.feed(2);
  p.cut();
  return p.bytes;
}

/// Phiếu in thử để kiểm tra máy in.
List<int> buildTestPage(ShopInfo shop) {
  final p = EscPos(columns: shop.columns, dark: shop.dark);
  p.align('center');
  p.bold(true);
  p.text(shop.name);
  p.bold(false);
  p.text('In thử thành công');
  p.line();
  p.align('left');
  p.row('Cà phê sữa đá', formatMoney(25000));
  p.cut();
  return p.bytes;
}

/// Một tem dán ly: món nào, của bàn nào, ly thứ mấy.
class CupLabel {
  const CupLabel({
    required this.product,
    required this.table,
    required this.index,
    required this.count,
    required this.time,
    this.note,
  });
  final String product;
  final String table;
  final int index; // ly thứ mấy (1..count)
  final int count; // tổng số ly của đơn
  final DateTime time;
  final String? note;

  Map<String, dynamic> toJson() => {
    'product': product,
    'table': table,
    'index': index,
    'count': count,
    'time': time.toUtc().toIso8601String(),
    'note': note,
  };

  static CupLabel fromJson(Map<String, dynamic> j) => CupLabel(
    product: j['product'] as String? ?? '',
    table: j['table'] as String? ?? '',
    index: (j['index'] as num?)?.toInt() ?? 1,
    count: (j['count'] as num?)?.toInt() ?? 1,
    time:
        DateTime.tryParse(j['time'] as String? ?? '')?.toLocal() ??
        DateTime.now(),
    note: j['note'] as String?,
  );
}

/// Tem dán ly bằng lệnh ESC/POS (máy in hóa đơn hoặc máy in tem chạy ESC/POS):
/// mỗi tem một lần cắt.
List<int> buildCupLabelsEscPos(ShopInfo shop, List<CupLabel> labels) {
  final p = EscPos(columns: shop.columns, dark: shop.dark);
  String two(int v) => v.toString().padLeft(2, '0');
  for (final l in labels) {
    p.align('left');
    p.row(shop.name, '${l.index}/${l.count}');
    p.bold(true);
    p.size(big: true);
    p.text(l.product);
    p.size();
    p.bold(false);
    if (l.note != null && l.note!.isNotEmpty) p.text(l.note!);
    p.row(l.table, '${two(l.time.hour)}:${two(l.time.minute)}');
    p.cut();
  }
  return p.bytes;
}

/// Tem dán ly bằng lệnh TSPL (đa số máy in tem như Xprinter XP-350B/365B),
/// khổ tem rộng [widthMm] x cao [heightMm], khoảng hở 2mm.
List<int> buildCupLabelsTspl(
  ShopInfo shop,
  List<CupLabel> labels, {
  int widthMm = 40,
  int heightMm = 30,
}) {
  String two(int v) => v.toString().padLeft(2, '0');
  String clean(String s) => removeDiacritics(s).replaceAll('"', "'");
  // 8 chấm/mm (203 dpi). Font "2" ~ 12x20 chấm, font "3" ~ 16x24 chấm.
  final maxChars = (widthMm * 8 - 16) ~/ 16;
  List<String> wrap(String s) {
    final words = clean(s).split(' ');
    final lines = <String>[''];
    for (final w in words) {
      final cur = lines.last;
      if (cur.isEmpty) {
        lines[lines.length - 1] = w;
      } else if (cur.length + 1 + w.length <= maxChars) {
        lines[lines.length - 1] = '$cur $w';
      } else {
        lines.add(w);
      }
    }
    return lines.take(3).toList();
  }

  final b = StringBuffer();
  for (final l in labels) {
    b
      ..write('SIZE $widthMm mm,$heightMm mm\r\n')
      ..write('GAP 2 mm,0 mm\r\n')
      ..write('DIRECTION 1\r\n')
      ..write('CLS\r\n')
      ..write('TEXT 8,8,"2",0,1,1,"${clean(shop.name)}"\r\n')
      ..write(
        'TEXT ${widthMm * 8 - 70},8,"2",0,1,1,"${l.index}/${l.count}"\r\n',
      );
    var y = 40;
    for (final line in wrap(l.product)) {
      b.write('TEXT 8,$y,"3",0,1,1,"$line"\r\n');
      y += 30;
    }
    if (l.note != null && l.note!.isNotEmpty) {
      b.write('TEXT 8,$y,"2",0,1,1,"${clean(l.note!)}"\r\n');
    }
    final bottom = heightMm * 8 - 32;
    b
      ..write('TEXT 8,$bottom,"2",0,1,1,"${clean(l.table)}"\r\n')
      ..write(
        'TEXT ${widthMm * 8 - 80},$bottom,"2",0,1,1,"${two(l.time.hour)}:${two(l.time.minute)}"\r\n',
      )
      ..write('PRINT 1,1\r\n');
  }
  return latin1.encode(b.toString());
}
