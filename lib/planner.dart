import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:image_picker/image_picker.dart';
import 'element_images.dart';
import 'leaderboard.dart' show adminStream;

const _blue = Color(0xFF4C8DD9);
const _bg = Color(0xFF050A14);
const _card = Color(0xFF0A1220);

enum Tool {
  move,
  pin,
  numbers,
  pencil,
  arrow,
  rotation,
  playerRot,
  teamRot,
  plane,
  zone,
  shape,
  angle,
  text,
  erase,
  sticker, // used only by Elements, not shown in the toolbar
}

class Mark {
  Tool type;
  Color color;
  List<Offset> pts;
  String text;
  String kind; // sticker: player / call / img
  ui.Image? img;
  Mark(this.type, this.color, this.pts, [this.text = '', this.kind = '']);

  bool get single =>
      type == Tool.pin ||
      type == Tool.text ||
      type == Tool.numbers ||
      type == Tool.sticker;
}

// ================= ELEMENTS DATA =================

class _El {
  final String label;
  final String kind;
  final Color color;
  final String asset;
  const _El(this.label, this.kind, this.color, [this.asset = '']);
}

const _players = <_El>[
  _El('IGL', 'player', Color(0xFF00D4A0)),
  _El('R1', 'player', Color(0xFFFF4D5E)),
  _El('R2', 'player', Color(0xFFFFA726)),
  _El('SNP', 'player', Color(0xFF42A5FF)),
  _El('BMB', 'player', Color(0xFFFFD54F)),
];

const _calls = <_El>[
  _El('Drop', 'call', Color(0xFFFF4D5E)),
  _El('Rotate', 'call', Color(0xFF42A5FF)),
  _El('Hold', 'call', Color(0xFFB388FF)),
  _El('Alert', 'call', Color(0xFFFFA726)),
];

// Characters and items. The color is the tile border. The last value is the
// key of the picture in element_images.dart.
const _assetEls = <_El>[
  _El('Oscar', 'item', Color(0xFF2F5BE0), 'oscar'),
  _El('Skyler', 'item', Color(0xFF2F5BE0), 'skyler'),
  _El('Elvaro', 'item', Color(0xFF2F5BE0), 'elvaro'),
  _El('Vector', 'item', Color(0xFF2F5BE0), 'vector'),
  _El('Morse', 'item', Color(0xFF2F5BE0), 'morse'),
  _El('Kassie', 'item', Color(0xFF2F5BE0), 'kassie'),
  _El('Launchpad', 'item', Color(0xFF8BC34A), 'launchpad'),
  _El('Big Launchpad', 'item', Color(0xFF8BC34A),
      'big_launchpad'),
  _El('Pickup', 'item', Color(0xFF3DA5D9), 'pickup'),
  _El('Enemy', 'item', Color(0xFFE0455A), 'enemy'),
  _El('Arsenal', 'item', Color(0xFFE59A1F), 'arsenal'),
  _El('Waggor M.', 'item', Color(0xFFE6B422), 'waggor'),
  _El('Vending Machine', 'item', Color(0xFF9B59D0),
      'vending'),
];

class _My {
  final String name;
  final Uint8List bytes;
  final ui.Image image;
  _My(this.name, this.bytes, this.image);
}

class PlannerTab extends StatelessWidget {
  const PlannerTab({super.key});

  @override
  Widget build(BuildContext context) {
    return const Material(
      color: _bg,
      child: _PlannerBody(),
    );
  }
}

class _PlannerBody extends StatefulWidget {
  const _PlannerBody();
  @override
  State<_PlannerBody> createState() => _PlannerBodyState();
}

class _PlannerBodyState extends State<_PlannerBody> {
  CollectionReference<Map<String, dynamic>> get _maps =>
      FirebaseFirestore.instance.collection('maps');

  // Made once: drawing redraws the page many times a second
  late final Stream<bool> _adminLive = adminStream();
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _mapsLive =
      _maps.snapshots();

  String? mapId;
  Tool tool = Tool.move;
  Color color = Colors.redAccent;
  final List<Mark> marks = [];
  Mark? current; // shape being drawn by dragging
  Mark? draft; // path being built by tapping points (Rotation etc.)
  int? dragIdx; // mark being dragged with the Move tool
  Offset dragPrev = Offset.zero;
  int? selIdx; // selected element: the color row recolors it
  final List<_My> myElements = [];

  // zoom and pan of the map view
  double zoom = 1;
  Offset pan = Offset.zero;
  double scaleStartZoom = 1;
  bool multiTouch = false;
  int lastPointers = 0;
  Offset lastFocal = Offset.zero;
  final GlobalKey viewKey = GlobalKey();
  String? _bytesKey;
  Uint8List? _bytes;

  // screen position -> position inside the map square (works while zoomed)
  Offset _toContent(Offset global, double side) {
    final rb = viewKey.currentContext?.findRenderObject() as RenderBox?;
    if (rb == null) return Offset(side / 2, side / 2);
    final v = rb.globalToLocal(global);
    final cv = rb.size.center(Offset.zero);
    return (v - cv - pan) / zoom + Offset(side / 2, side / 2);
  }

  static const _dragTools = {
    Tool.pencil,
    Tool.arrow,
    Tool.plane,
    Tool.zone,
    Tool.shape,
    Tool.angle,
  };
  static const _pathTools = {Tool.rotation, Tool.playerRot, Tool.teamRot};

  final List<Color> colors = [
    Colors.redAccent,
    Colors.orange,
    Colors.amber,
    Colors.greenAccent,
    Colors.tealAccent,
    _blue,
    Colors.deepPurpleAccent,
    Colors.pinkAccent,
    Colors.white,
    Colors.black,
  ];

  Offset norm(Offset p, double side) => Offset(
        (p.dx / side).clamp(0.0, 1.0).toDouble(),
        (p.dy / side).clamp(0.0, 1.0).toDouble(),
      );

  void snack(String t) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(t)));
  }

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
            decoration: InputDecoration(
                hintText: 'Enter map name',
                prefixIcon: const Icon(Icons.map),
                filled: true,
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide.none))),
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
      snack('Image too large. Use a smaller map image.');
      return;
    }
    try {
      await _maps.add({
        'name': n,
        'img': base64Encode(bytes),
        'time': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      snack('Publish failed: $e');
    }
  }

  Future<void> deleteMap(String id, String name) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text('Delete $name?'),
        content: const Text('The map will be removed for everyone.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(d, false),
              child: const Text('Cancel')),
          FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
              onPressed: () => Navigator.pop(d, true),
              child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _maps.doc(id).delete();
      if (mounted) {
        setState(() {
          mapId = null;
          marks.clear();
          draft = null;
          selIdx = null;
        });
      }
    } catch (e) {
      snack('Delete failed: $e');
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
      setState(() {
        marks.add(Mark(Tool.text, color, [p], t));
        tool = Tool.move;
        draft = null;
        selIdx = marks.length - 1;
      });
    }
  }

  // ================= ERASE / HIT TEST =================

  double _segDist(Offset p, Offset a, Offset b) {
    final ab = b - a;
    final l2 = ab.dx * ab.dx + ab.dy * ab.dy;
    if (l2 == 0) return (p - a).distance;
    double t = ((p - a).dx * ab.dx + (p - a).dy * ab.dy) / l2;
    t = t.clamp(0.0, 1.0).toDouble();
    return (p - (a + ab * t)).distance;
  }

  bool _hit(Mark m, Offset p, double r) {
    if (m.type == Tool.zone && m.pts.length >= 2) {
      final radius = (m.pts.last - m.pts.first).distance;
      final d = (p - m.pts.first).distance;
      if ((d - radius).abs() < 0.04) return true;
    }
    if (m.pts.any((q) => (q - p).distance < r)) return true;
    if (!m.single && m.type != Tool.zone) {
      for (int i = 0; i + 1 < m.pts.length; i++) {
        if (_segDist(p, m.pts[i], m.pts[i + 1]) < r) return true;
      }
    }
    return false;
  }

  void eraseAt(Offset p) {
    for (int i = marks.length - 1; i >= 0; i--) {
      if (_hit(marks[i], p, 0.04)) {
        setState(() {
          marks.removeAt(i);
          selIdx = null;
        });
        return;
      }
    }
  }

  int? _findDraggable(Offset p) {
    for (int i = marks.length - 1; i >= 0; i--) {
      final m = marks[i];
      if (m.single) {
        if ((m.pts.first - p).distance < 0.05) return i;
      } else if (_hit(m, p, 0.04)) {
        return i;
      }
    }
    return null;
  }

  // moves all points together, without letting the shape leave the map
  void _moveMark(Mark m, Offset dv) {
    final xs = m.pts.map((q) => q.dx);
    final ys = m.pts.map((q) => q.dy);
    final d = Offset(
      dv.dx.clamp(-xs.reduce(math.min), 1.0 - xs.reduce(math.max)).toDouble(),
      dv.dy.clamp(-ys.reduce(math.min), 1.0 - ys.reduce(math.max)).toDouble(),
    );
    m.pts = m.pts.map((q) => q + d).toList();
  }

  // ================= ELEMENTS =================

  void addSticker(String kind, String label, Color c, {ui.Image? img}) {
    final k = marks.where((m) => m.type == Tool.sticker).length % 6;
    final m = Mark(
        Tool.sticker, c, [Offset(0.5 + k * 0.03, 0.5 + k * 0.03)], label, kind);
    m.img = img;
    setState(() {
      marks.add(m);
      selIdx = marks.length - 1;
      tool = Tool.move;
      draft = null;
    });
  }

  Future<void> addAssetSticker(_El e) async {
    try {
      final b64 = kElementImages[e.asset];
      if (b64 == null) throw Exception('no image');
      final img = await _cutOut(e.asset!);
      addSticker(e.kind, e.label, e.color, img: img);
    } catch (_) {
      addSticker(e.kind, e.label, e.color);
    }
  }

  Widget itemTile(_El e, {double size = 60}) {
    final t = e.label.length > 2 ? e.label.substring(0, 2) : e.label;
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: kElementImages.containsKey(e.asset) ? null : _bg,
        borderRadius: BorderRadius.circular(14),
        border: kElementImages.containsKey(e.asset)
            ? null
            : Border.all(color: e.color, width: 2.5),
      ),
      child: kElementImages.containsKey(e.asset)
          ? FutureBuilder<ui.Image>(
              future: _cutOut(e.asset!),
              builder: (_, s) => RawImage(image: s.data, fit: BoxFit.cover))
          : Text(t,
              style: TextStyle(
                  color: e.color,
                  fontWeight: FontWeight.bold,
                  fontSize: 20)),
    );
  }

  Future<void> uploadElement(void Function() refresh) async {
    final x = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 256,
        maxHeight: 256,
        imageQuality: 85);
    if (x == null) return;
    try {
      final bytes = await x.readAsBytes();
      final img = await decodeImageFromList(bytes);
      myElements.add(_My('My element ${myElements.length + 1}', bytes, img));
      refresh();
    } catch (e) {
      snack('Upload failed: $e');
    }
  }

  void openElements() {
    String q = '';
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: _card,
      builder: (sheetCtx) {
        return StatefulBuilder(builder: (ctx, setS) {
          bool show(String s) =>
              q.isEmpty || s.toLowerCase().contains(q.toLowerCase());

          Widget head(String t) => Padding(
                padding: const EdgeInsets.fromLTRB(0, 16, 0, 10),
                child: Text(t,
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.bold)),
              );

          final ps = _players.where((e) => show(e.label) || show('players'));
          final cs = _calls.where((e) => show(e.label) || show('calls'));
          final as_ = _assetEls.where((e) => show(e.label));
          final my = myElements.where((e) => show(e.name) || q.isEmpty);

          return SafeArea(
            child: Padding(
              padding: EdgeInsets.only(
                  bottom: MediaQuery.of(ctx).viewInsets.bottom),
              child: SizedBox(
                height: MediaQuery.of(ctx).size.height * 0.62,
                child: ListView(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  children: [
                    const SizedBox(height: 12),
                    Row(children: [
                      const Expanded(
                        child: Text('Elements',
                            style: TextStyle(
                                fontSize: 24, fontWeight: FontWeight.w800)),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () => Navigator.pop(sheetCtx),
                      ),
                    ]),
                    const SizedBox(height: 8),
                    TextField(
                      onChanged: (v) => setS(() => q = v.trim()),
                      decoration: InputDecoration(
                        prefixIcon: const Icon(Icons.search),
                        hintText: 'Search: IGL, drop, team…',
                        filled: true,
                        fillColor: _bg,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                    ),
                    head('My elements'),
                    Wrap(spacing: 14, runSpacing: 10, children: [
                      GestureDetector(
                        onTap: () => uploadElement(() {
                          if (ctx.mounted) setS(() {});
                        }),
                        child: Column(children: [
                          Container(
                            width: 60,
                            height: 60,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: Colors.amber),
                            ),
                            child: const Icon(Icons.cloud_upload_outlined,
                                color: Colors.amber),
                          ),
                          const SizedBox(height: 4),
                          const Text('Upload',
                              style: TextStyle(
                                  color: Colors.amber, fontSize: 12)),
                        ]),
                      ),
                      ...my.map((e) => GestureDetector(
                            onTap: () {
                              Navigator.pop(sheetCtx);
                              addSticker('img', e.name, Colors.white,
                                  img: e.image);
                            },
                            onLongPress: () {
                              myElements.remove(e);
                              setS(() {});
                            },
                            child: Column(children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(14),
                                child: Image.memory(e.bytes,
                                    width: 60, height: 60, fit: BoxFit.cover),
                              ),
                              const SizedBox(height: 4),
                              SizedBox(
                                width: 64,
                                child: Text(e.name,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(fontSize: 12)),
                              ),
                            ]),
                          )),
                    ]),
                    const Padding(
                      padding: EdgeInsets.only(top: 6),
                      child: Text(
                          'Tap upload to add your own · long-press to delete',
                          style:
                              TextStyle(color: Colors.white54, fontSize: 12)),
                    ),
                    if (ps.isNotEmpty) head('Players'),
                    Wrap(
                      spacing: 16,
                      runSpacing: 10,
                      children: ps
                          .map((e) => GestureDetector(
                                onTap: () {
                                  Navigator.pop(sheetCtx);
                                  addSticker('player', e.label, e.color);
                                },
                                child: Column(children: [
                                  Container(
                                    width: 56,
                                    height: 56,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: e.color,
                                      border: Border.all(
                                          color: Colors.black, width: 2),
                                    ),
                                    child: Text(e.label,
                                        style: const TextStyle(
                                            color: Colors.black,
                                            fontWeight: FontWeight.bold)),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(e.label,
                                      style: const TextStyle(fontSize: 12)),
                                ]),
                              ))
                          .toList(),
                    ),
                    if (cs.isNotEmpty || show('number')) head('Calls'),
                    Wrap(spacing: 10, runSpacing: 10, children: [
                      ...cs.map((e) => ActionChip(
                            backgroundColor: const Color(0xFF131C2E),
                            avatar: CircleAvatar(
                                radius: 6, backgroundColor: e.color),
                            label: Text(e.label),
                            onPressed: () {
                              Navigator.pop(sheetCtx);
                              addSticker('call', e.label, e.color);
                            },
                          )),
                      if (show('number'))
                        ActionChip(
                          backgroundColor: const Color(0xFF131C2E),
                          avatar: const Icon(Icons.format_list_numbered,
                              size: 18, color: Colors.amber),
                          label: const Text('Number 1 2 3'),
                          onPressed: () {
                            Navigator.pop(sheetCtx);
                            setState(() {
                              tool = Tool.numbers;
                              draft = null;
                            });
                          },
                        ),
                    ]),
                    if (as_.isNotEmpty) head('Characters and items'),
                    Wrap(
                      spacing: 14,
                      runSpacing: 10,
                      children: as_
                          .map((e) => GestureDetector(
                                onTap: () {
                                  Navigator.pop(sheetCtx);
                                  addAssetSticker(e);
                                },
                                child: Column(children: [
                                  itemTile(e),
                                  const SizedBox(height: 4),
                                  SizedBox(
                                    width: 68,
                                    child: Text(e.label,
                                        overflow: TextOverflow.ellipsis,
                                        textAlign: TextAlign.center,
                                        style: const TextStyle(fontSize: 12)),
                                  ),
                                ]),
                              ))
                          .toList(),
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 18),
                      child: Text(
                          'Tap to add it to the middle of the map, then use Move to drag it into place.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.white54)),
                    ),
                  ],
                ),
              ),
            ),
          );
        });
      },
    );
  }

  // ================= TOOLBAR =================

  Widget toolBtn(Tool t, IconData icon, String label) {
    final sel = tool == t;
    return GestureDetector(
      onTap: () {
        if (t == Tool.text) {
          addText(const Offset(0.5, 0.5));
          return;
        }
        setState(() {
          tool = t;
          draft = null;
          if (t != Tool.move) selIdx = null;
        });
      },
      child: Container(
        width: 74,
        margin: const EdgeInsets.only(right: 6),
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: sel ? _blue.withOpacity(0.25) : _card,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: sel ? _blue : Colors.white24),
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, color: sel ? _blue : Colors.white70),
          const SizedBox(height: 2),
          Text(label, style: const TextStyle(fontSize: 11)),
        ]),
      ),
    );
  }

  Widget actionBtn(IconData icon, String label, VoidCallback onTap,
      {Color? iconColor}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 74,
        margin: const EdgeInsets.only(right: 6),
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: _card,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: iconColor ?? Colors.white24),
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, color: iconColor ?? Colors.white70),
          const SizedBox(height: 2),
          Text(label, style: const TextStyle(fontSize: 11)),
        ]),
      ),
    );
  }

  void undo() {
    setState(() {
      selIdx = null;
      final d = draft;
      if (d != null) {
        if (d.pts.isNotEmpty) d.pts.removeLast();
        if (d.pts.isEmpty) draft = null;
        return;
      }
      if (marks.isNotEmpty) marks.removeLast();
    });
  }

  void finishDraft() {
    setState(() {
      final d = draft;
      if (d != null && d.pts.length >= 2) marks.add(d);
      draft = null;
    });
  }

  // ================= CANVAS =================

  Offset _clampPan(Offset o, double side) {
    final lim = side * (zoom - 1) / 2;
    return Offset(
      o.dx.clamp(-lim, lim).toDouble(),
      o.dy.clamp(-lim, lim).toDouble(),
    );
  }

  void _setZoom(double z, double side) {
    setState(() {
      zoom = z.clamp(1.0, 5.0).toDouble();
      pan = _clampPan(pan, side);
    });
  }

  Widget zoomBtn(IconData icon, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 40,
        height: 40,
        alignment: Alignment.center,
        child: Icon(icon, color: Colors.white70),
      ),
    );
  }

  Widget canvas(Uint8List img) {
    return LayoutBuilder(builder: (context, box) {
      double side = box.maxWidth;
      if (box.maxHeight.isFinite && box.maxHeight < side) {
        side = box.maxHeight;
      }
      if (!side.isFinite || side < 100) side = 300;

      final map = SizedBox(
        width: side,
        height: side,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) {
            final p = norm(d.localPosition, side);
            if (tool == Tool.move) {
              setState(() => selIdx = _findDraggable(p));
            } else if (tool == Tool.pin) {
              setState(() => marks.add(Mark(Tool.pin, color, [p])));
            } else if (tool == Tool.numbers) {
              final n = marks.where((m) => m.type == Tool.numbers).length + 1;
              setState(() => marks.add(Mark(Tool.numbers, color, [p], '$n')));
            } else if (tool == Tool.text) {
              addText(p);
            } else if (tool == Tool.erase) {
              eraseAt(p);
            } else if (_pathTools.contains(tool)) {
              setState(() {
                draft ??= Mark(tool, color, []);
                draft!.pts.add(p);
              });
            }
          },
          onScaleStart: (d) {
            scaleStartZoom = zoom;
            lastPointers = d.pointerCount;
            lastFocal = d.focalPoint;
            multiTouch = d.pointerCount >= 2;
            if (multiTouch) return;
            final p = norm(_toContent(d.focalPoint, side), side);
            if (_dragTools.contains(tool)) {
              setState(() => current = Mark(tool, color, [p, p]));
            } else if (tool == Tool.move) {
              dragIdx = _findDraggable(p);
              dragPrev = p;
              setState(() => selIdx = dragIdx);
            } else if (tool == Tool.erase) {
              eraseAt(p);
            }
          },
          onScaleUpdate: (d) {
            final delta = lastPointers == d.pointerCount
                ? d.focalPoint - lastFocal
                : Offset.zero;
            final oldFocal = lastFocal;
            lastFocal = d.focalPoint;
            if (lastPointers != d.pointerCount) {
              lastPointers = d.pointerCount;
              scaleStartZoom = zoom;
              if (d.pointerCount >= 2) multiTouch = true;
              return;
            }

            // two fingers: pinch zoom around the fingers, in any tool
            if (d.pointerCount >= 2) {
              multiTouch = true;
              current = null;
              dragIdx = null;
              final z1 = zoom;
              final z2 =
                  (scaleStartZoom * d.scale).clamp(1.0, 5.0).toDouble();
              final l = _toContent(oldFocal, side);
              final cm = Offset(side / 2, side / 2);
              setState(() {
                zoom = z2;
                pan = _clampPan(pan + delta - (l - cm) * (z2 - z1), side);
              });
              return;
            }
            if (multiTouch) return;

            final p = norm(_toContent(d.focalPoint, side), side);
            if (tool == Tool.erase) {
              eraseAt(p);
              return;
            }
            if (tool == Tool.move) {
              final di = dragIdx;
              if (di != null && di < marks.length) {
                final dv = p - dragPrev;
                dragPrev = p;
                setState(() => _moveMark(marks[di], dv));
              } else {
                setState(() {
                  pan = _clampPan(pan + delta, side);
                });
              }
              return;
            }
            final m = current;
            if (m == null) return;
            setState(() {
              if (m.type == Tool.pencil) {
                m.pts.add(p);
              } else {
                m.pts[1] = p;
              }
            });
          },
          onScaleEnd: (_) {
            dragIdx = null;
            multiTouch = false;
            final m = current;
            if (m != null) {
              setState(() {
                marks.add(m);
                current = null;
              });
            }
          },
          child: Stack(fit: StackFit.expand, children: [
            Image.memory(img,
                fit: BoxFit.contain,
                gaplessPlayback: true,
                errorBuilder: (_, __, ___) => const Center(
                    child: Text('Map image could not be shown'))),
            CustomPaint(
              painter: _Painter(
                [
                  ...marks,
                  if (current != null) current!,
                  if (draft != null) draft!,
                ],
                selIdx != null && selIdx! < marks.length
                    ? marks[selIdx!]
                    : null,
              ),
            ),
          ]),
        ),
      );

      return Stack(children: [
        Positioned.fill(
          child: ClipRect(
            key: viewKey,
            child: Center(
              child: Transform(
                alignment: Alignment.center,
                transform: Matrix4.translationValues(pan.dx, pan.dy, 0)
                  ..scale(zoom),
                child: map,
              ),
            ),
          ),
        ),
        Positioned(
          right: 8,
          top: 8,
          child: Container(
            decoration: BoxDecoration(
              color: Colors.black54,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.white12),
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              zoomBtn(Icons.add, () => _setZoom(zoom + 0.5, side)),
              GestureDetector(
                onTap: () {
                  setState(() {
                    zoom = 1;
                    pan = Offset.zero;
                  });
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Text('${(zoom * 100).round()}%',
                      style: const TextStyle(
                          color: Colors.amber,
                          fontWeight: FontWeight.bold,
                          fontSize: 12)),
                ),
              ),
              zoomBtn(Icons.remove, () => _setZoom(zoom - 0.5, side)),
            ]),
          ),
        ),
      ]);
    });
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<bool>(
      stream: _adminLive,
      builder: (context, a) {
        final isAdmin = a.data == true;
        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _mapsLive,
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

            final List<Map<String, dynamic>> items = [];
            for (final d in s.data!.docs) {
              final m = Map<String, dynamic>.from(d.data());
              m['__id'] = d.id;
              items.add(m);
            }
            items.sort((x, y) {
              final at = x['time'];
              final bt = y['time'];
              if (at is Timestamp && bt is Timestamp) {
                return at.compareTo(bt);
              }
              return 0;
            });

            if (items.isEmpty) {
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

            Map<String, dynamic> sel = items.first;
            for (final it in items) {
              if (it['__id'] == mapId) {
                sel = it;
                break;
              }
            }
            final selId = sel['__id'].toString();

            // decode once per map; decoding on every rebuild made the
            // image reload and flash black while drawing
            final imgStr = (sel['img'] ?? '').toString();
            final cacheKey = '$selId:${imgStr.length}';
            if (cacheKey != _bytesKey) {
              _bytesKey = cacheKey;
              try {
                _bytes = base64Decode(imgStr);
              } catch (_) {
                _bytes = null;
              }
            }
            final Uint8List? bytes = _bytes;

            return Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
                child: Row(children: [
                  const Icon(Icons.map, color: _blue),
                  const SizedBox(width: 8),
                  Expanded(
                    child: DropdownButton<String>(
                      isExpanded: true,
                      value: selId,
                      dropdownColor: _card,
                      underline: const SizedBox.shrink(),
                      items: items
                          .map((it) => DropdownMenuItem<String>(
                              value: it['__id'].toString(),
                              child: Text((it['name'] ?? 'Map').toString())))
                          .toList(),
                      onChanged: (v) => setState(() {
                        mapId = v;
                        marks.clear();
                        draft = null;
                        selIdx = null;
                        zoom = 1;
                        pan = Offset.zero;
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
                        onPressed: () => deleteMap(
                            selId, (sel['name'] ?? 'Map').toString())),
                  ],
                  IconButton(
                      tooltip: 'Clear my drawing',
                      icon: const Icon(Icons.layers_clear),
                      onPressed: () => setState(() {
                            marks.clear();
                            draft = null;
                            selIdx = null;
                          })),
                ]),
              ),
              Expanded(
                child: bytes == null
                    ? const Center(child: Text('Bad map image'))
                    : canvas(bytes),
              ),
              if (draft != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(children: [
                    Expanded(
                      child: Text(
                          'Tap points on the map (${draft!.pts.length}), then Done',
                          style: const TextStyle(color: Colors.white70)),
                    ),
                    TextButton(
                        onPressed: () => setState(() => draft = null),
                        child: const Text('Cancel')),
                    FilledButton(
                        onPressed:
                            draft!.pts.length >= 2 ? finishDraft : null,
                        child: const Text('Done')),
                  ]),
                ),
              SizedBox(
                height: 44,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  children: colors
                      .map((c) => GestureDetector(
                            onTap: () => setState(() {
                              color = c;
                              final si = selIdx;
                              if (si != null && si < marks.length) {
                                marks[si].color = c;
                              }
                            }),
                            child: Container(
                              width: 32,
                              height: 32,
                              margin: const EdgeInsets.all(6),
                              decoration: BoxDecoration(
                                color: c,
                                shape: BoxShape.circle,
                                border: Border.all(
                                    color: color == c
                                        ? (c == Colors.white
                                            ? _blue
                                            : Colors.white)
                                        : Colors.white24,
                                    width: 2.5),
                              ),
                            ),
                          ))
                      .toList(),
                ),
              ),
              SizedBox(
                height: 74,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
                  children: [
                    actionBtn(Icons.widgets, 'Elements', openElements,
                        iconColor: Colors.amber),
                    toolBtn(Tool.move, Icons.pan_tool, 'Move'),
                    toolBtn(Tool.pin, Icons.place, 'Position'),
                    toolBtn(Tool.numbers, Icons.format_list_numbered,
                        'Numbers'),
                    toolBtn(Tool.pencil, Icons.edit, 'Pen'),
                    toolBtn(Tool.arrow, Icons.arrow_right_alt, 'Arrow'),
                    toolBtn(Tool.rotation, Icons.moving, 'Rotation'),
                    toolBtn(Tool.playerRot, Icons.directions_walk, 'Player'),
                    toolBtn(Tool.teamRot, Icons.shield_outlined, 'Team'),
                    toolBtn(Tool.plane, Icons.flight, 'Plane'),
                    toolBtn(
                        Tool.zone, Icons.radio_button_unchecked, 'Circle'),
                    toolBtn(Tool.shape, Icons.crop_square, 'Shape'),
                    toolBtn(Tool.angle, Icons.architecture, 'Angle'),
                    toolBtn(Tool.text, Icons.text_fields, 'Text'),
                    toolBtn(Tool.erase, Icons.cleaning_services, 'Eraser'),
                    actionBtn(Icons.undo, 'Undo', undo),
                  ],
                ),
              ),
            ]);
          },
        );
      },
    );
  }
}

// ================= PAINTER =================

class _Painter extends CustomPainter {
  final List<Mark> marks;
  final Mark? selected;
  _Painter(this.marks, [this.selected]);

  Color _on(Color c) =>
      c.computeLuminance() > 0.5 ? Colors.black : Colors.white;

  void _dashed(Canvas c, Path p, Paint paint,
      {double dash = 9, double gap = 6}) {
    for (final m in p.computeMetrics()) {
      double d = 0;
      while (d < m.length) {
        c.drawPath(m.extractPath(d, math.min(d + dash, m.length)), paint);
        d += dash + gap;
      }
    }
  }

  void _head(Canvas c, Offset a, Offset b, Paint paint, [double len = 14]) {
    final d = b - a;
    if (d.distance < 8) return;
    final ang = d.direction;
    for (final side in [2.6, -2.6]) {
      c.drawLine(b, b + Offset.fromDirection(ang + side, len), paint);
    }
  }

  TextPainter _tp(String t, Color col, double fs) => TextPainter(
        text: TextSpan(
            text: t,
            style: TextStyle(
                color: col, fontWeight: FontWeight.bold, fontSize: fs)),
        textDirection: TextDirection.ltr,
      )..layout();

  void _label(Canvas c, String t, Offset ctr, Color col, double fs) {
    final tp = _tp(t, col, fs);
    tp.paint(c, ctr - Offset(tp.width / 2, tp.height / 2));
  }

  @override
  void paint(Canvas canvas, Size s) {
    Offset o(Offset p) => Offset(p.dx * s.width, p.dy * s.height);
    for (final m in marks) {
      if (m.pts.isEmpty) continue;
      final paint = Paint()
        ..color = m.color
        ..strokeWidth = 3
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      final fill = Paint()..color = m.color;
      final white = Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2;

      Path poly() {
        final path = Path()..moveTo(o(m.pts.first).dx, o(m.pts.first).dy);
        for (final p in m.pts.skip(1)) {
          path.lineTo(o(p).dx, o(p).dy);
        }
        return path;
      }

      switch (m.type) {
        case Tool.pencil:
          canvas.drawPath(poly(), paint);
          break;
        case Tool.arrow:
          final a = o(m.pts.first), b = o(m.pts.last);
          canvas.drawLine(a, b, paint);
          _head(canvas, a, b, paint);
          break;
        case Tool.rotation:
          canvas.drawPath(poly(), paint);
          canvas.drawCircle(o(m.pts.first), 5, fill);
          if (m.pts.length >= 2) {
            _head(canvas, o(m.pts[m.pts.length - 2]), o(m.pts.last), paint);
          }
          break;
        case Tool.playerRot:
          _dashed(canvas, poly(), paint);
          for (final p in m.pts) {
            canvas.drawCircle(o(p), 5, fill);
          }
          if (m.pts.length >= 2) {
            _head(canvas, o(m.pts[m.pts.length - 2]), o(m.pts.last), paint);
          }
          break;
        case Tool.teamRot:
          final thick = Paint()
            ..color = m.color.withOpacity(0.85)
            ..strokeWidth = 7
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round;
          canvas.drawPath(poly(), thick);
          for (final p in m.pts) {
            final r = Rect.fromCenter(center: o(p), width: 14, height: 14);
            canvas.drawRect(r, fill);
            canvas.drawRect(r, white);
          }
          if (m.pts.length >= 2) {
            _head(canvas, o(m.pts[m.pts.length - 2]), o(m.pts.last), thick,
                18);
          }
          break;
        case Tool.plane:
          final a = o(m.pts.first), b = o(m.pts.last);
          final thin = Paint()
            ..color = m.color.withOpacity(0.75)
            ..strokeWidth = 3.5
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round;
          _dashed(canvas, Path()..moveTo(a.dx, a.dy)..lineTo(b.dx, b.dy),
              thin);
          if ((b - a).distance > 8) {
            final ic = Icons.flight;
            final tp = TextPainter(
              text: TextSpan(
                text: String.fromCharCode(ic.codePoint),
                style: TextStyle(
                  fontFamily: ic.fontFamily,
                  package: ic.fontPackage,
                  fontSize: 30,
                  color: m.color.withOpacity(0.8),
                ),
              ),
              textDirection: TextDirection.ltr,
            )..layout();
            canvas.save();
            canvas.translate(b.dx, b.dy);
            canvas.rotate((b - a).direction + math.pi / 2);
            tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
            canvas.restore();
          }
          break;
        case Tool.zone:
          final c = o(m.pts.first);
          final r = (o(m.pts.last) - c).distance;
          canvas.drawCircle(c, r, Paint()..color = m.color.withOpacity(0.18));
          canvas.drawCircle(c, r, paint);
          break;
        case Tool.shape:
          final rect = Rect.fromPoints(o(m.pts.first), o(m.pts.last));
          canvas.drawRect(rect, Paint()..color = m.color.withOpacity(0.18));
          canvas.drawRect(rect, paint);
          break;
        case Tool.angle:
          final a = o(m.pts.first), b = o(m.pts.last);
          final len = (b - a).distance;
          if (len > 4) {
            final ang = (b - a).direction;
            const spread = 0.45;
            final path = Path()
              ..moveTo(a.dx, a.dy)
              ..arcTo(Rect.fromCircle(center: a, radius: len), ang - spread,
                  spread * 2, false)
              ..close();
            canvas.drawPath(path, Paint()..color = m.color.withOpacity(0.2));
            canvas.drawPath(path, paint);
          }
          break;
        case Tool.pin:
          final c = o(m.pts.first);
          canvas.drawCircle(c, 9, fill);
          canvas.drawCircle(c, 9, white);
          break;
        case Tool.numbers:
          final c = o(m.pts.first);
          canvas.drawCircle(c, 13, fill);
          canvas.drawCircle(c, 13, white);
          _label(canvas, m.text, c, _on(m.color), 13);
          break;
        case Tool.text:
          final tp = TextPainter(
            text: TextSpan(
                text: m.text,
                style: TextStyle(
                    color: m.color,
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                    shadows: const [
                      Shadow(color: Colors.black, blurRadius: 3)
                    ])),
            textDirection: TextDirection.ltr,
          )..layout();
          tp.paint(canvas, o(m.pts.first));
          break;
        case Tool.sticker:
          final c = o(m.pts.first);
          const pr = 13.0; // player circle radius
          const itemSize = 30.0; // character / item square
          const imgR = 15.0; // uploaded image radius
          if (m.kind == 'player') {
            canvas.drawCircle(c, pr, fill);
            canvas.drawCircle(
                c,
                pr,
                Paint()
                  ..color = Colors.black
                  ..style = PaintingStyle.stroke
                  ..strokeWidth = 2);
            _label(canvas, m.text, c, _on(m.color), 9);
          } else if (m.kind == 'call') {
            final tp = _tp(m.text, Colors.white, 10);
            final w = tp.width + 26;
            final rr = RRect.fromRectAndRadius(
                Rect.fromCenter(center: c, width: w, height: 22),
                const Radius.circular(11));
            canvas.drawRRect(rr, Paint()..color = const Color(0xFF131C2E));
            canvas.drawRRect(rr, paint);
            canvas.drawCircle(Offset(c.dx - w / 2 + 11, c.dy), 4, fill);
            tp.paint(canvas,
                Offset(c.dx - w / 2 + 19, c.dy - tp.height / 2));
          } else if (m.kind == 'item') {
            final rr = RRect.fromRectAndRadius(
                Rect.fromCenter(
                    center: c, width: itemSize, height: itemSize),
                const Radius.circular(8));
            final im = m.img;
            if (im != null) {
              canvas.save();
              canvas.clipRRect(rr);
              canvas.drawImageRect(
                im,
                Rect.fromLTWH(
                    0, 0, im.width.toDouble(), im.height.toDouble()),
                rr.outerRect,
                Paint()..filterQuality = FilterQuality.medium,
              );
              canvas.restore();
            } else {
              canvas.drawRRect(rr, Paint()..color = const Color(0xFF0A1220));
              _label(canvas,
                  m.text.length > 2 ? m.text.substring(0, 2) : m.text, c,
                  m.color, 11);
              canvas.drawRRect(
                  rr,
                  Paint()
                    ..color = m.color
                    ..style = PaintingStyle.stroke
                    ..strokeWidth = 2);
            }
          } else if (m.img != null) {
            final im = m.img!;
            canvas.save();
            canvas.clipPath(Path()
              ..addOval(Rect.fromCircle(center: c, radius: imgR)));
            canvas.drawImageRect(
              im,
              Rect.fromLTWH(0, 0, im.width.toDouble(), im.height.toDouble()),
              Rect.fromCircle(center: c, radius: imgR),
              Paint()..filterQuality = FilterQuality.medium,
            );
            canvas.restore();
            canvas.drawCircle(c, imgR, white);
          }
          break;
        default:
          break;
      }
      if (identical(m, selected) && m.single) {
        final c = o(m.pts.first);
        _dashed(
            canvas,
            Path()..addOval(Rect.fromCircle(center: c, radius: 22)),
            white,
            dash: 6,
            gap: 5);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _Painter old) => true;
}

final _cut = <String, Future<ui.Image>>{};

// Removes the flat dark square behind a built-in picture, starting at the edges
Future<ui.Image> _cutOut(String key) => _cut.putIfAbsent(key, () async {
      final codec =
          await ui.instantiateImageCodec(base64Decode(kElementImages[key]!));
      final image = (await codec.getNextFrame()).image;
      final w = image.width, h = image.height;
      final px = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!
          .buffer
          .asUint8List();
      final todo = <int>[
        for (int x = 0; x < w; x++) ...[x, (h - 1) * w + x],
        for (int y = 0; y < h; y++) ...[y * w, y * w + w - 1],
      ];
      while (todo.isNotEmpty) {
        final p = todo.removeLast();
        final i = p * 4;
        if (px[i + 3] == 0 ||
            (px[i] - 26).abs() > 11 ||
            (px[i + 1] - 29).abs() > 11 ||
            (px[i + 2] - 36).abs() > 11) continue;
        px.fillRange(i, i + 4, 0);
        if (p % w > 0) todo.add(p - 1);
        if (p % w < w - 1) todo.add(p + 1);
        if (p >= w) todo.add(p - w);
        if (p < w * (h - 1)) todo.add(p + w);
      }
      final done = Completer<ui.Image>();
      ui.decodeImageFromPixels(
          px, w, h, ui.PixelFormat.rgba8888, done.complete);
      return done.future;
    });
