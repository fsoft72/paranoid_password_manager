import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../config/app_colors.dart';
import '../otp/otp_parser.dart';
import 'otp_edit_screen.dart';

/// QR code scanner screen for scanning otpauth:// TOTP URIs.
///
/// Mobile only — on desktop, users are directed to manual entry instead.
/// On successful scan, navigates to [OtpEditScreen] with pre-filled data.
class OtpScanScreen extends StatefulWidget {
  const OtpScanScreen({super.key});

  @override
  State<OtpScanScreen> createState() => _OtpScanScreenState();
}

class _OtpScanScreenState extends State<OtpScanScreen> {
  final MobileScannerController _scannerController = MobileScannerController();
  bool _handled = false;

  @override
  void dispose() {
    _scannerController.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_handled) return;

    for (final barcode in capture.barcodes) {
      final rawValue = barcode.rawValue;
      if (rawValue == null) continue;
      if (!rawValue.startsWith('otpauth://')) continue;

      final entry = parseOtpAuthUri(rawValue);
      if (entry == null) continue;

      _handled = true;
      _scannerController.stop();

      // Navigate to edit screen with pre-filled data
      Get.off(() => OtpEditScreen(entry: entry));
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: AppColors.DEEP_DARK,
      appBar: AppBar(
        title: const Text('Scan QR Code'),
        backgroundColor: AppColors.NAVY_DARK,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
      ),
      body: Column(
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: const BorderRadius.vertical(bottom: Radius.circular(20)),
              child: MobileScanner(
                controller: _scannerController,
                onDetect: _onDetect,
              ),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  Text(
                    'Point your camera at a TOTP QR code',
                    style: TextStyle(fontSize: 16, color: Colors.grey[400]),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 20),
                  OutlinedButton.icon(
                    onPressed: () {
                      Get.off(() => const OtpEditScreen());
                    },
                    icon: const Icon(Icons.keyboard),
                    label: const Text('Enter manually'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: colorScheme.primary,
                      side: BorderSide(color: colorScheme.primary.withAlpha(120)),
                      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
