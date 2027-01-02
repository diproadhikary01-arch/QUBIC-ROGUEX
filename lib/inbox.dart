// Inbox cards and the unread badges of the bottom bar.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import 'main.dart';
import 'profile.dart';
import 'user_profile.dart';
import 'squad.dart';
import 'staff.dart';
import 'notify.dart';
import 'nickname.dart';
import 'chat_extras.dart';
import 'groups.dart';
import 'leaderboard.dart';
import 'badges.dart' show AvatarBadge;
import 'inbox_feed.dart';
import 'planner.dart';
import 'call.dart';
import 'alarms.dart';
import 'drafts.dart';
import 'update.dart';

typedef _Ref = DocumentReference<Map<String, dynamic>>;

String _chatId(String a, String b) => ([a, b]..sort()).join('_');

// ================= HOME =================

class NewHome extends StatefulWidget {
  const NewHome({super.key});

  @override
  State<NewHome> createState() => _NewHomeState();
}

class _NewHomeState extends State<NewHome> {
  int i = 0;

  @override
  void initState() {
    super.initState();
    startPresence();
    startCalls();
    startAlarms();
    loadDrafts();
    startNotifications();
    startStaffListener();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) checkForUpdate(context);
    });
  }

  @override
  void dispose() {
    stopNotifications();
    stopCalls();
    stopAlarms();
    stopStaffListener();
    super.dispose();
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
      bottomNavigationBar: NavigationBar(
        backgroundColor: const Color(0xFF070D18),
        indicatorColor: kBlue.withOpacity(0.25),
        selectedIndex: i,
        onDestinationSelected: (v) => setState(() => i = v),
        destinations: navItems(),
      ),
    );
  }
}

// ================= BOTTOM BAR =================

List<Widget> navItems() {
  NavigationDestination item(IconData off, IconData on, String label,
      [String? count]) {
    Widget wrap(Widget icon) =>
        count == null ? icon : _NavBadge(count, icon);
    return NavigationDestination(
      icon: wrap(Icon(off)),
      selectedIcon: wrap(Icon(on, color: kBlue)),
      label: label,
    );
  }

  return [
    item(Icons.chat_bubble_outline, Icons.chat_bubble, 'Inbox', 'inbox'),
    item(Icons.forum_outlined, Icons.forum, 'General', 'general'),
    item(Icons.lock_outline, Icons.lock, 'Private', 'private'),
    item(Icons.map_outlined, Icons.map, 'Planner'),
    item(Icons.emoji_events_outlined, Icons.emoji_events, 'Leaderboard'),
  ];
}

// Red number of new messages on a bottom bar icon
class _NavBadge extends StatefulWidget {
  final String kind;
  final Widget child;

  const _NavBadge(this.kind, this.child);

  @override
  State<_NavBadge> createState() => _NavBadgeState();
}

class _NavBadgeState extends State<_NavBadge> {
  final me = auth.currentUser!.uid;
  final List<StreamSubscription<dynamic>> subs = [];
  final Set<String> watched = {};
  final Map<String, List<Map<String, dynamic>>> messages = {};
  final Map<String, Timestamp?> seen = {};

  @override
  void initState() {
    super.initState();
    if (widget.kind == 'general') {
      watch(db.collection('chats').doc('squad_room'));
    } else if (widget.kind == 'inbox') {
      subs.add(db.collection('users').snapshots().listen((s) {
        for (final d in s.docs) {
          if (d.id != me) {
            watch(db.collection('chats').doc(_chatId(me, d.id)));
          }
        }
      }, onError: (_) {}));
    } else {
      subs.add(db
          .collection('groups')
          .where('members', arrayContains: me)
          .snapshots()
          .listen((s) {
        for (final d in s.docs) {
          watch(d.reference);
        }
      }, onError: (_) {}));
    }
  }

  void watch(_Ref chat) {
    if (!watched.add(chat.path)) return;
    subs.add(chat
        .collection('messages')
        .orderBy('time', descending: true)
        .limit(30)
        .snapshots()
        .listen((s) {
      if (mounted) {
        setState(
            () => messages[chat.path] = [
                  for (final d in s.docs) shortCall(d.data())
                ]);
      }
    }, onError: (_) {}));
    subs.add(chat.collection('meta').doc('state').snapshots().listen((s) {
      final all = s.data()?['seen'];
      final mine = all is Map ? all[me] : null;
      final at = mine is Map ? mine['at'] : null;
      if (mounted) {
        setState(() => seen[chat.path] = at is Timestamp ? at : null);
      }
    }, onError: (_) {}));
  }

  int get total {
    var count = 0;
    messages.forEach((path, list) {
      // Wait for the seen data, so the number does not flash on start
      if (!seen.containsKey(path)) return;
      final last = seen[path];
      for (final m in list) {
        final t = m['time'];
        if (m['uid'] == me || t is! Timestamp) break;
        if (last != null && t.compareTo(last) <= 0) break;
        count++;
      }
    });
    return count;
  }

  @override
  void dispose() {
    for (final s in subs) {
      s.cancel();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final n = total;
    return Badge(
      isLabelVisible: n > 0,
      label: Text(n > 99 ? '99+' : '$n'),
      child: widget.child,
    );
  }
}

// ================= INBOX =================

class Inbox extends StatefulWidget {
  const Inbox({super.key});

  @override
  State<Inbox> createState() => _InboxState();
}

class _InboxState extends State<Inbox> {
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _users =
      db.collection('users').snapshots();
  late final Timer _timer;
  String query = '';

  @override
  void initState() {
    super.initState();
    // Keeps the "Active now" row correct when somebody leaves
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final me = auth.currentUser?.uid;
    if (me == null) return const Center(child: Text('Please sign in'));

    return Column(children: [
      Header('Inbox', 'Your messages', trailing: _profileButton(context, me)),
      const InboxCalls(),
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
        child: TextField(
          onChanged: (v) => setState(() => query = v.trim().toLowerCase()),
          decoration: InputDecoration(
            hintText: 'Search players',
            prefixIcon: const Icon(Icons.search, color: kBlue),
            isDense: true,
            filled: true,
            fillColor: kCard,
            border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(30),
                borderSide: BorderSide.none),
          ),
        ),
      ),
      Expanded(
        child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _users,
          builder: (context, s) {
            if (s.hasError) {
              return const Center(child: Text('Could not load inbox'));
            }
            if (!s.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            // Read from my own profile here, so the icon changes at once
            final muted = activeMutes(
                s.data!.docs.where((d) => d.id == me).firstOrNull?.data());
            return InboxFeed(
              me: me,
              users: s.data!.docs.where((d) => d.id != me).toList(),
              builder: (docs, unread) {
                final shown = docs
                    .where((d) => '${d.data()['name'] ?? ''}'
                        .toLowerCase()
                        .contains(query))
                    .toList();
                final online =
                    docs.where((d) => isOnline(d.data())).toList();
                return ListView(
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 14),
                  children: [
                    if (query.isEmpty && online.isNotEmpty) ...[
                      _label('ACTIVE NOW'),
                      SizedBox(
                        height: 88,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          children: [
                            for (final d in online)
                              _activePlayer(me, d.id, d.data()),
                          ],
                        ),
                      ),
                    ],
                    _label('CHATS'),
                    if (shown.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(24),
                        child: Center(child: Text('No players found.')),
                      ),
                    for (final d in shown)
                      _InboxCard(
                        key: ValueKey(d.id),
                        me: me,
                        uid: d.id,
                        user: d.data(),
                        unread: unread[d.id] ?? '',
                        muted: muted.contains(_chatId(me, d.id)),
                      ),
                  ],
                );
              },
            );
          },
        ),
      ),
    ]);
  }

  Widget _label(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
        child: Text(text,
            style: const TextStyle(
                color: kBlue,
                fontSize: 12,
                letterSpacing: 2,
                fontWeight: FontWeight.w800)),
      );

  Widget _activePlayer(String me, String uid, Map<String, dynamic> user) {
    final name = (user['name'] ?? '?').toString();
    return GestureDetector(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => PrivateChat(
              chatId: _chatId(me, uid), user: user, name: name),
        ),
      ),
      child: SizedBox(
        width: 72,
        child: Column(children: [
          Container(
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: const Color(0xFF31D158), width: 2),
            ),
            child: _face(user, name, 25),
          ),
          const SizedBox(height: 5),
          Text(name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12)),
        ]),
      ),
    );
  }

  // Shows the user's own picture and opens the profile
  Widget _profileButton(BuildContext context, String me) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: db.collection('users').doc(me).snapshots(),
      builder: (context, s) {
        final photo = (s.data?.data()?['photo'] ?? '').toString();
        return GestureDetector(
          onTap: () => Navigator.push(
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
          ),
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: kCard,
              image: photo.isEmpty
                  ? null
                  : DecorationImage(
                      image: MemoryImage(base64Decode(photo)),
                      fit: BoxFit.cover),
            ),
            child:
                photo.isEmpty ? const Icon(Icons.person, color: kBlue) : null,
          ),
        );
      },
    );
  }
}

// A player without a picture gets a letter on their own colour
Widget _face(Map<String, dynamic> user, String name, double r) {
  if ('${user['photo'] ?? ''}'.isNotEmpty) return avatar(user, name, r: r);
  const colors = [
    Color(0xFF1E6FD9),
    Color(0xFF7A4FD6),
    Color(0xFF0F8F7E),
    Color(0xFFC2562B),
    Color(0xFFB23A6B),
  ];
  final n = name.runes.fold<int>(0, (a, b) => a + b);
  return Padding(
    padding: const EdgeInsets.all(2),
    child: CircleAvatar(
      radius: r,
      backgroundColor: colors[n % colors.length],
      child: Text(
          name.isEmpty ? '?' : String.fromCharCode(name.runes.first).toUpperCase(),
          style: TextStyle(
              color: Colors.white,
              fontSize: r * 0.8,
              fontWeight: FontWeight.w800)),
    ),
  );
}

class _InboxCard extends StatelessWidget {
  final String me;
  final String uid;
  final Map<String, dynamic> user;
  final String unread;
  final bool muted;

  const _InboxCard({
    required this.muted,
    required this.me,
    required this.uid,
    required this.user,
    required this.unread,
    super.key,
  });

  String _preview(Map<String, dynamic> m) {
    final mine = m['uid'] == me ? 'You: ' : '';
    final type = (m['type'] ?? 'text').toString();
    final body = type == 'image'
        ? '📷 Photo'
        : type == 'video'
            ? '🎬 Video'
            : type == 'audio'
                ? '🎤 Voice message'
                : (m['text'] ?? '').toString().replaceAll('\n', ' ');
    return '$mine$body';
  }

  String _ago(dynamic t) {
    if (t is! Timestamp) return 'now';
    final d = DateTime.now().difference(t.toDate());
    if (d.inMinutes < 1) return 'now';
    if (d.inHours < 1) return '${d.inMinutes}m';
    if (d.inDays < 1) return '${d.inHours}h';
    return '${d.inDays}d';
  }

  @override
  Widget build(BuildContext context) {
    final name = (user['name'] ?? '?').toString();
    final fresh = unread.isNotEmpty;
    final id = _chatId(me, uid);

    return GestureDetector(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => PrivateChat(chatId: id, user: user, name: name),
        ),
      ),
      behavior: HitTestBehavior.opaque,
      child: Container(
        margin: const EdgeInsets.only(bottom: 2),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        // Only a chat with new messages is highlighted
        decoration: BoxDecoration(
          color: fresh ? kBlue.withOpacity(0.16) : null,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(children: [
          GestureDetector(
            onTap: () => Navigator.push(context,
                MaterialPageRoute(builder: (_) => UserProfile(uid))),
            child: Stack(clipBehavior: Clip.none, children: [
              _face(user, name, 26),
              Positioned(left: -7, top: -9, child: AvatarBadge(uid)),
              Positioned(right: -1, bottom: -1, child: _OnlineDot(user)),
            ]),
          ),
          const SizedBox(width: 14),
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Flexible(
                  child: Nick(id, uid, name,
                      style: TextStyle(
                          fontSize: 17,
                          fontWeight:
                              fresh ? FontWeight.w700 : FontWeight.w400)),
                ),
                if (muted)
                  const Padding(
                    padding: EdgeInsets.only(left: 4),
                    child: Icon(Icons.notifications_off,
                        size: 16, color: Colors.white54),
                  ),
                const SizedBox(width: 6),
                StaffBadge(uid: uid),
              ]),
              const SizedBox(height: 3),
              ValueListenableBuilder<Map<String, String>>(
                valueListenable: drafts,
                builder: (context, _, __) =>
                    StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                stream: db
                    .collection('chats')
                    .doc(id)
                    .collection('messages')
                    .orderBy('time', descending: true)
                    .limit(1)
                    .snapshots(),
                builder: (context, s) {
                  final docs = s.data?.docs ?? [];
                  // No chat yet: show the role and last seen
                  final text = docs.isEmpty
                      ? ['${user['role'] ?? ''}'.trim(), lastSeenText(user)]
                          .where((x) => x.isNotEmpty)
                          .join('  •  ')
                      : _preview(shortCall(docs.first.data()));
                  final style = TextStyle(
                      color: fresh ? Colors.white : Colors.white54,
                      fontWeight: fresh ? FontWeight.w700 : FontWeight.w400);
                  final draft = draftOf(id).replaceAll('\n', ' ');
                  if (draft.isNotEmpty) {
                    return Text.rich(
                      TextSpan(children: [
                        const TextSpan(
                            text: 'Draft: ',
                            style: TextStyle(
                                color: Colors.redAccent,
                                fontWeight: FontWeight.w700)),
                        TextSpan(text: draft, style: style),
                      ]),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    );
                  }
                  // A long message is cut short, the time always stays
                  // The time sits at the right end of the row
                  return Row(children: [
                    Expanded(
                      child: Text(text,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: style),
                    ),
                    if (docs.isNotEmpty)
                      Text('  ${_ago(docs.first.data()['time'])}',
                          style: style.copyWith(fontSize: 12)),
                  ]);
                },
                    ),
              ),
            ]),
          ),
          UnreadCount(unread),
        ]),
      ),
    );
  }
}

// Green dot on the picture of a player who is using the app now
class _OnlineDot extends StatefulWidget {
  final Map<String, dynamic> user;

  const _OnlineDot(this.user);

  @override
  State<_OnlineDot> createState() => _OnlineDotState();
}

class _OnlineDotState extends State<_OnlineDot> {
  late final Timer timer;

  @override
  void initState() {
    super.initState();
    // Nothing changes in the database when somebody leaves, so check again
    timer = Timer.periodic(const Duration(seconds: 30), (_) => setState(() {}));
  }

  @override
  void dispose() {
    timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!isOnline(widget.user)) return const SizedBox.shrink();
    return Container(
      width: 16,
      height: 16,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: const Color(0xFF31D158),
        border: Border.all(color: kCard, width: 2.5),
      ),
    );
  }
}
