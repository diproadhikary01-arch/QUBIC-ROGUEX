import 'dart:async';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'notify.dart';

const _blue = Color(0xFF4C8DD9);
Timer? _presence;

void startPresence() {
  _presence?.cancel();
  void ping() {
    final u = FirebaseAuth.instance.currentUser;
    if (u == null) return;
    // Do not count as "active" while the app is in the background
    final state = WidgetsBinding.instance.lifecycleState;
    if (state != null && state != AppLifecycleState.resumed) return;
    FirebaseFirestore.instance.collection('users').doc(u.uid).set(
        {'lastSeen': FieldValue.serverTimestamp()}, SetOptions(merge: true));
  }

  ping();
  _presence = Timer.periodic(const Duration(seconds: 60), (_) => ping());
}

bool isOnline(Map<String, dynamic> u) {
  final t = u['lastSeen'];
  if (t is! Timestamp) return false;
  return DateTime.now().difference(t.toDate()).inSeconds < 120;
}

String lastSeenText(Map<String, dynamic> u) {
  final t = u['lastSeen'];
  if (t is! Timestamp) return '';
  final gap = DateTime.now().difference(t.toDate());
  if (gap.inMinutes < 2) return 'Active now';
  if (gap.inMinutes < 60) return 'Active ${gap.inMinutes} min ago';
  if (gap.inHours < 24) return 'Active ${gap.inHours} h ago';
  return 'Active ${gap.inDays} d ago';
}

Future<void> postAnnouncement(String path, String text) async {
  final u = FirebaseAuth.instance.currentUser!;
  final col = path.startsWith('groups/')
      ? FirebaseFirestore.instance
          .collection('groups')
          .doc(path.substring(7))
          .collection('messages')
      : FirebaseFirestore.instance
          .collection('chats')
          .doc(path)
          .collection('messages');
  final ref = await col.add({
    'text': text,
    'type': 'text',
    'url': '',
    'fileName': '',
    'announce': true,
    'uid': u.uid,
    'name': u.displayName ?? 'Player',
    'time': FieldValue.serverTimestamp(),
  });
  pushNotify(ref.path);
}

Future<void> announceDialog(BuildContext context, String path) async {
  final title = TextEditingController();
  final time = TextEditingController();
  final room = TextEditingController();
  final pass = TextEditingController();
  final note = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (_) => AlertDialog(
      title: const Text('Tournament announcement'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
              controller: title,
              decoration: const InputDecoration(labelText: 'Tournament name')),
          TextField(
              controller: time,
              decoration:
                  const InputDecoration(labelText: 'Time (e.g. 9:00 PM)')),
          TextField(
              controller: room,
              decoration:
                  const InputDecoration(labelText: 'Room ID (optional)')),
          TextField(
              controller: pass,
              decoration:
                  const InputDecoration(labelText: 'Password (optional)')),
          TextField(
              controller: note,
              maxLines: 2,
              decoration:
                  const InputDecoration(labelText: 'Note (optional)')),
        ]),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel')),
        FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Announce')),
      ],
    ),
  );
  if (ok != true) return;
  final b = StringBuffer();
  b.writeln('TOURNAMENT ANNOUNCEMENT');
  b.writeln('-------------------------');
  b.writeln(title.text.trim().isEmpty
      ? 'Tournament time, ready guys!'
      : '${title.text.trim()}: time to get ready, guys!');
  if (time.text.trim().isNotEmpty) b.writeln('Time: ${time.text.trim()}');
  if (room.text.trim().isNotEmpty) b.writeln('Room ID: ${room.text.trim()}');
  if (pass.text.trim().isNotEmpty) b.writeln('Password: ${pass.text.trim()}');
  if (note.text.trim().isNotEmpty) b.writeln('Note: ${note.text.trim()}');
  b.write('Be online 10 minutes early. Good luck!');
  await postAnnouncement(path, b.toString());
}

class SquadTools extends StatelessWidget {
  final String path;
  const SquadTools({this.path = 'squad_room', super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: _blue),
          icon: const Icon(Icons.emoji_events),
          label: const Text('Tournament Announce'),
          onPressed: () => announceDialog(context, path),
        ),
      ),
    );
  }
}
