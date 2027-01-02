import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'notify.dart' show pushNotify;

const _bar = Color(0xFF0F1A2E);
const _blue = Color(0xFF4C8DD9);

/// Every emoji, with categories, recents and search, for reacting.
void _allEmojis(BuildContext context, void Function(String emoji) onReact) {
  showModalBottomSheet(
    context: context,
    backgroundColor: _bar,
    isScrollControlled: true,
    builder: (sheet) => SafeArea(
      child: Padding(
        // Stays above the keyboard while searching
        padding:
            EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(sheet).bottom),
        child: EmojiPicker(
          onEmojiSelected: (_, e) {
            Navigator.pop(sheet);
            onReact(e.emoji);
          },
          config: Config(
            height: MediaQuery.sizeOf(sheet).height * 0.45,
            // Hides emojis that this phone cannot draw
            checkPlatformCompatibility: true,
            emojiViewConfig: const EmojiViewConfig(
                columns: 8, emojiSizeMax: 30, backgroundColor: _bar),
            categoryViewConfig: const CategoryViewConfig(
                backgroundColor: _bar,
                indicatorColor: _blue,
                iconColorSelected: _blue),
            bottomActionBarConfig: const BottomActionBarConfig(
                backgroundColor: _bar,
                buttonColor: _bar,
                showBackspaceButton: false),
            searchViewConfig: const SearchViewConfig(backgroundColor: _bar),
            skinToneConfig:
                const SkinToneConfig(dialogBackgroundColor: _bar),
          ),
        ),
      ),
    ),
  );
}

/// Long press menu: reactions in a floating pill, actions in a bottom bar.
void showMessageActions(
  BuildContext context, {
  required bool mine,
  required bool isText,
  required String text,
  required void Function(String emoji) onReact,
  required VoidCallback onReply,
  required VoidCallback onDelete,
  required VoidCallback onForward,
  VoidCallback? onPin,
  VoidCallback? onEdit,
}) {
  const quick = ['❤️', '😆', '😮', '😢', '😡', '👍'];

  showModalBottomSheet(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (sheet) {
      void run(VoidCallback action) {
        Navigator.pop(sheet);
        action();
      }

      Widget face(String e) => GestureDetector(
            onTap: () => run(() => onReact(e)),
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: Text(e, style: const TextStyle(fontSize: 28)),
            ),
          );

      Widget action(IconData icon, String label, VoidCallback onTap,
              [Color color = _blue]) =>
          Expanded(
            child: InkWell(
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(icon, color: color),
                  const SizedBox(height: 6),
                  Text(label, style: const TextStyle(fontSize: 12)),
                ]),
              ),
            ),
          );

      void more() {
        Navigator.pop(sheet);
        showDialog(
          context: context,
          builder: (d) => SimpleDialog(
            backgroundColor: _bar,
            title: const Text('More'),
            children: [
              for (final item in <(String, VoidCallback?)>[
                ('Pin', onPin),
                ('Forward', onForward),
                ('Edit', onEdit),
              ])
                if (item.$2 != null)
                  SimpleDialogOption(
                    padding: const EdgeInsets.all(20),
                    onPressed: () {
                      Navigator.pop(d);
                      item.$2!();
                    },
                    child: Text(item.$1),
                  ),
            ],
          ),
        );
      }

      return StatefulBuilder(
        builder: (_, setSheet) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              margin: const EdgeInsets.all(12),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: _bar,
                borderRadius: BorderRadius.circular(32),
              ),
              child: Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final e in quick) face(e),
                  IconButton(
                    onPressed: () => run(() => _allEmojis(context, onReact)),
                    icon: const Icon(Icons.add),
                  ),
                ],
              ),
            ),
            Material(
              color: _bar,
              child: SafeArea(
                top: false,
                child: Row(children: [
                  action(Icons.reply, 'Reply', () => run(onReply)),
                  if (isText)
                    action(Icons.copy, 'Copy', () {
                      run(() => Clipboard.setData(ClipboardData(text: text)));
                    }),
                  action(Icons.delete, 'Delete', () => run(onDelete),
                      Colors.redAccent),
                  action(Icons.menu, 'More', more),
                ]),
              ),
            ),
          ],
        ),
      );
    },
  );
}

/// Sends a copy of a message to the General chat, a private group or a player.
Future<void> forwardMessage(
    BuildContext context, Map<String, dynamic> m) async {
  final me = FirebaseAuth.instance.currentUser;
  if (me == null) return;
  final db = FirebaseFirestore.instance;
  final messenger = ScaffoldMessenger.of(context);
  try {
    final users = await db.collection('users').get();
    final groups = await db
        .collection('groups')
        .where('members', arrayContains: me.uid)
        .get();
    if (!context.mounted) return;
    // The picked value is the path of the chat
    final chat = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: _bar,
      builder: (sheet) => ListView(children: [
        ListTile(
          leading: const Icon(Icons.forum, color: _blue),
          title: const Text('General Chat'),
          onTap: () => Navigator.pop(sheet, 'chats/squad_room'),
        ),
        for (final g in groups.docs)
          ListTile(
            leading: const Icon(Icons.lock, color: _blue),
            title: Text('${g.data()['name'] ?? 'Group'}'),
            onTap: () => Navigator.pop(sheet, 'groups/${g.id}'),
        ),
        for (final u in users.docs)
          if (u.id != me.uid)
            ListTile(
              leading: const Icon(Icons.person, color: _blue),
              title: Text('${u.data()['name'] ?? 'Player'}'),
              onTap: () => Navigator.pop(
                  sheet, 'chats/${([me.uid, u.id]..sort()).join('_')}'),
            ),
      ]),
    );
    if (chat == null) return;

    final mine = await db.collection('users').doc(me.uid).get();
    final copy = Map<String, dynamic>.from(m)
      ..removeWhere((k, _) => const [
            'reactions',
            'replyTo',
            'edited',
            'mentions',
          ].contains(k))
      ..['uid'] = me.uid
      ..['name'] = mine.data()?['name'] ?? me.displayName ?? 'Player'
      ..['time'] = FieldValue.serverTimestamp();
    final ref =
        await db.doc(chat).collection('messages').add(copy);
    pushNotify(ref.path);
    messenger.showSnackBar(const SnackBar(content: Text('Forwarded')));
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('Forward failed: $e')));
  }
}

/// Reaction bubble that sits on the lower corner of a message.
class ReactionBadge extends StatelessWidget {
  final Map<String, dynamic> m;

  const ReactionBadge(this.m, {super.key});

  @override
  Widget build(BuildContext context) {
    final all = (m['reactions'] as Map?)?.values.toList() ?? [];
    final kinds = {for (final e in all) e.toString()}.join();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: const Color(0xFF1B2740),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFF060A14), width: 2),
      ),
      child: Text(all.length > 1 ? '$kinds ${all.length}' : kinds,
          style: const TextStyle(fontSize: 13)),
    );
  }
}
