import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sing_box/sing_box.dart';

import 'app_config.dart';
import 'backend/vpn_backend.dart';
import 'server_filter.dart';

/// All VPN / subscription state for the UI.
///
/// The app intentionally supports exactly ONE subscription: the link the
/// owner gives the user. Raw config links (vless://, vmess://, ...) cannot
/// be added from the UI.
class VpnController extends ChangeNotifier {
  VpnController({VpnBackend? backend})
    : _backend = backend ?? createVpnBackend() {
    _stateSub = _backend.connectionStates.listen((state) {
      _connection = state;
      if (state.status == SingBoxConnectionStatus.disconnected &&
          state.error != null &&
          state.error!.isNotEmpty) {
        _lastError = friendlyError(state.error!);
      }
      notifyListeners();
    }, onError: (_) {});
    _statsSub = _backend.connectionStats.listen((stats) {
      _stats = stats;
      notifyListeners();
    }, onError: (_) {});
    _minuteTicker = Timer.periodic(const Duration(seconds: 30), (_) {
      // Keeps "remaining time" fresh while the app is open.
      if (subscription?.expire != null) notifyListeners();
    });
  }

  final VpnBackend _backend;

  /// True on Windows (desktop settings: mode, tray, autostart).
  bool get isDesktop => _backend.isDesktop;

  StreamSubscription<SingBoxConnectionState>? _stateSub;
  StreamSubscription<SingBoxConnectionStats>? _statsSub;
  StreamSubscription<SingBoxPingResult>? _pingSub;
  Timer? _minuteTicker;

  bool loading = true;
  bool busy = false; // importing / updating / deleting subscription
  bool pinging = false;
  String? _lastError;

  SingBoxSubscription? subscription;
  List<SingBoxServerConfig> servers = const [];
  String? selectedId;

  SingBoxConnectionState _connection = SingBoxConnectionState.initial;
  SingBoxConnectionStats _stats = SingBoxConnectionStats.empty;

  /// serverId -> latency ms (null value = measured but failed).
  final Map<String, int?> pings = {};
  final Set<String> pingingIds = {};

  bool sortByPing = true;
  bool autoPing = true;

  /// Desktop only: TUN (all traffic, needs admin) or system proxy.
  VpnConnectionMode connectionMode = VpnConnectionMode.tun;

  /// Desktop only: start with Windows, minimized to the tray.
  bool autoStart = false;

  SingBoxConnectionStatus get status => _connection.status;
  bool get isConnected => status == SingBoxConnectionStatus.connected;
  bool get isConnecting => status == SingBoxConnectionStatus.connecting;
  bool get isDisconnecting => status == SingBoxConnectionStatus.disconnecting;
  bool get hasSubscription => subscription != null;

  /// The subscription's own name as given by the panel (profile-title),
  /// e.g. "base1". Null when the panel did not provide a meaningful name.
  String? get subscriptionDisplayName {
    final sub = subscription;
    if (sub == null) return null;
    final name = sub.name.trim();
    if (name.isEmpty || name == 'اشتراک 3vpn') return null;
    final host = Uri.tryParse(sub.url)?.host.toLowerCase();
    if (host != null && name.toLowerCase() == host) return null;
    return name;
  }

  String? get lastError => _lastError;
  SingBoxConnectionStats get stats => _stats;
  Duration get sessionDuration => _connection.duration;

  SingBoxServerConfig? get selectedServer {
    for (final s in servers) {
      if (s.id == selectedId) return s;
    }
    return servers.isEmpty ? null : servers.first;
  }

  List<SingBoxServerConfig> get displayServers {
    final list = [...servers];
    if (sortByPing && pings.isNotEmpty) {
      list.sort((a, b) {
        final pa = pings[a.id];
        final pb = pings[b.id];
        if (pa == null && pb == null) return 0;
        if (pa == null) return 1;
        if (pb == null) return -1;
        return pa.compareTo(pb);
      });
    }
    return list;
  }

  String? get fastestServerId {
    String? bestId;
    int? best;
    pings.forEach((id, ms) {
      if (ms != null && (best == null || ms < best!)) {
        best = ms;
        bestId = id;
      }
    });
    return bestId;
  }

  bool get isExpired => subscription?.isExpired ?? false;
  bool get isTrafficExhausted {
    final remaining = subscription?.remaining;
    return remaining != null && remaining <= 0;
  }

  Future<void> load() async {
    loading = true;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      sortByPing = prefs.getBool('sortByPing') ?? true;
      autoPing = prefs.getBool('autoPing') ?? true;
      connectionMode =
          prefs.getString('connectionMode') == 'systemProxy'
              ? VpnConnectionMode.systemProxy
              : VpnConnectionMode.tun;
      autoStart = prefs.getBool('autoStart') ?? false;
      await _backend.initialize();

      var subs = await _backend.getSubscriptions();
      if (subs.length > 1) {
        // Keep only the most recently updated one (single-subscription app).
        subs.sort(
          (a, b) => (b.lastUpdated ?? DateTime(0)).compareTo(
            a.lastUpdated ?? DateTime(0),
          ),
        );
        for (final extra in subs.skip(1)) {
          await _backend.removeSubscription(extra.id);
        }
        subs = [subs.first];
      }
      subscription = subs.isEmpty ? null : subs.first;
      await _reloadServers();
      _connection = _backend.currentState;
    } catch (e) {
      _lastError = friendlyError(e);
    } finally {
      loading = false;
      notifyListeners();
    }
    if (hasSubscription && autoPing && servers.isNotEmpty) {
      unawaited(pingAll());
    }
    final sub = subscription;
    if (sub != null &&
        (sub.name.trim().isEmpty || sub.name.trim() == 'اشتراک 3vpn')) {
      // v1.0.0 stored a generic name; fetch the panel's own name once.
      unawaited(_refreshSubscriptionName(sub.id));
    }
  }

  Future<void> _refreshSubscriptionName(String id) async {
    if (busy) return;
    try {
      final sub = await _backend.getSubscription(id);
      if (sub == null) return;
      await _backend.editSubscription(sub.copyWith(name: ''));
      subscription = await _backend.updateSubscription(id);
      await _reloadServers();
      notifyListeners();
      if (autoPing && servers.isNotEmpty) {
        unawaited(pingAll());
      }
    } catch (_) {
      // Keep the old servers; the name is retried on next launch.
    }
  }

  Future<void> _reloadServers() async {
    final sub = subscription;
    if (sub == null) {
      servers = const [];
      selectedId = null;
      return;
    }
    final all = await _backend.getServerConfigs();
    final mine = all.where((s) => s.subscriptionId == sub.id).toList();
    // Drop placeholder entries some panels insert (e.g. a SOCKS node named
    // after the subscription itself); keep everything if that would
    // leave the list empty.
    final real =
        mine
            .where(
              (s) =>
                  !isPlaceholderServer(
                    name: s.name,
                    protocol: s.protocol,
                    server: s.server,
                    subscriptionName: subscriptionDisplayName,
                  ),
            )
            .toList();
    servers = real.isEmpty ? mine : real;
    final active = await _backend.getActiveServerConfig();
    if (active != null && servers.any((s) => s.id == active.id)) {
      selectedId = active.id;
    } else if (servers.isNotEmpty) {
      selectedId = servers.first.id;
      await _backend.setActiveServerConfig(selectedId);
    } else {
      selectedId = null;
    }
  }

  Future<String> _deviceId() async {
    final prefs = await SharedPreferences.getInstance();
    var id = prefs.getString('deviceId');
    if (id == null || id.isEmpty) {
      final random = Random.secure();
      id =
          List.generate(
            16,
            (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
          ).join();
      await prefs.setString('deviceId', id);
    }
    return id;
  }

  /// Adds (or replaces) the subscription. Returns an error message in
  /// Persian, or null on success.
  Future<String?> importSubscription(String rawUrl) async {
    final url = rawUrl.trim();
    final uri = Uri.tryParse(url);
    if (uri == null || uri.host.isEmpty) {
      return 'لینک اشتراک معتبر نیست. لینک کامل را وارد کنید.';
    }
    if (uri.scheme != 'https' && uri.scheme != 'http') {
      return 'فقط لینک اشتراک (با https://) قابل قبول است.';
    }
    if (!AppConfig.isAllowedSubscriptionUrl(uri)) {
      return 'این لینک مربوط به سرویس 3vpn نیست.';
    }
    if (busy) return null;
    busy = true;
    _lastError = null;
    notifyListeners();
    try {
      final deviceId = await _deviceId();
      final created = await _backend.addSubscription(
        url,
        // No name: the panel's profile-title becomes the subscription name.
        userAgent:
            isDesktop
                ? AppConfig.windowsSubscriptionUserAgent
                : AppConfig.subscriptionUserAgent,
        headers: {
          'x-hwid': deviceId,
          'x-device-os': isDesktop ? 'Windows' : 'Android',
          'x-app-version': AppConfig.version,
        },
        updateInterval: AppConfig.autoUpdateInterval,
      );
      // Remove any previous subscription only after the new one succeeded,
      // so a bad link never wipes a working subscription.
      final others =
          (await _backend.getSubscriptions())
              .where((s) => s.id != created.id)
              .toList();
      for (final other in others) {
        await _backend.removeSubscription(other.id);
      }
      subscription = created;
      pings.clear();
      await _reloadServers();
      if (servers.isEmpty) {
        return 'در این اشتراک سرور قابل استفاده‌ای پیدا نشد.';
      }
      return null;
    } catch (e) {
      return friendlyError(e);
    } finally {
      busy = false;
      notifyListeners();
      if (hasSubscription && autoPing && servers.isNotEmpty) {
        unawaited(pingAll(selectFastestWhenDone: !isConnected));
      }
    }
  }

  /// Refreshes servers + traffic/expiry from the subscription URL.
  Future<String?> updateSubscription() async {
    final sub = subscription;
    if (sub == null || busy) return null;
    busy = true;
    notifyListeners();
    try {
      subscription = await _backend.updateSubscription(sub.id);
      await _reloadServers();
      return null;
    } catch (e) {
      // Refresh stored metadata (lastError) without losing old servers.
      subscription = await _backend.getSubscription(sub.id) ?? sub;
      return friendlyError(e);
    } finally {
      busy = false;
      notifyListeners();
      if (autoPing && servers.isNotEmpty) {
        unawaited(pingAll());
      }
    }
  }

  Future<String?> deleteSubscription() async {
    final sub = subscription;
    if (sub == null || busy) return null;
    busy = true;
    notifyListeners();
    try {
      if (status.isActive) {
        await _backend.disconnect();
      }
      await _backend.removeSubscription(sub.id);
      subscription = null;
      servers = const [];
      selectedId = null;
      pings.clear();
      return null;
    } catch (e) {
      return friendlyError(e);
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> selectServer(SingBoxServerConfig server) async {
    if (selectedId == server.id) return;
    selectedId = server.id;
    notifyListeners();
    await _backend.setActiveServerConfig(server.id);
    if (isConnected) {
      try {
        await _backend.selectOutbound(
          SingBoxConfigBuilder.proxyTag,
          _tagFor(server),
        );
      } catch (_) {
        // Fall back to a full reconnect with the new selection.
        try {
          await _backend.connect(
            servers,
            selectedId: server.id,
            mode: connectionMode,
          );
        } catch (e) {
          _lastError = friendlyError(e);
          notifyListeners();
        }
      }
    }
  }

  /// Tag used inside the generated sing-box config (mirrors the plugin:
  /// server name, de-duplicated with " (2)", " (3)", ...).
  String _tagFor(SingBoxServerConfig target) {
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

  Future<String?> toggleConnection() async {
    if (status.isActive) {
      try {
        await _backend.disconnect();
        return null;
      } catch (e) {
        return friendlyError(e);
      }
    }
    final server = selectedServer;
    if (server == null) return 'ابتدا لینک اشتراک را وارد کنید.';
    if (isExpired) {
      return 'اشتراک شما منقضی شده است. برای تمدید با پشتیبانی در تماس باشید.';
    }
    if (isTrafficExhausted) {
      return 'حجم اشتراک شما تمام شده است.';
    }
    _lastError = null;
    notifyListeners();
    try {
      await _backend.requestNotificationPermission();
    } catch (_) {
      // Notification permission is optional.
    }
    try {
      // All servers go into one config: instant switching + ping while
      // connected both work this way.
      await _backend.connect(
        servers,
        selectedId: server.id,
        mode: connectionMode,
      );
      return null;
    } catch (e) {
      _lastError = friendlyError(e);
      notifyListeners();
      return _lastError;
    }
  }

  Future<void> pingAll({bool selectFastestWhenDone = false}) async {
    if (pinging || servers.isEmpty) return;
    pinging = true;
    notifyListeners();
    // Two rounds, keeping the best result per server: the first round
    // warms up DNS/TLS sessions, the second is closer to steady state.
    // Low concurrency avoids inflating results on mobile data.
    for (var round = 0; round < 2; round++) {
      await _pingRound();
    }
    pinging = false;
    pingingIds.clear();
    notifyListeners();
    if (selectFastestWhenDone && !isConnected) {
      final fastest = fastestServerId;
      if (fastest != null && fastest != selectedId) {
        final server = servers.where((s) => s.id == fastest).firstOrNull;
        if (server != null) await selectServer(server);
      }
    }
  }

  Future<void> _pingRound() async {
    pingingIds
      ..clear()
      ..addAll(servers.map((s) => s.id));
    notifyListeners();
    final completer = Completer<void>();
    _pingSub = _backend
        .pingServers(
          servers,
          concurrency: 3,
          timeout: const Duration(seconds: 6),
        )
        .listen(
          (result) {
            final id = result.serverId;
            if (id == null) return;
            if (result.success) {
              final previous = pings[id];
              if (previous == null || result.ping < previous) {
                pings[id] = result.ping;
              }
            } else if (!pings.containsKey(id)) {
              pings[id] = null;
            }
            pingingIds.remove(id);
            notifyListeners();
          },
          onError: (_) {},
          onDone: () {
            if (!completer.isCompleted) completer.complete();
          },
        );
    await completer.future;
  }

  Future<void> setSortByPing(bool value) async {
    sortByPing = value;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('sortByPing', value);
  }

  Future<void> setAutoPing(bool value) async {
    autoPing = value;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('autoPing', value);
  }

  /// Desktop only. Switching while connected reconnects in the new
  /// mode so the change takes effect immediately.
  Future<String?> setConnectionMode(VpnConnectionMode mode) async {
    if (mode == connectionMode) return null;
    connectionMode = mode;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('connectionMode', mode.name);
    if (isConnected || isConnecting) {
      await _backend.disconnect();
      return toggleConnection();
    }
    return null;
  }

  /// Desktop only: start with Windows (minimized to the tray).
  Future<void> setAutoStart(bool value) async {
    autoStart = value;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('autoStart', value);
    await _backend.setAutoStart(value);
  }

  /// Android only: system VPN settings (Always-on / kill switch).
  Future<void> openVpnSettings() => _backend.openVpnSettings();

  void clearError() {
    _lastError = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _stateSub?.cancel();
    _statsSub?.cancel();
    _pingSub?.cancel();
    _minuteTicker?.cancel();
    unawaited(_backend.dispose());
    super.dispose();
  }
}

/// Maps technical errors to short Persian messages for end users.
String friendlyError(Object error) {
  if (error is VpnUserException) return error.message;
  final text = error.toString();
  final lower = text.toLowerCase();
  if (error is SingBoxPermissionException ||
      lower.contains('permission') && lower.contains('vpn')) {
    return 'مجوز VPN داده نشد. برای اتصال باید اجازه را تأیید کنید.';
  }
  if (lower.contains('no supported servers') || lower.contains('no servers')) {
    return 'در این اشتراک سرور قابل استفاده‌ای پیدا نشد.';
  }
  if (lower.contains('invalid url')) {
    return 'لینک اشتراک معتبر نیست.';
  }
  if (lower.contains('404')) {
    return 'اشتراک پیدا نشد (۴۰۴). لینک را بررسی کنید یا با پشتیبانی تماس بگیرید.';
  }
  if (lower.contains('401') || lower.contains('403')) {
    return 'دسترسی به اشتراک رد شد. ممکن است اشتراک منقضی یا غیرفعال شده باشد.';
  }
  if (lower.contains('socketexception') ||
      lower.contains('failed host lookup') ||
      lower.contains('network is unreachable') ||
      lower.contains('connection refused') ||
      lower.contains('timed out') ||
      lower.contains('timeout')) {
    return 'اتصال به اینترنت برقرار نیست یا سرور اشتراک پاسخ نمی‌دهد. دوباره تلاش کنید.';
  }
  if (lower.contains('certificate') || lower.contains('handshake')) {
    return 'خطای امنیتی در اتصال به سرور اشتراک (گواهی SSL).';
  }
  if (error is SingBoxSubscriptionException) {
    return 'دریافت اشتراک ناموفق بود. لینک و اینترنت خود را بررسی کنید.';
  }
  if (error is SingBoxConfigException) {
    return 'کانفیگ این سرور معتبر نیست. سرور دیگری را انتخاب یا اشتراک را به‌روزرسانی کنید.';
  }
  if (error is SingBoxException) {
    return 'اتصال برقرار نشد. سرور دیگری را امتحان کنید یا اشتراک را به‌روزرسانی کنید.';
  }
  return 'خطایی رخ داد. دوباره تلاش کنید.';
}
