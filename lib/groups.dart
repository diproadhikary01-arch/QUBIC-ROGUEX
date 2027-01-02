import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';
import 'main.dart';
import 'chat_info.dart';
import 'call.dart';
import 'drafts.dart';
import 'player_details.dart';
import 'leaderboard.dart' show adminStream;

final _fs = FirebaseFirestore.instance;

// Decoded logos are kept, so they do not flash black on every rebuild
final _logos = <String, ImageProvider>{};

ImageProvider? logoImage(String photo) {
  if (photo.isEmpty) return null;
  try {
    return _logos[photo] ??= MemoryImage(base64Decode(photo));
  } catch (_) {
    return null;
  }
}

Widget groupAvatar(String photo, {double r = 22}) {
  final image = logoImage(photo);
  return CircleAvatar(
    radius: r,
    backgroundColor: const Color(0xFF0F1E36),
    backgroundImage: image,
    child: image == null ? Icon(Icons.groups, color: kBlue, size: r) : null,
  );
}

Future<void> openLink(BuildContext context, String link) async {
  final uri = Uri.tryParse(link);
  if (uri == null || !link.startsWith('http')) {
    ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No VC link set yet. Ask the admin.')));
    return;
  }
  await launchUrl(uri, mode: LaunchMode.externalApplication);
}

Future<String?> askLink(BuildContext context, String current) async {
  final c = TextEditingController(text: current);
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => AlertDialog(
      title: const Text('Discord VC link'),
      content: TextField(
          controller: c,
          autofocus: true,
          decoration:
              const InputDecoration(labelText: 'https://discord.gg/...')),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(d, false),
            child: const Text('Cancel')),
        FilledButton(
            onPressed: () => Navigator.pop(d, true),
            child: const Text('Save')),
      ],
    ),
  );
  final v = c.text.trim();
  c.dispose();
  return ok == true ? v : null;
}

// ================= GENERAL CHAT =================

class GeneralChat extends StatelessWidget {
  const GeneralChat({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _fs.collection('config').doc('squadvc').snapshots(),
      builder: (c, s) {
        final link = (s.data?.data()?['link'] ?? '').toString();
        return Column(children: [
          Container(
            padding: const EdgeInsets.fromLTRB(14, 6, 4, 6),
            decoration: BoxDecoration(
              color: kBg,
              border:
                  Border(bottom: BorderSide(color: kBlue.withOpacity(0.25))),
            ),
            child: Row(children: [
              // Tapping the logo or name opens the chat details
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const ChatInfoPage(
                        chatId: 'squad_room',
                        title: 'General Chat',
                        photo: CircleAvatar(
                            radius: 56,
                            backgroundColor: Colors.black,
                            backgroundImage: AssetImage('assets/icon.png')),
                      ),
                    ),
                  ),
                  child: Row(children: [
              Container(
                width: 34,
                height: 34,
                margin: const EdgeInsets.only(right: 10),
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.black,
                  border: Border.all(color: kBlue, width: 2),
                ),
                child: ClipOval(child: Image.asset('assets/icon.png')),
              ),
              const Flexible(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('GENERAL CHAT',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w800)),
                    ]),
              ),
                  ]),
                ),
              ),
              const CallButtons(
                  chatId: 'squad_room', title: 'General Chat', menu: true),
              IconButton(
                tooltip: 'Join Discord VC',
                icon: const Icon(Icons.headset_mic, color: kBlue),
                onPressed: () => openLink(context, link),
              ),
              StreamBuilder<bool>(
                stream: adminStream(),
                builder: (c, a) => a.data == true
                    ? IconButton(
                        tooltip: 'Set VC link',
                        icon: const Icon(Icons.link, color: Colors.white70),
                        onPressed: () async {
                          final v = await askLink(context, link);
                          if (v != null) {
                            await _fs
                                .collection('config')
                                .doc('squadvc')
                                .set({'link': v});
                          }
                        },
                      )
                    : const SizedBox.shrink(),
              ),
            ]),
          ),
          const CallBanner('squad_room', 'General Chat'),
          const Expanded(child: ChatView('squad_room', compact: true)),
        ]);
      },
    );
  }
}

// ================= PRIVATE TAB =================

class PrivateTab extends StatelessWidget {
  const PrivateTab({super.key});

  Widget _actionCard({
    required IconData icon,
    required String title,
    required String sub,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          height: 172,
          padding: const EdgeInsets.fromLTRB(12, 14, 12, 10),
          decoration: BoxDecoration(
            gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF112C57), Color(0xFF0A1424)]),
            borderRadius: BorderRadius.circular(26),
            border: Border.all(color: const Color(0xFFFFC94A).withOpacity(0.28)),
            boxShadow: [
              BoxShadow(
                  color: kBlue.withOpacity(0.18),
                  blurRadius: 18,
                  offset: const Offset(0, 8)),
            ],
          ),
          child: Column(children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: const Color(0xFF0A1830),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: kBlue.withOpacity(0.25)),
              ),
              child: Icon(icon, color: const Color(0xFFFFC94A), size: 34),
            ),
            const SizedBox(height: 8),
            Text(title,
                textAlign: TextAlign.center,
                maxLines: 2,
                style: const TextStyle(
                    fontSize: 15, fontWeight: FontWeight.w800, height: 1.15)),
            const SizedBox(height: 3),
            Text(sub,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white54, fontSize: 11)),
            const Spacer(),
            Align(
              alignment: Alignment.bottomRight,
              child: Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xFF0A1830),
                  border: Border.all(color: kBlue.withOpacity(0.3)),
                ),
                child: const Icon(Icons.chevron_right, color: kBlue, size: 20),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final me = FirebaseAuth.instance.currentUser!.uid;
    return Stack(children: [
      Column(children: [
        const Header('Private', 'Your private groups'),
        const InboxCalls(groups: true),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 0),
          child: Row(children: [
            _actionCard(
              icon: Icons.groups,
              title: 'Create Private Group',
              sub: 'Start a new group',
              onTap: () => createGroupDialog(context),
            ),
            const SizedBox(width: 12),
            _actionCard(
              icon: Icons.badge,
              title: 'Player Database',
              sub: 'View player details',
              onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => const PlayerDetailsPage())),
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 6),
          child: Row(children: [
            Expanded(
                child: Container(
                    height: 1, color: kBlue.withOpacity(0.35))),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 12),
              child: Text('//',
                  style: TextStyle(
                      color: kBlue,
                      fontSize: 24,
                      fontWeight: FontWeight.w900,
                      fontStyle: FontStyle.italic)),
            ),
            Expanded(
                child: Container(
                    height: 1, color: kBlue.withOpacity(0.35))),
          ]),
        ),
        Expanded(
          child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: _fs.collection('groups').snapshots(),
            builder: (c, s) {
              if (s.hasError) {
                return const Center(child: Text('Could not load groups'));
              }
              if (!s.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final docs = s.data!.docs.toList();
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
                    child: Text('No groups yet',
                        style: TextStyle(color: Colors.white54)));
              }
              return ListView(
                padding: const EdgeInsets.fromLTRB(14, 6, 14, 14),
                children: docs.map((d) {
                  final g = d.data();
                  final n = (g['name'] ?? 'Group').toString();
                  final members = (g['members'] as List?) ?? [];
                  final isMember = members.contains(me);
                  final photo = (g['photo'] ?? '').toString();
                  final logo = logoImage(photo);
                  return GestureDetector(
                    onTap: () {
                      if (!isMember) {
                        ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                                content: Text(
                                    'Locked. Ask the group admin to add you.')));
                        return;
                      }
                      Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (_) => GroupChat(d.id, n, g)));
                    },
                    child: Opacity(
                      opacity: isMember ? 1 : 0.55,
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF112C57), Color(0xFF0A1424)]),
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(
                              color: isMember
                                  ? const Color(0xFFFFC94A).withOpacity(0.28)
                                  : Colors.white24,
                              width: 1.2),
                        ),
                        child: Row(children: [
                          Container(
                            width: 56,
                            height: 56,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: Colors.black,
                              image: logo == null
                                  ? null
                                  : DecorationImage(
                                      image: logo, fit: BoxFit.cover),
                            ),
                            child: logo == null
                                ? const Icon(Icons.groups,
                                    color: kBlue, size: 28)
                                : null,
                          ),
                          Container(
                            width: 1,
                            height: 44,
                            margin:
                                const EdgeInsets.symmetric(horizontal: 14),
                            color: Colors.white12,
                          ),
                          Expanded(
                            child: Column(
                                crossAxisAlignment:
                                    CrossAxisAlignment.start,
                                children: [
                                  Text(n,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                          fontSize: 18,
                                          fontWeight: FontWeight.w800)),
                                  const SizedBox(height: 4),
                                  Row(children: [
                                    const Icon(Icons.groups,
                                        size: 16, color: kBlue),
                                    const SizedBox(width: 6),
                                    Text(
                                        isMember
                                            ? '${members.length} MEMBERS'
                                            : 'PRIVATE GROUP',
                                        style: const TextStyle(
                                            color: Colors.white60,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            letterSpacing: 0.5)),
                                  ]),
                                  if (isMember)
                                    ValueListenableBuilder<Map<String, String>>(
                                      valueListenable: drafts,
                                      builder: (context, _, __) {
                                        final draft = draftOf('groups/${d.id}')
                                            .replaceAll('\n', ' ');
                                        if (draft.isEmpty) {
                                          return const SizedBox.shrink();
                                        }
                                        return Text('Draft: $draft',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                                color: Colors.redAccent,
                                                fontSize: 12));
                                      },
                                    ),
                                ]),
                          ),
                          Icon(
                              isMember ? Icons.chevron_right : Icons.lock,
                              color: isMember ? kBlue : Colors.white54,
                              size: isMember ? 30 : 22),
                        ]),
                      ),
                    ),
                  );
                }).toList(),
              );
            },
          ),
        ),
      ]),
    ]);
  }
}

// ================= GROUP CHAT =================

class GroupChat extends StatefulWidget {
  final String id;
  final String name;
  final Map<String, dynamic> data;
  const GroupChat(this.id, this.name, this.data, {super.key});

  @override
  State<GroupChat> createState() => _GroupChatState();
}

class _GroupChatState extends State<GroupChat> {
  DocumentReference<Map<String, dynamic>> get ref =>
      _fs.collection('groups').doc(widget.id);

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
            decoration: const InputDecoration(labelText: 'Group name')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(d, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(d, true),
              child: const Text('Save')),
        ],
      ),
    );
    final n = c.text.trim();
    c.dispose();
    if (ok == true && n.isNotEmpty) await ref.update({'name': n});
  }

  Future<void> pickLogo() async {
    final x = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 300,
        maxHeight: 300,
        imageQuality: 70);
    if (x == null) return;
    final bytes = await x.readAsBytes();
    await ref.update({'photo': base64Encode(bytes)});
  }

  void openInfo(String name) => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ChatInfoPage(
            chatId: 'groups/${widget.id}',
            title: name,
            groupId: widget.id,
            onRename: rename,
            onPhoto: pickLogo,
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final me = FirebaseAuth.instance.currentUser!.uid;
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: ref.snapshots(),
      builder: (c, s) {
        if (s.hasData && !s.data!.exists) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) Navigator.of(context).maybePop();
          });
        }
        final g = s.data?.data() ?? widget.data;
        final isAdmin = g['admin'] == me;
        final name = (g['name'] ?? widget.name).toString();
        final count = ((g['members'] as List?) ?? []).length;
        final vc = (g['vc'] ?? '').toString();
        return Scaffold(
          backgroundColor: kBg,
          resizeToAvoidBottomInset: true,
          appBar: AppBar(
            backgroundColor: kBg,
            titleSpacing: 0,
            title: Row(children: [
              GestureDetector(
                onTap: () => openInfo(name),
                child: groupAvatar((g['photo'] ?? '').toString(), r: 18),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: GestureDetector(
                  onTap: () => openInfo(name),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          Flexible(
                              child: Text(name,
                                  overflow: TextOverflow.ellipsis)),
                        ]),
                        Text('$count members',
                            style: const TextStyle(
                                fontSize: 12, color: Colors.white54)),
                      ]),
                ),
              ),
            ]),
            actions: [
              CallButtons(
                  chatId: 'groups/${widget.id}', title: name, menu: true),
              IconButton(
                tooltip: 'Join Discord VC',
                icon: const Icon(Icons.headset_mic, color: kBlue),
                onPressed: () => openLink(context, vc),
              ),
              if (isAdmin)
                IconButton(
                  tooltip: 'Set VC link',
                  icon: const Icon(Icons.link, color: Colors.white70),
                  onPressed: () async {
                    final v = await askLink(context, vc);
                    if (v != null) await ref.update({'vc': v});
                  },
                ),
              IconButton(
                icon: const Icon(Icons.group, color: kBlue),
                onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => MembersPage(widget.id, isAdmin))),
              ),
            ],
          ),
          body: SafeArea(
            child: Column(children: [
              CallBanner('groups/${widget.id}', name),
              Expanded(child: ChatView('groups/${widget.id}')),
            ]),
          ),
        );
      },
    );
  }
}

// ================= MEMBERS =================

class MembersPage extends StatelessWidget {
  final String id;
  final bool isAdmin;
  const MembersPage(this.id, this.isAdmin, {super.key});

  Future<void> addDialog(BuildContext context, List members) async {
    final users = await _fs.collection('users').get();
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
                child: Text('Everyone is already in this group'))
            : ListView(
                shrinkWrap: true,
                children: candidates.map((u) {
                  return ListTile(
                    leading: const Icon(Icons.person_add, color: kBlue),
                    title: Text((u.data()['name'] ?? '?').toString()),
                    onTap: () async {
                      await _fs.collection('groups').doc(id).update({
                        'members': FieldValue.arrayUnion([u.id])
                      });
                      if (context.mounted) Navigator.pop(context);
                    },
                  );
                }).toList(),
              ),
      ),
    );
  }

  Future<void> confirm(BuildContext context, String title, String ok,
      Future<void> Function() action) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(title),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(d, false),
              child: const Text('Cancel')),
          FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
              onPressed: () => Navigator.pop(d, true),
              child: Text(ok)),
        ],
      ),
    );
    if (yes == true) {
      try {
        await action();
        if (context.mounted) {
          Navigator.of(context).popUntil((r) => r.isFirst);
        }
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text('Failed: $e')));
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = FirebaseAuth.instance.currentUser!.uid;
    final gref = _fs.collection('groups').doc(id);
    return Scaffold(
      backgroundColor: kBg,
      appBar: AppBar(
          backgroundColor: kBg,
          title: const Text('Members')),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: gref.snapshots(),
        builder: (c, s) {
          if (!s.hasData || !s.data!.exists) {
            return const Center(child: CircularProgressIndicator());
          }
          final g = s.data!.data()!;
          final members = List<String>.from(g['members'] ?? []);
          return ListView(children: [
            if (isAdmin)
              ListTile(
                leading: const Icon(Icons.add_circle, color: kBlue),
                title: const Text('Add member'),
                onTap: () => addDialog(context, members),
              ),
            ...members.map((uid) => FutureBuilder<DocumentSnapshot>(
                  future: _fs.collection('users').doc(uid).get(),
                  builder: (c, us) {
                    final d =
                        (us.data?.data() as Map<String, dynamic>?) ?? {};
                    return ListTile(
                      leading:
                          const Icon(Icons.person, color: Colors.white70),
                      title: Text((d['name'] ?? '...').toString()),
                      subtitle: (isAdmin && uid == g['admin'])
                          ? const Text('Admin (you)')
                          : null,
                      trailing: (isAdmin && uid != me)
                          ? IconButton(
                              icon: const Icon(Icons.remove_circle,
                                  color: Colors.redAccent),
                              onPressed: () => gref.update({
                                'members': FieldValue.arrayRemove([uid])
                              }),
                            )
                          : null,
                    );
                  },
                )),
            const Divider(),
            if (!isAdmin)
              ListTile(
                leading:
                    const Icon(Icons.exit_to_app, color: Colors.redAccent),
                title: const Text('Leave group'),
                onTap: () => confirm(context, 'Leave this group?', 'Leave',
                    () => gref.update({
                          'members': FieldValue.arrayRemove([me])
                        })),
              ),
            if (isAdmin)
              ListTile(
                leading: const Icon(Icons.delete_forever,
                    color: Colors.redAccent),
                title: const Text('Delete group'),
                onTap: () => confirm(context, 'Delete this group for everyone?',
                    'Delete', () => gref.delete()),
              ),
          ]);
        },
      ),
    );
  }
}

// ================= CREATE =================

Future<void> createGroupDialog(BuildContext context) async {
  final me = FirebaseAuth.instance.currentUser!.uid;
  final nameCtrl = TextEditingController();
  var creating = false;
  final users = await _fs.collection('users').get();
  final others = users.docs.where((u) => u.id != me).toList();
  final picked = <String>{};
  if (!context.mounted) return;
  await showDialog(
    context: context,
    builder: (_) => StatefulBuilder(
      builder: (ctx, setS) => AlertDialog(
        title: const Text('New private group'),
        content: SizedBox(
          width: double.maxFinite,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
                controller: nameCtrl,
                decoration: InputDecoration(
                    labelText: 'Group name',
                    prefixIcon: const Icon(Icons.group),
                    filled: true,
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(18)))),
            const SizedBox(height: 10),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: others.map((u) {
                  final label = (u.data()['name'] ?? '?').toString();
                  return CheckboxListTile(
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16)),
                    selected: picked.contains(u.id),
                    selectedTileColor: const Color(0xFF15427F),
                    secondary: CircleAvatar(
                      backgroundColor: const Color(0xFF1E90FF),
                      child: Text(label.isEmpty
                          ? '?'
                          : String.fromCharCode(label.runes.first)
                              .toUpperCase()),
                    ),
                    value: picked.contains(u.id),
                    title: Text((u.data()['name'] ?? '?').toString()),
                    onChanged: (v) => setS(() {
                      v == true ? picked.add(u.id) : picked.remove(u.id);
                    }),
                  );
                }).toList(),
              ),
            ),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              final n = nameCtrl.text.trim();
              if (n.isEmpty || creating) return;
              creating = true; // a second tap must not make a second group
              try {
                await _fs.collection('groups').add({
                  'name': n,
                  'admin': me,
                  'members': [me, ...picked],
                  'time': FieldValue.serverTimestamp(),
                });
                if (ctx.mounted) Navigator.pop(ctx);
              } catch (e) {
                creating = false;
                if (ctx.mounted) {
                  ScaffoldMessenger.maybeOf(ctx)?.showSnackBar(
          SnackBar(content: Text('Could not create the group: $e')));
                }
              }
            },
            child: const Text('Create'),
          ),
        ],
      ),
    ),
  );
  nameCtrl.dispose();
}
