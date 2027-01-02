import 'notify.dart' show activeMutes;
import 'nickname.dart';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:url_launcher/url_launcher.dart';
import 'call.dart' show CallButtons;
import 'groups.dart' show MembersPage, groupAvatar;
import 'user_profile.dart';

const _bg = Color(0xFF060A14);
const _blue = Color(0xFF1E90FF);

/// Details of a private chat or a group: calls, mute, media, search, pin.
class ChatInfoPage extends StatelessWidget {
  final String chatId; // "uidA_uidB" or "groups/<id>"
  final String title;
  final Widget? photo; // private chat
  final String? otherUid; // private chat
  final String? groupId;
  final void Function(String current)? onRename;
  final VoidCallback? onPhoto;

  const ChatInfoPage({
    required this.chatId,
    required this.title,
    this.photo,
    this.otherUid,
    this.groupId,
    this.onRename,
    this.onPhoto,
    super.key,
  });

  void _open(BuildContext context, Widget page) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => page));

  Widget _row(IconData icon, String text, VoidCallback onTap,
          [String? under]) =>
      ListTile(
        leading: Icon(icon),
        title: Text(text),
        subtitle: under == null ? null : Text(under),
        onTap: onTap,
      );

  @override
  Widget build(BuildContext context) {
    final me = FirebaseAuth.instance.currentUser!.uid;
    final db = FirebaseFirestore.instance;
    final mine = db.collection('users').doc(me);

    Widget page(String name, Widget? picture, bool admin) => ListView(
          children: [
            Center(
              child: GestureDetector(
                onTap: admin ? onPhoto : null,
                child: picture ?? const SizedBox.shrink(),
              ),
            ),
            const SizedBox(height: 12),
            Center(
              child: Text(name,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: 22, fontWeight: FontWeight.bold)),
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [CallButtons(chatId: chatId, title: name)],
            ),
            const SizedBox(height: 8),
            StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
              stream: mine.snapshots(),
              builder: (context, s) {
                final muted = activeMutes(s.data?.data()).contains(chatId);
                return SwitchListTile(
                  secondary: Icon(
                      muted ? Icons.notifications_off : Icons.notifications),
                  title: const Text('Mute'),
                  subtitle: Text(muted
                      ? 'No message or call alerts'
                      : 'Notifications are on'),
                  value: muted,
                  onChanged: (on) async {
                    // -1 means until the player turns it off
                    var minutes = -1;
                    if (on) {
                      final picked = await showDialog<int>(
                        context: context,
                        builder: (d) => SimpleDialog(
                          title: const Text('Mute this chat?'),
                          children: [
                            for (final o in const [
                              (15, 'For 15 minutes'),
                              (60, 'For 1 hour'),
                              (480, 'For 8 hours'),
                              (1440, 'For 24 hours'),
                              (-1, 'Until I change it'),
                            ])
                              SimpleDialogOption(
                                padding: const EdgeInsets.all(16),
                                onPressed: () => Navigator.pop(d, o.$1),
                                child: Text(o.$2),
                              ),
                          ],
                        ),
                      );
                      if (picked == null) return;
                      minutes = picked;
                    }
                    await mine.set({
                      'muted': on
                          ? FieldValue.arrayUnion([chatId])
                          : FieldValue.arrayRemove([chatId]),
                      'mutedUntil': {
                        chatId: on && minutes > 0
                            ? Timestamp.fromDate(DateTime.now()
                                .add(Duration(minutes: minutes)))
                            : FieldValue.delete(),
                      },
                    }, SetOptions(merge: true));
                  },
                );
              },
            ),
            const Divider(),
            if (otherUid != null)
              _row(Icons.person, 'Profile',
                  () => _open(context, UserProfile(otherUid!))),
            if (groupId != null)
              _row(Icons.group, 'See chat members',
                  () => _open(context, MembersPage(groupId!, admin))),
            if (admin && onRename != null)
              _row(Icons.edit, 'Change name', () => onRename!(name)),
            if (admin && onPhoto != null)
              _row(Icons.image, 'Change photo', onPhoto!),
            _row(Icons.photo_library, 'View media, files and links',
                () => _open(context, ChatMessagesPage(chatId, 'media'))),
            _row(Icons.push_pin, 'Pinned message',
                () => _open(context, ChatMessagesPage(chatId, 'pinned'))),
            _row(Icons.badge, 'Nicknames',
                () => _open(context, NicknamesPage(chatId))),
            _row(Icons.search, 'Search in conversation',
                () => _open(context, ChatMessagesPage(chatId, 'search'))),
          ],
        );

    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(backgroundColor: _bg),
      body: groupId == null
          ? page(title, photo, false)
          : StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
              stream: db.collection('groups').doc(groupId).snapshots(),
              builder: (context, s) {
                final g = s.data?.data() ?? const <String, dynamic>{};
                return page(
                  (g['name'] ?? title).toString(),
                  groupAvatar((g['photo'] ?? '').toString(), r: 56),
                  g['admin'] == me,
                );
              },
            ),
    );
  }
}

/// A list of the chat's messages: media, search results or the pinned one.
class ChatMessagesPage extends StatefulWidget {
  final String chatId;
  final String mode; // media, search or pinned

  const ChatMessagesPage(this.chatId, this.mode, {super.key});

  @override
  State<ChatMessagesPage> createState() => _ChatMessagesPageState();
}

class _ChatMessagesPageState extends State<ChatMessagesPage> {
  late final Future<List<Map<String, dynamic>>> all = load();
  String query = '';

  Future<List<Map<String, dynamic>>> load() async {
    final db = FirebaseFirestore.instance;
    final id = widget.chatId;
    final chat = id.startsWith('groups/')
        ? db.collection('groups').doc(id.substring(7))
        : db.collection('chats').doc(id);
    final msgs = chat.collection('messages');
    if (widget.mode == 'pinned') {
      final pin = await chat.collection('meta').doc('pin').get();
      final pinned = pin.data()?['id'];
      if (pinned == null) return [];
      final d = await msgs.doc('$pinned').get();
      return d.exists ? [d.data()!] : [];
    }
    final s = await msgs.orderBy('time', descending: true).limit(300).get();
    final me = await db
        .collection('users')
        .doc(FirebaseAuth.instance.currentUser!.uid)
        .get();
    final hidden = List.from(me.data()?['hidden'] ?? const []);
    return [
      for (final d in s.docs)
        if (!hidden.contains(d.id) && d.data()['deleted'] != true) d.data()
    ];
  }

  bool wanted(Map<String, dynamic> m) {
    final text = (m['text'] ?? '').toString();
    if (widget.mode == 'media') {
      return (m['url'] ?? '').toString().isNotEmpty || text.contains('http');
    }
    if (widget.mode == 'search') {
      return query.isNotEmpty &&
          text.toLowerCase().contains(query.toLowerCase());
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: _bg,
        title: widget.mode == 'search'
            ? TextField(
                autofocus: true,
                decoration: const InputDecoration(
                    hintText: 'Search...', border: InputBorder.none),
                onChanged: (v) => setState(() => query = v.trim()),
              )
            : Text(widget.mode == 'media' ? 'Media and links' : 'Pinned'),
      ),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: all,
        builder: (context, s) {
          if (s.hasError) return Center(child: Text('Failed: ${s.error}'));
          if (!s.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final list = s.data!.where(wanted).toList();
          if (list.isEmpty) return const Center(child: Text('Nothing here'));
          return ListView.builder(
            itemCount: list.length,
            itemBuilder: (context, i) {
              final m = list[i];
              final text = (m['text'] ?? '').toString();
              final type = (m['type'] ?? 'text').toString();
              var url = (m['url'] ?? '').toString();
              if (url.isEmpty) {
                url = RegExp(r'https?://\S+').firstMatch(text)?.group(0) ?? '';
              }
              return ListTile(
                leading: type == 'image' && url.isNotEmpty
                    ? Image.network(url,
                        width: 52, height: 52, fit: BoxFit.cover)
                    : const Icon(Icons.chat_bubble_outline, color: _blue),
                title: Text(text.isNotEmpty ? text : type,
                    maxLines: 3, overflow: TextOverflow.ellipsis),
                subtitle: Text('${m['name'] ?? ''}'),
                onTap: url.isEmpty
                    ? null
                    : () => launchUrl(Uri.parse(url),
                        mode: LaunchMode.externalApplication),
              );
            },
          );
        },
      ),
    );
  }
}
