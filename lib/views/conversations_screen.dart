import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../l10n/l10n.dart';
import '../models/conversation_model.dart';
import '../services/conversation_service.dart';
import '../services/privacy_service.dart';
import '../utils/display_name.dart';
import '../utils/inbox_filters.dart';
import '../utils/time_ago.dart';
import '../widgets/block_actions.dart';
import 'blocked_users_screen.dart';
import 'conversation_screen.dart';
import 'inbox_contacts_screen.dart';
import 'new_conversation_screen.dart';
import 'privacy_security_screen.dart';

enum _InboxMenu { privacy, blocked }

enum _RowAction { markRead, archive, unarchive, block, unblock, delete }

/// The inbox: search field, All · Unread · Archived chips and the
/// conversation list. Unread state comes from the per-user read marker
/// (lastReadAt.{uid}), archive from archivedAt.{uid}; see inbox_filters.dart
/// for the rules.
class ConversationsScreen extends StatefulWidget {
  const ConversationsScreen({super.key});

  @override
  State<ConversationsScreen> createState() => _ConversationsScreenState();
}

class _ConversationsScreenState extends State<ConversationsScreen> {
  final ConversationService _service = ConversationService();
  final PrivacyService _privacy = PrivacyService();
  final TextEditingController _searchController = TextEditingController();
  late final Stream<List<ConversationModel>> _conversationsStream;
  late final Stream<Set<String>> _blockedStream;
  InboxFilter _filter = InboxFilter.all;
  String _query = '';

  @override
  void initState() {
    super.initState();
    // Created once here (not inline in build()) so rebuilds don't tear down
    // and reattach the Firestore listeners — same pattern as _convStream in
    // home_dashboard.dart.
    _conversationsStream = _service.getConversations();
    _blockedStream = _privacy.watchBlockedIds();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _snack(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<bool> _confirmDelete(String otherName) async {
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(l10n.deleteChatTitle(otherName)),
        content: Text(l10n.deleteChatBody),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l10n.cancel)),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l10n.delete,
                style: const TextStyle(color: Colors.red, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  // Hides the chat for this user only — the other participant keeps the
  // full history, and a new message from them brings it back here.
  Future<bool> _deleteForMe(ConversationModel c, String otherName) async {
    if (!await _confirmDelete(otherName)) return false;
    try {
      await _service.deleteConversationForMe(c.id);
      if (mounted) _snack(context.l10n.chatDeleted);
      return true;
    } catch (e) {
      if (mounted) _snack(context.l10n.deleteFailed('$e'));
      return false;
    }
  }

  // Not awaited to completion: the local snapshot moves the row at once
  // (also offline); a rules/server failure rolls it back and is reported.
  void _setArchived(ConversationModel c, bool archived) {
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    _service.setArchived(c.id, archived).catchError((Object e) {
      messenger.showSnackBar(SnackBar(content: Text(l10n.errorWithDetails('$e'))));
    });
    messenger.showSnackBar(SnackBar(
      content: Text(archived ? l10n.inboxArchivedSnack : l10n.inboxUnarchivedSnack),
    ));
  }

  void _markRead(ConversationModel c) {
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    _service.markRead(c.id).catchError((Object e) {
      messenger.showSnackBar(SnackBar(content: Text(l10n.errorWithDetails('$e'))));
    });
  }

  Future<void> _showRowActions(
    ConversationModel c,
    String uid,
    String otherName,
    bool blocked,
  ) async {
    final l10n = context.l10n;
    final archived = c.isArchivedFor(uid);
    final action = await showModalBottomSheet<_RowAction>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Text(
                otherName,
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
              ),
            ),
            if (c.isUnreadFor(uid))
              ListTile(
                leading: const Icon(Icons.mark_chat_read_outlined),
                title: Text(l10n.inboxMarkRead),
                onTap: () => Navigator.pop(ctx, _RowAction.markRead),
              ),
            ListTile(
              leading: Icon(archived ? Icons.unarchive_outlined : Icons.archive_outlined),
              title: Text(archived ? l10n.inboxUnarchive : l10n.inboxArchive),
              onTap: () => Navigator.pop(
                  ctx, archived ? _RowAction.unarchive : _RowAction.archive),
            ),
            ListTile(
              leading: Icon(blocked ? Icons.lock_open_rounded : Icons.block_rounded),
              title: Text(blocked ? l10n.inboxUnblock : l10n.inboxBlock),
              onTap: () => Navigator.pop(
                  ctx, blocked ? _RowAction.unblock : _RowAction.block),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline_rounded, color: Colors.red),
              title: Text(l10n.delete, style: const TextStyle(color: Colors.red)),
              onTap: () => Navigator.pop(ctx, _RowAction.delete),
            ),
          ],
        ),
      ),
    );
    if (action == null || !mounted) return;
    switch (action) {
      case _RowAction.markRead:
        _markRead(c);
      case _RowAction.archive:
        _setArchived(c, true);
      case _RowAction.unarchive:
        _setArchived(c, false);
      case _RowAction.block:
      case _RowAction.unblock:
        await toggleBlock(
          context,
          otherUid: c.otherParticipantId(uid),
          name: otherName,
          currentlyBlocked: action == _RowAction.unblock,
          service: _privacy,
        );
      case _RowAction.delete:
        await _deleteForMe(c, otherName);
    }
  }

  void _openChat(ConversationModel c, String otherName) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ConversationScreen(conversationId: c.id, otherName: otherName),
      ),
    );
  }

  void _push(Widget screen) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
  }

  @override
  Widget build(BuildContext context) {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    final l10n = context.l10n;

    return Scaffold(
      backgroundColor: const Color(0xFFF4F6FB),
      appBar: AppBar(
        title: Text(l10n.messagesTitle),
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF1A1D2E),
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        actions: [
          IconButton(
            onPressed: () => _push(const InboxContactsScreen()),
            icon: const Icon(Icons.contacts_outlined),
            tooltip: l10n.inboxContacts,
          ),
          IconButton(
            onPressed: () => _push(const NewConversationScreen()),
            icon: const Icon(Icons.person_add_alt_1_rounded),
            tooltip: l10n.newMessage,
          ),
          PopupMenuButton<_InboxMenu>(
            onSelected: (choice) => _push(choice == _InboxMenu.privacy
                ? const PrivacySecurityScreen()
                : const BlockedUsersScreen()),
            itemBuilder: (_) => [
              PopupMenuItem(
                value: _InboxMenu.privacy,
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.shield_outlined),
                  title: Text(l10n.inboxPrivacySecurity),
                ),
              ),
              PopupMenuItem(
                value: _InboxMenu.blocked,
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.block_rounded),
                  title: Text(l10n.inboxBlockedUsers),
                ),
              ),
            ],
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(57),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: SizedBox(
                  height: 48,
                  child: TextField(
                    controller: _searchController,
                    onChanged: (v) => setState(() => _query = v),
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      hintText: l10n.inboxSearchHint,
                      prefixIcon: const Icon(Icons.search, color: Color(0xFF9CA3AF)),
                      suffixIcon: _query.isEmpty
                          ? null
                          : IconButton(
                              icon: const Icon(Icons.close_rounded, color: Color(0xFF9CA3AF)),
                              tooltip: l10n.inboxCloseSearch,
                              onPressed: () {
                                _searchController.clear();
                                setState(() => _query = '');
                              },
                            ),
                      filled: true,
                      fillColor: const Color(0xFFF4F6FB),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24),
                        borderSide: BorderSide.none,
                      ),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    ),
                  ),
                ),
              ),
              Container(color: const Color(0xFFE8EAF0), height: 1),
            ],
          ),
        ),
      ),
      body: uid == null
          ? const SizedBox.shrink()
          : StreamBuilder<List<ConversationModel>>(
              stream: _conversationsStream,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return _message(
                    Icons.error_outline_rounded,
                    l10n.errorWithDetails('${snapshot.error}'),
                  );
                }
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                final all = snapshot.data ?? const <ConversationModel>[];
                return StreamBuilder<Set<String>>(
                  stream: _blockedStream,
                  initialData: const {},
                  builder: (context, blockedSnap) =>
                      _buildInbox(all, uid, blockedSnap.data ?? const {}),
                );
              },
            ),
    );
  }

  Widget _buildInbox(List<ConversationModel> all, String uid, Set<String> blocked) {
    final l10n = context.l10n;
    String nameOf(ConversationModel c) =>
        displayName(c.otherParticipantName(uid), l10n);
    final counts = countInbox(all, uid);
    final shown = filterInbox(
      all,
      myUid: uid,
      filter: _filter,
      query: _query,
      nameOf: nameOf,
    );

    return Column(
      children: [
        _buildChips(counts),
        Expanded(
          child: shown.isEmpty
              ? _emptyState(all.isEmpty)
              : ListView.separated(
                  padding: const EdgeInsets.only(bottom: 8),
                  itemCount: shown.length,
                  separatorBuilder: (_, _) => const Divider(height: 1, indent: 72),
                  itemBuilder: (context, i) {
                    final c = shown[i];
                    return _buildRow(
                      c,
                      uid,
                      nameOf(c),
                      blocked.contains(c.otherParticipantId(uid)),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildChips(InboxCounts counts) {
    final l10n = context.l10n;
    Widget chip(InboxFilter f, String label, {int badge = 0}) {
      final selected = _filter == f;
      return Padding(
        padding: const EdgeInsets.only(right: 8),
        child: ChoiceChip(
          selected: selected,
          showCheckmark: false,
          onSelected: (_) => setState(() => _filter = f),
          label: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(label),
              if (badge > 0) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(
                    color: Colors.red,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    badgeLabel(badge),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ],
          ),
          labelStyle: TextStyle(
            fontSize: 13,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? const Color(0xFF0077C2) : const Color(0xFF4B5563),
          ),
          selectedColor: const Color(0xFFE0F0FB),
          backgroundColor: Colors.white,
          side: BorderSide(
            color: selected ? const Color(0xFF0077C2) : const Color(0xFFE8EAF0),
          ),
        ),
      );
    }

    return SizedBox(
      height: 52,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 4),
        children: [
          chip(InboxFilter.all, l10n.inboxFilterAll),
          chip(InboxFilter.unread, l10n.inboxFilterUnread, badge: counts.unread),
          // Label carries the total archived; the red badge flags archived
          // chats with unread messages (a new message doesn't unarchive).
          chip(
            InboxFilter.archived,
            counts.archived > 0
                ? '${l10n.inboxFilterArchived} (${counts.archived})'
                : l10n.inboxFilterArchived,
            badge: counts.archivedUnread,
          ),
        ],
      ),
    );
  }

  Widget _message(IconData icon, String text) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 56, color: const Color(0xFFD1D5DB)),
            const SizedBox(height: 14),
            Text(
              text,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xFF9CA3AF), fontSize: 15),
            ),
          ],
        ),
      ),
    );
  }

  Widget _emptyState(bool noConversationsAtAll) {
    final l10n = context.l10n;
    if (_query.trim().isNotEmpty) {
      return _message(Icons.search_off_rounded, l10n.inboxNoSearchResults(_query.trim()));
    }
    if (noConversationsAtAll) {
      return _message(Icons.chat_bubble_outline_rounded, l10n.noConversationsYet);
    }
    return switch (_filter) {
      InboxFilter.unread =>
        _message(Icons.mark_chat_read_outlined, l10n.inboxNoUnread),
      InboxFilter.archived =>
        _message(Icons.archive_outlined, l10n.inboxNoArchived),
      InboxFilter.all =>
        _message(Icons.chat_bubble_outline_rounded, l10n.noConversationsYet),
    };
  }

  Widget _buildRow(ConversationModel c, String uid, String otherName, bool blocked) {
    final l10n = context.l10n;
    final unread = c.isUnreadFor(uid);
    final archived = c.isArchivedFor(uid);
    final preview = c.lastMessageText ?? l10n.startConversation;

    // Swipe right: archive / unarchive. Swipe left (or long-press → Delete):
    // delete the chat for me.
    return Dismissible(
      key: ValueKey(c.id),
      direction: DismissDirection.horizontal,
      confirmDismiss: (direction) async {
        if (direction == DismissDirection.endToStart) {
          return _deleteForMe(c, otherName);
        }
        _setArchived(c, !archived);
        return true;
      },
      background: Container(
        color: const Color(0xFF0077C2),
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Icon(
          archived ? Icons.unarchive_outlined : Icons.archive_outlined,
          color: Colors.white,
        ),
      ),
      secondaryBackground: Container(
        color: Colors.red.shade400,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: const Icon(Icons.delete_outline_rounded, color: Colors.white),
      ),
      child: Material(
        color: unread ? const Color(0xFFF0F7FD) : Colors.transparent,
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          leading: CircleAvatar(
            radius: 22,
            backgroundColor: Colors.blue.shade100,
            child: Text(
              nameInitial(otherName),
              style: TextStyle(fontWeight: FontWeight.bold, color: Colors.blue.shade800),
            ),
          ),
          title: Row(
            children: [
              Flexible(
                child: Text(
                  otherName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: unread ? FontWeight.w800 : FontWeight.w700,
                    fontSize: 14,
                  ),
                ),
              ),
              if (blocked) ...[
                const SizedBox(width: 6),
                _tag(l10n.inboxBlockedLabel),
              ],
            ],
          ),
          subtitle: Text(
            preview,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              fontWeight: unread ? FontWeight.w700 : FontWeight.w400,
              color: unread ? const Color(0xFF1A1D2E) : const Color(0xFF6B7280),
            ),
          ),
          trailing: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                timeAgo(c.updatedAt),
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: unread ? FontWeight.w700 : FontWeight.w400,
                  color: unread ? const Color(0xFF0077C2) : const Color(0xFF9CA3AF),
                ),
              ),
              const SizedBox(height: 6),
              if (unread)
                Container(
                  width: 10,
                  height: 10,
                  decoration: const BoxDecoration(
                    color: Color(0xFF0077C2),
                    shape: BoxShape.circle,
                  ),
                )
              else
                const SizedBox(height: 10),
            ],
          ),
          onLongPress: () => _showRowActions(c, uid, otherName, blocked),
          onTap: () => _openChat(c, otherName),
        ),
      ),
    );
  }

  Widget _tag(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: const Color(0xFFFEE2E2),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: Color(0xFFB91C1C),
        ),
      ),
    );
  }
}
