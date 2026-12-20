// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_zxing/scanner.dart';

import 'app_config.dart';

const _kBg = Color(0xFF070B1A);
const _kText = Color(0xFFF4F7FF);
const _kMuted = Color(0xFF9AA7C7);
const _kCyan = Color(0xFF22D3EE);
const _kViolet = Color(0xFF8B5CF6);
const _kRed = Color(0xFFF87171);

/// Full-screen QR scanner for the subscription link.
///
/// Pops with the scanned subscription URL, or null when cancelled.
/// Codes that are not valid 3vpn subscription links are rejected in place
/// and scanning continues.
class QrScanPage extends StatefulWidget {
  const QrScanPage({super.key});

  @override
  State<QrScanPage> createState() => _QrScanPageState();
}

class _QrScanPageState extends State<QrScanPage> {
  final _controller = ScannerController(formats: const {BarcodeFormat.qrCode});
  bool _handled = false;
  String? _hint;
  DateTime _lastHintAt = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_handled) return;
    for (final barcode in capture.barcodes) {
      final raw = barcode.text.trim();
      if (raw.isEmpty) continue;
      final uri = Uri.tryParse(raw);
      if (uri != null && AppConfig.isAllowedSubscriptionUrl(uri)) {
        _handled = true;
        Navigator.of(context).pop(raw);
        return;
      }
      final now = DateTime.now();
      if (now.difference(_lastHintAt).inSeconds >= 2) {
        _lastHintAt = now;
        setState(() => _hint = 'این کد، لینک اشتراک 3vpn نیست.');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _kBg,
      body: Stack(
        fit: StackFit.expand,
        children: [
          BarcodeScanner(
            controller: _controller,
            theme: const ScannerTheme(accent: _kCyan),
            onDetect: _onDetect,
            overlayBuilder: (context, layout) => const SizedBox.shrink(),
            errorBuilder: (context, error) {
              final denied = error is CameraPermissionException;
              return Container(
                color: _kBg,
                padding: const EdgeInsets.all(28),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(
                      Icons.no_photography_rounded,
                      color: _kRed,
                      size: 52,
                    ),
                    const SizedBox(height: 16),
                    Text(
                      denied
                          ? 'برای اسکن کد QR، اجازه دسترسی به دوربین لازم است.\nاز تنظیمات گوشی، دسترسی دوربین 3vpn را فعال کنید.'
                          : 'دوربین در دسترس نیست. لینک اشتراک را به‌صورت دستی وارد کنید.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: _kText,
                        fontSize: 14.5,
                        height: 1.7,
                      ),
                    ),
                    const SizedBox(height: 20),
                    OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('بازگشت'),
                    ),
                  ],
                ),
              );
            },
          ),
          // Dimmed overlay with a clear scanning window.
          IgnorePointer(child: CustomPaint(painter: _ScanOverlayPainter())),
          SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                  child: Row(
                    children: [
                      _RoundButton(
                        icon: Icons.close_rounded,
                        tooltip: 'بستن',
                        onTap: () => Navigator.of(context).pop(),
                      ),
                      const Expanded(
                        child: Text(
                          'اسکن کد QR اشتراک',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: _kText,
                            fontSize: 16.5,
                            fontWeight: FontWeight.w800,
                            shadows: [
                              Shadow(color: Colors.black54, blurRadius: 8),
                            ],
                          ),
                        ),
                      ),
                      ValueListenableBuilder<ScannerState>(
                        valueListenable: _controller,
                        builder: (context, state, _) {
                          final on = state.torch == TorchState.on;
                          return _RoundButton(
                            icon:
                                on
                                    ? Icons.flashlight_on_rounded
                                    : Icons.flashlight_off_rounded,
                            tooltip: 'چراغ قوه',
                            active: on,
                            onTap: () => _controller.toggleTorch(),
                          );
                        },
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                if (_hint != null)
                  Container(
                    margin: const EdgeInsets.only(bottom: 14),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 9,
                    ),
                    decoration: BoxDecoration(
                      color: _kRed.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: _kRed.withValues(alpha: 0.55)),
                    ),
                    child: Text(
                      _hint!,
                      style: const TextStyle(
                        color: _kText,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                Container(
                  margin: const EdgeInsets.fromLTRB(24, 0, 24, 30),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 14,
                  ),
                  decoration: BoxDecoration(
                    color: _kBg.withValues(alpha: 0.72),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.14),
                    ),
                  ),
                  child: const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.qr_code_2_rounded, color: _kCyan, size: 20),
                      SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          'کد QR لینک اشتراک را داخل کادر نگه دارید',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: _kMuted, fontSize: 13.5),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.active = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Material(
      color:
          active
              ? _kCyan.withValues(alpha: 0.28)
              : _kBg.withValues(alpha: 0.55),
      shape: CircleBorder(
        side: BorderSide(
          color:
              active
                  ? _kCyan.withValues(alpha: 0.7)
                  : Colors.white.withValues(alpha: 0.18),
        ),
      ),
      child: IconButton(
        tooltip: tooltip,
        onPressed: onTap,
        icon: Icon(icon, color: _kText, size: 21),
      ),
    );
  }
}

/// Darkens everything except a rounded square window with gradient corners.
class _ScanOverlayPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final side = size.width * 0.72;
    final rect = Rect.fromCenter(
      center: Offset(size.width / 2, size.height * 0.44),
      width: side,
      height: side,
    );
    final window = RRect.fromRectAndRadius(rect, const Radius.circular(28));
    final path =
        Path()
          ..addRect(Offset.zero & size)
          ..addRRect(window)
          ..fillType = PathFillType.evenOdd;
    canvas.drawPath(path, Paint()..color = _kBg.withValues(alpha: 0.62));

    // Gradient corner brackets.
    final paint =
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4.5
          ..strokeCap = StrokeCap.round
          ..shader = const LinearGradient(
            colors: [_kCyan, _kViolet],
          ).createShader(rect);
    const len = 42.0;
    const r = 28.0;
    final corners = <Path>[
      Path()
        ..moveTo(rect.left, rect.top + r + len)
        ..lineTo(rect.left, rect.top + r)
        ..quadraticBezierTo(rect.left, rect.top, rect.left + r, rect.top)
        ..lineTo(rect.left + r + len, rect.top),
      Path()
        ..moveTo(rect.right - r - len, rect.top)
        ..lineTo(rect.right - r, rect.top)
        ..quadraticBezierTo(rect.right, rect.top, rect.right, rect.top + r)
        ..lineTo(rect.right, rect.top + r + len),
      Path()
        ..moveTo(rect.right, rect.bottom - r - len)
        ..lineTo(rect.right, rect.bottom - r)
        ..quadraticBezierTo(
          rect.right,
          rect.bottom,
          rect.right - r,
          rect.bottom,
        )
        ..lineTo(rect.right - r - len, rect.bottom),
      Path()
        ..moveTo(rect.left + r + len, rect.bottom)
        ..lineTo(rect.left + r, rect.bottom)
        ..quadraticBezierTo(rect.left, rect.bottom, rect.left, rect.bottom - r)
        ..lineTo(rect.left, rect.bottom - r - len),
    ];
    for (final corner in corners) {
      canvas.drawPath(corner, paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
