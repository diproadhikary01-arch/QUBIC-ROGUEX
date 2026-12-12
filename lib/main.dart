
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';

import 'firebase_options.dart';
import 'login.dart';
import 'profile.dart';
import 'update.dart';
import 'user_profile.dart';
import 'upload.dart';
import 'call.dart';
import 'squad.dart';
import 'groups.dart';
import 'leaderboard.dart';

final auth = FirebaseAuth.instance;
final db = FirebaseFirestore.instance;

const kBlue = Color(0xFF1E90FF);
const kBg = Color(0xFF050A14);
const kCard = Color(0xFF0A1220);
const kGold = Color(0xFFFFC107);

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp(
    options: firebaseOptions,
  );

  await setupCalls();

  runApp(const App());
}

// ================= APP =================

class App extends StatelessWidget {
  const App({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: navigatorKey,
      title: 'QUBIC ROGUEX',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        colorSchemeSeed: kBlue,
        scaffoldBackgroundColor: kBg,
        useMaterial3: true,
      ),
      home: StreamBuilder<User?>(
        stream: auth.authStateChanges(),
        builder: (context, snapshot) {
          if (snapshot.connectionState ==
              ConnectionState.waiting) {
            return const Scaffold(
              body: Center(
                child: CircularProgressIndicator(),
              ),
            );
          }

          return snapshot.data == null
              ? const LoginScreen()
              : const Home();
        },
      ),
    );
  }
}

// ================= HOME =================

class Home extends StatefulWidget {
  const Home({super.key});

  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  int i = 0;

  @override
  void initState() {
    super.initState();

    startPresence();
    startCalls();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        checkForUpdate(context);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      const Inbox(),
      const SquadRoom(),
      const Leaderboard(),
      const Profile(),
    ];

    return Scaffold(
      backgroundColor: kBg,
      body: SafeArea(
        bottom: false,
        child: IndexedStack(
          index: i,
          children: pages,
        ),
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(
              color: kBlue.withOpacity(0.4),
            ),
          ),
        ),
        child: NavigationBar(
          backgroundColor: const Color(0xFF070D18),
          indicatorColor: kBlue.withOpacity(0.25),
          selectedIndex: i,
          onDestinationSelected: (v) {
            setState(() => i = v);
          },
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.chat_bubble_outline),
              selectedIcon: Icon(
                Icons.chat_bubble,
                color: kBlue,
              ),
              label: 'Inbox',
            ),
            NavigationDestination(
              icon: Icon(Icons.groups_outlined),
              selectedIcon: Icon(
                Icons.groups,
                color: kBlue,
              ),
              label: 'Squad',
            ),
            NavigationDestination(
              icon: Icon(Icons.emoji_events_outlined),
              selectedIcon: Icon(
                Icons.emoji_events,
                color: kBlue,
              ),
              label: 'Leaderboard',
            ),
            NavigationDestination(
              icon: Icon(Icons.person_outline),
              selectedIcon: Icon(
                Icons.person,
                color: kBlue,
              ),
              label: 'Profile',
            ),
          ],
        ),
      ),
    );
  }
}

// ================= HEADER =================

class Header extends StatelessWidget {
  final String title;
  final String sub;
  final bool logo;

  const Header(
    this.title,
    this.sub, {
    this.logo = false,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(
        18,
        14,
        18,
        14,
      ),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [
            Color(0xFF06182E),
            kBg,
          ],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
        border: Border(
          bottom: BorderSide(
            color: kBlue.withOpacity(0.25),
          ),
        ),
      ),
      child: Row(
        children: [
          if (logo)
            Container(
              width: 46,
              height: 46,
              margin: const EdgeInsets.only(right: 12),
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.black,
                border: Border.all(
                  color: kBlue,
                  width: 2,
                ),
                boxShadow: [
                  BoxShadow(
                    color: kBlue.withOpacity(0.5),
                    blurRadius: 10,
                  ),
                ],
              ),
              child: ClipOval(
                child: Image.asset(
                  'assets/icon.png',
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) {
                    return const Icon(
                      Icons.shield,
                      color: kBlue,
                    );
                  },
                ),
              ),
            ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  sub,
                  style: const TextStyle(
                    color: Colors.white54,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ================= AVATAR =================

Widget avatar(
  Map<String, dynamic> u,
  String n, {
  double r = 24,
}) {
  final photo = (u['photo'] ?? '').toString();

  ImageProvider? image;

  if (photo.isNotEmpty) {
    try {
      image = MemoryImage(base64Decode(photo));
    } catch (_) {
      image = null;
    }
  }

  return Container(
    padding: const EdgeInsets.all(2),
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      border: Border.all(
        color: kBlue,
        width: 1.5,
      ),
    ),
    child: CircleAvatar(
      radius: r,
      backgroundColor: const Color(0xFF0F1E36),
      backgroundImage: image,
      child: image == null
          ? Text(
              n.isEmpty ? '?' : n[0].toUpperCase(),
              style: const TextStyle(
                fontWeight: FontWeight.bold,
              ),
            )
          : null,
    ),
  );
}

// ================= SQUAD ROOM =================

class SquadRoom extends StatelessWidget {
  const SquadRoom({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: const [
        Header(
          'Squad Room',
          'Everyone in one place',
          logo: true,
        ),
        Expanded(
          child: ChatView('squad_room'),
        ),
      ],
    );
  }
}

// ================= INBOX =================

class Inbox extends StatelessWidget {
  const Inbox({super.key});

  @override
  Widget build(BuildContext context) {
    final me = auth.currentUser?.uid;

    if (me == null) {
      return const Center(
        child: Text('Please sign in'),
      );
    }

    return Column(
      children: [
        const Header(
          'Inbox',
          'Message your squadmates',
        ),

        Padding(
          padding: const EdgeInsets.fromLTRB(
            14,
            10,
            14,
            0,
          ),
          child: SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              icon: const Icon(Icons.group_add),
              label: const Text('New private group'),
              onPressed: () {
                createGroupDialog(context);
              },
            ),
          ),
        ),

        Expanded(
          child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: db.collection('users').snapshots(),
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return const Center(
                  child: Text('Could not load inbox'),
                );
              }

              if (!snapshot.hasData) {
                return const Center(
                  child: CircularProgressIndicator(),
                );
              }

              final docs = snapshot.data!.docs
                  .where((d) => d.id != me)
                  .toList();

              return ListView(
                padding: const EdgeInsets.all(14),
                children: [
                  const GroupList(),

                  if (docs.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(20),
                      child: Center(
                        child: Text(
                          'No players yet. Ask your squad to register.',
                          style: TextStyle(
                            color: Colors.white60,
                          ),
                        ),
                      ),
                    ),

                  ...docs.map((d) {
                    final u = d.data();
                    final n = (u['name'] ?? '?').toString();

                    final sub =
                        ('${u['rank'] ?? ''} ${u['role'] ?? ''}'
                                .trim() +
                            (isOnline(u)
                                ? '  • Online'
                                : ''))
                            .trim();

                    return GestureDetector(
                      onTap: () {
                        final ids = [me, d.id]..sort();

                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => PrivateChat(
                              chatId: ids.join('_'),
                              user: u,
                              name: n,
                            ),
                          ),
                        );
                      },
                      child: Container(
                        margin: const EdgeInsets.only(
                          bottom: 12,
                        ),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: kCard,
                          borderRadius:
                              BorderRadius.circular(22),
                          border: Border.all(
                            color: kBlue.withOpacity(0.6),
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: kBlue.withOpacity(0.15),
                              blurRadius: 10,
                            ),
                          ],
                        ),
                        child: Row(
                          children: [
                            GestureDetector(
                              onTap: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) =>
                                        UserProfile(d.id),
                                  ),
                                );
                              },
                              child: avatar(u, n),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment:
                                    CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    n,
                                    style: const TextStyle(
                                      fontSize: 17,
                                      fontWeight:
                                          FontWeight.bold,
                                    ),
                                  ),
                                  if (sub.isNotEmpty)
                                    Text(
                                      sub,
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
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

// ================= PRIVATE CHAT =================

class PrivateChat extends StatelessWidget {
  final String chatId;
  final Map<String, dynamic> user;
  final String name;

  const PrivateChat({
    required this.chatId,
    required this.user,
    required this.name,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final currentUid = auth.currentUser?.uid ?? '';

    final otherUid = chatId
        .split('_')
        .firstWhere(
          (x) => x != currentUid,
          orElse: () => '',
        );

    return Scaffold(
      backgroundColor: kBg,
      appBar: AppBar(
        backgroundColor: const Color(0xFF06182E),
        titleSpacing: 0,
        actions: callButtons(otherUid, name),
        title: Row(
          children: [
            GestureDetector(
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => UserProfile(otherUid),
                  ),
                );
              },
              child: avatar(user, name, r: 18),
            ),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                name,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
      ),
      body: SafeArea(
        child: ChatView(chatId),
      ),
    );
  }
}

// ================= IMAGE VIEWER =================

class ImageViewer extends StatelessWidget {
  final String url;

  const ImageViewer(this.url, {super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
      ),
      body: Center(
        child: InteractiveViewer(
          child: Image.network(
            url,
            errorBuilder: (_, __, ___) {
              return const Text('Image unavailable');
            },
          ),
        ),
      ),
    );
  }
}

// ================= CHAT VIEW =================

class ChatView extends StatefulWidget {
  final String chatId;

  const ChatView(this.chatId, {super.key});

  @override
  State<ChatView> createState() => _ChatViewState();
}

class _ChatViewState extends State<ChatView> {
  final ctrl = TextEditingController();

  bool uploading = false;
  bool sending = false;

  CollectionReference<Map<String, dynamic>> get msgs {
    if (widget.chatId.startsWith('groups/')) {
      final groupId = widget.chatId.substring(7);

      return db
          .collection('groups')
          .doc(groupId)
          .collection('messages');
    }

    return db
        .collection('chats')
        .doc(widget.chatId)
        .collection('messages');
  }

  // ================= MENTION SYSTEM =================

  Future<List<String>> findMentionedUsers(
    String text,
  ) async {
    final currentUid = auth.currentUser?.uid;

    if (currentUid == null || text.isEmpty) {
      return [];
    }

    final users = await db.collection('users').get();

    final mentioned = <String>[];

    for (final doc in users.docs) {
      if (doc.id == currentUid) continue;

      final data = doc.data();

      final name = (data['name'] ?? '')
          .toString()
          .trim()
          .toLowerCase()
          .replaceAll(RegExp(r'\s+'), '_');

      final username = (data['username'] ?? '')
          .toString()
          .trim()
          .toLowerCase()
          .replaceAll('@', '');

      final message = text.toLowerCase();

      bool matched = false;

      for (final value in [name, username]) {
        if (value.isEmpty) continue;

        final pattern = RegExp(
          '@${RegExp.escape(value)}(?![a-z0-9_])',
          caseSensitive: false,
        );

        if (pattern.hasMatch(message)) {
          matched = true;
          break;
        }
      }

      if (matched) {
        mentioned.add(doc.id);
      }
    }

    return mentioned;
  }

  // ================= SEND MESSAGE =================

  Future<void> sendMsg({
    String text = '',
    String type = 'text',
    String url = '',
    String fileName = '',
    bool announce = false,
  }) async {
    final u = auth.currentUser;

    if (u == null) return;

    try {
      final mentions = text.isEmpty
          ? <String>[]
          : await findMentionedUsers(text);

      await msgs.add({
        'text': text,
        'type': type,
        'url': url,
        'fileName': fileName,
        'uid': u.uid,
        'name': u.displayName ?? 'Player',
        'time': FieldValue.serverTimestamp(),
        'announce': announce,
        'mentions': mentions,
      });
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Message failed: $e'),
        ),
      );
    }
  }

  Future<void> send() async {
    final t = ctrl.text.trim();

    if (t.isEmpty || uploading || sending) return;

    setState(() => sending = true);

    try {
      await sendMsg(text: t);

      if (mounted) {
        ctrl.clear();
      }
    } finally {
      if (mounted) {
        setState(() => sending = false);
      }
    }
  }

  // ================= ATTACHMENTS =================

  Future<void> attach(String kind) async {
    String? path;
    String? name;

    try {
      if (kind == 'image' || kind == 'camera') {
        final x = await ImagePicker().pickImage(
          source: kind == 'camera'
              ? ImageSource.camera
              : ImageSource.gallery,
          imageQuality: 80,
          maxWidth: 1600,
        );

        path = x?.path;
        name = x?.name;
      } else if (kind == 'video') {
        final x = await ImagePicker().pickVideo(
          source: ImageSource.gallery,
        );

        path = x?.path;
        name = x?.name;
      }

      if (path == null || !mounted) return;

      setState(() => uploading = true);

      final url = await uploadFile(
        path,
        name ?? 'file',
      );

      await sendMsg(
        type: kind == 'camera' ? 'image' : kind,
        url: url,
        fileName: name ?? 'file',
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not send: $e'),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => uploading = false);
      }
    }
  }

  void attachMenu() {
    Widget item(
      IconData icon,
      String label,
      String kind,
    ) {
      return ListTile(
        leading: Icon(icon, color: kBlue),
        title: Text(label),
        onTap: () {
          Navigator.pop(context);
          attach(kind);
        },
      );
    }

    showModalBottomSheet(
      context: context,
      backgroundColor: kCard,
      builder: (_) {
        return SafeArea(
          child: Wrap(
            children: [
              item(Icons.photo, 'Photo', 'image'),
              item(Icons.photo_camera, 'Camera', 'camera'),
              item(Icons.videocam, 'Video', 'video'),
            ],
          ),
        );
      },
    );
  }

  // ================= OPEN LINK =================

  Future<void> open(String url) async {
    final uri = Uri.tryParse(url);

    if (uri == null) return;

    try {
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );

      if (!launched && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not open link'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not open file: $e'),
          ),
        );
      }
    }
  }

  // ================= LINK + MENTION TEXT =================

  Widget linkText(
    String text, {
    bool announce = false,
  }) {
    final re = RegExp(
      r'((https?:\/\/|www\.)[^\s]+)|(@[^\s@]+)',
      caseSensitive: false,
    );

    final spans = <InlineSpan>[];

    int last = 0;

    for (final m in re.allMatches(text)) {
      if (m.start > last) {
        spans.add(
          TextSpan(
            text: text.substring(last, m.start),
          ),
        );
      }

      final raw = m.group(0)!;

      if (raw.startsWith('@')) {
        spans.add(
          TextSpan(
            text: raw.replaceAll('_', ' '),
            style: const TextStyle(
              color: kGold,
              fontWeight: FontWeight.bold,
            ),
          ),
        );
      } else {
        final url = raw.startsWith('http')
            ? raw
            : 'https://$raw';

        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            child: GestureDetector(
              onTap: () => open(url),
              child: Text(
                raw,
                style: const TextStyle(
                  color: Color(0xFF7CC4FF),
                  decoration: TextDecoration.underline,
                  fontSize: 15,
                ),
              ),
            ),
          ),
        );
      }

      last = m.end;
    }

    if (last < text.length) {
      spans.add(
        TextSpan(
          text: text.substring(last),
        ),
      );
    }

    final body = Text.rich(
      TextSpan(children: spans),
      style: const TextStyle(fontSize: 15),
    );

    if (!announce) return body;

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.black26,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: kGold,
          width: 1.2,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.campaign,
                color: kGold,
                size: 18,
              ),
              SizedBox(width: 6),
              Text(
                'ANNOUNCEMENT',
                style: TextStyle(
                  color: kGold,
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          body,
        ],
      ),
    );
  }

  // ================= MESSAGE CONTENT =================

  Widget content(Map<String, dynamic> m) {
    final type = (m['type'] ?? 'text').toString();
    final url = (m['url'] ?? '').toString();
    final text = (m['text'] ?? '').toString();
    final fileName = (m['fileName'] ?? '').toString();

    final children = <Widget>[];

    if (type == 'image' && url.isNotEmpty) {
      children.add(
        GestureDetector(
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => ImageViewer(url),
              ),
            );
          },
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.network(
              url,
              width: 220,
              fit: BoxFit.cover,
              loadingBuilder: (context, child, progress) {
                if (progress == null) return child;

                return const SizedBox(
                  width: 220,
                  height: 140,
                  child: Center(
                    child: CircularProgressIndicator(),
                  ),
                );
              },
              errorBuilder: (_, __, ___) {
                return const Text('Image unavailable');
              },
            ),
          ),
        ),
      );
    } else if (
        (type == 'video' || type == 'file') &&
        url.isNotEmpty) {
      children.add(
        GestureDetector(
          onTap: () => open(url),
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.black26,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  type == 'video'
                      ? Icons.play_circle_fill
                      : Icons.description,
                  size: 34,
                  color: Colors.white,
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    fileName.isEmpty
                        ? (type == 'video' ? 'Video' : 'File')
                        : fileName,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (text.isNotEmpty) {
      children.add(
        linkText(
          text,
          announce: m['announce'] == true,
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    );
  }

  // ================= REACTIONS =================

  Future<void> react(
    String id,
    String emoji,
  ) async {
    final me = auth.currentUser?.uid;

    if (me == null) return;

    try {
      final ref = msgs.doc(id);

      final doc = await ref.get();

      if (!doc.exists) return;

      final reactions = Map<String, dynamic>.from(
        (doc.data()?['reactions'] as Map?) ?? {},
      );

      final current = reactions[me];

      await ref.update({
        'reactions.$me':
            current == emoji
                ? FieldValue.delete()
                : emoji,
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Reaction failed: $e'),
          ),
        );
      }
    }
  }

  // ================= MESSAGE MENU =================

  void messageMenu(
    String id,
    Map<String, dynamic> m,
    bool mine,
  ) {
    final isText = (m['type'] ?? 'text') == 'text';

    final ref = msgs.doc(id);

    const emojis = [
      '👍',
      '❤️',
      '😂',
      '😮',
      '😢',
      '🔥',
    ];

    showModalBottomSheet(
      context: context,
      backgroundColor: kCard,
      builder: (_) {
        return SafeArea(
          child: Wrap(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: 14,
                ),
                child: Row(
                  mainAxisAlignment:
                      MainAxisAlignment.spaceEvenly,
                  children: emojis.map((emoji) {
                    return GestureDetector(
                      onTap: () {
                        Navigator.pop(context);
                        react(id, emoji);
                      },
                      child: Text(
                        emoji,
                        style: const TextStyle(
                          fontSize: 30,
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),

              if (mine && isText)
                ListTile(
                  leading: const Icon(
                    Icons.edit,
                    color: kBlue,
                  ),
                  title: const Text('Edit'),
                  onTap: () {
                    Navigator.pop(context);

                    final c = TextEditingController(
                      text: (m['text'] ?? '').toString(),
                    );

                    showDialog(
                      context: context,
                      builder: (dialogContext) {
                        return AlertDialog(
                          title: const Text('Edit message'),
                          content: TextField(
                            controller: c,
                            maxLines: null,
                            autofocus: true,
                            decoration: const InputDecoration(
                              hintText: 'Edit your message...',
                            ),
                          ),
                          actions: [
                            TextButton(
                              onPressed: () {
                                Navigator.pop(dialogContext);
                              },
                              child: const Text('Cancel'),
                            ),
                            FilledButton(
                              onPressed: () async {
                                final t = c.text.trim();

                                if (t.isEmpty) return;

                                try {
                                  final mentions =
                                      await findMentionedUsers(t);

                                  await ref.update({
                                    'text': t,
                                    'mentions': mentions,
                                    'edited': true,
                                  });

                                  if (dialogContext.mounted) {
                                    Navigator.pop(dialogContext);
                                  }
                                } catch (e) {
                                  if (mounted) {
                                    ScaffoldMessenger.of(context)
                                        .showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          'Edit failed: $e',
                                        ),
                                      ),
                                    );
                                  }
                                }
                              },
                              child: const Text('Save'),
                            ),
                          ],
                        );
                      },
                    ).whenComplete(c.dispose);
                  },
                ),

              if (mine)
                ListTile(
                  leading: const Icon(
                    Icons.delete,
                    color: Colors.redAccent,
                  ),
                  title: const Text(
                    'Unsend (delete for everyone)',
                  ),
                  onTap: () {
                    Navigator.pop(context);

                    showDialog(
                      context: context,
                      builder: (dialogContext) {
                        return AlertDialog(
                          title: const Text(
                            'Delete this message?',
                          ),
                          content: const Text(
                            'It will be removed for everyone.',
                          ),
                          actions: [
                            TextButton(
                              onPressed: () {
                                Navigator.pop(dialogContext);
                              },
                              child: const Text('Cancel'),
                            ),
                            FilledButton(
                              style: FilledButton.styleFrom(
                                backgroundColor: Colors.redAccent,
                              ),
                              onPressed: () async {
                                try {
                                  await ref.delete();

                                  if (dialogContext.mounted) {
                                    Navigator.pop(dialogContext);
                                  }
                                } catch (e) {
                                  if (mounted) {
                                    ScaffoldMessenger.of(context)
                                        .showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          'Delete failed: $e',
                                        ),
                                      ),
                                    );
                                  }
                                }
                              },
                              child: const Text('Delete'),
                            ),
                          ],
                        );
                      },
                    );
                  },
                ),
            ],
          ),
        );
      },
    );
  }

  // ================= REACTIONS ROW =================

  Widget reactionsRow(Map<String, dynamic> m) {
    final reactions = Map<String, dynamic>.from(
      (m['reactions'] as Map?) ?? {},
    );

    if (reactions.isEmpty) {
      return const SizedBox.shrink();
    }

    final counts = <String, int>{};

    for (final emoji in reactions.values) {
      final e = emoji.toString();

      counts[e] = (counts[e] ?? 0) + 1;
    }

    return Padding(
      padding: const EdgeInsets.only(top: 5),
      child: Wrap(
        spacing: 5,
        runSpacing: 4,
        children: counts.entries.map((e) {
          return Container(
            padding: const EdgeInsets.symmetric(
              horizontal: 8,
              vertical: 3,
            ),
            decoration: BoxDecoration(
              color: Colors.black38,
              borderRadius: BorderRadius.circular(15),
              border: Border.all(
                color: Colors.white12,
              ),
            ),
            child: Text(
              '${e.key} ${e.value}',
              style: const TextStyle(
                fontSize: 12,
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  // ================= CHAT UI =================

  @override
  Widget build(BuildContext context) {
    final me = auth.currentUser?.uid;

    if (me == null) {
      return const Center(
        child: Text('Please sign in'),
      );
    }

    return Column(
      children: [
        Expanded(
          child: StreamBuilder<
              QuerySnapshot<Map<String, dynamic>>>(
            stream: msgs
                .orderBy('time', descending: true)
                .limit(100)
                .snapshots(),
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return const Center(
                  child: Text('Could not load messages'),
                );
              }

              if (!snapshot.hasData) {
                return const Center(
                  child: CircularProgressIndicator(),
                );
              }

              final docs = snapshot.data!.docs;

              if (docs.isEmpty) {
                return const Center(
                  child: Text(
                    'No messages yet. Say hi!',
                    style: TextStyle(
                      color: Colors.white54,
                    ),
                  ),
                );
              }

              return ListView.builder(
                reverse: true,
                padding: const EdgeInsets.all(10),
                itemCount: docs.length,
                itemBuilder: (context, i) {
                  final m = docs[i].data();

                  final mine = m['uid'] == me;

                  final mentions =
                      (m['mentions'] as List?) ?? [];

                  final isMentioned =
                      mentions.contains(me);

                  return Align(
                    alignment: mine
                        ? Alignment.centerRight
                        : Alignment.centerLeft,
                    child: Container(
                      margin: const EdgeInsets.symmetric(
                        vertical: 3,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      constraints: BoxConstraints(
                        maxWidth:
                            MediaQuery.of(context).size.width *
                                0.75,
                      ),
                      decoration: BoxDecoration(
                        gradient: mine
                            ? const LinearGradient(
                                colors: [
                                  Color(0xFF0A84FF),
                                  Color(0xFF0050E6),
                                ],
                              )
                            : null,
                        color: mine
                            ? null
                            : const Color(0xFF131C2E),
                        border: isMentioned
                            ? Border.all(
                                color: kGold,
                                width: 1.5,
                              )
                            : null,
                        borderRadius: BorderRadius.only(
                          topLeft: const Radius.circular(18),
                          topRight: const Radius.circular(18),
                          bottomLeft: Radius.circular(
                            mine ? 18 : 4,
                          ),
                          bottomRight: Radius.circular(
                            mine ? 4 : 18,
                          ),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment:
                            CrossAxisAlignment.start,
                        children: [
                          if (!mine)
                            GestureDetector(
                              onTap: () {
                                final uid =
                                    (m['uid'] ?? '').toString();

                                if (uid.isEmpty) return;

                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) =>
                                        UserProfile(uid),
                                  ),
                                );
                              },
                              child: Text(
                                (m['name'] ?? '').toString(),
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: kBlue,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),

                          GestureDetector(
                            onLongPress: () {
                              messageMenu(
                                docs[i].id,
                                m,
                                mine,
                              );
                            },
                            child: content(m),
                          ),

                          if (m['edited'] == true)
                            const Padding(
                              padding: EdgeInsets.only(top: 4),
                              child: Text(
                                'edited',
                                style: TextStyle(
                                  fontSize: 10,
                                  color: Colors.white54,
                                  fontStyle: FontStyle.italic,
                                ),
                              ),
                            ),

                          reactionsRow(m),
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),

        if (uploading)
          const Padding(
            padding: EdgeInsets.symmetric(
              horizontal: 14,
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                  ),
                ),
                SizedBox(width: 10),
                Text(
                  'Uploading...',
                  style: TextStyle(
                    color: Colors.white60,
                  ),
                ),
              ],
            ),
          ),

        Padding(
          padding: const EdgeInsets.fromLTRB(
            10,
            6,
            10,
            10,
          ),
          child: Row(
            children: [
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    color: kCard,
                    borderRadius: BorderRadius.circular(30),
                    border: Border.all(
                      color: kBlue.withOpacity(0.6),
                    ),
                  ),
                  child: TextField(
                    controller: ctrl,
                    onSubmitted: (_) => send(),
                    decoration: InputDecoration(
                      hintText: 'Message...',
                      border: InputBorder.none,
                      contentPadding:
                          const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 14,
                      ),
                      suffixIcon: IconButton(
                        icon: const Icon(
                          Icons.attach_file,
                          color: kBlue,
                        ),
                        onPressed:
                            uploading ? null : attachMenu,
                      ),
                    ),
                  ),
                ),
              ),

              const SizedBox(width: 8),

              GestureDetector(
                onTap: (uploading || sending) ? null : send,
                child: Container(
                  width: 50,
                  height: 50,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const LinearGradient(
                      colors: [
                        Color(0xFF00A2FF),
                        Color(0xFF0050E6),
                      ],
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: kBlue.withOpacity(0.5),
                        blurRadius: 12,
                      ),
                    ],
                  ),
                  child: sending
                      ? const Padding(
                          padding: EdgeInsets.all(14),
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(
                          Icons.send,
                          color: Colors.white,
                        ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  void dispose() {
    ctrl.dispose();
    super.dispose();
  }
}
