
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

const _blue = Color(0xFF1E90FF);
Timer? _presence;

void startPresence() {
  _presence?.cancel();

  void ping() {
    final u = FirebaseAuth.instance.currentUser;
    if (u == null) return;

    FirebaseFirestore.instance.collection('users').doc(u.uid).set(
      {'lastSeen': FieldValue.serverTimestamp()},
      SetOptions(merge: true),
    );
  }

  ping();
  _presence = Timer.periodic(
    const Duration(seconds: 60),
    (_) => ping(),
  );
}

bool isOnline(Map<String, dynamic> u) {
  final t = u['lastSeen'];
  if (t is! Timestamp) return false;

  return DateTime.now().difference(t.toDate()).inSeconds < 120;
}

Future<void> _post(String text) async {
  final u = FirebaseAuth.instance.currentUser;
  if (u == null) return;

  await FirebaseFirestore.instance
      .collection('chats')
      .doc('squad_room')
      .collection('messages')
      .add({
    'text': text,
    'type': 'text',
    'url': '',
    'fileName': '',
    'uid': u.uid,
    'name': u.displayName ?? 'Player',
    'time': FieldValue.serverTimestamp(),
  });
}

class SquadTools extends StatelessWidget {
  const SquadTools({super.key});

  Future<void> roomDialog(BuildContext context) async {
    final id = TextEditingController();
    final pass = TextEditingController();

    try {
      final ok = await showDialog<bool>(
        context: context,
        builder: (_) => AlertDialog(
          title: const Text('Share room code'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: id,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Room ID',
                ),
              ),
              TextField(
                controller: pass,
                decoration: const InputDecoration(
                  labelText: 'Password',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Send'),
            ),
          ],
        ),
      );

      if (ok == true && id.text.trim().isNotEmpty) {
        await _post(
          'ROOM CODE\n'
          'ID: ${id.text.trim()}\n'
          'Password: ${pass.text.trim().isEmpty ? '-' : pass.text.trim()}',
        );
      }
    } finally {
      id.dispose();
      pass.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: _blue,
                  ),
                  icon: const Icon(Icons.sports_esports),
                  label: const Text('Match Ready'),
                  onPressed: () => _post(
                    'MATCH DAY! Ready guys? Join the lobby now.',
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.vpn_key),
                  label: const Text('Room Code'),
                  onPressed: () => roomDialog(context),
                ),
              ),
            ],
          ),

          const SizedBox(height: 8),

          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              icon: const Icon(Icons.groups),
              label: const Text('Custom Room Created'),
              onPressed: () {
                final who =
                    FirebaseAuth.instance.currentUser?.displayName ??
                        'Player';

                _post(
                  '$who: CUSTOM ROOM CREATED! Everyone join the room now!',
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
