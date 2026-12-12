import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

const _blue = Color(0xFF1E90FF);
const _gold = Color(0xFFFFC107);
const killPoint = 1;
const booyahPoint = 10;

final _lb = FirebaseFirestore.instance.collection('leaderboard');
final _users = FirebaseFirestore.instance.collection('users');

class Leaderboard extends StatelessWidget {
  const Leaderboard({super.key});

  @override
  Widget build(BuildContext context) {
    final me = FirebaseAuth.instance.currentUser!.uid;
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _users.doc(me).snapshots(),
      builder: (c, us) {
        final isAdmin = us.data?.data()?['isAdmin'] == true;
        return Scaffold(
          backgroundColor: Colors.transparent,
          floatingActionButton: isAdmin
              ? FloatingActionButton.extended(
                  backgroundColor: _blue,
                  icon: const Icon(Icons.add),
                  label: const Text('Add match'),
                  onPressed: () => addMatch(context),
                )
              : null,
          body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: _lb.orderBy('time', descending: true).snapshots(),
            builder: (c, s) {
              if (!s.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final matches = s.data!.docs;
              final table = <String, Map<String, dynamic>>{};
              for (final m in matches) {
                final d = m.data();
                final booyah = d['booyah'] == true;
                final players = (d['players'] as List?) ?? [];
                for (final p in players) {
                  final pm = Map<String, dynamic>.from(p as Map);
                  final key = (pm['name'] ?? '?').toString();
                  final k = (pm['kills'] ?? 0) as int;
                  final row = table.putIfAbsent(
                      key, () => {'name': key, 'kills': 0, 'booyah': 0, 'matches': 0});
                  row['kills'] = (row['kills'] as int) + k;
                  row['matches'] = (row['matches'] as int) + 1;
                  if (booyah) row['booyah'] = (row['booyah'] as int) + 1;
                }
              }
              final rows = table.values.toList()
                ..sort((a, b) =>
                    _pts(b).compareTo(_pts(a)) != 0
                        ? _pts(b).compareTo(_pts(a))
                        : (b['kills'] as int).compareTo(a['kills'] as int));
              return ListView(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 90),
                children: [
                  const Row(children: [
                    Icon(Icons.emoji_events, color: _gold),
                    SizedBox(width: 8),
                    Text('Point Table',
                        style: TextStyle(
                            fontSize: 24, fontWeight: FontWeight.w800)),
                  ]),
                  Text(
                      'Kill = $killPoint pt, Booyah = $booyahPoint pts',
                      style: const TextStyle(color: Colors.white54)),
                  const SizedBox(height: 12),
                  if (rows.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(30),
                      child: Center(
                          child: Text('No matches yet',
                              style: TextStyle(color: Colors.white54))),
                    )
                  else
                    _table(rows),
                  const SizedBox(height: 20),
                  const Text('Matches',
                      style:
                          TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  ...matches.map((m) => _matchCard(context, m, isAdmin)),
                ],
              );
            },
          ),
        );
      },
    );
  }

  static int _pts(Map<String, dynamic> r) =>
      (r['kills'] as int) * killPoint + (r['booyah'] as int) * booyahPoint;

  Widget _table(List<Map<String, dynamic>> rows) {
    Widget cell(String t, {bool bold = false, double w = 50, Color? c}) =>
        SizedBox(
          width: w,
          child: Text(t,
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontWeight: bold ? FontWeight.bold : FontWeight.normal,
                  color: c)),
        );
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF0A1220),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _blue.withOpacity(0.6)),
      ),
      padding: const EdgeInsets.all(12),
      child: Column(children: [
        Row(children: [
          cell('#', bold: true, w: 30),
          const Expanded(
              child: Text('Player',
                  style: TextStyle(fontWeight: FontWeight.bold))),
          cell('M', bold: true, w: 34),
          cell('Kill', bold: true),
          cell('Booyah', bold: true, w: 60),
          cell('Pts', bold: true, c: _gold),
        ]),
        const Divider(),
        for (int i = 0; i < rows.length; i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(children: [
              cell('${i + 1}', bold: true, w: 30, c: i == 0 ? _gold : null),
              Expanded(
                  child: Text(rows[i]['name'].toString(),
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontWeight:
                              i < 3 ? FontWeight.bold : FontWeight.normal))),
              cell('${rows[i]['matches']}', w: 34),
              cell('${rows[i]['kills']}'),
              cell('${rows[i]['booyah']}', w: 60),
              cell('${_pts(rows[i])}', bold: true, c: _gold),
            ]),
          ),
      ]),
    );
  }

  Widget _matchCard(BuildContext context, QueryDocumentSnapshot<Map<String, dynamic>> m, bool isAdmin) {
    final d = m.data();
    final players = (d['players'] as List?) ?? [];
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF0A1220),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
            color: d['booyah'] == true ? _gold : _blue.withOpacity(0.4)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
              child: Text((d['title'] ?? 'Match').toString(),
                  style: const TextStyle(fontWeight: FontWeight.bold))),
          if (d['booyah'] == true)
            const Text('BOOYAH', style: TextStyle(color: _gold, fontWeight: FontWeight.bold)),
          if (isAdmin)
            IconButton(
              icon: const Icon(Icons.delete, color: Colors.redAccent, size: 20),
              onPressed: () => m.reference.delete(),
            ),
        ]),
        const SizedBox(height: 4),
        Text(
            players
                .map((p) => '${(p as Map)['name']}: ${p['kills']}')
                .join('   '),
            style: const TextStyle(color: Colors.white70)),
      ]),
    );
  }

  Future<void> addMatch(BuildContext context) async {
    final users = await _users.get();
    final names = users.docs
        .map((u) => (u.data()['name'] ?? '').toString())
        .where((n) => n.isNotEmpty)
        .toList();
    if (!context.mounted) return;
    final title = TextEditingController();
    final picked = List<String?>.filled(4, null);
    final kills = List.generate(4, (_) => TextEditingController(text: '0'));
    bool booyah = false;
    await showDialog(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: const Text('Add match result'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(
                  controller: title,
                  decoration:
                      const InputDecoration(labelText: 'Match name')),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Booyah?'),
                value: booyah,
                onChanged: (v) => setS(() => booyah = v),
              ),
              for (int i = 0; i < 4; i++)
                Row(children: [
                  Expanded(
                    flex: 3,
                    child: DropdownButtonFormField<String>(
                      isExpanded: true,
                      value: picked[i],
                      hint: Text('Player ${i + 1}'),
                      items: names
                          .map((n) =>
                              DropdownMenuItem(value: n, child: Text(n)))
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
            ]),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                final players = <Map<String, dynamic>>[];
                for (int i = 0; i < 4; i++) {
                  if (picked[i] != null) {
                    players.add({
                      'name': picked[i],
                      'kills': int.tryParse(kills[i].text.trim()) ?? 0,
                    });
                  }
                }
                if (players.isEmpty) return;
                await _lb.add({
                  'title': title.text.trim().isEmpty
                      ? 'Match'
                      : title.text.trim(),
                  'booyah': booyah,
                  'players': players,
                  'time': FieldValue.serverTimestamp(),
                });
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }
}
