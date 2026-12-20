import 'package:shamsi_date/shamsi_date.dart';

const _faDigits = ['۰', '۱', '۲', '۳', '۴', '۵', '۶', '۷', '۸', '۹'];

/// Converts Latin digits (and the decimal point) to Persian digits.
String fa(String input) {
  final buffer = StringBuffer();
  for (final ch in input.split('')) {
    final code = ch.codeUnitAt(0);
    if (code >= 48 && code <= 57) {
      buffer.write(_faDigits[code - 48]);
    } else if (ch == '.') {
      buffer.write('٫');
    } else {
      buffer.write(ch);
    }
  }
  return buffer.toString();
}

String faNum(num value, {int decimals = 0}) =>
    fa(value.toStringAsFixed(decimals));

String _trim(double value) {
  if (value >= 100) return value.toStringAsFixed(0);
  if (value >= 10) return value.toStringAsFixed(1);
  return value.toStringAsFixed(2);
}

/// Human readable byte size in Persian, e.g. «۱۲٫۵ گیگابایت».
String formatBytes(int? bytes) {
  if (bytes == null) return 'نامشخص';
  if (bytes < 0) return '۰ بایت';
  const units = ['بایت', 'کیلوبایت', 'مگابایت', 'گیگابایت', 'ترابایت'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  final text = unit == 0 ? value.toStringAsFixed(0) : _trim(value);
  return '${fa(text)} ${units[unit]}';
}

/// Short byte size for speed / session counters, e.g. «۱٫۲ MB».
String formatBytesShort(int bytes) {
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  final text = unit == 0 ? value.toStringAsFixed(0) : _trim(value);
  return '${fa(text)} ${units[unit]}';
}

String formatSpeed(int bytesPerSecond) =>
    '${formatBytesShort(bytesPerSecond)}/s';

String formatDuration(Duration d) {
  if (d.isNegative) d = Duration.zero;
  final h = d.inHours;
  final m = d.inMinutes.remainder(60);
  final s = d.inSeconds.remainder(60);
  String two(int v) => v.toString().padLeft(2, '0');
  return fa('${two(h)}:${two(m)}:${two(s)}');
}

/// Remaining subscription time, e.g. «۲۳ روز و ۴ ساعت» / «۵ ساعت و ۱۲ دقیقه».
String formatRemainingTime(DateTime? expire, {DateTime? now}) {
  if (expire == null) return 'نامحدود';
  final diff = expire.difference(now ?? DateTime.now());
  if (diff.isNegative || diff == Duration.zero) return 'منقضی شده';
  final days = diff.inDays;
  final hours = diff.inHours.remainder(24);
  final minutes = diff.inMinutes.remainder(60);
  if (days >= 1) {
    return hours > 0
        ? '${faNum(days)} روز و ${faNum(hours)} ساعت'
        : '${faNum(days)} روز';
  }
  if (diff.inHours >= 1) {
    return minutes > 0
        ? '${faNum(diff.inHours)} ساعت و ${faNum(minutes)} دقیقه'
        : '${faNum(diff.inHours)} ساعت';
  }
  return '${faNum(diff.inMinutes < 1 ? 1 : diff.inMinutes)} دقیقه';
}

/// Jalali (Shamsi) date, e.g. «۲۶ آذر ۱۴۰۵».
String formatJalaliDate(DateTime date) {
  final j = Jalali.fromDateTime(date.toLocal());
  final f = j.formatter;
  return fa('${f.d} ${f.mN} ${f.yyyy}');
}

/// Extracts a leading flag emoji from a server name, if present.
String? flagOf(String name) {
  final match = RegExp(
    r'[\u{1F1E6}-\u{1F1FF}]{2}',
    unicode: true,
  ).firstMatch(name);
  return match?.group(0);
}

/// Server name without a leading flag emoji / separators, for display.
String cleanServerName(String name) {
  var cleaned =
      name
          .replaceAll(RegExp(r'[\u{1F1E6}-\u{1F1FF}]{2}', unicode: true), '')
          .trim();
  cleaned = cleaned.replaceFirst(RegExp(r'^[\s\-_|•·:]+'), '').trim();
  return cleaned.isEmpty ? name.trim() : cleaned;
}

String protocolLabel(String protocol) {
  switch (protocol.toLowerCase()) {
    case 'vless':
      return 'VLESS';
    case 'vmess':
      return 'VMess';
    case 'trojan':
      return 'Trojan';
    case 'shadowsocks':
      return 'Shadowsocks';
    case 'hysteria2':
      return 'Hysteria2';
    case 'hysteria':
      return 'Hysteria';
    case 'tuic':
      return 'TUIC';
    case 'wireguard':
      return 'WireGuard';
    case 'anytls':
      return 'AnyTLS';
    case 'socks':
      return 'SOCKS';
    case 'http':
      return 'HTTP';
    default:
      return protocol.isEmpty ? 'سرور' : protocol.toUpperCase();
  }
}
