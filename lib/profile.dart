import 'main.dart' show avatar;
import 'staff.dart' show ownerStream;
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:image_picker/image_picker.dart';
import 'update.dart';
import 'notify.dart';
import 'badges.dart';
import 'reset.dart';

const _blue = Color(0xFF4C8DD9);
final _fa = FirebaseAuth.instance;
final _fs = FirebaseFirestore.instance;

Widget _glow(Widget child,
    {Color color = _blue, EdgeInsets pad = const EdgeInsets.all(14)}) {
  return Container(
    margin: const EdgeInsets.only(bottom: 14),
    padding: pad,
    decoration: BoxDecoration(
      color: const Color(0xFF070D18),
      borderRadius: BorderRadius.circular(26),
      border: Border.all(color: color.withOpacity(0.3), width: 1.2),
    ),
    child: child,
  );
}

class Profile extends StatelessWidget {
  const Profile({super.key});

  static const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
  ];

  Future<void> pickPhoto(BuildContext context) async {
    final x = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 300,
        maxHeight: 300,
        imageQuality: 70);
    if (x == null) return;
    final bytes = await x.readAsBytes();
    await _fs
        .collection('users')
        .doc(_fa.currentUser!.uid)
        .set({'photo': base64Encode(bytes)}, SetOptions(merge: true));
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Photo updated')));
    }
  }

  static const _gold = Color(0xFFFFC94A);

  // One line inside a menu group
  Widget tile(IconData icon, String title, String sub, VoidCallback onTap,
      {Color color = _blue}) {
    return ListTile(
      onTap: onTap,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
      leading: Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          color: color.withOpacity(0.14),
          borderRadius: BorderRadius.circular(13),
        ),
        child: Icon(icon, color: color, size: 22),
      ),
      title: Text(title,
          style: TextStyle(
              color: color == _blue ? Colors.white : color,
              fontSize: 15,
              fontWeight: FontWeight.w600)),
      subtitle: Text(sub,
          style: const TextStyle(color: Colors.white54, fontSize: 12)),
      trailing: const Icon(Icons.chevron_right, color: Colors.white30),
    );
  }

  // A titled card that holds several menu lines
  Widget group(String label, List<Widget> lines) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(6, 18, 0, 8),
        child: Text(label,
            style: const TextStyle(
                color: _gold,
                fontSize: 11,
                letterSpacing: 2,
                fontWeight: FontWeight.bold)),
      ),
      Material(
        color: const Color(0xFF0A1424),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: Colors.white.withOpacity(0.07)),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(children: lines),
      ),
    ]);
  }

  // A small box for role, join date and squad
  Widget stat(IconData icon, String value, String label,
      [VoidCallback? onTap]) {
    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Column(children: [
          Icon(icon, color: _gold, size: 22),
          const SizedBox(height: 6),
          Text(value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style:
                  const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
          Text(label,
              style: const TextStyle(color: Colors.white54, fontSize: 11)),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final u = _fa.currentUser!;
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _fs.collection('users').doc(u.uid).snapshots(),
      builder: (c, s) {
        final d = s.data?.data() ?? {};
        final name = (d['name'] ?? u.displayName ?? 'Player').toString();
        final handle = (d['handle'] ?? '').toString();
        final photo = (d['photo'] ?? '').toString();
        final role = (d['role'] ?? '').toString();
        final staff = (d['staff'] ?? '').toString();
        final code = 'QRX${u.uid.substring(0, 4).toUpperCase()}';
        final j = u.metadata.creationTime;
        final joined =
            j == null ? '-' : '${months[j.month - 1]} ${j.day}, ${j.year}';

        final hero = Container(
          padding: const EdgeInsets.fromLTRB(16, 22, 16, 18),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(30),
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF0E3470), Color(0xFF0A1424)],
            ),
            border: Border.all(color: _gold.withOpacity(0.35)),
            boxShadow: [
              BoxShadow(
                  color: _blue.withOpacity(0.25),
                  blurRadius: 28,
                  offset: const Offset(0, 10)),
            ],
          ),
          child: Column(children: [
            Stack(alignment: Alignment.topCenter, children: [
              // Badges stay in the top left corner
              Positioned(left: 0, top: 0, child: ProfileBadges(u.uid)),
              Center(
                  child: Stack(clipBehavior: Clip.none, children: [
              Container(
                width: 128,
                height: 128,
                padding: const EdgeInsets.all(3),
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: SweepGradient(
                      colors: [
                    Color(0xFF4C8DD9),
                    Color(0xFF6EC1FF),
                    Color(0xFF4C8DD9)
                  ]),
                ),
                child: ClipOval(
                  child: photo.isEmpty
                      ? Image.asset('assets/icon.png', fit: BoxFit.cover)
                      : Image.memory(base64Decode(photo),
                          fit: BoxFit.cover, gaplessPlayback: true),
                ),
              ),
              Positioned(
                right: 0,
                bottom: 2,
                child: GestureDetector(
                  onTap: () => pickPhoto(context),
                  child: const CircleAvatar(
                    radius: 17,
                    backgroundColor: _blue,
                    child: Icon(Icons.camera_alt,
                        color: Colors.white, size: 18),
                  ),
                ),
              ),
            ])),
            ]),
            const SizedBox(height: 12),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Flexible(
                child: Text(name,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 25, fontWeight: FontWeight.w800)),
              ),
              const SizedBox(width: 6),
              const Icon(Icons.verified, color: _blue, size: 22),
            ]),
            if (handle.isNotEmpty)
              Text('@$handle',
                  style: const TextStyle(color: Colors.white60)),
            const SizedBox(height: 8),
            ActionChip(
              avatar: const Icon(Icons.copy, color: _gold, size: 16),
              label: Text('UID : $code'),
              backgroundColor: Colors.black26,
              shape: StadiumBorder(
                  side: BorderSide(color: _gold.withOpacity(0.35))),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: code));
                ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('UID copied')));
              },
            ),
            const Divider(height: 28, color: Colors.white12),
            Row(children: [
              stat(
                  Icons.workspace_premium,
                  staff == 'owner'
                      ? 'OWNER'
                      : staff == 'admin'
                          ? 'ADMIN'
                          : (role.isEmpty ? 'Member' : role),
                  'Role'),
              stat(Icons.calendar_month, joined, 'Joined'),
              Expanded(
                child: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                  stream: _fs.collection('squad').doc('info').snapshots(),
                  builder: (_, snap) {
                    final squad =
                        (snap.data?.data()?['name'] ?? '').toString();
                    return Row(children: [
                      stat(Icons.shield, squad.isEmpty ? 'My Squad' : squad,
                          'Squad', () {
                        Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (_) => const MySquad()));
                      }),
                    ]);
                  },
                ),
              ),
            ]),
          ]),
        );

        return Container(
          // Same colour as the top bar
          color: const Color(0xFF031428),
          child: ListView(padding: const EdgeInsets.all(16), children: [
            hero,
            const SizedBox(height: 10),
            BadgePicker(u.uid),
            group('ACCOUNT', [
              tile(Icons.person, 'Edit Profile', 'Update your information',
                  () {
                Navigator.push(context,
                    MaterialPageRoute(builder: (_) => const EditProfile()));
              }),
              tile(Icons.lock, 'Change Password', 'Keep your account secure',
                  () {
                Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => ResetPassword(email: u.email!)));
              }),
              if (staff == 'owner')
                tile(Icons.person_remove, 'Delete Accounts',
                    'Only the Owner can remove players', () {
                  Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const ManageAccounts()));
                }, color: Colors.redAccent),
            ]),
            group('SUPPORT', [
              expandable(Icons.headset_mic, 'Help & Support',
                  'Get help whenever you need', const [
                'Message the Owner or an Admin from your Inbox.',
                'Forgot your password? Use "Forgot Password" on the login screen.',
                'No notifications? Allow them in phone settings and set battery use to No restrictions.',
                'App problem? Use "Check for Updates" first.',
              ]),
              tile(Icons.system_update, 'Check for Updates',
                  'Make sure you have the latest version', () {
                checkForUpdate(context, manual: true);
              }),
              expandable(Icons.info_outline, 'About QUBIC ROGUEX',
                  'Know more about our team', const [
                'A gaming messenger built for our Free Fire squad.',
                'Chat, call, plan matches on the map and keep track of every Booyah.',
                'Together We Rise.',
              ]),
            ]),
            const SizedBox(height: 18),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.redAccent,
                side: BorderSide(color: Colors.redAccent.withOpacity(0.5)),
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              icon: const Icon(Icons.logout),
              label: const Text('Logout'),
              onPressed: () async {
                await clearPushToken();
                stopNotifications();
                if (!context.mounted) return;
                Navigator.of(context).popUntil((r) => r.isFirst);
                await _fa.signOut();
              },
            ),
            const SizedBox(height: 20),
            const Center(
              child: Text('Q U B I C   R O G U E X',
                  style: TextStyle(
                      color: Colors.white38,
                      letterSpacing: 3,
                      fontWeight: FontWeight.bold)),
            ),
          ]),
        );
      },
    );
  }
}

class EditProfile extends StatefulWidget {
  const EditProfile({super.key});
  @override
  State<EditProfile> createState() => _EditProfileState();
}

class _EditProfileState extends State<EditProfile> {
  final name = TextEditingController();
  final handle = TextEditingController();
  final ffUid = TextEditingController();
  String? role;
  bool isAppAdmin = false;
  bool loaded = false;
  final roles = ['Rusher', '2nd Rusher', 'Sniper', 'Supporter', 'Bomber', 'IGL'];

  @override
  void initState() {
    super.initState();
    final u = _fa.currentUser!;
    name.text = u.displayName ?? '';
    ownerStream().first.then((v) {
      if (mounted) setState(() => isAppAdmin = v);
    });
    _fs.collection('users').doc(u.uid).get().then((d) {
      final m = d.data();
      if (!mounted) return;
      if (m == null) {
        setState(() => loaded = true);
        return;
      }
      setState(() {
        loaded = true;
        handle.text = (m['handle'] ?? '').toString();
        ffUid.text = (m['ffUid'] ?? '').toString();
        final st = (m['staff'] ?? '').toString();
        role = st == 'owner'
            ? 'OWNER'
            : st == 'admin'
                ? 'ADMIN'
                : (roles.contains(m['role']) ? m['role'] : null);
      });
    });
  }

  Future<void> save() async {
    final u = _fa.currentUser!;
    await u.updateDisplayName(name.text.trim());
    await _fs.collection('users').doc(u.uid).set({
      'name': name.text.trim(),
      'email': u.email ?? '',
      'handle': handle.text.trim(),
      'ffUid': ffUid.text.trim(),
      if (role != 'OWNER' && role != 'ADMIN') 'role': role ?? '',
      if (isAppAdmin)
        'staff': role == 'OWNER'
            ? 'owner'
            : role == 'ADMIN'
                ? 'admin'
                : '',
    }, SetOptions(merge: true));
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Edit Profile')),
      body: ListView(padding: const EdgeInsets.all(18), children: [
        Center(
          child: Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: _blueFill,
              boxShadow: [
                BoxShadow(
                    color: const Color(0xFF4C8DD9).withOpacity(0.45),
                    blurRadius: 22),
              ],
            ),
            child: const Icon(Icons.manage_accounts,
                size: 46, color: Colors.white),
          ),
        ),
        const SizedBox(height: 24),
        TextField(
            controller: name,
            decoration: _deco('Full name', Icons.person)),
        const SizedBox(height: 12),
        TextField(
            controller: handle,
            decoration: _deco('Username (without @)', Icons.alternate_email)),
        const SizedBox(height: 12),
        TextField(
            controller: ffUid,
            keyboardType: TextInputType.number,
            decoration: _deco('Free Fire UID', Icons.sports_esports)),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
            value: role,
            decoration: _deco('Squad role', Icons.military_tech),
            items: [
              ...roles,
              if (isAppAdmin || role == 'ADMIN') 'ADMIN',
              if (isAppAdmin || role == 'OWNER') 'OWNER',
            ].map((r) => DropdownMenuItem(value: r, child: Text(r))).toList(),
            onChanged: (v) => setState(() => role = v)),
        const SizedBox(height: 20),
        DecoratedBox(
          decoration: BoxDecoration(
              gradient: _blueFill, borderRadius: BorderRadius.circular(30)),
          child: FilledButton(
              style: FilledButton.styleFrom(
                  backgroundColor: Colors.transparent,
                  foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(54)),
              onPressed: loaded ? save : null,
              child: const Text('Save changes')),
        ),
      ]),
    );
  }
}

class MySquad extends StatefulWidget {
  const MySquad({super.key});
  @override
  State<MySquad> createState() => _MySquadState();
}

class _MySquadState extends State<MySquad> {
  final c = TextEditingController();
  final doc = _fs.collection('squad').doc('info');
  bool loaded = false;

  @override
  void initState() {
    super.initState();
    doc.get().then((d) {
      if (!mounted) return;
      setState(() {
        c.text = (d.data()?['name'] ?? '').toString();
        loaded = true;
      });
    });
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  bool saving = false;

  Future<void> save() async {
    if (saving) return;
    saving = true;
    final messenger = ScaffoldMessenger.of(context);
    FocusScope.of(context).unfocus();
    String message = 'Squad saved';
    try {
      await doc.set({'name': c.text.trim()}, SetOptions(merge: true)).timeout(
          const Duration(seconds: 12));
    } on FirebaseException catch (e) {
      message = e.code == 'permission-denied'
          ? 'Not saved: the database rules do not allow this account'
          : 'Not saved: ${e.code}';
    } catch (e) {
      message = 'Not saved: check your internet';
    }
    saving = false;
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('My Squad')),
      body: !loaded
          ? const Center(child: CircularProgressIndicator())
          : Padding(
              padding: const EdgeInsets.all(16),
              child: Column(children: [
                TextField(
                    controller: c,
                    maxLength: 30,
                    decoration: _deco('Squad name', Icons.shield)),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                      onPressed: save, child: const Text('Save')),
                ),
              ]),
            ),
    );
  }
}

// ================= OWNER: DELETE ACCOUNTS =================

class ManageAccounts extends StatelessWidget {
  const ManageAccounts({super.key});

  Future<void> remove(BuildContext context, String uid, String name) async {
    final messenger = ScaffoldMessenger.of(context);
    final yes = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text('Delete $name?'),
        content: const Text(
            'The profile will be removed for ever. This cannot be undone.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(d, false),
              child: const Text('Cancel')),
          FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
              onPressed: () => Navigator.pop(d, true),
              child: const Text('Delete')),
        ],
      ),
    );
    if (yes != true) return;

    try {
      // Take the player out of every private group first
      final groups = await _fs
          .collection('groups')
          .where('members', arrayContains: uid)
          .get();
      for (final g in groups.docs) {
        await g.reference.update({
          'members': FieldValue.arrayRemove([uid]),
          // The Owner takes over groups this player was admin of
          if (g.data()['admin'] == uid) 'admin': _fa.currentUser!.uid,
        });
      }
      await _fs.collection('users').doc(uid).delete();
      messenger.showSnackBar(SnackBar(content: Text('$name deleted')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Could not delete: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = _fa.currentUser!.uid;
    return Scaffold(
      appBar: AppBar(title: const Text('Delete Accounts')),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _fs.collection('users').snapshots(),
        builder: (context, s) {
          if (s.hasError) {
            return const Center(child: Text('Could not load players'));
          }
          if (!s.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          // The Owner's own account is never in this list
          final users = s.data!.docs
              .where((d) => d.id != me && d.data()['staff'] != 'owner')
              .toList();
          if (users.isEmpty) {
            return const Center(child: Text('No players'));
          }
          return ListView(
            padding: const EdgeInsets.all(14),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 0, 6, 12),
                child: Text('${users.length} PLAYERS',
                    style: const TextStyle(
                        color: Color(0xFF4C8DD9),
                        letterSpacing: 2,
                        fontWeight: FontWeight.w800)),
              ),
              ...users.map((d) {
                final name = (d.data()['name'] ?? 'Player').toString();
                return Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                        colors: [Color(0xFF123466), Color(0xFF0A1424)]),
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(
                        color: const Color(0xFF4C8DD9).withOpacity(0.35)),
                  ),
                  child: Row(children: [
                    avatar(d.data(), name, r: 24),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700)),
                            Text((d.data()['email'] ?? '').toString(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    color: Colors.white54, fontSize: 12)),
                          ]),
                    ),
                    IconButton.filledTonal(
                      style: IconButton.styleFrom(
                          backgroundColor:
                              Colors.redAccent.withOpacity(0.15)),
                      icon: const Icon(Icons.delete_outline,
                          color: Colors.redAccent),
                      onPressed: () => remove(context, d.id, name),
                    ),
                  ]),
                );
              }),
            ],
          );
        },
      ),
    );
  }
}

const _blueFill =
    LinearGradient(colors: [Color(0xFF3F7FC9), Color(0xFF2B579A)]);

OutlineInputBorder _edge(Color c, [double w = 1]) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(18),
    borderSide: BorderSide(color: c, width: w));

// The same dark blue field on every form of this file
InputDecoration _deco(String label, IconData icon) => InputDecoration(
      labelText: label,
      prefixIcon: Icon(icon, color: const Color(0xFF4C8DD9)),
      filled: true,
      fillColor: const Color(0xFF0F1B33),
      enabledBorder: _edge(const Color(0xFF1E4A80)),
      focusedBorder: _edge(const Color(0xFF4C8DD9), 1.6),
      border: _edge(const Color(0xFF1E4A80)),
    );

// A row that opens in place and shows its text under the title
Widget expandable(
    IconData icon, String title, String subtitle, List<String> lines) {
  return ExpansionTile(
    shape: const Border(),
    // Same box and spacing as the other rows
    tilePadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
    leading: Container(
      width: 42,
      height: 42,
      decoration: BoxDecoration(
        color: const Color(0xFF4C8DD9).withOpacity(0.15),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(icon, color: const Color(0xFF4C8DD9)),
    ),
    title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
    subtitle: Text(subtitle,
        style: const TextStyle(color: Colors.white54, fontSize: 12)),
    childrenPadding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
    expandedCrossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final l in lines)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text('•  $l',
              style: const TextStyle(color: Colors.white70, height: 1.4)),
        ),
    ],
  );
}
