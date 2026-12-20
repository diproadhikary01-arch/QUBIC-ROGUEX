import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:image_picker/image_picker.dart';
import 'leaderboard.dart' show adminStream;

const _blue = Color(0xFF1E90FF);
const _bg = Color(0xFF050A14);
const _card = Color(0xFF0A1220);
final _maps = FirebaseFirestore.instance.collection('maps');

enum Tool { move, pin, arrow, pencil, zone, text, erase }

class Mark {
  Tool type;
  Color color;
  List<Offset> pts;
  String text;
  Mark(this.type, this.color, this.pts, [this.text = '']);
}

class PlannerTab extends StatefulWidget {
  const PlannerTab({super.key});
  @override
  State<PlannerTab> createState() => _PlannerTabState();
}

class _PlannerTabState extends State<PlannerTab> {
  String? mapId;
  Tool tool = Tool.move;
  Color color = Colors.redAccent;
  final marks = <Mark>[];
  Mark? current;

  final colors = <Color>[
    Colors.redAccent,
    Colors.orange,
    Colors.amber,
    Colors.greenAccent,
    Colors.tealAccent,
    _blue,
    Colors.deepPurpleAccent,
    Colors.pinkAccent,
  ];

  Offset norm(Offset p, Size s) => Offset(
        (p.dx / s.width).clamp(0.0, 1.0).toDouble(),
        (p.dy / s.height).clamp(0.0, 1.0).toDouble(),
      );

  Future<void> addMap() async {
    final x = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1000,
        maxHeight: 1000,
        imageQuality: 70);
    if (x == null || !mounted) return;
    final bytes = await x.readAsBytes();
    if (!mounted) return;
    final name = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Map name'),
        content: TextField(
            controller: name,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'e.g. Nexterra')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(d, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(d, true),
              child: const Text('Publish')),
        ],
      ),
    );
    final n = name.text.trim();
    name.dispose();
    if (ok != true || n.isEmpty) return;
    if (bytes.length > 700000) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Image too large. Use a smaller map image.')));
      }
      return;
    }
    try {
      await _maps.add({
        'name': n,
        'img': base64Encode(bytes),
        'time': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Publish failed: $e')));
      }
    }
  }

  Future<void> addText(Offset p) async {
    final c = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Text'),
        content: TextField(controller: c, autofocus: true),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(d, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(d, true),
              child: const Text('Add')),
        ],
      ),
    );
    final t = c.text.trim();
    c.dispose();
    if (ok == true && t.isNotEmpty && mounted) {
      setState(() => marks.add(Mark(Tool.text, color, [p], t)));
    }
  }

  void eraseAt(Offset p) {
    for (int i = marks.length - 1; i >= 0; i--) {
      if (marks[i].pts.any((q) => (q - p).distance < 0.04)) {
        setState(() => marks.removeAt(i));
        return;
      }
    }
  }

  Widget toolBtn(Tool t, IconData icon, String label) {
    final sel = tool == t;
    return GestureDetector(
      onTap: () => setState(() => tool = t),
      child: Container(
        width: 74,
        margin: const EdgeInsets.only(right: 6),
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: sel ? _blue.withOpacity(0.25) : _card,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: sel ? _blue : Colors.white24),
        ),
        child: Column(children: [
          Icon(icon, color: sel ? _blue : Colors.white70),
          const SizedBox(height: 2),
          Text(label, style: const TextStyle(fontSize: 11)),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      body: StreamBuilder<bool>(
        stream: adminStream(),
        builder: (context, a) {
          final isAdmin = a.data == true;
          return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: _maps.orderBy('time').snapshots(),
            builder: (context, s) {
              if (s.hasError) {
                return Center(
                    child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text('Could not load maps.\n${s.error}',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white70)),
                ));
              }
              if (!s.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final docs = s.data!.docs;
              if (docs.isEmpty) {
                return Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Text('No map published yet',
                        style: TextStyle(color: Colors.white54)),
                    if (isAdmin) ...[
                      const SizedBox(height: 12),
                      FilledButton.icon(
                          icon: const Icon(Icons.add_photo_alternate),
                          label: const Text('Publish map'),
                          onPressed: addMap),
                    ],
                  ]),
                );
              }
              final sel = docs.firstWhere((d) => d.id == mapId,
                  orElse: () => docs.first);
              Uint8List? bytes;
              try {
                bytes = base64Decode((sel.data()['img'] ?? '').toString());
              } catch (_) {
                bytes = null;
              }
              return Column(children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
                  child: Row(children: [
                    const Icon(Icons.map, color: _blue),
                    const SizedBox(width: 8),
                    Expanded(
                      child: DropdownButton<String>(
                        isExpanded: true,
                        value: sel.id,
                        dropdownColor: _card,
                        underline: const SizedBox.shrink(),
                        items: docs
                            .map((d) => DropdownMenuItem(
                                value: d.id,
                                child: Text(
                                    (d.data()['name'] ?? 'Map').toString())))
                            .toList(),
                        onChanged: (v) => setState(() {
                          mapId = v;
                          marks.clear();
                        }),
                      ),
                    ),
                    if (isAdmin) ...[
                      IconButton(
                          tooltip: 'Add map',
                          icon: const Icon(Icons.add_photo_alternate),
                          onPressed: addMap),
                      IconButton(
                          tooltip: 'Delete map',
                          icon: const Icon(Icons.delete,
                              color: Colors.redAccent),
                          onPressed: () async {
                            await sel.reference.delete();
                            if (mounted) setState(() => mapId = null);
                          }),
                    ],
                    IconButton(
                        tooltip: 'Clear my drawing',
                        icon: const Icon(Icons.layers_clear),
                        onPressed: () => setState(marks.clear)),
                  ]),
                ),
                Expanded(
                  child: bytes == null
                      ? const Center(child: Text('Bad map image'))
                      : LayoutBuilder(builder: (context, box) {
                          final side = box.biggest.shortestSide;
                          final size = Size(side, side);
                          final img = bytes!;
                          return Center(
                            child: InteractiveViewer(
                              minScale: 1,
                              maxScale: 5,
                              panEnabled: tool == Tool.move,
                              scaleEnabled: tool == Tool.move,
                              child: SizedBox(
                                width: side,
                                height: side,
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTapUp: (d) {
                                    final p = norm(d.localPosition, size);
                                    if (tool == Tool.pin) {
                                      setState(() => marks
                                          .add(Mark(Tool.pin, color, [p])));
                                    } else if (tool == Tool.text) {
                                      addText(p);
                                    } else if (tool == Tool.erase) {
                                      eraseAt(p);
                                    }
                                  },
                                  onPanStart: (d) {
                                    if (tool == Tool.move ||
                                        tool == Tool.pin ||
                                        tool == Tool.text ||
                                        tool == Tool.erase) {
                                      return;
                                    }
                                    final p = norm(d.localPosition, size);
                                    setState(() =>
                                        current = Mark(tool, color, [p, p]));
                                  },
                                  onPanUpdate: (d) {
                                    final m = current;
                                    if (m == null) return;
                                    final p = norm(d.localPosition, size);
                                    setState(() {
                                      if (m.type == Tool.pencil) {
                                        m.pts.add(p);
                                      } else {
                                        m.pts[1] = p;
                                      }
                                    });
                                  },
                                  onPanEnd: (_) {
                                    final m = current;
                                    if (m != null) {
                                      setState(() {
                                        marks.add(m);
                                        current = null;
                                      });
                                    }
                                  },
                                  child: Stack(children: [
                                    Positioned.fill(
                                        child: Image.memory(img,
                                            fit: BoxFit.contain)),
                                    Positioned.fill(
                                      child: CustomPaint(
                                        painter: _Painter([
                                          ...marks,
                                          if (current != null) current!
                                        ]),
                                      ),
                                    ),
                                  ]),
                                ),
                              ),
                            ),
                          );
                        }),
                ),
                SizedBox(
                  height: 44,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    children: colors
                        .map((c) => GestureDetector(
                              onTap: () => setState(() => color = c),
                              child: Container(
                                width: 32,
                                height: 32,
                                margin: const EdgeInsets.all(6),
                                decoration: BoxDecoration(
                                  color: c,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                      color: color == c
                                          ? Colors.white
                                          : Colors.transparent,
                                      width: 2.5),
                                ),
                              ),
                            ))
                        .toList(),
                  ),
                ),
                SizedBox(
                  height: 70,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
                    children: [
                      toolBtn(Tool.move, Icons.pan_tool, 'Move'),
                      toolBtn(Tool.pin, Icons.place, 'Position'),
                      toolBtn(Tool.arrow, Icons.arrow_right_alt, 'Rotation'),
                      toolBtn(Tool.pencil, Icons.edit, 'Pencil'),
                      toolBtn(
                          Tool.zone, Icons.radio_button_unchecked, 'Zone'),
                      toolBtn(Tool.text, Icons.text_fields, 'Text'),
                      toolBtn(Tool.erase, Icons.cleaning_services, 'Eraser'),
                      GestureDetector(
                        onTap: () => setState(() {
                          if (marks.isNotEmpty) marks.removeLast();
                        }),
                        child: Container(
                          width: 74,
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          decoration: BoxDecoration(
                            color: _card,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: Colors.white24),
                          ),
                          child: const Column(children: [
                            Icon(Icons.undo, color: Colors.white70),
                            SizedBox(height: 2),
                            Text('Undo', style: TextStyle(fontSize: 11)),
                          ]),
                        ),
                      ),
                    ],
                  ),
                ),
              ]);
            },
          );
        },
      ),
    );
  }
}

class _Painter extends CustomPainter {
  final List<Mark> marks;
  _Painter(this.marks);

  @override
  void paint(Canvas canvas, Size s) {
    Offset o(Offset p) => Offset(p.dx * s.width, p.dy * s.height);
    for (final m in marks) {
      final paint = Paint()
        ..color = m.color
        ..strokeWidth = 3
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      switch (m.type) {
        case Tool.pencil:
          final path = Path()..moveTo(o(m.pts.first).dx, o(m.pts.first).dy);
          for (final p in m.pts.skip(1)) {
            path.lineTo(o(p).dx, o(p).dy);
          }
          canvas.drawPath(path, paint);
          break;
        case Tool.arrow:
          final a = o(m.pts.first), b = o(m.pts.last);
          canvas.drawLine(a, b, paint);
          final d = b - a;
          if (d.distance > 8) {
            final ang = d.direction;
            for (final side in [2.6, -2.6]) {
              canvas.drawLine(b, b + Offset.fromDirection(ang + side, 14), paint);
            }
          }
          break;
        case Tool.zone:
          final c = o(m.pts.first);
          final r = (o(m.pts.last) - c).distance;
          canvas.drawCircle(c, r, Paint()..color = m.color.withOpacity(0.18));
          canvas.drawCircle(c, r, paint);
          break;
        case Tool.pin:
          final c = o(m.pts.first);
          canvas.drawCircle(c, 9, Paint()..color = m.color);
          canvas.drawCircle(
              c,
              9,
              Paint()
                ..color = Colors.white
                ..style = PaintingStyle.stroke
                ..strokeWidth = 2);
          break;
        case Tool.text:
          final tp = TextPainter(
            text: TextSpan(
                text: m.text,
                style: TextStyle(
                    color: m.color,
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                    shadows: const [Shadow(color: Colors.black, blurRadius: 3)])),
            textDirection: TextDirection.ltr,
          )..layout();
          tp.paint(canvas, o(m.pts.first));
          break;
        default:
          break;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _Painter old) => true;
}
