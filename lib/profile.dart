
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:image_picker/image_picker.dart';

import 'update.dart';
import 'notify.dart';
import 'badges.dart';
import 'leaderboard.dart' show adminStream;
import 'reset_password.dart';

const _blue = Color(0xFF1E90FF);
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
      border: Border.all(color: color, width: 1.4),
      boxShadow: [
        BoxShadow(color: color.withOpacity(0.35), blurRadius: 14)
      ],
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
      imageQuality: 70,
    );

    if (x == null) return;

    final bytes = await x.readAsBytes();

    await _fs
        .collection('users')
        .doc(_fa.currentUser!.uid)
        .set({
      'photo': base64Encode(bytes)
    }, SetOptions(merge: true));

    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Photo updated')),
      );
    }
  }

  Widget tile(
    IconData icon,
    String title,
    String sub,
    VoidCallback onTap, {
    Color color = _blue,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: _glow(
        Row(children: [
          Icon(icon, color: color, size: 32),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: color == _blue ? Colors.white : color,
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  sub,
                  style: const TextStyle(color: Colors.white70),
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right, color: color),
        ]),
        color: color,
      ),
    );
  }

  void info(BuildContext context, String title, String text) {
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(text),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('OK'),
          )
        ],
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

        final name =
            (d['name'] ?? u.displayName ?? 'Player').toString();

        final handle = (d['handle'] ?? '').toString();
        final photo = (d['photo'] ?? '').toString();
        final role = (d['role'] ?? '').toString();
        final staff = (d['staff'] ?? '').toString();

        final code =
            'QRX${u.uid.substring(0, 4).toUpperCase()}';

        final j = u.metadata.creationTime;

        final joined = j == null
            ? '-'
            : '${months[j.month - 1]} ${j.day}, ${j.year}';

        return Container(
          color: const Color(0xFF031428),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const SizedBox(height: 8),

              Stack(
                children: [
                  Center(
                    child: Stack(
                      children: [
                        Container(
                          width: 150,
                          height: 150,
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.black,
                            border: Border.all(
                              color: _blue,
                              width: 4,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: _blue.withOpacity(0.6),
                                blurRadius: 24,
                              )
                            ],
                          ),
                          child: ClipOval(
                            child: photo.isEmpty
                                ? Image.asset(
                                    'assets/icon.png',
                                    fit: BoxFit.cover,
                                  )
                                : Image.memory(
                                    base64Decode(photo),
                                    fit: BoxFit.cover,
                                    width: 130,
                                    height: 130,
                                    gaplessPlayback: true,
                                  ),
                          ),
                        ),

                        Positioned(
                          right: 4,
                          bottom: 4,
                          child: GestureDetector(
                            onTap: () => pickPhoto(context),
                            child: const CircleAvatar(
                              radius: 20,
                              backgroundColor: _blue,
                              child: Icon(
                                Icons.camera_alt,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  Positioned(
                    left: 0,
                    top: 0,
                    child: ProfileBadges(u.uid),
                  ),
                ],
              ),

              const SizedBox(height: 14),

              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Flexible(
                    child: Text(
                      name,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  const Icon(Icons.verified, color: _blue),
                ],
              ),

              if (handle.isNotEmpty)
                Center(
                  child: Text(
                    '@$handle',
                    style: const TextStyle(
                      fontSize: 16,
                      color: Colors.white70,
                    ),
                  ),
                ),

              const SizedBox(height: 10),

              Center(
                child: GestureDetector(
                  onTap: () {
                    Clipboard.setData(
                      ClipboardData(text: code),
                    );

                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('UID copied')),
                    );
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(30),
                      border: Border.all(
                        color: _blue,
                        width: 1.4,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'UID : $code',
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(width: 10),
                        const Icon(
                          Icons.copy,
                          color: _blue,
                          size: 18,
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              const SizedBox(height: 18),

              _glow(
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        children: [
                          const Icon(
                            Icons.workspace_premium,
                            color: _blue,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            staff == 'owner'
                                ? 'OWNER'
                                : staff == 'admin'
                                    ? 'ADMIN'
                                    : (role.isEmpty ? 'Member' : role),
                            style: const TextStyle(
                              color: _blue,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),

                    Expanded(
                      child: Column(
                        children: [
                          const Icon(
                            Icons.calendar_month,
                            color: _blue,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            joined,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const Text(
                            'Joined Date',
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.white70,
                            ),
                          ),
                        ],
                      ),
                    ),

                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => const MySquad(),
                            ),
                          );
                        },
                        child: Column(
                          children: [
                            const Icon(
                              Icons.shield,
                              color: _blue,
                            ),
                            const SizedBox(height: 4),
                            StreamBuilder<
                                DocumentSnapshot<Map<String, dynamic>>>(
                              stream: _fs
                                  .collection('squad')
                                  .doc('info')
                                  .snapshots(),
                              builder: (_, snap) {
                                final squad =
                                    (snap.data?.data()?['name'] ?? '')
                                        .toString();

                                return Text(
                                  squad.isEmpty ? 'My Squad' : squad,
                                  maxLines: 2,
                                  textAlign: TextAlign.center,
                                  overflow: TextOverflow.ellipsis,
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                pad: const EdgeInsets.symmetric(vertical: 18),
              ),

              BadgePicker(u.uid),

              if (staff == 'owner')
                tile(
                  Icons.person_remove,
                  'Delete Accounts',
                  'Only the Owner can remove players',
                  () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const ManageAccounts(),
                      ),
                    );
                  },
                  color: Colors.redAccent,
                ),

              tile(
                Icons.person,
                'Edit Profile',
                'Update your information',
                () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const EditProfile(),
                    ),
                  );
                },
              ),

              // ================= CHANGE PASSWORD =================

              tile(
                Icons.lock,
                'Change Password',
                'Keep your account secure',
                () {
                  if (u.email == null || u.email!.isEmpty) {
                    info(
                      context,
                      'Change Password',
                      'No email address found for this account.',
                    );
                    return;
                  }

                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ResetPassword(
                        email: u.email!,
                      ),
                    ),
                  );
                },
              ),

              // ================= HELP & SUPPORT =================

              tile(
                Icons.headset_mic,
                'Help & Support',
                'Get help whenever you need',
                () {
                  info(
                    context,
                    'Help & Support',
                    'Contact your squad admin for any help.',
                  );
                },
              ),

              // ================= CHECK UPDATES =================

              tile(
                Icons.system_update,
                'Check for Updates',
                'Make sure you have the latest version',
                () {
                  checkForUpdate(context, manual: true);
                },
              ),

              // ================= ABOUT =================

              tile(
                Icons.info_outline,
                'About QUBIC ROGUEX',
                'Know more about our team',
                () {
                  info(
                    context,
                    'About QUBIC ROGUEX',
                    'A gaming messenger built for our Free Fire squad. Together We Rise.',
                  );
                },
              ),

              // ================= LOGOUT =================

              tile(
                Icons.logout,
                'Logout',
                'Sign out from your account',
                () async {
                  await clearPushToken();
                  stopNotifications();

                  if (!context.mounted) return;

                  Navigator.of(context).popUntil(
                    (r) => r.isFirst,
                  );

                  await _fa.signOut();
                },
                color: Colors.redAccent,
              ),

              const SizedBox(height: 6),

              const Center(
                child: Text(
                  'Q U B I C   R O G U E X',
                  style: TextStyle(
                    letterSpacing: 3,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),

              const Center(
                child: Text(
                  'Together We Rise',
                  style: TextStyle(
                    color: _blue,
                    fontStyle: FontStyle.italic,
                    fontSize: 16,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

// ================= EDIT PROFILE =================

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

  final roles = [
    'Rusher',
    '2nd Rusher',
    'Sniper',
    'Supporter',
    'Bomber',
    'IGL',
  ];

  @override
  void initState() {
    super.initState();

    final u = _fa.currentUser!;

    name.text = u.displayName ?? '';

    adminStream().first.then((v) {
      if (mounted) {
        setState(() => isAppAdmin = v);
      }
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
  void dispose() {
    name.dispose();
    handle.dispose();
    ffUid.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Edit Profile'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: name,
            decoration: const InputDecoration(
              labelText: 'Full name',
              border: OutlineInputBorder(),
            ),
          ),

          const SizedBox(height: 12),

          TextField(
            controller: handle,
            decoration: const InputDecoration(
              labelText: 'Username (without @)',
              border: OutlineInputBorder(),
            ),
          ),

          const SizedBox(height: 12),

          TextField(
            controller: ffUid,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Free Fire UID',
              border: OutlineInputBorder(),
            ),
          ),

          const SizedBox(height: 12),

          DropdownButtonFormField<String>(
            value: role,
            decoration: const InputDecoration(
              labelText: 'Squad role',
              border: OutlineInputBorder(),
            ),
            items: [
              ...roles,
              if (isAppAdmin || role == 'ADMIN') 'ADMIN',
              if (isAppAdmin || role == 'OWNER') 'OWNER',
            ].map((r) {
              return DropdownMenuItem(
                value: r,
                child: Text(r),
              );
            }).toList(),
            onChanged: (v) => setState(() => role = v),
          ),

          const SizedBox(height: 20),

          FilledButton(
            onPressed: loaded ? save : null,
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }
}

// ================= MY SQUAD =================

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

  Future<void> save() async {
    await doc.set(
      {'name': c.text.trim()},
      SetOptions(merge: true),
    );

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Squad saved')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('My Squad'),
      ),
      body: !loaded
          ? const Center(
              child: CircularProgressIndicator(),
            )
          : Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  TextField(
                    controller: c,
                    maxLength: 30,
                    decoration: const InputDecoration(
                      labelText: 'Squad name',
                      border: OutlineInputBorder(),
                    ),
                  ),

                  const SizedBox(height: 12),

                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: save,
                      child: const Text('Save'),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}

// ================= OWNER: DELETE ACCOUNTS =================

class ManageAccounts extends StatelessWidget {
  const ManageAccounts({super.key});

  Future<void> remove(
    BuildContext context,
    String uid,
    String name,
  ) async {
    final messenger = ScaffoldMessenger.of(context);

    final yes = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text('Delete $name?'),
        content: const Text(
          'The profile will be removed for ever. This cannot be undone.',
        ),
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
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (yes != true) return;

    try {
      final groups = await _fs
          .collection('groups')
          .where('members', arrayContains: uid)
          .get();

      for (final g in groups.docs) {
        await g.reference.update({
          'members': FieldValue.arrayRemove([uid]),
          if (g.data()['admin'] == uid)
            'admin': _fa.currentUser!.uid,
        });
      }

      await _fs.collection('users').doc(uid).delete();

      messenger.showSnackBar(
        SnackBar(content: Text('$name deleted')),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text('Could not delete: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = _fa.currentUser!.uid;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Delete Accounts'),
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _fs.collection('users').snapshots(),
        builder: (context, s) {
          if (s.hasError) {
            return const Center(
              child: Text('Could not load players'),
            );
          }

          if (!s.hasData) {
            return const Center(
              child: CircularProgressIndicator(),
            );
          }

          final users = s.data!.docs
              .where(
                (d) =>
                    d.id != me &&
                    d.data()['staff'] != 'owner',
              )
              .toList();

          if (users.isEmpty) {
            return const Center(
              child: Text('No players'),
            );
          }

          return ListView(
            children: users.map((d) {
              final name =
                  (d.data()['name'] ?? 'Player').toString();

              return ListTile(
                leading: const Icon(Icons.person),
                title: Text(name),
                subtitle: Text(
                  (d.data()['email'] ?? '').toString(),
                ),
                trailing: IconButton(
                  icon: const Icon(
                    Icons.delete_forever,
                    color: Colors.redAccent,
                  ),
                  onPressed: () => remove(
                    context,
                    d.id,
                    name,
                  ),
                ),
              );
            }).toList(),
          );
        },
      ),
    );
  }
}
