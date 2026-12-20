import 'vpn_controller.dart';

/// Desktop window/tray integration, implemented only in the Windows
/// entrypoint (`main_windows.dart`) so the Android build never pulls
/// in desktop-only plugins.
abstract class DesktopShell {
  /// Sets up the window and tray around [controller].
  /// [startMinimized] hides the window into the tray at launch
  /// (autostart with Windows).
  Future<void> init(VpnController controller, {required bool startMinimized});

  Future<void> dispose();
}
