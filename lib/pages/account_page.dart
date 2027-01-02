import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../login_screen.dart';
import '../services/auth_service.dart';
import '../services/notification_service.dart';
import '../theme/accent_theme_provider.dart';
import '../theme/app_theme.dart';
import '../utils/debug_logger.dart';
import '../utils/input_validators.dart';
import '../utils/run_once.dart';
import '../widgets/menu_card.dart';
import '../widgets/status_toast.dart';
import '../services/saved_copy.dart';

/// Whom the database may suggest somebody to, as its _suggestion_group says it:
/// 'adult', 'minor', or null when it is not certain. Age is asked once, so a 17,
/// or a 16 a year later, may be 18 by now.
@visibleForTesting
String? suggestionGroup(int age, DateTime joined, DateTime now) => age >= 18
    ? 'adult'
    : age == 16 && joined.isAfter(DateTime.utc(now.year - 1, now.month, now.day, now.hour, now.minute))
        ? 'minor'
        : null;

class AccountPage extends StatefulWidget {
  const AccountPage({super.key});

  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  String? _username;

  /// Null while it is not known, and for an age that is not certain: no row.
  String? _group;
  bool _suggestMe = false;

  @override
  void initState() {
    super.initState();
    _loadUsername();
    _loadSuggestMe();
  }

  Future<void> _loadUsername() async {
    final uid = Supabase.instance.client.auth.currentUser?.id;
    if (uid == null) return;
    final profile = await Supabase.instance.client
        .from('user_profiles')
        .select('username')
        .eq('id', uid)
        .single();
    if (mounted) setState(() => _username = profile['username'] as String?);
  }

  /// A failed read leaves the row out.
  Future<void> _loadSuggestMe() async {
    try {
      final me = await Supabase.instance.client
          .rpc('get_my_profile')
          .select('age,created_at,suggest_me')
          .single();
      final group = suggestionGroup(
          me['age'] as int, DateTime.parse(me['created_at'] as String).toUtc(), DateTime.now().toUtc());
      if (!mounted) return;
      setState(() {
        _group = group;
        // Never chosen: on for adults, off for under 18s.
        _suggestMe = me['suggest_me'] as bool? ?? group == 'adult';
      });
    } catch (e) {
      if (kDebugMode) debugLog('❌ AccountPage._loadSuggestMe: $e');
    }
  }

  Future<void> _toggleSuggestMe() async {
    final on = !_suggestMe;
    setState(() => _suggestMe = on);
    try {
      await Supabase.instance.client
          .from('user_profiles')
          .update({'suggest_me': on})
          .eq('id', Supabase.instance.client.auth.currentUser!.id);
    } catch (e) {
      if (kDebugMode) debugLog('❌ AccountPage._toggleSuggestMe: $e');
      if (!mounted) return;
      setState(() => _suggestMe = !on);
      showClayToast(context, StatusKind.danger, "Couldn't save that. Check your internet and try again.");
    }
  }

  // ══════════════════════════════════════════════════════════════
  // ACCOUNT
  // ══════════════════════════════════════════════════════════════
  Future<void> _showEditUsernameDialog() async {
    var input = _username ?? '';
    final appColors = AppColors.of(context);
    String? errorText;
    bool isSaving = false;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          backgroundColor: appColors.cardBackground,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Text(
            'Change Username',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: Theme.of(dialogContext).colorScheme.onSurface,
            ),
          ),
          content: TextFormField(
            initialValue: input,
            onChanged: (v) => input = v,
            autofocus: true,
            inputFormatters: InputFormatters.username,
            decoration: InputDecoration(
              hintText: 'username',
              errorText: errorText,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
          actions: [
            TextButton(
              onPressed: isSaving ? null : () => Navigator.pop(dialogContext),
              child: Text('Cancel', style: TextStyle(color: appColors.subtleText)),
            ),
            TextButton(
              onPressed: isSaving
                  ? null
                  : () async {
                      final value = input.trim().toLowerCase();
                      final err = InputValidators.username(value);
                      if (err != null) {
                        setDialogState(() => errorText = err);
                        return;
                      }
                      if (value == _username) {
                        Navigator.pop(dialogContext);
                        return;
                      }
                      setDialogState(() {
                        isSaving = true;
                        errorText = null;
                      });
                      final saveError = await _saveUsername(value);
                      if (saveError != null) {
                        setDialogState(() {
                          isSaving = false;
                          errorText = saveError;
                        });
                        return;
                      }
                      if (dialogContext.mounted) Navigator.pop(dialogContext);
                    },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  /// Returns null on success, or a user-facing error to show inline in the
  /// dialog's errorText -- never a SnackBar, since the dialog stays open.
  Future<String?> _saveUsername(String newUsername) async {
    final uid = Supabase.instance.client.auth.currentUser?.id;
    if (uid == null) return 'Failed to update username.';
    try {
      await Supabase.instance.client
          .from('user_profiles')
          .update({'username': newUsername})
          .eq('id', uid);
      if (mounted) setState(() => _username = newUsername);
      return null;
    } on PostgrestException catch (e) {
      return e.code == '23505' ? 'That username is taken.' : 'Failed to update username.';
    }
  }

  Future<void> _showDeleteAccountSheet() {
    return showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => _DeleteAccountSheet(onConfirmed: _deleteAccount),
    );
  }

  /// Signs out only on success: a failed delete must leave the account (and
  /// session) intact.
  Future<bool> _deleteAccount() async {
    try {
      await Supabase.instance.client.functions.invoke(
        'delete-account',
        // Without this the server refuses a fully onboarded account.
        body: {'confirm_self_serve': true},
      );
    } catch (e) {
      if (kDebugMode) debugLog('❌ AccountPage._deleteAccount: $e');
      return false;
    }
    // After the delete, so a failed delete keeps this device's pushes. The
    // server row is already gone with the account; this drops the FCM token.
    await NotificationService().removeToken();
    await SavedCopy.wipe();
    await runSignOut(
      supabaseSignOut: Supabase.instance.client.auth.signOut,
      googleSignOut: AuthService.signOutGoogle,
    );
    if (!mounted) return true;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => LoginScreen()),
      (route) => false,
    );
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final appColors = AppColors.of(context);
    final palette = context.watch<AccentThemeProvider>().palette;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        // Inherits transparent bg + foreground from appBarTheme
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios, size: 18),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          'Account',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          buildMenuCard(context, [
            MenuItem(
              icon: Icons.email_outlined,
              iconColor: appColors.subtleText,
              color: appColors.sectionBackground,
              label: 'Email',
              sub: Supabase.instance.client.auth.currentUser?.email ?? '',
              showChevron: false,
            ),
            MenuItem(
              icon: Icons.person_outline,
              iconColor: appColors.subtleText,
              color: appColors.sectionBackground,
              label: 'Username',
              sub: _username ?? '',
              onTap: _showEditUsernameDialog,
            ),
          ]),
          const SizedBox(height: 14),
          if (_group != null) ...[
            buildMenuCard(context, [
              MenuItem(
                icon: Icons.people_outline,
                iconColor: appColors.subtleText,
                color: appColors.sectionBackground,
                label: 'Suggest me to others',
                sub: '${_group == 'adult' ? 'Adults' : 'Under 18s'} with 2 or more buddies in common '
                    'can see your username and avatar',
                toggled: _suggestMe,
                onTap: _toggleSuggestMe,
              ),
            ]),
            const SizedBox(height: 14),
          ],
          buildMenuCard(context, [
            MenuItem(
              icon: Icons.delete_outline,
              iconColor: palette.statusDanger,
              color: palette.statusDanger.withValues(alpha: 0.10),
              label: 'Delete Account',
              labelColor: palette.statusDanger,
              onTap: _showDeleteAccountSheet,
            ),
          ]),
        ],
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════
// DELETE ACCOUNT confirmation sheet
// ══════════════════════════════════════════════════════════════
class _DeleteAccountSheet extends StatefulWidget {
  final Future<bool> Function() onConfirmed;
  const _DeleteAccountSheet({required this.onConfirmed});

  @override
  State<_DeleteAccountSheet> createState() => _DeleteAccountSheetState();
}

class _DeleteAccountSheetState extends State<_DeleteAccountSheet> {
  final _controller = TextEditingController();
  bool _matches = false;
  bool _isDeleting = false;
  String? _error;
  final _once = RunOnce();

  @override
  void dispose() {
    _once.dispose();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _handleConfirm() async {
    setState(() {
      _isDeleting = true;
      _error = null;
    });
    final success = await widget.onConfirmed();
    // On success the whole nav stack (including this sheet) was already
    // replaced, so `mounted` is false and there's nothing left to update.
    if (!mounted) return;
    if (!success) {
      setState(() {
        _isDeleting = false;
        _error = 'Something went wrong. Please try again.';
      });
    }
  }

  Widget _consequenceRow(Color color, IconData icon, String text) {
    return Row(children: [
      Icon(icon, size: 14, color: color),
      const SizedBox(width: 8),
      Expanded(child: Text(text, style: TextStyle(fontSize: 12, color: color))),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final appColors = AppColors.of(context);
    final palette = context.watch<AccentThemeProvider>().palette;
    final cs = Theme.of(context).colorScheme;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        decoration: BoxDecoration(
          color: appColors.cardBackground,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: EdgeInsets.fromLTRB(24, 16, 24, MediaQuery.of(context).padding.bottom + 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40, height: 4,
                decoration: BoxDecoration(
                  color: appColors.divider,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 20),
            Center(
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: palette.statusDanger.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.warning_amber_rounded, color: palette.statusDanger, size: 28),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Delete your account?',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: cs.onSurface),
            ),
            const SizedBox(height: 8),
            Text(
              "This permanently deletes your profile, streaks, workout history, "
              "achievements, and coins. Your buddies keep their own data. This "
              "can't be undone.",
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: appColors.subtleText),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: palette.statusDanger.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: palette.statusDanger.withValues(alpha: 0.2), width: 0.5),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _consequenceRow(palette.statusDanger, Icons.person_outline,
                      'Delete your profile, XP, and coin balance'),
                  const SizedBox(height: 5),
                  _consequenceRow(palette.statusDanger, Icons.groups_outlined,
                      'Remove you from all buddy teams and streaks'),
                  const SizedBox(height: 5),
                  _consequenceRow(palette.statusDanger, Icons.history,
                      'Delete your workout and check-in history'),
                  const SizedBox(height: 5),
                  _consequenceRow(
                      palette.statusDanger, Icons.logout, 'Sign you out immediately'),
                ],
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _controller,
              autocorrect: false,
              textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(
                hintText: 'DELETE',
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onChanged: (v) => setState(() => _matches = v == 'DELETE'),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: TextStyle(color: palette.statusDanger, fontSize: 12)),
            ],
            const SizedBox(height: 16),
            GestureDetector(
              onTap: (_matches && !_isDeleting) ? () => _once.run(_handleConfirm) : null,
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 14),
                decoration: BoxDecoration(
                  color: _matches
                      ? palette.statusDanger
                      : palette.statusDanger.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Center(
                  child: _isDeleting
                      ? SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.of(context).readableForeground(palette.statusDanger)),
                        )
                      : Text(
                          'Delete My Account',
                          style: TextStyle(color: AppColors.of(context).readableForeground(palette.statusDanger), fontWeight: FontWeight.w800),
                        ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            GestureDetector(
              onTap: _isDeleting ? null : () => Navigator.pop(context),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 14),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: appColors.cardBorder, width: 0.5),
                ),
                child: Center(
                  child: Text(
                    'Cancel',
                    style: TextStyle(color: appColors.subtleText, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
