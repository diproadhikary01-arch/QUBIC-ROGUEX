// Voice and video calls (Agora), for private chats, groups and General Chat.
// A call keeps running when its screen is closed; a notification controls it.
// The call state of a chat is kept in <chat>/meta/call.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' show ImageFilter;

import 'package:agora_rtc_engine/agora_rtc_engine.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:http/http.dart' as http;
import 'package:permission_handler/permission_handler.dart';

import 'notify.dart' show pushNotify, mutedChats;

final navigatorKey = GlobalKey<NavigatorState>();

// The server makes the key that lets this phone into the call
const _tokenUrl =
    'https://roguex-push.diproadhikary01.workers.dev/agora/token';

const _blue = Color(0xFF4C8DD9);
const _bg = Color(0xFF050A14);
const _card = Color(0xFF0A1220);

typedef _Doc = DocumentReference<Map<String, dynamic>>;

final List<StreamSubscription<dynamic>> _subs = [];
final Set<String> _watched = {};
final Set<String> _rung = {};
bool _starting = false;
bool _screenOpen = false;
bool _askedBattery = false;
Future<void>? _closing; // the last call, while it is shutting down

/// The call this phone is in now.
final ValueNotifier<_CallSession?> _active = ValueNotifier(null);

/// Running calls of my chats, by chat id.
final ValueNotifier<Map<String, Map<String, dynamic>>> _calls =
    ValueNotifier({});

String get _me => FirebaseAuth.instance.currentUser?.uid ?? '';
String get _myName =>
    FirebaseAuth.instance.currentUser?.displayName ?? 'Player';

bool _isDirect(String chatId) =>
    chatId != 'squad_room' && !chatId.startsWith('groups/');

_Doc _chat(String chatId) => FirebaseFirestore.instance
    .doc(chatId.startsWith('groups/') ? chatId : 'chats/$chatId');

_Doc _callDoc(String chatId) => _chat(chatId).collection('meta').doc('call');

// A call is live while somebody in it has checked in recently
bool _isLive(Map<String, dynamic>? data) {
  final members = data?['members'];
  if (members is! Map) return false;
  return members.values.any((m) {
    if (m is! Map) return false;
    final at = m['at'];
    if (at is! Timestamp) return true; // server time not filled in yet
    return DateTime.now().difference(at.toDate()).inSeconds < 70;
  });
}

void _say(String text) {
  final context = navigatorKey.currentContext;
  if (context == null) return;
  ScaffoldMessenger.maybeOf(context)
      ?.showSnackBar(SnackBar(content: Text(text)));
}

// ================= START / STOP LISTENING =================

Future<void> setupCalls() async {
  FlutterForegroundTask.initCommunicationPort();
  FlutterForegroundTask.addTaskDataCallback(_fromNotification);
  FlutterForegroundTask.init(
    androidNotificationOptions: AndroidNotificationOptions(
      // New id: Android never changes the settings of an old channel
      channelId: 'ongoing_call_v2',
      channelName: 'Ongoing call',
      channelImportance: NotificationChannelImportance.DEFAULT,
      priority: NotificationPriority.DEFAULT,
      onlyAlertOnce: true,
    ),
    iosNotificationOptions: const IOSNotificationOptions(),
    foregroundTaskOptions: ForegroundTaskOptions(
      eventAction: ForegroundTaskEventAction.nothing(),
      allowWifiLock: true,
      allowAutoRestart: false,
      // Do not add stopWithTask here: the plugin then stops the call service as
      // soon as the app leaves the screen. A swipe-away keeps the call.
    ),
  );
}

// A button of the call notification, or the notification itself
void _fromNotification(Object data) {
  final call = _active.value;
  if (call == null) return;
  if (data == 'mute') call.toggleMute();
  if (data == 'deafen') call.toggleDeafen();
  if (data == 'end') call.end();
  if (data == 'open') _openScreen();
  // Swiped away: put it back, the buttons are needed
  if (data == 'dismissed') call.restoreNotice();
}

/// Rings for private and group calls while the app is open.
Future<void> startCalls() async {
  _unwatch();
  final me = _me;
  if (me.isEmpty) return;
  final db = FirebaseFirestore.instance;

  _watch('squad_room');

  _subs.add(db.collection('users').snapshots().listen((s) {
    for (final d in s.docs) {
      if (d.id != me) _watch(([me, d.id]..sort()).join('_'));
    }
  }, onError: (_) {}));

  _subs.add(db
      .collection('groups')
      .where('members', arrayContains: me)
      .snapshots()
      .listen((s) {
    for (final d in s.docs) {
      _watch('groups/${d.id}');
    }
  }, onError: (_) {}));
}

void _unwatch() {
  for (final s in _subs) {
    s.cancel();
  }
  _subs.clear();
  _watched.clear();
  _calls.value = {};
}

/// Call on sign out.
Future<void> stopCalls() async {
  _unwatch();
  await _active.value?.end();
}

void _watch(String chatId) {
  if (!_watched.add(chatId)) return;
  _subs.add(_callDoc(chatId).snapshots().listen((s) {
    final d = s.data();
    final all = Map<String, Map<String, dynamic>>.from(_calls.value);
    if (d == null || !_isLive(d)) {
      all.remove(chatId);
    } else {
      all[chatId] = d;
    }
    _calls.value = all;

    // General Chat does not ring
    if (chatId == 'squad_room') return;
    if (d == null || s.metadata.hasPendingWrites) return;
    final started = d['startedAt'];
    final channel = (d['channel'] ?? '').toString();
    if (d['by'] == _me || channel.isEmpty || started is! Timestamp) return;
    if (DateTime.now().difference(started.toDate()).inSeconds > 45) return;
    if (_starting || _active.value != null) return;
    if (!_isLive(d) || !_rung.add(channel)) return;
    _ring(chatId, d);
  }, onError: (_) {}));
}

Future<void> _ring(String chatId, Map<String, dynamic> d) async {
  if (mutedChats.contains(chatId)) return;
  final context = navigatorKey.currentContext;
  if (context == null) return;
  final by = (d['byName'] ?? 'Player').toString();
  final title =
      _isDirect(chatId) ? by : (d['title'] ?? 'Group').toString();

  final accepted = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _Ringing(chatId, by, title, d['video'] == true),
  );
  if (accepted == false && _isDirect(chatId)) {
    // Tell the caller, so the call ends on that phone too
    _callDoc(chatId)
        .update({'declined': d['channel']}).catchError((_) {});
  }
  if (accepted == true) {
    await startCall(chatId, title, d['video'] == true);
  }
}

class _Ringing extends StatefulWidget {
  final String chatId;
  final String by;
  final String title;
  final bool video;

  const _Ringing(this.chatId, this.by, this.title, this.video);

  @override
  State<_Ringing> createState() => _RingingState();
}

class _RingingState extends State<_Ringing> {
  StreamSubscription<dynamic>? sub;
  Timer? timer;
  final _Tone tone = _Tone.ringtone();

  @override
  void initState() {
    super.initState();
    tone.play();
    timer = Timer(const Duration(seconds: 40), close);
    // Stop ringing when the caller hangs up
    sub = _callDoc(widget.chatId).snapshots().listen((s) {
      if (!_isLive(s.data())) close();
    }, onError: (_) {});
  }

  void close() {
    if (!mounted) return;
    final route = ModalRoute.of(context);
    if (route != null && route.isActive) {
      Navigator.of(context).removeRoute(route);
    }
  }

  @override
  void dispose() {
    sub?.cancel();
    timer?.cancel();
    tone.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final caller = _calls.value[widget.chatId]?['by']?.toString() ?? '';
    return Dialog.fullscreen(
      backgroundColor: _bg,
      child: Stack(fit: StackFit.expand, children: [
        _Backdrop(caller),
        SafeArea(
          child: Column(children: [
            const SizedBox(height: 28),
            const _Brand(),
            const Spacer(),
            _Ring(_Face(caller, widget.by, 68)),
            Text(widget.by,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontSize: 30, fontWeight: FontWeight.w800)),
            const SizedBox(height: 10),
            _Pill(
                widget.video ? Icons.videocam : Icons.call,
                [
                  widget.video ? 'Incoming video call' : 'Incoming voice call',
                  if (widget.title != widget.by) widget.title,
                ].join('  •  ')),
            const Spacer(flex: 2),
            Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
              _Round(Icons.call_end, 'Decline', const Color(0xFFFF3B30),
                  () => Navigator.pop(context, false),
                  size: 72),
              _Round(widget.video ? Icons.videocam : Icons.call, 'Accept',
                  const Color(0xFF31D158), () => Navigator.pop(context, true),
                  size: 72),
            ]),
            const SizedBox(height: 44),
          ]),
        ),
      ]),
    );
  }
}

// ================= START OR JOIN =================

/// Joins the live call of a chat, or starts a new one.
Future<void> startCall(String chatId, String title, bool video) async {
  final running = _active.value;
  if (running != null && running.chatId == chatId) {
    _openScreen();
    return;
  }
  if (running != null || _starting) {
    _say('You are already in a call');
    return;
  }
  _starting = true;
  try {
    await _closing;
    final ref = _callDoc(chatId);
    final agoraUid = Random().nextInt(0x7ffffffe) + 1;
    final mine = {
      'at': FieldValue.serverTimestamp(),
      'name': _myName,
      'agora': agoraUid,
    };

    // Ask before touching the call, so a refusal does not ring anyone
    final current = (await ref.get()).data();
    final wantsVideo = _isLive(current) ? current!['video'] == true : video;
    final granted = await [
      Permission.microphone,
      if (wantsVideo) Permission.camera,
    ].request();
    if (granted.values.any((s) => !s.isGranted)) {
      _say('Allow microphone and camera to make calls');
      return;
    }
    // Without this the call still works, only the notification is hidden
    await Permission.notification.request();
    await _allowBackground();

    var channel = '';
    var isVideo = video;
    var created = false;
    await FirebaseFirestore.instance.runTransaction((tx) async {
      final data = (await tx.get(ref)).data();
      if (_isLive(data)) {
        channel = data!['channel'].toString();
        isVideo = data['video'] == true;
        created = false;
        tx.update(ref, {
          'members.$_me': {...mine, 'camera': isVideo}
        });
      } else {
        // A random name, so outsiders cannot guess the channel
        channel = FirebaseFirestore.instance.collection('calls').doc().id;
        isVideo = video;
        created = true;
        tx.set(ref, {
          'channel': channel,
          'video': video,
          'by': _me,
          'byName': _myName,
          'title': title,
          'startedAt': FieldValue.serverTimestamp(),
          'members': {
            _me: {...mine, 'camera': video}
          },
        });
      }
    });
    _rung.add(channel);

    if (created) {
      _announce(chatId, isVideo);
    } else if (chatId == 'squad_room' || chatId.startsWith('groups/')) {
      // Tell the others once for each call, even after leaving and rejoining
      if (_toldJoin.add(channel)) _announceJoin(chatId);
    }

    final session = _CallSession(
      chatId: chatId,
      title: title,
      channel: channel,
      video: isVideo,
      agoraUid: agoraUid,
      // The one who starts a call hears it ringing; nobody rings in General
      caller: created && chatId != 'squad_room',
    );
    _active.value = session;
    session.start();
    session.watchPeer();
    _openScreen();
  } catch (e) {
    _say('Could not start the call: $e');
  } finally {
    _starting = false;
  }
}

// Samsung and others close apps in the background, for example when a game
// starts. This asks once to leave the call alone.
Future<void> _allowBackground() async {
  if (_askedBattery) return;
  _askedBattery = true;
  try {
    if (!await FlutterForegroundTask.isIgnoringBatteryOptimizations) {
      await FlutterForegroundTask.requestIgnoreBatteryOptimization();
    }
  } catch (e) {
    debugPrint('battery request failed: $e');
  }
}

void _openScreen() {
  final call = _active.value;
  final navigator = navigatorKey.currentState;
  if (call == null || navigator == null || _screenOpen) return;
  _screenOpen = true;
  navigator
      .push(MaterialPageRoute(builder: (_) => _CallScreen(call)))
      .whenComplete(() => _screenOpen = false);
}

// A chat message makes the server send the call push.
// The caller's own message is kept here, to mark it as missed
final _callNotes = <String, DocumentReference<Map<String, dynamic>>>{};

Future<void> _announce(String chatId, bool video) async {
  try {
    final msg = await _chat(chatId).collection('messages').add({
      'text': video
          ? '📹 Video call started. Tap the call button to join.'
          : '📞 Voice call started. Tap the call button to join.',
      'type': 'text',
      'url': '',
      'fileName': '',
      'uid': _me,
      'name': _myName,
      'time': FieldValue.serverTimestamp(),
      'announce': false,
      'mentions': <String>[],
    });
    _callNotes[chatId] = msg;
    await pushNotify(msg.path);
  } catch (e) {
    debugPrint('call message failed: $e');
  }
}

final _toldJoin = <String>{};

// A short chat message, so the others get a notification
Future<void> _announceJoin(String chatId) async {
  try {
    final msg = await _chat(chatId).collection('messages').add({
      'text': '🎧 $_myName has joined the call',
      'type': 'text',
      'url': '',
      'fileName': '',
      'uid': _me,
      'name': _myName,
      'time': FieldValue.serverTimestamp(),
      'announce': false,
      'mentions': <String>[],
    });
    await pushNotify(msg.path);
  } catch (e) {
    debugPrint('join message failed: $e');
  }
}

// ================= CALL BUTTONS =================

/// Call buttons of one chat. With [menu] it is one button that asks
/// for voice or video. It turns green while a call is running.
class CallButtons extends StatefulWidget {
  final String chatId;
  final String title;
  final bool menu;

  const CallButtons({
    required this.chatId,
    required this.title,
    this.menu = false,
    super.key,
  });

  @override
  State<CallButtons> createState() => _CallButtonsState();
}

class _CallButtonsState extends State<CallButtons> {
  StreamSubscription<dynamic>? sub;
  Timer? timer;
  Map<String, dynamic>? data;

  @override
  void initState() {
    super.initState();
    listen();
    // A crashed call sends no update, so check again now and then
    timer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted) setState(() {});
    });
  }

  void listen() {
    sub = _callDoc(widget.chatId).snapshots().listen((s) {
      if (mounted) setState(() => data = s.data());
    }, onError: (_) {});
  }

  @override
  void didUpdateWidget(CallButtons old) {
    super.didUpdateWidget(old);
    if (old.chatId != widget.chatId) {
      sub?.cancel();
      data = null;
      listen();
    }
  }

  @override
  void dispose() {
    sub?.cancel();
    timer?.cancel();
    super.dispose();
  }

  void call(bool video) => startCall(widget.chatId, widget.title, video);

  void choose() {
    showModalBottomSheet(
      context: context,
      backgroundColor: _card,
      builder: (sheet) => SafeArea(
        child: Wrap(children: [
          for (final video in [false, true])
            ListTile(
              leading:
                  Icon(video ? Icons.videocam : Icons.call, color: _blue),
              title: Text(video ? 'Video call' : 'Voice call'),
              onTap: () {
                Navigator.pop(sheet);
                call(video);
              },
            ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final live = _isLive(data);
    final color = live ? Colors.greenAccent : _blue;

    Widget button(IconData icon, String tip, VoidCallback onTap) {
      return IconButton(
        visualDensity: VisualDensity.compact,
        tooltip: tip,
        icon: Icon(icon, color: color),
        onPressed: onTap,
      );
    }

    // A running call is joined with one tap
    if (widget.menu) {
      return button(
        Icons.call,
        live ? 'Join call' : 'Call',
        live ? () => call(false) : choose,
      );
    }
    return Row(mainAxisSize: MainAxisSize.min, children: [
      button(Icons.call, 'Voice call', () => call(false)),
      button(Icons.videocam, 'Video call', () => call(true)),
    ]);
  }
}

// ================= JOIN BAR =================

/// Shown at the top of a chat while its call is running.
class CallBanner extends StatefulWidget {
  final String chatId;
  final String title;

  const CallBanner(this.chatId, this.title, {super.key});

  @override
  State<CallBanner> createState() => _CallBannerState();
}

class _CallBannerState extends State<CallBanner> {
  Timer? timer;

  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([_calls, _active]),
      builder: (context, _) {
        final data = _calls.value[widget.chatId];
        if (data == null || !_isLive(data)) return const SizedBox.shrink();
        return _JoinBar(widget.chatId, widget.title, data);
      },
    );
  }
}

/// Running private calls for the Inbox, or with [groups] the running calls
/// of my private groups for the Private tab.
class InboxCalls extends StatefulWidget {
  final bool groups;

  const InboxCalls({this.groups = false, super.key});

  @override
  State<InboxCalls> createState() => _InboxCallsState();
}

class _InboxCallsState extends State<InboxCalls> {
  Timer? timer;

  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([_calls, _active]),
      builder: (context, _) {
        return Column(mainAxisSize: MainAxisSize.min, children: [
          for (final e in _calls.value.entries)
            if ((widget.groups
                    ? e.key.startsWith('groups/')
                    : _isDirect(e.key)) &&
                _isLive(e.value))
              _JoinBar(
                e.key,
                (widget.groups || e.value['by'] == _me
                            ? e.value['title']
                            : e.value['byName'])
                        ?.toString() ??
                    'Player',
                e.value,
                showName: true,
                key: ValueKey(e.key),
              ),
        ]);
      },
    );
  }
}

class _JoinBar extends StatelessWidget {
  final String chatId;
  final String title;
  final Map<String, dynamic> data;
  final bool showName;

  const _JoinBar(this.chatId, this.title, this.data,
      {this.showName = false, super.key});

  @override
  Widget build(BuildContext context) {
    final video = data['video'] == true;
    final mine = _active.value?.chatId == chatId;
    final kind = video ? 'Video call' : 'Voice call';
    final count = (data['members'] as Map?)?.length ?? 0;
    final started = data['startedAt'];
    final time = started is Timestamp
        ? TimeOfDay.fromDateTime(started.toDate()).format(context)
        : '';
    void open() => startCall(chatId, title, video);

    return Material(
      color: const Color(0xFF0B2A1C),
      child: InkWell(
        onTap: open,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 10, 8),
          child: Row(children: [
            Icon(video ? Icons.videocam : Icons.call,
                color: Colors.greenAccent),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(showName ? title : kind,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w800)),
                    Text(
                        [
                          if (showName) kind,
                          if (time.isNotEmpty) time,
                          '$count in call',
                        ].join('  •  '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 12, color: Colors.white60)),
                  ]),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Colors.green,
                foregroundColor: Colors.white,
                visualDensity: VisualDensity.compact,
              ),
              onPressed: open,
              child: Text(mine ? 'Return' : 'Join'),
            ),
          ]),
        ),
      ),
    );
  }
}

// ================= THE CALL ITSELF =================

// The notification needs this small task to report its buttons
@pragma('vm:entry-point')
void callServiceMain() {
  FlutterForegroundTask.setTaskHandler(_CallTask());
}

class _CallTask extends TaskHandler {
  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {}

  @override
  void onRepeatEvent(DateTime timestamp) {}

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {}

  @override
  void onNotificationButtonPressed(String id) {
    FlutterForegroundTask.sendDataToMain(id);
  }

  @override
  void onNotificationPressed() {
    FlutterForegroundTask.sendDataToMain('open');
  }

  @override
  void onNotificationDismissed() {
    FlutterForegroundTask.sendDataToMain('dismissed');
  }
}

class _CallSession extends ChangeNotifier {
  final String chatId;
  final String title;
  final String channel;
  final bool video;
  final int agoraUid;
  final bool caller;

  _CallSession({
    required this.chatId,
    required this.title,
    required this.channel,
    required this.video,
    required this.agoraUid,
    required this.caller,
  });

  final _Tone ringback = _Tone.ringback();
  bool sharing = false; // my screen is being shown to the others
  bool shareAsked = false;
  Set<int> sharers = {}; // who else is showing their screen
  final String me = _me;
  final RtcEngine engine = createAgoraRtcEngine();
  final Set<int> remotes = {};
  Map<int, ({String uid, String name})> people = {};

  StreamSubscription<dynamic>? sub;
  StreamSubscription<dynamic>? peer;
  Timer? heartbeat;

  // One to one: when the other side hangs up, this side ends too
  void watchPeer() {
    if (!_isDirect(chatId)) return;
    var joined = false;
    peer = _callDoc(chatId).snapshots().listen((s) {
      final data = s.data();
      final members = data?['members'];
      final other = data?['channel'] == channel &&
          members is Map &&
          members.keys.any((k) => k != me);
      if (other) {
        joined = true;
      } else if (joined && !s.metadata.isFromCache) {
        end();
      }
    }, onError: (_) {});
  }
  Timer? noAnswer;
  Timer? lost; // waiting for a dropped connection to come back
  AppLifecycleListener? life;
  Future<void>? joining;
  Future<void>? ending;

  bool initialized = false;
  bool previewing = false;
  bool muted = false;
  bool deafened = false;
  late bool cameraOn = video; // my own camera
  bool cameraBusy = false;
  Set<int> cameras = {}; // whose cameras are on
  late bool speaker = video;
  String status = 'Connecting...';
  DateTime? connectedAt;

  bool get ended => ending != null;

  /// Video layout as soon as any camera is on, also in a voice call.
  bool get videoMode => cameraOn || remotes.any(cameras.contains);

  void start() {
    final ref = _callDoc(chatId);
    heartbeat = Timer.periodic(const Duration(seconds: 20), (_) {
      ref.update({'members.$me.at': FieldValue.serverTimestamp()}).catchError(
          (_) {});
    });

    sub = ref.snapshots().listen((s) {
      final data = s.data();
      if (_isDirect(chatId) &&
          remotes.isEmpty &&
          data?['declined'] != null &&
          data?['declined'] == data?['channel']) {
        _say('Call declined');
        end();
        return;
      }
      final members = data?['members'];
      if (members is! Map) return;
      final found = <int, ({String uid, String name})>{};
      final showing = <int>{};
      final filming = <int>{};
      members.forEach((uid, m) {
        if (m is Map && m['agora'] is int) {
          found[m['agora'] as int] =
              (uid: '$uid', name: (m['name'] ?? 'Player').toString());
          if (m['sharing'] == true && uid != me) showing.add(m['agora'] as int);
          // An older app does not say, so go by how the call was started
          if (uid != me && (m['camera'] ?? video) == true) {
            filming.add(m['agora'] as int);
          }
        }
      });
      people = found;
      sharers = showing;
      cameras = filming;
      update();
    }, onError: (_) {});

    // A private call ends if nobody answers
    if (_isDirect(chatId)) {
      noAnswer = Timer(const Duration(seconds: 45), () {
        if (remotes.isEmpty) {
          _say('No answer');
          end();
        }
      });
    }

    // The ringing sound does not go on for ever
    if (caller) Timer(const Duration(seconds: 45), ringback.stop);

    // Back in the app: the notification may have been removed meanwhile
    life = AppLifecycleListener(onResume: restoreNotice);

    joining = join();
  }

  Future<void> restoreNotice() async {
    if (ended) return;
    try {
      if (await FlutterForegroundTask.isRunningService) {
        await FlutterForegroundTask.updateService(
          notificationText: noticeText,
          notificationButtons: buttons,
        );
      } else {
        await showNotice();
      }
    } catch (e) {
      debugPrint('call notification failed: $e');
    }
  }

  void update() {
    if (!ended) notifyListeners();
  }

  void show(String text) {
    status = text;
    update();
  }

  List<NotificationButton> get buttons => [
        NotificationButton(id: 'mute', text: muted ? 'Unmute' : 'Mute'),
        NotificationButton(id: 'deafen', text: deafened ? 'Undeafen' : 'Deafen'),
        const NotificationButton(id: 'end', text: 'Hang up'),
      ];

  String get noticeText =>
      '${cameraOn ? 'Video' : 'Voice'} call${muted ? '  •  Muted' : ''}'
      '${deafened ? '  •  Deafened' : ''}';

  // Keeps the microphone working while another app is open
  Future<void> showNotice() async {
    try {
      final result = await FlutterForegroundTask.startService(
        serviceId: 700,
        serviceTypes: [
          ForegroundServiceTypes.microphone,
          if (cameraOn) ForegroundServiceTypes.camera,
        ],
        notificationTitle: title,
        notificationText: noticeText,
        notificationButtons: buttons,
        callback: callServiceMain,
      );
      if (result is ServiceRequestFailure) {
        _say('Call notification failed: ${result.error}');
      } else if (!(await Permission.notification.status).isGranted) {
        _say('Turn on Notifications for QUBIC ROGUEX in phone Settings');
        await openAppSettings();
      }
    } catch (e) {
      _say('Call notification failed: $e');
    }
  }

  Future<({String appId, String token})> fetchKey() async {
    final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
    final res = await http
        .post(Uri.parse(_tokenUrl),
            headers: {
              'Authorization': 'Bearer $idToken',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({'chatId': chatId}))
        .timeout(const Duration(seconds: 15));
    Object? data;
    try {
      data = jsonDecode(res.body);
    } catch (_) {} // the old server answers in plain text
    if (data is Map && data['token'] is String && data['appId'] is String) {
      return (appId: data['appId'] as String, token: data['token'] as String);
    }
    throw (data is Map ? data['error'] : null) ??
        'call server is not ready (${res.statusCode})';
  }

  Future<void> join() async {
    try {
      await showNotice();
      final key = await fetchKey();
      if (ended) return;
      await engine.initialize(RtcEngineContext(
        appId: key.appId,
        channelProfile: ChannelProfileType.channelProfileCommunication,
      ));
      initialized = true;

      engine.registerEventHandler(RtcEngineEventHandler(
        onJoinChannelSuccess: (connection, elapsed) {
          if (caller && remotes.isEmpty && !ended) ringback.play();
          show('');
        },
        onUserJoined: (connection, uid, elapsed) {
          ringback.stop();
          noAnswer?.cancel();
          lost?.cancel();
          connectedAt ??= DateTime.now();
          remotes.add(uid);
          update();
        },
        onUserOffline: (connection, uid, reason) {
          remotes.remove(uid);
          update();
          if (remotes.isNotEmpty || !_isDirect(chatId)) return;
          // Hung up: end now. Connection lost (a game opening, weak
          // internet): wait for the other phone to come back.
          if (reason == UserOfflineReasonType.userOfflineQuit) {
            end();
          } else {
            lost?.cancel();
            lost = Timer(const Duration(seconds: 60), () {
              if (remotes.isEmpty) end();
            });
          }
        },
        onConnectionStateChanged: (connection, state, reason) {
          if (state == ConnectionStateType.connectionStateFailed) {
            show('Connection failed: ${reason.name}');
          }
        },
        onError: (code, message) => show('Call error: ${code.name}'),
        onLocalVideoStateChanged: (source, state, reason) {
          if (source != VideoSourceType.videoSourceScreen &&
              source != VideoSourceType.videoSourceScreenPrimary) {
            return;
          }
          if (state == LocalVideoStreamState.localVideoStreamStateCapturing ||
              state == LocalVideoStreamState.localVideoStreamStateEncoding) {
            _setSharing(true);
          } else if (state ==
                  LocalVideoStreamState.localVideoStreamStateStopped ||
              state == LocalVideoStreamState.localVideoStreamStateFailed) {
            // Refused, or stopped from the phone's own screen-record button
            if (sharing ||
                state == LocalVideoStreamState.localVideoStreamStateFailed) {
              stopShare();
            }
          }
        },
      ));

      await engine.enableAudio();
      // Also in a voice call, so that a shared screen can be seen
      await engine.enableVideo();
      if (!video) await engine.enableLocalVideo(false);
      await engine.setDefaultAudioRouteToSpeakerphone(speaker);
      if (cameraOn) {
        await engine.startPreview();
        previewing = true;
        update();
      }
      if (ended) return;

      await engine.joinChannel(
        token: key.token,
        channelId: channel,
        uid: agoraUid,
        options: ChannelMediaOptions(
          clientRoleType: ClientRoleType.clientRoleBroadcaster,
          publishMicrophoneTrack: true,
          publishCameraTrack: cameraOn,
          autoSubscribeAudio: true,
          autoSubscribeVideo: true,
        ),
      );
      // Mute may have been pressed while connecting
      if (muted) await engine.muteLocalAudioStream(true);
      if (deafened) await engine.muteAllRemoteAudioStreams(true);
    } catch (e) {
      // Leave the call, so others do not see a call that nobody is in
      _say('Could not connect: $e');
      end();
    }
  }

  void toggleMute() {
    muted = !muted;
    if (initialized) engine.muteLocalAudioStream(muted);
    FlutterForegroundTask.updateService(
      notificationText: noticeText,
      notificationButtons: buttons,
    );
    update();
  }

  // Stops hearing the others; the microphone is not changed
  void toggleDeafen() {
    deafened = !deafened;
    if (initialized) engine.muteAllRemoteAudioStreams(deafened);
    FlutterForegroundTask.updateService(
      notificationText: noticeText,
      notificationButtons: buttons,
    );
    update();
  }

  ChannelMediaOptions _publishing(bool screen) => ChannelMediaOptions(
        publishCameraTrack: cameraOn && !screen,
        publishScreenCaptureVideo: screen,
        publishScreenCaptureAudio: screen,
        publishMicrophoneTrack: true,
        clientRoleType: ClientRoleType.clientRoleBroadcaster,
      );

  // Tells the others to show my screen, or to stop showing it
  void _setSharing(bool on) {
    if (sharing == on || ended) return;
    sharing = on;
    _callDoc(chatId)
        .update({'members.$me.sharing': on}).catchError((_) {});
    update();
  }

  Future<void> toggleShare() => shareAsked ? stopShare() : startShare();

  Future<void> startShare() async {
    if (!initialized || ended || shareAsked) return;
    shareAsked = true;
    update();
    try {
      // Android asks the player first
      await engine.startScreenCapture(const ScreenCaptureParameters2(
        captureVideo: true,
        captureAudio: true,
        videoParams: ScreenVideoParameters(
          dimensions: VideoDimensions(width: 720, height: 1280),
          frameRate: 15,
          bitrate: 1600,
        ),
      ));
      await engine.updateChannelMediaOptions(_publishing(true));
    } catch (e) {
      _say('Could not share the screen: $e');
      await stopShare();
    }
  }

  Future<void> stopShare() async {
    if (!shareAsked) return;
    shareAsked = false;
    _setSharing(false);
    update();
    try {
      await engine.stopScreenCapture();
      if (!ended) await engine.updateChannelMediaOptions(_publishing(false));
    } catch (e) {
      debugPrint('stop sharing failed: $e');
    }
  }

  void toggleSpeaker() {
    if (!initialized) return;
    speaker = !speaker;
    engine.setEnableSpeakerphone(speaker);
    update();
  }

  // Also turns a voice call into a video call
  Future<void> toggleCamera() async {
    if (!initialized || ended || cameraBusy) return;
    cameraBusy = true;
    try {
      if (!cameraOn) {
        if (!(await Permission.camera.request()).isGranted) {
          _say('Allow the camera to turn on video');
          return;
        }
        cameraOn = true;
        // The notification has to say that the camera is in use now
        await FlutterForegroundTask.stopService();
        await showNotice();
        await engine.enableLocalVideo(true);
        await engine.startPreview();
        previewing = true;
        speaker = true;
        await engine.setEnableSpeakerphone(true);
      } else {
        cameraOn = false;
        previewing = false;
        await engine.stopPreview();
        await engine.enableLocalVideo(false);
      }
      if (ended) return;
      await engine.updateChannelMediaOptions(_publishing(shareAsked));
      _callDoc(chatId)
          .update({'members.$me.camera': cameraOn}).catchError((_) {});
    } catch (e) {
      _say('Camera problem: $e');
    } finally {
      cameraBusy = false;
      update();
    }
  }

  Future<void> end() {
    if (ending != null) return ending!;
    final done = Completer<void>();
    ending = _closing = done.future;
    _shutDown().whenComplete(done.complete);
    return done.future;
  }

  Future<void> _shutDown() async {
    heartbeat?.cancel();
    noAnswer?.cancel();
    lost?.cancel();
    life?.dispose();
    sub?.cancel();
    peer?.cancel();
    if (_active.value == this) _active.value = null;
    ringback.stop();
    // Nobody ever joined the call that I started
    final note = _callNotes.remove(chatId);
    if (note != null && connectedAt == null) {
      note.update({'missed': true}).catchError((_) {});
    }
    _callDoc(chatId)
        .update({'members.$me': FieldValue.delete()}).catchError((_) {});
    try {
      await joining;
      if (initialized) {
        if (shareAsked) await engine.stopScreenCapture();
        await engine.leaveChannel();
        await engine.release();
      }
    } catch (e) {
      debugPrint('leave failed: $e');
    }
    await FlutterForegroundTask.stopService();
  }
}

// ================= CALL SCREEN =================

class _CallScreen extends StatefulWidget {
  final _CallSession call;

  const _CallScreen(this.call);

  @override
  State<_CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<_CallScreen> {
  _CallSession get call => widget.call;

  // Made for this screen, and made again when the screen is reopened
  VideoViewController? local;
  final Map<int, VideoViewController> remotes = {};
  final Map<int, VideoViewController> screens = {};
  Timer? clock;
  bool hidden = false; // controls hidden during a video call

  @override
  void initState() {
    super.initState();
    _active.addListener(closeWhenOver);
    clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => closeWhenOver());
  }

  void closeWhenOver() {
    if (!mounted || _active.value == call) return;
    final route = ModalRoute.of(context);
    if (route != null && route.isActive) {
      Navigator.of(context).removeRoute(route);
    }
  }

  @override
  void dispose() {
    _active.removeListener(closeWhenOver);
    clock?.cancel();
    super.dispose();
  }

  String get info {
    if (call.status.isNotEmpty) return call.status;
    if (call.remotes.isEmpty) {
      return _isDirect(call.chatId) ? 'Calling...' : 'Waiting for others...';
    }
    final d = DateTime.now().difference(call.connectedAt ?? DateTime.now());
    String two(int n) => n.toString().padLeft(2, '0');
    final time = '${two(d.inMinutes)}:${two(d.inSeconds % 60)}';
    return call.remotes.length > 1
        ? '$time  •  ${call.remotes.length + 1} in call'
        : time;
  }

  VideoViewController remoteView(int uid) => remotes.putIfAbsent(
        uid,
        () => VideoViewController.remote(
          rtcEngine: call.engine,
          canvas: VideoCanvas(uid: uid),
          connection: RtcConnection(channelId: call.channel),
        ),
      );

  // A shared screen is shown whole, not cut to fit
  VideoViewController screenView(int uid) => screens.putIfAbsent(
        uid,
        () => VideoViewController.remote(
          rtcEngine: call.engine,
          canvas: VideoCanvas(
              uid: uid, renderMode: RenderModeType.renderModeFit),
          connection: RtcConnection(channelId: call.channel),
        ),
      );

  VideoViewController? get localView {
    if (!call.previewing || !call.cameraOn) {
      local = null;
      return null;
    }
    return local ??= VideoViewController(
      rtcEngine: call.engine,
      canvas: const VideoCanvas(uid: 0),
    );
  }

  Widget tile(String uid, String name, VideoViewController? view) {
    return Container(
      // Keeps each video with its own person when somebody leaves
      key: ObjectKey(view ?? name),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.07),
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: Colors.white.withOpacity(0.12)),
      ),
      child: Stack(fit: StackFit.expand, children: [
        if (view != null)
          AgoraVideoView(controller: view)
        else
          Center(child: _Face(uid, name, 38)),
        Positioned(
          left: 10,
          bottom: 10,
          right: 10,
          child: Align(
            alignment: Alignment.bottomLeft,
            child: _Pill(null, name),
          ),
        ),
      ]),
    );
  }

  // Everyone who is in the call, apart from me
  List<({int agora, String uid, String name})> get others => [
        for (final a in call.remotes)
          (
            agora: a,
            uid: call.people[a]?.uid ?? '',
            name: call.people[a]?.name ?? 'Player',
          ),
      ];

  // Who the screen is about: the other person, or the group
  ({String uid, String name}) get main {
    final people = others;
    if (people.isNotEmpty) {
      return (uid: people.first.uid, name: people.first.name);
    }
    final uid = _isDirect(call.chatId)
        ? call.chatId
            .split('_')
            .firstWhere((x) => x != call.me, orElse: () => '')
        : '';
    return (uid: uid, name: call.title);
  }

  // One person, or nobody yet: a big picture in the middle
  Widget alone() {
    final who = main;
    return Center(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        _Ring(_Face(who.uid, who.name, 72)),
        const SizedBox(height: 4),
        Text(who.name,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800)),
        const SizedBox(height: 10),
        _Pill(call.remotes.isEmpty ? null : Icons.graphic_eq, info),
        const SizedBox(height: 70),
      ]),
    );
  }

  Widget stage() {
    final people = others;
    remotes.removeWhere((uid, _) => !call.remotes.contains(uid));
    screens.removeWhere((uid, _) => !call.sharers.contains(uid));

    final shown = call.sharers.where(call.remotes.contains);
    if (shown.isNotEmpty) {
      final uid = shown.first;
      // Made again for the camera when the sharing is over
      remotes.remove(uid);
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(0, 72, 0, 128),
          child: AgoraVideoView(
              key: ValueKey('screen$uid'), controller: screenView(uid)),
        ),
      );
    }
    if (call.sharing) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.screen_share, size: 72, color: _blue),
          const SizedBox(height: 16),
          const Text('You are sharing your screen',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 16),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFFF3B30),
                foregroundColor: Colors.white),
            onPressed: call.stopShare,
            child: const Text('Stop sharing'),
          ),
        ]),
      );
    }

    // A camera that was turned off leaves no picture behind
    remotes.removeWhere((uid, _) => !call.cameras.contains(uid));

    if (!call.videoMode) {
      if (people.length < 2) return alone();
    } else if (_isDirect(call.chatId)) {
      // The other person fills the screen, I am in a corner
      final mine = localView;
      final theirs =
          people.isNotEmpty && call.cameras.contains(people.first.agora);
      return Stack(fit: StackFit.expand, children: [
        if (theirs)
          AgoraVideoView(
              key: ValueKey(people.first.agora),
              controller: remoteView(people.first.agora))
        else if (people.isEmpty && mine != null)
          AgoraVideoView(controller: mine)
        else
          alone(),
        if (people.isNotEmpty && mine != null)
          Positioned(
            right: 14,
            top: MediaQuery.of(context).padding.top + 76,
            width: 112,
            height: 164,
            child: Container(
              clipBehavior: Clip.antiAlias,
              foregroundDecoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.white30, width: 1.5),
              ),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                boxShadow: const [
                  BoxShadow(color: Colors.black54, blurRadius: 16)
                ],
              ),
              child: AgoraVideoView(controller: mine),
            ),
          ),
      ]);
    }

    final tiles = [
      tile(call.me, 'You', localView),
      for (final p in people)
        tile(p.uid, p.name,
            call.cameras.contains(p.agora) ? remoteView(p.agora) : null),
    ];
    return SafeArea(
      child: GridView.count(
        // Room for the name on top and the buttons below
        padding: const EdgeInsets.fromLTRB(12, 76, 12, 136),
        crossAxisCount: tiles.length > 2 ? 2 : 1,
        childAspectRatio: tiles.length == 2 ? 1.05 : 0.8,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        children: tiles,
      ),
    );
  }

  // Name, time and the minimize button
  Widget topBar() {
    final big = !call.videoMode &&
        call.remotes.length < 2 &&
        call.sharers.isEmpty &&
        !call.sharing;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
      child: Row(children: [
        _Glass(
          radius: 24,
          child: IconButton(
            // Goes back to the app, the call keeps running
            tooltip: 'Minimize',
            icon: const Icon(Icons.keyboard_arrow_down, size: 28),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
        ),
        Expanded(
          child: big
              // The big picture already shows the name
              ? const Center(child: _Brand())
              : Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(call.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          shadows: [Shadow(blurRadius: 8)])),
                  Text(info,
                      style: const TextStyle(
                          fontSize: 12,
                          color: Colors.white70,
                          shadows: [Shadow(blurRadius: 8)])),
                ]),
        ),
        // Keeps the middle in the middle
        const SizedBox(width: 48),
      ]),
    );
  }

  Widget controls() {
    const off = Color(0x26FFFFFF);
    Widget toggle(IconData icon, String label, bool on, VoidCallback onTap) {
      return _Round(icon, label, on ? Colors.white : off, onTap,
          iconColor: on ? _bg : Colors.white);
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 14),
      child: _Glass(
        radius: 36,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 16, 4, 12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              toggle(call.muted ? Icons.mic_off : Icons.mic, 'Mute',
                  call.muted, call.toggleMute),
              toggle(call.speaker ? Icons.volume_up : Icons.hearing,
                  'Speaker', call.speaker, call.toggleSpeaker),
              toggle(
                  call.shareAsked ? Icons.stop_screen_share : Icons.screen_share,
                  'Share',
                  call.shareAsked,
                  call.toggleShare),
              toggle(call.cameraOn ? Icons.videocam : Icons.videocam_off,
                  'Camera', call.cameraOn, call.toggleCamera),
              if (call.cameraOn) ...[
                toggle(Icons.cameraswitch, 'Flip', false, () {
                  if (call.initialized) call.engine.switchCamera();
                }),
              ],
              _Round(Icons.call_end, 'End', const Color(0xFFFF3B30), call.end),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: call,
      builder: (context, _) {
        // A tap on the video hides the buttons, another tap shows them
        final canHide = call.videoMode && call.remotes.isNotEmpty;
        final visible = !hidden || !canHide;
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle.light,
          child: Scaffold(
            backgroundColor: _bg,
            body: Stack(fit: StackFit.expand, children: [
              _Backdrop(main.uid),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap:
                    canHide ? () => setState(() => hidden = !hidden) : null,
                child: stage(),
              ),
              IgnorePointer(
                ignoring: !visible,
                child: AnimatedOpacity(
                  opacity: visible ? 1 : 0,
                  duration: const Duration(milliseconds: 200),
                  child: SafeArea(
                    child: Column(children: [
                      topBar(),
                      const Spacer(),
                      controls(),
                    ]),
                  ),
                ),
              ),
            ]),
          ),
        );
      },
    );
  }
}

class _Round extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;
  final double size;
  final Color iconColor;

  const _Round(this.icon, this.label, this.color, this.onTap,
      {this.size = 50, this.iconColor = Colors.white});

  @override
  Widget build(BuildContext context) {
    return Column(mainAxisSize: MainAxisSize.min, children: [
      IconButton.filled(
        style: IconButton.styleFrom(
          backgroundColor: color,
          foregroundColor: iconColor,
          fixedSize: Size(size, size),
        ),
        tooltip: label,
        iconSize: size * 0.45,
        icon: Icon(icon),
        onPressed: onTap,
      ),
      const SizedBox(height: 6),
      Text(label,
          style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: Colors.white70)),
    ]);
  }
}

// Frosted glass panel
class _Glass extends StatelessWidget {
  final double radius;
  final Widget child;

  const _Glass({required this.radius, required this.child});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: Container(
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.09),
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: Colors.white.withOpacity(0.12)),
          ),
          child: child,
        ),
      ),
    );
  }
}

// Small rounded label
class _Pill extends StatelessWidget {
  final IconData? icon;
  final String text;

  const _Pill(this.icon, this.text);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.35),
        borderRadius: BorderRadius.circular(30),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) ...[
          Icon(icon, size: 15, color: Colors.greenAccent),
          const SizedBox(width: 7),
        ],
        Flexible(
          child: Text(text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  fontSize: 13, fontWeight: FontWeight.w600)),
        ),
      ]),
    );
  }
}

class _Brand extends StatelessWidget {
  const _Brand();

  @override
  Widget build(BuildContext context) {
    return const Text('QUBIC ROGUEX',
        style: TextStyle(
            fontSize: 12,
            letterSpacing: 4,
            fontWeight: FontWeight.w700,
            color: Colors.white54));
  }
}

// A still blue ring around a picture
class _Ring extends StatelessWidget {
  final Widget child;

  const _Ring(this.child);

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 22),
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: const LinearGradient(
            colors: [Color(0xFF00A3FF), Color(0xFF0044DD)]),
        boxShadow: [
          BoxShadow(color: _blue.withOpacity(0.35), blurRadius: 30)
        ],
      ),
      child: child,
    );
  }
}

// Loads the profile picture of a player
class _Photo extends StatefulWidget {
  final String uid;
  final Widget Function(MemoryImage? image) builder;

  const _Photo(this.uid, this.builder);

  @override
  State<_Photo> createState() => _PhotoState();
}

class _PhotoState extends State<_Photo> {
  String photo = '';
  MemoryImage? image;
  StreamSubscription<dynamic>? sub;

  @override
  void initState() {
    super.initState();
    load();
  }

  void load() {
    sub?.cancel();
    photo = '';
    image = null;
    if (widget.uid.isEmpty) return;
    sub = FirebaseFirestore.instance
        .collection('users')
        .doc(widget.uid)
        .snapshots()
        .listen((s) {
      final next = (s.data()?['photo'] ?? '').toString();
      if (next == photo || !mounted) return;
      setState(() {
        photo = next;
        try {
          image = next.isEmpty ? null : MemoryImage(base64Decode(next));
        } catch (_) {
          image = null;
        }
      });
    }, onError: (_) {});
  }

  @override
  void didUpdateWidget(_Photo old) {
    super.didUpdateWidget(old);
    if (old.uid != widget.uid) load();
  }

  @override
  void dispose() {
    sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(image);
}

// The round profile picture of a player
class _Face extends StatelessWidget {
  final String uid;
  final String name;
  final double radius;

  const _Face(this.uid, this.name, this.radius);

  @override
  Widget build(BuildContext context) {
    return _Photo(
      uid,
      (image) => CircleAvatar(
        radius: radius,
        backgroundColor: const Color(0xFF0F1E36),
        backgroundImage: image,
        child: image == null
            ? Text(name.isEmpty ? '?' : name[0].toUpperCase(),
                style: TextStyle(
                    fontSize: radius * 0.75, fontWeight: FontWeight.bold))
            : null,
      ),
    );
  }
}

// The player's picture, blurred and darkened, behind the whole screen
class _Backdrop extends StatelessWidget {
  final String uid;

  const _Backdrop(this.uid);

  @override
  Widget build(BuildContext context) {
    return _Photo(
      uid,
      (image) => Stack(fit: StackFit.expand, children: [
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF0B2450), _bg, Color(0xFF02040A)],
            ),
          ),
        ),
        if (image != null)
          Opacity(
            opacity: 0.45,
            child: ImageFiltered(
              imageFilter: ImageFilter.blur(sigmaX: 40, sigmaY: 40),
              child: Image(
                  image: image, fit: BoxFit.cover, gaplessPlayback: true),
            ),
          ),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0x66000000), Color(0x22000000), Color(0xB3000000)],
            ),
          ),
        ),
      ]),
    );
  }
}

// ================= RINGING SOUNDS =================

// The sounds are made here, so no sound file is needed
class _Tone {
  final String name;
  final AudioContextAndroid context;
  final Uint8List Function() make;

  _Tone(this.name, this.context, this.make);

  /// What the person being called hears.
  _Tone.ringtone()
      : this(
          'ringtone',
          const AudioContextAndroid(
            contentType: AndroidContentType.sonification,
            usageType: AndroidUsageType.notificationRingtone,
            audioFocus: AndroidAudioFocus.gainTransient,
          ),
          () {
            // Two quick rising phrases, then a short rest
            const notes = [659.25, 830.61, 987.77, 1318.5];
            return _wav(2.4, (t) {
              if (t >= 1.44) return 0;
              final part = t % 0.72;
              if (part >= 0.56) return 0;
              final i = part ~/ 0.14;
              final since = part - i * 0.14;
              final fade = exp(-since * 14) * min(1.0, since * 200);
              final w = 2 * pi * notes[i] * since;
              return (sin(w) + 0.35 * sin(2 * w)) * fade * 0.6;
            });
          },
        );

  /// What the caller hears while waiting.
  _Tone.ringback()
      : this(
          'ringback',
          const AudioContextAndroid(
            contentType: AndroidContentType.sonification,
            usageType: AndroidUsageType.voiceCommunicationSignalling,
            // The call keeps the sound system, this only plays on top
            audioFocus: AndroidAudioFocus.none,
          ),
          () => _wav(3.0, (t) {
            if (t >= 1.0) return 0;
            final fade = min(1.0, min(t, 1.0 - t) * 40);
            return (sin(2 * pi * 440 * t) + sin(2 * pi * 480 * t)) *
                fade *
                0.18;
          }),
        );

  AudioPlayer? _player;
  bool _stopped = false;

  Future<void> play() async {
    if (_stopped || _player != null) return;
    final player = _player = AudioPlayer();
    try {
      final file = File('${Directory.systemTemp.path}/call_$name.wav');
      await file.writeAsBytes(make());
      await player.setAudioContext(AudioContext(android: context));
      await player.setReleaseMode(ReleaseMode.loop);
      if (!_stopped) await player.play(DeviceFileSource(file.path));
      // Stopped while it was starting
      if (_stopped) await player.stop();
    } catch (e) {
      debugPrint('ring sound failed: $e');
    }
  }

  void stop() {
    if (_stopped) return;
    _stopped = true;
    _player?.dispose().catchError((_) {});
  }
}

// A mono WAV file of [seconds], with the loudness at each moment from [at]
Uint8List _wav(double seconds, double Function(double t) at) {
  const rate = 16000;
  final count = (rate * seconds).round();
  final data = ByteData(44 + count * 2);
  void text(int offset, String value) {
    for (var i = 0; i < value.length; i++) {
      data.setUint8(offset + i, value.codeUnitAt(i));
    }
  }

  text(0, 'RIFF');
  data.setUint32(4, 36 + count * 2, Endian.little);
  text(8, 'WAVEfmt ');
  data.setUint32(16, 16, Endian.little);
  data.setUint16(20, 1, Endian.little); // plain samples
  data.setUint16(22, 1, Endian.little); // one channel
  data.setUint32(24, rate, Endian.little);
  data.setUint32(28, rate * 2, Endian.little);
  data.setUint16(32, 2, Endian.little);
  data.setUint16(34, 16, Endian.little);
  text(36, 'data');
  data.setUint32(40, count * 2, Endian.little);
  for (var i = 0; i < count; i++) {
    final v = (at(i / rate).clamp(-1.0, 1.0) * 32767).round();
    data.setInt16(44 + i * 2, v, Endian.little);
  }
  return data.buffer.asUint8List();
}
