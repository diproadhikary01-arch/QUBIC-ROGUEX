import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'notify.dart';
import 'main.dart' show avatar;
import 'staff.dart' show managerStream;

const _blue = Color(0xFF4C8DD9);
const _bg = Color(0xFF0A1220);

const positionPoints = <int, int>{
  1: 12, 2: 9, 3: 8, 4: 7, 5: 6, 6: 5, 7: 4, 8: 3, 9: 2, 10: 1,
};
int posPts(int p) => positionPoints[p] ?? 0;

final _fs = FirebaseFirestore.instance;
final _lb = _fs.collection('leaderboard');

// Owner and Admins both manage the squad
Stream<bool> adminStream() => managerStream();

String mentionOf(String name) => '@${name.replaceAll(' ', '_')}';

class Leaderboard extends StatefulWidget {
  const Leaderboard({super.key});
  @override
  State<Leaderboard> createState() => _LeaderboardState();
}

class _LeaderboardState extends State<Leaderboard> {
  String selected = 'all';
  // Loaded once, for the pictures on the squad cards
  late final Future<QuerySnapshot<Map<String, dynamic>>> _people =
      _fs.collection('users').get();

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
                  foregroundColor: Colors.white,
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
                      () => {
                            'uid': pm['uid'],
                            'name': pm['name'],
                            'kills': 0,
                            'matches': 0
                          });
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
                  _standingsHeader(all),
                  const SizedBox(height: 10),
                  if (sel.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(28),
                      child: Center(
                          child: Text('No matches yet',
                              style: TextStyle(color: Colors.white54))),
                    )
                  else ...[
                    _booyah(sel, single != null, teamKills, teamPos),
                    const SizedBox(height: 10),
                    _matchChips(all),
                    const SizedBox(height: 10),
                    _players(rows),
                    _panel(
                      Column(children: [
                        const Text('TOTAL POINT',
                            style: TextStyle(
                                color: _soft, fontSize: 11, letterSpacing: 4)),
                        Text('${teamKills + teamPos}',
                            style: const TextStyle(
                                fontSize: 44, fontWeight: FontWeight.w900)),
                        Text('$teamKills kill  +  $teamPos position',
                            style: const TextStyle(color: Colors.white54)),
                      ]),
                      glow: true,
                    ),
                    // Room so the Add match button does not cover the total
                    const SizedBox(height: 90),
                  ],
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
        color: const Color(0xFF121A2B),
        borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(18), bottomRight: Radius.circular(18)),
        border: Border.all(color: _soft.withOpacity(0.22)),
      ),
      child: Row(children: [
        const Icon(Icons.emoji_events, color: _blue),
        const SizedBox(width: 10),
        Expanded(
          child: Text('Matches',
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

  static const _soft = Color(0xFF8FB8E8);

  // A flat panel with two cut corners, like a game HUD
  Widget _panel(Widget child, {bool glow = false, double cut = 18}) {
    return Material(
      color: const Color(0xFF121A2B),
      shape: BeveledRectangleBorder(
        borderRadius: BorderRadius.only(
            topLeft: Radius.circular(cut), bottomRight: Radius.circular(cut)),
        side: BorderSide(
            color: _soft.withOpacity(glow ? 0.9 : 0.22),
            width: glow ? 1.6 : 1),
      ),
      child: Padding(padding: const EdgeInsets.all(16), child: child),
    );
  }

  // Position 1 is a Booyah. The ring shows how many matches were won.
  Widget _booyah(List<QueryDocumentSnapshot<Map<String, dynamic>>> sel,
      bool single, int kills, int pos) {
    final wins = sel.where((m) => m.data()['position'] == 1).length;
    final won = wins > 0;
    final center = single
        ? (won ? '#1' : '#${sel.first.data()['position'] ?? '-'}')
        : '$wins';
    return _panel(
      Row(children: [
        SizedBox(
          width: 118,
          height: 118,
          child: Stack(alignment: Alignment.center, children: [
            SizedBox.expand(
              child: CircularProgressIndicator(
                value: wins / sel.length,
                strokeWidth: 7,
                color: _soft,
                backgroundColor: Colors.white10,
              ),
            ),
            Column(mainAxisSize: MainAxisSize.min, children: [
              Text(center,
                  style: const TextStyle(
                      fontSize: 32, fontWeight: FontWeight.w900)),
              const Text('BOOYAH',
                  style: TextStyle(
                      color: _soft, fontSize: 10, letterSpacing: 3)),
            ]),
          ]),
        ),
        const SizedBox(width: 22),
        Expanded(
          child: Column(children: [
            _line('Match', '${sel.length}'),
            _line('Kill', '$kills'),
            _line('Position point', '$pos'),
            _line('Total point', '${kills + pos}'),
          ]),
        ),
      ]),
      glow: won,
      cut: 30,
    );
  }

  Widget _line(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          Text(label, style: const TextStyle(color: Colors.white54)),
          const Expanded(
              child: Divider(indent: 10, endIndent: 10, color: Colors.white12)),
          Text(value,
              style:
                  const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
        ]),
      );

  // One chip for each match, so a Booyah is seen at a glance
  Widget _matchChips(List<QueryDocumentSnapshot<Map<String, dynamic>>> all) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(children: [
        for (int i = all.length - 1; i >= 0; i--)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              showCheckmark: false,
              selectedColor: const Color(0xFF244A7A),
              backgroundColor: const Color(0xFF121A2B),
              selected: selected == all[i].id,
              label: Text(all[i].data()['position'] == 1
                  ? 'M${i + 1}  BOOYAH'
                  : 'M${i + 1}  #${all[i].data()['position'] ?? '-'}'),
              onSelected: (on) =>
                  setState(() => selected = on ? all[i].id : 'all'),
            ),
          ),
      ]),
    );
  }

  // Every player looks the same, in name order, with no rank
  Widget _players(List<Map<String, dynamic>> rows) {
    return FutureBuilder<QuerySnapshot<Map<String, dynamic>>>(
      future: _people,
      builder: (context, s) {
        final people = {
          for (final d in s.data?.docs ?? []) d.id: d.data(),
        };
        return Column(children: [
          for (final r in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _panel(Row(children: [
                avatar(people[r['uid']] ?? {}, r['name'].toString(), r: 22),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(r['name'].toString(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style:
                                const TextStyle(fontWeight: FontWeight.w700)),
                        Text('${r['matches']} match played',
                            style: const TextStyle(
                                color: Colors.white38, fontSize: 12)),
                      ]),
                ),
                const Icon(Icons.gps_fixed, size: 16, color: _soft),
                const SizedBox(width: 6),
                Text('${r['kills']}',
                    style: const TextStyle(
                        fontSize: 24, fontWeight: FontWeight.w900)),
              ])),
            ),
        ]);
      },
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
