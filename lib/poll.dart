import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'main.dart';
import 'notify.dart';
import 'squad.dart' show postAnnouncement;
import 'leaderboard.dart' show adminStream;

final _polls = FirebaseFirestore.instance.collection('polls');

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

class PollPage extends StatefulWidget {
  final String? groupId;
  const PollPage({this.groupId, super.key});

  @override
  State<PollPage> createState() => _PollPageState();
}

class _PollPageState extends State<PollPage> {
  final _stream =
      _polls.orderBy('time', descending: true).limit(100).snapshots();

  Future<void> add() async {
    final poll = await showDialog<_NewPoll>(
        context: context, builder: (_) => const _PollDialog());
    if (poll == null || !mounted) return;
    await _run(context, () async {
      final group = widget.groupId;
      await _polls.add({
        'question': poll.question,
        'options': poll.options,
        'time': FieldValue.serverTimestamp(),
        'by': FirebaseAuth.instance.currentUser!.uid,
        if (group != null) 'group': group,
      });
      final text = 'New poll: ${poll.question}\nOpen Polls to vote.';
      if (group != null) {
        await _announceInGroup(group, text);
      } else {
        await postAnnouncement('squad_room', text);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<bool>(
      stream: adminStream(),
      builder: (context, a) {
        final isAdmin = a.data == true;
        return Scaffold(
          backgroundColor: kBg,
          appBar: AppBar(
              backgroundColor: kBg,
              title: const Text('Polls')),
          floatingActionButton: isAdmin
              ? FloatingActionButton.extended(
                  onPressed: add,
                  icon: const Icon(Icons.add),
                  label: const Text('New poll'))
              : null,
          body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: _stream,
            builder: (c, s) {
              if (s.hasError) {
                return const Center(child: Text('Could not load polls'));
              }
              if (!s.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              // Only the polls of this group
              final docs = s.data!.docs
                  .where((d) => d.data()['group'] == widget.groupId)
                  .toList();
              if (docs.isEmpty) {
                return const Center(
                    child: Text('No polls yet',
                        style: TextStyle(color: Colors.white54)));
              }
              return ListView(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 90),
                children: [
                  for (final d in docs)
                    _PollCard(d, isAdmin, key: ValueKey(d.id)),
                ],
              );
            },
          ),
        );
      },
    );
  }
}

class _PollCard extends StatelessWidget {
  final QueryDocumentSnapshot<Map<String, dynamic>> doc;
  final bool isAdmin;
  const _PollCard(this.doc, this.isAdmin, {super.key});

  @override
  Widget build(BuildContext context) {
    final p = doc.data();
    final options = List<String>.from((p['options'] as List?) ?? const []);
    final me = FirebaseAuth.instance.currentUser!;
    final votes = doc.reference.collection('votes');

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
            child: Text((p['question'] ?? '').toString(),
                style: const TextStyle(
                    fontSize: 17, fontWeight: FontWeight.w800)),
          ),
          if (isAdmin)
            IconButton(
              icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
              onPressed: () => _run(context, () => doc.reference.delete()),
            ),
        ]),
        StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: votes.snapshots(),
          builder: (c, s) {
            final all = s.data?.docs ?? [];
            return Column(children: [
              for (var i = 0; i < options.length; i++)
                _option(
                  label: options[i],
                  voters: all
                      .where((d) => d.data()['choice'] == i)
                      .map((d) => (d.data()['name'] ?? 'Player').toString())
                      .toList(),
                  total: all.length,
                  mine: all
                      .any((d) => d.id == me.uid && d.data()['choice'] == i),
                  onTap: () => _run(
                      context,
                      () => votes.doc(me.uid).set({
                            'choice': i,
                            'name': me.displayName ?? 'Player',
                          })),
                ),
            ]);
          },
        ),
      ]),
    );
  }

  Widget _option({
    required String label,
    required List<String> voters,
    required int total,
    required bool mine,
    required VoidCallback onTap,
  }) {
    final share = total == 0 ? 0.0 : voters.length / total;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(mine ? Icons.check_circle : Icons.circle_outlined,
                size: 20, color: kBlue),
            const SizedBox(width: 8),
            Expanded(child: Text(label)),
            Text('${voters.length}',
                style: const TextStyle(fontWeight: FontWeight.bold)),
          ]),
          const SizedBox(height: 6),
          LinearProgressIndicator(
              value: share,
              minHeight: 6,
              color: kBlue,
              backgroundColor: Colors.white12),
          if (voters.isNotEmpty)
            Text(voters.join(', '),
                style: const TextStyle(color: Colors.white38, fontSize: 12)),
        ]),
      ),
    );
  }
}

class _NewPoll {
  final String question;
  final List<String> options;
  const _NewPoll(this.question, this.options);
}

class _PollDialog extends StatefulWidget {
  const _PollDialog();

  @override
  State<_PollDialog> createState() => _PollDialogState();
}

class _PollDialogState extends State<_PollDialog> {
  final question = TextEditingController();
  final options = List.generate(4, (_) => TextEditingController());

  @override
  void dispose() {
    question.dispose();
    for (final o in options) {
      o.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('New poll'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
              controller: question,
              maxLength: 80,
              decoration: const InputDecoration(labelText: 'Question')),
          for (var i = 0; i < options.length; i++)
            TextField(
                controller: options[i],
                decoration: InputDecoration(
                    labelText: i < 2
                        ? 'Option ${i + 1}'
                        : 'Option ${i + 1} (optional)')),
        ]),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        FilledButton(
          onPressed: () {
            final q = question.text.trim();
            final list = options
                .map((o) => o.text.trim())
                .where((t) => t.isNotEmpty)
                .toList();
            if (q.isEmpty || list.length < 2) return;
            Navigator.pop(context, _NewPoll(q, list));
          },
          child: const Text('Create'),
        ),
      ],
    );
  }
}
