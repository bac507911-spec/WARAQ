import 'dart:io';
import 'dart:ui';
import 'package:audioplayers/audioplayers.dart';
import 'audio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'reader.dart';
import 'store.dart';

final light = ValueNotifier(false);

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await load();
  await AudioPlayer.global.setAudioContext(AudioContext(android: const AudioContextAndroid(audioFocus: AndroidAudioFocus.none)));
  light.value = prefs['light'] == true;
  runApp(ValueListenableBuilder<bool>(valueListenable: light, builder: (_, l, __) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(brightness: l ? Brightness.light : Brightness.dark, fontFamily: 'Amiri', colorSchemeSeed: const Color(0xFFD8C7A3), scaffoldBackgroundColor: l ? const Color(0xFFF3EFE7) : const Color(0xFF1C1B1D)),
    home: const Home(),
  )));
}

class Glass extends StatelessWidget {
  final Widget child;
  const Glass({super.key, required this.child});
  @override
  Widget build(BuildContext c) => ClipRRect(
      borderRadius: BorderRadius.circular(32),
      child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: DecoratedBox(
              decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(32),
                  border: Border.all(color: Theme.of(c).colorScheme.onSurface.withOpacity(.2), width: .7),
                  gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x33FFFFFF), Color(0x0DFFFFFF)])),
              child: Material(type: MaterialType.transparency, child: child))));
}

Future<String?> ask(BuildContext c, String title, String initial) {
  var v = initial;
  return showDialog<String>(context: c, builder: (c) => AlertDialog(
      title: Text(title),
      content: TextFormField(initialValue: v, autofocus: true, onChanged: (x) => v = x),
      actions: [TextButton(onPressed: () => Navigator.pop(c, v.trim().isEmpty ? initial : v.trim()), child: const Text('حفظ'))]));
}

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _Home();
}

class _Home extends State<Home> {
  var query = '', busy = false;
  String? tag;

  Future<void> addFiles([Map<String, dynamic>? into]) async {
    final r = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['epub', 'txt'], allowMultiple: true, withData: true);
    if (r == null || !mounted) return;
    final combine = into == null && r.files.length > 1 ? await ask(context, 'اسم الكتاب المجمّع', 'كتابي') : null;
    setState(() => busy = true);
    final groups = <String, List<Chapter>>{};
    final failed = <String>[];
    for (final f in r.files) {
      try {
        groups.putIfAbsent(combine ?? f.name.replaceAll(RegExp(r'\.\w+$'), ''), () => []).addAll(parse(f.name, f.bytes!));
      } catch (_) {
        failed.add(f.name);
      }
    }
    for (final g in groups.entries) {
      final id = into?['id'] ?? '${DateTime.now().microsecondsSinceEpoch}';
      await saveChapters(id, [if (into != null) ...await chapters(id), ...g.value]);
      if (into == null) books.insert(0, {'id': id, 'title': g.key, 'ch': 0, 'off': 0, 'progress': 0.0, 'marks': []});
    }
    await save();
    if (!mounted) return;
    setState(() => busy = false);
    if (failed.isNotEmpty) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذّرت قراءة: ${failed.join('، ')}. تأكد أن الملف EPUB سليم أو TXT بترميز UTF-8.')));
  }

  Future<void> open(Map<String, dynamic> b) async {
    final c = await chapters(b['id']);
    if (!mounted) return;
    books..remove(b)..insert(0, b);
    prefs['history'] = [[b['title'], day(DateTime.now())], ...?prefs['history']].take(100).toList();
    await save();
    if (!mounted) return;
    await Navigator.push(context, MaterialPageRoute(builder: (_) => Reader(b, c)));
    setState(() {});
  }

  void menu(Map<String, dynamic> b) => showModalBottomSheet(context: context, builder: (s) {
        Widget item(String t, Future<void> Function() f) => ListTile(title: Text(t), onTap: () async {
              Navigator.pop(s);
              await f();
              await save();
              setState(() {});
            });
        return SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
          item('إعادة تسمية', () async => b['title'] = await ask(context, 'اسم الكتاب', b['title']) ?? b['title']),
          item('إضافة ملفات', () => addFiles(b)),
          item('ترتيب الفصول', () async {
            final c = await chapters(b['id']);
            if (!mounted) return;
            await Navigator.push(context, MaterialPageRoute(builder: (_) => Editor(b, c)));
          }),
          item('تغيير الغلاف', () async {
            final f = (await FilePicker.platform.pickFiles(type: FileType.image, withData: true))?.files.first;
            if (f == null) return;
            final path = '${dir.path}/cover_${DateTime.now().microsecondsSinceEpoch}';
            await File(path).writeAsBytes(f.bytes!);
            b['cover'] = path;
          }),
          item('المجموعة', () async => b['tag'] = await ask(context, 'اسم المجموعة', b['tag'] ?? '') ?? b['tag']),
          item('حذف الكتاب', () async => books.remove(b)),
        ]));
      });

  Widget book(Map<String, dynamic> b) => GestureDetector(
      onTap: () => open(b),
      onLongPress: () => menu(b),
      child: Column(children: [
        Expanded(child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
                image: b['cover'] == null ? null : DecorationImage(image: FileImage(File(b['cover'])), fit: BoxFit.cover),
                borderRadius: BorderRadiusDirectional.horizontal(start: Radius.circular(3), end: Radius.circular(12)),
                gradient: LinearGradient(colors: [Color(0xFF2B2A2D), Color(0xFF47454A), Color(0xFF3B393E)], stops: [0, .08, 1]),
                boxShadow: [BoxShadow(color: Colors.black54, blurRadius: 18, offset: Offset(0, 10))]),
            child: Center(child: Text(b['title'], maxLines: 4, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 20, shadows: [Shadow(blurRadius: 8)]))))),
        const SizedBox(height: 10),
        LinearProgressIndicator(value: b['progress'], minHeight: 2),
        Text('${(b['progress'] * 100).round()}٪', style: const TextStyle(color: Colors.grey)),
      ]));

  @override
  Widget build(BuildContext context) {
    final list = books.where((b) => b['title'].toLowerCase().contains(query.toLowerCase()) && (tag == null || !books.any((x) => x['tag'] == tag) || b['tag'] == tag)).toList();
    return Directionality(textDirection: TextDirection.rtl, child: Scaffold(
        body: SafeArea(child: Stack(children: [
      Column(children: [
        const Padding(padding: EdgeInsets.all(20), child: Text('ورق\nعالمٌ بين يديك', textAlign: TextAlign.center, style: TextStyle(fontSize: 30, height: 1.4))),
        TextButton(onPressed: () async {
          final g = await ask(context, 'هدفك اليومي بالدقائق', '${prefs['goal'] ?? 20}');
          prefs['goal'] = int.tryParse(g ?? '') ?? prefs['goal'] ?? 20;
          await save();
          setState(() {});
        }, child: Text(stats())),
        Wrap(spacing: 8, children: [for (final t in books.map((b) => b['tag']).toSet()) if (t != null && t != '') FilterChip(label: Text(t), selected: tag == t, onSelected: (v) => setState(() => tag = v ? t : null))]),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 24), child: TextField(onChanged: (v) => setState(() => query = v), decoration: const InputDecoration(hintText: 'ابحث في مكتبتك', prefixIcon: Icon(Icons.search)))),
        if (books.isNotEmpty) ListTile(contentPadding: const EdgeInsets.symmetric(horizontal: 24), title: const Text('تابع القراءة'), subtitle: Text(books.first['title'], maxLines: 1), trailing: const Icon(Icons.arrow_forward), onTap: () => open(books.first)),
        Expanded(child: list.isEmpty
            ? Center(child: Text(books.isEmpty ? 'رفّك فارغ.\nاستورد كتاب EPUB أو TXT لتبدأ.' : 'لا توجد نتائج', textAlign: TextAlign.center))
            : GridView.count(crossAxisCount: MediaQuery.sizeOf(context).width ~/ 170, childAspectRatio: .62, mainAxisSpacing: 20, crossAxisSpacing: 20, padding: const EdgeInsets.fromLTRB(24, 12, 24, 110), children: list.map(book).toList())),
      ]),
      Positioned(bottom: 16, left: 12, right: 12, child: Glass(child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [TextButton.icon(onPressed: busy ? null : addFiles, icon: const Icon(Icons.add), label: Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Text(busy ? 'جارٍ الاستيراد…' : 'استيراد كتاب'))), IconButton(tooltip: 'التعزيز الصوتي', icon: const Icon(Icons.graphic_eq), onPressed: () => showAudio(context)),
        IconButton(tooltip: 'المظهر', icon: const Icon(Icons.contrast), onPressed: () {
          light.value = prefs['light'] = !light.value;
          save();
        }),
        IconButton(tooltip: 'سجل القراءة', icon: const Icon(Icons.history), onPressed: () => showModalBottomSheet(context: context, builder: (_) => ListView(children: [for (final h in prefs['history'] ?? []) ListTile(title: Text(h[0]), trailing: Text(h[1]))])))]))),
    ]))));
  }
}

class Editor extends StatefulWidget {
  final Map<String, dynamic> book;
  final List<Chapter> list;
  const Editor(this.book, this.list, {super.key});
  @override
  State<Editor> createState() => _Editor();
}

class _Editor extends State<Editor> {
  Future<void> commit(VoidCallback change) async {
    final b = widget.book, before = [...widget.list];
    setState(change);
    for (final k in ['marks', 'notes']) {
      b[k] = [for (final m in b[k] ?? []) if (widget.list.contains(before[m[0]])) [widget.list.indexOf(before[m[0]]), ...m.skip(1)]];
    }
    final now = widget.list.indexOf(before[b['ch']]);
    b.addAll(now < 0 ? {'ch': 0, 'off': 0, 'progress': 0.0} : {'ch': now});
    await saveChapters(widget.book['id'], widget.list);
    await save();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('الفصول')),
      body: ReorderableListView(
          onReorder: (a, b) => commit(() => widget.list.insert(b > a ? b - 1 : b, widget.list.removeAt(a))),
          children: [
            for (final c in widget.list)
              ListTile(
                  key: ObjectKey(c),
                  title: Text(c.title),
                  onTap: () async {
                    final t = await ask(context, 'اسم الفصل', c.title);
                    if (t != null) await commit(() => c.title = t);
                  },
                  leading: IconButton(icon: const Icon(Icons.delete_outline), onPressed: widget.list.length > 1 ? () => commit(() => widget.list.remove(c)) : null))
          ]));
}
