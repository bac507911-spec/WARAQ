import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'main.dart';
import 'reader.dart' show papers;
import 'store.dart';

const _profile = ['size', 'height', 'margin', 'width', 'gap', 'spacing', 'bold', 'justify', 'theme', 'bg', 'fg', 'font', 'texture', 'image'];

void showSettings(BuildContext context, Map<String, dynamic> book, void Function(String, Object?) change, VoidCallback autoScroll) => showModalBottomSheet(context: context, isScrollControlled: true, builder: (s) => SizedBox(height: MediaQuery.sizeOf(s).height * .65, child: StatefulBuilder(builder: (_, set) {
      void up(String k, Object? v) {
        change(k, v);
        if (s.mounted) set(() {});
      }
      Widget label(String t) => SizedBox(width: 100, child: Text(t));
      Widget slider(String t, String k, double lo, double hi, double d) => Row(children: [label(t), Expanded(child: Slider(min: lo, max: hi, value: prefs[k]?.toDouble() ?? d, onChanged: (v) => up(k, v)))]);
      Widget flag(String t, String k, bool d) => SwitchListTile(dense: true, title: Text(t), value: prefs[k] ?? d, onChanged: (v) => up(k, v));
      Widget chip(String t, bool on, VoidCallback f, [String? font]) => ChoiceChip(label: Text(t, style: TextStyle(fontFamily: font)), selected: on, onSelected: (_) => f());
      Widget tint(String t, String k, Color d) {
        final h = HSLColor.fromColor(prefs[k] == null ? d : Color(prefs[k]));
        return Row(children: [
          label(t),
          Expanded(child: Slider(max: 360, value: h.hue, onChanged: (v) => up(k, h.withHue(v).withSaturation(.35).toColor().value))),
          Expanded(child: Slider(value: h.lightness, onChanged: (v) => up(k, h.withLightness(v).toColor().value))),
        ]);
      }
      Future<void> file(bool image) async {
        final f = (await FilePicker.platform.pickFiles(type: image ? FileType.image : FileType.any, withData: true))?.files.first;
        if (f == null || (!image && !RegExp(r'\.(ttf|otf)$', caseSensitive: false).hasMatch(f.name))) return;
        final name = image ? 'bg_${DateTime.now().microsecondsSinceEpoch}' : f.name;
        await File('${dir.path}/$name').writeAsBytes(f.bytes!);
        if (image) return up('image', '${dir.path}/$name');
        await loadFont(name);
        book['font'] = name;
        prefs['fonts'] = {...?prefs['fonts'], name}.toList();
        up('font', name);
      }
      final theme = papers[prefs['theme']];
      return ListView(padding: const EdgeInsets.all(16), children: [
        Wrap(spacing: 8, children: [
          for (final p in (prefs['profiles'] ?? {}).entries) ActionChip(label: Text(p.key), onPressed: () {
            book['font'] = p.value['font'];
            for (final k in _profile) {
              up(k, p.value[k]);
            }
          }),
          ActionChip(label: const Text('حفظ كملف قراءة'), onPressed: () async {
            final n = await ask(s, 'اسم الملف', 'ملفي');
            if (n == null) return;
            prefs['profiles'] = {...?prefs['profiles'], n: {for (final k in _profile) k: k == 'font' ? book['font'] : prefs[k]}};
            up('profiles', prefs['profiles']);
          }),
        ]),
        flag('وضع الورق', 'curl', true),
        slider('حجم الخط', 'size', 15, 32, 20),
        flag('خط عريض', 'bold', false),
        slider('تباعد الأسطر', 'height', 1.4, 2.4, 1.8),
        slider('تباعد الفقرات', 'gap', .3, 3, 1.8),
        slider('تباعد الحروف (لاتيني)', 'spacing', 0, 2, 0),
        flag('ضبط المحاذاة', 'justify', true),
        slider('الهوامش', 'margin', 12, 56, 24),
        slider('عرض النص', 'width', 280, 900, 700),
        Wrap(spacing: 8, children: [
          for (final f in ['Amiri', 'ScheherazadeNew', 'Lateef', 'CrimsonText', ...?prefs['fonts']])
            chip('$f أبجد', (book['font'] ?? 'Amiri') == f, () {
              book['font'] = f;
              up('font', f);
            }, f),
          ActionChip(label: const Text('استيراد خط'), onPressed: () => file(false)),
        ]),
        Wrap(alignment: WrapAlignment.center, children: [
          for (var i = 0; i < papers.length; i++) IconButton(iconSize: 36, icon: Icon(prefs['theme'] == i ? Icons.check_circle : Icons.circle, color: papers[i].$1), onPressed: () {
            up('bg', null);
            up('fg', null);
            up('image', null);
            up('theme', i);
          })
        ]),
        tint('لون الخلفية', 'bg', theme.$1),
        tint('لون النص', 'fg', theme.$2),
        flag('ملمس الورق', 'texture', false),
        ListTile(title: const Text('صورة خلفية'), onTap: () => file(true)),
        slider('سطوع الصفحة', 'bright', .3, 1, 1),
        slider('مدة التقليب', 'speed', 300, 1200, 650),
        flag('تقليل الحركة', 'calm', false),
        flag('التقليب باللمس', 'taps', true),
        flag('إبقاء الشاشة مضاءة', 'awake', false),
        Wrap(spacing: 8, children: [
          for (final (v, t) in [(null, 'اتجاه تلقائي'), ('rtl', 'يمين لليسار'), ('ltr', 'يسار لليمين')])
            chip(t, book['dir'] == v, () {
              book['dir'] = v;
              up('dir', v);
            }),
          for (final (v, t) in [(0, 'دوران حر'), (1, 'طولي'), (2, 'عرضي')]) chip(t, (prefs['orient'] ?? 0) == v, () => up('orient', v)),
        ]),
        if (prefs['curl'] == false) ListTile(title: const Text('تمرير تلقائي (المس للإيقاف)'), onTap: () {
          Navigator.pop(s);
          autoScroll();
        }),
      ]);
    })));
