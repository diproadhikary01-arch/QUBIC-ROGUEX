
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';

import 'main.dart' show ChatView, kBg, kBlue, kCard;
import 'squad.dart';

// ================= FIRESTORE =================

final _fs = FirebaseFirestore.instance;

// ================= GROUP AVATAR =================

Widget groupAvatar(String photo, {double r = 22}) {
  ImageProvider? image;

  if (photo.isNotEmpty) {
    try {
      final bytes = base64Decode(photo);
      if (bytes.isNotEmpty) {
        image = MemoryImage(bytes);
      }
    } catch (_) {
      image = null;
    }
  }

  return Container(
    padding: const EdgeInsets.all(2),
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      border: Border.all(color: kBlue, width: 1.5),
    ),
    child: CircleAvatar(
      radius: r,
      backgroundColor: const Color(0xFF0F1E36),
      backgroundImage: image,
      child: image == null
          ? Icon(Icons.groups, color: kBlue, size: r)
          : null,
    ),
  );
}

// ================= OPEN DISCORD LINK =================

Future<void> openLink(BuildContext context, String link) async {
  final uri = Uri.tryParse(link.trim());

  if (uri == null ||
      (uri.scheme != 'https' && uri.scheme != 'http') ||
      uri.host.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('No valid VC link set yet. Ask the admin.'),
      ),
    );
    return;
  }

  try {
    final launched = await launchUrl(
      uri,
      mode: LaunchMode.externalApplication,
    );

    if (!launched && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open Discord link')),
      );
    }
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Link error: $e')),
      );
    }
  }
}

// ================= ASK VC LINK =================

Future<String?> askLink(
  BuildContext context,
  String current,
) async {
  final c = TextEditingController(text: current);

  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => AlertDialog(
      title: const Text('Discord VC link'),
      content: TextField(
        controller: c,
        autofocus: true,
        keyboardType: TextInputType.url,
        decoration: const InputDecoration(
          labelText: 'https://discord.gg/...',
          prefixIcon: Icon(Icons.link),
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

  final value = c.text.trim();
  c.dispose();

  if (ok != true) return null;

  final uri = Uri.tryParse(value);

  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host.isEmpty) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter a valid HTTPS link'),
        ),
      );
    }
    return null;
  }

  return value;
}

// ================= GROUP LIST =================

class GroupList extends StatelessWidget {
  const GroupList({super.key});

  @override
  Widget build(BuildContext context) {
    final me = FirebaseAuth.instance.currentUser?.uid;

    if (me == null) {
      return const Center(child: Text('Please sign in'));
    }

    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _fs.collection('groups').snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Center(
            child: Text('Could not load groups'),
          );
        }

        if (!snapshot.hasData) {
          return const Center(
            child: CircularProgressIndicator(),
          );
        }

        final docs = snapshot.data!.docs.toList();

        docs.sort((a, b) {
          final am =
              ((a.data()['members'] as List?) ?? []).contains(me);

          final bm =
              ((b.data()['members'] as List?) ?? []).contains(me);

          if (am == bm) return 0;

          return am ? -1 : 1;
        });

        if (docs.isEmpty) {
          return const Center(
            child: Text(
              'No groups yet',
              style: TextStyle(color: Colors.white54),
            ),
          );
        }

        return ListView.builder(
          padding: const EdgeInsets.all(14),
          itemCount: docs.length,
          itemBuilder: (context, index) {
            final d = docs[index];
            final g = d.data();

            final name = (g['name'] ?? 'Group').toString();
            final members = (g['members'] as List?) ?? [];
            final isMember = members.contains(me);

            return GestureDetector(
              onTap: () {
                if (!isMember) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Locked. Ask the group admin to add you.',
                      ),
                    ),
                  );
                  return;
                }

                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => GroupChat(d.id, name, g),
                  ),
                );
              },
              child: Opacity(
                opacity: isMember ? 1 : 0.55,
                child: Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: kCard,
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(
                      color: isMember
                          ? kBlue.withOpacity(0.6)
                          : Colors.white24,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: kBlue.withOpacity(0.10),
                        blurRadius: 10,
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      groupAvatar(
                        (g['photo'] ?? '').toString(),
                      ),

                      const SizedBox(width: 14),

                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              name,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Text(
                              isMember
                                  ? '${members.length} members'
                                  : 'Private group',
                              style: const TextStyle(
                                color: Colors.white54,
                              ),
                            ),
                          ],
                        ),
                      ),

                      Icon(
                        isMember
                            ? Icons.chevron_right
                            : Icons.lock,
                        color: isMember ? kBlue : Colors.white54,
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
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
  DocumentReference<Map<String, dynamic>> get ref =>
      _fs.collection('groups').doc(widget.id);

  // ================= RENAME GROUP =================

  Future<void> rename(String current) async {
    final c = TextEditingController(text: current);

    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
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
        await ref.update({'name': n});
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Rename failed: $e')),
          );
        }
      }
    }
  }

  // ================= CHANGE GROUP LOGO =================

  Future<void> pickLogo() async {
    try {
      final x = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 300,
        maxHeight: 300,
        imageQuality: 70,
      );

      if (x == null) return;

      final bytes = await x.readAsBytes();

      await ref.update({
        'photo': base64Encode(bytes),
      });

    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Logo update failed: $e')),
        );
      }
    }
  }

  // ================= GROUP UI =================

  @override
  Widget build(BuildContext context) {
    final me = FirebaseAuth.instance.currentUser?.uid ?? '';

    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: ref.snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasData && !snapshot.data!.exists) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) Navigator.of(context).maybePop();
          });

          return const Scaffold(
            body: Center(child: Text('Group deleted')),
          );
        }

        final g = snapshot.data?.data() ?? widget.data;

        final isAdmin = g['admin'] == me;

        final name = (g['name'] ?? widget.name).toString();

        final members = (g['members'] as List?) ?? [];

        final count = members.length;

        final vc = (g['vc'] ?? '').toString();

        return Scaffold(
          backgroundColor: kBg,
          resizeToAvoidBottomInset: true,

          appBar: AppBar(
            backgroundColor: const Color(0xFF06182E),
            titleSpacing: 0,

            title: Row(
              children: [
                GestureDetector(
                  onTap: isAdmin ? pickLogo : null,
                  child: groupAvatar(
                    (g['photo'] ?? '').toString(),
                    r: 18,
                  ),
                ),

                const SizedBox(width: 10),

                Expanded(
                  child: GestureDetector(
                    onTap: isAdmin ? () => rename(name) : null,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                name,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),

                            if (isAdmin)
                              const Padding(
                                padding: EdgeInsets.only(left: 6),
                                child: Icon(
                                  Icons.edit,
                                  size: 14,
                                  color: kBlue,
                                ),
                              ),
                          ],
                        ),

                        Text(
                          '$count members',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Colors.white54,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),

            actions: [
              IconButton(
                tooltip: 'Join Discord VC',
                icon: const Icon(
                  Icons.headset_mic,
                  color: kBlue,
                ),
                onPressed: () => openLink(context, vc),
              ),

              if (isAdmin)
                IconButton(
                  tooltip: 'Set VC link',
                  icon: const Icon(
                    Icons.link,
                    color: Colors.white70,
                  ),
                  onPressed: () async {
                    final v = await askLink(context, vc);

                    if (v != null) {
                      try {
                        await ref.update({'vc': v});
                      } catch (e) {
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('VC update failed: $e'),
                            ),
                          );
                        }
                      }
                    }
                  },
                ),

              IconButton(
                tooltip: 'Members',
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
                  SquadTools(
                    path: 'groups/${widget.id}',
                  ),

                Expanded(
                  child: ChatView(
                    'groups/${widget.id}',
                  ),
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
    List members,
  ) async {
    try {
      final users = await _fs.collection('users').get();

      final candidates = users.docs
          .where((u) => !members.contains(u.id))
          .toList();

      if (!context.mounted) return;

      showModalBottomSheet(
        context: context,
        backgroundColor: kCard,
        builder: (sheetContext) => SafeArea(
          child: candidates.isEmpty
              ? const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('Everyone is already in this group'),
                )
              : ListView(
                  shrinkWrap: true,
                  children: candidates.map((u) {
                    return ListTile(
                      leading: const Icon(
                        Icons.person_add,
                        color: kBlue,
                      ),

                      title: Text(
                        (u.data()['name'] ?? '?').toString(),
                      ),

                      onTap: () async {
                        try {
                          await _fs
                              .collection('groups')
                              .doc(id)
                              .update({
                            'members': FieldValue.arrayUnion([u.id]),
                          });

                          if (sheetContext.mounted) {
                            Navigator.pop(sheetContext);
                          }
                        } catch (e) {
                          if (sheetContext.mounted) {
                            ScaffoldMessenger.of(sheetContext).showSnackBar(
                              SnackBar(
                                content: Text('Could not add member: $e'),
                              ),
                            );
                          }
                        }
                      },
                    );
                  }).toList(),
                ),
        ),
      );
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not load users: $e')),
        );
      }
    }
  }

  // ================= CONFIRM ACTION =================

  Future<void> confirm(
    BuildContext context,
    String title,
    String ok,
    Future<void> Function() action,
  ) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(title),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Colors.redAccent,
            ),
            onPressed: () => Navigator.pop(d, true),
            child: Text(ok),
          ),
        ],
      ),
    );

    if (yes != true) return;

    try {
      await action();

      if (context.mounted) {
        Navigator.of(context).popUntil((r) => r.isFirst);
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Action failed: $e')),
        );
      }
    }
  }

  // ================= MEMBERS UI =================

  @override
  Widget build(BuildContext context) {
    final me = FirebaseAuth.instance.currentUser?.uid ?? '';

    final gref = _fs.collection('groups').doc(id);

    return Scaffold(
      backgroundColor: kBg,

      appBar: AppBar(
        backgroundColor: const Color(0xFF06182E),
        title: const Text('Members'),
      ),

      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: gref.snapshots(),
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(
              child: CircularProgressIndicator(),
            );
          }

          if (!snapshot.data!.exists) {
            return const Center(
              child: Text('Group not found'),
            );
          }

          final g = snapshot.data!.data()!;

          final members = List<String>.from(
            g['members'] ?? [],
          );

          final currentAdmin = g['admin'] == me;

          return ListView(
            children: [
              if (currentAdmin)
                ListTile(
                  leading: const Icon(
                    Icons.add_circle,
                    color: kBlue,
                  ),
                  title: const Text('Add member'),
                  onTap: () => addDialog(context, members),
                ),

              ...members.map((uid) {
                return FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                  future: _fs.collection('users').doc(uid).get(),
                  builder: (context, userSnapshot) {
                    final d = userSnapshot.data?.data() ?? {};

                    final name =
                        (d['name'] ?? 'Loading...').toString();

                    return ListTile(
                      leading: CircleAvatar(
                        backgroundColor: const Color(0xFF0F1E36),
                        child: Text(
                          name.isEmpty ? '?' : name[0].toUpperCase(),
                        ),
                      ),

                      title: Text(name),

                      subtitle: uid == g['admin']
                          ? const Text(
                              'Admin',
                              style: TextStyle(color: kGold),
                            )
                          : null,

                      trailing: currentAdmin && uid != me
                          ? IconButton(
                              icon: const Icon(
                                Icons.remove_circle,
                                color: Colors.redAccent,
                              ),
                              onPressed: () async {
                                try {
                                  await gref.update({
                                    'members': FieldValue.arrayRemove([uid]),
                                  });
                                } catch (e) {
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text('Remove failed: $e'),
                                      ),
                                    );
                                  }
                                }
                              },
                            )
                          : null,
                    );
                  },
                );
              }),

              const Divider(),

              if (!currentAdmin)
                ListTile(
                  leading: const Icon(
                    Icons.exit_to_app,
                    color: Colors.redAccent,
                  ),
                  title: const Text('Leave group'),
                  onTap: () => confirm(
                    context,
                    'Leave this group?',
                    'Leave',
                    () => gref.update({
                      'members': FieldValue.arrayRemove([me]),
                    }),
                  ),
                ),

              if (currentAdmin)
                ListTile(
                  leading: const Icon(
                    Icons.delete_forever,
                    color: Colors.redAccent,
                  ),
                  title: const Text('Delete group'),
                  onTap: () => confirm(
                    context,
                    'Delete this group for everyone?',
                    'Delete',
                    () => gref.delete(),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

// ================= CREATE PRIVATE GROUP =================

Future<void> createGroupDialog(BuildContext context) async {
  final me = FirebaseAuth.instance.currentUser?.uid;

  if (me == null) return;

  final nameCtrl = TextEditingController();

  try {
    final users = await _fs.collection('users').get();

    final others = users.docs
        .where((u) => u.id != me)
        .toList();

    if (!context.mounted) {
      nameCtrl.dispose();
      return;
    }

    final picked = <String>{};

    await showDialog(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: const Text('New private group'),

          content: SizedBox(
            width: double.maxFinite,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  maxLength: 30,
                  decoration: const InputDecoration(
                    labelText: 'Group name',
                    prefixIcon: Icon(Icons.groups),
                  ),
                ),

                const SizedBox(height: 10),

                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Select members',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),

                const SizedBox(height: 8),

                SizedBox(
                  height: 250,
                  child: others.isEmpty
                      ? const Center(
                          child: Text('No other users available'),
                        )
                      : ListView.builder(
                          itemCount: others.length,
                          itemBuilder: (context, index) {
                            final u = others[index];

                            final name =
                                (u.data()['name'] ?? '?').toString();

                            return CheckboxListTile(
                              value: picked.contains(u.id),
                              title: Text(name),
                              activeColor: kBlue,
                              controlAffinity:
                                  ListTileControlAffinity.leading,
                              onChanged: (value) {
                                setS(() {
                                  if (value == true) {
                                    picked.add(u.id);
                                  } else {
                                    picked.remove(u.id);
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
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),

            FilledButton.icon(
              icon: const Icon(Icons.group_add),
              label: const Text('Create'),

              onPressed: () async {
                final n = nameCtrl.text.trim();

                if (n.isEmpty) {
                  ScaffoldMessenger.of(ctx).showSnackBar(
                    const SnackBar(
                      content: Text('Enter a group name'),
                    ),
                  );
                  return;
                }

                try {
                  await _fs.collection('groups').add({
                    'name': n,
                    'admin': me,
                    'members': [me, ...picked],
                    'photo': '',
                    'vc': '',
                    'time': FieldValue.serverTimestamp(),
                  });

                  if (ctx.mounted) {
                    Navigator.pop(ctx);
                  }

                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Group created successfully'),
                      ),
                    );
                  }
                } catch (e) {
                  if (ctx.mounted) {
                    ScaffoldMessenger.of(ctx).showSnackBar(
                      SnackBar(
                        content: Text('Group creation failed: $e'),
                      ),
                    );
                  }
                }
              },
            ),
          ],
        ),
      ),
    );
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not load users: $e')),
      );
    }
  } finally {
    nameCtrl.dispose();
  }
}
