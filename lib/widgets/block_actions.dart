import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../services/privacy_service.dart';

/// Block (after a confirmation dialog) or unblock [otherUid], with a
/// snackbar for the outcome. Shared by the chat menu, the inbox long-press
/// sheet, Contacts and Blocked users. Returns true when the change was
/// written.
Future<bool> toggleBlock(
  BuildContext context, {
  required String otherUid,
  required String name,
  required bool currentlyBlocked,
  PrivacyService? service,
}) async {
  final l10n = context.l10n;
  final messenger = ScaffoldMessenger.of(context);
  final privacy = service ?? PrivacyService();
  if (otherUid.isEmpty) return false;

  if (!currentlyBlocked) {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(l10n.inboxBlockTitle(name)),
        content: Text(l10n.inboxBlockBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l10n.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              l10n.inboxBlock,
              style: const TextStyle(color: Colors.red, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true) return false;
  }

  try {
    if (currentlyBlocked) {
      await privacy.unblock(otherUid);
    } else {
      await privacy.block(otherUid, name);
    }
    messenger.showSnackBar(SnackBar(
      content: Text(currentlyBlocked
          ? l10n.inboxUnblockedSnack(name)
          : l10n.inboxBlockedSnack(name)),
    ));
    return true;
  } catch (e) {
    messenger.showSnackBar(
      SnackBar(content: Text(l10n.errorWithDetails('$e'))),
    );
    return false;
  }
}
