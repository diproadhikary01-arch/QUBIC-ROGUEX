import 'dart:async';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'main.dart';
import 'notify.dart';
import 'squad.dart' show postAnnouncement;
import 'leaderboard.dart' show adminStream;

final _matches = FirebaseFirestore.instance.collection('schedule');

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
];

String _when(DateTime t) {
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  final m = t.minute.toString().padLeft(2, '0');
  final ap = t.hour < 12 ? 'AM' : 'PM';
  return '${_months[t.month - 1]} ${t.day}, $h:$m $ap';
}

String _left(DateTime t) {
  final d = t.difference(DateTime.now());
  if (d.isNegative) return 'Started';
  if (d.inDays > 0) return 'in ${d.inDays}d ${d.inHours % 24}h';
  if (d.inHours > 0) return 'in ${d.inHours}h ${d.inMinutes % 60}m';
  return 'in ${d.inMinutes + 1}m';
}

Future<void> _run(BuildContext context, Future<void> Function() action) async {
  try {
    await action();
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Could not save: $e')));
    }
  }
}

// Posts the announcement inside one private group only
Future<void> _announceInGroup(String groupId, String text) async {
  final u = FirebaseAuth.instance.currentUser!;
  final ref = await FirebaseFirestore.instance
      .collection('groups')
      .doc(groupId)
      .collection('messages')
      .add({
    'text': text,
    'type': 'text',
    'url': '',
    'fileName': '',
    'uid': u.uid,
    'name': u.displayName ?? 'Player',
    'time': FieldValue.serverTimestamp(),
    'announce': true,
    'mentions': <String>[],
  });
  pushNotify(ref.path);
}

class SchedulePage extends StatefulWidget {
  final String? groupId;
  const SchedulePage({this.groupId, super.key});

  @override
  State<SchedulePage> createState() => _SchedulePageState();
}

class _SchedulePageState extends State<SchedulePage> {
  // Matches stay in the list until 3 hours after their start time
  final _stream = _matches
      .where('at',
          isGreaterThan: Timestamp.fromDate(
              DateTime.now().subtract(const Duration(hours: 3))))
      .orderBy('at')
      .snapshots();
  Timer? _tick;
  bool isAdmin = false;
  StreamSubscription<bool>? _adminSub;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
    _adminSub = adminStream().listen((v) {
      if (mounted) setState(() => isAdmin = v);
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    _adminSub?.cancel();
    super.dispose();
  }

  Future<void> add() async {
    final match = await showDialog<_NewMatch>(
        context: context, builder: (_) => const _MatchDialog());
    if (match == null || !mounted) return;
    await _run(context, () async {
      final group = widget.groupId;
      await _matches.add({
        'title': match.title,
        'note': match.note,
        'at': Timestamp.fromDate(match.at),
        'by': FirebaseAuth.instance.currentUser!.uid,
        if (group != null) 'group': group,
      });
      final text =
          'New match: ${match.title}\n${_when(match.at)}\nOpen Schedule and mark Ready or Busy.';
      if (group != null) {
        await _announceInGroup(group, text);
      } else {
        await postAnnouncement('squad_room', text);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBg,
      appBar: AppBar(
          backgroundColor: kBg,
          title: const Text('Match Schedule')),
      floatingActionButton: isAdmin
          ? FloatingActionButton.extended(
              onPressed: add,
              icon: const Icon(Icons.add),
              label: const Text('Add match'))
          : null,
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _stream,
        builder: (c, s) {
          if (s.hasError) {
            return const Center(child: Text('Could not load the schedule'));
          }
          if (!s.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          // Only the matches of this group
          final docs = s.data!.docs
              .where((d) => d.data()['group'] == widget.groupId)
              .toList();
          if (docs.isEmpty) {
            return const Center(
                child: Text('No upcoming matches',
                    style: TextStyle(color: Colors.white54)));
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 90),
            children: [
              for (final d in docs)
                _MatchCard(d, isAdmin, key: ValueKey(d.id)),
            ],
          );
        },
      ),
    );
  }
}

class _MatchCard extends StatelessWidget {
  final QueryDocumentSnapshot<Map<String, dynamic>> doc;
  final bool isAdmin;
  const _MatchCard(this.doc, this.isAdmin, {super.key});

  @override
  Widget build(BuildContext context) {
    final m = doc.data();
    final at = (m['at'] as Timestamp).toDate();
    final note = (m['note'] ?? '').toString();
    final me = FirebaseAuth.instance.currentUser!;
    final rsvp = doc.reference.collection('rsvp');

    Future<void> mark(String status) => _run(
        context,
        () => rsvp.doc(me.uid).set(
            {'status': status, 'name': me.displayName ?? 'Player'}));

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF07101F),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: kBlue, width: 1.2),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text((m['title'] ?? 'Match').toString(),
                style: const TextStyle(
                    fontSize: 18, fontWeight: FontWeight.w800)),
          ),
          if (isAdmin)
            IconButton(
              icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
              onPressed: () => _run(context, () => doc.reference.delete()),
            ),
        ]),
        Text('${_when(at)}  •  ${_left(at)}',
            style: const TextStyle(color: kBlue, fontWeight: FontWeight.bold)),
        if (note.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(note, style: const TextStyle(color: Colors.white70)),
          ),
        StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: rsvp.snapshots(),
          builder: (c, s) {
            final all = s.data?.docs ?? [];
            String names(String status) => all
                .where((d) => d.data()['status'] == status)
                .map((d) => (d.data()['name'] ?? 'Player').toString())
                .join(', ');
            int count(String status) =>
                all.where((d) => d.data()['status'] == status).length;
            final mine = all
                .where((d) => d.id == me.uid)
                .map((d) => d.data()['status'])
                .join();

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 10),
                Wrap(spacing: 10, children: [
                  ChoiceChip(
                    label: Text('Ready (${count('ready')})'),
                    selected: mine == 'ready',
                    selectedColor: Colors.green.withOpacity(0.5),
                    onSelected: (_) => mark('ready'),
                  ),
                  ChoiceChip(
                    label: Text('Busy (${count('busy')})'),
                    selected: mine == 'busy',
                    selectedColor: Colors.redAccent.withOpacity(0.5),
                    onSelected: (_) => mark('busy'),
                  ),
                ]),
                if (count('ready') > 0)
                  Text('Ready: ${names('ready')}',
                      style: const TextStyle(color: Colors.white54)),
                if (count('busy') > 0)
                  Text('Busy: ${names('busy')}',
                      style: const TextStyle(color: Colors.white38)),
              ],
            );
          },
        ),
      ]),
    );
  }
}

class _NewMatch {
  final String title, note;
  final DateTime at;
  const _NewMatch(this.title, this.note, this.at);
}

class _MatchDialog extends StatefulWidget {
  const _MatchDialog();

  @override
  State<_MatchDialog> createState() => _MatchDialogState();
}

class _MatchDialogState extends State<_MatchDialog> {
  final title = TextEditingController();
  final note = TextEditingController();
  DateTime? at;

  @override
  void dispose() {
    title.dispose();
    note.dispose();
    super.dispose();
  }

  Future<void> pickTime() async {
    final now = DateTime.now();
    final day = await showDatePicker(
        context: context,
        initialDate: now,
        firstDate: now,
        lastDate: now.add(const Duration(days: 90)));
    if (day == null || !mounted) return;
    final time =
        await showTimePicker(context: context, initialTime: TimeOfDay.now());
    if (time == null || !mounted) return;
    setState(() => at =
        DateTime(day.year, day.month, day.day, time.hour, time.minute));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Add match'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
              controller: title,
              maxLength: 40,
              decoration: const InputDecoration(labelText: 'Match name')),
          TextField(
              controller: note,
              maxLength: 120,
              decoration:
                  const InputDecoration(labelText: 'Note (optional)')),
          OutlinedButton.icon(
            icon: const Icon(Icons.schedule),
            label: Text(at == null ? 'Pick date and time' : _when(at!)),
            onPressed: pickTime,
          ),
        ]),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        FilledButton(
          onPressed: () {
            final t = title.text.trim();
            if (t.isEmpty || at == null) return;
            Navigator.pop(context, _NewMatch(t, note.text.trim(), at!));
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}
