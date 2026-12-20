/// Owner configuration for 3vpn.
///
/// Change these values before publishing a build for your own panel.
abstract final class AppConfig {
  static const String appName = '3vpn';
  static const String version = '1.0.4';

  /// Optional allow-list for subscription hosts.
  ///
  /// Only subscription URLs on exactly these hosts are accepted, so users
  /// can only use links issued by the owner's panel. Empty would accept
  /// any HTTPS subscription URL.
  static const List<String> allowedSubscriptionHosts = <String>[
    'p2iran.mofidshim.ir',
  ];

  /// Optional support / shop link shown in Settings. Leave empty to hide it
  /// (a `support-url` header from the subscription is used when present).
  static const String supportUrl = '';

  /// Sent as the User-Agent when downloading the subscription.
  /// Some panels choose the response format by User-Agent; if your panel
  /// needs a specific one, change it here.
  static const String subscriptionUserAgent = '3vpn/1.0.4 (Android)';

  /// Windows equivalent of [subscriptionUserAgent].
  static const String windowsSubscriptionUserAgent = '3vpn/1.0.4 (Windows)';

  /// How often the subscription is refreshed automatically.
  static const Duration autoUpdateInterval = Duration(hours: 12);

  static bool isAllowedSubscriptionUrl(Uri uri) {
    if (uri.scheme != 'https' && uri.scheme != 'http') return false;
    if (uri.host.isEmpty) return false;
    if (allowedSubscriptionHosts.isEmpty) return true;
    final host = uri.host.toLowerCase();
    return allowedSubscriptionHosts.any(
      (allowed) => host == allowed.toLowerCase(),
    );
  }
}
