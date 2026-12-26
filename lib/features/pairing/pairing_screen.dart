import 'package:flutter/foundation.dart' show kIsWeb;
import '../../core/localization.dart';
import 'dart:async';
import 'package:app_links/app_links.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../core/device.dart';
import '../../core/pair_code.dart';
import '../../core/platform.dart';
import '../../core/signaling.dart';
import '../../core/theme.dart';
import '../../data/code_pairing_service.dart';
import '../../data/pairing_service.dart';
import '../../data/cloud/cloud_providers.dart';
import '../../data/providers.dart';
import '../../widgets/adaptive.dart';
import '../../widgets/technical_details.dart';

/// The pairing flow has three steps, driven by the serverless double-QR
/// handshake: scan the desktop's offer, show our answer back, then connect.
/// With a short code ([_Phase.code]) there is nothing to scan: the code is
/// typed, and the person confirms on Desktop the number this screen shows.
enum _Phase { scan, answer, code, connecting }

/// First-run screen: scan Specrails Desktop's offer QR, show the answer QR back
/// (the desktop scans it with its webcam), and the WebRTC DataChannel opens —
/// no server, no LAN host, no certificates.
class PairingScreen extends ConsumerStatefulWidget {
  /// True when pushed from Welcome (shows a back button and pops itself after a
  /// successful pairing so the gate below can show Home).
  final bool canGoBack;
  const PairingScreen({super.key, this.canGoBack = false});
  @override
  ConsumerState<PairingScreen> createState() => _PairingScreenState();
}

class _PairingScreenState extends ConsumerState<PairingScreen> {
  _Phase _phase = _Phase.scan;
  String? _error;
  String? _statusText;
  String? _answerToken;
  bool _handled = false;
  PairingSession? _session;
  CodePairingSession? _codeSession;
  /// The number to compare with Desktop's, once the connection derived it.
  String? _codeCheck;
  String? _codeHub;
  final _appLinks = AppLinks();
  StreamSubscription<Uri>? _linkSub;

  @override
  void initState() {
    super.initState();
    // Deep-link pairing: an `specrails://pair?o=…` link (or env seed for headless
    // automation) starts the handshake with zero typing.
    _appLinks.getInitialLink().then(_onLink).catchError((_) {});
    _linkSub = _appLinks.uriLinkStream.listen(_onLink, onError: (_) {});
    const envLink = String.fromEnvironment('SPECRAILS_PAIR');
    if (envLink.isNotEmpty) {
      final offer = OfferPayload.tryParse(envLink);
      if (offer != null) {
        _handled = true;
        WidgetsBinding.instance.addPostFrameCallback((_) => _start(offer));
      }
    }
  }

  void _onLink(Uri? uri) {
    if (uri == null || _handled) return;
    final offer = OfferPayload.tryParse(uri.toString());
    if (offer != null) {
      _handled = true;
      _start(offer);
    }
  }

  @override
  void dispose() {
    _linkSub?.cancel();
    _session?.abort();
    _codeSession?.abort();
    super.dispose();
  }

  Future<void> _start(OfferPayload offer) async {
    if (_session != null) return;
    final session = PairingSession(
      offer: offer,
      deviceName: deviceLabel(),
      platform: platformName(),
    );
    _session = session;
    setState(() {
      _phase = _Phase.answer;
      _error = null;
      _statusText = null;
      _answerToken = null;
    });
    try {
      final token = await session.createAnswer();
      if (!mounted) return;
      setState(() => _answerToken = token);
      // Phase 2: the desktop scans this answer QR → channel opens → welcome.
      final conn = await session.awaitWelcome();
      if (!mounted) return;
      setState(() {
        _phase = _Phase.connecting;
        _statusText = context.trf('Connecting to {name}…', {'name': conn.hubName});
      });
      // Ownership of the live transport moves to the app session here.
      final fromCloud = ref.read(sourceProvider) == DataSource.cloud;
      await ref.read(desktopProvider.notifier).pair(conn, session.transport);
      if (offer.language != null && mounted) {
        await ref.read(languageProvider.notifier).set(offer.language!);
      }
      _session = null;
      // Coming from the cloud, the change of source closes this already.
      if (mounted && widget.canGoBack && !fromCloud) {
        Navigator.of(context).popUntil((r) => r.isFirst);
      }
    } catch (e) {
      await session.abort();
      _session = null;
      if (mounted) {
        setState(() {
          _phase = _Phase.scan;
          _error = e.toString();
          _handled = false;
          _answerToken = null;
        });
      }
    }
  }

  /// Pairs with the Desktop showing [code].
  Future<void> _startCode(String code) async {
    if (_session != null || _codeSession != null) return;
    final session = CodePairingSession(code: code, deviceName: deviceLabel(), platform: platformName());
    _codeSession = session;
    setState(() {
      _phase = _Phase.code;
      _error = null;
      _statusText = null;
      _codeCheck = null;
      _codeHub = null;
    });
    try {
      final conn = await session.run(
        onCheck: (check, hubName) {
          if (mounted && identical(_codeSession, session)) setState(() { _codeCheck = check; _codeHub = hubName; });
        },
      );
      if (!mounted || !identical(_codeSession, session)) return;
      setState(() {
        _phase = _Phase.connecting;
        _statusText = context.trf('Connecting to {name}…', {'name': conn.hubName});
      });
      // Ownership of the live transport moves to the app session here.
      final fromCloud = ref.read(sourceProvider) == DataSource.cloud;
      await ref.read(desktopProvider.notifier).pair(conn, session.transport);
      _codeSession = null;
      // Coming from the cloud, the change of source closes this already.
      if (mounted && widget.canGoBack && !fromCloud) {
        Navigator.of(context).popUntil((r) => r.isFirst);
      }
    } catch (e) {
      if (!identical(_codeSession, session)) return; // the person cancelled
      await session.abort();
      _codeSession = null;
      if (mounted) {
        setState(() {
          _phase = _Phase.scan;
          _error = codePairingMessage(e);
          _handled = false;
        });
      }
    }
  }

  void _onDetect(BarcodeCapture capture) {
    if (_handled || _phase != _Phase.scan) return;
    for (final b in capture.barcodes) {
      final raw = b.rawValue;
      if (raw == null) continue;
      final offer = OfferPayload.tryParse(raw);
      if (offer != null) {
        _handled = true;
        _start(offer);
        return;
      }
    }
  }

  Future<void> _manualEntry() async {
    final controller = TextEditingController();
    // A browser that withholds clipboard reads never answers: prefill only
    // when it does, and open the dialog either way.
    ClipboardData? clip;
    try {
      clip = await Clipboard.getData(Clipboard.kTextPlain).timeout(const Duration(milliseconds: 800));
    } catch (_) {}
    final clipText = clip?.text ?? '';
    if (OfferPayload.tryParse(clipText) != null) controller.text = clipText.trim();
    if (!mounted) return;
    final raw = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: context.colors.surface,
        title: const AppText('Enter pairing code'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppText(
              'Type the code Specrails Desktop shows.',
              style: TextStyle(color: context.colors.textMuted, fontSize: 13),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              autofocus: true,
              minLines: 1,
              maxLines: 4,
              keyboardType: TextInputType.visiblePassword,
              textCapitalization: TextCapitalization.characters,
              // Codes are capitals: show them so, however they are typed. (The long
              // code an older Desktop copies is case-sensitive and is left as pasted.)
              inputFormatters: [pairCodeInput],
              textInputAction: TextInputAction.done,
              autocorrect: false,
              enableSuggestions: false,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 22, letterSpacing: 2, fontFeatures: [FontFeature.tabularFigures()]),
              decoration: const InputDecoration(hintText: 'XXXX XXXX'),
              onSubmitted: (value) => Navigator.pop(ctx, value),
            ),
            const SizedBox(height: 8),
            TextButton.icon(
              icon: const Icon(Icons.content_paste, size: 18),
              label: const AppText('Paste from clipboard'),
              onPressed: () async {
                final c = await Clipboard.getData(Clipboard.kTextPlain);
                if (c?.text != null) controller.text = c!.text!.trim();
              },
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const AppText('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, controller.text), child: const AppText('Pair')),
        ],
      ),
    );
    if (raw == null || raw.trim().isEmpty) return;
    final code = normalizePairCode(raw);
    if (code != null) {
      _startCode(code);
      return;
    }
    // The long code an older Desktop copies ("Copy code") still pairs.
    final offer = OfferPayload.tryParse(raw);
    if (offer == null) {
      setState(() => _error = 'That is not a pairing code. Type the 8 characters Specrails Desktop shows.');
      return;
    }
    _start(offer);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppNavBar(floating: true, title: const AppText('Pair with Specrails Desktop')),
      body: SafeArea(
        top: false,
        child: switch (_phase) {
          _Phase.scan => _buildScan(),
          _Phase.answer => _buildAnswer(),
          _Phase.code => _buildCode(),
          _Phase.connecting => _buildConnecting(),
        },
      ),
    );
  }

  Widget _buildScan() {
    return Column(
      children: [
        Expanded(child: _ScannerOrFallback(onDetect: _onDetect)),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              AppText(
                'On Specrails Desktop: Settings → Mobile → Pair web companion, then scan the QR it shows. No camera? Pair with a code.',
                textAlign: TextAlign.center,
                style: TextStyle(color: context.colors.textMuted, fontSize: 13),
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                AppText(_error!, textAlign: TextAlign.center, style: TextStyle(color: context.colors.danger, fontSize: 13)),
              ],
              const SizedBox(height: 12),
              TextButton.icon(
                onPressed: _manualEntry,
                icon: const Icon(Icons.keyboard),
                label: const AppText('Pair with a code'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildAnswer() {
    final token = _answerToken;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const AppText(
              'Show this QR to Specrails Desktop',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            AppText(
              'On the desktop, point its camera at this code to finish pairing.',
              textAlign: TextAlign.center,
              style: TextStyle(color: context.colors.textMuted, fontSize: 13),
            ),
            const SizedBox(height: 24),
            if (token == null)
              const Padding(
                padding: EdgeInsets.all(48),
                child: CircularProgressIndicator(),
              )
            else
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
                child: QrImageView(
                  data: token,
                  version: QrVersions.auto,
                  size: 248,
                  backgroundColor: Colors.white,
                ),
              ),
            const SizedBox(height: 24),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                SizedBox(width: 10),
                AppText('Waiting for the desktop to scan…', style: TextStyle(color: context.colors.textMuted)),
              ],
            ),
            const SizedBox(height: 16),
            TextButton(
              onPressed: () async {
                await _session?.abort();
                _session = null;
                if (mounted) setState(() => _phase = _Phase.scan);
              },
              child: const AppText('Cancel'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCode() {
    final check = _codeCheck;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (check == null) ...[
              const CircularProgressIndicator(),
              const SizedBox(height: 16),
              AppText('Looking for Specrails Desktop…', style: TextStyle(color: context.colors.textMuted)),
            ] else ...[
              Text(
                context.trf('Confirm on {name}', {'name': _codeHub ?? 'Specrails Desktop'}),
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              AppText(
                'Check that Specrails Desktop shows this number, then choose Pair there.',
                textAlign: TextAlign.center,
                style: TextStyle(color: context.colors.textMuted, fontSize: 13),
              ),
              const SizedBox(height: 24),
              Semantics(
                label: context.trf('Check number: {digits}', {'digits': check.split('').join(' ')}),
                excludeSemantics: true,
                child: Text(
                  inHalves(check),
                  style: const TextStyle(fontSize: 44, fontWeight: FontWeight.w600, letterSpacing: 6, fontFeatures: [FontFeature.tabularFigures()]),
                ),
              ),
              const SizedBox(height: 24),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                  const SizedBox(width: 10),
                  AppText('Waiting for you to confirm on the desktop…', style: TextStyle(color: context.colors.textMuted)),
                ],
              ),
            ],
            const SizedBox(height: 16),
            TextButton(
              onPressed: () async {
                final session = _codeSession;
                _codeSession = null;
                await session?.abort();
                if (mounted) setState(() { _phase = _Phase.scan; _codeCheck = null; });
              },
              child: const AppText('Cancel'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildConnecting() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CircularProgressIndicator(),
          const SizedBox(height: 16),
          AppText(_statusText ?? 'Connecting…', style: TextStyle(color: context.colors.textMuted)),
        ],
      ),
    );
  }
}

/// MobileScanner builds on iOS, Android and web (browser camera). Elsewhere
/// (e.g. desktop) it isn't available, so we show a manual-entry prompt instead.
/// We own an explicit [MobileScannerController] so we can restart the camera on
/// resume (the plugin's own resume handler stays gated on a stale permission
/// flag after a denial) and surface the real error code with a Retry.
class _ScannerOrFallback extends StatefulWidget {
  final void Function(BarcodeCapture) onDetect;
  const _ScannerOrFallback({required this.onDetect});
  @override
  State<_ScannerOrFallback> createState() => _ScannerOrFallbackState();
}

class _ScannerOrFallbackState extends State<_ScannerOrFallback> with WidgetsBindingObserver {
  MobileScannerController? _controller;

  /// A web page served over plain http (Companion opened by LAN IP): the
  /// browser withholds the camera, so say that instead of a cryptic error.
  bool get _insecurePage => kIsWeb && !browserCameraAllowed;

  @override
  void initState() {
    super.initState();
    if (cameraScanSupported && !_insecurePage) {
      _controller = MobileScannerController(autoStart: false);
      WidgetsBinding.instance.addObserver(this);
      _start();
    }
  }

  Future<void> _start() async {
    final c = _controller;
    if (c == null) return;
    try {
      // A failed start can leave the browser's reader half built, and the
      // controller (not "running") will not stop it: every retry then fails
      // with controllerAlreadyInitialized and hides the real error. Clear it.
      if (c.value.error != null) await MobileScannerPlatform.instance.stop();
      await c.start();
    } catch (_) {
      // Surfaced by errorBuilder; nothing to do here.
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final c = _controller;
    if (c == null) return;
    switch (state) {
      case AppLifecycleState.resumed:
        _start();
      case AppLifecycleState.inactive:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
      case AppLifecycleState.hidden:
        unawaited(c.stop());
    }
  }

  @override
  void dispose() {
    if (_controller != null) {
      WidgetsBinding.instance.removeObserver(this);
      _controller?.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _controller;
    if (c == null && _insecurePage) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.no_photography_outlined, color: context.colors.textMuted, size: 40),
              const SizedBox(height: 12),
              AppText(
                'The browser only shares the camera with secure (https) pages. Open Companion over https, or use "Pair with a code" below.',
                textAlign: TextAlign.center,
                style: TextStyle(color: context.colors.textMuted),
              ),
            ],
          ),
        ),
      );
    }
    if (c == null) {
      return Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: AppText(
            'Camera scanning is available on iOS, Android and the web.\nUse "Pair with a code" below.',
            textAlign: TextAlign.center,
            style: TextStyle(color: context.colors.textMuted),
          ),
        ),
      );
    }
    return MobileScanner(
      controller: c,
      onDetect: widget.onDetect,
      placeholderBuilder: (_) => const _OpeningCamera(),
      errorBuilder: (context, error) => _CameraError(error: error, onRetry: _start),
    );
  }
}

/// Said when the camera takes more than a moment to open, or waits for the
/// person's permission.
class _OpeningCamera extends StatefulWidget {
  const _OpeningCamera();
  @override
  State<_OpeningCamera> createState() => _OpeningCameraState();
}

class _OpeningCameraState extends State<_OpeningCamera> {
  var _takesLong = false;
  late final Timer _moment;

  @override
  void initState() {
    super.initState();
    _moment = Timer(const Duration(seconds: 1), () => setState(() => _takesLong = true));
  }

  @override
  void dispose() {
    _moment.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Center(
    child: !_takesLong
        ? null
        : Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(),
              const SizedBox(height: 16),
              AppText('Opening the camera…', style: TextStyle(color: context.colors.textMuted)),
            ],
          ),
  );
}

/// Why the camera shows nothing: there is no permission, there is none, or it
/// did not open.
String cameraMessage(MobileScannerErrorCode code) => switch (code) {
  MobileScannerErrorCode.permissionDenied => 'Camera permission is off. Allow it for this site, then tap Retry — or use "Pair with a code" below.',
  MobileScannerErrorCode.unsupported => 'There is no camera here. Use "Pair with a code" below.',
  _ => 'The camera did not open. Another app may be using it: close it and tap Retry — or use "Pair with a code" below.',
};

/// Shown when the camera fails to start, with a retry if it can go otherwise.
class _CameraError extends StatelessWidget {
  final MobileScannerException error;
  final Future<void> Function() onRetry;
  const _CameraError({required this.error, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    final code = error.errorCode, isKnown = code == MobileScannerErrorCode.permissionDenied || code == MobileScannerErrorCode.unsupported;
    final words = error.errorDetails?.message ?? '';
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.no_photography_outlined, color: context.colors.textMuted, size: 40),
            const SizedBox(height: 12),
            Text(context.tr(cameraMessage(code)), textAlign: TextAlign.center, style: TextStyle(color: context.colors.textMuted)),
            if (!isKnown) TechnicalDetails(text: words.isEmpty ? code.name : words),
            if (code != MobileScannerErrorCode.unsupported) ...[
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh),
                label: const AppText('Retry'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// What to tell the person when pairing by code ended without a device.
String codePairingMessage(Object error) {
  if (error is! CodePairingException) return error.toString();
  return switch (error.failure) {
    CodePairingFailure.unknownCode => 'That code is not valid or has expired. Check the code Specrails Desktop shows, or get a new one there.',
    CodePairingFailure.offline => 'No connection to pair right now. Check your internet connection and try again.',
    CodePairingFailure.noConnection => "Could not connect to Specrails Desktop. Get a new code there and try again; on a different network, the phone and the computer may not reach each other.",
    CodePairingFailure.noCheck => 'Specrails Desktop did not complete the check. Update Specrails Desktop, get a new code and try again.',
    CodePairingFailure.declined => 'Pairing was declined on the desktop.',
    CodePairingFailure.tooManyAttempts => 'Too many attempts. Wait a few minutes, get a new code on Specrails Desktop and try again.',
    CodePairingFailure.unconfirmed => 'Nobody confirmed on the desktop in time. Get a new code there and try again.',
  };
}

/// Shows what is typed in the code field in capitals while it can still be a
/// short code; anything longer (a pasted long code) is left untouched.
final pairCodeInput = TextInputFormatter.withFunction((before, after) {
  final compact = after.text.replaceAll(RegExp(r'[\s\-.·]'), '');
  if (compact.length > pairCodeLength) return after;
  return after.copyWith(text: after.text.toUpperCase());
});
