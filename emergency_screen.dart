import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:flutter_animate/flutter_animate.dart';
import '../services/app_state.dart';
import '../services/ambulance_service.dart';
import '../engine/tts_engine.dart';
import '../engine/decision_engine.dart';
import '../utils/theme.dart';

class EmergencyScreen extends StatefulWidget {
  const EmergencyScreen({super.key});

  @override
  State<EmergencyScreen> createState() => _EmergencyScreenState();
}

class _EmergencyScreenState extends State<EmergencyScreen> with TickerProviderStateMixin {
  final SpeechToText _speech = SpeechToText();
  bool _speechAvailable = false;
  bool _isListening = false;
  String _voiceText = '';
  bool _isProcessing = false;

  late AnimationController _waveController;
  late AnimationController _scanController;

  @override
  void initState() {
    super.initState();
    _waveController = AnimationController(vsync: this, duration: const Duration(milliseconds: 800))
      ..repeat(reverse: true);
    _scanController = AnimationController(vsync: this, duration: const Duration(seconds: 2))
      ..repeat();

    _initSpeech();
    TTSEngine.instance.speak('Emergency mode activated. Tap the microphone and describe what happened.');
  }

  Future<void> _initSpeech() async {
    _speechAvailable = await _speech.initialize();
    setState(() {});
  }

  Future<void> _toggleListening() async {
    HapticFeedback.mediumImpact();
    if (_isListening) {
      await _speech.stop();
      setState(() => _isListening = false);
      if (_voiceText.isNotEmpty) await _processVoice(_voiceText);
    } else {
      if (!_speechAvailable) {
        _showError('Microphone not available. Please use manual selection below.');
        return;
      }

      setState(() {
        _isListening = true;
        _voiceText = '';
      });

      await _speech.listen(
        onResult: (result) {
          setState(() => _voiceText = result.recognizedWords);
          if (result.finalResult && _voiceText.isNotEmpty) {
            _speech.stop();
            setState(() => _isListening = false);
            _processVoice(_voiceText);
          }
        },
        listenFor: const Duration(seconds: 10),
        pauseFor: const Duration(seconds: 3),
        localeId: context.read<AppState>().language,
      );
    }
  }

  Future<void> _processVoice(String transcript) async {
    setState(() => _isProcessing = true);

    final appState = context.read<AppState>();
    final result = await appState.classifyVoice(transcript);

    setState(() => _isProcessing = false);

    if (result != null) {
      appState.startEmergency(result, source: 'voice');
      if (mounted) Navigator.pushReplacementNamed(context, '/instructions');
    } else {
      _showError('Could not identify emergency. Please select from the list below or try again.');
    }
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: AidNowTheme.alertOrange,
        duration: const Duration(seconds: 4),
      ),
    );
  }

  @override
  void dispose() {
    _speech.stop();
    _waveController.dispose();
    _scanController.dispose();
    TTSEngine.instance.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      backgroundColor: AidNowTheme.darkBg,
      body: SafeArea(
        child: Column(
          children: [
            _buildHeader(theme),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Column(
                  children: [
                    const SizedBox(height: 24),
                    _buildVoiceSection(theme),
                    const SizedBox(height: 32),
                    _buildDivider(),
                    const SizedBox(height: 24),
                    _buildManualSection(theme),
                    const SizedBox(height: 32),
                    _buildQuickAmbulance(),
                    const SizedBox(height: 32),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(ThemeData theme) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: AidNowTheme.emergencyRed.withOpacity(0.1),
        border: Border(bottom: BorderSide(color: AidNowTheme.emergencyRed.withOpacity(0.3))),
      ),
      child: Row(
        children: [
          IconButton(
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.arrow_back_ios_new, color: Colors.white70),
          ),
          const Spacer(),
          Column(
            children: [
              Text(
                '🚨 EMERGENCY MODE',
                style: theme.textTheme.headlineMedium?.copyWith(color: AidNowTheme.emergencyRed),
              ),
              Text(
                'Describe the emergency',
                style: theme.textTheme.bodyMedium,
              ),
            ],
          ),
          const Spacer(),
          const SizedBox(width: 48),
        ],
      ),
    );
  }

  Widget _buildVoiceSection(ThemeData theme) {
    return Column(
      children: [
        Text(
          '🎤 VOICE DETECTION',
          style: theme.textTheme.labelLarge?.copyWith(
            color: AidNowTheme.textSecondary,
            letterSpacing: 2,
            fontSize: 12,
          ),
        ),
        const SizedBox(height: 24),

        // Voice button
        GestureDetector(
          onTap: _toggleListening,
          child: AnimatedBuilder(
            animation: _waveController,
            builder: (context, child) {
              final scale = _isListening ? 1.0 + _waveController.value * 0.15 : 1.0;
              return Transform.scale(
                scale: scale,
                child: Container(
                  width: 140,
                  height: 140,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: _isListening
                          ? [const Color(0xFF4CAF50), const Color(0xFF2E7D32)]
                          : [const Color(0xFF37474F), const Color(0xFF263238)],
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: (_isListening ? AidNowTheme.safeGreen : Colors.grey)
                            .withOpacity(_isListening ? 0.6 : 0.3),
                        blurRadius: _isListening ? 30 : 10,
                        spreadRadius: _isListening ? 8 : 2,
                      ),
                    ],
                  ),
                  child: _isProcessing
                      ? const CircularProgressIndicator(color: Colors.white, strokeWidth: 3)
                      : Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              _isListening ? Icons.mic : Icons.mic_none,
                              color: Colors.white,
                              size: 48,
                            ),
                            Text(
                              _isListening ? 'LISTENING...' : 'TAP TO SPEAK',
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1,
                              ),
                            ),
                          ],
                        ),
                ),
              );
            },
          ),
        ),

        const SizedBox(height: 20),

        // Voice transcript display
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AidNowTheme.darkCard,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: _isListening
                  ? AidNowTheme.safeGreen.withOpacity(0.5)
                  : AidNowTheme.darkSurface,
            ),
          ),
          child: Text(
            _voiceText.isEmpty
                ? _isListening
                    ? 'Listening... speak clearly'
                    : 'Say something like:\n"Heavy bleeding on arm" or\n"Person is unconscious"'
                : _voiceText,
            style: TextStyle(
              color: _voiceText.isEmpty ? AidNowTheme.textSecondary : Colors.white,
              fontSize: _voiceText.isEmpty ? 13 : 16,
              fontStyle: _voiceText.isEmpty ? FontStyle.italic : FontStyle.normal,
              height: 1.5,
            ),
            textAlign: TextAlign.center,
          ),
        ),
      ],
    );
  }

  Widget _buildDivider() {
    return Row(
      children: [
        Expanded(child: Divider(color: Colors.white.withOpacity(0.1))),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text('OR SELECT MANUALLY', style: TextStyle(color: AidNowTheme.textSecondary, fontSize: 11)),
        ),
        Expanded(child: Divider(color: Colors.white.withOpacity(0.1))),
      ],
    );
  }

  Widget _buildManualSection(ThemeData theme) {
    final cases = [
      {'id': 'bleeding_001', 'icon': '🩸', 'label': 'Bleeding', 'color': const Color(0xFFE63946)},
      {'id': 'cpr_001', 'icon': '💓', 'label': 'Cardiac\nArrest', 'color': const Color(0xFFE63946)},
      {'id': 'choking_001', 'icon': '🤐', 'label': 'Choking', 'color': const Color(0xFFFF6B35)},
      {'id': 'stroke_001', 'icon': '🧠', 'label': 'Stroke', 'color': const Color(0xFFFF6B35)},
      {'id': 'burn_001', 'icon': '🔥', 'label': 'Burns', 'color': const Color(0xFFFBB13C)},
      {'id': 'fracture_001', 'icon': '🦴', 'label': 'Fracture', 'color': const Color(0xFF2EC4B6)},
      {'id': 'seizure_001', 'icon': '⚡', 'label': 'Seizure', 'color': const Color(0xFF9C27B0)},
      {'id': 'drowning_001', 'icon': '💧', 'label': 'Drowning', 'color': const Color(0xFF2196F3)},
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'WHAT IS THE EMERGENCY?',
          style: theme.textTheme.labelLarge?.copyWith(
            color: AidNowTheme.textSecondary,
            letterSpacing: 2,
            fontSize: 12,
          ),
        ),
        const SizedBox(height: 16),
        GridView.count(
          crossAxisCount: 4,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
          children: cases.map((c) {
            final color = c['color'] as Color;
            return GestureDetector(
              onTap: () {
                HapticFeedback.mediumImpact();
                _selectManualCase(c['id'] as String);
              },
              child: Container(
                decoration: BoxDecoration(
                  color: color.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: color.withOpacity(0.3)),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(c['icon'] as String, style: const TextStyle(fontSize: 28)),
                    const SizedBox(height: 4),
                    Text(
                      c['label'] as String,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        height: 1.2,
                      ),
                    ),
                  ],
                ),
              ),
            ).animate().fadeIn(delay: (cases.indexOf(c) * 50).ms);
          }).toList(),
        ),
      ],
    );
  }

  void _selectManualCase(String caseId) {
    final engine = DecisionEngine();
    final emergencyCase = engine.getCaseById(caseId);
    if (emergencyCase != null) {
      context.read<AppState>().startEmergency(emergencyCase, source: 'manual');
      Navigator.pushReplacementNamed(context, '/instructions');
    }
  }

  Widget _buildQuickAmbulance() {
    return GestureDetector(
      onTap: () async {
        HapticFeedback.heavyImpact();
        await AmbulanceService.instance.callAmbulance();
      },
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF1565C0), Color(0xFF0D47A1)],
          ),
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: Colors.blue.withOpacity(0.4),
              blurRadius: 15,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        child: const Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.local_hospital, color: Colors.white, size: 28),
            SizedBox(width: 12),
            Text(
              'CALL AMBULANCE  108',
              style: TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w800,
                letterSpacing: 2,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// DecisionEngine import moved to top
