import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'notify.dart';

const _blue = Color(0xFF1E90FF);
const _bg = Color(0xFF0A1220);

const positionPoints = <int, int>{
  1: 12, 2: 9, 3: 8, 4: 7, 5: 6, 6: 5, 7: 4, 8: 3, 9: 2, 10: 1,
};
int posPts(int p) => positionPoints[p] ?? 0;

final _fs = FirebaseFirestore.instance;
final _lb = _fs.collection('leaderboard');

Stream<bool> adminStream() {
  final uid = FirebaseAuth.instance.currentUser?.uid;
  return _fs
      .collection('config')
      .doc('admin')
      .snapshots()
      .map((d) => d.data()?['uid'] == uid)
      .handleError((_) => false);
}

String mentionOf(String name) => '@${name.replaceAll(' ', '_')}';

class Leaderboard extends StatefulWidget {
  const Leaderboard({super.key});
  @override
  State<Leaderboard> createState() => _LeaderboardState();
}

class _LeaderboardState extends State<Leaderboard> {
  String selected = 'all';
  // Tournament view: every player looks the same, with no rank
  bool equal = false;

  late final Stream<bool> _admin = adminStream();
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _matches =
      _lb.orderBy('time').snapshots();

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<bool>(
      stream: _admin,
      builder: (c, a) {
        final isAdmin = a.data == true;
        return Scaffold(
          backgroundColor: Colors.transparent,
          floatingActionButton: isAdmin
              ? FloatingActionButton.extended(
                  backgroundColor: _blue,
                  icon: const Icon(Icons.add),
                  label: const Text('Add match'),
                  onPressed: () => matchDialog(context),
                )
              : null,
          body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: _matches,
            builder: (c, s) {
              if (s.hasError) {
                return const Center(child: Text('Could not load leaderboard'));
              }
              if (!s.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final all = s.data!.docs;
              final sel = all.where((d) => selected == 'all' || d.id == selected).toList();
              if (selected != 'all' && sel.isEmpty) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) setState(() => selected = 'all');
                });
              }

              final table = <String, Map<String, dynamic>>{};
              int teamKills = 0, teamPos = 0;
              for (final m in sel) {
                final d = m.data();
                teamPos += posPts((d['position'] ?? 0) as int);
                for (final p in (d['players'] as List? ?? [])) {
                  final pm = Map<String, dynamic>.from(p as Map);
                  final key = (pm['uid'] ?? pm['name']).toString();
                  final k = (pm['kills'] ?? 0) as int;
                  teamKills += k;
                  final row = table.putIfAbsent(key,
                      () => {'name': pm['name'], 'kills': 0, 'matches': 0});
                  row['kills'] = (row['kills'] as int) + k;
                  row['matches'] = (row['matches'] as int) + 1;
                }
              }
              final rows = table.values.toList()
                ..sort((a, b) => a['name']
                    .toString()
                    .toLowerCase()
                    .compareTo(b['name'].toString().toLowerCase()));

              final single = selected != 'all' && sel.isNotEmpty ? sel.first : null;

              return ListView(
                padding: const EdgeInsets.fromLTRB(12, 14, 12, 90),
                children: [
                  _modeSwitch(),
                  const SizedBox(height: 14),
                  _standingsHeader(all),
                  const SizedBox(height: 8),
                  if (equal) _tableHead(single != null),
                  if (rows.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(28),
                      child: Center(
                          child: Text('No matches yet',
                              style: TextStyle(color: Colors.white54))),
                    ),
                  if (equal)
                    for (final r in rows) _equalRow(r, single)
                  else
                    _squadGrid(rows),
                  const SizedBox(height: 10),
                  _totalBar(teamKills, teamPos),
                  if (single != null && isAdmin) ...[
                    const SizedBox(height: 10),
                    Row(children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          icon: const Icon(Icons.edit),
                          label: const Text('Edit match'),
                          onPressed: () => matchDialog(context, existing: single),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.redAccent),
                          icon: const Icon(Icons.delete),
                          label: const Text('Delete'),
                          onPressed: () => _confirmDelete(context, single),
                        ),
                      ),
                    ]),
                  ],
                ],
              );
            },
          ),
        );
      },
    );
  }

  Widget _modeSwitch() {
    return SegmentedButton<bool>(
      showSelectedIcon: false,
      segments: const [
        ButtonSegment(value: false, label: Text('Squad')),
        ButtonSegment(value: true, label: Text('Tournament')),
      ],
      selected: {equal},
      onSelectionChanged: (v) => setState(() => equal = v.first),
    );
  }

  Widget _equalRow(Map<String, dynamic> r,
      QueryDocumentSnapshot<Map<String, dynamic>>? single) {
    final last = single == null
        ? '${r['matches']}'
        : '#${single.data()['position'] ?? '-'}';
    const number = TextStyle(fontWeight: FontWeight.bold, fontSize: 16);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
      decoration: BoxDecoration(
        color: _bg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _blue.withOpacity(0.35)),
      ),
      child: Row(children: [
        Expanded(
            child: Text(r['name'].toString(),
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.bold))),
        SizedBox(
            width: 50,
            child: Text('${r['kills']}',
                textAlign: TextAlign.center, style: number)),
        SizedBox(
            width: 70,
            child: Text(last, textAlign: TextAlign.center, style: number)),
      ]),
    );
  }

  // Squad view: same card for everyone, in name order, with no rank
  Widget _squadGrid(List<Map<String, dynamic>> rows) {
    return LayoutBuilder(
      builder: (context, box) => Wrap(spacing: 10, runSpacing: 10, children: [
        for (final r in rows)
          SizedBox(
            width: (box.maxWidth - 10) / 2,
            child: Material(
              color: const Color(0xFF10233F),
              shape: BeveledRectangleBorder(
                borderRadius: BorderRadius.circular(18),
                side: BorderSide(color: _blue.withOpacity(0.7)),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(children: [
                  Text(r['name'].toString(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                  Text('${r['kills']}',
                      style: const TextStyle(
                          color: _blue,
                          fontSize: 34,
                          fontWeight: FontWeight.w900)),
                  Text('kill  •  ${r['matches']} match',
                      style: const TextStyle(
                          color: Colors.white54, fontSize: 12)),
                ]),
              ),
            ),
          ),
      ]),
    );
  }

  Widget _standingsHeader(List<QueryDocumentSnapshot<Map<String, dynamic>>> all) {
    final items = <DropdownMenuItem<String>>[
      const DropdownMenuItem(value: 'all', child: Text('Overall')),
      for (int i = 0; i < all.length; i++)
        DropdownMenuItem(
          value: all[i].id,
          child: Text(
              'Match ${(i + 1).toString().padLeft(2, '0')}${(all[i].data()['title'] ?? '').toString().isEmpty ? '' : ' • ${all[i].data()['title']}'}',
              overflow: TextOverflow.ellipsis),
        ),
    ];
    final value = items.any((e) => e.value == selected) ? selected : 'all';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: BoxDecoration(
        gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF112C57), Color(0xFF0A1424)]),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFFFC94A).withOpacity(0.35)),
      ),
      child: Row(children: [
        const Icon(Icons.leaderboard, color: _blue),
        const SizedBox(width: 10),
        Expanded(
          child: Text(equal ? 'Tournament' : 'Our Squad',
              style:
                  const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        ),
        SizedBox(
          width: 130,
          child: DropdownButton<String>(
            isExpanded: true,
            value: value,
            underline: const SizedBox.shrink(),
            dropdownColor: _bg,
            items: items,
            onChanged: (v) => setState(() => selected = v ?? 'all'),
          ),
        ),
      ]),
    );
  }

  Widget _tableHead(bool single) {
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.04),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(children: [
        const Expanded(
            child: Text('Player', style: TextStyle(color: Colors.white70))),
        const SizedBox(
            width: 50,
            child: Text('Kill',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white70))),
        SizedBox(
            width: 70,
            child: Text(single ? 'Position' : 'Matches',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70))),
      ]),
    );
  }

  Widget _totalBar(int kills, int pos) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF112C57), Color(0xFF0A1424)]),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFFFC94A).withOpacity(0.5)),
        boxShadow: [BoxShadow(color: _blue.withOpacity(0.35), blurRadius: 12)],
      ),
      child: Text(
        'Total point = $kills kill + $pos position = ${kills + pos}',
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
      ),
    );
  }

  void _confirmDelete(BuildContext context, DocumentSnapshot m) {
    showDialog(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Delete this match?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () async {
              try {
                await m.reference.delete();
                if (mounted) setState(() => selected = 'all');
              } catch (e) {
                if (mounted) {
                  ScaffoldMessenger.of(this.context).showSnackBar(
                      SnackBar(content: Text('Delete failed: $e')));
                }
              }
              if (d.mounted) Navigator.pop(d);
            },
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }
}

Future<void> matchDialog(BuildContext context,
    {DocumentSnapshot<Map<String, dynamic>>? existing}) async {
  final users = await _fs.collection('users').get();
  if (!context.mounted) return;
  final ex = existing?.data();
  final title = TextEditingController(text: (ex?['title'] ?? '').toString());
  final position = TextEditingController(text: '${ex?['position'] ?? 1}');
  final exPlayers = (ex?['players'] as List? ?? []);
  const guest = '__guest';
  final picked = <String?>[];
  final kills = <TextEditingController>[];
  final guests = <TextEditingController>[];
  void addRow([Map? p]) {
    final id = p?['uid']?.toString();
    final known = users.docs.any((u) => u.id == id);
    picked.add(known ? id : (p == null ? null : guest));
    kills.add(TextEditingController(text: '${p?['kills'] ?? 0}'));
    guests.add(TextEditingController(
        text: known ? '' : (p?['name'] ?? '').toString()));
  }

  for (final p in exPlayers) {
    addRow(p as Map);
  }
  while (picked.length < 4) {
    addRow();
  }

  var saving = false;
  String? error;

  await showDialog(
    context: context,
    builder: (_) => StatefulBuilder(
      builder: (ctx, setS) => AlertDialog(
        title: Text(existing == null ? 'Add match result' : 'Edit match'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
                controller: title,
                decoration: const InputDecoration(labelText: 'Match name')),
            TextField(
                controller: position,
                keyboardType: TextInputType.number,
                decoration:
                    const InputDecoration(labelText: 'Team position (1-12)')),
            const SizedBox(height: 8),
            for (int i = 0; i < picked.length; i++)
              Column(children: [
                Row(children: [
                  Expanded(
                    flex: 3,
                    child: DropdownButtonFormField<String>(
                      isExpanded: true,
                      value: picked[i],
                      hint: Text('Player ${i + 1}'),
                      items: [
                        const DropdownMenuItem(
                            value: guest, child: Text('Guest player')),
                        for (final u in users.docs)
                          DropdownMenuItem(
                              value: u.id,
                              child: Text((u.data()['name'] ?? '?').toString(),
                                  overflow: TextOverflow.ellipsis)),
                      ],
                      onChanged: (v) => setS(() => picked[i] = v),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: kills[i],
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Kill'),
                    ),
                  ),
                ]),
                if (picked[i] == guest)
                  TextField(
                      controller: guests[i],
                      decoration:
                          const InputDecoration(labelText: 'Guest name')),
              ]),
            TextButton.icon(
              icon: const Icon(Icons.person_add),
              label: const Text('Add extra player'),
              onPressed: () => setS(addRow),
            ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(error!,
                    style: const TextStyle(color: Colors.redAccent)),
              ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: saving
                ? null
                : () async {
                    final ids = [
                      for (int i = 0; i < picked.length; i++)
                        if (picked[i] == guest)
                          guests[i].text.trim().toLowerCase()
                        else if (picked[i] != null)
                          picked[i]!
                    ];
                    final pos = int.tryParse(position.text.trim()) ?? 0;
                    String? problem;
                    if (ids.isEmpty) {
                      problem = 'Pick at least one player';
                    } else if (ids.contains('')) {
                      problem = 'Write the guest player name';
                    } else if (ids.toSet().length != ids.length) {
                      problem = 'The same player is picked twice';
                    } else if (pos < 1 || pos > 12) {
                      problem = 'Team position must be 1 to 12';
                    }
                    if (problem != null) {
                      setS(() => error = problem);
                      return;
                    }
                    final players = <Map<String, dynamic>>[];
                    for (int i = 0; i < picked.length; i++) {
                      final id = picked[i];
                      if (id == null) continue;
                      players.add({
                        if (id != guest) 'uid': id,
                        'name': id == guest
                            ? guests[i].text.trim()
                            : (users.docs
                                        .firstWhere((x) => x.id == id)
                                        .data()['name'] ??
                                    '?')
                                .toString(),
                        'kills': int.tryParse(kills[i].text.trim()) ?? 0,
                      });
                    }
                    final t = title.text.trim();
                    final data = {
                      'title': t,
                      'position': pos,
                      'players': players,
                    };
                    // Stops a second tap from adding the match twice
                    setS(() {
                      saving = true;
                      error = null;
                    });
                    try {
                      if (existing == null) {
                        await _lb.add(
                            {...data, 'time': FieldValue.serverTimestamp()});
                      } else {
                        await existing.reference
                            .update({...data, 'edited': true});
                      }
                    } catch (e) {
                      if (ctx.mounted) {
                        setS(() {
                          saving = false;
                          error = 'Save failed: $e';
                        });
                      }
                      return;
                    }
                    if (ctx.mounted) Navigator.pop(ctx);
                    if (existing == null) {
                      try {
                        await _postResult(t, pos, players);
                      } catch (e) {
                        debugPrint('result post failed: $e');
                      }
                    }
                  },
            child: const Text('Save'),
          ),
        ],
      ),
    ),
  );
}

Future<void> _postResult(
    String title, int pos, List<Map<String, dynamic>> players) async {
  final me = FirebaseAuth.instance.currentUser!;
  final totalKills = players.fold<int>(0, (a, p) => a + (p['kills'] as int));
  final b = StringBuffer();
  b.writeln('MATCH RESULT${title.isEmpty ? '' : ': $title'}');
  b.writeln('Team position: #$pos');
  for (final p in players) {
    b.writeln('${mentionOf(p['name'])}: ${p['kills']} kill');
  }
  b.write('Total point = $totalKills kill + ${posPts(pos)} position = ${totalKills + posPts(pos)}');
  final ref = await _fs
      .collection('chats')
      .doc('squad_room')
      .collection('messages')
      .add({
    'text': b.toString(),
    'type': 'text',
    'url': '',
    'fileName': '',
    'announce': true,
    'mentions': players.map((p) => p['uid']).whereType<String>().toList(),
    'uid': me.uid,
    'name': me.displayName ?? 'Admin',
    'time': FieldValue.serverTimestamp(),
  });
  pushNotify(ref.path);
}
