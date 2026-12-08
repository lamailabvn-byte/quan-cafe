import 'dart:convert';

import '../data/database.dart';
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
  EscPos({this.columns = 32});

  /// Số ký tự mỗi dòng: khổ 58mm = 32, khổ 80mm = 48.
  final int columns;
  final List<int> _bytes = [0x1B, 0x40]; // ESC @: khởi tạo

  List<int> get bytes => List.unmodifiable(_bytes);

  void _raw(List<int> b) => _bytes.addAll(b);

  void align(String a) =>
      _raw([0x1B, 0x61, a == 'center' ? 1 : (a == 'right' ? 2 : 0)]);
  void bold(bool on) => _raw([0x1B, 0x45, on ? 1 : 0]);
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

  void line() => text('-' * columns);
  void feed(int n) => _raw([0x1B, 0x64, n]);

  /// Đẩy giấy và cắt (máy không có dao cắt sẽ bỏ qua lệnh này).
  void cut() {
    feed(3);
    _raw([0x1D, 0x56, 0x42, 0x00]);
  }

  /// Mở ngăn kéo đựng tiền nối với máy in.
  void openDrawer() => _raw([0x1B, 0x70, 0x00, 0x19, 0xFA]);
}

class ShopInfo {
  const ShopInfo({
    this.name = 'Quán Cafe',
    this.address = '',
    this.phone = '',
    this.footer = 'Cảm ơn quý khách, hẹn gặp lại!',
    this.columns = 32,
    this.openDrawer = false,
  });

  final String name;
  final String address;
  final String phone;
  final String footer;
  final int columns;
  final bool openDrawer;

  static ShopInfo fromSettings(Map<String, String> s) => ShopInfo(
    name: s['shop_name'] ?? 'Quán Cafe',
    address: s['shop_address'] ?? '',
    phone: s['shop_phone'] ?? '',
    footer: s['receipt_footer'] ?? 'Cảm ơn quý khách, hẹn gặp lại!',
    columns: s['paper_width'] == '80' ? 48 : 32,
    openDrawer: s['open_drawer'] == '1',
  );
}

const paymentLabels = {
  'cash': 'Tiền mặt',
  'transfer': 'Chuyển khoản',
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
  final p = EscPos(columns: shop.columns);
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
  p.row('TỔNG CỘNG', formatMoney(order.total));
  p.bold(false);
  if (!provisional) {
    p.row(
      'Thanh toán',
      paymentLabels[order.paymentMethod] ?? order.paymentMethod ?? '',
    );
  }
  p.line();
  p.align('center');
  if (shop.footer.isNotEmpty) p.text(shop.footer);
  p.cut();
  if (!provisional && shop.openDrawer && order.paymentMethod == 'cash') {
    p.openDrawer();
  }
  return p.bytes;
}

/// Phiếu in thử để kiểm tra máy in.
List<int> buildTestPage(ShopInfo shop) {
  final p = EscPos(columns: shop.columns);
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
}

/// Tem dán ly bằng lệnh ESC/POS (máy in hóa đơn hoặc máy in tem chạy ESC/POS):
/// mỗi tem một lần cắt.
List<int> buildCupLabelsEscPos(ShopInfo shop, List<CupLabel> labels) {
  final p = EscPos(columns: shop.columns);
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
