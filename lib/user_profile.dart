import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'main.dart';
import 'call.dart';
import 'staff.dart';
import 'badges.dart';
import 'squad.dart' show lastSeenText, isOnline;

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
        border: Border.all(color: kBlue, width: 1.2),
        boxShadow: [BoxShadow(color: kBlue.withOpacity(0.3), blurRadius: 12)],
      ),
      child: Row(children: [
        Icon(icon, color: kBlue, size: 28),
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

  // Only the single app owner sees this. Rules also block everyone else.
  Widget _staffPicker(BuildContext context, String current) {
    Widget chip(String label, String value) {
      return ChoiceChip(
        label: Text(label),
        selected: current == value,
        selectedColor: kBlue.withOpacity(0.35),
        onSelected: (_) async {
          try {
            await FirebaseFirestore.instance
                .collection('users')
                .doc(uid)
                .update({'staff': value});
          } catch (e) {
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Could not change role: $e')));
            }
          }
        },
      );
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF070D18),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: kGold, width: 1.2),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Staff role (only the Owner can change this)',
            style: TextStyle(color: kGold, fontWeight: FontWeight.bold)),
        const SizedBox(height: 4),
        const Text(
            'Admin can manage maps, leaderboard, announcements and player details.',
            style: TextStyle(color: Colors.white54, fontSize: 12)),
        const SizedBox(height: 10),
        Wrap(spacing: 10, children: [
          chip('Member', ''),
          chip('Admin', 'admin'),
        ]),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final me = FirebaseAuth.instance.currentUser!.uid;
    return Scaffold(
      backgroundColor: const Color(0xFF031428),
      appBar: AppBar(
          backgroundColor: Colors.transparent, title: const Text('Profile')),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream:
            FirebaseFirestore.instance.collection('users').doc(uid).snapshots(),
        builder: (c, s) {
          if (!s.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final d = s.data!.data() ?? <String, dynamic>{};
          final name = (d['name'] ?? 'Player').toString();
          final handle = (d['handle'] ?? '').toString();
          final photo = (d['photo'] ?? '').toString();
          final staff = (d['staff'] ?? '').toString();
          final code = 'QRX${uid.substring(0, 4).toUpperCase()}';

          ImageProvider? img;
          if (photo.isNotEmpty) {
            try {
              img = MemoryImage(base64Decode(photo));
            } catch (_) {
              img = null;
            }
          }

          return Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFF031428), Colors.black],
              ),
            ),
            child: ListView(padding: const EdgeInsets.all(16), children: [
              Stack(children: [
                  Center(
                    child: Container(
                      width: 150,
                      height: 150,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.black,
                        border: Border.all(color: kBlue, width: 4),
                        boxShadow: [
                          BoxShadow(color: kBlue.withOpacity(0.6), blurRadius: 24)
                        ],
                      ),
                      child: ClipOval(
                        child: img == null
                            ? Image.asset('assets/icon.png', fit: BoxFit.cover)
                            : Image(
                                image: img,
                                fit: BoxFit.cover,
                                width: 130,
                                height: 130,
                                gaplessPlayback: true),
                      ),
                    ),
                  ),
                Positioned(left: 0, top: 0, child: ProfileBadges(uid)),
              ]),
              const SizedBox(height: 14),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Flexible(
                  child: Text(name,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 26, fontWeight: FontWeight.bold)),
                ),
                const SizedBox(width: 6),
                const Icon(Icons.verified, color: kBlue),
              ]),
              const SizedBox(height: 6),
              Center(child: StaffBadge(uid: uid, size: 13)),
              if (lastSeenText(d).isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Center(
                      child: Text(lastSeenText(d),
                          style: TextStyle(
                              color: isOnline(d)
                                  ? Colors.greenAccent
                                  : Colors.white54))),
                ),
              if (handle.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Center(
                      child: Text('@$handle',
                          style: const TextStyle(
                              fontSize: 16, color: Colors.white70))),
                ),
              const SizedBox(height: 18),
              if (uid != me)
                StreamBuilder<bool>(
                  stream: ownerStream(),
                  builder: (context, a) => a.data == true
                      ? _staffPicker(context, staff)
                      : const SizedBox.shrink(),
                ),
              if (uid != me) BadgePicker(uid),
              _row(Icons.badge, 'UID', code),
              ValueListenableBuilder<Map<String, String>>(
                valueListenable: staffMap,
                builder: (context, m, _) {
                  final st = m[uid];
                  final roleText = st == 'owner'
                      ? 'OWNER'
                      : st == 'admin'
                          ? 'ADMIN'
                          : (d['role'] ?? '').toString();
                  return _row(Icons.workspace_premium, 'Role', roleText);
                },
              ),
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
              if (uid != me)
                Center(
                  child: CallButtons(
                      chatId: ([me, uid]..sort()).join('_'), title: name),
                ),
            ]),
          );
        },
      ),
    );
  }
}
