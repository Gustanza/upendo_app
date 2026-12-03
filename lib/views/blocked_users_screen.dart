import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../services/privacy_service.dart';
import '../utils/display_name.dart';
import '../utils/time_ago.dart';
import '../widgets/block_actions.dart';

/// Privacy & Security → Blocked users: everyone the user blocked, with
/// Unblock. Reached from the inbox menu and the privacy screen.
class BlockedUsersScreen extends StatefulWidget {
  const BlockedUsersScreen({super.key});

  @override
  State<BlockedUsersScreen> createState() => _BlockedUsersScreenState();
}

class _BlockedUsersScreenState extends State<BlockedUsersScreen> {
  final PrivacyService _privacy = PrivacyService();
  late final Stream<List<BlockedUser>> _blockedStream = _privacy.watchBlocked();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      backgroundColor: const Color(0xFFF4F6FB),
      appBar: AppBar(
        title: Text(l10n.inboxBlockedUsers),
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF1A1D2E),
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(color: const Color(0xFFE8EAF0), height: 1),
        ),
      ),
      body: StreamBuilder<List<BlockedUser>>(
        stream: _blockedStream,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return _message(l10n.errorWithDetails('${snapshot.error}'));
          }
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          final blocked = snapshot.data ?? const <BlockedUser>[];
          return ListView(
            padding: const EdgeInsets.only(bottom: 16),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Text(
                  l10n.inboxBlockingInfo,
                  style: const TextStyle(fontSize: 13, color: Color(0xFF6B7280), height: 1.4),
                ),
              ),
              if (blocked.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 48),
                  child: Column(
                    children: [
                      const Icon(Icons.block_rounded, size: 56, color: Color(0xFFD1D5DB)),
                      const SizedBox(height: 14),
                      Text(
                        l10n.inboxNoBlockedUsers,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Color(0xFF9CA3AF), fontSize: 15),
                      ),
                    ],
                  ),
                )
              else
                for (final b in blocked) _buildRow(b),
            ],
          );
        },
      ),
    );
  }

  Widget _message(String text) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            text,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFF9CA3AF), fontSize: 15),
          ),
        ),
      );

  Widget _buildRow(BlockedUser b) {
    final l10n = context.l10n;
    final name = displayName(b.name, l10n);
    final when = timeAgo(b.blockedAt);
    return Material(
      color: Colors.white,
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        leading: CircleAvatar(
          radius: 22,
          backgroundColor: const Color(0xFFFEE2E2),
          child: Text(
            nameInitial(name),
            style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFFB91C1C)),
          ),
        ),
        title: Text(name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
        subtitle: Text(
          when.isEmpty ? l10n.inboxBlockedLabel : '${l10n.inboxBlockedLabel} · $when',
          style: const TextStyle(fontSize: 12, color: Color(0xFF9CA3AF)),
        ),
        trailing: OutlinedButton(
          onPressed: () => toggleBlock(
            context,
            otherUid: b.uid,
            name: name,
            currentlyBlocked: true,
            service: _privacy,
          ),
          child: Text(l10n.inboxUnblock),
        ),
      ),
    );
  }
}
