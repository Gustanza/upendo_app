import 'package:flutter/material.dart';
import '../l10n/l10n.dart';
import '../models/category_group_model.dart';
import '../models/category_model.dart';
import '../services/unread_badge_service.dart';
import '../utils/unread_counts.dart';
import 'unread_badge.dart';
import '../utils/localized_text.dart';

// The circular icon + label tile used by both the top-level category grid
// (explore_fragment.dart) and the sub-category grid (subcategories_screen.dart)
// — extracted so nesting didn't require duplicating this markup.
class CategoryGridTile extends StatelessWidget {
  final Category category;
  final VoidCallback onTap;

  const CategoryGridTile({
    super.key,
    required this.category,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                width: 90,
                height: 90,
                decoration: BoxDecoration(
                  color: category.color,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.05),
                      blurRadius: 10,
                      offset: const Offset(0, 5),
                    ),
                  ],
                ),
                child: Center(
                  child: Icon(
                    category.icon,
                    color: Colors.white,
                    size: 45,
                  ),
                ),
              ),
              if (category.isProtected)
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: Container(
                    width: 26,
                    height: 26,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: category.color,
                        width: 2,
                      ),
                    ),
                    child: Icon(
                      Icons.lock_rounded,
                      size: 13,
                      color: category.color,
                    ),
                  ),
                ),
              Positioned(
                top: -2,
                right: -2,
                child: UnreadBadge(categoryId: category.id),
              ),
            ],
          ),
          const SizedBox(height: 8),
          // Expanded confines the label to whatever height the grid cell has
          // left after the icon — without it, a long name wrapping to 2
          // lines can be taller than the cell's fixed aspect-ratio height
          // and overflow instead of truncating.
          Expanded(
            child: Align(
              alignment: Alignment.topCenter,
              child: Text(
                category.displayNameIn(context.contentLanguageCode),
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: Colors.black87,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Grid tile for a category group (the level above main categories) — same
/// footprint as CategoryGridTile, but a rounded square with a stacked
/// "layers" badge so groups read as containers rather than topics.
class CategoryGroupTile extends StatelessWidget {
  final CategoryGroup group;
  final int mainCount;
  final VoidCallback onTap;

  const CategoryGroupTile({
    super.key,
    required this.group,
    required this.mainCount,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                width: 90,
                height: 90,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [group.color, group.color.withAlpha(190)],
                  ),
                  borderRadius: BorderRadius.circular(26),
                  boxShadow: [
                    BoxShadow(
                      color: group.color.withValues(alpha: 0.25),
                      blurRadius: 10,
                      offset: const Offset(0, 5),
                    ),
                  ],
                ),
                child: Center(
                  child: Icon(group.icon, color: Colors.white, size: 44),
                ),
              ),
              Positioned(
                right: -4,
                bottom: -4,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: group.color, width: 1.5),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.layers_rounded, size: 11, color: group.color),
                      const SizedBox(width: 2),
                      Text(
                        '$mainCount',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: group.color,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Positioned(
                top: -2,
                right: -2,
                child: GroupUnreadBadge(groupId: group.id),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: Align(
              alignment: Alignment.topCenter,
              child: Text(
                group.displayNameIn(context.contentLanguageCode),
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: Colors.black87,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Red pill with a category group's TOTAL unread count (main categories +
/// subcategories + the user's user groups — see
/// UnreadBadgeService.groupCounts). Renders nothing at zero.
class GroupUnreadBadge extends StatelessWidget {
  final String groupId;

  const GroupUnreadBadge({super.key, required this.groupId});

  @override
  Widget build(BuildContext context) {
    final service = UnreadBadgeService.instance;
    return ListenableBuilder(
      listenable: service,
      builder: (context, _) {
        final counts = service.groupCounts(groupId);
        if (counts.total == 0) return const SizedBox.shrink();
        return Tooltip(
          message: _summary(context, counts),
          child: Semantics(
            label: _summary(context, counts),
            excludeSemantics: true,
            child: _CountPill(count: counts.total),
          ),
        );
      },
    );
  }
}

/// A category group's unread counts as up to three small labelled chips —
/// main categories, subcategories, user groups — each shown only when
/// non-zero; nothing at all when everything is read. Used on the Home
/// "Today's Lesson" group card and the category group screen header.
class GroupUnreadChips extends StatelessWidget {
  final String groupId;

  /// Icon/label colour (the chips themselves are white).
  final Color accent;

  const GroupUnreadChips({
    super.key,
    required this.groupId,
    this.accent = const Color(0xFF00008B),
  });

  @override
  Widget build(BuildContext context) {
    final service = UnreadBadgeService.instance;
    return ListenableBuilder(
      listenable: service,
      builder: (context, _) {
        final counts = service.groupCounts(groupId);
        if (counts.total == 0) return const SizedBox.shrink();
        final l10n = context.l10n;
        final chips = [
          if (counts.mains > 0)
            _chip(Icons.menu_book_rounded, l10n.groupBadgeMains, counts.mains),
          if (counts.subs > 0)
            _chip(Icons.grid_view_rounded, l10n.groupBadgeSubs, counts.subs),
          if (counts.userGroups > 0)
            _chip(Icons.groups_rounded, l10n.groupBadgeUserGroups,
                counts.userGroups),
        ];
        return Semantics(
          label: _summary(context, counts),
          excludeSemantics: true,
          child: Wrap(spacing: 6, runSpacing: 6, children: chips),
        );
      },
    );
  }

  Widget _chip(IconData icon, String label, int count) {
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 3, 3, 3),
      decoration: BoxDecoration(
        color: Colors.white.withAlpha(235),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: accent),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: accent,
            ),
          ),
          const SizedBox(width: 5),
          _CountPill(count: count, compact: true),
        ],
      ),
    );
  }
}

String _summary(BuildContext context, GroupUnreadCounts c) =>
    context.l10n.groupBadgeSummary(c.mains, c.subs, c.userGroups);

// Same look as UnreadBadge (widgets/unread_badge.dart), for counts that
// don't come from a single category or post.
class _CountPill extends StatelessWidget {
  final int count;
  final bool compact;

  const _CountPill({required this.count, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final size = compact ? 18.0 : 22.0;
    return Container(
      constraints: BoxConstraints(minWidth: size, minHeight: size),
      padding: EdgeInsets.symmetric(horizontal: compact ? 5 : 6),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Colors.red,
        borderRadius: BorderRadius.circular(size / 2),
        border: compact ? null : Border.all(color: Colors.white, width: 1.5),
      ),
      child: Text(
        count > 99 ? '99+' : '$count',
        style: TextStyle(
          color: Colors.white,
          fontSize: compact ? 10 : 11,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}
