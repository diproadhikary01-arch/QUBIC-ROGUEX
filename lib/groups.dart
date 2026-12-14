
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:url_launcher/url_launcher.dart';

import 'main.dart';
import 'squad.dart';

// ================= GROUP LIST =================

class GroupList extends StatelessWidget {
  const GroupList({super.key});

  @override
  Widget build(BuildContext context) {
    final me = FirebaseAuth.instance.currentUser?.uid;

    if (me == null) return const SizedBox.shrink();

    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: db.collection('groups')
          .where('members', arrayContains: me)
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Padding(
            padding: EdgeInsets.all(12),
            child: Text(
              'Could not load groups',
              style: TextStyle(color: Colors.redAccent),
            ),
          );
        }

        if (!snapshot.hasData) {
          return const Padding(
            padding: EdgeInsets.all(12),
            child: Center(child: CircularProgressIndicator()),
          );
        }

        final docs = snapshot.data!.docs;

        if (docs.isEmpty) return const SizedBox.shrink();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(4, 0, 0, 10),
              child: Text(
                'PRIVATE GROUPS',
                style: TextStyle(
                  color: Colors.white60,
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                  letterSpacing: 1.2,
                ),
              ),
            ),

            ...docs.map((doc) {
              final g = doc.data();
              final name = (g['name'] ?? 'Group').toString();
              final members = (g['members'] as List?) ?? [];
              final count = members.length;
              final isAdmin = g['admin'] == me;

              return GestureDetector(
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => GroupChat(
                        doc.id,
                        name,
                        g,
                      ),
                    ),
                  );
                },
                child: Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: kCard,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: kBlue.withOpacity(0.6),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: kBlue.withOpacity(0.10),
                        blurRadius: 12,
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: kBlue.withOpacity(0.15),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.groups,
                          color: kBlue,
                          size: 25,
                        ),
                      ),

                      const SizedBox(width: 14),

                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '$count members',
                              style: const TextStyle(
                                color: Colors.white54,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),

                      if (isAdmin)
                        const Padding(
                          padding: EdgeInsets.only(right: 8),
                          child: Icon(
                            Icons.verified,
                            color: Color(0xFFFFC107),
                            size: 18,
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

class GroupChat extends StatefulWidget {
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
  State<GroupChat> createState() => _GroupChatState();
}

class _GroupChatState extends State<GroupChat> {

  // ================= RENAME GROUP =================

  Future<void> rename(String current) async {
    final c = TextEditingController(text: current);

    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        backgroundColor: kCard,
        title: const Text('Rename group'),
        content: TextField(
          controller: c,
          autofocus: true,
          maxLength: 30,
          decoration: const InputDecoration(
            labelText: 'Group name',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(d, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );

    final n = c.text.trim();
    c.dispose();

    if (ok == true && n.isNotEmpty) {
      try {
        await db.collection('groups')
            .doc(widget.id)
            .update({'name': n});

        if (!mounted) return;

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Group name updated successfully'),
          ),
        );
      } catch (e) {
        if (!mounted) return;

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Rename failed: $e'),
          ),
        );
      }
    }
  }

  // ================= SET DISCORD VC =================

  Future<void> setVc(String current) async {
    final c = TextEditingController(text: current);

    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        backgroundColor: kCard,
        title: const Text('Discord VC Link'),
        content: TextField(
          controller: c,
          autofocus: true,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(
            labelText: 'Discord invite link',
            hintText: 'https://discord.gg/...',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(d, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );

    final v = c.text.trim();
    c.dispose();

    if (ok != true) return;

    if (v.isNotEmpty) {
      final uri = Uri.tryParse(v);

      if (uri == null ||
          uri.scheme != 'https' ||
          uri.host != 'discord.gg') {
        if (!mounted) return;

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Enter a valid Discord invite link'),
          ),
        );
        return;
      }
    }

    try {
      await db.collection('groups')
          .doc(widget.id)
          .update({'vc': v});

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            v.isEmpty
                ? 'Discord VC link removed'
                : 'Discord VC link updated successfully',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not update VC link: $e'),
        ),
      );
    }
  }

  // ================= JOIN DISCORD VC =================

  Future<void> joinVc(String link) async {
    final uri = Uri.tryParse(link);

    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host != 'discord.gg') {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'No valid VC link set. Ask the group admin.',
          ),
        ),
      );
      return;
    }

    try {
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );

      if (!launched && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not open Discord link'),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Unable to open Discord: $e'),
        ),
      );
    }
  }

  // ================= BUILD =================

  @override
  Widget build(BuildContext context) {
    final me = FirebaseAuth.instance.currentUser?.uid;

    if (me == null) {
      return const Scaffold(
        body: Center(child: Text('Please sign in')),
      );
    }

    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: db.collection('groups')
          .doc(widget.id)
          .snapshots(),
      builder: (context, snapshot) {

        if (snapshot.hasError) {
          return const Scaffold(
            body: Center(child: Text('Could not load group')),
          );
        }

        if (!snapshot.hasData) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }

        if (!snapshot.data!.exists) {
          return const Scaffold(
            body: Center(child: Text('Group no longer exists')),
          );
        }

        final group = snapshot.data!.data()!;

        final members = List<String>.from(
          group['members'] ?? [],
        );

        if (!members.contains(me)) {
          return const Scaffold(
            body: Center(
              child: Text('You are not a member of this group'),
            ),
          );
        }

        final isAdmin = group['admin'] == me;

        final groupName =
            (group['name'] ?? widget.name).toString();

        final vcLink = (group['vc'] ?? '').toString();

        return Scaffold(
          backgroundColor: kBg,
          resizeToAvoidBottomInset: true,

          appBar: AppBar(
            backgroundColor: const Color(0xFF06182E),
            titleSpacing: 0,

            title: GestureDetector(
              onTap: isAdmin
                  ? () => rename(groupName)
                  : null,

              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          groupName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),

                      if (isAdmin)
                        const Padding(
                          padding: EdgeInsets.only(left: 6),
                          child: Icon(
                            Icons.edit,
                            size: 16,
                            color: kBlue,
                          ),
                        ),
                    ],
                  ),

                  Text(
                    '${members.length} members',
                    style: const TextStyle(
                      fontSize: 12,
                      color: Colors.white54,
                    ),
                  ),
                ],
              ),
            ),

            actions: [

              // JOIN DISCORD VC - ALL MEMBERS

              IconButton(
                tooltip: 'Join Discord VC',
                icon: const Icon(
                  Icons.headset_mic,
                  color: kBlue,
                ),
                onPressed: () => joinVc(vcLink),
              ),

              // SET VC LINK - ADMIN ONLY

              if (isAdmin)
                IconButton(
                  tooltip: 'Set VC link',
                  icon: const Icon(
                    Icons.link,
                    color: Colors.white70,
                  ),
                  onPressed: () => setVc(vcLink),
                ),

              // GROUP MEMBERS

              IconButton(
                tooltip: 'Group members',
                icon: const Icon(
                  Icons.group,
                  color: kBlue,
                ),
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => MembersPage(
                        widget.id,
                        isAdmin,
                      ),
                    ),
                  );
                },
              ),
            ],
          ),

          body: SafeArea(
            child: Column(
              children: [
                if (isAdmin)
                  SquadTools(path: 'groups/${widget.id}'),

                Expanded(
                  child: ChatView('groups/${widget.id}'),
                ),
              ],
            ),
          ),
        );
      },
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

  // ================= ADD MEMBER =================

  Future<void> addDialog(
    BuildContext context,
    List<String> members,
  ) async {
    try {
      final users = await db.collection('users').get();

      final candidates = users.docs
          .where((u) => !members.contains(u.id))
          .toList();

      if (!context.mounted) return;

      await showModalBottomSheet(
        context: context,
        backgroundColor: kCard,
        isScrollControlled: true,
        builder: (sheetContext) {
          return SafeArea(
            child: SizedBox(
              height: 420,
              child: candidates.isEmpty
                  ? const Center(
                      child: Text(
                        'Everyone is already in this group',
                      ),
                    )
                  : Column(
                      children: [
                        const Padding(
                          padding: EdgeInsets.all(16),
                          child: Text(
                            'ADD MEMBERS',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.bold,
                              color: kBlue,
                            ),
                          ),
                        ),

                        Expanded(
                          child: ListView.builder(
                            itemCount: candidates.length,
                            itemBuilder: (context, index) {
                              final user = candidates[index];
                              final d = user.data();

                              return ListTile(
                                leading: const CircleAvatar(
                                  backgroundColor: Color(0xFF0F1E36),
                                  child: Icon(
                                    Icons.person_add,
                                    color: kBlue,
                                  ),
                                ),

                                title: Text(
                                  (d['name'] ?? 'Player').toString(),
                                ),

                                subtitle: Text(
                                  (d['username'] ?? '').toString(),
                                ),

                                trailing: const Icon(
                                  Icons.add_circle_outline,
                                  color: kBlue,
                                ),

                                onTap: () async {
                                  try {
                                    await db.collection('groups')
                                        .doc(id)
                                        .update({
                                      'members': FieldValue.arrayUnion([
                                        user.id,
                                      ]),
                                    });

                                    if (sheetContext.mounted) {
                                      Navigator.pop(sheetContext);
                                    }

                                    if (context.mounted) {
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(
                                        const SnackBar(
                                          content: Text(
                                            'Member added successfully',
                                          ),
                                        ),
                                      );
                                    }
                                  } catch (e) {
                                    if (context.mounted) {
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(
                                        SnackBar(
                                          content: Text(
                                            'Could not add member: $e',
                                          ),
                                        ),
                                      );
                                    }
                                  }
                                },
                              );
                            },
                          ),
                        ),
                      ],
                    ),
            ),
          );
        },
      );
    } catch (e) {
      if (!context.mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not load users: $e'),
        ),
      );
    }
  }

  // ================= REMOVE MEMBER =================

  Future<void> removeMember(
    BuildContext context,
    String uid,
  ) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove member?'),
        content: const Text(
          'This player will be removed from the group.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Colors.redAccent,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    try {
      await db.collection('groups').doc(id).update({
        'members': FieldValue.arrayRemove([uid]),
      });

      if (!context.mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Member removed')),
      );
    } catch (e) {
      if (!context.mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Remove failed: $e')),
      );
    }
  }

  // ================= LEAVE GROUP =================

  Future<void> leaveGroup(
    BuildContext context,
    String me,
  ) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Leave group?'),
        content: const Text(
          'Are you sure you want to leave this group?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Colors.redAccent,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Leave'),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    try {
      await db.collection('groups').doc(id).update({
        'members': FieldValue.arrayRemove([me]),
      });

      if (!context.mounted) return;

      Navigator.of(context).popUntil(
        (route) => route.isFirst,
      );
    } catch (e) {
      if (!context.mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not leave group: $e'),
        ),
      );
    }
  }

  // ================= BUILD =================

  @override
  Widget build(BuildContext context) {
    final me = FirebaseAuth.instance.currentUser?.uid;

    if (me == null) {
      return const Scaffold(
        body: Center(child: Text('Please sign in')),
      );
    }

    return Scaffold(
      backgroundColor: kBg,

      appBar: AppBar(
        backgroundColor: const Color(0xFF06182E),
        title: const Text('Group Members'),
      ),

      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: db.collection('groups').doc(id).snapshots(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const Center(
              child: Text('Could not load members'),
            );
          }

          if (!snapshot.hasData) {
            return const Center(
              child: CircularProgressIndicator(),
            );
          }

          if (!snapshot.data!.exists) {
            return const Center(child: Text('Group not found'));
          }

          final g = snapshot.data!.data()!;

          final members = List<String>.from(
            g['members'] ?? [],
          );

          final currentAdmin = g['admin'] == me;

          if (!members.contains(me)) {
            return const Center(
              child: Text('You are no longer a member'),
            );
          }

          return ListView(
            padding: const EdgeInsets.all(12),
            children: [

              // GROUP INFO

              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: kCard,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: kBlue.withOpacity(0.5),
                  ),
                ),
                child: Column(
                  children: [
                    const Icon(
                      Icons.groups,
                      color: kBlue,
                      size: 42,
                    ),

                    const SizedBox(height: 8),

                    Text(
                      (g['name'] ?? 'Group').toString(),
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),

                    const SizedBox(height: 4),

                    Text(
                      '${members.length} members',
                      style: const TextStyle(
                        color: Colors.white54,
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 16),

              // ADD MEMBER

              if (currentAdmin)
                Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: kCard,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: ListTile(
                    leading: const Icon(
                      Icons.person_add_alt_1,
                      color: kBlue,
                    ),
                    title: const Text('Add new member'),
                    trailing: const Icon(
                      Icons.add,
                      color: kBlue,
                    ),
                    onTap: () => addDialog(context, members),
                  ),
                ),

              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  'MEMBERS',
                  style: TextStyle(
                    color: Colors.white54,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1,
                  ),
                ),
              ),

              // MEMBER LIST

              ...members.map((uid) {
                return FutureBuilder<
                    DocumentSnapshot<Map<String, dynamic>>>(
                  future: db.collection('users').doc(uid).get(),
                  builder: (context, userSnapshot) {
                    final user = userSnapshot.data?.data() ?? {};

                    final name =
                        (user['name'] ?? 'Player').toString();

                    final username =
                        (user['username'] ?? '').toString();

                    final photo =
                        (user['photo'] ?? '').toString();

                    final admin = uid == g['admin'];

                    return Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      decoration: BoxDecoration(
                        color: kCard,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: admin
                              ? const Color(0xFFFFC107)
                              : kBlue.withOpacity(0.25),
                        ),
                      ),

                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: const Color(0xFF0F1E36),
                          backgroundImage: photo.startsWith('http')
                              ? NetworkImage(photo)
                              : null,
                          child: photo.startsWith('http')
                              ? null
                              : Text(
                                  name.isEmpty
                                      ? '?'
                                      : name[0].toUpperCase(),
                                ),
                        ),

                        title: Text(
                          name,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                          ),
                        ),

                        subtitle: Text(
                          admin
                              ? 'GROUP ADMIN'
                              : username.isNotEmpty
                                  ? '@$username'
                                  : 'Member',
                          style: TextStyle(
                            color: admin
                                ? const Color(0xFFFFC107)
                                : Colors.white54,
                            fontSize: 11,
                          ),
                        ),

                        trailing: currentAdmin &&
                                uid != me &&
                                !admin
                            ? IconButton(
                                tooltip: 'Remove member',
                                icon: const Icon(
                                  Icons.person_remove,
                                  color: Colors.redAccent,
                                ),
                                onPressed: () =>
                                    removeMember(context, uid),
                              )
                            : admin
                                ? const Icon(
                                    Icons.verified,
                                    color: Color(0xFFFFC107),
                                  )
                                : null,
                      ),
                    );
                  },
                );
              }),

              const SizedBox(height: 20),

              // LEAVE GROUP

              if (!currentAdmin)
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.redAccent,
                    side: const BorderSide(
                      color: Colors.redAccent,
                    ),
                    padding: const EdgeInsets.all(14),
                  ),
                  icon: const Icon(Icons.exit_to_app),
                  label: const Text('Leave Group'),
                  onPressed: () => leaveGroup(context, me),
                ),

              if (currentAdmin)
                const Padding(
                  padding: EdgeInsets.all(12),
                  child: Text(
                    'You are the group administrator.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Color(0xFFFFC107),
                    ),
                  ),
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
  final me = FirebaseAuth.instance.currentUser?.uid;

  if (me == null) return;

  final nameCtrl = TextEditingController();
  final picked = <String>{};

  try {
    final users = await db.collection('users').get();

    final others = users.docs
        .where((u) => u.id != me)
        .toList();

    if (!context.mounted) {
      nameCtrl.dispose();
      return;
    }

    await showDialog(
      context: context,
      builder: (dialogContext) {
        bool creating = false;

        return StatefulBuilder(
          builder: (ctx, setS) {
            return AlertDialog(
              backgroundColor: kCard,
              title: const Text(
                'Create Private Group',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),

              content: SizedBox(
                width: double.maxFinite,
                height: 380,
                child: Column(
                  children: [
                    TextField(
                      controller: nameCtrl,
                      maxLength: 35,
                      decoration: InputDecoration(
                        labelText: 'Group name',
                        hintText: 'Enter group name',
                        prefixIcon: const Icon(
                          Icons.groups,
                          color: kBlue,
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(
                            color: kBlue,
                          ),
                        ),
                      ),
                    ),

                    const SizedBox(height: 10),

                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'SELECT MEMBERS (${picked.length})',
                        style: const TextStyle(
                          color: kBlue,
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                      ),
                    ),

                    const SizedBox(height: 8),

                    Expanded(
                      child: others.isEmpty
                          ? const Center(
                              child: Text(
                                'No other players available',
                                style: TextStyle(
                                  color: Colors.white54,
                                ),
                              ),
                            )
                          : ListView.builder(
                              itemCount: others.length,
                              itemBuilder: (context, index) {
                                final user = others[index];
                                final d = user.data();

                                final selected =
                                    picked.contains(user.id);

                                return CheckboxListTile(
                                  dense: true,
                                  activeColor: kBlue,
                                  value: selected,

                                  title: Text(
                                    (d['name'] ?? 'Player').toString(),
                                  ),

                                  subtitle: Text(
                                    (d['username'] ?? '').toString(),
                                  ),

                                  secondary: const CircleAvatar(
                                    backgroundColor: Color(0xFF0F1E36),
                                    child: Icon(
                                      Icons.person,
                                      color: kBlue,
                                    ),
                                  ),

                                  onChanged: creating
                                      ? null
                                      : (value) {
                                          setS(() {
                                            if (value == true) {
                                              picked.add(user.id);
                                            } else {
                                              picked.remove(user.id);
                                            }
                                          });
                                        },
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),

              actions: [
                TextButton(
                  onPressed: creating
                      ? null
                      : () => Navigator.pop(dialogContext),
                  child: const Text('Cancel'),
                ),

                FilledButton.icon(
                  icon: creating
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.add),

                  onPressed: creating
                      ? null
                      : () async {
                          final n = nameCtrl.text.trim();

                          if (n.isEmpty) {
                            ScaffoldMessenger.of(context)
                                .showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Please enter a group name',
                                ),
                              ),
                            );
                            return;
                          }

                          setS(() => creating = true);

                          try {
                            await db.collection('groups').add({
                              'name': n,
                              'admin': me,
                              'members': [
                                me,
                                ...picked,
                              ],
                              'vc': '',
                              'time': FieldValue.serverTimestamp(),
                            });

                            if (dialogContext.mounted) {
                              Navigator.pop(dialogContext);
                            }

                            if (context.mounted) {
                              ScaffoldMessenger.of(context)
                                  .showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Group created successfully!',
                                  ),
                                ),
                              );
                            }
                          } catch (e) {
                            setS(() => creating = false);

                            if (context.mounted) {
                              ScaffoldMessenger.of(context)
                                  .showSnackBar(
                                SnackBar(
                                  content: Text(
                                    'Group creation failed: $e',
                                  ),
                                ),
                              );
                            }
                          }
                        },

                  label: const Text('Create Group'),
                ),
              ],
            );
          },
        );
      },
    );
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error: $e')),
      );
    }
  } finally {
    nameCtrl.dispose();
  }
}
