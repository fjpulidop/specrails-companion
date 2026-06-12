import 'dart:async';
import 'dart:io' show Platform;
import 'package:app_links/app_links.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import '../../core/qr_payload.dart';
import '../../core/theme.dart';
import '../../data/pairing_service.dart';
import '../../data/providers.dart';

/// First-run screen: scan the desktop QR (or paste it), then pair.
class PairingScreen extends ConsumerStatefulWidget {
  /// True when pushed from the Welcome screen (shows the back button and pops
  /// itself after a successful pairing so the gate below can show Home).
  final bool canGoBack;
  const PairingScreen({super.key, this.canGoBack = false});
  @override
  ConsumerState<PairingScreen> createState() => _PairingScreenState();
}

class _PairingScreenState extends ConsumerState<PairingScreen> {
  bool _busy = false;
  String? _statusText;
  String? _error;
  bool _handled = false;
  final _appLinks = AppLinks();
  StreamSubscription<Uri>? _linkSub;

  @override
  void initState() {
    super.initState();
    // Deep-link pairing: tapping (or `openurl`-ing) a `specrails://pair?d=…`
    // link pairs with zero typing — works on a simulator with no camera too.
    _appLinks.getInitialLink().then(_onLink).catchError((_) {});
    _linkSub = _appLinks.uriLinkStream.listen(_onLink, onError: (_) {});
    // Test/automation seam: a pairing code passed via env auto-pairs on launch
    // (no QR, no deep-link prompt). Used to drive the simulator headlessly.
    final envLink = const String.fromEnvironment('SPECRAILS_PAIR').isNotEmpty
        ? const String.fromEnvironment('SPECRAILS_PAIR')
        : (Platform.environment['SPECRAILS_PAIR'] ?? '');
    if (envLink.isNotEmpty) {
      final qr = QrPayload.tryParse(envLink);
      if (qr != null) {
        _handled = true;
        WidgetsBinding.instance.addPostFrameCallback((_) => _pair(qr));
      }
    }
  }

  void _onLink(Uri? uri) {
    if (uri == null || _handled || _busy) return;
    final qr = QrPayload.tryParse(uri.toString());
    if (qr != null) {
      _handled = true;
      _pair(qr);
    }
  }

  @override
  void dispose() {
    _linkSub?.cancel();
    super.dispose();
  }

  String _platform() {
    try {
      if (Platform.isAndroid) return 'android';
    } catch (_) {/* web */}
    return 'ios';
  }

  Future<void> _pair(QrPayload qr) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _statusText = 'Connecting to ${qr.hubName}…';
    });
    try {
      final conn = await PairingService().pair(
        qr,
        deviceName: _deviceName(),
        platform: _platform(),
        onStatus: (s) {
          if (s == 'waiting' && mounted) {
            setState(() => _statusText = 'Waiting for approval on your Mac…');
          }
        },
      );
      await ref.read(desktopProvider.notifier).setConnection(conn);
      // The gate below swaps to HomeScreen on desktopProvider change; when this
      // screen was pushed from Welcome, also pop back down to that gate.
      if (mounted && widget.canGoBack) Navigator.of(context).popUntil((r) => r.isFirst);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _busy = false;
          _statusText = null;
          _handled = false;
        });
      }
    }
  }

  String _deviceName() {
    try {
      return Platform.localHostname;
    } catch (_) {
      return 'Mobile device';
    }
  }

  void _onDetect(BarcodeCapture capture) {
    if (_handled || _busy) return;
    for (final b in capture.barcodes) {
      final raw = b.rawValue;
      if (raw == null) continue;
      final qr = QrPayload.tryParse(raw);
      if (qr != null) {
        _handled = true;
        _pair(qr);
        return;
      }
    }
  }

  Future<void> _manualEntry() async {
    final controller = TextEditingController();
    // Auto-fill from the clipboard so the user doesn't have to fight the
    // simulator's paste menu (Flutter's Clipboard API works where long-press
    // does not).
    final clip = await Clipboard.getData(Clipboard.kTextPlain);
    final clipText = clip?.text ?? '';
    if (clipText.contains('specrails://pair') || clipText.contains('"claimId"')) {
      controller.text = clipText.trim();
    }
    if (!mounted) return;
    final raw = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text('Paste pairing code'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: controller,
              maxLines: 4,
              decoration: const InputDecoration(hintText: 'specrails://pair?d=… or the JSON'),
            ),
            const SizedBox(height: 8),
            TextButton.icon(
              icon: const Icon(Icons.content_paste, size: 18),
              label: const Text('Paste from clipboard'),
              onPressed: () async {
                final c = await Clipboard.getData(Clipboard.kTextPlain);
                if (c?.text != null) controller.text = c!.text!.trim();
              },
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, controller.text), child: const Text('Pair')),
        ],
      ),
    );
    if (raw == null || raw.trim().isEmpty) return;
    final qr = QrPayload.tryParse(raw);
    if (qr == null) {
      setState(() => _error = 'That does not look like a SpecRails pairing code.');
      return;
    }
    _pair(qr);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Pair with Specrails Desktop')),
      body: Column(
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                _ScannerOrFallback(onDetect: _onDetect),
                if (_busy)
                  Container(
                    color: Colors.black.withValues(alpha: 0.7),
                    child: Center(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        const CircularProgressIndicator(),
                        const SizedBox(height: 16),
                        Text(_statusText ?? 'Pairing…', style: const TextStyle(color: Colors.white)),
                      ]),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                const Text(
                  'On Specrails Desktop: Settings → Mobile companion → Pair device, then scan the QR.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.textMuted, fontSize: 13),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.danger, fontSize: 13)),
                ],
                const SizedBox(height: 12),
                TextButton.icon(
                  onPressed: _busy ? null : _manualEntry,
                  icon: const Icon(Icons.keyboard),
                  label: const Text('Enter code manually'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// MobileScanner only builds on iOS/Android. On other targets (macOS/web used
/// for quick checks) it throws, so we show a manual-entry prompt instead.
class _ScannerOrFallback extends StatelessWidget {
  final void Function(BarcodeCapture) onDetect;
  const _ScannerOrFallback({required this.onDetect});
  @override
  Widget build(BuildContext context) {
    bool cameraCapable = false;
    try {
      cameraCapable = Platform.isIOS || Platform.isAndroid;
    } catch (_) {
      cameraCapable = false;
    }
    if (!cameraCapable) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Camera scanning is available on iOS and Android.\nUse "Enter code manually" below.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.textMuted),
          ),
        ),
      );
    }
    return MobileScanner(
      onDetect: onDetect,
      errorBuilder: (context, error) => const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Camera unavailable here.\nUse "Enter code manually" below.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.textMuted),
          ),
        ),
      ),
    );
  }
}
