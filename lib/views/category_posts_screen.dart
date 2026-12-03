import 'package:flutter/material.dart';
import '../l10n/l10n.dart';
import '../models/category_model.dart';
import '../models/poll_model.dart';
import '../models/post_model.dart';
import '../services/post_service.dart';
import '../widgets/post_stats_row.dart';
import '../widgets/unread_badge.dart';
import 'post_detail_screen.dart';
import '../utils/localized_text.dart';

/// The header's "N topics found" line, or null while the posts are loading
/// or after a failed load — "0 topics found" above the error state would
/// read as "this category is empty".
@visibleForTesting
String? topicsFoundLabel(
  AppLocalizations l10n, {
  required bool isLoading,
  required Object? loadError,
  required int count,
}) {
  if (isLoading || loadError != null) return null;
  return l10n.topicsFound(count);
}

class CategoryPostsScreen extends StatefulWidget {
  final Category category;
  // true when shown as the "Topics" tab of SubcategoryHubScreen, which
  // draws its own header — then only the post list is built here.
  final bool embedded;

  const CategoryPostsScreen({
    super.key,
    required this.category,
    this.embedded = false,
  });

  @override
  State<CategoryPostsScreen> createState() => _CategoryPostsScreenState();
}

class _CategoryPostsScreenState extends State<CategoryPostsScreen> {
  final PostService _postService = PostService();
  List<PostModel> _posts = [];
  bool _isLoading = true;
  // Set when loading fails, so an error isn't mistaken for "no topics".
  Object? _loadError;

  @override
  void initState() {
    super.initState();
    _loadPosts();
  }

  Future<void> _openPostAndRefresh(PostModel post) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => PostDetailScreen(post: post)),
    );
    final updated = await _postService.getPostById(post.id);
    if (updated == null || !mounted) return;
    setState(() {
      final index = _posts.indexWhere((p) => p.id == updated.id);
      if (index != -1) _posts[index] = updated;
    });
  }

  Future<void> _loadPosts() async {
    if (_loadError != null) {
      setState(() {
        _loadError = null;
        _isLoading = true;
      });
    }
    try {
      // A subcategory also lists its main category's posts (Feature B);
      // a main category (parentId null) only its own, as before.
      final posts = await _postService.getPostsByCategory(
        widget.category.id,
        inheritFromParentId: widget.category.parentId,
      );
      if (mounted) {
        setState(() {
          _posts = posts;
          _isLoading = false;
        });
      }
    } catch (e) {
      debugPrint('Error loading category posts: $e');
      if (mounted) {
        setState(() {
          _isLoading = false;
          _loadError = e;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final body = _isLoading
        ? const Center(child: CircularProgressIndicator())
        : _loadError != null
        ? _buildErrorState()
        : _posts.isEmpty
        ? _buildEmptyState()
        : _buildPostsList();
    if (widget.embedded) return body;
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
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            widget.category.color.withValues(alpha: 0.8),
            widget.category.color,
          ],
        ),
        borderRadius: const BorderRadius.only(
          bottomLeft: Radius.circular(30),
          bottomRight: Radius.circular(30),
        ),
      ),
      padding: const EdgeInsets.only(top: 60, left: 20, right: 20, bottom: 30),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconButton(
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.arrow_back, color: Colors.white),
            padding: EdgeInsets.zero,
            alignment: Alignment.centerLeft,
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Icon(widget.category.icon, color: Colors.white, size: 40),
              const SizedBox(width: 15),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.category.displayNameIn(context.contentLanguageCode),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 28,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    if (topicsFoundLabel(
                          context.l10n,
                          isLoading: _isLoading,
                          loadError: _loadError,
                          count: _posts.length,
                        )
                        case final label?)
                      Text(
                        label,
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
        ],
      ),
    );
  }

  Widget _buildErrorState() {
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
            Text('$_loadError',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 12, color: Colors.grey)),
            const SizedBox(height: 16),
            TextButton(onPressed: _loadPosts, child: Text(context.l10n.tryAgainButton)),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.folder_open_outlined, size: 80, color: Colors.grey[300]),
          const SizedBox(height: 20),
          Text(
            context.l10n.noTopicsYet,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: Colors.grey,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            context.l10n.noTopicsYetBody,
            style: const TextStyle(color: Colors.grey),
          ),
        ],
      ),
    );
  }

  Widget _buildPostsList() {
    return ListView.builder(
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
              onTap: () => _openPostAndRefresh(post),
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
                                )
                              : Container(
                                  width: 100,
                                  height: 100,
                                  color: Colors.grey[200],
                                  child: Icon(
                                    post.type == PollType.hostType
                                        ? Icons.bar_chart_rounded
                                        : Icons.image,
                                    color: Colors.grey,
                                  ),
                                ),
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
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: widget.category.color.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              post.type.toUpperCase(),
                              style: TextStyle(
                                color: widget.category.color,
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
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
}
