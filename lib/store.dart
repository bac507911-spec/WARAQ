import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/services.dart';
import 'package:archive/archive.dart';
import 'package:path_provider/path_provider.dart';
import 'package:xml/xml.dart';

class Chapter {
  String title, text;
  Chapter(this.title, this.text);
}

late Directory dir;
List<Map<String, dynamic>> books = [];
Map<String, dynamic> prefs = {'size': 20.0, 'height': 1.8, 'theme': 0, 'curl': true};

Future<void> _write(String name, Object data) async {
  final tmp = File('${dir.path}/$name.tmp');
  await tmp.writeAsString(jsonEncode(data), flush: true);
  await tmp.rename('${dir.path}/$name');
}

Future<void> _queue = Future.value();
Future<void> save() => _queue = _queue.then((_) => _write('library.json', {'books': books, 'prefs': prefs})).catchError((_) {});

Future<void> load() async {
  dir = await getApplicationDocumentsDirectory();
  final f = File('${dir.path}/library.json');
  if (!await f.exists()) return;
  final j = jsonDecode(await f.readAsString());
  books = List<Map<String, dynamic>>.from(j['books']);
  prefs.addAll(j['prefs']);
  for (final n in prefs['fonts'] ?? []) {
    try {
      await loadFont(n);
    } catch (_) {}
  }
}

Future<List<Chapter>> chapters(String id) async => [
      for (final c in jsonDecode(await File('${dir.path}/$id.json').readAsString())) Chapter(c[0], c[1])
    ];
Future<void> saveChapters(String id, List<Chapter> c) => _write('$id.json', [for (final x in c) [x.title, x.text]]);

String _plain(String h) => h
    .replaceAll(RegExp(r'<(head|script|style)\b.*?</\1>', dotAll: true), '')
    .replaceAll(RegExp(r'\s+'), ' ')
    .replaceAll(RegExp(r'</(p|div|h\d|li)>|<br\s*/?>'), '\n')
    .replaceAll(RegExp(r'<[^>]*>'), '')
    .replaceAllMapped(RegExp(r'&#(x?)([0-9a-fA-F]+);'), (m) => String.fromCharCode(int.parse(m[2]!, radix: m[1] == 'x' ? 16 : 10)))
    .replaceAll('&nbsp;', ' ').replaceAll('&lt;', '<').replaceAll('&gt;', '>').replaceAll('&quot;', '"').replaceAll('&amp;', '&')
    .replaceAll(RegExp(r' *\n\s*'), '\n\n')
    .trim();

List<Chapter> parse(String name, List<int> bytes) {
  if (name.toLowerCase().endsWith('.txt')) {
    return [Chapter(name.substring(0, name.length - 4), utf8.decode(bytes).replaceAll('\r', ''))];
  }
  final zip = ZipDecoder().decodeBytes(bytes);
  String read(String p) => utf8.decode(zip.findFile(p)!.content as List<int>);
  final opfPath = XmlDocument.parse(read('META-INF/container.xml')).findAllElements('rootfile', namespace: '*').first.getAttribute('full-path')!;
  final opf = XmlDocument.parse(read(opfPath));
  final base = Uri.parse(opfPath);
  String path(Uri from, String href) => Uri.decodeComponent(from.resolve(href).path);
  final items = {for (final e in opf.findAllElements('item', namespace: '*')) e.getAttribute('id')!: e};
  final titles = <String, String>{};
  for (final e in items.values) {
    final ncx = e.getAttribute('media-type') == 'application/x-dtbncx+xml';
    if (!ncx && !(e.getAttribute('properties') ?? '').contains('nav')) continue;
    final p = path(base, e.getAttribute('href')!);
    final re = ncx ? r'<text>(.*?)</text>.*?<content[^>]*src="([^"#]+)' : r'<a[^>]*href="([^"#]+)[^>]*>(.*?)</a>';
    for (final m in RegExp(re, dotAll: true).allMatches(read(p))) {
      titles.putIfAbsent(path(Uri.parse(p), m[ncx ? 2 : 1]!), () => _plain(m[ncx ? 1 : 2]!));
    }
  }
  final out = <Chapter>[];
  for (final r in opf.findAllElements('itemref', namespace: '*')) {
    final p = path(base, items[r.getAttribute('idref')]!.getAttribute('href')!);
    final text = _plain(read(p));
    if (text.isNotEmpty) out.add(Chapter(titles[p] ?? '${out.length + 1}', text));
  }
  if (out.isEmpty) throw const FormatException('No readable text');
  return out;
}

Future<void> loadFont(String n) => (FontLoader(n)..addFont(File('${dir.path}/$n').readAsBytes().then((b) => ByteData.sublistView(b)))).load();
String day(DateTime d) => d.toIso8601String().substring(0, 10);
String stats() {
  final Map d = prefs['days'] ?? {};
  var t = DateTime.now(), n = 0;
  final today = (d[day(t)] ?? 0) as int;
  if (today < 60) t = DateTime(t.year, t.month, t.day - 1);
  while ((d[day(t)] ?? 0) >= 60) {
    n++;
    t = DateTime(t.year, t.month, t.day - 1);
  }
  return 'اليوم ${today ~/ 60} من ${prefs['goal'] ?? 20} دقيقة · أيام متتالية: $n';
}
