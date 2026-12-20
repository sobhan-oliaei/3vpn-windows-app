import 'dart:convert';

import 'package:sing_box/sing_box.dart';

import 'vpn_backend.dart';

/// Pure helpers for the Windows backend: subscription header parsing,
/// slim-core protocol filtering and sing-box configuration building.
/// Kept free of `dart:io` process/registry work so it is unit-testable
/// on any platform.

/// The latency-test endpoint, identical to Android: plain HTTP so the
/// measurement is not inflated by a second TLS handshake in the tunnel.
const windowsUrlTestUrl = 'http://www.gstatic.com/generate_204';

/// Protocols the slim core was built without (no QUIC, no WireGuard,
/// no TrustTunnel). A config containing them makes the core refuse to
/// start, so they are filtered out before building a configuration.
const unsupportedCoreProtocols = <String>{
  'hysteria',
  'hysteria2',
  'tuic',
  'wireguard',
  'amneziawg',
  'trusttunnel',
  'masque',
};

bool isSupportedBySlimCore(String protocol) =>
    !unsupportedCoreProtocols.contains(protocol.trim().toLowerCase());

/// Persian message when every server of a subscription uses a protocol
/// the slim core does not contain.
const allServersUnsupportedMessage =
    'سرورهای این اشتراک از پروتکلی استفاده می‌کنند که در این نسخه پشتیبانی نمی‌شود. '
    'با پشتیبانی 3vpn در تماس باشید.';

/// Metadata a panel sends in subscription response headers.
class SubscriptionMeta {
  const SubscriptionMeta({
    this.name,
    this.upload,
    this.download,
    this.total,
    this.expire,
    this.updateInterval,
    this.webPageUrl,
    this.supportUrl,
    this.announce,
  });

  final String? name;
  final int? upload;
  final int? download;
  final int? total;
  final DateTime? expire;
  final Duration? updateInterval;
  final String? webPageUrl;
  final String? supportUrl;
  final String? announce;
}

const _maxExpireSeconds = 4102444800; // 2100-01-01
const _maxUpdateIntervalHours = 24 * 30;

/// Parses the provider headers (`subscription-userinfo`,
/// `profile-title`, `profile-update-interval`, `profile-web-page-url`,
/// `support-url`, `announce`, `content-disposition`) exactly like the
/// Android plugin does. [header] returns a header by lower-case name.
SubscriptionMeta parseSubscriptionMeta(String? Function(String name) header) {
  final info = _userInfo(header('subscription-userinfo'));
  final interval = int.tryParse(
    header('profile-update-interval')?.trim() ?? '',
  );
  final expire = info['expire'] ?? 0;
  return SubscriptionMeta(
    name:
        _text(header('profile-title')) ??
        _fileName(header('content-disposition')),
    upload: info['upload'],
    download: info['download'],
    total: info['total'],
    expire:
        expire > 0 && expire < _maxExpireSeconds
            ? DateTime.fromMillisecondsSinceEpoch(expire * 1000)
            : null,
    updateInterval:
        interval != null && interval > 0 && interval <= _maxUpdateIntervalHours
            ? Duration(hours: interval)
            : null,
    webPageUrl: _nonEmpty(header('profile-web-page-url')),
    supportUrl: _nonEmpty(header('support-url')),
    announce: _text(header('announce')),
  );
}

Map<String, int> _userInfo(String? value) {
  final result = <String, int>{};
  if (value == null) return result;
  for (final part in value.split(RegExp('[;,]'))) {
    final eq = part.indexOf('=');
    if (eq < 0) continue;
    final key = part.substring(0, eq).trim().toLowerCase();
    final number = num.tryParse(part.substring(eq + 1).trim());
    if (number != null && number >= 0) result[key] = number.toInt();
  }
  return result;
}

/// A header value that may be `base64:<data>`.
String? _text(String? value) {
  final trimmed = _nonEmpty(value);
  if (trimmed == null) return null;
  if (trimmed.toLowerCase().startsWith('base64:')) {
    return _nonEmpty(_tryDecodeBase64(trimmed.substring(7)));
  }
  return trimmed;
}

String? _tryDecodeBase64(String value) {
  var normalized = value.trim().replaceAll('-', '+').replaceAll('_', '/');
  final remainder = normalized.length % 4;
  if (remainder != 0) normalized += '=' * (4 - remainder);
  try {
    return utf8.decode(base64Decode(normalized), allowMalformed: true);
  } on FormatException {
    return null;
  }
}

/// The file name of a `content-disposition` header, without a
/// subscription file extension.
String? _fileName(String? value) {
  if (value == null) return null;
  String? name;
  final extended = RegExp(
    r"filename\*\s*=\s*([^']*)'[^']*'([^;]+)",
    caseSensitive: false,
  ).firstMatch(value);
  if (extended != null) {
    name = _percentDecode(extended.group(2)!.trim());
  } else {
    final plain = RegExp(
      r'filename\s*=\s*("([^"]*)"|[^;]+)',
      caseSensitive: false,
    ).firstMatch(value);
    if (plain != null) name = (plain.group(2) ?? plain.group(1))!.trim();
  }
  name = name?.replaceFirst(
    RegExp(r'\.(ya?ml|txt|json|conf)$', caseSensitive: false),
    '',
  );
  return _nonEmpty(name);
}

String _percentDecode(String value) {
  try {
    return Uri.decodeComponent(value);
  } on ArgumentError {
    return value;
  } on FormatException {
    return value;
  }
}

String? _nonEmpty(String? value) {
  final trimmed = value?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

/// The tag [target] gets inside a generated configuration: its name,
/// de-duplicated with ` (2)`, ` (3)`, … against the reserved group
/// tags and earlier servers (mirrors the plugin's config builder).
String tagForServer(
  List<SingBoxServerConfig> servers,
  SingBoxServerConfig target,
) {
  const reserved = {
    SingBoxConfigBuilder.proxyTag,
    SingBoxConfigBuilder.autoTag,
    SingBoxConfigBuilder.directTag,
  };
  final used = <String>{};
  for (final server in servers) {
    if (!server.enabled) continue;
    var tag = server.name.isNotEmpty ? server.name : server.id;
    if (reserved.contains(tag) || used.contains(tag)) {
      var index = 2;
      while (used.contains('$tag ($index)')) {
        index++;
      }
      tag = '$tag ($index)';
    }
    used.add(tag);
    if (server.id == target.id) return tag;
  }
  return target.name;
}

/// Builds the complete sing-box configuration for one connection and
/// patches in the Windows runtime pieces the Android builder leaves
/// out: a listening Clash API on 127.0.0.1 with a per-run [clashSecret]
/// (statistics + server switching) and the cache file inside AppData.
///
/// In [VpnConnectionMode.tun] the TUN inbound (system stack, interface
/// name `3vpn`) captures everything and carries the latency-probe
/// routes; in [VpnConnectionMode.systemProxy] there is no TUN and a
/// `mixed` inbound listens on 127.0.0.1:[proxyPort] for the Windows
/// system proxy setting.
Map<String, dynamic> buildWindowsConfig({
  required List<SingBoxServerConfig> servers,
  required String selectedId,
  required VpnConnectionMode mode,
  required int clashPort,
  required String clashSecret,
  required String cacheFilePath,
  int proxyPort = 0,
}) {
  final enabled = servers.where((s) => s.enabled).toList();
  if (enabled.isEmpty) {
    throw const VpnUserException('سرور قابل استفاده‌ای پیدا نشد.');
  }
  final selected = enabled.firstWhere(
    (s) => s.id == selectedId,
    orElse: () => enabled.first,
  );
  final builder = SingBoxConfigBuilder(
    SingBoxConfigOptions(
      urlTestUrl: windowsUrlTestUrl,
      // The slim core has no gVisor; the system stack is used on
      // Windows exactly like on Android.
      tun: const SingBoxTunOptions(
        stack: SingBoxTunStack.system,
        interfaceName: '3vpn',
      ),
      inboundMode:
          mode == VpnConnectionMode.tun
              ? SingBoxInboundMode.tun
              : SingBoxInboundMode.proxyOnly,
      localProxy:
          mode == VpnConnectionMode.systemProxy
              ? SingBoxLocalProxy(port: proxyPort)
              : null,
    ),
  );
  final config = builder.build([
    for (final server in enabled) server.outbound!,
  ], selectedTag: tagForServer(enabled, selected));

  // Copy into Map<String, dynamic>: the builder's literal maps can
  // carry narrower value types (e.g. cache_file is Map<String, bool>).
  final experimental = Map<String, dynamic>.from(
    (config['experimental'] as Map?) ?? const {},
  );
  config['experimental'] = experimental;
  final clashApi = Map<String, dynamic>.from(
    (experimental['clash_api'] as Map?) ?? const {},
  );
  experimental['clash_api'] = clashApi;
  clashApi['external_controller'] = '127.0.0.1:$clashPort';
  clashApi['secret'] = clashSecret;
  final cacheFile = Map<String, dynamic>.from(
    (experimental['cache_file'] as Map?) ?? const {'enabled': true},
  );
  experimental['cache_file'] = cacheFile;
  cacheFile['path'] = cacheFilePath;
  return config;
}

/// Builds the temporary probe-core configuration used for ping while
/// disconnected or in system-proxy mode: one loopback `direct` inbound
/// per server forwarding to the test host through that server.
Map<String, dynamic> buildWindowsProbeConfig({
  required List<SingBoxServerConfig> servers,
  required List<int> ports,
}) {
  const builder = SingBoxConfigBuilder(
    SingBoxConfigOptions(urlTestUrl: windowsUrlTestUrl),
  );
  return builder.buildProbe([
    for (final server in servers) server.outbound!,
  ], ports: ports);
}
