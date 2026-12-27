import 'dart:async';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'store.dart';

const sounds = {'rain': 'مطر', 'storm': 'عاصفة رعدية', 'ocean': 'أمواج البحر', 'wind': 'رياح', 'fire': 'نار المخيم', 'night': 'ليل', 'cave': 'كهف', 'forest': 'غابة', 'village': 'قرية هادئة', 'beach': 'شاطئ', 'crows': 'غربان', 'darkforest': 'غابة مظلمة', 'creepy': 'أجواء مخيفة', 'distant': 'أصوات بعيدة غامضة', 'tense': 'توتر سينمائي', 'fireplace': 'مدفأة', 'window': 'مطر على النافذة'};
final players = <String, AudioPlayer>{};
bool paused = false;
Timer? sleep;
double volume(String k) => (prefs['vol_$k'] ?? .6).toDouble();

Future<void> toggle(String k) async {
  final old = players.remove(k);
  if (old != null) {
    for (var i = 9; i >= 0; i--) {
      await old.setVolume(volume(k) * i / 10);
      await Future.delayed(const Duration(milliseconds: 80));
    }
    return old.dispose();
  }
  final p = players[k] = AudioPlayer();
  await p.setReleaseMode(ReleaseMode.loop);
  await p.play(AssetSource('audio/$k.ogg'), volume: 0);
  for (var i = 1; i <= 10 && players[k] == p; i++) {
    await p.setVolume(volume(k) * i / 10);
    await Future.delayed(const Duration(milliseconds: 80));
  }
}

void stopAll() => players.keys.toList().forEach(toggle);

void showAudio(BuildContext context) => showModalBottomSheet(context: context, isScrollControlled: true, builder: (_) => StatefulBuilder(builder: (_, set) {
      final fav = <String>{...?prefs['fav']};
      final keys = [...sounds.keys.where(fav.contains), ...sounds.keys.where((k) => !fav.contains(k))];
      return Directionality(textDirection: TextDirection.rtl, child: SafeArea(child: SizedBox(height: 520, child: ListView(children: [
        ListTile(
            title: const Text('التعزيز الصوتي'),
            trailing: IconButton(icon: Icon(paused ? Icons.play_arrow : Icons.pause), onPressed: () {
              set(() => paused = !paused);
              for (final p in players.values) {
                paused ? p.pause() : p.resume();
              }
            })),
        for (final k in keys) ...[
          ListTile(
              selected: players.containsKey(k),
              title: Text(sounds[k]!),
              leading: IconButton(icon: Icon(fav.contains(k) ? Icons.star : Icons.star_border), onPressed: () {
                set(() => prefs['fav'] = (fav.contains(k) ? (fav..remove(k)) : (fav..add(k))).toList());
                save();
              }),
              trailing: IconButton(tooltip: 'مزج', icon: Icon(players.containsKey(k) ? Icons.remove_circle_outline : Icons.add_circle_outline), onPressed: () {
                toggle(k);
                set(() {});
              }),
              onTap: () {
                players.keys.where((o) => o != k).toList().forEach(toggle);
                if (!players.containsKey(k)) toggle(k);
                paused = false;
                for (final p in players.values) {
                  p.resume();
                }
                set(() {});
              }),
          if (players.containsKey(k)) Slider(value: volume(k), onChanged: (v) {
            set(() => prefs['vol_$k'] = v);
            players[k]?.setVolume(v);
          }, onChangeEnd: (_) => save()),
        ],
        Wrap(alignment: WrapAlignment.center, children: [
          for (final m in [15, 30, 60]) TextButton(onPressed: () {
            sleep?.cancel();
            sleep = Timer(Duration(minutes: m), stopAll);
            Navigator.pop(context);
          }, child: Text('إيقاف بعد $m د'))
        ]),
      ]))));
    }));
