import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'notify.dart';

const _blue = Color(0xFF1E90FF);
const _gold = Color(0xFFFFC107);
const _orange = Color(0xFFFF7A1A);
const _purple = Color(0xFF9B6CFF);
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
                ..sort((a, b) => (b['kills'] as int).compareTo(a['kills'] as int));

              final single = selected != 'all' && sel.isNotEmpty ? sel.first : null;

              return ListView(
                padding: const EdgeInsets.fromLTRB(12, 14, 12, 90),
                children: [
                  _modeSwitch(),
                  const SizedBox(height: 14),
                  if (!equal) ...[_podium(rows), const SizedBox(height: 16)],
                  _standingsHeader(all),
                  const SizedBox(height: 8),
                  _tableHead(single != null),
                  if (rows.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(28),
                      child: Center(
                          child: Text('No matches yet',
                              style: TextStyle(color: Colors.white54))),
                    ),
                  if (equal)
                    for (final r in [...rows]..sort((a, b) => a['name']
                        .toString()
                        .toLowerCase()
                        .compareTo(b['name'].toString().toLowerCase())))
                      _equalRow(r, single)
                  else
                    for (int i = 0; i < rows.length; i++)
                      _row(i, rows[i], single),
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
        ButtonSegment(value: false, label: Text('Ranking')),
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

  // Most kills in the table, for the bar under each row
  int _top = 0;

  // The leader gets a wide champion card, 2nd and 3rd share the line below
  Widget _podium(List<Map<String, dynamic>> rows) {
    _top = rows.isEmpty ? 0 : rows.first['kills'] as int;
    if (rows.isEmpty) return const SizedBox.shrink();
    return Column(children: [
      _champion(rows.first),
      if (rows.length > 1) ...[
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: _card(const Color(0xFFC9D6E8), 2, rows[1])),
          const SizedBox(width: 10),
          Expanded(
            child: rows.length > 2
                ? _card(_orange, 3, rows[2])
                : const SizedBox.shrink(),
          ),
        ]),
      ],
    ]);
  }

  Widget _champion(Map<String, dynamic> r) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF5A4104), Color(0xFF1A1608), Color(0xFF0A1424)],
        ),
        border: Border.all(color: _gold, width: 1.4),
        boxShadow: [
          BoxShadow(
              color: _gold.withOpacity(0.3),
              blurRadius: 26,
              offset: const Offset(0, 8)),
        ],
      ),
      child: Row(children: [
        const Icon(Icons.emoji_events, color: _gold, size: 58),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('CHAMPION',
                    style: TextStyle(
                        color: _gold,
                        fontSize: 11,
                        letterSpacing: 4,
                        fontWeight: FontWeight.bold)),
                Text(r['name'].toString(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 22, fontWeight: FontWeight.w900)),
                Text('${r['matches']} match',
                    style: const TextStyle(color: Colors.white54)),
              ]),
        ),
        Column(children: [
          Text('${r['kills']}',
              style: const TextStyle(
                  color: _gold, fontSize: 38, fontWeight: FontWeight.w900)),
          const Text('KILLS',
              style: TextStyle(fontSize: 10, letterSpacing: 2)),
        ]),
      ]),
    );
  }

  Widget _card(Color c, int rank, Map<String, dynamic> r) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color.alphaBlend(c.withOpacity(0.26), _bg), _bg]),
        border: Border.all(color: c.withOpacity(0.7)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('#$rank',
            style: TextStyle(
                color: c, fontSize: 22, fontWeight: FontWeight.w900)),
        Text(r['name'].toString(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.bold)),
        Text('${r['kills']} kill • ${r['matches']} match',
            style: const TextStyle(color: Colors.white54, fontSize: 12)),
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
          child: Text(equal ? 'Tournament' : 'Overall Standings',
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
        if (!equal)
          const SizedBox(
              width: 34,
              child: Text('#', style: TextStyle(color: Colors.white70))),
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

  Widget _row(int i, Map<String, dynamic> r,
      QueryDocumentSnapshot<Map<String, dynamic>>? single) {
    final c = [_gold, Colors.blueGrey.shade200, _orange, _purple];
    final color = i < 4 ? c[i] : Colors.white24;
    final pos = single == null ? '${r['matches']}' : '#${single.data()['position'] ?? '-'}';
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [
          Color.alphaBlend(color.withOpacity(0.18), _bg),
          _bg,
        ]),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
            color: color.withOpacity(0.55), width: i == 0 ? 1.6 : 1),
        boxShadow: i == 0 ? [BoxShadow(color: _gold.withOpacity(0.3), blurRadius: 10)] : null,
      ),
      child: Row(children: [
        SizedBox(
            width: 34,
            child: Text('${i + 1}',
                style: TextStyle(
                    fontSize: 18, fontWeight: FontWeight.w900, color: color))),
        Expanded(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
              Text(r['name'].toString(),
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
              LinearProgressIndicator(
                value: _top == 0 ? 0 : (r['kills'] as int) / _top,
                minHeight: 4,
                borderRadius: BorderRadius.circular(4),
                backgroundColor: Colors.white10,
                color: i < 4 ? color : _blue,
              ),
            ])),
        SizedBox(
            width: 50,
            child: Text('${r['kills']}',
                textAlign: TextAlign.center,
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16))),
        SizedBox(
            width: 70,
            child: Text(pos,
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontWeight: FontWeight.w900, fontSize: 18, color: color))),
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
