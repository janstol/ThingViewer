// Runs the real app on made-up data for the App Store screenshots. Started by tool/ios_screenshots/capture.sh, never part of a release.
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thingviewer/api/thingspeak_api.dart';
import 'package:thingviewer/app.dart';
import 'package:thingviewer/backup/backup_service.dart';
import 'package:thingviewer/models/channel.dart';
import 'package:thingviewer/storage/channel_snapshot_storage.dart';
import 'package:thingviewer/storage/channel_storage.dart';
import 'package:thingviewer/storage/credential_store.dart';
import 'package:thingviewer/storage/field_settings_storage.dart';
import 'package:thingviewer/storage/pinned_fields_storage.dart';
import 'package:thingviewer/storage/settings_storage.dart';

const _cloud = 'https://api.thingspeak.com';
const _selfHosted = 'https://sensors.example.com';

/// Labels or tooltips to tap after launch.
const _scenes = {
  'list': <String>[],
  'detail': ['Greenhouse'],
  'chart': ['Greenhouse', 'Temperature (°C)', '24h'],
  'week': ['Greenhouse', 'Temperature (°C)', '7d'],
  'table': ['Greenhouse', 'Temperature (°C)', 'Table view'],
};

typedef _Curve = double Function(double hours);

double _wave(double hours, double period, [double shift = 0]) =>
    sin((hours - shift) * 2 * pi / period);

/// Repeatable jitter, so that every capture shows the same kind of curve.
double _noise(double hours, double size) =>
    (Random((hours * 12).round()).nextDouble() - 0.5) * size;

/// Daylight between 0 and 1, by local hour.
double _sun(double hours) => max(0, _wave(hours, 24, 7));

final _data = <int, ({String name, String about, Map<String, _Curve> fields})>{
  9100001: (
    name: 'Greenhouse',
    about: 'Tomatoes and peppers, readings every 5 minutes',
    fields: {
      'Temperature (°C)': (h) =>
          19 + 7 * _sun(h) + 1.5 * _wave(h, 61) + _noise(h, 0.5),
      'Humidity (%)': (h) =>
          74 - 18 * _sun(h) + 3 * _wave(h, 47) + _noise(h, 1.2),
      'Soil moisture (%)': (h) => 46 - (h % 48) / 4 + _noise(h, 0.3),
      'Light (lx)': (h) => 40 + 9200 * _sun(h) * (0.85 + _noise(h, 0.2)),
    },
  ),
  9100002: (
    name: 'Weather station',
    about: 'Garden station',
    fields: {
      'Outdoor temperature (°C)': (h) =>
          4 + 5 * _sun(h) + 2 * _wave(h, 90) + _noise(h, 0.4),
      'Pressure (hPa)': (h) => 1016 + 7 * _wave(h, 130) + _noise(h, 0.3),
      'Wind (km/h)': (h) => 11 + 6 * _wave(h, 19) + _noise(h, 5),
    },
  ),
  9100003: (
    name: 'Living room',
    about: 'Air quality',
    fields: {
      'CO2 (ppm)': (h) => 640 + 210 * _wave(h, 24, 14) + _noise(h, 30),
      'Temperature (°C)': (h) => 21.5 + _wave(h, 24, 12) + _noise(h, 0.2),
    },
  ),
  12: (
    name: 'Workshop',
    about: 'Energy meter on a self-hosted server',
    fields: {'Power (W)': (h) => 320 + 180 * _sun(h) + _noise(h, 90)},
  ),
};

const _step = Duration(minutes: 5);

http.Response _answer(http.Request request) {
  final path = request.url.pathSegments;
  final id = int.parse(path[1].replaceAll('.json', ''));
  final channel = _data[id]!;
  final query = request.url.queryParameters;
  final labels = channel.fields.keys.toList();
  final curves = channel.fields.values.toList();

  Map<String, Object?> entry(DateTime at, {bool status = false}) {
    final local = at.toLocal();
    // Counted from a local midnight, so daylight follows the clock on screen.
    final hours = local.difference(DateTime(2026)).inSeconds / 3600;
    return {
      'created_at': at.toUtc().toIso8601String(),
      for (var i = 0; i < curves.length; i++)
        'field${i + 1}': curves[i](hours).toStringAsFixed(1),
      if (status && id == 9100001 && local.hour == 8 && local.minute < 5)
        'status': 'Vents opened',
    };
  }

  final now = DateTime.now();
  // On a fixed grid, so that every request returns the same readings.
  final newest = DateTime(
    now.year,
    now.month,
    now.day,
    now.hour,
    now.minute ~/ 5 * 5,
  );
  DateTime? time(String key) => query[key] == null
      ? null
      : DateTime.parse('${query[key]!.replaceFirst(' ', 'T')}Z');

  Object body;
  if (path.last == 'last.json') {
    body = entry(newest);
  } else if (path.length == 2) {
    body = {'id': id, 'url': 'https://example.com'};
  } else {
    final start = time('start');
    final end = time('end');
    final limit = int.parse(query['results'] ?? '100');
    final feeds = <Map<String, Object?>>[];
    for (var at = newest; feeds.length < limit; at = at.subtract(_step)) {
      if (start != null && at.isBefore(start)) break;
      if (end != null && at.isAfter(end)) continue;
      feeds.add(entry(at, status: query['status'] == 'true'));
    }
    body = {
      'channel': {
        'id': id,
        'name': channel.name,
        'description': channel.about,
        'updated_at': newest.toUtc().toIso8601String(),
        for (var i = 0; i < labels.length; i++) 'field${i + 1}': labels[i],
      },
      'feeds': feeds.reversed.toList(),
    };
  }
  return http.Response.bytes(
    utf8.encode(jsonEncode(body)),
    200,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );
}

class _MemoryStore implements CredentialStore {
  final _values = <String, String>{};

  @override
  Future<void> add(String reference, String value) async =>
      _values[reference] = value;

  @override
  Future<String?> read(String reference) async => _values[reference];

  @override
  Future<void> delete(String reference) async => _values.remove(reference);
}

/// Taps the topmost widget that shows [label] as text or tooltip.
Future<void> _tap(String label) async {
  Element? found;
  void visit(Element element) {
    final widget = element.widget;
    if (widget is Text && widget.data == label ||
        widget is Tooltip && widget.message == label) {
      found = element;
    }
    element.debugVisitOnstageChildren(visit);
  }

  for (var i = 0; i < 50 && found == null; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 100));
    WidgetsBinding.instance.rootElement!.visitChildren(visit);
  }
  if (found == null) throw StateError('Nothing to tap: $label');
  final box = found!.findRenderObject()! as RenderBox;
  final position = box.localToGlobal(box.size.center(Offset.zero));
  final view = WidgetsBinding.instance.platformDispatcher.views.first;
  final binding = GestureBinding.instance;
  binding.handlePointerEvent(
    PointerDownEvent(viewId: view.viewId, pointer: 1, position: position),
  );
  binding.handlePointerEvent(
    PointerUpEvent(viewId: view.viewId, pointer: 1, position: position),
  );
  await Future<void>.delayed(const Duration(milliseconds: 1200));
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  WidgetsApp.debugAllowBannerOverride = false;
  // simctl cannot pass arguments to Dart, so the script leaves them in the app's temporary folder.
  final request = File('${Directory.systemTemp.path}/shot');
  final [scene, theme] = request.readAsStringSync().trim().split(' ');

  const greenhouse = Channel(id: 9100001, serverUrl: _cloud, isPublic: true);
  // ignore: invalid_use_of_visible_for_testing_member
  SharedPreferences.setMockInitialValues({
    'themeMode': (theme == 'dark' ? ThemeMode.dark : ThemeMode.light).index,
    'pinnedFields': jsonEncode([
      for (final (id, field) in [
        (9100001, 1),
        (9100002, 1),
        (9100003, 1),
        (12, 1),
      ])
        {
          'serverUrl': id == 12 ? _selfHosted : _cloud,
          'channelId': id,
          'fieldId': field,
        },
    ]),
    'fieldChartSettings': jsonEncode({
      '$_cloud|${greenhouse.id}|1': {'showSum': false, 'decimals': 1},
    }),
  });
  final prefs = await SharedPreferences.getInstance();
  final channels = await ChannelStorage.secure(prefs, _MemoryStore());
  await channels.saveChannels([
    greenhouse.copyWith(name: 'Greenhouse'),
    const Channel(
      id: 9100002,
      serverUrl: _cloud,
      isPublic: true,
      name: 'Weather station',
    ),
    const Channel(
      id: 9100003,
      serverUrl: _cloud,
      isPublic: false,
      apiKey: 'SYNTHETICKEY0001',
      name: 'Living room',
    ),
    const Channel(
      id: 12,
      serverUrl: _selfHosted,
      isPublic: true,
      name: 'Workshop',
    ),
  ]);
  final settings = SettingsStorage(prefs);
  final fieldSettings = FieldSettingsStorage(prefs);
  final pins = PinnedFieldsStorage(prefs);

  runApp(
    App(
      api: ThingSpeakApi(MockClient((request) async => _answer(request))),
      channelStorage: channels,
      settingsStorage: settings,
      fieldSettingsStorage: fieldSettings,
      pinnedFieldsStorage: pins,
      channelSnapshotStorage: ChannelSnapshotStorage(prefs),
      backupService: BackupService(channels, settings, fieldSettings, pins),
    ),
  );
  await SchedulerBinding.instance.endOfFrame;
  for (final label in _scenes[scene]!) {
    await _tap(label);
  }
  await Future<void>.delayed(const Duration(seconds: 2));
  request.deleteSync();
}
