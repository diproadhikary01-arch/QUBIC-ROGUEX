import 'dart:io' show File, Directory;
import 'dart:typed_data';
import 'package:pro_image_editor/pro_image_editor.dart';
import 'nickname.dart';
import 'dart:async';
import 'dart:convert';

import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
import 'notify.dart';
import 'planner.dart';
import 'chat_bg.dart';
import 'badges.dart';
import 'chat_extras.dart';
import 'chat_info.dart';
import 'staff.dart';
import 'schedule.dart';
import 'poll.dart';
import 'voice.dart';
import 'drafts.dart';
import 'message_menu.dart';
import 'inbox_feed.dart';
import 'inbox.dart';

final auth = FirebaseAuth.instance;
final db = FirebaseFirestore.instance;

const kBlue = Color(0xFF4C8DD9);
const kBg = Color(0xFF050A14);
const kCard = Color(0xFF0A1220);
const kGold = Color(0xFFFFC107);

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp(
    options: firebaseOptions,
  );

  await setupCalls();
  await initNotifications();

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
        // Top bars use the same colour as the status bar
        appBarTheme: const AppBarThemeData(
          backgroundColor: kBg,
          surfaceTintColor: Colors.transparent,
          scrolledUnderElevation: 0,
        ),
        // Slide between pages so two pages never show through each other
        pageTransitionsTheme: PageTransitionsTheme(
          builders: {
            TargetPlatform.android: CupertinoPageTransitionsBuilder(),
          },
        ),
      ),
      home: StreamBuilder<User?>(
        stream: auth.authStateChanges(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Scaffold(
              body: Center(
                child: CircularProgressIndicator(),
              ),
            );
          }

          return snapshot.data == null
              ? const LoginScreen()
              : const NewHome();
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
    startNotifications();
    startStaffListener();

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
      const GeneralChat(),
      const PrivateTab(),
      const PlannerTab(),
      const Leaderboard(),
    ];

    return Scaffold(
      backgroundColor: kBg,
      body: SafeArea(
        bottom: false,
        child: IndexedStack(
          index: i,
          // Hidden tabs are switched off, so they do not mark messages seen
          children: [
            for (var k = 0; k < pages.length; k++)
              TickerMode(enabled: k == i, child: pages[k]),
          ],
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
              icon: Icon(Icons.forum_outlined),
              selectedIcon: Icon(Icons.forum, color: kBlue),
              label: 'General',
            ),
            NavigationDestination(
              icon: Icon(Icons.lock_outline),
              selectedIcon: Icon(Icons.lock, color: kBlue),
              label: 'Private',
            ),
            NavigationDestination(
              icon: Icon(Icons.map_outlined),
              selectedIcon: Icon(Icons.map, color: kBlue),
              label: 'Planner',
            ),
            NavigationDestination(
              icon: Icon(Icons.emoji_events_outlined),
              selectedIcon: Icon(
                Icons.emoji_events,
                color: kBlue,
              ),
              label: 'Leaderboard',
            ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    stopNotifications();
    stopStaffListener();
    super.dispose();
  }
}

// ================= HEADER =================

class Header extends StatelessWidget {
  final String title;
  final String sub;
  final bool logo;
  final Widget? trailing;

  const Header(
    this.title,
    this.sub, {
    this.logo = false,
    this.trailing,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      // Same height as the General Chat header
      height: 61,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: kBg,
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
              width: 34,
              height: 34,
              margin: const EdgeInsets.only(right: 10),
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.black,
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
            child: Text(
              title.toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          if (trailing != null) trailing!,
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

// ================= INBOX =================

class Inbox extends StatelessWidget {
  const Inbox({super.key});

  // Profile button: shows the user's own picture
  Widget _profileButton(BuildContext context, String me) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: db.collection('users').doc(me).snapshots(),
      builder: (context, s) {
        final u = s.data?.data() ?? <String, dynamic>{};
        final photo = (u['photo'] ?? '').toString();
        ImageProvider? image;
        if (photo.isNotEmpty) {
          try {
            image = MemoryImage(base64Decode(photo));
          } catch (_) {
            image = null;
          }
        }
        return GestureDetector(
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => Scaffold(
                  backgroundColor: kBg,
                  appBar: AppBar(
                    backgroundColor: const Color(0xFF031428),
                    title: const Text('Profile'),
                  ),
                  body: const SafeArea(child: Profile()),
                ),
              ),
            );
          },
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: kCard,
              image: image == null
                  ? null
                  : DecorationImage(image: image, fit: BoxFit.cover),
              boxShadow: [
                BoxShadow(
                  color: kBlue.withOpacity(0.45),
                  blurRadius: 10,
                ),
              ],
            ),
            child: image == null
                ? const Icon(Icons.person, color: kBlue)
                : null,
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final me = auth.currentUser?.uid;

    if (me == null) {
      return const Center(child: Text('Please sign in'));
    }

    return Column(
      children: [
        Header(
          'Inbox',
          'Your messages',
          trailing: _profileButton(context, me),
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

              final users = snapshot.data!.docs
                  .where((d) => d.id != me)
                  .toList();

              return InboxFeed(
                me: me,
                users: users,
                builder: (docs, unread) => ListView(
                padding: const EdgeInsets.all(14),
                children: [
                  if (docs.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(20),
                      child: Center(
                        child: Text(
                          'No players yet.',
                          style: TextStyle(color: Colors.white60),
                        ),
                      ),
                    ),
                  ...docs.map((d) {
                    final u = d.data();
                    final n = (u['name'] ?? '?').toString();

                    final sub = [
                      '${u['role'] ?? ''}'.trim(),
                      lastSeenText(u),
                    ].where((x) => x.isNotEmpty).join('  •  ');

                    return GestureDetector(
                      key: ValueKey(d.id),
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
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFF0B2244), Color(0xFF07101F)],
                            begin: Alignment.centerLeft,
                            end: Alignment.centerRight,
                          ),
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(color: kBlue, width: 1.3),
                          boxShadow: [
                            BoxShadow(
                              color: kBlue.withOpacity(0.3),
                              blurRadius: 12,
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
                                    builder: (_) => UserProfile(d.id),
                                  ),
                                );
                              },
                              child: Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  avatar(u, n),
                                  Positioned(
                                    left: -7,
                                    top: -9,
                                    child: AvatarBadge(d.id),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          n,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 18,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      StaffBadge(uid: d.id),
                                    ],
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
                            UnreadCount(unread[d.id] ?? ''),
                            const Icon(
                              Icons.chevron_right,
                              color: kBlue,
                              size: 28,
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
                ],
                ),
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

    final otherUid = chatId.split('_').firstWhere(
          (x) => x != currentUid,
          orElse: () => '',
        );

    return Scaffold(
      resizeToAvoidBottomInset: true,
      backgroundColor: kBg,
      appBar: AppBar(
        backgroundColor: kBg,
        titleSpacing: 0,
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
              // Tapping the name opens the chat details
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => ChatInfoPage(
                      chatId: chatId,
                      title: name,
                      otherUid: otherUid,
                      photo: avatar(user, name, r: 56),
                    ),
                  ),
                ),
                child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Nick(
                    chatId,
                    otherUid,
                    name,
                    style: const TextStyle(
                        fontSize: 20, fontWeight: FontWeight.bold),
                  ),
                  StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                    stream: db.collection('users').doc(otherUid).snapshots(),
                    builder: (context, s) {
                      final u2 = s.data?.data() ?? <String, dynamic>{};
                      if (lastSeenText(u2).isEmpty) {
                        return const SizedBox.shrink();
                      }
                      return Text(
                        lastSeenText(u2),
                        style: TextStyle(
                          fontSize: 12,
                          color: isOnline(u2)
                              ? Colors.greenAccent
                              : Colors.white54,
                        ),
                      );
                    },
                  ),
                ],
              ),
              ),
            ),
          ],
        ),
        // Lifts the buttons so they line up with the name, not the last seen
        actions: [
          StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
            stream: db.collection('users').doc(otherUid).snapshots(),
            builder: (context, s) => Padding(
              padding: EdgeInsets.only(
                  bottom: lastSeenText(s.data?.data() ?? {}).isEmpty ? 0 : 18),
              child: CallButtons(chatId: chatId, title: name),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(children: [
          CallBanner(chatId, name),
          Expanded(child: ChatView(chatId)),
        ]),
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
      appBar: AppBar(backgroundColor: Colors.transparent),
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

  final bool compact;

  const ChatView(this.chatId, {this.compact = false, super.key});

  @override
  State<ChatView> createState() => _ChatViewState();
}

class _ChatViewState extends State<ChatView> {
  final ctrl = TextEditingController();

  bool uploading = false;
  bool sending = false;
  bool recording = false;

  // The message being replied to
  Map<String, String>? replyTo;

  late final ChatSignals signals;
  StreamSubscription<bool>? adminSub;
  bool canPin = false;

  bool get isDirect =>
      widget.chatId != 'squad_room' && !widget.chatId.startsWith('groups/');

  final inputFocus = FocusNode();
  Set<String> hidden = {};
  StreamSubscription? hiddenSub;

  @override
  void initState() {
    super.initState();
    signals = ChatSignals(msgs.parent!);
    // Messages that I removed only for myself
    final uid = auth.currentUser?.uid;
    if (uid != null) {
      hiddenSub = FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .snapshots()
          .listen((d) {
        final ids = Set<String>.from(d.data()?['hidden'] ?? const []);
        if (mounted) setState(() => hidden = ids);
      });
    }
    _restoreDraft();
    // In General Chat only admins can pin
    if (widget.chatId == 'squad_room') {
      adminSub = adminStream().listen((v) {
        if (mounted) setState(() => canPin = v);
      });
    } else {
      canPin = true;
    }
  }

  // Brings back what was typed here before, then keeps it saved
  Future<void> _restoreDraft() async {
    await loadDrafts();
    if (!mounted) return;
    if (ctrl.text.isEmpty) {
      final text = draftOf(widget.chatId);
      ctrl.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    }
    ctrl.addListener(() => saveDraft(widget.chatId, ctrl.text));
  }

  double get _fs => widget.compact ? 13.0 : 15.0;

  CollectionReference<Map<String, dynamic>> get msgs {
    if (widget.chatId.startsWith('groups/')) {
      final groupId = widget.chatId.substring(7);

      return db.collection('groups').doc(groupId).collection('messages');
    }

    return db.collection('chats').doc(widget.chatId).collection('messages');
  }

  // ================= MENTION SYSTEM =================

  Future<List<String>> findMentionedUsers(String text) async {
    final currentUid = auth.currentUser?.uid;

    // No '@' means no mention, so do not load the whole user list
    if (currentUid == null || !text.contains('@')) return [];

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

      if (matched) mentioned.add(doc.id);
    }

    return mentioned;
  }

  // ================= @ SUGGESTIONS =================

  // The players of this chat, read the first time "@" is typed
  Future<List<String>>? _people;

  Future<List<String>> _loadPeople() async {
    Set<String>? ids; // null = everyone, for General Chat
    if (widget.chatId.startsWith('groups/')) {
      final group =
          await db.collection('groups').doc(widget.chatId.substring(7)).get();
      ids = {for (final id in (group.data()?['members'] as List?) ?? []) '$id'};
    } else if (isDirect) {
      ids = widget.chatId.split('_').toSet();
    }
    final users = await db.collection('users').get();
    return [
      for (final d in users.docs)
        if (d.id != auth.currentUser?.uid && (ids == null || ids.contains(d.id)))
          (d.data()['name'] ?? '').toString().trim()
    ]..removeWhere((name) => name.isEmpty);
  }

  // The "@..." being typed just before the cursor
  RegExpMatch? _typingMention(TextEditingValue value) {
    final cursor = value.selection.baseOffset;
    if (cursor < 0 || cursor > value.text.length) return null;
    return RegExp(r'(?:^|\s)@([^\s@]*)$')
        .firstMatch(value.text.substring(0, cursor));
  }

  void _pickMention(String name) {
    final value = ctrl.value;
    final match = _typingMention(value);
    if (match == null) return;
    final cursor = value.selection.baseOffset;
    final start = cursor - match.group(1)!.length - 1; // the "@"
    final insert = '@${name.replaceAll(RegExp(r'\s+'), '_')} ';
    ctrl.value = TextEditingValue(
      text: value.text.replaceRange(start, cursor, insert),
      selection: TextSelection.collapsed(offset: start + insert.length),
    );
  }

  Widget mentionList() {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: ctrl,
      builder: (context, value, _) {
        final match = _typingMention(value);
        if (match == null || recording) return const SizedBox.shrink();
        final typed = match.group(1)!.toLowerCase().replaceAll('_', ' ');
        return FutureBuilder<List<String>>(
          future: _people ??= _loadPeople(),
          builder: (context, s) {
            final names = [
              for (final name in s.data ?? const <String>[])
                if (name.toLowerCase().contains(typed)) name
            ];
            if (names.isEmpty) return const SizedBox.shrink();
            return Container(
              margin: const EdgeInsets.symmetric(horizontal: 12),
              constraints: const BoxConstraints(maxHeight: 160),
              decoration: BoxDecoration(
                color: kCard,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: kBlue.withOpacity(0.5)),
              ),
              child: Material(
                type: MaterialType.transparency,
                child: ListView(
                  shrinkWrap: true,
                  padding: EdgeInsets.zero,
                  children: [
                    for (final name in names)
                      ListTile(
                        dense: true,
                        visualDensity: VisualDensity.compact,
                        leading: const Icon(Icons.alternate_email,
                            color: kBlue, size: 18),
                        title: Text(name),
                        onTap: () => _pickMention(name),
                      ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  // ================= SEND MESSAGE =================

  Future<bool> sendMsg({
    String text = '',
    String type = 'text',
    String url = '',
    String fileName = '',
    bool announce = false,
    int seconds = 0,
  }) async {
    final u = auth.currentUser;
    if (u == null) return false;

    try {
      final mentions = text.isEmpty
          ? <String>[]
          : await findMentionedUsers(text);

      final reply = replyTo;

      final ref = await msgs.add({
        if (reply != null) 'replyTo': reply,
        if (seconds > 0) 'seconds': seconds,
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
      pushNotify(ref.path);
      if (mounted && identical(replyTo, reply)) {
        setState(() => replyTo = null);
      }
      return true;
    } catch (e) {
      if (!mounted) return false;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Message failed: $e')),
      );
      return false;
    }
  }

  Future<void> send() async {
    final t = ctrl.text.trim();

    if (t.isEmpty || uploading || sending) return;

    setState(() => sending = true);

    try {
      final sent = await sendMsg(text: t);

      // A message that failed stays in the box
      if (sent && mounted) {
        ctrl.clear();
        signals.stopTyping();
      }
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  // ================= VOICE =================

  Future<void> sendVoice(String path, int seconds) async {
    setState(() {
      recording = false;
      uploading = true;
    });
    try {
      final url = await uploadFile(path, 'voice.m4a');
      await sendMsg(
        type: 'audio',
        url: url,
        fileName: 'Voice message',
        seconds: seconds,
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not send: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => uploading = false);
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

        if (x != null && mounted) {
          // Draw, text, stickers, crop and colours before sending
          final edited = await Navigator.push<Uint8List>(
            context,
            MaterialPageRoute(
              builder: (editor) => ProImageEditor.file(
                File(x.path),
                callbacks: ProImageEditorCallbacks(
                  onImageEditingComplete: (bytes) async =>
                      Navigator.pop(editor, bytes),
                ),
              ),
            ),
          );
          // Closed without pressing done: nothing is sent
          if (edited != null) {
            final folder = await Directory.systemTemp.createTemp('edit');
            final file = File('${folder.path}/photo.jpg');
            await file.writeAsBytes(edited);
            path = file.path;
            name = 'photo.jpg';
          }
        }
      } else if (kind == 'video') {
        final x = await ImagePicker().pickVideo(
          source: ImageSource.gallery,
        );

        path = x?.path;
        name = x?.name;
      }

      if (path == null || !mounted) return;

      setState(() => uploading = true);

      final url = await uploadFile(path, name ?? 'file');

      await sendMsg(
        type: kind == 'camera' ? 'image' : kind,
        url: url,
        fileName: name ?? 'file',
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not send: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => uploading = false);
    }
  }

  void attachMenu() {
    Widget item(IconData icon, String label, String kind) {
      return ListTile(
        leading: Icon(icon, color: kBlue),
        title: Text(label),
        onTap: () {
          Navigator.pop(context);
          attach(kind);
        },
      );
    }

    Widget page(IconData icon, String label, Widget target) {
      return ListTile(
        leading: Icon(icon, color: kBlue),
        title: Text(label),
        onTap: () {
          Navigator.pop(context);
          Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => target),
          );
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
              // Private groups also get Schedule and Polls here
              if (widget.chatId.startsWith('groups/')) ...[
                page(Icons.event, 'Schedule',
                    SchedulePage(groupId: widget.chatId.substring(7))),
                page(Icons.poll, 'Polls',
                    PollPage(groupId: widget.chatId.substring(7))),
              ],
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
          const SnackBar(content: Text('Could not open link')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not open file: $e')),
        );
      }
    }
  }

  // ================= LINK + MENTION TEXT =================

  Widget linkText(String text, {bool announce = false}) {
    final re = RegExp(
      r'((https?://|www\.)[^\s]+)|(@[^\s@]+)',
      caseSensitive: false,
    );

    final spans = <InlineSpan>[];
    int last = 0;

    for (final m in re.allMatches(text)) {
      if (m.start > last) {
        spans.add(TextSpan(text: text.substring(last, m.start)));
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
        final url = raw.startsWith('http') ? raw : 'https://$raw';

        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            child: GestureDetector(
              onTap: () => open(url),
              child: Text(
                raw,
                style: TextStyle(
                  color: const Color(0xFF7CC4FF),
                  decoration: TextDecoration.underline,
                  fontSize: _fs,
                ),
              ),
            ),
          ),
        );
      }

      last = m.end;
    }

    if (last < text.length) {
      spans.add(TextSpan(text: text.substring(last)));
    }

    final body = Text.rich(
      TextSpan(children: spans),
      style: TextStyle(fontSize: _fs),
    );

    if (!announce) return body;

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.black26,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: kGold, width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.campaign, color: kGold, size: 18),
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
                  child: Center(child: CircularProgressIndicator()),
                );
              },
              errorBuilder: (_, __, ___) {
                return const Text('Image unavailable');
              },
            ),
          ),
        ),
      );
    } else if (type == 'audio' && url.isNotEmpty) {
      children.add(
        VoiceBubble(
          url,
          (m['seconds'] as num?)?.toInt() ?? 0,
          key: ValueKey(url),
        ),
      );
    } else if ((type == 'video' || type == 'file') && url.isNotEmpty) {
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
        linkText(text, announce: m['announce'] == true),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    );
  }

  // ================= REACTIONS =================

  Future<void> react(String id, String emoji) async {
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
        'reactions.$me': current == emoji ? FieldValue.delete() : emoji,
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Reaction failed: $e')),
        );
      }
    }
  }

  // Used by the menu and by swiping a message
  void startReply(String id, Map<String, dynamic> m) {
    // Open the keyboard, after the long press menu has closed
    Future.delayed(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      inputFocus.requestFocus();
      SystemChannels.textInput.invokeMethod('TextInput.show');
    });
    setState(() {
      replyTo = {
        'id': id,
        'name': (m['name'] ?? '').toString(),
        'text': previewText(m),
      };
    });
  }

  // ================= MESSAGE MENU =================

  void messageMenu(String id, Map<String, dynamic> m, bool mine) {
    if (m['deleted'] == true) return;
    final isText = (m['type'] ?? 'text') == 'text';
    final ref = msgs.doc(id);

    void fail(String what, Object e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('$what failed: $e')));
    }

    showMessageActions(
      context,
      mine: mine,
      isText: isText,
      text: (m['text'] ?? '').toString(),
      onReact: (e) => react(id, e),
      onReply: () => startReply(id, m),
      onForward: () => forwardMessage(context, m),
      onPin: canPin
          ? () => signals.pin(id).catchError((e) => fail('Pin', e))
          : null,
      onEdit: mine && isText ? () => editMessage(ref, m) : null,
      onDelete: () => askDelete(id, m, mine),
    );
  }

  Future<void> askDelete(String id, Map<String, dynamic> m, bool mine) async {
    final choice = await showDialog<String>(
      context: context,
      builder: (d) => SimpleDialog(
        title: const Text('Delete message'),
        children: [
          if (mine)
            SimpleDialogOption(
              padding: const EdgeInsets.all(20),
              onPressed: () => Navigator.pop(d, 'unsend'),
              child: const Text('Unsend (remove for everyone)'),
            ),
          SimpleDialogOption(
            padding: const EdgeInsets.all(20),
            onPressed: () => Navigator.pop(d, 'me'),
            child: const Text('Remove for you (others can still see it)'),
          ),
        ],
      ),
    );
    if (choice == null) return;
    try {
      if (choice == 'unsend') {
        // The message stays as a short "unsent" line
        await msgs.doc(id).set({
          'uid': m['uid'],
          'name': m['name'],
          'time': m['time'],
          'type': 'text',
          'text': 'Unsent a message',
          'deleted': true,
        });
      } else {
        await FirebaseFirestore.instance
            .collection('users')
            .doc(auth.currentUser!.uid)
            .set({
          'hidden': FieldValue.arrayUnion([id]),
        }, SetOptions(merge: true));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Delete failed: $e')));
      }
    }
  }

  void editMessage(DocumentReference<Map<String, dynamic>> ref,
      Map<String, dynamic> m) {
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
                                          content: Text('Edit failed: $e')),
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
  }

  // ================= CHAT UI =================

  @override
  Widget build(BuildContext context) {
    final me = auth.currentUser?.uid;

    if (me == null) {
      return const Center(child: Text('Please sign in'));
    }

    return Stack(
      children: [
        // animated background behind every chat
        const Positioned.fill(child: ChatBackground()),
        Column(
          children: [
            PinBanner(signals, msgs, canPin),
            Expanded(
              child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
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

                  final docs = snapshot.data!.docs
                      .where((d) => !hidden.contains(d.id))
                      .toList();

                  if (docs.isEmpty) {
                    return const Center(
                      child: Text(
                        'No messages yet. Say hi!',
                        style: TextStyle(color: Colors.white54),
                      ),
                    );
                  }

                  // Mark as seen only while this chat is really on screen
                  if (TickerMode.of(context) &&
                      (ModalRoute.of(context)?.isCurrent ?? true)) {
                    for (final d in docs) {
                      final data = d.data();
                      final time = data['time'];
                      if (data['uid'] != me && time is Timestamp) {
                        signals.markSeen(time);
                        break;
                      }
                    }
                  }


                  return ListView.builder(
                    reverse: true,
                    padding: const EdgeInsets.all(10),
                    itemCount: docs.length,
                    itemBuilder: (context, i) {
                      final m = docs[i].data();
                      final mine = m['uid'] == me;

                      final mentions = (m['mentions'] as List?) ?? [];
                      final isMentioned = mentions.contains(me);

                      // Quoted message of a reply
                      final quote = m['replyTo'] is Map
                          ? Map<String, dynamic>.from(m['replyTo'] as Map)
                          : null;
                      var quoteText = '';
                      if (quote != null) {
                        final found =
                            docs.where((d) => d.id == quote['id']).toList();
                        quoteText = found.isNotEmpty
                            ? previewText(found.first.data())
                            : docs.length < 100
                                ? 'Message removed'
                                : (quote['text'] ?? '').toString();
                      }

                      // A plain photo is shown without a coloured frame
                      final photoOnly = m['type'] == 'image' &&
                          m['deleted'] != true &&
                          quote == null &&
                          '${m['text'] ?? ''}'.isEmpty;

                      final Widget bubble = isCallNote(m) ? CallNote(m) : SwipeToReply(
                        key: ValueKey(docs[i].id),
                        mine: mine,
                        onReply: () => startReply(docs[i].id, m),
                        child: Align(
                          alignment: mine
                              ? Alignment.centerRight
                              : Alignment.centerLeft,
                          // Long press anywhere on the bubble opens the menu
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onLongPress: () {
                              messageMenu(docs[i].id, m, mine);
                            },
                            child: Stack(children: [
                              Padding(
                                padding: EdgeInsets.only(
                                    bottom: (m['reactions'] as Map?)
                                                ?.isNotEmpty ==
                                            true
                                        ? 14
                                        : 0),
                                child: Container(
                              margin: const EdgeInsets.symmetric(vertical: 3),
                              padding: photoOnly
                                  ? EdgeInsets.zero
                                  : const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 10,
                                    ),
                              constraints: BoxConstraints(
                                maxWidth:
                                    MediaQuery.sizeOf(context).width * 0.75,
                              ),
                              decoration: BoxDecoration(
                                gradient: mine && !photoOnly
                                    ? const LinearGradient(
                                        colors: [
                                          Color(0xFF3F7FC9),
                                          Color(0xFF2B579A),
                                        ],
                                      )
                                    : null,
                                color: mine || photoOnly
                                    ? null
                                    : const Color(0xFF131C2E).withOpacity(0.93),
                                border: isMentioned
                                    ? Border.all(color: kGold, width: 1.5)
                                    : null,
                                borderRadius: BorderRadius.only(
                                  topLeft: const Radius.circular(18),
                                  topRight: const Radius.circular(18),
                                  bottomLeft: Radius.circular(mine ? 18 : 4),
                                  bottomRight: Radius.circular(mine ? 4 : 18),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (!mine)
                                    GestureDetector(
                                      onTap: () {
                                        final uid = (m['uid'] ?? '').toString();
                                        if (uid.isEmpty) return;

                                        Navigator.push(
                                          context,
                                          MaterialPageRoute(
                                            builder: (_) => UserProfile(uid),
                                          ),
                                        );
                                      },
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          AvatarBadge(
                                            (m['uid'] ?? '').toString(),
                                            size: 18,
                                            gap: 4,
                                          ),
                                          Nick(
                                            widget.chatId,
                                            (m['uid'] ?? '').toString(),
                                            (m['name'] ?? '').toString(),
                                            style: TextStyle(
                                              fontSize: widget.compact ? 10 : 11,
                                              color: kBlue,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                          const SizedBox(width: 4),
                                          StaffBadge(
                                            uid: (m['uid'] ?? '').toString(),
                                            size: 9,
                                          ),
                                        ],
                                      ),
                                    ),
                                  if (quote != null)
                                    QuoteBox(
                                      (quote['name'] ?? '').toString(),
                                      quoteText,
                                    ),
                                  if (m['deleted'] == true)
                                    Text(
                                      mine
                                          ? 'You unsent a message'
                                          : '${m['name'] ?? 'Player'} unsent a message',
                                      style: const TextStyle(
                                          fontStyle: FontStyle.italic,
                                          color: Colors.white60),
                                    )
                                  else
                                    content(m),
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
                                ],
                              ),
                            ),
                              ),
                              if ((m['reactions'] as Map?)?.isNotEmpty == true)
                                Positioned(
                                    right: 8,
                                    bottom: 0,
                                    child: ReactionBadge(m)),
                            ]),
                          ),
                        ),
                      );

                      final sent = m['time'];
                      // "Seen" pictures only under the last message of the chat
                      if (i != 0 || sent is! Timestamp) return bubble;

                      return Column(
                        crossAxisAlignment: m['uid'] == me
                            ? CrossAxisAlignment.end
                            : CrossAxisAlignment.start,
                        children: [
                          bubble,
                          AnimatedBuilder(
                            animation: signals,
                            builder: (context, _) {
                              final people = signals.seenBy(sent)
                                ..remove(m['uid']); // not the sender
                              if (people.isEmpty) {
                                return const SizedBox.shrink();
                              }
                              return SeenAvatars(people);
                            },
                          ),
                        ],
                      );
                    },
                  );
                },
              ),
            ),

            if (uploading)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 14),
                child: Row(
                  children: [
                    SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    SizedBox(width: 10),
                    Text(
                      'Uploading...',
                      style: TextStyle(color: Colors.white60),
                    ),
                  ],
                ),
              ),

            AnimatedBuilder(
              animation: signals,
              builder: (context, _) {
                if (signals.typingText.isEmpty) {
                  return const SizedBox.shrink();
                }
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      signals.typingText,
                      style: const TextStyle(
                        fontSize: 12,
                        fontStyle: FontStyle.italic,
                        color: Colors.white60,
                      ),
                    ),
                  ),
                );
              },
            ),

            if (replyTo != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Row(
                  children: [
                    const Icon(Icons.reply, color: kBlue, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${replyTo!['name']}: ${replyTo!['text']}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.white70,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () => setState(() => replyTo = null),
                    ),
                  ],
                ),
              ),

            mentionList(),

            // ================= KEYBOARD SAFE MESSAGE INPUT =================

            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
                child: recording
                    ? VoiceRecordBar(
                        onCancel: () {
                          if (mounted) setState(() => recording = false);
                        },
                        onSend: sendVoice,
                      )
                    : Row(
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
                          focusNode: inputFocus,
                          onSubmitted: (_) => send(),
                          onChanged: signals.typing,
                          decoration: InputDecoration(
                            hintText: 'Message...',
                            border: InputBorder.none,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 14,
                            ),
                            suffixIcon: IconButton(
                              icon: const Icon(
                                Icons.attach_file,
                                color: kBlue,
                              ),
                              onPressed: uploading ? null : attachMenu,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ValueListenableBuilder<TextEditingValue>(
                      valueListenable: ctrl,
                      builder: (context, value, _) {
                        final mic = value.text.trim().isEmpty;
                        return GestureDetector(
                        onTap: (uploading || sending)
                            ? null
                            : mic
                                ? () => setState(() => recording = true)
                                : send,
                        child: Container(
                          width: 50,
                          height: 50,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: const LinearGradient(
                              colors: [
                                Color(0xFF4C93D2),
                                Color(0xFF2B579A),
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
                              : Icon(
                                  mic ? Icons.mic : Icons.send,
                                  color: Colors.white,
                                ),
                        ),
                      );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  @override
  void dispose() {
    adminSub?.cancel();
    hiddenSub?.cancel();
    signals.dispose();
    ctrl.dispose();
    inputFocus.dispose();
    super.dispose();
  }
}
