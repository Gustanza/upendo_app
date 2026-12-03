import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../models/conversation_model.dart';
import '../services/conversation_service.dart';
import '../services/privacy_service.dart';
import '../utils/display_name.dart';
import '../utils/inbox_filters.dart';
import '../widgets/block_actions.dart';
import 'conversation_screen.dart';
import 'new_conversation_screen.dart';

enum _ContactAction { message, block, unblock }

/// Inbox → Contacts: everyone the user has a conversation with (one row per
/// person, sorted by name, searchable). Tap opens the chat; the row menu
/// blocks/unblocks; "New chat" searches all users (NewConversationScreen).
class InboxContactsScreen extends StatefulWidget {
  const InboxContactsScreen({super.key});

  @override
  State<InboxContactsScreen> createState() => _InboxContactsScreenState();
}

class _InboxContactsScreenState extends State<InboxContactsScreen> {
  final PrivacyService _privacy = PrivacyService();
  final TextEditingController _searchController = TextEditingController();
  late final Stream<List<ConversationModel>> _conversationsStream;
  late final Stream<Set<String>> _blockedStream;
  String _query = '';

  @override
  void initState() {
    super.initState();
    // Same query as the inbox, but every conversation (archived and
    // deleted-for-me included: deleting a chat doesn't remove the contact);
    // created once so rebuilds don't reattach it.
    _conversationsStream =
        ConversationService().getConversations(includeDeletedForMe: true);
    _blockedStream = _privacy.watchBlockedIds();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _openChat(InboxContact contact) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ConversationScreen(
          conversationId: contact.conversationId,
          otherName: contact.name,
        ),
      ),
    );
  }

  Future<void> _onAction(InboxContact contact, _ContactAction action) async {
    switch (action) {
      case _ContactAction.message:
        _openChat(contact);
      case _ContactAction.block:
      case _ContactAction.unblock:
        await toggleBlock(
          context,
          otherUid: contact.uid,
          name: contact.name,
          currentlyBlocked: action == _ContactAction.unblock,
          service: _privacy,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final uid = FirebaseAuth.instance.currentUser?.uid;

    return Scaffold(
      backgroundColor: const Color(0xFFF4F6FB),
      appBar: AppBar(
        title: Text(l10n.inboxContacts),
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF1A1D2E),
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(color: const Color(0xFFE8EAF0), height: 1),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const NewConversationScreen()),
        ),
        backgroundColor: const Color(0xFF0077C2),
        foregroundColor: Colors.white,
        icon: const Icon(Icons.person_add_alt_1_rounded),
        label: Text(l10n.inboxNewChat),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              controller: _searchController,
              onChanged: (v) => setState(() => _query = v),
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: l10n.inboxContactsSearchHint,
                prefixIcon: const Icon(Icons.search, color: Color(0xFF9CA3AF)),
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(24),
                  borderSide: BorderSide.none,
                ),
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              ),
            ),
          ),
          Expanded(
            child: uid == null
                ? const SizedBox.shrink()
                : StreamBuilder<List<ConversationModel>>(
                    stream: _conversationsStream,
                    builder: (context, snapshot) {
                      if (snapshot.hasError) {
                        return _message(l10n.errorWithDetails('${snapshot.error}'));
                      }
                      if (snapshot.connectionState == ConnectionState.waiting) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      final contacts = contactsFrom(
                        snapshot.data ?? const [],
                        myUid: uid,
                        displayNameOf: (stored) => displayName(stored, l10n),
                      );
                      if (contacts.isEmpty) return _message(l10n.inboxNoContacts);
                      final shown = filterContacts(contacts, _query);
                      if (shown.isEmpty) {
                        return _message(l10n.inboxNoSearchResults(_query.trim()));
                      }
                      return StreamBuilder<Set<String>>(
                        stream: _blockedStream,
                        initialData: const {},
                        builder: (context, blockedSnap) {
                          final blocked = blockedSnap.data ?? const {};
                          return ListView.separated(
                            // Room for the FAB over the last row.
                            padding: const EdgeInsets.only(bottom: 88),
                            itemCount: shown.length,
                            separatorBuilder: (_, _) =>
                                const Divider(height: 1, indent: 72),
                            itemBuilder: (context, i) =>
                                _buildRow(shown[i], blocked.contains(shown[i].uid)),
                          );
                        },
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _message(String text) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: const TextStyle(color: Color(0xFF9CA3AF), fontSize: 15),
        ),
      ),
    );
  }

  Widget _buildRow(InboxContact contact, bool blocked) {
    final l10n = context.l10n;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      leading: CircleAvatar(
        radius: 22,
        backgroundColor: Colors.blue.shade100,
        child: Text(
          nameInitial(contact.name),
          style: TextStyle(fontWeight: FontWeight.bold, color: Colors.blue.shade800),
        ),
      ),
      title: Text(
        contact.name,
        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
      ),
      subtitle: blocked
          ? Text(
              l10n.inboxBlockedLabel,
              style: const TextStyle(fontSize: 12, color: Color(0xFFB91C1C)),
            )
          : null,
      trailing: PopupMenuButton<_ContactAction>(
        onSelected: (a) => _onAction(contact, a),
        itemBuilder: (_) => [
          PopupMenuItem(
            value: _ContactAction.message,
            child: Text(l10n.inboxSendMessage),
          ),
          PopupMenuItem(
            value: blocked ? _ContactAction.unblock : _ContactAction.block,
            child: Text(
              blocked ? l10n.inboxUnblock : l10n.inboxBlock,
              style: TextStyle(color: blocked ? null : Colors.red),
            ),
          ),
        ],
      ),
      onTap: () => _openChat(contact),
    );
  }
}
