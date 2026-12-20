// Keep flutter/material for compatibility with Flutter >= 3.29
// (newer Flutter versions deprecate it in favour of material_ui).
// ignore_for_file: deprecated_member_use

import 'dart:async';
import 'dart:io' show Platform;
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_zxing/core.dart';
import 'package:sing_box/sing_box.dart';
import 'package:url_launcher/url_launcher.dart';

import 'app_config.dart';
import 'backend/vpn_backend.dart';
import 'desktop_shell.dart';
import 'format.dart';
import 'qr_scan_page.dart';
import 'vpn_controller.dart';

// ---------------------------------------------------------------------------
// Brand palette (from the AI-generated 3vpn logo / hero artwork)
// ---------------------------------------------------------------------------
const kBg = Color(0xFF04071A);
const kSurface = Color(0xFF0B1026);
const kSurface2 = Color(0xFF121936);
const kBorder = Color(0xFF232B52);
const kCyan = Color(0xFF22D3EE);
const kViolet = Color(0xFF8B5CF6);
const kGreen = Color(0xFF34D399);
const kAmber = Color(0xFFFBBF24);
const kRed = Color(0xFFF87171);
const kText = Color(0xFFF4F6FF);
const kMuted = Color(0xFF9AA3C7);

const kBrandGradient = LinearGradient(
  colors: [kCyan, Color(0xFF6366F1), kViolet],
  begin: Alignment.topRight,
  end: Alignment.bottomLeft,
);

Future<void> main() => runThreeVpn();

/// Shared entrypoint. Android uses [main]; Windows uses
/// `main_windows.dart`, which passes its tray/window [shell] so the
/// Android build never imports desktop-only plugins.
Future<void> runThreeVpn({
  DesktopShell? shell,
  bool startMinimized = false,
}) async {
  WidgetsFlutterBinding.ensureInitialized();
  final isWindows = Platform.isWindows;
  if (!isWindows) {
    await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        systemNavigationBarColor: kBg,
        systemNavigationBarIconBrightness: Brightness.light,
      ),
    );
  }
  // The sing_box plugin has no Windows implementation; the Windows
  // backend runs sing-box.exe itself. Never call SingBox.instance
  // on Windows.
  try {
    if (!isWindows) {
      await SingBox.instance.initialize(
        const SingBoxOptions(
          android: SingBoxAndroidOptions(
            notificationChannelId: 'threevpn_vpn',
            notificationChannelName: 'اتصال 3vpn',
            notificationTitle: '3vpn',
            notificationContent: 'اتصال امن برقرار است',
            notificationIcon: 'ic_vpn',
            stopActionTitle: 'قطع اتصال',
            sessionName: '3vpn',
          ),
        ),
      );
      SingBox.instance.subscriptionUserAgent = AppConfig.subscriptionUserAgent;
      // Real ping through the tunnel, but against a plain-HTTP endpoint so
      // the measurement is not inflated by a second TLS handshake to the
      // test server inside the tunnel.
      SingBox.instance.configOptions = const SingBoxConfigOptions(
        urlTestUrl: 'http://www.gstatic.com/generate_204',
        // The slim custom core is built without gVisor; use the
        // system stack.
        tun: SingBoxTunOptions(stack: SingBoxTunStack.system),
      );
    }
  } catch (_) {
    // The UI still opens; connection attempts will surface a friendly error.
  }
  final controller = VpnController();
  if (shell != null) {
    try {
      await shell.init(controller, startMinimized: startMinimized);
    } catch (_) {
      // Tray/window setup must not prevent the app from opening.
    }
  }
  runApp(ThreeVpnApp(controller: controller));
}

class ThreeVpnApp extends StatelessWidget {
  const ThreeVpnApp({super.key, required this.controller});

  final VpnController controller;

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.fromSeed(
      seedColor: kViolet,
      brightness: Brightness.dark,
      surface: kSurface,
    );
    return MaterialApp(
      title: AppConfig.appName,
      debugShowCheckedModeBanner: false,
      locale: const Locale('fa'),
      supportedLocales: const [Locale('fa'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorScheme: scheme,
        scaffoldBackgroundColor: kBg,
        fontFamily: 'Vazirmatn',
        textTheme: const TextTheme(
          bodyMedium: TextStyle(color: kText, height: 1.6),
          bodySmall: TextStyle(color: kMuted, height: 1.6),
        ),
        snackBarTheme: SnackBarThemeData(
          backgroundColor: kSurface2,
          contentTextStyle: const TextStyle(
            fontFamily: 'Vazirmatn',
            color: kText,
            height: 1.6,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: kBorder),
          ),
          behavior: SnackBarBehavior.floating,
        ),
        bottomSheetTheme: const BottomSheetThemeData(
          backgroundColor: kSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: kBg.withValues(alpha: 0.55),
          hintStyle: const TextStyle(color: kMuted),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 16,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: const BorderSide(color: kBorder),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: const BorderSide(color: kBorder),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: const BorderSide(color: kCyan, width: 1.4),
          ),
        ),
      ),
      home: HomePage(controller: controller),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.controller});

  final VpnController controller;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  VpnController get controller => widget.controller;

  @override
  void initState() {
    super.initState();
    unawaited(controller.load());
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _toggle() async {
    HapticFeedback.mediumImpact();
    final error = await controller.toggleConnection();
    if (error != null) _snack(error);
  }

  Future<void> _update() async {
    final wasConnected = controller.isConnected;
    final error = await controller.updateSubscription();
    if (error != null) {
      _snack(error);
    } else {
      _snack(
        wasConnected
            ? 'اشتراک به‌روزرسانی شد. برای اعمال سرورهای جدید، یک‌بار قطع و وصل کنید.'
            : 'اشتراک به‌روزرسانی شد ✓',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        // On a wide desktop window keep the phone-like column centred.
        final width = MediaQuery.sizeOf(context).width;
        final sidePadding = width > 600 ? (width - 560) / 2 : 20.0;
        return Scaffold(
          body: Stack(
            children: [
              const _Background(),
              SafeArea(
                child:
                    controller.loading
                        ? const Center(
                          child: CircularProgressIndicator(color: kCyan),
                        )
                        : RefreshIndicator(
                          color: kCyan,
                          backgroundColor: kSurface2,
                          onRefresh: () async {
                            if (controller.hasSubscription) await _update();
                          },
                          child: ListView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            padding: EdgeInsets.fromLTRB(
                              sidePadding,
                              12,
                              sidePadding,
                              32,
                            ),
                            children: [
                              _Header(
                                controller: controller,
                                onUpdate: _update,
                                onSettings: () => _showSettings(context),
                              ),
                              const SizedBox(height: 8),
                              if (!controller.hasSubscription)
                                _Onboarding(
                                  controller: controller,
                                  onSnack: _snack,
                                )
                              else ...[
                                _ConnectSection(
                                  controller: controller,
                                  onToggle: _toggle,
                                ),
                                const SizedBox(height: 20),
                                _SubscriptionCard(
                                  controller: controller,
                                  onUpdate: _update,
                                ),
                                const SizedBox(height: 24),
                                _ServersHeader(controller: controller),
                                const SizedBox(height: 12),
                                if (controller.servers.isEmpty)
                                  const _EmptyServers()
                                else
                                  for (final server
                                      in controller.displayServers) ...[
                                    _ServerTile(
                                      controller: controller,
                                      server: server,
                                      onTap: () async {
                                        HapticFeedback.selectionClick();
                                        await controller.selectServer(server);
                                      },
                                    ),
                                    const SizedBox(height: 10),
                                  ],
                                const SizedBox(height: 8),
                                const _FooterNote(),
                              ],
                            ],
                          ),
                        ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _showSettings(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder:
          (sheetContext) => AnimatedBuilder(
            animation: controller,
            builder:
                (context, _) => _SettingsSheet(
                  controller: controller,
                  onSnack: _snack,
                  onReplace: () {
                    Navigator.of(sheetContext).pop();
                    _showImportSheet(context);
                  },
                ),
          ),
    );
  }

  void _showImportSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder:
          (sheetContext) => Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(sheetContext).viewInsets.bottom,
            ),
            child: _ImportForm(
              controller: controller,
              title: 'تعویض لینک اشتراک',
              buttonLabel: 'ثبت اشتراک جدید',
              onDone: (error) {
                if (error == null) {
                  Navigator.of(sheetContext).pop();
                  _snack('اشتراک جدید ثبت شد ✓');
                } else {
                  _snack(error);
                }
              },
            ),
          ),
    );
  }
}

class _Background extends StatelessWidget {
  const _Background();

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xFF070B24), kBg, Color(0xFF0A0620)],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
          ),
        ),
        Positioned(
          top: -140,
          right: -80,
          child: _Glow(color: kCyan.withValues(alpha: 0.20), size: 320),
        ),
        Positioned(
          top: 220,
          left: -120,
          child: _Glow(color: kViolet.withValues(alpha: 0.22), size: 340),
        ),
      ],
    );
  }
}

class _Glow extends StatelessWidget {
  const _Glow({required this.color, required this.size});
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(colors: [color, Colors.transparent]),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.controller,
    required this.onUpdate,
    required this.onSettings,
  });

  final VpnController controller;
  final VoidCallback onUpdate;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: Image.asset(
            'assets/images/logo.png',
            width: 48,
            height: 48,
            fit: BoxFit.cover,
          ),
        ),
        const SizedBox(width: 12),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Directionality(
              textDirection: ui.TextDirection.ltr,
              child: Text(
                '3vpn',
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  color: kText,
                  height: 1.1,
                ),
              ),
            ),
            Text(
              controller.isConnected
                  ? 'اتصال امن برقرار است'
                  : 'اینترنت آزاد، با یک لمس',
              style: const TextStyle(color: kMuted, fontSize: 12.5),
            ),
          ],
        ),
        const Spacer(),
        if (controller.hasSubscription)
          _IconButton(
            icon: Icons.refresh_rounded,
            tooltip: 'به‌روزرسانی اشتراک',
            busy: controller.busy,
            onTap: controller.busy ? null : onUpdate,
          ),
        const SizedBox(width: 10),
        _IconButton(
          icon: Icons.settings_rounded,
          tooltip: 'تنظیمات',
          onTap: onSettings,
        ),
      ],
    );
  }
}

class _IconButton extends StatelessWidget {
  const _IconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.busy = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: kSurface.withValues(alpha: 0.75),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: kBorder),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: SizedBox(
            width: 44,
            height: 44,
            child:
                busy
                    ? const Padding(
                      padding: EdgeInsets.all(12),
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: kCyan,
                      ),
                    )
                    : Icon(icon, color: kText, size: 21),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Onboarding / import subscription
// ---------------------------------------------------------------------------
class _Onboarding extends StatelessWidget {
  const _Onboarding({required this.controller, required this.onSnack});

  final VpnController controller;
  final void Function(String) onSnack;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const SizedBox(height: 12),
        ClipRRect(
          borderRadius: BorderRadius.circular(28),
          child: Stack(
            children: [
              Image.asset(
                'assets/images/hero.webp',
                height: 320,
                width: double.infinity,
                fit: BoxFit.cover,
                alignment: Alignment.center,
              ),
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [Colors.transparent, kBg.withValues(alpha: 0.88)],
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                    ),
                  ),
                ),
              ),
              const Positioned(
                right: 20,
                left: 20,
                bottom: 18,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'به 3vpn خوش آمدید',
                      style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                        color: kText,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'لینک اشتراکی را که دریافت کرده‌اید وارد کنید تا سرورها به‌صورت خودکار آماده شوند.',
                      style: TextStyle(color: kMuted, fontSize: 13.5),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        _GlassCard(
          child: _ImportForm(
            controller: controller,
            title: 'افزودن اشتراک',
            buttonLabel: 'دریافت سرورها',
            embedded: true,
            onDone: (error) => onSnack(error ?? 'اشتراک با موفقیت ثبت شد ✓'),
          ),
        ),
        const SizedBox(height: 18),
        const Row(
          children: [
            _Feature(
              icon: Icons.bolt_rounded,
              title: 'پینگ زنده',
              subtitle: 'بهترین سرور را پیدا کنید',
            ),
            SizedBox(width: 10),
            _Feature(
              icon: Icons.data_usage_rounded,
              title: 'حجم و زمان',
              subtitle: 'مانده اشتراک در یک نگاه',
            ),
            SizedBox(width: 10),
            _Feature(
              icon: Icons.shield_rounded,
              title: 'اتصال امن',
              subtitle: 'رمزنگاری سرتاسری',
            ),
          ],
        ),
      ],
    );
  }
}

class _Feature extends StatelessWidget {
  const _Feature({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: _GlassCard(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
        child: Column(
          children: [
            ShaderMask(
              shaderCallback: (bounds) => kBrandGradient.createShader(bounds),
              child: Icon(icon, color: Colors.white, size: 24),
            ),
            const SizedBox(height: 8),
            Text(
              title,
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 13,
                color: kText,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: const TextStyle(color: kMuted, fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }
}

class _ImportForm extends StatefulWidget {
  const _ImportForm({
    required this.controller,
    required this.title,
    required this.buttonLabel,
    required this.onDone,
    this.embedded = false,
  });

  final VpnController controller;
  final String title;
  final String buttonLabel;
  final void Function(String? error) onDone;
  final bool embedded;

  @override
  State<_ImportForm> createState() => _ImportFormState();
}

class _ImportFormState extends State<_ImportForm> {
  final _textController = TextEditingController();
  String? _localError;

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty) {
      setState(() => _localError = 'در حافظه (کلیپ‌بورد) متنی پیدا نشد.');
      return;
    }
    setState(() {
      _textController.text = text;
      _localError = null;
    });
  }

  Future<void> _scanQr() async {
    FocusScope.of(context).unfocus();
    if (widget.controller.isDesktop) {
      await _pickQrImage();
      return;
    }
    final scanned = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => const QrScanPage(),
        fullscreenDialog: true,
      ),
    );
    if (!mounted || scanned == null || scanned.isEmpty) return;
    setState(() {
      _textController.text = scanned;
      _localError = null;
    });
    await _submit();
  }

  /// Windows: decode the subscription QR from an image file. The
  /// same panel-host lock as the camera scanner applies.
  Future<void> _pickQrImage() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['png', 'jpg', 'jpeg', 'webp', 'bmp'],
    );
    if (!mounted || file == null) return;
    String? decoded;
    try {
      final bytes = await file.readAsBytes();
      final barcode = await const BarcodeReader(
        formats: {BarcodeFormat.qrCode},
      ).read(bytes);
      decoded = barcode?.text.trim();
    } catch (_) {
      decoded = null;
    }
    if (!mounted) return;
    if (decoded == null || decoded.isEmpty) {
      setState(
        () => _localError = 'کد QR در این عکس پیدا نشد. عکس دیگری انتخاب کنید.',
      );
      return;
    }
    final uri = Uri.tryParse(decoded);
    if (uri == null || !AppConfig.isAllowedSubscriptionUrl(uri)) {
      setState(() => _localError = 'این کد، لینک اشتراک 3vpn نیست.');
      return;
    }
    setState(() {
      _textController.text = decoded!;
      _localError = null;
    });
    await _submit();
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    final error = await widget.controller.importSubscription(
      _textController.text,
    );
    if (!mounted) return;
    setState(() => _localError = error);
    widget.onDone(error);
  }

  @override
  Widget build(BuildContext context) {
    final busy = widget.controller.busy;
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Icon(Icons.link_rounded, color: kCyan, size: 20),
            const SizedBox(width: 8),
            Text(
              widget.title,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: kText,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        const Text(
          'فقط لینک اشتراک 3vpn را وارد کنید؛ نیازی به وارد کردن کانفیگ به‌صورت دستی نیست.',
          style: TextStyle(color: kMuted, fontSize: 12.5),
        ),
        const SizedBox(height: 14),
        Directionality(
          textDirection: ui.TextDirection.ltr,
          child: TextField(
            controller: _textController,
            enabled: !busy,
            keyboardType: TextInputType.url,
            autocorrect: false,
            enableSuggestions: false,
            textAlign: TextAlign.left,
            style: const TextStyle(color: kText, fontSize: 13.5),
            decoration: InputDecoration(
              hintText: 'https://…/sub/…',
              prefixIcon: const Icon(Icons.vpn_key_rounded, color: kMuted),
              suffixIcon: IconButton(
                tooltip: 'چسباندن از حافظه',
                onPressed: busy ? null : _paste,
                icon: const Icon(Icons.content_paste_rounded, color: kCyan),
              ),
            ),
            onSubmitted: (_) => busy ? null : _submit(),
          ),
        ),
        if (_localError != null) ...[
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.error_outline_rounded, color: kRed, size: 18),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  _localError!,
                  style: const TextStyle(color: kRed, fontSize: 12.5),
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 14),
        _ScanQrButton(
          busy: busy,
          desktop: widget.controller.isDesktop,
          onTap: busy ? null : _scanQr,
        ),
        const SizedBox(height: 12),
        _GradientButton(
          label: busy ? 'در حال دریافت…' : widget.buttonLabel,
          icon: Icons.cloud_download_rounded,
          busy: busy,
          onTap: busy ? null : _submit,
        ),
      ],
    );
    if (widget.embedded) return content;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
      child: content,
    );
  }
}

/// Secondary glass button that opens the QR scanner.
class _ScanQrButton extends StatelessWidget {
  const _ScanQrButton({
    required this.busy,
    required this.onTap,
    this.desktop = false,
  });

  final bool busy;
  final VoidCallback? onTap;

  /// Windows has no camera flow; the QR comes from an image file.
  final bool desktop;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: onTap == null ? 0.65 : 1,
      child: Material(
        color: Colors.transparent,
        child: Ink(
          decoration: BoxDecoration(
            color: kCyan.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: kCyan.withValues(alpha: 0.45)),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: SizedBox(
              height: 52,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  ShaderMask(
                    shaderCallback:
                        (bounds) => kBrandGradient.createShader(bounds),
                    child: const Icon(
                      Icons.qr_code_scanner_rounded,
                      color: Colors.white,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 9),
                  Text(
                    desktop
                        ? 'انتخاب عکس کد QR اشتراک'
                        : 'اسکن کد QR اشتراک با دوربین',
                    style: TextStyle(
                      color: kText,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GradientButton extends StatelessWidget {
  const _GradientButton({
    required this.label,
    required this.icon,
    required this.onTap,
    this.busy = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onTap;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: onTap == null ? 0.65 : 1,
      child: Material(
        color: Colors.transparent,
        child: Ink(
          decoration: BoxDecoration(
            gradient: kBrandGradient,
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(
                color: kViolet.withValues(alpha: 0.35),
                blurRadius: 18,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: SizedBox(
              height: 54,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (busy)
                    const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.4,
                        color: Colors.white,
                      ),
                    )
                  else
                    Icon(icon, color: Colors.white, size: 20),
                  const SizedBox(width: 8),
                  Text(
                    label,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GlassCard extends StatelessWidget {
  const _GlassCard({
    required this.child,
    this.padding = const EdgeInsets.all(18),
  });

  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: kSurface.withValues(alpha: 0.82),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: kBorder.withValues(alpha: 0.8)),
      ),
      child: child,
    );
  }
}

// ---------------------------------------------------------------------------
// Connect section
// ---------------------------------------------------------------------------
class _ConnectSection extends StatelessWidget {
  const _ConnectSection({required this.controller, required this.onToggle});

  final VpnController controller;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final status = controller.status;
    final selected = controller.selectedServer;
    final (statusText, statusColor) = switch (status) {
      SingBoxConnectionStatus.connected => ('متصل', kGreen),
      SingBoxConnectionStatus.connecting => ('در حال اتصال…', kAmber),
      SingBoxConnectionStatus.disconnecting => ('در حال قطع…', kAmber),
      SingBoxConnectionStatus.disconnected => ('قطع', kMuted),
    };

    return Column(
      children: [
        const SizedBox(height: 18),
        _PowerButton(controller: controller, onTap: onToggle),
        const SizedBox(height: 20),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(
                color: statusColor,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: statusColor.withValues(alpha: 0.7),
                    blurRadius: 10,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              statusText,
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w800,
                color: statusColor,
              ),
            ),
            if (controller.isConnected) ...[
              const SizedBox(width: 10),
              Text(
                formatDuration(controller.sessionDuration),
                style: const TextStyle(color: kMuted, fontSize: 14),
              ),
            ],
          ],
        ),
        const SizedBox(height: 6),
        Text(
          selected == null
              ? 'سروری انتخاب نشده است'
              : '${flagOf(selected.name) ?? ''} ${cleanServerName(selected.name)}'
                  .trim(),
          textAlign: TextAlign.center,
          style: const TextStyle(color: kMuted, fontSize: 13.5),
        ),
        if (controller.lastError != null &&
            status == SingBoxConnectionStatus.disconnected) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: kRed.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: kRed.withValues(alpha: 0.35)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.warning_amber_rounded, color: kRed, size: 18),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    controller.lastError!,
                    style: const TextStyle(color: kRed, fontSize: 12.5),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 18),
        Row(
          children: [
            _StatCard(
              icon: Icons.arrow_downward_rounded,
              label: 'دانلود',
              value:
                  controller.isConnected
                      ? formatSpeed(controller.stats.downloadSpeed)
                      : '—',
              sub:
                  controller.isConnected
                      ? 'مجموع: ${formatBytesShort(controller.stats.downloadTotal)}'
                      : 'سرعت لحظه‌ای',
              color: kCyan,
            ),
            const SizedBox(width: 12),
            _StatCard(
              icon: Icons.arrow_upward_rounded,
              label: 'آپلود',
              value:
                  controller.isConnected
                      ? formatSpeed(controller.stats.uploadSpeed)
                      : '—',
              sub:
                  controller.isConnected
                      ? 'مجموع: ${formatBytesShort(controller.stats.uploadTotal)}'
                      : 'سرعت لحظه‌ای',
              color: kViolet,
            ),
          ],
        ),
      ],
    );
  }
}

class _PowerButton extends StatefulWidget {
  const _PowerButton({required this.controller, required this.onTap});

  final VpnController controller;
  final VoidCallback onTap;

  @override
  State<_PowerButton> createState() => _PowerButtonState();
}

class _PowerButtonState extends State<_PowerButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  )..repeat();

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final active = controller.status.isActive;
    final connected = controller.isConnected;
    final transitioning = controller.isConnecting || controller.isDisconnecting;

    return GestureDetector(
      onTap: transitioning ? null : widget.onTap,
      child: AnimatedBuilder(
        animation: _pulse,
        builder: (context, child) {
          final t = _pulse.value;
          return SizedBox(
            width: 210,
            height: 210,
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (active)
                  for (var i = 0; i < 2; i++)
                    Builder(
                      builder: (context) {
                        final phase = (t + i * 0.5) % 1.0;
                        final size = 150 + phase * 58;
                        return Container(
                          width: size,
                          height: size,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: (connected ? kGreen : kCyan).withValues(
                                alpha: (1 - phase) * 0.45,
                              ),
                              width: 1.6,
                            ),
                          ),
                        );
                      },
                    ),
                child!,
              ],
            ),
          );
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOut,
          width: 150,
          height: 150,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient:
                connected
                    ? const LinearGradient(
                      colors: [Color(0xFF059669), kGreen, kCyan],
                      begin: Alignment.topRight,
                      end: Alignment.bottomLeft,
                    )
                    : active
                    ? kBrandGradient
                    : const LinearGradient(
                      colors: [kSurface2, kSurface],
                      begin: Alignment.topRight,
                      end: Alignment.bottomLeft,
                    ),
            border: Border.all(
              color: active ? Colors.transparent : kBorder,
              width: 1.4,
            ),
            boxShadow: [
              BoxShadow(
                color: (connected ? kGreen : kViolet).withValues(
                  alpha: active ? 0.45 : 0.18,
                ),
                blurRadius: active ? 42 : 22,
                spreadRadius: active ? 4 : 0,
              ),
            ],
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (transitioning)
                const SizedBox(
                  width: 42,
                  height: 42,
                  child: CircularProgressIndicator(
                    strokeWidth: 3.4,
                    color: Colors.white,
                  ),
                )
              else
                Icon(
                  Icons.power_settings_new_rounded,
                  size: 52,
                  color: active ? Colors.white : kCyan,
                ),
              const SizedBox(height: 8),
              Text(
                connected
                    ? 'قطع اتصال'
                    : transitioning
                    ? 'لطفاً صبر کنید'
                    : 'اتصال',
                style: TextStyle(
                  color: active ? Colors.white : kText,
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.icon,
    required this.label,
    required this.value,
    required this.sub,
    required this.color,
  });

  final IconData icon;
  final String label;
  final String value;
  final String sub;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: _GlassCard(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(13),
              ),
              child: Icon(icon, color: color, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: const TextStyle(color: kMuted, fontSize: 12),
                  ),
                  Directionality(
                    textDirection: ui.TextDirection.ltr,
                    child: Text(
                      value,
                      textAlign: TextAlign.right,
                      style: const TextStyle(
                        color: kText,
                        fontSize: 16.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Text(
                    sub,
                    style: const TextStyle(color: kMuted, fontSize: 11.5),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Subscription card: remaining traffic + time
// ---------------------------------------------------------------------------
class _SubscriptionCard extends StatelessWidget {
  const _SubscriptionCard({required this.controller, required this.onUpdate});

  final VpnController controller;
  final VoidCallback onUpdate;

  @override
  Widget build(BuildContext context) {
    final sub = controller.subscription!;
    final total = sub.total;
    final used = sub.used;
    final remaining = sub.remaining;
    final unlimited = total == null || total <= 0;
    final fraction =
        unlimited || used == null ? 1.0 : (1 - (used / total)).clamp(0.0, 1.0);
    final lowTraffic = !unlimited && fraction < 0.15;
    final expired = sub.isExpired;
    final expiringSoon =
        sub.expire != null &&
        !expired &&
        sub.expire!.difference(DateTime.now()) < const Duration(days: 3);

    return _GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.card_membership_rounded, color: kCyan, size: 20),
              const SizedBox(width: 8),
              const Text(
                'اشتراک من',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: kText,
                ),
              ),
              if (controller.subscriptionDisplayName != null) ...[
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    controller.subscriptionDisplayName!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: kCyan,
                    ),
                  ),
                ),
              ],
              const Spacer(),
              TextButton.icon(
                onPressed: controller.busy ? null : onUpdate,
                icon:
                    controller.busy
                        ? const SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: kCyan,
                          ),
                        )
                        : const Icon(
                          Icons.sync_rounded,
                          size: 17,
                          color: kCyan,
                        ),
                label: const Text(
                  'به‌روزرسانی',
                  style: TextStyle(color: kCyan, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          if (sub.announce != null && sub.announce!.trim().isNotEmpty) ...[
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: kAmber.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: kAmber.withValues(alpha: 0.35)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.campaign_rounded, color: kAmber, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      sub.announce!.trim(),
                      style: const TextStyle(color: kAmber, fontSize: 12.5),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'حجم باقی‌مانده',
                    style: TextStyle(color: kMuted, fontSize: 12.5),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    unlimited ? 'نامحدود' : formatBytes(remaining),
                    style: TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      color: lowTraffic ? kRed : kText,
                      height: 1.25,
                    ),
                  ),
                ],
              ),
              const Spacer(),
              if (!unlimited)
                Text(
                  'از ${formatBytes(total)}',
                  style: const TextStyle(color: kMuted, fontSize: 13),
                ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: fraction,
              minHeight: 10,
              backgroundColor: kBg.withValues(alpha: 0.7),
              valueColor: AlwaysStoppedAnimation(lowTraffic ? kRed : kCyan),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Text(
                used == null
                    ? 'مصرف: نامشخص'
                    : 'مصرف‌شده: ${formatBytes(used)}',
                style: const TextStyle(color: kMuted, fontSize: 12.5),
              ),
              const Spacer(),
              if (!unlimited)
                Text(
                  '${faNum(fraction * 100)}٪ باقی مانده',
                  style: const TextStyle(color: kMuted, fontSize: 12.5),
                ),
            ],
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 14),
            child: Divider(color: kBorder, height: 1),
          ),
          Row(
            children: [
              Expanded(
                child: _InfoItem(
                  icon: Icons.schedule_rounded,
                  label: 'زمان باقی‌مانده',
                  value: formatRemainingTime(sub.expire),
                  color:
                      expired
                          ? kRed
                          : expiringSoon
                          ? kAmber
                          : kGreen,
                ),
              ),
              Expanded(
                child: _InfoItem(
                  icon: Icons.event_rounded,
                  label: 'تاریخ انقضا',
                  value:
                      sub.expire == null
                          ? 'نامحدود'
                          : formatJalaliDate(sub.expire!),
                  color: kViolet,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              const Icon(Icons.dns_rounded, size: 15, color: kMuted),
              const SizedBox(width: 6),
              Text(
                '${faNum(controller.servers.length)} سرور فعال',
                style: const TextStyle(color: kMuted, fontSize: 12),
              ),
              const Spacer(),
              if (sub.lastUpdated != null)
                Text(
                  'آخرین به‌روزرسانی: ${formatJalaliDate(sub.lastUpdated!)}',
                  style: const TextStyle(color: kMuted, fontSize: 12),
                ),
            ],
          ),
          if (sub.lastError != null) ...[
            const SizedBox(height: 8),
            const Row(
              children: [
                Icon(Icons.cloud_off_rounded, size: 15, color: kAmber),
                SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'آخرین به‌روزرسانی ناموفق بود؛ سرورهای قبلی حفظ شده‌اند.',
                    style: TextStyle(color: kAmber, fontSize: 12),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _InfoItem extends StatelessWidget {
  const _InfoItem({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.13),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, color: color, size: 19),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: const TextStyle(color: kMuted, fontSize: 11.5),
              ),
              Text(
                value,
                style: const TextStyle(
                  color: kText,
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Servers
// ---------------------------------------------------------------------------
class _ServersHeader extends StatelessWidget {
  const _ServersHeader({required this.controller});
  final VpnController controller;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const Text(
          'سرورها',
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w800,
            color: kText,
          ),
        ),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
          decoration: BoxDecoration(
            color: kViolet.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(99),
          ),
          child: Text(
            faNum(controller.servers.length),
            style: const TextStyle(
              color: Color(0xFFC4B5FD),
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const Spacer(),
        TextButton.icon(
          onPressed:
              controller.pinging || controller.servers.isEmpty
                  ? null
                  : () => unawaited(controller.pingAll()),
          icon:
              controller.pinging
                  ? const SizedBox(
                    width: 15,
                    height: 15,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: kCyan,
                    ),
                  )
                  : const Icon(Icons.speed_rounded, size: 18, color: kCyan),
          label: Text(
            controller.pinging ? 'در حال تست…' : 'تست پینگ همه',
            style: const TextStyle(color: kCyan, fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }
}

class _EmptyServers extends StatelessWidget {
  const _EmptyServers();

  @override
  Widget build(BuildContext context) {
    return const _GlassCard(
      child: Column(
        children: [
          Icon(Icons.cloud_off_rounded, color: kMuted, size: 36),
          SizedBox(height: 10),
          Text(
            'سروری در این اشتراک پیدا نشد',
            style: TextStyle(
              color: kText,
              fontWeight: FontWeight.w700,
              fontSize: 15,
            ),
          ),
          SizedBox(height: 4),
          Text(
            'اشتراک را به‌روزرسانی کنید یا با پشتیبانی در تماس باشید.',
            style: TextStyle(color: kMuted, fontSize: 12.5),
          ),
        ],
      ),
    );
  }
}

class _ServerTile extends StatelessWidget {
  const _ServerTile({
    required this.controller,
    required this.server,
    required this.onTap,
  });

  final VpnController controller;
  final SingBoxServerConfig server;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final selected = controller.selectedId == server.id;
    final isFastest = controller.fastestServerId == server.id;
    final ping = controller.pings[server.id];
    final hasPingResult = controller.pings.containsKey(server.id);
    final pinging = controller.pingingIds.contains(server.id);
    final flag = flagOf(server.name);

    final Color pingColor;
    final String pingText;
    if (pinging) {
      pingColor = kMuted;
      pingText = '…';
    } else if (!hasPingResult) {
      pingColor = kMuted;
      pingText = '— ms';
    } else if (ping == null) {
      pingColor = kRed;
      pingText = 'قطع';
    } else {
      pingText = '${faNum(ping)} ms';
      // Fixed colors: green when the server answered, red when it did not.
      pingColor = kGreen;
    }

    return Material(
      color: Colors.transparent,
      child: Ink(
        decoration: BoxDecoration(
          color:
              selected
                  ? kViolet.withValues(alpha: 0.14)
                  : kSurface.withValues(alpha: 0.82),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: selected ? kViolet.withValues(alpha: 0.65) : kBorder,
            width: selected ? 1.4 : 1,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: kBg.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(15),
                    border: Border.all(color: kBorder),
                  ),
                  child:
                      flag != null
                          ? Text(flag, style: const TextStyle(fontSize: 22))
                          : const Icon(
                            Icons.public_rounded,
                            color: kCyan,
                            size: 22,
                          ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              cleanServerName(server.name),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: kText,
                                fontSize: 14.5,
                                fontWeight:
                                    selected
                                        ? FontWeight.w800
                                        : FontWeight.w600,
                              ),
                            ),
                          ),
                          if (isFastest && ping != null) ...[
                            const SizedBox(width: 7),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: kGreen.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(99),
                              ),
                              child: const Text(
                                'بهترین',
                                style: TextStyle(
                                  color: kGreen,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 3),
                      Directionality(
                        textDirection: ui.TextDirection.ltr,
                        child: Text(
                          protocolLabel(server.protocol),
                          style: const TextStyle(color: kMuted, fontSize: 11.5),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: pingColor.withValues(alpha: 0.13),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child:
                      pinging
                          ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: kCyan,
                            ),
                          )
                          : Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(
                                  color: pingColor,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Directionality(
                                textDirection: ui.TextDirection.ltr,
                                child: Text(
                                  pingText,
                                  style: TextStyle(
                                    color: pingColor,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ],
                          ),
                ),
                const SizedBox(width: 10),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: selected ? kBrandGradient : null,
                    border: Border.all(
                      color: selected ? Colors.transparent : kBorder,
                      width: 1.4,
                    ),
                  ),
                  child:
                      selected
                          ? const Icon(
                            Icons.check_rounded,
                            color: Colors.white,
                            size: 16,
                          )
                          : null,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FooterNote extends StatelessWidget {
  const _FooterNote();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Text(
        '3vpn • نسخه ۱٫۰٫۴',
        style: TextStyle(color: kMuted, fontSize: 11.5),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Settings
// ---------------------------------------------------------------------------
class _SettingsSheet extends StatelessWidget {
  const _SettingsSheet({
    required this.controller,
    required this.onSnack,
    required this.onReplace,
  });

  final VpnController controller;
  final void Function(String) onSnack;
  final VoidCallback onReplace;

  Future<void> _openUrl(String? url) async {
    if (url == null || url.isEmpty) return;
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final sub = controller.subscription;
    final supportUrl =
        (sub?.supportUrl != null && sub!.supportUrl!.isNotEmpty)
            ? sub.supportUrl
            : AppConfig.supportUrl;
    final webPageUrl = sub?.webPageUrl;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 44,
                height: 5,
                decoration: BoxDecoration(
                  color: kBorder,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.asset(
                    'assets/images/logo.png',
                    width: 42,
                    height: 42,
                    fit: BoxFit.cover,
                  ),
                ),
                const SizedBox(width: 12),
                const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'تنظیمات',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: kText,
                      ),
                    ),
                    Text(
                      '3vpn • نسخه ۱٫۰٫۴',
                      style: TextStyle(color: kMuted, fontSize: 12),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 18),
            _SwitchRow(
              icon: Icons.sort_rounded,
              title: 'مرتب‌سازی بر اساس پینگ',
              subtitle: 'سریع‌ترین سرورها اول نمایش داده شوند',
              value: controller.sortByPing,
              onChanged: (v) => unawaited(controller.setSortByPing(v)),
            ),
            _SwitchRow(
              icon: Icons.speed_rounded,
              title: 'تست پینگ خودکار',
              subtitle: 'هنگام باز کردن برنامه و به‌روزرسانی اشتراک',
              value: controller.autoPing,
              onChanged: (v) => unawaited(controller.setAutoPing(v)),
            ),
            if (controller.isDesktop) ...[
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 10),
                child: Divider(color: kBorder, height: 1),
              ),
              const Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  'حالت اتصال',
                  style: TextStyle(
                    color: kText,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              _ModeRow(
                icon: Icons.vpn_lock_rounded,
                title: 'اتصال کامل (TUN)',
                subtitle:
                    'ترافیک همه برنامه‌ها از VPN رد می‌شود؛ هنگام اتصال '
                    'اجازه مدیر سیستم (UAC) می‌خواهد',
                selected: controller.connectionMode == VpnConnectionMode.tun,
                onTap: () async {
                  final error = await controller.setConnectionMode(
                    VpnConnectionMode.tun,
                  );
                  if (error != null) onSnack(error);
                },
              ),
              _ModeRow(
                icon: Icons.swap_horiz_rounded,
                title: 'پروکسی سیستمی',
                subtitle:
                    'بدون اجازه مدیر سیستم؛ فقط برنامه‌هایی که پروکسی '
                    'ویندوز را رعایت می‌کنند از VPN رد می‌شوند',
                selected:
                    controller.connectionMode == VpnConnectionMode.systemProxy,
                onTap: () async {
                  final error = await controller.setConnectionMode(
                    VpnConnectionMode.systemProxy,
                  );
                  if (error != null) onSnack(error);
                },
              ),
              _SwitchRow(
                icon: Icons.power_settings_new_rounded,
                title: 'اجرا با شروع ویندوز',
                subtitle: 'برنامه هنگام روشن شدن ویندوز در سینی سیستم باز شود',
                value: controller.autoStart,
                onChanged: (v) => unawaited(controller.setAutoStart(v)),
              ),
            ],
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 10),
              child: Divider(color: kBorder, height: 1),
            ),
            if (supportUrl != null && supportUrl.isNotEmpty)
              _ActionRow(
                icon: Icons.support_agent_rounded,
                title: 'پشتیبانی',
                subtitle: 'تمدید اشتراک و رفع مشکل',
                onTap: () => unawaited(_openUrl(supportUrl)),
              ),
            if (webPageUrl != null && webPageUrl.isNotEmpty)
              _ActionRow(
                icon: Icons.open_in_new_rounded,
                title: 'صفحه اشتراک من',
                subtitle: 'مشاهده جزئیات در پنل کاربری',
                onTap: () => unawaited(_openUrl(webPageUrl)),
              ),
            if (!controller.isDesktop)
              _ActionRow(
                icon: Icons.vpn_lock_rounded,
                title: 'تنظیمات VPN اندروید',
                subtitle: 'فعال‌سازی Always-on و Kill Switch در تنظیمات سیستم',
                onTap: () => unawaited(controller.openVpnSettings()),
              ),
            _ActionRow(
              icon: Icons.swap_horiz_rounded,
              title:
                  controller.hasSubscription
                      ? 'تعویض لینک اشتراک'
                      : 'افزودن لینک اشتراک',
              subtitle: 'اشتراک فعلی پس از ثبت موفق اشتراک جدید حذف می‌شود',
              onTap: onReplace,
            ),
            if (controller.hasSubscription)
              _ActionRow(
                icon: Icons.delete_outline_rounded,
                title: 'حذف اشتراک از این دستگاه',
                subtitle: 'سرورها و اطلاعات اشتراک از برنامه پاک می‌شوند',
                danger: true,
                onTap: () async {
                  final confirmed = await showDialog<bool>(
                    context: context,
                    builder:
                        (dialogContext) => AlertDialog(
                          backgroundColor: kSurface,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(22),
                          ),
                          title: const Text(
                            'حذف اشتراک؟',
                            style: TextStyle(
                              color: kText,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          content: const Text(
                            'اشتراک و همه سرورها از این دستگاه حذف می‌شوند. برای استفاده دوباره باید لینک اشتراک را وارد کنید.',
                            style: TextStyle(color: kMuted),
                          ),
                          actions: [
                            TextButton(
                              onPressed:
                                  () => Navigator.of(dialogContext).pop(false),
                              child: const Text('انصراف'),
                            ),
                            TextButton(
                              onPressed:
                                  () => Navigator.of(dialogContext).pop(true),
                              child: const Text(
                                'حذف شود',
                                style: TextStyle(color: kRed),
                              ),
                            ),
                          ],
                        ),
                  );
                  if (confirmed != true) return;
                  final error = await controller.deleteSubscription();
                  if (context.mounted) Navigator.of(context).pop();
                  onSnack(error ?? 'اشتراک حذف شد.');
                },
              ),
            const SizedBox(height: 14),
            const Text(
              'حریم خصوصی: لینک اشتراک و کانفیگ‌ها فقط روی دستگاه شما ذخیره می‌شوند و در برنامه نمایش داده یا به اشتراک گذاشته نمی‌شوند.',
              style: TextStyle(color: kMuted, fontSize: 11.5),
            ),
          ],
        ),
      ),
    );
  }
}

/// One selectable connection-mode row in desktop settings.
class _ModeRow extends StatelessWidget {
  const _ModeRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Material(
        color: selected ? kCyan.withValues(alpha: 0.08) : Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: selected ? kCyan.withValues(alpha: 0.55) : kBorder,
              ),
            ),
            child: Row(
              children: [
                Icon(icon, color: selected ? kCyan : kMuted, size: 21),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          color: kText,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        subtitle,
                        style: const TextStyle(color: kMuted, fontSize: 11.5),
                      ),
                    ],
                  ),
                ),
                Icon(
                  selected
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_unchecked_rounded,
                  color: selected ? kCyan : kMuted,
                  size: 20,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Icon(icon, color: kCyan, size: 21),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    color: kText,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  subtitle,
                  style: const TextStyle(color: kMuted, fontSize: 11.5),
                ),
              ],
            ),
          ),
          Switch(
            value: value,
            onChanged: onChanged,
            activeThumbColor: Colors.white,
            activeTrackColor: kViolet,
            inactiveThumbColor: kMuted,
            inactiveTrackColor: kSurface2,
          ),
        ],
      ),
    );
  }
}

class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.danger = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final color = danger ? kRed : kCyan;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
          child: Row(
            children: [
              Icon(icon, color: color, size: 21),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        color: danger ? kRed : kText,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: const TextStyle(color: kMuted, fontSize: 11.5),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_left_rounded, color: kMuted, size: 20),
            ],
          ),
        ),
      ),
    );
  }
}
