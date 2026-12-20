import 'package:sing_box/sing_box.dart';

import 'vpn_backend.dart';

/// Android backend: a thin pass-through to the sing_box plugin, whose
/// native VPN service owns the tunnel. Behaviour is unchanged from the
/// pre-Windows app.
class AndroidBackend implements VpnBackend {
  @override
  bool get isDesktop => false;

  @override
  Future<void> initialize() async {}

  @override
  Stream<SingBoxConnectionState> get connectionStates =>
      SingBox.instance.watchConnectionState();

  @override
  Stream<SingBoxConnectionStats> get connectionStats =>
      SingBox.instance.watchConnectionStats();

  @override
  SingBoxConnectionState get currentState => SingBox.instance.state;

  @override
  Future<List<SingBoxSubscription>> getSubscriptions() =>
      SingBox.instance.getSubscriptions();

  @override
  Future<SingBoxSubscription?> getSubscription(String id) =>
      SingBox.instance.getSubscription(id);

  @override
  Future<SingBoxSubscription> addSubscription(
    String url, {
    required String userAgent,
    required Map<String, String> headers,
    required Duration updateInterval,
  }) => SingBox.instance.addSubscription(
    url,
    userAgent: userAgent,
    headers: headers,
    updateInterval: updateInterval,
    autoUpdate: true,
  );

  @override
  Future<SingBoxSubscription> updateSubscription(String id) =>
      SingBox.instance.updateSubscription(id);

  @override
  Future<void> removeSubscription(String id) async {
    await SingBox.instance.removeSubscription(id);
  }

  @override
  Future<void> editSubscription(SingBoxSubscription subscription) async {
    await SingBox.instance.editSubscription(subscription);
  }

  @override
  Future<List<SingBoxServerConfig>> getServerConfigs() =>
      SingBox.instance.getServerConfigs();

  @override
  Future<SingBoxServerConfig?> getActiveServerConfig() =>
      SingBox.instance.getActiveServerConfig();

  @override
  Future<void> setActiveServerConfig(String? id) async {
    await SingBox.instance.setActiveServerConfig(id);
  }

  @override
  Future<void> connect(
    List<SingBoxServerConfig> servers, {
    required String selectedId,
    required VpnConnectionMode mode,
  }) => SingBox.instance.connectToServers(servers, selectedId: selectedId);

  @override
  Future<void> disconnect() => SingBox.instance.disconnect();

  @override
  Future<void> selectOutbound(String groupTag, String outboundTag) =>
      SingBox.instance.selectOutbound(groupTag, outboundTag);

  @override
  Stream<SingBoxPingResult> pingServers(
    List<SingBoxServerConfig> servers, {
    required int concurrency,
    required Duration timeout,
  }) => SingBox.instance.pingServers(
    servers,
    method: SingBoxPingMethod.proxyHead,
    concurrency: concurrency,
    timeout: timeout,
  );

  @override
  Future<void> requestNotificationPermission() async {
    await SingBox.instance.requestNotificationPermission();
  }

  @override
  Future<void> openVpnSettings() => SingBox.instance.openVpnSettings();

  @override
  Future<void> setAutoStart(bool enabled) async {}

  @override
  Future<void> dispose() async {}
}
