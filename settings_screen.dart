import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../services/app_state.dart';
import '../database/db_helper.dart';
import '../engine/tts_engine.dart';
import '../utils/theme.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  List<Map<String, dynamic>> _contacts = [];

  @override
  void initState() {
    super.initState();
    _loadContacts();
  }

  Future<void> _loadContacts() async {
    final contacts = await DBHelper.instance.getContacts();
    setState(() => _contacts = contacts);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final appState = context.watch<AppState>();

    return Scaffold(
      backgroundColor: AidNowTheme.darkBg,
      appBar: AppBar(
        backgroundColor: AidNowTheme.darkBg,
        title: Text('SETTINGS', style: theme.textTheme.headlineMedium),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new, color: Colors.white70),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          // ─── Accessibility ──────────────────────────────────
          _sectionLabel('ACCESSIBILITY'),
          const SizedBox(height: 12),
          _settingsCard([
            _switchTile(
              'Voice Guidance',
              'Read instructions aloud',
              Icons.volume_up_outlined,
              appState.voiceGuidanceEnabled,
              (val) => appState.setVoiceGuidance(val),
            ),
            _switchTile(
              'Dark Mode',
              'Dark interface for low light',
              Icons.dark_mode_outlined,
              appState.isDarkMode,
              (val) => appState.setDarkMode(val),
            ),
          ]),

          const SizedBox(height: 24),

          // ─── Language ──────────────────────────────────────
          _sectionLabel('LANGUAGE'),
          const SizedBox(height: 12),
          _settingsCard([
            ...TTSEngine.supportedLanguages.entries.map((entry) {
              final isSelected = appState.language == entry.value;
              return ListTile(
                title: Text(entry.key, style: const TextStyle(color: Colors.white, fontSize: 16)),
                trailing: isSelected
                    ? const Icon(Icons.check_circle, color: AidNowTheme.safeGreen)
                    : const Icon(Icons.radio_button_unchecked, color: Colors.white30),
                onTap: () {
                  appState.setLanguage(entry.value);
                  TTSEngine.instance.setLanguage(entry.value);
                },
              );
            }),
          ]),

          const SizedBox(height: 24),

          // ─── Emergency Contacts ────────────────────────────
          _sectionLabel('EMERGENCY CONTACTS'),
          const SizedBox(height: 12),

          ..._contacts.map((c) => _contactCard(c)),

          const SizedBox(height: 12),

          // Add contact button
          OutlinedButton.icon(
            onPressed: () => _showAddContactDialog(),
            style: OutlinedButton.styleFrom(
              foregroundColor: AidNowTheme.safeGreen,
              side: const BorderSide(color: AidNowTheme.safeGreen),
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            icon: const Icon(Icons.person_add_outlined),
            label: const Text('ADD EMERGENCY CONTACT', style: TextStyle(fontWeight: FontWeight.w700, letterSpacing: 1)),
          ),

          const SizedBox(height: 24),

          // ─── Emergency Number ──────────────────────────────
          _sectionLabel('AMBULANCE NUMBER'),
          const SizedBox(height: 12),
          _settingsCard([
            ListTile(
              title: const Text('Ambulance Number', style: TextStyle(color: Colors.white)),
              subtitle: Text(appState.ambulanceNumber, style: const TextStyle(color: AidNowTheme.textSecondary)),
              trailing: const Icon(Icons.edit, color: Colors.white30, size: 18),
              onTap: () => _showEditNumberDialog(appState),
            ),
          ]),

          const SizedBox(height: 24),

          // ─── About ────────────────────────────────────────
          _sectionLabel('ABOUT'),
          const SizedBox(height: 12),
          _settingsCard([
            ListTile(
              title: const Text('AIDNOW', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
              subtitle: const Text('v1.0.0 • Offline First Aid AI', style: TextStyle(color: AidNowTheme.textSecondary)),
              trailing: const Text('🛡️', style: TextStyle(fontSize: 20)),
            ),
            const Divider(color: Colors.white12),
            ListTile(
              title: const Text('Saves lives in the first 5 minutes', style: TextStyle(color: AidNowTheme.textSecondary, fontSize: 13)),
              leading: const Icon(Icons.favorite, color: AidNowTheme.emergencyRed, size: 18),
            ),
          ]),

          const SizedBox(height: 40),
        ],
      ),
    );
  }

  Widget _sectionLabel(String label) {
    return Text(
      label,
      style: const TextStyle(
        color: AidNowTheme.textSecondary,
        fontSize: 11,
        fontWeight: FontWeight.w700,
        letterSpacing: 2,
      ),
    );
  }

  Widget _settingsCard(List<Widget> children) {
    return Container(
      decoration: BoxDecoration(
        color: AidNowTheme.darkCard,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withOpacity(0.06)),
      ),
      child: Column(children: children),
    );
  }

  Widget _switchTile(String title, String subtitle, IconData icon, bool value, Function(bool) onChanged) {
    return SwitchListTile(
      title: Text(title, style: const TextStyle(color: Colors.white, fontSize: 16)),
      subtitle: Text(subtitle, style: const TextStyle(color: AidNowTheme.textSecondary, fontSize: 13)),
      secondary: Icon(icon, color: AidNowTheme.textSecondary),
      value: value,
      onChanged: onChanged,
      activeColor: AidNowTheme.safeGreen,
    );
  }

  Widget _contactCard(Map<String, dynamic> contact) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AidNowTheme.darkCard,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withOpacity(0.06)),
      ),
      child: Row(
        children: [
          Container(
            width: 40, height: 40,
            decoration: BoxDecoration(
              color: AidNowTheme.emergencyRed.withOpacity(0.2),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.person, color: AidNowTheme.emergencyRed, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(contact['name'] as String, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                Text(contact['phone'] as String, style: const TextStyle(color: AidNowTheme.textSecondary, fontSize: 13)),
              ],
            ),
          ),
          IconButton(
            onPressed: () async {
              await DBHelper.instance.deleteContact(contact['id'] as int);
              _loadContacts();
            },
            icon: const Icon(Icons.delete_outline, color: Colors.white30, size: 20),
          ),
        ],
      ),
    );
  }

  Future<void> _showAddContactDialog() async {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();

    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AidNowTheme.darkCard,
        title: const Text('Add Emergency Contact', style: TextStyle(color: Colors.white)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              style: const TextStyle(color: Colors.white),
              decoration: const InputDecoration(
                labelText: 'Name',
                labelStyle: TextStyle(color: AidNowTheme.textSecondary),
                enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
                focusedBorder: UnderlineInputBorder(borderSide: BorderSide(color: AidNowTheme.safeGreen)),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: phoneCtrl,
              style: const TextStyle(color: Colors.white),
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'Phone Number',
                labelStyle: TextStyle(color: AidNowTheme.textSecondary),
                enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
                focusedBorder: UnderlineInputBorder(borderSide: BorderSide(color: AidNowTheme.safeGreen)),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel', style: TextStyle(color: AidNowTheme.textSecondary)),
          ),
          ElevatedButton(
            onPressed: () async {
              if (nameCtrl.text.isNotEmpty && phoneCtrl.text.isNotEmpty) {
                await DBHelper.instance.addContact(name: nameCtrl.text, phone: phoneCtrl.text);
                Navigator.pop(ctx);
                _loadContacts();
              }
            },
            style: ElevatedButton.styleFrom(backgroundColor: AidNowTheme.safeGreen),
            child: const Text('ADD'),
          ),
        ],
      ),
    );
  }

  Future<void> _showEditNumberDialog(AppState appState) async {
    final ctrl = TextEditingController(text: appState.ambulanceNumber);

    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AidNowTheme.darkCard,
        title: const Text('Ambulance Number', style: TextStyle(color: Colors.white)),
        content: TextField(
          controller: ctrl,
          style: const TextStyle(color: Colors.white),
          keyboardType: TextInputType.phone,
          decoration: const InputDecoration(
            labelText: 'Emergency Number',
            labelStyle: TextStyle(color: AidNowTheme.textSecondary),
            hintText: '108',
            hintStyle: TextStyle(color: Colors.white24),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () {
              if (ctrl.text.isNotEmpty) appState.setAmbulanceNumber(ctrl.text);
              Navigator.pop(ctx);
            },
            child: const Text('SAVE'),
          ),
        ],
      ),
    );
  }
}
