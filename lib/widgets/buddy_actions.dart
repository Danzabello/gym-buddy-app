import 'package:flutter/material.dart';

import '../services/friend_service.dart';
import '../services/tab_refresh.dart';
import 'buddy_options_sheet.dart' show confirmRemoveBuddy;
import 'status_toast.dart';

/// Asks, removes the buddy and says how it went, for the Buddies list and the
/// chat. The list reloads either way, also behind a chat or once that is gone.
/// True when they were removed.
Future<bool> removeBuddy(BuildContext context, {required String id, required String name}) async {
  // Outlives the chat: the answer may come after it was closed.
  final app = Navigator.of(context).context;
  if (!await confirmRemoveBuddy(context, name) || !context.mounted) return false;
  final removed = await FriendService().removeFriend(id);
  refreshNow({AppTab.friends});
  if (app.mounted && isShown(AppTab.friends)) {
    removed
        ? showClayToast(app, StatusKind.success, 'Removed $name')
        : showClayToast(app, StatusKind.danger, "Couldn't remove $name. Please try again.");
  }
  return removed;
}
