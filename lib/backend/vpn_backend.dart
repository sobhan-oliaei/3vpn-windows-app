import 'dart:io';

import 'package:sing_box/sing_box.dart';

import 'android_backend.dart';
import 'windows_backend.dart';

/// How traffic is captured on desktop. Android always uses its VPN
/// (TUN) service and ignores this.
enum VpnConnectionMode {
  /// Virtual network adapter: every app's traffic goes through the
  /// tunnel. Needs administrator rights on Windows (UAC prompt).
  tun,

  /// Windows system proxy: only apps that honour the system proxy
  /// settings are tunnelled. No administrator rights needed.
  systemProxy,
}

/// An error whose [message] is already a user-facing Persian string.
/// The controller shows it as-is instead of mapping it.
class VpnUserException implements Exception {
  const VpnUserException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// The platform engine behind [VpnController]: subscription storage,
/// tunnel control, statistics and latency probes.
///
/// Android delegates to the sing_box plugin's native service; Windows
/// runs the bundled `sing-box.exe` as a child process and talks to its
/// Clash API. The UI only ever sees this interface, so the Android
/// behaviour stays exactly as it was.
abstract class VpnBackend {
  /// True on Windows, where desktop-only settings (connection mode,
  /// tray, autostart) apply.
  bool get isDesktop;

  /// One-time startup work (orphan cleanup, proxy restore, pending
  /// elevated connect). Safe to call once from the controller's load.
  Future<void> initialize();

  Stream<SingBoxConnectionState> get connectionStates;
  Stream<SingBoxConnectionStats> get connectionStats;
  SingBoxConnectionState get currentState;

  Future<List<SingBoxSubscription>> getSubscriptions();
  Future<SingBoxSubscription?> getSubscription(String id);

  /// Downloads and stores a new subscription. [headers] carries the
  /// device headers (`x-hwid`, `x-device-os`, `x-app-version`).
  Future<SingBoxSubscription> addSubscription(
    String url, {
    required String userAgent,
    required Map<String, String> headers,
    required Duration updateInterval,
  });

  Future<SingBoxSubscription> updateSubscription(String id);
  Future<void> removeSubscription(String id);
  Future<void> editSubscription(SingBoxSubscription subscription);

  Future<List<SingBoxServerConfig>> getServerConfigs();
  Future<SingBoxServerConfig?> getActiveServerConfig();
  Future<void> setActiveServerConfig(String? id);

  /// Connects with every server in one configuration (instant
  /// switching and in-tunnel ping both rely on that).
  Future<void> connect(
    List<SingBoxServerConfig> servers, {
    required String selectedId,
    required VpnConnectionMode mode,
  });

  Future<void> disconnect();

  /// Switches the selector outbound without dropping the tunnel.
  Future<void> selectOutbound(String groupTag, String outboundTag);

  /// Real through-tunnel latency (HTTP HEAD to the test endpoint),
  /// never a bare TCP handshake.
  Stream<SingBoxPingResult> pingServers(
    List<SingBoxServerConfig> servers, {
    required int concurrency,
    required Duration timeout,
  });

  Future<void> requestNotificationPermission();
  Future<void> openVpnSettings();

  /// Desktop only: start with Windows (minimized to the tray).
  Future<void> setAutoStart(bool enabled);

  Future<void> dispose();
}

/// The backend for the current platform.
VpnBackend createVpnBackend() =>
    Platform.isWindows ? WindowsBackend() : AndroidBackend();
