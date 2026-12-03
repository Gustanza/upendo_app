import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../services/privacy_service.dart';
import 'blocked_users_screen.dart';

/// Inbox → Privacy & Security: "Allow new chats from anyone"
/// (users/{me}.allowNewChats, default on) and a link to Blocked users.
/// firestore.rules enforces both — this screen only edits the settings.
class PrivacySecurityScreen extends StatefulWidget {
  const PrivacySecurityScreen({super.key});

  @override
  State<PrivacySecurityScreen> createState() => _PrivacySecurityScreenState();
}

class _PrivacySecurityScreenState extends State<PrivacySecurityScreen> {
  final PrivacyService _privacy = PrivacyService();
  late final Stream<bool> _allowStream = _privacy.watchAllowNewChats();
  late final Stream<List<BlockedUser>> _blockedStream = _privacy.watchBlocked();
  // Value being saved — shown at once so the switch doesn't snap back while
  // the write is in flight; cleared when it completes or fails.
  bool? _pending;

  Future<void> _setAllow(bool value) async {
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _pending = value);
    try {
      await _privacy.setAllowNewChats(value);
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(l10n.errorWithDetails('$e'))));
    } finally {
      if (mounted) setState(() => _pending = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      backgroundColor: const Color(0xFFF4F6FB),
      appBar: AppBar(
        title: Text(l10n.inboxPrivacySecurity),
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF1A1D2E),
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(color: const Color(0xFFE8EAF0), height: 1),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 16),
        children: [
          _card(
            StreamBuilder<bool>(
              stream: _allowStream,
              builder: (context, snapshot) {
                final loading = !snapshot.hasData && !snapshot.hasError;
                final value = _pending ?? snapshot.data ?? true;
                return SwitchListTile(
                  value: value,
                  // Disabled until the real value is known, so a tap can't
                  // act on the placeholder default.
                  onChanged: loading || _pending != null ? null : _setAllow,
                  secondary: const Icon(Icons.chat_outlined, color: Color(0xFF0077C2)),
                  title: Text(
                    l10n.inboxAllowNewChats,
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                  ),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      snapshot.hasError
                          ? l10n.errorWithDetails('${snapshot.error}')
                          : l10n.inboxAllowNewChatsBody,
                      style: const TextStyle(fontSize: 12.5, height: 1.4),
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 16),
          _card(
            StreamBuilder<List<BlockedUser>>(
              stream: _blockedStream,
              builder: (context, snapshot) {
                final count = snapshot.data?.length ?? 0;
                return ListTile(
                  leading: const Icon(Icons.block_rounded, color: Colors.red),
                  title: Text(
                    l10n.inboxBlockedUsers,
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                  ),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      l10n.inboxBlockingInfo,
                      style: const TextStyle(fontSize: 12.5, height: 1.4),
                    ),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (count > 0)
                        Text(
                          '$count',
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF6B7280),
                          ),
                        ),
                      const Icon(Icons.chevron_right_rounded),
                    ],
                  ),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const BlockedUsersScreen()),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _card(Widget child) => Container(
        margin: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFE8EAF0)),
        ),
        clipBehavior: Clip.antiAlias,
        child: child,
      );
}
