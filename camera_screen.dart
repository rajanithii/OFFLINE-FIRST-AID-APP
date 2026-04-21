import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';
import 'package:vibration/vibration.dart';

import '../engine/decision_engine.dart';
import '../services/app_state.dart';
import '../services/vision_service.dart';
import '../utils/theme.dart';

// ─────────────────────────────────────────────────────────────────────────────
// CameraScreen
//
// Lifecycle:
//   1. Request camera permission via permission_handler
//   2. If granted → call VisionService.initialize()
//   3. Start live frame stream → VisionService.startStream()
//   4. Subscribe to VisionService.resultStream for real-time results
//   5. Pass actionable results to DecisionEngine
//   6. On detection → vibrate + update overlay UI + offer to start protocol
// ─────────────────────────────────────────────────────────────────────────────
class CameraScreen extends StatefulWidget {
  const CameraScreen({super.key});

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen>
    with TickerProviderStateMixin {
  // ── State ──────────────────────────────────────────────────────────────────
  _ScreenState _screenState = _ScreenState.requestingPermission;
  String _statusMessage = 'Requesting camera permission...';
  VisionAnalysisResult? _latestResult;

  /// Prevents the detection card from flipping back to "Scanning" after a
  /// positive detection while the user is reading it.
  bool _detectionLocked = false;

  // ── Stream subscription ────────────────────────────────────────────────────
  StreamSubscription<VisionAnalysisResult>? _streamSub;

  // ── Animations ─────────────────────────────────────────────────────────────
  /// Pulsing ring shown around the scan overlay during detection.
  late AnimationController _pulseController;
  late Animation<double> _pulseAnim;

  /// Fade-in for the detection result card.
  late AnimationController _cardController;
  late Animation<double> _cardAnim;

  // ── Scan line animation ────────────────────────────────────────────────────
  late AnimationController _scanController;
  late Animation<double> _scanAnim;

  @override
  void initState() {
    super.initState();
    _initAnimations();
    _requestPermissionAndStart();
  }

  // ───────────────────────────────────────────────────────────────────────────
  // _initAnimations()
  // ───────────────────────────────────────────────────────────────────────────
  void _initAnimations() {
    // Pulse ring — runs only when a detection is active
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    _pulseAnim = Tween<double>(begin: 0.95, end: 1.05).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );

    // Card fade-in
    _cardController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 350),
    );
    _cardAnim =
        CurvedAnimation(parent: _cardController, curve: Curves.easeOut);

    // Scan line sweep
    _scanController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..repeat();
    _scanAnim = Tween<double>(begin: 0.0, end: 1.0).animate(_scanController);
  }

  // ───────────────────────────────────────────────────────────────────────────
  // _requestPermissionAndStart()
  // ───────────────────────────────────────────────────────────────────────────
  Future<void> _requestPermissionAndStart() async {
    final PermissionStatus status = await Permission.camera.request();

    if (!mounted) return;

    if (status.isGranted) {
      await _initializeCamera();
    } else if (status.isPermanentlyDenied) {
      _setScreenState(
        _ScreenState.permissionPermanentlyDenied,
        'Camera access permanently denied.\nEnable it in Settings to continue.',
      );
    } else {
      _setScreenState(
        _ScreenState.permissionDenied,
        'Camera access is required to detect injuries.',
      );
    }
  }

  // ───────────────────────────────────────────────────────────────────────────
  // _initializeCamera()
  // ───────────────────────────────────────────────────────────────────────────
  Future<void> _initializeCamera() async {
    _setScreenState(_ScreenState.initializing, 'Initializing camera...');

    final bool success = await VisionService.instance.initialize();

    if (!mounted) return;

    if (!success) {
      _setScreenState(
        _ScreenState.error,
        'Camera unavailable on this device.\nUse voice or manual selection.',
      );
      return;
    }

    // Camera ready — start streaming
    _setScreenState(_ScreenState.scanning, 'Scanning for injuries...');
    await _startStream();
  }

  // ───────────────────────────────────────────────────────────────────────────
  // _startStream()
  // ───────────────────────────────────────────────────────────────────────────
  Future<void> _startStream() async {
    await VisionService.instance.startStream();

    // Subscribe to the result stream
    _streamSub = VisionService.instance.resultStream.listen(
      _onFrameResult,
      onError: (Object e) {
        debugPrint('[CameraScreen] stream error: $e');
      },
    );
  }

  // ───────────────────────────────────────────────────────────────────────────
  // _onFrameResult()
  //
  // Called ~2 times per second with the latest analysis.
  // Runs on the main isolate (compute() callback marshalled back by Flutter).
  // ───────────────────────────────────────────────────────────────────────────
  void _onFrameResult(VisionAnalysisResult result) {
    if (!mounted) return;

    // If a detection is locked (user reviewing card), don't overwrite it.
    if (_detectionLocked) return;

    setState(() => _latestResult = result);

    if (result.isActionable) {
      _onDetectionTriggered(result);
    } else {
      // Reset to scanning state
      _pulseController.stop();
      _cardController.reverse();
      _setStatusMessage('Scanning... point at the injury');
    }
  }

  // ───────────────────────────────────────────────────────────────────────────
  // _onDetectionTriggered()
  //
  // Fires when the VisionService reports a confident positive detection.
  // ───────────────────────────────────────────────────────────────────────────
  Future<void> _onDetectionTriggered(VisionAnalysisResult result) async {
    if (_detectionLocked) return;
    _detectionLocked = true;

    // Haptic feedback — heavy double pulse
    HapticFeedback.heavyImpact();
    await Future.delayed(const Duration(milliseconds: 200));
    HapticFeedback.heavyImpact();

    // Vibration (if device supports it)
    if (await Vibration.hasVibrator() ?? false) {
      Vibration.vibrate(pattern: [0, 300, 150, 300]);
    }

    // Animate pulse ring + result card
    _pulseController.repeat(reverse: true);
    _cardController.forward();

    _setStatusMessage(result.description);

    // Also feed the result into DecisionEngine (for protocol mapping)
    _routeToDecisionEngine(result);
  }

  // ───────────────────────────────────────────────────────────────────────────
  // _routeToDecisionEngine()
  //
  // Maps the vision detection label to an EmergencyCase via DecisionEngine.
  // Does NOT navigate automatically — user must confirm via "START FIRST AID".
  // ───────────────────────────────────────────────────────────────────────────
  void _routeToDecisionEngine(VisionAnalysisResult result) {
    final DecisionEngine engine = DecisionEngine();
    // Trigger classification so the engine is primed when user taps the CTA.
    // We just log here; navigation happens only on explicit user tap.
    debugPrint(
        '[CameraScreen] Detection: ${result.detectionLabel} '
        '(${result.confidencePercent}) → case: ${result.suggestedCaseId}');
  }

  // ───────────────────────────────────────────────────────────────────────────
  // _proceedToFirstAid()
  //
  // Called when user taps "START FIRST AID" on the detection card.
  // ───────────────────────────────────────────────────────────────────────────
  Future<void> _proceedToFirstAid() async {
    final VisionAnalysisResult? result = _latestResult;
    if (result == null || !result.isActionable) return;

    await _stopAll();

    final DecisionEngine engine = DecisionEngine();
    await engine.initialize();
    final emergencyCase = engine.getCaseById(result.suggestedCaseId);

    if (!mounted) return;

    if (emergencyCase != null) {
      context.read<AppState>().startEmergency(emergencyCase, source: 'camera');
      Navigator.pushReplacementNamed(context, '/instructions');
    } else {
      // Fallback: navigate to emergency selection
      Navigator.pushReplacementNamed(context, '/emergency');
    }
  }

  // ───────────────────────────────────────────────────────────────────────────
  // _dismissDetection()
  //
  // User dismisses the detection card — resumes scanning.
  // ───────────────────────────────────────────────────────────────────────────
  void _dismissDetection() {
    setState(() {
      _detectionLocked = false;
      _latestResult = null;
    });
    _pulseController.stop();
    _cardController.reverse();
    _setStatusMessage('Scanning... point at the injury');
  }

  // ───────────────────────────────────────────────────────────────────────────
  // _stopAll()
  // ───────────────────────────────────────────────────────────────────────────
  Future<void> _stopAll() async {
    await _streamSub?.cancel();
    await VisionService.instance.stopStream();
  }

  // ───────────────────────────────────────────────────────────────────────────
  // Helpers
  // ───────────────────────────────────────────────────────────────────────────
  void _setScreenState(_ScreenState state, String message) {
    if (!mounted) return;
    setState(() {
      _screenState = state;
      _statusMessage = message;
    });
  }

  void _setStatusMessage(String message) {
    if (!mounted) return;
    setState(() => _statusMessage = message);
  }

  @override
  void dispose() {
    _streamSub?.cancel();
    VisionService.instance.stopStream();
    _pulseController.dispose();
    _cardController.dispose();
    _scanController.dispose();
    super.dispose();
  }

  // ───────────────────────────────────────────────────────────────────────────
  // BUILD
  // ───────────────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: [
            _buildHeader(),
            Expanded(child: _buildBody()),
            _buildStatusBar(),
          ],
        ),
      ),
    );
  }

  // ── Header ─────────────────────────────────────────────────────────────────
  Widget _buildHeader() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      color: Colors.black,
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.arrow_back_ios_new,
                color: Colors.white70, size: 20),
            onPressed: () async {
              await _stopAll();
              if (mounted) Navigator.pop(context);
            },
          ),
          const Spacer(),
          Column(
            children: [
              const Text(
                '📸  CAMERA DETECTION',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  fontSize: 14,
                  letterSpacing: 1.5,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                _scanController.isAnimating ? 'Live Scanning' : 'Ready',
                style: const TextStyle(
                    color: Colors.white38,
                    fontSize: 11,
                    letterSpacing: 0.5),
              ),
            ],
          ),
          const Spacer(),
          // Live indicator dot
          AnimatedBuilder(
            animation: _scanController,
            builder: (_, __) => Container(
              width: 8,
              height: 8,
              margin: const EdgeInsets.only(right: 16),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: _screenState == _ScreenState.scanning
                    ? AidNowTheme.safeGreen
                    : Colors.white24,
                boxShadow: _screenState == _ScreenState.scanning
                    ? [
                        BoxShadow(
                          color: AidNowTheme.safeGreen.withOpacity(0.6),
                          blurRadius: 6,
                          spreadRadius: 2,
                        )
                      ]
                    : null,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Body ───────────────────────────────────────────────────────────────────
  Widget _buildBody() {
    switch (_screenState) {
      case _ScreenState.requestingPermission:
      case _ScreenState.initializing:
        return _buildLoadingState();

      case _ScreenState.permissionDenied:
        return _buildPermissionDenied(permanent: false);

      case _ScreenState.permissionPermanentlyDenied:
        return _buildPermissionDenied(permanent: true);

      case _ScreenState.error:
        return _buildErrorState();

      case _ScreenState.scanning:
        return _buildCameraView();
    }
  }

  // ── Loading state ──────────────────────────────────────────────────────────
  Widget _buildLoadingState() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CircularProgressIndicator(
              color: AidNowTheme.safeGreen, strokeWidth: 2),
          const SizedBox(height: 20),
          Text(
            _statusMessage,
            style: const TextStyle(color: Colors.white54, fontSize: 14),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  // ── Permission denied ──────────────────────────────────────────────────────
  Widget _buildPermissionDenied({required bool permanent}) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.no_photography_outlined,
                color: Colors.white30, size: 64),
            const SizedBox(height: 20),
            Text(
              _statusMessage,
              style: const TextStyle(
                  color: Colors.white70, fontSize: 15, height: 1.6),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 28),
            ElevatedButton.icon(
              onPressed: permanent
                  ? () => openAppSettings()
                  : _requestPermissionAndStart,
              style: ElevatedButton.styleFrom(
                backgroundColor: AidNowTheme.safeGreen,
                foregroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(
                    horizontal: 28, vertical: 14),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
              icon: Icon(permanent ? Icons.settings : Icons.refresh,
                  size: 18),
              label: Text(
                permanent ? 'OPEN SETTINGS' : 'RETRY',
                style: const TextStyle(
                    fontWeight: FontWeight.w800, letterSpacing: 1.5),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Error state ────────────────────────────────────────────────────────────
  Widget _buildErrorState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.camera_alt_outlined,
                color: Colors.white30, size: 64),
            const SizedBox(height: 20),
            Text(
              _statusMessage,
              style: const TextStyle(
                  color: Colors.white70, fontSize: 14, height: 1.6),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('GO BACK',
                  style: TextStyle(
                      color: AidNowTheme.safeGreen,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.5)),
            ),
          ],
        ),
      ),
    );
  }

  // ── Live camera view ───────────────────────────────────────────────────────
  Widget _buildCameraView() {
    final controller = VisionService.instance.controller;
    if (controller == null || !controller.value.isInitialized) {
      return _buildLoadingState();
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        // ── Full-screen camera preview ───────────────────────────────────────
        CameraPreview(controller),

        // ── Dark vignette overlay ────────────────────────────────────────────
        _buildVignette(),

        // ── Animated scan corners ────────────────────────────────────────────
        _buildScanCorners(),

        // ── Animated scan line ───────────────────────────────────────────────
        _buildScanLine(),

        // ── Pulsing detection ring (visible only on detection) ───────────────
        if (_latestResult?.isActionable ?? false) _buildPulseRing(),

        // ── Detection result card ────────────────────────────────────────────
        if (_latestResult != null)
          Positioned(
            left: 16,
            right: 16,
            bottom: 16,
            child: FadeTransition(
              opacity: _cardAnim,
              child: _buildResultCard(_latestResult!),
            ),
          ),
      ],
    );
  }

  // ── Vignette overlay ───────────────────────────────────────────────────────
  Widget _buildVignette() {
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: Alignment.center,
            radius: 1.0,
            colors: [
              Colors.transparent,
              Colors.black.withOpacity(0.35),
            ],
          ),
        ),
      ),
    );
  }

  // ── Scan corners ───────────────────────────────────────────────────────────
  Widget _buildScanCorners() {
    return IgnorePointer(
      child: CustomPaint(
        painter: _ScanCornerPainter(
          color: (_latestResult?.isActionable ?? false)
              ? AidNowTheme.emergencyRed
              : AidNowTheme.safeGreen,
        ),
      ),
    );
  }

  // ── Animated scan line ─────────────────────────────────────────────────────
  Widget _buildScanLine() {
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _scanAnim,
        builder: (context, _) {
          return CustomPaint(
            painter: _ScanLinePainter(
              progress: _scanAnim.value,
              color: AidNowTheme.safeGreen,
            ),
          );
        },
      ),
    );
  }

  // ── Pulse ring ─────────────────────────────────────────────────────────────
  Widget _buildPulseRing() {
    return IgnorePointer(
      child: Center(
        child: AnimatedBuilder(
          animation: _pulseAnim,
          builder: (context, _) {
            return Transform.scale(
              scale: _pulseAnim.value,
              child: Container(
                width: 220,
                height: 220,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: AidNowTheme.emergencyRed.withOpacity(0.6),
                    width: 2.5,
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  // ── Result card ────────────────────────────────────────────────────────────
  Widget _buildResultCard(VisionAnalysisResult result) {
    final Color accentColor =
        result.isActionable ? AidNowTheme.emergencyRed : AidNowTheme.safeGreen;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.88),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: accentColor.withOpacity(0.6), width: 1.5),
        boxShadow: [
          BoxShadow(
            color: accentColor.withOpacity(0.25),
            blurRadius: 20,
            spreadRadius: 2,
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // ── Header row ─────────────────────────────────────────────────────
          Row(
            children: [
              Icon(
                result.isActionable
                    ? Icons.warning_amber_rounded
                    : Icons.radar,
                color: accentColor,
                size: 22,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  result.description,
                  style: TextStyle(
                    color: result.isActionable
                        ? Colors.white
                        : Colors.white60,
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                    letterSpacing: 0.3,
                  ),
                ),
              ),
              // Dismiss button (only shown on detection)
              if (result.isActionable)
                GestureDetector(
                  onTap: _dismissDetection,
                  child: const Icon(Icons.close,
                      color: Colors.white38, size: 18),
                ),
            ],
          ),

          // ── Confidence bar + percentage ────────────────────────────────────
          if (result.detected) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: result.confidence,
                      backgroundColor: Colors.white12,
                      valueColor: AlwaysStoppedAnimation(accentColor),
                      minHeight: 7,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  result.confidencePercent,
                  style: TextStyle(
                      color: accentColor,
                      fontSize: 13,
                      fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ],

          // ── CTA button (only on actionable detection) ──────────────────────
          if (result.isActionable) ...[
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: _proceedToFirstAid,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AidNowTheme.emergencyRed,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                  elevation: 0,
                ),
                icon: const Icon(Icons.medical_services_outlined, size: 18),
                label: const Text(
                  'START FIRST AID',
                  style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 14,
                      letterSpacing: 1.5),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ── Status bar ─────────────────────────────────────────────────────────────
  Widget _buildStatusBar() {
    return Container(
      color: Colors.black,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          // Animated scanning dot
          if (_screenState == _ScreenState.scanning)
            AnimatedBuilder(
              animation: _scanController,
              builder: (_, __) => Container(
                width: 6,
                height: 6,
                margin: const EdgeInsets.only(right: 8),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AidNowTheme.safeGreen.withOpacity(
                      0.5 + _scanController.value * 0.5),
                ),
              ),
            ),
          Text(
            _statusMessage,
            style: const TextStyle(
                color: Colors.white60,
                fontSize: 12,
                letterSpacing: 0.5),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Screen state enum
// ─────────────────────────────────────────────────────────────────────────────
enum _ScreenState {
  requestingPermission,
  initializing,
  permissionDenied,
  permissionPermanentlyDenied,
  error,
  scanning,
}

// ─────────────────────────────────────────────────────────────────────────────
// _ScanCornerPainter
//
// Draws the 4 corner brackets of the scan frame.
// Color switches red on detection, green while scanning.
// ─────────────────────────────────────────────────────────────────────────────
class _ScanCornerPainter extends CustomPainter {
  final Color color;
  _ScanCornerPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = color
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    const double margin = 48.0;
    const double len = 28.0;

    // Top-left
    canvas.drawLine(
        Offset(margin, margin), Offset(margin + len, margin), paint);
    canvas.drawLine(
        Offset(margin, margin), Offset(margin, margin + len), paint);

    // Top-right
    canvas.drawLine(Offset(size.width - margin, margin),
        Offset(size.width - margin - len, margin), paint);
    canvas.drawLine(Offset(size.width - margin, margin),
        Offset(size.width - margin, margin + len), paint);

    // Bottom-left
    canvas.drawLine(Offset(margin, size.height - margin),
        Offset(margin + len, size.height - margin), paint);
    canvas.drawLine(Offset(margin, size.height - margin),
        Offset(margin, size.height - margin - len), paint);

    // Bottom-right
    canvas.drawLine(
        Offset(size.width - margin, size.height - margin),
        Offset(size.width - margin - len, size.height - margin),
        paint);
    canvas.drawLine(
        Offset(size.width - margin, size.height - margin),
        Offset(size.width - margin, size.height - margin - len),
        paint);
  }

  @override
  bool shouldRepaint(_ScanCornerPainter old) => old.color != color;
}

// ─────────────────────────────────────────────────────────────────────────────
// _ScanLinePainter
//
// Draws an animated horizontal scan line that sweeps top → bottom.
// ─────────────────────────────────────────────────────────────────────────────
class _ScanLinePainter extends CustomPainter {
  final double progress; // 0.0 → 1.0
  final Color color;

  _ScanLinePainter({required this.progress, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    const double margin = 48.0;
    final double top = margin + (size.height - margin * 2) * progress;

    final Paint paint = Paint()
      ..shader = LinearGradient(
        colors: [
          Colors.transparent,
          color.withOpacity(0.8),
          color,
          color.withOpacity(0.8),
          Colors.transparent,
        ],
        stops: const [0.0, 0.2, 0.5, 0.8, 1.0],
      ).createShader(Rect.fromLTWH(margin, top, size.width - margin * 2, 2))
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;

    canvas.drawLine(Offset(margin, top), Offset(size.width - margin, top), paint);
  }

  @override
  bool shouldRepaint(_ScanLinePainter old) => old.progress != progress;
}