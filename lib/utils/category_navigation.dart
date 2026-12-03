import 'package:flutter/material.dart';
import '../models/category_group_model.dart';
import '../models/category_model.dart';
import '../services/unread_badge_service.dart';
import '../views/category_posts_screen.dart';
import '../views/subcategories_screen.dart';
import '../views/subcategory_hub_screen.dart';
import '../widgets/category_password_dialog.dart';

// Shared by explore_fragment.dart / home (top-level), CategoryGroupScreen
// (mains of a group) and SubcategoriesScreen (children), so the
// password-check-then-navigate behavior isn't duplicated:
//  * a main category with children → SubcategoriesScreen,
//  * a subcategory → SubcategoryHubScreen (admin topics + community feed,
//    chat room and user groups),
//  * a main category without children → CategoryPostsScreen, exactly like
//    today's leaf-category behavior.
// Only a bool is needed for children: SubcategoriesScreen subscribes to the
// live category stream itself rather than being handed a static list, so
// admin changes still show up while it's open.
///
/// [parent] is the subcategory's main category when the subcategory is
/// opened directly (e.g. from search) rather than from inside its already
/// unlocked main: a subcategory's Topics tab also lists its main's posts
/// (Feature B), so a password-protected main must be unlocked first.
Future<void> openCategory(
  BuildContext context,
  Category category, {
  required bool hasChildren,
  Category? parent,
}) async {
  for (final gate in categoryPasswordGates(category, parent: parent)) {
    final unlocked = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => CategoryPasswordDialog(category: gate),
    );
    if (unlocked != true) return;
    if (!context.mounted) return;
  }
  if (!context.mounted) return;
  UnreadBadgeService.instance.markCategorySeen(category.id);

  final Widget screen;
  if (hasChildren) {
    screen = SubcategoriesScreen(parent: category);
  } else if (!category.isMain) {
    screen = SubcategoryHubScreen(category: category);
  } else {
    screen = CategoryPostsScreen(category: category);
  }
  Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
}

/// Opens a category group's list of main categories. Groups have no
/// password of their own — protected main categories inside still ask.
void openCategoryGroup(BuildContext context, CategoryGroup group) {
  Navigator.push(
    context,
    MaterialPageRoute(builder: (_) => CategoryGroupScreen(group: group)),
  );
}

/// Categories whose password must be entered, in order, before [category]
/// opens. [parent] is given only when a subcategory is opened without
/// passing through its main (see [openCategory]); its password then guards
/// the main's posts shown in the subcategory.
List<Category> categoryPasswordGates(Category category, {Category? parent}) => [
      if (parent != null &&
          parent.isProtected &&
          !category.isMain &&
          parent.id == category.parentId)
        parent,
      if (category.isProtected) category,
    ];
