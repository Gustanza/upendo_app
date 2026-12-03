import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../models/poll_model.dart';
import '../models/post_group_model.dart';
import '../models/post_model.dart';
import '../services/post_group_service.dart';
import '../services/post_service.dart';
import '../services/unread_badge_service.dart';
import '../utils/localized_text.dart';
import '../widgets/post_group_card.dart';
import '../widgets/post_stats_row.dart';
import '../widgets/unread_badge.dart';
import 'post_detail_screen.dart';

/// One post group (Topic Collection): its posts in the admin-chosen order.
///
/// Opening it marks the group seen (UnreadBadgeService `pg:<id>`); posts
/// added since the previous visit carry a "New" label until opened. The
/// group doc is watched, so admin edits (renames, added/removed posts,
/// deactivation) show up live.
class PostGroupScreen extends StatefulWidget {
  final PostGroup group;
  const PostGroupScreen({super.key, required this.group});

  @override
  State<PostGroupScreen> createState() => _PostGroupScreenState();
}

class _PostGroupScreenState extends State<PostGroupScreen> {
  final _groupService = PostGroupService();
  final _postService = PostService();
  final _badges = UnreadBadgeService.instance;

  late PostGroup _group = widget.group;
  // false once the group doc is deleted or deactivated.
  bool _available = true;
  StreamSubscription<PostGroup?>? _groupSub;

  List<PostModel> _posts = const [];
  bool _isLoading = true;
  Object? _loadError;
  // Guards against an older, slower load overwriting a newer one.
  int _loadGeneration = 0;

  // Posts added since the previous visit — computed before marking seen.
  late final Set<String> _newIds;

  @override
  void initState() {
    super.initState();
    _newIds = _badges
        .postGroupNewlyAddedIds(_group.id, _group.postIds, _group.postAddedAtMs)
        .toSet();
    _badges.markPostGroupSeen(_group.id);
    _loadPosts();
    _groupSub = _groupService
        .watchGroup(_group.id)
        .listen(
          _onGroup,
          onError: (Object e) => debugPrint('post group ${_group.id}: $e'),
        );
  }

  @override
  void dispose() {
    _groupSub?.cancel();
    // Anything added while the screen was open has been seen too.
    _badges.markPostGroupSeen(_group.id);
    super.dispose();
  }

  void _onGroup(PostGroup? group) {
    if (!mounted) return;
    if (group == null) {
      setState(() => _available = false);
      return;
    }
    final idsChanged = !listEquals(group.postIds, _group.postIds);
    setState(() {
      _available = true;
      _group = group;
    });
    if (idsChanged) _loadPosts();
  }

  Future<void> _loadPosts() async {
    final generation = ++_loadGeneration;
    // Not on the first load from initState, where the state already says so.
    if (!_isLoading || _loadError != null) {
      setState(() {
        _isLoading = true;
        _loadError = null;
      });
    }
    try {
      final posts = await _groupService.getPostsInOrder(_group.postIds);
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _posts = posts;
        _isLoading = false;
      });
    } catch (e) {
      debugPrint('Error loading post group posts: $e');
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _isLoading = false;
        _loadError = e;
      });
    }
  }

  Future<void> _openPost(PostModel post) async {
    setState(() => _newIds.remove(post.id));
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => PostDetailScreen(post: post)));
    final updated = await _postService.getPostById(post.id);
    if (updated == null || !mounted) return;
    setState(() {
      _posts = [for (final p in _posts) p.id == updated.id ? updated : p];
    });
  }

  @override
  Widget build(BuildContext context) {
    final Widget body;
    if (!_available) {
      body = _buildMessage(
        Icons.visibility_off_outlined,
        context.l10n.postGroupUnavailable,
        null,
      );
    } else if (_isLoading && _posts.isEmpty) {
      body = const Center(child: CircularProgressIndicator());
    } else if (_loadError != null) {
      body = _buildError();
    } else if (_posts.isEmpty) {
      body = _buildMessage(
        Icons.folder_open_outlined,
        context.l10n.postGroupEmpty,
        context.l10n.postGroupEmptyBody,
      );
    } else {
      body = RefreshIndicator(onRefresh: _loadPosts, child: _buildPostsList());
    }
    return Scaffold(
      backgroundColor: const Color(0xFFF8F9FA),
      body: Column(
        children: [
          _buildHeader(context),
          Expanded(child: body),
        ],
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    final lang = context.contentLanguageCode;
    final description = _group.displayDescriptionIn(lang);
    final count = _isLoading || _loadError != null
        ? _group.postCount
        : _posts.length;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [_group.color.withValues(alpha: 0.8), _group.color],
        ),
        borderRadius: const BorderRadius.only(
          bottomLeft: Radius.circular(30),
          bottomRight: Radius.circular(30),
        ),
      ),
      padding: EdgeInsets.only(
        top: MediaQuery.of(context).padding.top + 12,
        left: 20,
        right: 20,
        bottom: 26,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconButton(
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.arrow_back, color: Colors.white),
            padding: EdgeInsets.zero,
            alignment: Alignment.centerLeft,
            tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: SizedBox(
                  width: 56,
                  height: 56,
                  child: PostGroupCover(group: _group, iconSize: 30),
                ),
              ),
              const SizedBox(width: 15),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _group.displayNameIn(lang),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      context.l10n.postGroupTopicsCount(count),
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (description.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              description,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 13),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMessage(IconData icon, String title, String? body) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 80, color: Colors.grey[300]),
            const SizedBox(height: 20),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: Colors.grey,
              ),
            ),
            if (body != null) ...[
              const SizedBox(height: 10),
              Text(
                body,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.grey),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildError() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline, size: 64, color: Colors.grey[400]),
            const SizedBox(height: 16),
            Text(context.l10n.tryAgain, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text(
              '$_loadError',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
            const SizedBox(height: 16),
            TextButton(
              onPressed: _loadPosts,
              child: Text(context.l10n.tryAgainButton),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPostsList() {
    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(20),
      itemCount: _posts.length,
      itemBuilder: (context, index) {
        final post = _posts[index];
        return Container(
          margin: const EdgeInsets.only(bottom: 20),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.05),
                blurRadius: 10,
                offset: const Offset(0, 5),
              ),
            ],
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: () => _openPost(post),
              borderRadius: BorderRadius.circular(20),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Stack(
                      clipBehavior: Clip.none,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(15),
                          child: post.thumbnail.isNotEmpty
                              ? Image.network(
                                  post.thumbnail,
                                  width: 100,
                                  height: 100,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, _, _) =>
                                      _thumbnailPlaceholder(post),
                                )
                              : _thumbnailPlaceholder(post),
                        ),
                        Positioned(
                          top: -6,
                          right: -6,
                          child: UnreadBadge(postId: post.id),
                        ),
                      ],
                    ),
                    const SizedBox(width: 15),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              _chip(
                                post.type.toUpperCase(),
                                _group.color,
                                _group.color.withValues(alpha: 0.1),
                              ),
                              if (_newIds.contains(post.id))
                                _chip(
                                  context.l10n.postGroupNewLabel,
                                  Colors.white,
                                  Colors.red,
                                ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            post.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          if (post.subtitle.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              post.subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.grey,
                                fontSize: 12,
                              ),
                            ),
                          ],
                          const SizedBox(height: 6),
                          PostStatsRow(
                            postId: post.id,
                            likeCount: post.likeCount,
                            commentCount: post.commentCount,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _thumbnailPlaceholder(PostModel post) {
    return Container(
      width: 100,
      height: 100,
      color: Colors.grey[200],
      child: Icon(
        post.type == PollType.hostType ? Icons.bar_chart_rounded : Icons.image,
        color: Colors.grey,
      ),
    );
  }

  Widget _chip(String text, Color fg, Color bg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: TextStyle(color: fg, fontSize: 10, fontWeight: FontWeight.bold),
      ),
    );
  }
}
