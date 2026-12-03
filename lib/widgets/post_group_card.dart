import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../models/post_group_model.dart';
import '../services/post_group_service.dart';
import '../services/unread_badge_service.dart';
import '../utils/localized_text.dart';
import '../views/post_group_screen.dart';
import '../views/post_groups_screen.dart';

/// Opens one post group (Topic Collection).
Future<void> openPostGroup(BuildContext context, PostGroup group) {
  return Navigator.of(
    context,
  ).push(MaterialPageRoute(builder: (_) => PostGroupScreen(group: group)));
}

/// Red count pill for a post group — same look as UnreadBadge. Renders
/// nothing at zero.
class PostGroupUnreadBadge extends StatelessWidget {
  final PostGroup group;
  const PostGroupUnreadBadge({super.key, required this.group});

  @override
  Widget build(BuildContext context) {
    final service = UnreadBadgeService.instance;
    return ListenableBuilder(
      listenable: service,
      builder: (context, _) {
        final count = service.postGroupCount(
          group.id,
          group.postIds,
          group.postAddedAtMs,
        );
        if (count == 0) return const SizedBox.shrink();
        return Container(
          constraints: const BoxConstraints(minWidth: 22, minHeight: 22),
          padding: const EdgeInsets.symmetric(horizontal: 6),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: Colors.red,
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: Colors.white, width: 1.5),
          ),
          child: Text(
            count > 99 ? '99+' : '$count',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.w800,
            ),
          ),
        );
      },
    );
  }
}

/// The group's cover image, or its colour with its icon when it has none
/// (or the image fails to load).
class PostGroupCover extends StatelessWidget {
  final PostGroup group;
  final double iconSize;
  const PostGroupCover({super.key, required this.group, this.iconSize = 44});

  @override
  Widget build(BuildContext context) {
    final fallback = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [group.color, group.color.withAlpha(170)],
        ),
      ),
      child: Center(
        child: Icon(
          group.icon,
          color: Colors.white.withAlpha(220),
          size: iconSize,
        ),
      ),
    );
    final url = group.coverUrl;
    if (url == null) return fallback;
    return Image.network(
      url,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => fallback,
      loadingBuilder: (_, child, progress) => progress == null
          ? child
          : ColoredBox(color: group.color.withAlpha(60)),
    );
  }
}

/// Horizontal card used in the Home "Topic Collections" section.
class PostGroupCard extends StatelessWidget {
  final PostGroup group;
  const PostGroupCard({super.key, required this.group});

  @override
  Widget build(BuildContext context) {
    final lang = context.contentLanguageCode;
    return GestureDetector(
      onTap: () => openPostGroup(context, group),
      child: Container(
        width: 160,
        margin: const EdgeInsets.only(right: 14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withAlpha(18),
              blurRadius: 14,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(18),
              ),
              child: SizedBox(
                height: 110,
                width: double.infinity,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    PostGroupCover(group: group),
                    Positioned(
                      top: 8,
                      right: 8,
                      child: PostGroupUnreadBadge(group: group),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      group.displayNameIn(lang),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF1A1D2E),
                        height: 1.3,
                      ),
                    ),
                    Row(
                      children: [
                        Icon(
                          Icons.article_outlined,
                          size: 14,
                          color: group.color,
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            context.l10n.postGroupTopicsCount(group.postCount),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: group.color,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Home section listing active post groups as horizontal cards, with a
/// "See more" action opening [PostGroupsScreen]. Renders nothing while
/// loading, on error (e.g. rules not deployed yet) and when there are no
/// active groups, so Home looks exactly as before until an admin creates one.
///
/// [headerBuilder] builds Home's own section header so the styling matches.
class PostGroupsHomeSection extends StatefulWidget {
  final Widget Function(String title, VoidCallback onMore) headerBuilder;
  const PostGroupsHomeSection({super.key, required this.headerBuilder});

  @override
  State<PostGroupsHomeSection> createState() => _PostGroupsHomeSectionState();
}

class _PostGroupsHomeSectionState extends State<PostGroupsHomeSection> {
  // Created once so Home's rebuilds don't resubscribe.
  late final Stream<List<PostGroup>> _groups = PostGroupService()
      .watchActiveGroups();

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<PostGroup>>(
      stream: _groups,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          debugPrint('post groups: ${snapshot.error}');
          return const SizedBox.shrink();
        }
        final groups = PostGroup.activeSorted(
          snapshot.data ?? const [],
          context.contentLanguageCode,
        );
        if (groups.isEmpty) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            widget.headerBuilder(
              context.l10n.postGroupsTitle,
              () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const PostGroupsScreen()),
              ),
            ),
            SizedBox(
              height: 190,
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: groups.length,
                itemBuilder: (context, i) => PostGroupCard(group: groups[i]),
              ),
            ),
          ],
        );
      },
    );
  }
}
