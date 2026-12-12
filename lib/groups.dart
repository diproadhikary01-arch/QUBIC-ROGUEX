
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import 'main.dart';
import 'squad.dart';

// ================= GROUP LIST =================

class GroupList extends StatelessWidget {
  const GroupList({super.key});

  @override
  Widget build(BuildContext context) {
    final me = FirebaseAuth.instance.currentUser!.uid;

    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('groups')
          .where('members', arrayContains: me)
          .snapshots(),
      builder: (c, s) {
        final docs = s.data?.docs ?? [];

        if (docs.isEmpty) return const SizedBox.shrink();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(4, 0, 0, 8),
              child: Text(
                'Private groups',
                style: TextStyle(
                  color: Colors.white60,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),

            ...docs.map((d) {
              final g = d.data() as Map<String, dynamic>;
              final n = (g['name'] ?? 'Group').toString();
              final count = ((g['members'] as List?) ?? []).length;

              return GestureDetector(
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => GroupChat(d.id, n, g),
                  ),
                ),
                child: Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: kCard,
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(
                      color: kBlue.withOpacity(0.6),
                    ),
                  ),
                  child: Row(
                    children: [
                      const CircleAvatar(
                        backgroundColor: Color(0xFF0F1E36),
                        child: Icon(
                          Icons.lock,
                          color: kBlue,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 14),

                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              n,
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Text(
                              '$count members',
                              style: const TextStyle(
                                color: Colors.white54,
                              ),
                            ),
                          ],
                        ),
                      ),

                      const Icon(
                        Icons.chevron_right,
                        color: kBlue,
                      ),
                    ],
                  ),
                ),
              );
            }),

            const SizedBox(height: 6),
          ],
        );
      },
    );
  }
}

// ================= GROUP CHAT =================

class GroupChat extends StatelessWidget {
  final String id;
  final String name;
  final Map<String, dynamic> data;

  const GroupChat(
    this.id,
    this.name,
    this.data, {
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final me = FirebaseAuth.instance.currentUser!.uid;
    final isAdmin = data['admin'] == me;

    return Scaffold(
      backgroundColor: kBg,

      appBar: AppBar(
        backgroundColor: const Color(0xFF06182E),
        title: Text(
          name,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            icon: const Icon(
              Icons.group,
              color: kBlue,
            ),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => MembersPage(id, isAdmin),
              ),
            ),
          ),
        ],
      ),

      // ADMIN TOOLS + GROUP CHAT
      body: SafeArea(
        child: Column(
          children: [
            if (isAdmin)
              SquadTools(path: 'groups/$id'),

            Expanded(
              child: ChatView('groups/$id'),
            ),
          ],
        ),
      ),
    );
  }
}

// ================= MEMBERS PAGE =================

class MembersPage extends StatelessWidget {
  final String id;
  final bool isAdmin;

  const MembersPage(
    this.id,
    this.isAdmin, {
    super.key,
  });

  Future<void> addDialog(
    BuildContext context,
    List members,
  ) async {
    final users =
        await FirebaseFirestore.instance.collection('users').get();

    final candidates =
        users.docs.where((u) => !members.contains(u.id)).toList();

    if (!context.mounted) return;

    showModalBottomSheet(
      context: context,
      backgroundColor: kCard,
      builder: (_) => SafeArea(
        child: candidates.isEmpty
            ? const Padding(
                padding: EdgeInsets.all(24),
                child: Text('Everyone is already in this group'),
              )
            : ListView(
                shrinkWrap: true,
                children: candidates.map((u) {
                  final d = u.data();

                  return ListTile(
                    leading: const Icon(
                      Icons.person_add,
                      color: kBlue,
                    ),
                    title: Text(
                      (d['name'] ?? '?').toString(),
                    ),
                    onTap: () async {
                      await FirebaseFirestore.instance
                          .collection('groups')
                          .doc(id)
                          .update({
                        'members': FieldValue.arrayUnion([u.id]),
                      });

                      if (context.mounted) {
                        Navigator.pop(context);
                      }
                    },
                  );
                }).toList(),
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final me = FirebaseAuth.instance.currentUser!.uid;

    return Scaffold(
      backgroundColor: kBg,

      appBar: AppBar(
        backgroundColor: const Color(0xFF06182E),
        title: const Text('Members'),
      ),

      body: StreamBuilder<DocumentSnapshot>(
        stream: FirebaseFirestore.instance
            .collection('groups')
            .doc(id)
            .snapshots(),

        builder: (c, s) {
          if (!s.hasData || !s.data!.exists) {
            return const Center(
              child: CircularProgressIndicator(),
            );
          }

          final g =
              s.data!.data() as Map<String, dynamic>;

          final members =
              List<String>.from(g['members'] ?? []);

          return ListView(
            children: [
              if (isAdmin)
                ListTile(
                  leading: const Icon(
                    Icons.add_circle,
                    color: kBlue,
                  ),
                  title: const Text('Add member'),
                  onTap: () => addDialog(context, members),
                ),

              ...members.map(
                (uid) => FutureBuilder<DocumentSnapshot>(
                  future: FirebaseFirestore.instance
                      .collection('users')
                      .doc(uid)
                      .get(),

                  builder: (c, us) {
                    final d =
                        (us.data?.data()
                            as Map<String, dynamic>?) ?? {};

                    return ListTile(
                      leading: const Icon(
                        Icons.person,
                        color: Colors.white70,
                      ),

                      title: Text(
                        (d['name'] ?? '...').toString(),
                      ),

                      subtitle: uid == g['admin']
                          ? const Text('Admin')
                          : null,

                      trailing: (isAdmin && uid != me)
                          ? IconButton(
                              icon: const Icon(
                                Icons.remove_circle,
                                color: Colors.redAccent,
                              ),

                              onPressed: () =>
                                  FirebaseFirestore.instance
                                      .collection('groups')
                                      .doc(id)
                                      .update({
                                'members':
                                    FieldValue.arrayRemove([uid]),
                              }),
                            )
                          : null,
                    );
                  },
                ),
              ),

              if (!isAdmin)
                ListTile(
                  leading: const Icon(
                    Icons.exit_to_app,
                    color: Colors.redAccent,
                  ),
                  title: const Text('Leave group'),

                  onTap: () async {
                    await FirebaseFirestore.instance
                        .collection('groups')
                        .doc(id)
                        .update({
                      'members': FieldValue.arrayRemove([me]),
                    });

                    if (context.mounted) {
                      Navigator.of(context).popUntil(
                        (r) => r.isFirst,
                      );
                    }
                  },
                ),
            ],
          );
        },
      ),
    );
  }
}

// ================= CREATE GROUP =================

Future<void> createGroupDialog(BuildContext context) async {
  final me = FirebaseAuth.instance.currentUser!.uid;

  final nameCtrl = TextEditingController();

  final users =
      await FirebaseFirestore.instance.collection('users').get();

  final others =
      users.docs.where((u) => u.id != me).toList();

  final picked = <String>{};

  if (!context.mounted) return;

  await showDialog(
    context: context,

    builder: (_) => StatefulBuilder(
      builder: (ctx, setS) => AlertDialog(
        title: const Text('New private group'),

        content: SizedBox(
          width: double.maxFinite,

          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Group name',
                ),
              ),

              const SizedBox(height: 10),

              Flexible(
                child: ListView(
                  shrinkWrap: true,

                  children: others.map((u) {
                    final d = u.data();

                    return CheckboxListTile(
                      value: picked.contains(u.id),

                      title: Text(
                        (d['name'] ?? '?').toString(),
                      ),

                      onChanged: (v) => setS(() {
                        v == true
                            ? picked.add(u.id)
                            : picked.remove(u.id);
                      }),
                    );
                  }).toList(),
                ),
              ),
            ],
          ),
        ),

        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),

          FilledButton(
            onPressed: () async {
              final n = nameCtrl.text.trim();

              if (n.isEmpty) return;

              await FirebaseFirestore.instance
                  .collection('groups')
                  .add({
                'name': n,
                'admin': me,
                'members': [me, ...picked],
                'time': FieldValue.serverTimestamp(),
              });

              if (ctx.mounted) {
                Navigator.pop(ctx);
              }
            },

            child: const Text('Create'),
          ),
        ],
      ),
    ),
  );
}
