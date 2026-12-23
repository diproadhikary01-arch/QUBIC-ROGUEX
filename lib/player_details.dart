
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';

import 'main.dart';
import 'leaderboard.dart' show adminStream;
import 'upload.dart';

final _pd = FirebaseFirestore.instance.collection('player_details');

const _roles = [
  'Rusher',
  '2nd Rusher',
  'Sniper',
  'Supporter',
  'Bomber',
  'IGL',
];

// ================= PHOTO =================

ImageProvider? _photo(String b64) {
  if (b64.isEmpty) return null;

  try {
    return MemoryImage(base64Decode(b64));
  } catch (_) {
    return null;
  }
}

Widget _pic(String b64, {double r = 24}) {
  final img = _photo(b64);

  return CircleAvatar(
    radius: r,
    backgroundColor: const Color(0xFF0F1E36),
    backgroundImage: img,
    child: img == null
        ? Icon(Icons.person, color: kBlue, size: r)
        : null,
  );
}

// ================= DOWNLOAD PHOTO =================

Future<void> downloadPhoto(
    BuildContext context, String b64, String name) async {

  void say(String t) {
    if (!context.mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(t)),
    );
  }

  if (b64.isEmpty) {
    say('No photo to download');
    return;
  }

  try {
    final bytes = base64Decode(b64);

    final safe = name.replaceAll(
      RegExp(r'[^A-Za-z0-9_]'),
      '_',
    );

    final f = File(
      '${Directory.systemTemp.path}/${safe}_${DateTime.now().millisecondsSinceEpoch}.jpg',
    );

    await f.writeAsBytes(bytes);

    final url = await uploadFile(f.path, '$safe.jpg');

    await launchUrl(
      Uri.parse(url),
      mode: LaunchMode.externalApplication,
    );

  } catch (e) {
    say('Download failed: $e');
  }
}

// ================= MAIN PAGE =================

class PlayerDetailsPage extends StatelessWidget {
  const PlayerDetailsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final me = FirebaseAuth.instance.currentUser!.uid;

    return Scaffold(
      backgroundColor: kBg,

      appBar: AppBar(
        backgroundColor: const Color(0xFF06182E),
        title: const Text('Player Details'),
      ),

      body: StreamBuilder<bool>(
        stream: adminStream(),
        builder: (context, a) {

          return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
            stream: FirebaseFirestore.instance
                .collection('users')
                .doc(me)
                .snapshots(),

            builder: (context, u) {

              final staff =
                  (u.data?.data()?['staff'] ?? '').toString();

              final canSeeAll =
                  a.data == true ||
                  staff == 'owner' ||
                  staff == 'admin';

              return ListView(
                padding: const EdgeInsets.all(14),
                children: [

                  const _Notice(),

                  const SizedBox(height: 12),

                  const Text(
                    'My details',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),

                  const SizedBox(height: 8),

                  _MyCard(me),

                  if (canSeeAll) ...[

                    const SizedBox(height: 22),

                    const Text(
                      'All players',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),

                    const SizedBox(height: 4),

                    const Text(
                      'Only Owner and Admin can see this list',
                      style: TextStyle(color: Colors.white54),
                    ),

                    const SizedBox(height: 8),

                    const _AllPlayers(),
                  ],
                ],
              );
            },
          );
        },
      ),
    );
  }
}

// ================= NOTICE =================

class _Notice extends StatelessWidget {
  const _Notice();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),

      decoration: BoxDecoration(
        color: kCard,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: kGold.withOpacity(0.6),
        ),
      ),

      child: const Row(
        children: [

          Icon(Icons.lock, color: kGold),

          SizedBox(width: 10),

          Expanded(
            child: Text(
              'Your details are private. Only you, the Owner and the Admins can see them.',
              style: TextStyle(fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}

// ================= MY CARD =================

class _MyCard extends StatelessWidget {
  final String uid;

  const _MyCard(this.uid);

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _pd.doc(uid).snapshots(),

      builder: (context, s) {

        if (s.hasError) {
          return Text(
            'Could not load: ${s.error}',
            style: const TextStyle(color: Colors.redAccent),
          );
        }

        if (!s.hasData) {
          return const Center(
            child: CircularProgressIndicator(),
          );
        }

        final d = s.data!.data();
        final has = d != null;

        return GestureDetector(
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => PlayerForm(
                  uid: uid,
                  data: d ?? {},
                ),
              ),
            );
          },

          child: Container(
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

                _pic(
                  (d?['photo'] ?? '').toString(),
                  r: 28,
                ),

                const SizedBox(width: 14),

                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [

                      Text(
                        has
                            ? (d['name'] ?? 'Unnamed').toString()
                            : 'Add your details',

                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                        ),
                      ),

                      Text(
                        has
                            ? 'IGN: ${d['ign'] ?? '-'}  •  ${d['role'] ?? '-'}'
                            : 'Tap to fill the form',

                        style: const TextStyle(
                          color: Colors.white54,
                        ),
                      ),
                    ],
                  ),
                ),

                const Icon(
                  Icons.edit,
                  color: kBlue,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

// ================= ALL PLAYERS =================

class _AllPlayers extends StatelessWidget {
  const _AllPlayers();

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _pd.snapshots(),

      builder: (context, s) {

        if (s.hasError) {
          return Text(
            'Could not load: ${s.error}',
            style: const TextStyle(color: Colors.redAccent),
          );
        }

        if (!s.hasData) {
          return const Center(
            child: CircularProgressIndicator(),
          );
        }

        final docs = s.data!.docs;

        if (docs.isEmpty) {
          return const Padding(
            padding: EdgeInsets.all(20),
            child: Text(
              'No one has added details yet',
              style: TextStyle(color: Colors.white54),
            ),
          );
        }

        return Column(
          children: docs.map((d) {

            final m = d.data();

            return GestureDetector(
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => PlayerDetailView(d.id, m),
                  ),
                );
              },

              child: Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(12),

                decoration: BoxDecoration(
                  color: kCard,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: Colors.white24),
                ),

                child: Row(
                  children: [

                    _pic(
                      (m['photo'] ?? '').toString(),
                    ),

                    const SizedBox(width: 12),

                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [

                          Text(
                            (m['name'] ?? 'Unnamed').toString(),
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                            ),
                          ),

                          Text(
                            'IGN: ${m['ign'] ?? '-'}  •  ${m['role'] ?? '-'}',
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
          }).toList(),
        );
      },
    );
  }
}

// ================= PLAYER DETAIL VIEW =================

class PlayerDetailView extends StatelessWidget {
  final String uid;
  final Map<String, dynamic> d;

  const PlayerDetailView(
    this.uid,
    this.d, {
    super.key,
  });

  Widget row(IconData i, String label, String v) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),

      decoration: BoxDecoration(
        color: kCard,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: kBlue.withOpacity(0.5),
        ),
      ),

      child: Row(
        children: [

          Icon(i, color: kBlue),

          const SizedBox(width: 12),

          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [

                Text(
                  label,
                  style: const TextStyle(
                    color: Colors.white54,
                    fontSize: 12,
                  ),
                ),

                Text(
                  v.isEmpty ? '-' : v,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {

    String g(String k) => (d[k] ?? '').toString();

    return Scaffold(
      backgroundColor: kBg,

      appBar: AppBar(
        backgroundColor: const Color(0xFF06182E),

        title: Text(
          g('name').isEmpty ? 'Player' : g('name'),
        ),

        actions: [

          // DOWNLOAD PHOTO

          IconButton(
            tooltip: 'Download photo',
            icon: const Icon(
              Icons.download,
              color: kBlue,
            ),

            onPressed: () => downloadPhoto(
              context,
              g('photo'),
              g('name').isEmpty ? 'player' : g('name'),
            ),
          ),

          // EDIT DETAILS

          IconButton(
            tooltip: 'Edit details',
            icon: const Icon(
              Icons.edit,
              color: kBlue,
            ),

            onPressed: () async {

              await Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => PlayerForm(
                    uid: uid,
                    data: d,
                    byStaff: true,
                  ),
                ),
              );

              if (context.mounted) {
                Navigator.pop(context);
              }
            },
          ),

          // DELETE DETAILS

          StreamBuilder<bool>(
            stream: adminStream(),

            builder: (c, a) => a.data == true
                ? IconButton(
                    icon: const Icon(
                      Icons.delete,
                      color: Colors.redAccent,
                    ),

                    onPressed: () async {

                      final ok = await showDialog<bool>(
                        context: context,

                        builder: (x) => AlertDialog(
                          title: const Text(
                            'Delete these details?',
                          ),

                          actions: [

                            TextButton(
                              onPressed: () =>
                                  Navigator.pop(x, false),

                              child: const Text('Cancel'),
                            ),

                            FilledButton(
                              onPressed: () =>
                                  Navigator.pop(x, true),

                              child: const Text('Delete'),
                            ),
                          ],
                        ),
                      );

                      if (ok == true) {
                        await _pd.doc(uid).delete();

                        if (context.mounted) {
                          Navigator.pop(context);
                        }
                      }
                    },
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),

      body: ListView(
        padding: const EdgeInsets.all(16),

        children: [

          Center(
            child: _pic(g('photo'), r: 56),
          ),

          const SizedBox(height: 16),

          row(Icons.badge, 'Name', g('name')),

          row(
            Icons.sports_esports,
            'In-game name (IGN)',
            g('ign'),
          ),

          row(Icons.tag, 'Free Fire UID', g('ffUid')),

          row(
            Icons.workspace_premium,
            'Role',
            g('role'),
          ),

          row(
            Icons.location_on,
            'Location',
            g('location'),
          ),

          row(Icons.cake, 'Birthdate', g('birth')),

          row(Icons.email, 'Gmail', g('gmail')),
        ],
      ),
    );
  }
}

// ================= PLAYER FORM =================

class PlayerForm extends StatefulWidget {
  final String uid;
  final Map<String, dynamic> data;
  final bool byStaff;

  const PlayerForm({
    required this.uid,
    required this.data,
    this.byStaff = false,
    super.key,
  });

  @override
  State<PlayerForm> createState() => _PlayerFormState();
}

class _PlayerFormState extends State<PlayerForm> {

  late final TextEditingController name;
  late final TextEditingController ign;
  late final TextEditingController ffUid;
  late final TextEditingController location;
  late final TextEditingController gmail;

  String birth = '';
  String? role;
  String photo = '';

  bool saving = false;

  @override
  void initState() {
    super.initState();

    final d = widget.data;

    String g(String k) => (d[k] ?? '').toString();

    // Only use Firebase account information
    // when editing the currently signed-in user's profile.

    final cu = FirebaseAuth.instance.currentUser;

    final me = widget.uid == cu?.uid ? cu : null;

    name = TextEditingController(
      text: g('name').isEmpty
          ? (me?.displayName ?? '')
          : g('name'),
    );

    ign = TextEditingController(
      text: g('ign'),
    );

    ffUid = TextEditingController(
      text: g('ffUid'),
    );

    location = TextEditingController(
      text: g('location'),
    );

    gmail = TextEditingController(
      text: g('gmail').isEmpty
          ? (me?.email ?? '')
          : g('gmail'),
    );

    birth = g('birth');

    photo = g('photo');

    role = _roles.contains(g('role'))
        ? g('role')
        : null;
  }

  @override
  void dispose() {
    name.dispose();
    ign.dispose();
    ffUid.dispose();
    location.dispose();
    gmail.dispose();

    super.dispose();
  }

  void snack(String t) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(t)),
    );
  }

  // ================= PICK PHOTO =================

  Future<void> pickPhoto() async {

    final x = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 300,
      maxHeight: 300,
      imageQuality: 70,
    );

    if (x == null) return;

    final b = await x.readAsBytes();

    if (mounted) {
      setState(() {
        photo = base64Encode(b);
      });
    }
  }

  // ================= PICK DATE =================

  Future<void> pickDate() async {

    DateTime init = DateTime(2005, 1, 1);

    final p = DateTime.tryParse(birth);

    if (p != null) {
      init = p;
    }

    final d = await showDatePicker(
      context: context,
      initialDate: init,
      firstDate: DateTime(1960),
      lastDate: DateTime.now(),
    );

    if (d != null && mounted) {
      setState(() {
        birth =
            '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
      });
    }
  }

  // ================= SAVE =================

  Future<void> save() async {

    final mail = gmail.text.trim();

    if (name.text.trim().isEmpty) {
      snack('Please enter your name');
      return;
    }

    if (mail.isNotEmpty && !mail.contains('@')) {
      snack('Gmail looks wrong');
      return;
    }

    setState(() {
      saving = true;
    });

    try {

      await _pd.doc(widget.uid).set({

        'name': name.text.trim(),

        'ign': ign.text.trim(),

        'ffUid': ffUid.text.trim(),

        'role': role ?? '',

        'location': location.text.trim(),

        'birth': birth,

        'gmail': mail,

        'photo': photo,

        'updatedAt': FieldValue.serverTimestamp(),

      }, SetOptions(merge: true));

      if (mounted) {
        Navigator.pop(context);
      }

    } catch (e) {

      snack('Save failed: $e');

      if (mounted) {
        setState(() {
          saving = false;
        });
      }
    }
  }

  // ================= TEXT FIELD =================

  Widget field(
    TextEditingController c,
    String label,
    IconData icon, {
    TextInputType? type,
  }) {

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),

      child: TextField(
        controller: c,
        keyboardType: type,

        decoration: InputDecoration(
          labelText: label,

          prefixIcon: Icon(
            icon,
            color: kBlue,
          ),

          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
    );
  }

  // ================= BUILD =================

  @override
  Widget build(BuildContext context) {

    return Scaffold(
      backgroundColor: kBg,

      appBar: AppBar(
        backgroundColor: const Color(0xFF06182E),

        title: Text(
          widget.byStaff ? 'Edit player' : 'My details',
        ),
      ),

      body: ListView(
        padding: const EdgeInsets.all(16),

        children: [

          // PROFILE PHOTO

          Center(
            child: GestureDetector(
              onTap: pickPhoto,

              child: Stack(
                children: [

                  _pic(photo, r: 56),

                  const Positioned(
                    right: 0,
                    bottom: 0,

                    child: CircleAvatar(
                      radius: 16,
                      backgroundColor: kBlue,

                      child: Icon(
                        Icons.camera_alt,
                        size: 16,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 18),

          field(
            name,
            'Name',
            Icons.badge,
          ),

          field(
            ign,
            'In-game name (IGN)',
            Icons.sports_esports,
          ),

          field(
            ffUid,
            'Free Fire UID',
            Icons.tag,
            type: TextInputType.number,
          ),

          // ROLE

          Padding(
            padding: const EdgeInsets.only(bottom: 12),

            child: DropdownButtonFormField<String>(
              value: role,
              dropdownColor: kCard,

              decoration: InputDecoration(
                labelText: 'Role',

                prefixIcon: const Icon(
                  Icons.workspace_premium,
                  color: kBlue,
                ),

                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),

              items: _roles.map((r) {
                return DropdownMenuItem(
                  value: r,
                  child: Text(r),
                );
              }).toList(),

              onChanged: (v) {
                setState(() {
                  role = v;
                });
              },
            ),
          ),

          field(
            location,
            'Location',
            Icons.location_on,
          ),

          // BIRTHDATE

          Padding(
            padding: const EdgeInsets.only(bottom: 12),

            child: GestureDetector(
              onTap: pickDate,

              child: InputDecorator(
                decoration: InputDecoration(
                  labelText: 'Birthdate',

                  prefixIcon: const Icon(
                    Icons.cake,
                    color: kBlue,
                  ),

                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),

                child: Text(
                  birth.isEmpty
                      ? 'Tap to choose'
                      : birth,
                ),
              ),
            ),
          ),

          field(
            gmail,
            'Gmail',
            Icons.email,
            type: TextInputType.emailAddress,
          ),

          const SizedBox(height: 6),

          // SAVE BUTTON

          FilledButton(
            onPressed: saving ? null : save,

            child: saving
                ? const SizedBox(
                    width: 18,
                    height: 18,

                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                    ),
                  )
                : const Text('Save'),
          ),
        ],
      ),
    );
  }
}
