import 'dart:io';
import 'dart:math';
import 'package:flutter/services.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'settings.dart';
import 'audio.dart';
import 'package:flutter/material.dart';
import 'main.dart';
import 'store.dart';

const papers = [(Color(0xFFF4ECDC), Color(0xFF2E2A24)), (Color(0xFFFFFFFF), Color(0xFF1B1B1B)), (Color(0xFF262528), Color(0xFFD6D2CA)), (Color(0xFF000000), Color(0xFFB9B5AD)), (Color(0xFFFFF8E1), Color(0xFF33291C)), (Color(0xFFE8DCC8), Color(0xFF2F281E))];

class Reader extends StatefulWidget {
  final Map<String, dynamic> book;
  final List<Chapter> ch;
  const Reader(this.book, this.ch, {super.key});
  @override
  State<Reader> createState() => _Reader();
}

class _Reader extends State<Reader> with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late int ch = widget.book['ch'], off = widget.book['off'];
  late final anim = AnimationController(vsync: this, duration: const Duration(milliseconds: 650))..addListener(() => setState(() {}));
  ScrollController? scroll;
  bool bars = false, back = false;
  (int, int)? target;
  Size area = Size.zero;
  final cache = <int, List<int>>{};

  String get text => widget.ch[ch].text;
  bool rtlOf(int c) {
    if (widget.book['dir'] != null) return widget.book['dir'] == 'rtl';
    final s = widget.ch[c].text;
    final t = s.substring(0, min(500, s.length));
    return RegExp(r'[\u0600-\u06FF]').allMatches(t).length > RegExp(r'[A-Za-z]').allMatches(t).length;
  }

  TextStyle get style => TextStyle(inherit: false, textBaseline: TextBaseline.alphabetic, fontFamily: widget.book['font'] ?? 'Amiri', fontSize: prefs['size'], height: prefs['height'], color: ink, fontWeight: prefs['bold'] == true ? FontWeight.bold : FontWeight.normal);

  List<int> starts(int c) => cache.putIfAbsent(c, () {
        final tp = TextPainter(text: span(c, 0, widget.ch[c].text.length), textAlign: align, textDirection: rtlOf(c) ? TextDirection.rtl : TextDirection.ltr)..layout(minWidth: area.width - 2 * margin, maxWidth: area.width - 2 * margin);
        final out = [0];
        var y = 0.0, top = 0.0;
        for (final l in tp.computeLineMetrics()) {
          if (y + l.height - top > area.height - 96) {
            out.add(tp.getLineBoundary(tp.getPositionForOffset(Offset(tp.width / 2, y + l.height / 2))).start);
            top = y;
          }
          y += l.height;
        }
        tp.dispose();
        return out;
      });
  int pageAt(int c, int o) => max(0, starts(c).lastIndexWhere((s) => s <= o));

  Widget page(int c, int p) {
    final s = starts(c);
    return Container(
        decoration: backdrop,
        padding: EdgeInsets.symmetric(horizontal: margin, vertical: 48),
        alignment: Alignment.topCenter,
        child: SizedBox(width: double.infinity, child: Text.rich(span(c, s[p], p + 1 < s.length ? s[p + 1] : widget.ch[c].text.length), textAlign: align, textScaler: TextScaler.noScaling, textDirection: rtlOf(c) ? TextDirection.rtl : TextDirection.ltr)));
  }

  void remember() {
    widget.book.addAll({'ch': ch, 'off': off, 'progress': ((ch + (text.isEmpty ? 0 : off / text.length)) / widget.ch.length).clamp(0.0, 1.0)});
    save();
  }

  void go(int c, [int o = 0]) {
    anim.reset();
    setState(() {
      ch = c;
      off = o;
      target = null;
      scroll = null;
    });
    remember();
  }

  bool prepare(bool forward) {
    if (anim.isAnimating || target != null) return false;
    var c = ch, p = pageAt(ch, off) + (forward ? 1 : -1);
    if (p < 0 || p >= starts(ch).length) {
      c += forward ? 1 : -1;
      if (c < 0 || c >= widget.ch.length) return false;
      p = forward ? 0 : starts(c).length - 1;
    }
    target = (c, p);
    back = !forward;
    return true;
  }

  Future<void> finish(bool done) async {
    final t = target;
    if (t == null) return;
    if (done) {
      await anim.forward();
      if (mounted && target == t) go(t.$1, starts(t.$1)[t.$2]);
    } else {
      await anim.reverse();
      if (mounted) setState(() => target = null);
    }
  }

  void turn(bool forward) {
    if (prepare(forward)) finish(true);
  }

  double get margin => max(prefs['margin']?.toDouble() ?? 24.0, (area.width - (prefs['width']?.toDouble() ?? 700.0)) / 2);
  double get sign => rtlOf(ch) != back ? 1 : -1;

  TextSpan span(int c, int from, int to) {
    final s = widget.ch[c].text;
    final marks = [for (final n in widget.book['notes'] ?? []) if (n[0] == c && n[2] > from && n[1] < to) n]..sort((a, b) => (a[1] as int).compareTo(b[1]));
    final out = <TextSpan>[];
    var i = from;
    for (final n in marks) {
      final int a = max(i, n[1] as int), b = min(to, n[2] as int);
      if (b <= a) continue;
      out.addAll(gaps(s.substring(i, a)));
      out.addAll(gaps(s.substring(a, b), TextStyle(backgroundColor: Color(n[3]))));
      i = b;
    }
    out.addAll(gaps(s.substring(i, to)));
    return TextSpan(style: style.copyWith(letterSpacing: rtlOf(c) ? 0 : prefs['spacing']?.toDouble() ?? 0), children: out);
  }

  Future<void> mark(TextSelection sel, int color, bool withNote) async {
    if (sel.isCollapsed) return;
    final c = ch;
    final note = withNote ? await ask(context, 'ملاحظتك', '') : '';
    if (note == null || !mounted) return;
    setState(() => (widget.book['notes'] ??= []).add([c, sel.start, sel.end, color, note]));
    save();
  }

  Future<void> search() async {
    final q = (await ask(context, 'ابحث في الكتاب', ''))?.replaceAll(RegExp(r'[\u064B-\u065F\u0670\u0640]'), '');
    if (q == null || q.isEmpty || !mounted) return;
    final re = RegExp(q.split('').map((x) => 'اأإآ'.contains(x) ? '[اأإآ]' : RegExp.escape(x)).join(r'[\u064B-\u065F\u0670\u0640]*'), caseSensitive: false);
    final hits = [for (var c = 0; c < widget.ch.length; c++) for (final m in re.allMatches(widget.ch[c].text)) (c, m.start)];
    showModalBottomSheet(context: context, builder: (s) => hits.isEmpty ? const Center(child: Text('لا توجد نتائج')) : ListView.builder(itemCount: hits.length, itemBuilder: (_, i) {
          final (c, o) = hits[i];
          final t = widget.ch[c].text;
          return ListTile(title: Text(t.substring(max(0, o - 30), min(t.length, o + 50)).replaceAll('\n', ' '), textDirection: rtlOf(c) ? TextDirection.rtl : TextDirection.ltr), subtitle: Text(widget.ch[c].title), onTap: () {
            Navigator.pop(s);
            go(c, o);
          });
        }));
  }

  final clock = Stopwatch()..start();
  void log() {
    final d = prefs['days'] ??= <String, dynamic>{};
    final k = day(DateTime.now());
    d[k] = (d[k] ?? 0) + clock.elapsed.inSeconds;
    clock.reset();
    save();
  }

  void settings() => showSettings(context, widget.book, change, () {
        final p = scroll!.position;
        scroll!.animateTo(p.maxScrollExtent, duration: Duration(seconds: max(1, (p.maxScrollExtent - p.pixels) ~/ 25)), curve: Curves.linear);
      });

  Color get paper => prefs['bg'] != null ? Color(prefs['bg']) : papers[prefs['theme']].$1;
  Color get ink => prefs['fg'] != null ? Color(prefs['fg']) : papers[prefs['theme']].$2;
  TextAlign get align => prefs['justify'] == false ? TextAlign.start : TextAlign.justify;
  BoxDecoration get backdrop => BoxDecoration(color: paper, image: prefs['image'] != null
      ? DecorationImage(image: FileImage(File(prefs['image'])), fit: BoxFit.cover)
      : prefs['texture'] == true ? const DecorationImage(image: AssetImage('assets/paper.png'), repeat: ImageRepeat.repeat) : null);

  List<TextSpan> gaps(String s, [TextStyle? st]) {
    final parts = s.split('\n\n');
    return [
      for (var i = 0; i < parts.length; i++) ...[
        if (i > 0) TextSpan(text: '\n', style: st),
        if (i > 0) TextSpan(text: '\n', style: (st ?? const TextStyle()).copyWith(height: prefs['gap']?.toDouble() ?? 1.8)),
        TextSpan(text: parts[i], style: st),
      ]
    ];
  }

  void apply() {
    anim.duration = Duration(milliseconds: prefs['calm'] == true ? 1 : (prefs['speed'] ?? 650).round());
    WakelockPlus.toggle(enable: prefs['awake'] == true);
    final o = prefs['orient'] ?? 0;
    SystemChrome.setPreferredOrientations(o == 1 ? [DeviceOrientation.portraitUp] : o == 2 ? [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight] : []);
  }

  void contents() => showModalBottomSheet(context: context, builder: (s) => ListView(children: [
        for (final m in widget.book['marks']) ListTile(leading: const Icon(Icons.bookmark), title: Text('${widget.ch[m[0]].title} · ${(100 * m[1] / max(1, widget.ch[m[0]].text.length)).round()}٪'), onTap: () {
          Navigator.pop(s);
          go(m[0], m[1]);
        }),
        for (final n in widget.book['notes'] ?? []) ListTile(leading: Icon(Icons.edit_note, color: Color(n[3])), title: Text(widget.ch[n[0]].text.substring(n[1], n[2]), maxLines: 2), subtitle: Text(n[4]), onTap: () {
          Navigator.pop(s);
          go(n[0], n[1]);
        }, trailing: IconButton(icon: const Icon(Icons.delete_outline), onPressed: () {
          Navigator.pop(s);
          setState(() => widget.book['notes'].remove(n));
          save();
        })),
        for (var i = 0; i < widget.ch.length; i++) ListTile(selected: i == ch, title: Text(widget.ch[i].title), onTap: () {
          Navigator.pop(s);
          go(i);
        }),
      ]));

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    apply();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.paused) {
      remember();
      log();
      clock.stop();
    } else if (s == AppLifecycleState.resumed) {
      clock.start();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    anim.dispose();
    WakelockPlus.disable();
    SystemChrome.setPreferredOrientations([]);
    log();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      backgroundColor: paper,
      body: SafeArea(child: LayoutBuilder(builder: (_, box) {
        if (area != box.biggest) {
          area = box.biggest;
          cache.clear();
        }
        final rtl = rtlOf(ch);
        return Stack(children: [
          Positioned.fill(child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (d) {
                final x = d.localPosition.dx / area.width;
                if (!prefs['curl'] || prefs['taps'] == false || (x > .3 && x < .7)) {
                  setState(() => bars = !bars);
                } else {
                  turn(rtl ? x < .5 : x > .5);
                }
              },
              onHorizontalDragUpdate: prefs['curl'] ? (d) {
                final dx = d.primaryDelta ?? 0;
                if (target == null && (dx == 0 || !prepare(rtl ? dx > 0 : dx < 0))) return;
                if (!anim.isAnimating) anim.value += sign * dx / area.width;
              } : null,
              onHorizontalDragEnd: prefs['curl'] ? (d) {
                final v = (d.primaryVelocity ?? 0) * sign;
                finish(v > 300 || (v > -300 && anim.value > .35));
              } : null,
              child: prefs['curl'] ? curl() : DecoratedBox(decoration: backdrop, child: scrolling()))),
          if ((prefs['bright'] ?? 1) < 1) Positioned.fill(child: IgnorePointer(child: ColoredBox(color: Colors.black.withOpacity(1.0 - (prefs['bright'] as num))))),
          if (bars) Positioned(top: 8, left: 8, right: 8, child: Theme(data: ThemeData.dark(), child: ColoredBoxPill(child: Row(children: [
            IconButton(tooltip: 'الفصل السابق', icon: const Icon(Icons.skip_previous), onPressed: ch > 0 ? () => go(ch - 1) : null),
            Expanded(child: Text('الفصل ${ch + 1}/${widget.ch.length} · ${((widget.book['progress'] as num) * 100).round()}٪ · ${clock.elapsed.inMinutes} د', textAlign: TextAlign.center)),
            IconButton(tooltip: 'الفصل التالي', icon: const Icon(Icons.skip_next), onPressed: ch + 1 < widget.ch.length ? () => go(ch + 1) : null),
          ])))),
          if (bars) Positioned(left: 8, right: 8, bottom: 16, child: Theme(data: ThemeData.dark(), child: ColoredBoxPill(child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
            IconButton(tooltip: 'رجوع', icon: const Icon(Icons.arrow_back), onPressed: () => Navigator.pop(context)),
            IconButton(tooltip: 'الفهرس', icon: const Icon(Icons.list), onPressed: contents),
            IconButton(tooltip: 'إشارة مرجعية', icon: const Icon(Icons.bookmark_add_outlined), onPressed: () {
              widget.book['marks'].add([ch, off]);
              save();
              setState(() => bars = false);
            }),
            IconButton(tooltip: 'بحث', icon: const Icon(Icons.search), onPressed: search),
            IconButton(tooltip: 'التعزيز الصوتي', icon: const Icon(Icons.graphic_eq), onPressed: () => showAudio(context)),
            IconButton(tooltip: 'الإعدادات', icon: const Icon(Icons.text_fields), onPressed: settings),
          ])))),
        ]);
      })));
}

class ColoredBoxPill extends StatelessWidget {
  final Widget child;
  const ColoredBoxPill({super.key, required this.child});
  @override
  Widget build(BuildContext c) => DecoratedBox(decoration: BoxDecoration(color: const Color(0x99201F22), borderRadius: BorderRadius.circular(32)), child: Glass(child: child));
}

/// Fold line is the perpendicular bisector of the page corner and the dragged point.
class Fold extends CustomClipper<Path> {
  final double t;
  final bool rtl;
  Fold(this.t, this.rtl);

  (List<Offset>, List<Offset>, Offset, Offset) solve(Size s) {
    final c = Offset(s.width, s.height);
    final p = Offset(s.width * (1 - 2 * t), s.height - sin(t * pi) * s.height * .22);
    final m = (c + p) / 2, d = c - p;
    final n = d.distance == 0 ? const Offset(1, 0) : d / d.distance;
    double side(Offset q) => (q - m).dx * n.dx + (q - m).dy * n.dy;
    final rect = [Offset.zero, Offset(s.width, 0), c, Offset(0, s.height)];
    List<Offset> cut(double sign) {
      final out = <Offset>[];
      for (var i = 0; i < 4; i++) {
        final a = rect[i], b = rect[(i + 1) % 4];
        final x = side(a) * sign, y = side(b) * sign;
        if (x <= 0) out.add(a);
        if (x * y < 0) out.add(Offset.lerp(a, b, x / (x - y))!);
      }
      return out;
    }
    Offset flip(Offset q) => rtl ? Offset(s.width - q.dx, q.dy) : q;
    final flap = [for (final q in cut(-1)) flip(q - n * (2 * side(q)))];
    return ([for (final q in cut(1)) flip(q)], flap, flip(m), flip(m - n * 70));
  }

  @override
  Path getClip(Size s) => Path()..addPolygon(solve(s).$1, true);
  @override
  bool shouldReclip(Fold old) => old.t != t || old.rtl != rtl;
}

class Flap extends CustomPainter {
  final Fold f;
  final Color paper;
  Flap(this.f, this.paper);
  @override
  void paint(Canvas canvas, Size size) {
    if (f.t <= 0 || f.t >= 1) return;
    final (_, flap, a, b) = f.solve(size);
    final path = Path()..addPolygon(flap, true);
    canvas.clipRect(Offset.zero & size);
    canvas.drawShadow(path, Colors.black, 14, false);
    final shade = Color.lerp(paper, Colors.black, .22)!;
    canvas.drawPath(path, Paint()..shader = LinearGradient(begin: Alignment(a.dx > b.dx ? 1 : -1, 0), end: Alignment(a.dx > b.dx ? -1 : 1, 0), colors: [shade, Color.lerp(paper, Colors.white, .5)!, paper], stops: const [0, .45, 1]).createShader(Rect.fromPoints(a, b)));
  }

  @override
  bool shouldRepaint(Flap old) => old.f.t != f.t;
}
