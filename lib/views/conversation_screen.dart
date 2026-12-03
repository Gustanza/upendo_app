import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../l10n/l10n.dart';
import '../models/chat_channel.dart';
import '../models/conversation_model.dart';
import '../services/conversation_service.dart';
import '../services/privacy_service.dart';
import '../widgets/block_actions.dart';
import '../widgets/chat_room_view.dart';

enum _ChatMenu { archive, unarchive, block, unblock }

/// A private 1:1 conversation. The message list and composer are the shared
/// ChatRoomView; if the signed-in user previously deleted this chat "for
/// me", only messages sent after that are shown (see chat_visibility.dart).
///
/// Inbox features live here (1:1 only, so other chats are unaffected):
///  * read marker — lastReadAt.{me} is stamped when the chat opens and
///    again whenever a newer message arrives while it's open and the app
///    is in the foreground;
///  * in-chat search over the loaded messages;
///  * archive / unarchive and block / unblock from the menu; when I blocked
///    the other person the composer is replaced by an "unblock" banner.
class ConversationScreen extends StatefulWidget {
  final String conversationId;
  final String otherName;

  const ConversationScreen({
    super.key,
    required this.conversationId,
    required this.otherName,
  });

  @override
  State<ConversationScreen> createState() => _ConversationScreenState();
}

class _ConversationScreenState extends State<ConversationScreen>
    with WidgetsBindingObserver {
  final ConversationService _service = ConversationService();
  final PrivacyService _privacy = PrivacyService();
  final TextEditingController _searchController = TextEditingController();
  late final ChatChannel _channel = ChatChannel.conversation(widget.conversationId);

  StreamSubscription<ConversationModel?>? _conversationSub;
  StreamSubscription<bool>? _blockedSub;
  ConversationModel? _conversation;
  String _otherUid = '';
  bool _iBlockedThem = false;
  bool _searching = false;
  String _query = '';
  // A markRead write is in flight — don't stack another one on top while
  // the local snapshot catches up.
  bool _markingRead = false;
  bool _inForeground = true;

  String? get _myUid => FirebaseAuth.instance.currentUser?.uid;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _conversationSub = _service.watchConversation(widget.conversationId).listen(
      _onConversation,
      // A read error only costs us the read marker/menu state; the message
      // list (ChatRoomView) reports its own errors.
      onError: (Object e) => debugPrint('ConversationScreen: $e'),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _conversationSub?.cancel();
    _blockedSub?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _inForeground = state == AppLifecycleState.resumed;
    // Messages that arrived while the app was in the background are read
    // once the user comes back to this open chat.
    if (_inForeground) _maybeMarkRead();
  }

  void _onConversation(ConversationModel? c) {
    if (!mounted) return;
    final uid = _myUid;
    setState(() => _conversation = c);
    if (c == null || uid == null) return;
    if (_otherUid.isEmpty) {
      _otherUid = c.otherParticipantId(uid);
      if (_otherUid.isNotEmpty) {
        _blockedSub = _privacy.watchIsBlocked(_otherUid).listen(
          (blocked) {
            if (mounted) setState(() => _iBlockedThem = blocked);
          },
          onError: (Object e) => debugPrint('ConversationScreen blocked: $e'),
        );
      }
    }
    _maybeMarkRead();
  }

  // Only writes when the chat is actually unread for me, so opening an
  // already-read chat (or my own messages arriving) costs no write.
  // A snapshot arrived while a markRead write was in flight: re-check once
  // it finishes — that snapshot may carry a newer message than the one the
  // in-flight write is marking read.
  bool _markReadAgain = false;

  Future<void> _maybeMarkRead() async {
    final c = _conversation;
    final uid = _myUid;
    if (c == null || uid == null || !_inForeground) return;
    if (_markingRead) {
      _markReadAgain = true;
      return;
    }
    if (!c.isUnreadFor(uid)) return;
    _markingRead = true;
    try {
      await _service.markRead(widget.conversationId);
    } catch (e) {
      // Non-fatal: the chat just stays marked unread in the inbox.
      debugPrint('markRead failed: $e');
    } finally {
      _markingRead = false;
    }
    if (_markReadAgain && mounted) {
      _markReadAgain = false;
      // Writes only if the latest snapshot is still unread.
      _maybeMarkRead();
    }
  }

  void _openSearch() => setState(() => _searching = true);

  void _closeSearch() {
    _searchController.clear();
    setState(() {
      _searching = false;
      _query = '';
    });
  }

  Future<void> _setArchived(bool archived) async {
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await _service.setArchived(widget.conversationId, archived);
      messenger.showSnackBar(SnackBar(
        content: Text(archived ? l10n.inboxArchivedSnack : l10n.inboxUnarchivedSnack),
      ));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(l10n.errorWithDetails('$e'))));
    }
  }

  Future<void> _onMenu(_ChatMenu choice) async {
    switch (choice) {
      case _ChatMenu.archive:
        await _setArchived(true);
      case _ChatMenu.unarchive:
        await _setArchived(false);
      case _ChatMenu.block:
      case _ChatMenu.unblock:
        await toggleBlock(
          context,
          otherUid: _otherUid,
          name: widget.otherName,
          currentlyBlocked: choice == _ChatMenu.unblock,
          service: _privacy,
        );
    }
  }

  // The blocked person isn't told they're blocked; their send just fails
  // with this message (firestore.rules refuses the message).
  String? _sendErrorText(Object error) =>
      isPermissionDenied(error) ? context.l10n.inboxSendNotAllowed : null;

  Widget _blockedBanner() {
    final l10n = context.l10n;
    return SafeArea(
      top: false,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        decoration: const BoxDecoration(
          color: Color(0xFFF9FAFB),
          border: Border(top: BorderSide(color: Color(0xFFE8EAF0))),
        ),
        child: Row(
          children: [
            const Icon(Icons.block_rounded, color: Color(0xFF9CA3AF), size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                l10n.inboxYouBlockedBanner(widget.otherName),
                style: const TextStyle(fontSize: 13, color: Color(0xFF4B5563)),
              ),
            ),
            TextButton(
              onPressed: () => toggleBlock(
                context,
                otherUid: _otherUid,
                name: widget.otherName,
                currentlyBlocked: true,
                service: _privacy,
              ),
              child: Text(l10n.inboxUnblock),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final uid = _myUid;
    final archived = uid != null && (_conversation?.isArchivedFor(uid) ?? false);

    return PopScope(
      // Back closes the search field first, like other chat apps.
      canPop: !_searching,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _searching) _closeSearch();
      },
      child: Scaffold(
        backgroundColor: Colors.white,
        appBar: AppBar(
          backgroundColor: Colors.white,
          foregroundColor: const Color(0xFF1A1D2E),
          elevation: 0,
          surfaceTintColor: Colors.transparent,
          leading: _searching
              ? IconButton(
                  icon: const Icon(Icons.arrow_back),
                  tooltip: l10n.inboxCloseSearch,
                  onPressed: _closeSearch,
                )
              : null,
          title: _searching
              ? TextField(
                  controller: _searchController,
                  autofocus: true,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: l10n.inboxSearchMessagesHint,
                    border: InputBorder.none,
                  ),
                  onChanged: (v) => setState(() => _query = v),
                )
              : Text(widget.otherName),
          actions: [
            if (_searching)
              if (_query.isNotEmpty)
                IconButton(
                  icon: const Icon(Icons.close_rounded),
                  tooltip: l10n.inboxCloseSearch,
                  onPressed: () {
                    _searchController.clear();
                    setState(() => _query = '');
                  },
                )
              else
                const SizedBox.shrink()
            else ...[
              IconButton(
                icon: const Icon(Icons.search_rounded),
                tooltip: l10n.inboxSearchInChat,
                onPressed: _openSearch,
              ),
              PopupMenuButton<_ChatMenu>(
                onSelected: _onMenu,
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: archived ? _ChatMenu.unarchive : _ChatMenu.archive,
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(archived
                          ? Icons.unarchive_outlined
                          : Icons.archive_outlined),
                      title: Text(archived ? l10n.inboxUnarchive : l10n.inboxArchive),
                    ),
                  ),
                  // Needs the other uid, known once the conversation loads.
                  if (_otherUid.isNotEmpty)
                    PopupMenuItem(
                      value: _iBlockedThem ? _ChatMenu.unblock : _ChatMenu.block,
                      child: ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          _iBlockedThem ? Icons.lock_open_rounded : Icons.block_rounded,
                          color: _iBlockedThem ? null : Colors.red,
                        ),
                        title: Text(
                          _iBlockedThem ? l10n.inboxUnblock : l10n.inboxBlock,
                          style: TextStyle(color: _iBlockedThem ? null : Colors.red),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
        body: ChatRoomView(
          channel: _channel,
          emptyText: l10n.noMessagesStartConversation,
          searchQuery: _searching ? _query : '',
          composerReplacement: _iBlockedThem ? _blockedBanner() : null,
          sendErrorText: _sendErrorText,
        ),
      ),
    );
  }
}
