import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'main.dart';

const _blue = Color(0xFF1E90FF);

class UserProfile extends StatelessWidget {
  final String uid;
  const UserProfile(this.uid, {super.key});

  Widget _row(IconData icon, String label, String value) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF070D18),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: _blue, width: 1.2),
        boxShadow: [BoxShadow(color: _blue.withOpacity(0.3), blurRadius: 12)],
      ),
      child: Row(children: [
        Icon(icon, color: _blue, size: 28),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    style:
                        const TextStyle(color: Colors.white60, fontSize: 12)),
                Text(value.isEmpty ? '-' : value,
                    style: const TextStyle(
                        fontSize: 17, fontWeight: FontWeight.bold)),
              ]),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final me = FirebaseAuth.instance.currentUser!.uid;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
          backgroundColor: Colors.transparent, title: const Text('Profile')),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream:
            FirebaseFirestore.instance.collection('users').doc(uid).snapshots(),
        builder: (c, s) {
          if (!s.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final d = s.data!.data() ?? {};
          final name = (d['name'] ?? 'Player').toString();
          final handle = (d['handle'] ?? '').toString();
          final photo = (d['photo'] ?? '').toString();
          final code = 'QRX${uid.substring(0, 4).toUpperCase()}';
          return Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFF031428), Colors.black],
              ),
            ),
            child: ListView(padding: const EdgeInsets.all(16), children: [
              Center(
                child: Container(
                  width: 150,
                  height: 150,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.black,
                    border: Border.all(color: _blue, width: 4),
                    boxShadow: [
                      BoxShadow(color: _blue.withOpacity(0.6), blurRadius: 24)
                    ],
                  ),
                  child: ClipOval(
                    child: photo.isEmpty
                        ? Image.asset('assets/icon.png', fit: BoxFit.cover)
                        : Image.memory(base64Decode(photo),
                            fit: BoxFit.cover,
                            width: 130,
                            height: 130,
                            gaplessPlayback: true),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Flexible(
                  child: Text(name,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 26, fontWeight: FontWeight.bold)),
                ),
                const SizedBox(width: 6),
                const Icon(Icons.verified, color: _blue),
              ]),
              if (handle.isNotEmpty)
                Center(
                    child: Text('@$handle',
                        style: const TextStyle(
                            fontSize: 16, color: Colors.white70))),
              const SizedBox(height: 18),
              _row(Icons.badge, 'UID', code),
              _row(Icons.workspace_premium, 'Squad role',
                  (d['role'] ?? '').toString()),
              _row(Icons.emoji_events, 'Rank', (d['rank'] ?? '').toString()),
              _row(Icons.sports_esports, 'Free Fire UID',
                  (d['ffUid'] ?? '').toString()),
              if (uid != me)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: FilledButton.icon(
                    icon: const Icon(Icons.chat),
                    label: const Text('Message'),
                    onPressed: () {
                      final ids = [me, uid]..sort();
                      Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (_) => PrivateChat(
                                  chatId: ids.join('_'),
                                  user: d,
                                  name: name)));
                    },
                  ),
                ),
            ]),
          );
        },
      ),
    );
  }
}
