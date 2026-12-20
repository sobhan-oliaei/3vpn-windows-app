// ignore_for_file: deprecated_member_use
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import 'desktop_shell.dart';
import 'vpn_controller.dart';

/// Windows shell: a phone-sized window plus a system-tray icon.
/// Closing the window hides it to the tray (the tunnel keeps
/// running); real exit is the tray menu's «خروج», which disconnects
/// first so the system proxy and core process are cleaned up.
class WindowsDesktopShell
    with TrayListener, WindowListener
    implements DesktopShell {
  VpnController? _controller;
  bool _menuBusy = false;

  @override
  Future<void> init(
    VpnController controller, {
    required bool startMinimized,
  }) async {
    _controller = controller;
    await windowManager.ensureInitialized();
    const options = WindowOptions(
      size: Size(460, 820),
      minimumSize: Size(400, 640),
      center: true,
      title: '3vpn',
      backgroundColor: Color(0xFF04071A),
    );
    await windowManager.waitUntilReadyToShow(options, () async {
      if (!startMinimized) {
        await windowManager.show();
        await windowManager.focus();
      }
    });
    await windowManager.setPreventClose(true);
    windowManager.addListener(this);

    trayManager.addListener(this);
    await trayManager.setIcon('assets/images/tray_icon.ico');
    await trayManager.setToolTip('3vpn');
    await _rebuildMenu();
    controller.addListener(_onControllerChanged);
  }

  void _onControllerChanged() {
    unawaited(_rebuildMenu());
  }

  Future<void> _rebuildMenu() async {
    if (_menuBusy) return;
    _menuBusy = true;
    try {
      final controller = _controller;
      final connected = controller?.isConnected ?? false;
      final connecting = controller?.isConnecting ?? false;
      await trayManager.setToolTip(connected ? '3vpn — متصل' : '3vpn — قطع');
      await trayManager.setContextMenu(
        Menu(
          items: [
            MenuItem(
              key: 'toggle',
              label:
                  connecting
                      ? 'در حال اتصال…'
                      : connected
                      ? 'قطع اتصال'
                      : 'اتصال',
              disabled: connecting || !(controller?.hasSubscription ?? false),
            ),
            MenuItem(key: 'show', label: 'نمایش پنجره'),
            MenuItem.separator(),
            MenuItem(key: 'exit', label: 'خروج'),
          ],
        ),
      );
    } catch (_) {
      // Tray failures must never take the app down.
    } finally {
      _menuBusy = false;
    }
  }

  Future<void> _showWindow() async {
    await windowManager.show();
    await windowManager.focus();
  }

  Future<void> _exit() async {
    final controller = _controller;
    try {
      if (controller != null &&
          (controller.isConnected || controller.isConnecting)) {
        await controller.toggleConnection();
      }
    } catch (_) {}
    controller?.removeListener(_onControllerChanged);
    trayManager.removeListener(this);
    windowManager.removeListener(this);
    await trayManager.destroy();
    await windowManager.destroy();
    exit(0);
  }

  @override
  void onWindowClose() {
    // Close button = hide to tray; the tunnel keeps running.
    unawaited(windowManager.hide());
  }

  @override
  void onTrayIconMouseDown() {
    unawaited(_showWindow());
  }

  @override
  void onTrayIconRightMouseDown() {
    unawaited(trayManager.popUpContextMenu());
  }

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    switch (menuItem.key) {
      case 'toggle':
        final controller = _controller;
        if (controller != null) unawaited(controller.toggleConnection());
      case 'show':
        unawaited(_showWindow());
      case 'exit':
        unawaited(_exit());
    }
  }

  @override
  Future<void> dispose() async {
    _controller?.removeListener(_onControllerChanged);
    trayManager.removeListener(this);
    windowManager.removeListener(this);
    await trayManager.destroy();
  }
}
