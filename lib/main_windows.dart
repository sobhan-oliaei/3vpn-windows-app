import 'dart:async';
import 'dart:io';

import 'desktop_shell_windows.dart';
import 'main.dart';

/// Windows entrypoint (built with `flutter build windows -t
/// lib/main_windows.dart`). Kept separate from `main.dart` so the
/// Android build never imports desktop-only plugins.
///
/// Arguments:
/// * `--minimized` — start hidden in the tray (autostart).
/// * `--connect` — this instance is the elevated relaunch for TUN;
///   wait briefly for the previous instance to exit and release the
///   single-instance lock. The backend connects via its pending
///   marker.
Future<void> main(List<String> args) async {
  final elevatedRelaunch = args.contains('--connect');
  if (!await _acquireSingleInstanceLock(wait: elevatedRelaunch)) {
    // Another 3vpn is already running (tray); do not start a second
    // core. The running instance stays in charge.
    exit(0);
  }
  await runThreeVpn(
    shell: WindowsDesktopShell(),
    startMinimized: args.contains('--minimized'),
  );
}

RandomAccessFile? _lockFile;

/// Single instance via an exclusive file lock in AppData. The lock is
/// held for the process lifetime and released by the OS on exit
/// (including crashes), so no stale-lock cleanup is needed.
Future<bool> _acquireSingleInstanceLock({required bool wait}) async {
  try {
    final appData = Platform.environment['APPDATA'];
    if (appData == null || appData.isEmpty) return true;
    final dir = Directory('$appData\\3vpn');
    await dir.create(recursive: true);
    final file = File('${dir.path}\\app.lock');
    final deadline = DateTime.now().add(
      wait ? const Duration(seconds: 15) : Duration.zero,
    );
    while (true) {
      try {
        _lockFile = await file.open(mode: FileMode.append);
        await _lockFile!.lock(FileLock.exclusive);
        return true;
      } on FileSystemException {
        await _lockFile?.close();
        _lockFile = null;
        if (DateTime.now().isAfter(deadline)) return false;
        await Future<void>.delayed(const Duration(milliseconds: 300));
      }
    }
  } catch (_) {
    // Locking must never prevent the app from opening.
    return true;
  }
}
