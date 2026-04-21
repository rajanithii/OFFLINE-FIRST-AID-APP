import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:google_fonts/google_fonts.dart';
import '../services/app_state.dart';
import '../services/ambulance_service.dart';
import '../engine/decision_engine.dart';
import '../widgets/emergency_button.dart';
import '../widgets/quick_access_grid.dart';
import '../widgets/pulse_ring.dart';
import '../utils/theme.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with TickerProviderStateMixin {
  late AnimationController _pulseController;
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..repeat(reverse: true);

    _initEngine();
  }

  Future<void> _initEngine() async {
    final engine = DecisionEngine();
    await engine.initialize();
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  void _triggerEmergencyMode() {
    HapticFeedback.heavyImpact();
    Navigator.pushNamed(context, '/emergency');
  }

  Future<void> _callAmbulance() async {
    HapticFeedback.heavyImpact();
    
    // Show confirmation dialog
    final confirm = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => _AmbulanceDialog(),
    );

    if (confirm == true) {
      await AmbulanceService.instance.callAmbulance();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: isDark
                ? [AidNowTheme.darkBg, const Color(0xFF0A0C11)]
                : [AidNowTheme.lightBg, const Color(0xFFEEF2F7)],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              // ─── Top Bar ─────────────────────────────────────
              _buildTopBar(theme),

              // ─── Scrollable Content ───────────────────────────
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Column(
                    children: [
                      const SizedBox(height: 24),

                      // ─── Status Indicator ──────────────────────
                      _buildStatusBadge()
                          .animate()
                          .fadeIn(duration: 400.ms)
                          .slideY(begin: -0.2),

                      const SizedBox(height: 32),

                      // ─── Big Emergency Button ──────────────────
                      _buildEmergencyButton()
                          .animate()
                          .fadeIn(delay: 200.ms, duration: 400.ms)
                          .scale(begin: const Offset(0.9, 0.9)),

                      const SizedBox(height: 20),

                      // ─── Call Ambulance Button ─────────────────
                      _buildAmbulanceButton()
                          .animate()
                          .fadeIn(delay: 300.ms, duration: 400.ms)
                          .slideY(begin: 0.2),

                      const SizedBox(height: 32),

                      // ─── Quick Access ─────────────────────────
                      _buildSectionLabel('QUICK ACCESS', theme)
                          .animate()
                          .fadeIn(delay: 400.ms),

                      const SizedBox(height: 12),

                      QuickAccessGrid(
                        onCaseSelected: (emergencyCase) {
                          context.read<AppState>().startEmergency(
                            emergencyCase,
                            source: 'manual',
                          );
                          Navigator.pushNamed(context, '/instructions');
                        },
                      ).animate().fadeIn(delay: 500.ms),

                      const SizedBox(height: 32),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTopBar(ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      child: Row(
        children: [
          // Logo
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: AidNowTheme.emergencyRed,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(Icons.local_hospital, color: Colors.white, size: 20),
              ),
              const SizedBox(width: 10),
              Text(
                'AIDNOW',
                style: theme.textTheme.headlineMedium?.copyWith(
                  color: AidNowTheme.emergencyRed,
                  letterSpacing: 2,
                ),
              ),
            ],
          ),
          const Spacer(),
          // Offline badge
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: AidNowTheme.safeGreen.withOpacity(0.15),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AidNowTheme.safeGreen.withOpacity(0.4)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 6, height: 6,
                  decoration: BoxDecoration(
                    color: AidNowTheme.safeGreen,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 5),
                Text(
                  'OFFLINE',
                  style: TextStyle(
                    color: AidNowTheme.safeGreen,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          IconButton(
            onPressed: () => Navigator.pushNamed(context, '/settings'),
            icon: const Icon(Icons.settings_outlined),
            color: AidNowTheme.textSecondary,
          ),
        ],
      ),
    );
  }

  Widget _buildStatusBadge() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: AidNowTheme.safeGreen.withOpacity(0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AidNowTheme.safeGreen.withOpacity(0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.shield_outlined, color: AidNowTheme.safeGreen, size: 16),
          const SizedBox(width: 8),
          Text(
            'AI Ready • Voice Active • All Systems Online',
            style: TextStyle(
              color: AidNowTheme.safeGreen,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmergencyButton() {
    return GestureDetector(
      onTap: _triggerEmergencyMode,
      child: Stack(
        alignment: Alignment.center,
        children: [
          const PulseRing(color: AidNowTheme.emergencyRed),
          Container(
            width: 210,
            height: 210,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const RadialGradient(
                colors: [
                  Color(0xFFFF5F6D),
                  AidNowTheme.emergencyRed,
                  Color(0xFF8B0000),
                ],
                stops: [0.0, 0.7, 1.0],
              ),
              boxShadow: [
                BoxShadow(
                  color: AidNowTheme.emergencyRed.withOpacity(0.6),
                  blurRadius: 40,
                  spreadRadius: 10,
                ),
                const BoxShadow(
                  color: Colors.white24,
                  offset: Offset(-4, -4),
                  blurRadius: 10,
                ),
              ],
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Text('🆘', style: TextStyle(fontSize: 52))
                    .animate(onPlay: (controller) => controller.repeat())
                    .scale(duration: 1000.ms, curve: Curves.easeInOut)
                    .then()
                    .scale(duration: 1000.ms, curve: Curves.easeInOut),
                const SizedBox(height: 8),
                Text(
                  'EMERGENCY',
                  style: GoogleFonts.rajdhani(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 2,
                  ),
                ),
                Text(
                  'TAP FOR AI HELP',
                  style: GoogleFonts.inter(
                    color: Colors.white70,
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 1.5,
                  ),
                ),
              ],
            ),
          ).animate(onPlay: (controller) => controller.repeat(reverse: true))
           .scale(begin: const Offset(1, 1), end: const Offset(1.05, 1.05), duration: 1500.ms, curve: Curves.easeInOut),
        ],
      ),
    );
  }

  Widget _buildAmbulanceButton() {
    return SizedBox(
      width: double.infinity,
      child: ElevatedButton.icon(
        onPressed: _callAmbulance,
        style: ElevatedButton.styleFrom(
          backgroundColor: const Color(0xFF1565C0),
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(vertical: 18),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          elevation: 0,
        ),
        icon: const Icon(Icons.local_hospital_rounded, size: 24),
        label: const Text(
          'CALL AMBULANCE  108',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: 1.5),
        ),
      ),
    );
  }

  Widget _buildSectionLabel(String label, ThemeData theme) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Text(
        label,
        style: theme.textTheme.labelLarge?.copyWith(
          color: AidNowTheme.textSecondary,
          fontSize: 12,
          letterSpacing: 2,
        ),
      ),
    );
  }
}

class _AmbulanceDialog extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AidNowTheme.darkCard,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: const Row(
        children: [
          Icon(Icons.local_hospital_rounded, color: Colors.blue, size: 28),
          SizedBox(width: 10),
          Text('Call Ambulance?', style: TextStyle(color: Colors.white)),
        ],
      ),
      content: const Text(
        'This will call 108 (Emergency Services). Only call if there is a real emergency.',
        style: TextStyle(color: AidNowTheme.textSecondary),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel', style: TextStyle(color: AidNowTheme.textSecondary)),
        ),
        ElevatedButton(
          onPressed: () => Navigator.pop(context, true),
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.blue,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
          child: const Text('CALL 108', style: TextStyle(fontWeight: FontWeight.w800)),
        ),
      ],
    );
  }
}
