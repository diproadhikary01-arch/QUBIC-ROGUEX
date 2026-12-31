// Typed but unsent messages, kept until they are sent.
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _prefix = 'draft.';

/// Saved drafts by user and chat. Listen to redraw when one changes.
final drafts = ValueNotifier<Map<String, String>>({});

Future<void>? _loading;

String _key(String chatId) =>
    '$_prefix${FirebaseAuth.instance.currentUser?.uid ?? ''}.$chatId';

Future<void> loadDrafts() => _loading ??= _load();

Future<void> _load() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    drafts.value = {
      for (final k in prefs.getKeys())
        if (k.startsWith(_prefix)) k: prefs.getString(k) ?? '',
      ...drafts.value,
    };
  } catch (e) {
    debugPrint('drafts failed: $e');
  }
}

String draftOf(String chatId) => drafts.value[_key(chatId)] ?? '';

Future<void> saveDraft(String chatId, String text) async {
  final key = _key(chatId);
  final keep = text.trim().isEmpty ? '' : text;
  if ((drafts.value[key] ?? '') == keep) return;
  drafts.value = {...drafts.value, key: keep};
  try {
    final prefs = await SharedPreferences.getInstance();
    if (keep.isEmpty) {
      await prefs.remove(key);
    } else {
      await prefs.setString(key, keep);
    }
  } catch (e) {
    debugPrint('draft save failed: $e');
  }
}
