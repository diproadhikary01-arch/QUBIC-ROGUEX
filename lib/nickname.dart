// Nicknames, saved for each chat in its meta folder.
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

DocumentReference<Map<String, dynamic>> _doc(String chatId) =>
    FirebaseFirestore.instance.doc(
        '${chatId.startsWith('groups/') ? chatId : 'chats/$chatId'}/meta/nicknames');

/// The nickname of a player in this chat, or the real name.
class Nick extends StatefulWidget {
  final String chatId;
  final String uid;
  final String name;
  final TextStyle? style;

  const Nick(this.chatId, this.uid, this.name, {this.style, super.key});

  @override
  State<Nick> createState() => _NickState();
}

class _NickState extends State<Nick> {
  late var stream = _doc(widget.chatId).snapshots();

  @override
  void didUpdateWidget(Nick old) {
    super.didUpdateWidget(old);
    if (old.chatId != widget.chatId) stream = _doc(widget.chatId).snapshots();
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: stream,
      builder: (context, s) => Text(
        (s.data?.data()?[widget.uid] ?? widget.name).toString(),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: widget.style,
      ),
    );
  }
}

class NicknamesPage extends StatelessWidget {
  final String chatId;

  const NicknamesPage(this.chatId, {super.key});

  Future<List<QueryDocumentSnapshot<Map<String, dynamic>>>> _members() async {
    final db = FirebaseFirestore.instance;
    final users = (await db.collection('users').get()).docs;
    if (chatId == 'squad_room') return users;
    final List ids = chatId.startsWith('groups/')
        ? ((await db.doc(chatId).get()).data()?['members'] as List? ?? [])
        : chatId.split('_');
    return users.where((u) => ids.contains(u.id)).toList();
  }

  Future<void> _edit(BuildContext context, String uid, String name) async {
    final c = TextEditingController();
    final value = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text('Nickname for $name'),
        content: TextField(
            controller: c,
            maxLength: 30,
            decoration:
                const InputDecoration(hintText: 'Empty removes the nickname')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(d, c.text.trim()),
              child: const Text('Save')),
        ],
      ),
    );
    if (value == null) return;
    await _doc(chatId).set({uid: value.isEmpty ? FieldValue.delete() : value},
        SetOptions(merge: true));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Nicknames')),
      body: FutureBuilder<List<QueryDocumentSnapshot<Map<String, dynamic>>>>(
        future: _members(),
        builder: (context, s) {
          if (s.hasError) {
            return const Center(child: Text('Could not load members'));
          }
          if (!s.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          return ListView(children: [
            for (final u in s.data!)
              ListTile(
                leading: const Icon(Icons.person, color: Color(0xFF1E90FF)),
                title: Nick(chatId, u.id, '${u.data()['name'] ?? 'Player'}'),
                subtitle: Text('${u.data()['name'] ?? 'Player'}'),
                trailing: const Icon(Icons.edit, size: 18),
                onTap: () =>
                    _edit(context, u.id, '${u.data()['name'] ?? 'Player'}'),
              ),
          ]);
        },
      ),
    );
  }
}
