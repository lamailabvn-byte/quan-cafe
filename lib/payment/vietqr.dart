/// Mã QR chuyển khoản theo chuẩn VietQR (NAPAS / EMVCo). Mọi app ngân hàng ở
/// Việt Nam quét được, tự điền sẵn số tài khoản, số tiền và nội dung.
class VietQr {
  /// Ngân hàng hay dùng: (mã BIN, tên ngắn).
  static const banks = <(String, String)>[
    ('970436', 'Vietcombank'),
    ('970415', 'VietinBank'),
    ('970418', 'BIDV'),
    ('970405', 'Agribank'),
    ('970407', 'Techcombank'),
    ('970422', 'MB Bank'),
    ('970416', 'ACB'),
    ('970432', 'VPBank'),
    ('970423', 'TPBank'),
    ('970403', 'Sacombank'),
    ('970441', 'VIB'),
    ('970443', 'SHB'),
    ('970437', 'HDBank'),
    ('970448', 'OCB'),
    ('970426', 'MSB'),
    ('970440', 'SeABank'),
    ('970431', 'Eximbank'),
    ('970449', 'LPBank'),
    ('970454', 'BVBank (Bản Việt)'),
    ('970428', 'Nam A Bank'),
  ];

  /// Ví MoMo nhận tiền qua tài khoản ảo ở BVBank (Bản Việt).
  static const momoBin = '970454';

  static String bankName(String bin) =>
      banks.where((b) => b.$1 == bin).firstOrNull?.$2 ?? bin;

  static String _f(String id, String v) =>
      '$id${v.length.toString().padLeft(2, '0')}$v';

  /// Nội dung chuyển khoản: chỉ chữ không dấu, số, khoảng trắng (tối đa 25 ký tự).
  static String cleanInfo(String s) {
    final t = s.replaceAll(RegExp(r'[^A-Za-z0-9 ]'), '').trim();
    return t.length > 25 ? t.substring(0, 25) : t;
  }

  static String build({
    required String bin,
    required String account,
    int? amount,
    String? info,
  }) {
    final acc = account.replaceAll(RegExp(r'\s'), '');
    final merchant =
        _f('00', 'A000000727') +
        _f('01', _f('00', bin) + _f('01', acc)) +
        _f('02', 'QRIBFTTA');
    final add = (info == null || cleanInfo(info).isEmpty)
        ? ''
        : _f('62', _f('08', cleanInfo(info)));
    final body =
        _f('00', '01') +
        _f('01', amount != null && amount > 0 ? '12' : '11') +
        _f('38', merchant) +
        _f('53', '704') +
        (amount != null && amount > 0 ? _f('54', '$amount') : '') +
        _f('58', 'VN') +
        add +
        '6304';
    return body + crc16(body);
  }

  /// CRC-16/CCITT-FALSE, in ra 4 chữ số hex viết hoa.
  static String crc16(String s) {
    var crc = 0xFFFF;
    for (final c in s.codeUnits) {
      crc ^= c << 8;
      for (var i = 0; i < 8; i++) {
        crc = (crc & 0x8000) != 0 ? ((crc << 1) ^ 0x1021) : (crc << 1);
        crc &= 0xFFFF;
      }
    }
    return crc.toRadixString(16).toUpperCase().padLeft(4, '0');
  }
}
