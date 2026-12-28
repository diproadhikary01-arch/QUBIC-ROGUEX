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
                  _podium(rows),
                  const SizedBox(height: 16),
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

  Widget _podium(List<Map<String, dynamic>> rows) {
    const colors = [_gold, _blue, _orange, _purple];
    return SizedBox(
      height: 170,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (int i = 0; i < 4; i++)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: i < rows.length
                    ? _card(colors[i], rows[i], i == 0)
                    : const SizedBox.shrink(),
              ),
            ),
        ],
      ),
    );
  }

  Widget _card(Color c, Map<String, dynamic> r, bool first) {
    return Column(mainAxisAlignment: MainAxisAlignment.end, children: [
      Icon(Icons.workspace_premium, color: c, size: first ? 30 : 24),
      Container(
        height: first ? 130 : 118,
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: _bg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: c, width: 1.6),
          boxShadow: [BoxShadow(color: c.withOpacity(0.45), blurRadius: 14)],
        ),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          CircleAvatar(
            radius: 20,
            backgroundColor: Colors.black,
            child: Text('QRX',
                style: TextStyle(
                    color: c, fontWeight: FontWeight.w900, fontSize: 12)),
          ),
          const SizedBox(height: 6),
          Text(r['name'].toString().split(' ').first,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            const Icon(Icons.dangerous, size: 14, color: Colors.white70),
            const SizedBox(width: 3),
            Text('${r['kills']} Kill', style: const TextStyle(fontSize: 12)),
          ]),
        ]),
      ),
    ]);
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
        color: _bg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _blue.withOpacity(0.7)),
      ),
      child: Row(children: [
        const Icon(Icons.leaderboard, color: _blue),
        const SizedBox(width: 10),
        const Expanded(
          child: Text('Overall Standings',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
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
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _blue.withOpacity(0.5)),
      ),
      child: Row(children: [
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
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(
        color: _bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color, width: i == 0 ? 1.6 : 1),
        boxShadow: i == 0 ? [BoxShadow(color: _gold.withOpacity(0.3), blurRadius: 10)] : null,
      ),
      child: Row(children: [
        SizedBox(
            width: 34,
            child: Text('${i + 1}',
                style: TextStyle(
                    fontSize: 18, fontWeight: FontWeight.w900, color: color))),
        Expanded(
            child: Text(r['name'].toString(),
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.bold))),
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
        color: _bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _blue, width: 1.4),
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
  final picked = List<String?>.generate(4, (i) {
    if (i < exPlayers.length) {
      final id = (exPlayers[i] as Map)['uid']?.toString();
      return users.docs.any((u) => u.id == id) ? id : null;
    }
    return null;
  });
  final kills = List.generate(4, (i) {
    final k = i < exPlayers.length ? (exPlayers[i] as Map)['kills'] : 0;
    return TextEditingController(text: '${k ?? 0}');
  });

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
            for (int i = 0; i < 4; i++)
              Row(children: [
                Expanded(
                  flex: 3,
                  child: DropdownButtonFormField<String>(
                    isExpanded: true,
                    value: picked[i],
                    hint: Text('Player ${i + 1}'),
                    items: users.docs
                        .map((u) => DropdownMenuItem(
                            value: u.id,
                            child: Text((u.data()['name'] ?? '?').toString(),
                                overflow: TextOverflow.ellipsis)))
                        .toList(),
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
                    final ids = picked.whereType<String>().toList();
                    final pos = int.tryParse(position.text.trim()) ?? 0;
                    String? problem;
                    if (ids.isEmpty) {
                      problem = 'Pick at least one player';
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
                    for (int i = 0; i < 4; i++) {
                      final id = picked[i];
                      if (id == null) continue;
                      final u =
                          users.docs.firstWhere((x) => x.id == id).data();
                      players.add({
                        'uid': id,
                        'name': (u['name'] ?? '?').toString(),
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
    'mentions': players.map((p) => p['uid']).toList(),
    'uid': me.uid,
    'name': me.displayName ?? 'Admin',
    'time': FieldValue.serverTimestamp(),
  });
  pushNotify(ref.path);
}
