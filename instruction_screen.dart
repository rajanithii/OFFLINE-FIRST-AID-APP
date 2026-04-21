import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:flutter_animate/flutter_animate.dart';
import '../services/app_state.dart';
import '../services/ambulance_service.dart';
import '../engine/tts_engine.dart';
import '../models/emergency_case.dart';
import '../utils/theme.dart';

class InstructionScreen extends StatefulWidget {
  const InstructionScreen({super.key});

  @override
  State<InstructionScreen> createState() => _InstructionScreenState();
}

class _InstructionScreenState extends State<InstructionScreen> with TickerProviderStateMixin {
  Timer? _stepTimer;
  int _timerSeconds = 0;
  int _elapsed = 0;
  bool _timerRunning = false;

  late AnimationController _progressController;
  late AnimationController _pulseController;

  @override
  void initState() {
    super.initState();
    _progressController = AnimationController(vsync: this, duration: const Duration(milliseconds: 800));
    _pulseController = AnimationController(vsync: this, duration: const Duration(milliseconds: 1000))
      ..repeat(reverse: true);

    WidgetsBinding.instance.addPostFrameCallback((_) => _announceCurrentStep());
  }

  @override
  void dispose() {
    _stepTimer?.cancel();
    _progressController.dispose();
    _pulseController.dispose();
    TTSEngine.instance.stop();
    super.dispose();
  }

  void _announceCurrentStep() {
    final appState = context.read<AppState>();
    final step = appState.currentStepData;
    if (step == null || !appState.voiceGuidanceEnabled) return;

    final lang = appState.language;
    TTSEngine.instance.speakStep(
      step.step,
      step.getTitle(lang),
      step.getInstruction(lang),
    );

    // Auto-start timer if step has duration
    if (step.hasTimer && !_timerRunning) {
      _startTimer(step.durationSeconds);
    }
  }

  void _startTimer(int seconds) {
    _stepTimer?.cancel();
    setState(() {
      _timerSeconds = seconds;
      _elapsed = 0;
      _timerRunning = true;
    });

    _progressController.duration = Duration(seconds: seconds);
    _progressController.forward(from: 0);

    _stepTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (_elapsed >= _timerSeconds) {
        t.cancel();
        setState(() => _timerRunning = false);
        HapticFeedback.heavyImpact();
        final appState = context.read<AppState>();
        final msg = appState.language == 'ta-IN'
            ? 'நேரம் முடிந்தது. அடுத்த படிக்கு செல்லலாம்.'
            : appState.language == 'hi-IN'
            ? 'टाइमर पूरा हुआ। अगले कदम पर जाएं।'
            : 'Timer complete. You may proceed to the next step.';
        TTSEngine.instance.speak(msg);
      } else {
        setState(() => _elapsed++);
      }
    });
  }

  void _stopTimer() {
    _stepTimer?.cancel();
    setState(() => _timerRunning = false);
    _progressController.stop();
  }

  void _nextStep() {
    HapticFeedback.lightImpact();
    _stepTimer?.cancel();
    _progressController.reset();
    setState(() {
      _timerRunning = false;
      _elapsed = 0;
    });

    context.read<AppState>().nextStep();
    _announceCurrentStep();
  }

  void _prevStep() {
    HapticFeedback.lightImpact();
    _stepTimer?.cancel();
    _progressController.reset();
    setState(() {
      _timerRunning = false;
      _elapsed = 0;
    });

    context.read<AppState>().previousStep();
    _announceCurrentStep();
  }

  void _repeatStep() {
    TTSEngine.instance.stop();
    _announceCurrentStep();
  }

  Future<void> _callAmbulance() async {
    HapticFeedback.heavyImpact();
    await AmbulanceService.instance.callAmbulance();
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<AppState>(
      builder: (ctx, appState, _) {
        final activeCase = appState.activeCase;
        if (activeCase == null) {
          return const Scaffold(body: Center(child: Text('No active emergency')));
        }

        final step = appState.currentStepData;
        final totalSteps = appState.totalSteps;
        final currentIdx = appState.currentStep;

        return Scaffold(
          backgroundColor: AidNowTheme.darkBg,
          body: SafeArea(
            child: Column(
              children: [
                // ─── Header ──────────────────────────────────────
                _buildHeader(activeCase, appState, context),

                // ─── Step Progress ────────────────────────────────
                _buildStepIndicator(currentIdx, totalSteps),

                // ─── Main Content ─────────────────────────────────
                Expanded(
                  child: step == null
                      ? _buildCompletionScreen(activeCase)
                      : SingleChildScrollView(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            children: [
                              _buildStepCard(step, activeCase).animate().fadeIn().slideY(begin: 0.1),
                              const SizedBox(height: 20),
                              if (step.hasTimer) _buildTimerCard(step),
                              const SizedBox(height: 20),
                              _buildDosDonts(step, appState.language),
                              const SizedBox(height: 20),
                              if (activeCase.callAmbulance) _buildAmbulanceBanner(),
                            ],
                          ),
                        ),
                ),

                // ─── Bottom Navigation ────────────────────────────
                if (step != null) _buildBottomNav(appState),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildHeader(EmergencyCase activeCase, AppState appState, BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: AidNowTheme.emergencyRed.withOpacity(0.1),
        border: Border(bottom: BorderSide(color: AidNowTheme.emergencyRed.withOpacity(0.3))),
      ),
      child: Row(
        children: [
          GestureDetector(
            onTap: () {
              showDialog(
                context: context,
                builder: (ctx) => AlertDialog(
                  backgroundColor: AidNowTheme.darkCard,
                  title: const Text('Exit Emergency Mode?', style: TextStyle(color: Colors.white)),
                  content: const Text(
                    'Are you sure you want to exit? This will end the current emergency session.',
                    style: TextStyle(color: AidNowTheme.textSecondary),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Continue', style: TextStyle(color: AidNowTheme.safeGreen)),
                    ),
                    TextButton(
                      onPressed: () {
                        appState.endEmergency();
                        Navigator.pop(ctx);
                        Navigator.pushNamedAndRemoveUntil(context, '/', (_) => false);
                      },
                      child: const Text('Exit', style: TextStyle(color: AidNowTheme.emergencyRed)),
                    ),
                  ],
                ),
              );
            },
            child: const Icon(Icons.close, color: Colors.white70),
          ),
          const SizedBox(width: 12),
          Text(activeCase.icon, style: const TextStyle(fontSize: 24)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              activeCase.getName(appState.language).toUpperCase(),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.5,
              ),
            ),
          ),
          IconButton(
            onPressed: _callAmbulance,
            icon: const Icon(Icons.local_hospital, color: Colors.blue, size: 28),
            tooltip: 'Call 108',
          ),
        ],
      ),
    );
  }

  Widget _buildStepIndicator(int current, int total) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 24),
      child: Row(
        children: List.generate(total, (i) {
          final isActive = i == current;
          final isDone = i < current;
          return Expanded(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              margin: const EdgeInsets.symmetric(horizontal: 2),
              height: 4,
              decoration: BoxDecoration(
                color: isDone
                    ? AidNowTheme.safeGreen
                    : isActive
                        ? AidNowTheme.emergencyRed
                        : Colors.white.withOpacity(0.15),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _buildStepCard(EmergencyStep step, EmergencyCase activeCase) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: step.critical
              ? [AidNowTheme.emergencyRed.withOpacity(0.2), AidNowTheme.darkCard]
              : [AidNowTheme.darkCard, AidNowTheme.darkSurface],
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: step.critical
              ? AidNowTheme.emergencyRed.withOpacity(0.4)
              : Colors.white.withOpacity(0.1),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Step number + icon
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: AidNowTheme.emergencyRed,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  'STEP ${step.step}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                    letterSpacing: 1.5,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Text(step.icon, style: const TextStyle(fontSize: 24)),
              if (step.critical) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: AidNowTheme.alertOrange.withOpacity(0.2),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AidNowTheme.alertOrange.withOpacity(0.5)),
                  ),
                  child: const Text(
                    '⚠ CRITICAL',
                    style: TextStyle(color: AidNowTheme.alertOrange, fontSize: 10, fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ],
          ),

          const SizedBox(height: 16),

          // Step title
          Text(
            step.getTitle(Provider.of<AppState>(context, listen: false).language),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 24,
              fontWeight: FontWeight.w800,
              height: 1.2,
            ),
          ),

          const SizedBox(height: 12),

          // Instruction text
          Text(
            step.getInstruction(Provider.of<AppState>(context, listen: false).language),
            style: const TextStyle(
              color: Color(0xFFCDD5E0),
              fontSize: 17,
              height: 1.7,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTimerCard(EmergencyStep step) {
    final remaining = _timerSeconds - _elapsed;
    final progress = _timerSeconds > 0 ? _elapsed / _timerSeconds : 0.0;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AidNowTheme.darkCard,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AidNowTheme.accentYellow.withOpacity(0.3)),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '⏱ TIMER',
                style: TextStyle(
                  color: AidNowTheme.accentYellow,
                  fontWeight: FontWeight.w700,
                  fontSize: 12,
                  letterSpacing: 2,
                ),
              ),
              Text(
                _timerRunning
                    ? '${remaining ~/ 60}:${(remaining % 60).toString().padLeft(2, '0')}'
                    : '${step.durationSeconds ~/ 60}:${(step.durationSeconds % 60).toString().padLeft(2, '0')}',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                  fontFamily: 'monospace',
                ),
              ),
              TextButton(
                onPressed: _timerRunning ? _stopTimer : () => _startTimer(step.durationSeconds),
                child: Text(
                  _timerRunning ? 'STOP' : 'START',
                  style: TextStyle(
                    color: _timerRunning ? AidNowTheme.emergencyRed : AidNowTheme.safeGreen,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: _timerRunning ? progress : 0,
              backgroundColor: Colors.white.withOpacity(0.1),
              valueColor: AlwaysStoppedAnimation(AidNowTheme.accentYellow),
              minHeight: 8,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDosDonts(EmergencyStep step, String lang) {
    final dos = step.getDos(lang);
    final donts = step.getDonts(lang);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // DOs
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AidNowTheme.safeGreen.withOpacity(0.08),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AidNowTheme.safeGreen.withOpacity(0.3)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('✅ DO', style: TextStyle(color: AidNowTheme.safeGreen, fontWeight: FontWeight.w800, fontSize: 12)),
                const SizedBox(height: 8),
                ...dos.map((d) => Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text('• $d', style: const TextStyle(color: Color(0xFFB2DFDB), fontSize: 12, height: 1.4)),
                )),
              ],
            ),
          ),
        ),
        const SizedBox(width: 12),
        // DON'Ts
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AidNowTheme.emergencyRed.withOpacity(0.08),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AidNowTheme.emergencyRed.withOpacity(0.3)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('❌ DON\'T', style: TextStyle(color: AidNowTheme.emergencyRed, fontWeight: FontWeight.w800, fontSize: 12)),
                const SizedBox(height: 8),
                ...donts.map((d) => Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text('• $d', style: const TextStyle(color: Color(0xFFFFCDD2), fontSize: 12, height: 1.4)),
                )),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildAmbulanceBanner() {
    return GestureDetector(
      onTap: _callAmbulance,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [Color(0xFF1565C0), Color(0xFF0D47A1)]),
          borderRadius: BorderRadius.circular(14),
        ),
        child: const Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.local_hospital, color: Colors.white),
            SizedBox(width: 10),
            Text(
              'CALL AMBULANCE  108',
              style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16, letterSpacing: 1.5),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCompletionScreen(EmergencyCase activeCase) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Text('✅', style: TextStyle(fontSize: 64)),
            const SizedBox(height: 20),
            const Text(
              'All Steps Complete',
              style: TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 12),
            const Text(
              'Continue monitoring the patient.\nSeek medical care if not already done.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AidNowTheme.textSecondary, fontSize: 16, height: 1.6),
            ),
            const SizedBox(height: 32),
            ElevatedButton.icon(
              onPressed: _callAmbulance,
              icon: const Icon(Icons.local_hospital),
              label: const Text('CALL 108'),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.blue,
                padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
              ),
            ),
            const SizedBox(height: 16),
            TextButton(
              onPressed: () {
                context.read<AppState>().endEmergency();
                Navigator.pushNamedAndRemoveUntil(context, '/', (_) => false);
              },
              child: const Text('Return Home', style: TextStyle(color: AidNowTheme.textSecondary)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomNav(AppState appState) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AidNowTheme.darkSurface,
        border: Border(top: BorderSide(color: Colors.white.withOpacity(0.08))),
      ),
      child: Row(
        children: [
          // Prev button
          if (appState.hasPreviousStep)
            GestureDetector(
              onTap: _prevStep,
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AidNowTheme.darkCard,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.arrow_back_ios_new, color: Colors.white70, size: 20),
              ),
            )
          else
            const SizedBox(width: 48),

          const SizedBox(width: 12),

          // Repeat button
          GestureDetector(
            onTap: _repeatStep,
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AidNowTheme.darkCard,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(Icons.replay, color: Colors.white70, size: 20),
            ),
          ),

          const SizedBox(width: 12),

          // Next button (main)
          Expanded(
            child: GestureDetector(
              onTap: appState.hasNextStep ? _nextStep : null,
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 16),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: appState.hasNextStep
                        ? [AidNowTheme.emergencyRed, const Color(0xFFAA1111)]
                        : [Colors.grey.shade800, Colors.grey.shade700],
                  ),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      appState.hasNextStep ? 'NEXT STEP' : 'COMPLETE',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                        letterSpacing: 2,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(
                      appState.hasNextStep ? Icons.arrow_forward_ios : Icons.check,
                      color: Colors.white,
                      size: 16,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
