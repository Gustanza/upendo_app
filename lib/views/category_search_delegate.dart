import 'package:flutter/material.dart';
import '../l10n/l10n.dart';
import '../models/category_model.dart';
import '../services/category_service.dart';
import '../utils/category_navigation.dart';
import '../utils/category_order.dart';
import '../utils/localized_text.dart';

class CategorySearchDelegate extends SearchDelegate<Category?> {
  final CategoryService _categoryService = CategoryService();

  @override
  String get searchFieldLabel => currentL10n.searchCategoriesHint;

  @override
  List<Widget>? buildActions(BuildContext context) {
    return [
      IconButton(
        icon: const Icon(Icons.clear),
        onPressed: () {
          query = '';
        },
      ),
    ];
  }

  @override
  Widget? buildLeading(BuildContext context) {
    return IconButton(
      icon: const Icon(Icons.arrow_back),
      onPressed: () {
        close(context, null);
      },
    );
  }

  @override
  Widget buildResults(BuildContext context) {
    return _buildCategoryList(context, query);
  }

  @override
  Widget buildSuggestions(BuildContext context) {
    return _buildCategoryList(context, query);
  }

  Widget _buildCategoryList(BuildContext context, String query) {
    if (query.isEmpty) {
      return Center(child: Text(context.l10n.searchCategoryPrompt));
    }

    return StreamBuilder<List<Category>>(
      stream: _categoryService.getCategories(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }

        if (snapshot.hasError) {
          return Center(
              child: Text(context.l10n.errorWithDetails('${snapshot.error}')));
        }

        final categories = snapshot.data ?? [];
        // Matches the base name and every translation, so a category can
        // be found by any of its names whatever the UI language.
        // Mains and subcategories of different parents mixed together, so
        // sorted by (natural, localized) name rather than per-list order.
        final matches = sortCategoriesByName(
          categories.where((c) => c.matchesQuery(query)),
          languageCode: context.contentLanguageCode,
        );

        if (matches.isEmpty) {
          return Center(child: Text(context.l10n.categoryNotFound));
        }

        // A child category never has children of its own (one level of
        // nesting only), so this only needs to know which categories are
        // *someone's* parent to decide leaf vs. parent at tap time.
        final parentIdsWithChildren =
            categories.map((c) => c.parentId).whereType<String>().toSet();
        final byId = {for (final c in categories) c.id: c};

        return ListView.builder(
          itemCount: matches.length,
          itemBuilder: (context, index) {
            final category = matches[index];
            return ListTile(
              leading: CircleAvatar(
                backgroundColor: category.color,
                child: Icon(category.icon, color: Colors.white),
              ),
              title: Text(
                category.displayNameIn(context.contentLanguageCode),
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              subtitle:
                  category.isProtected ? Text(context.l10n.passwordProtected) : null,
              trailing: const Icon(Icons.chevron_right, size: 20),
              onTap: () => openCategory(
                context,
                category,
                hasChildren: parentIdsWithChildren.contains(category.id),
                // Opened directly, not from inside its main: a protected
                // main's password still applies (its posts show here too).
                parent: byId[category.parentId],
              ),
            );
          },
        );
      },
    );
  }
}
