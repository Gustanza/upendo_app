import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../models/post_group_model.dart';
import '../services/post_group_service.dart';
import '../utils/localized_text.dart';
import '../widgets/post_group_card.dart';

/// Every active post group (Topic Collection), opened from the Home
/// section's "See more".
class PostGroupsScreen extends StatefulWidget {
  const PostGroupsScreen({super.key});

  @override
  State<PostGroupsScreen> createState() => _PostGroupsScreenState();
}

class _PostGroupsScreenState extends State<PostGroupsScreen> {
  late Stream<List<PostGroup>> _groups = PostGroupService().watchActiveGroups();

  void _retry() =>
      setState(() => _groups = PostGroupService().watchActiveGroups());

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8F9FA),
      appBar: AppBar(
        title: Text(context.l10n.postGroupsTitle),
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF1A1D2E),
        elevation: 0.5,
      ),
      body: StreamBuilder<List<PostGroup>>(
        stream: _groups,
        builder: (context, snapshot) {
          if (snapshot.hasError) return _buildError(snapshot.error!);
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final groups = PostGroup.activeSorted(
            snapshot.data!,
            context.contentLanguageCode,
          );
          if (groups.isEmpty) return _buildEmpty();
          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: groups.length,
            separatorBuilder: (_, _) => const SizedBox(height: 14),
            itemBuilder: (context, i) => _PostGroupRow(group: groups[i]),
          );
        },
      ),
    );
  }

  Widget _buildEmpty() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.collections_bookmark_outlined,
              size: 80,
              color: Colors.grey[300],
            ),
            const SizedBox(height: 16),
            Text(
              context.l10n.postGroupsEmpty,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: Colors.grey,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildError(Object error) {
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
              '$error',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
            const SizedBox(height: 16),
            TextButton(
              onPressed: _retry,
              child: Text(context.l10n.tryAgainButton),
            ),
          ],
        ),
      ),
    );
  }
}

class _PostGroupRow extends StatelessWidget {
  final PostGroup group;
  const _PostGroupRow({required this.group});

  @override
  Widget build(BuildContext context) {
    final lang = context.contentLanguageCode;
    final description = group.displayDescriptionIn(lang);
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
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
          borderRadius: BorderRadius.circular(18),
          onTap: () => openPostGroup(context, group),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: SizedBox(
                    width: 84,
                    height: 84,
                    child: PostGroupCover(group: group, iconSize: 36),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        group.displayNameIn(lang),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF1A1D2E),
                        ),
                      ),
                      if (description.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          description,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.grey,
                            fontSize: 12,
                          ),
                        ),
                      ],
                      const SizedBox(height: 6),
                      Text(
                        context.l10n.postGroupTopicsCount(group.postCount),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: group.color,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                PostGroupUnreadBadge(group: group),
                const Icon(Icons.chevron_right, color: Colors.grey),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
