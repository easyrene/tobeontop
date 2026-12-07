import 'dart:io';
import 'dart:math' as math;

import 'package:be_on_top/businesslayer/gps/gpsFusionService.dart';
import 'package:be_on_top/businesslayer/calculator.dart';
import 'package:be_on_top/domainlayer/fustionUpdate.dart';
import 'package:be_on_top/state/map/mapBloc.dart';
import 'package:be_on_top/state/map/mapNavigationEvent.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xml/xml.dart';
// + deine Imports: MapBloc, FusionUpdate, Calculator, SwitchRecording ...

typedef GpxPoint = ({double lat, double lon, double ele, DateTime? time});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('GPS Test', () async {
    final bloc = MapBloc();

    final pts = parseGpxString(
      File('assets/mock/track2.gpx').readAsStringSync(),
      every: 1,
    );
    expect(pts, isNotEmpty);

    var id = 1;
    var simTimeMs = DateTime.now().millisecondsSinceEpoch;

    FusionUpdate build(int i) {
      final cur = pts[i];
      var dtMs = 1000;
      var speed = 0.0;
      var bearing = 0.0;

      if (i > 0) {
        final prev = pts[i - 1];
        if (cur.time != null && prev.time != null) {
          final d = cur.time!.difference(prev.time!).inMilliseconds;
          if (d > 0) dtMs = d;
        }
        final dist = Calculator.horizontalDistance(
            cur.lat, cur.lon, prev.lat, prev.lon);
        speed = dist / (dtMs / 1000.0);
        bearing = _bearingRadians(prev.lat, prev.lon, cur.lat, cur.lon);
        simTimeMs += dtMs;
      }

      return FusionUpdate(
        id: id++,
        lat: cur.lat,
        lon: cur.lon,
        time: simTimeMs,
        speedMps: speed,
        alt: cur.ele,
        yawRadians: bearing,
        horizontalAccuracyMeters: 5.0,
        heading: _radiansToDegrees(bearing),
        isGpsUpdate: true,
        originalGpsLatitude: cur.lat,
        originalGpsLongitude: cur.lon,
        originalGpsAltitudeMeters: cur.ele,
        originalGpsBearingRadians: bearing,
        originalGpsSpeedMps: speed,
      );
    }

    // 1. Erstes Update, damit currentPosition gesetzt ist
    bloc.updatePosition(build(0));
    await pumpEventQueue();

    // 2. Aufzeichnung starten (braucht currentPosition)
    bloc.add(SwitchRecording()); // ggf. Parameter anpassen
    await pumpEventQueue();
    expect(bloc.state.isRecording, isTrue);

    // 3. Restliche Punkte
    for (var i = 1; i < pts.length; i++) {
      bloc.updatePosition(build(i));
    }
    await pumpEventQueue(times: pts.length + 50);

    final s = bloc.state.routeStats;
    print('distance=${s.totalDistance.toStringAsFixed(1)} '
        'ascent=${s.totalAscent.toStringAsFixed(1)} '
        'descent=${s.totalDescent.toStringAsFixed(1)} '
      'maxheight=${s.highestPoint.toStringAsFixed((1))} '
    'minheight=${s.lowestPoint.toStringAsFixed(1)} '
    'maxspeed=${s.maxSpeed} '
    'minspeed=${s.minSpeed} '
    'avgspeed=${s.avgSpeed} '
       'points=${bloc.state.recordedRoutePoints.length}'
    );

    // Erwartete Werte aus deiner GPX anpassen
    // expect(s.totalDistance, closeTo(2000, 100));
    // expect(s.totalDescent, closeTo(5, 5));

    await bloc.close();
  });
}

double _radiansToDegrees(double radians) {
  final degrees = radians * 180.0 / math.pi;
  final normalized = degrees % 360.0;
  return normalized < 0 ? normalized + 360.0 : normalized;
}

double _bearingRadians(double lat1, double lon1, double lat2, double lon2) {
  final p1 = lat1 * math.pi / 180, p2 = lat2 * math.pi / 180;
  final dl = (lon2 - lon1) * math.pi / 180;
  final y = math.sin(dl) * math.cos(p2);
  final x = math.cos(p1) * math.sin(p2) -
      math.sin(p1) * math.cos(p2) * math.cos(dl);
  return math.atan2(y, x);
}

List<GpxPoint> parseGpxString(String content, {int every = 1}) {
  final doc = XmlDocument.parse(content);
  var nodes = doc.findAllElements('trkpt').toList();
  if (nodes.isEmpty) nodes = doc.findAllElements('rtept').toList();

  final result = <GpxPoint>[];
  for (var i = 0; i < nodes.length; i += every) {
    final n = nodes[i];
    final ele = n.getElement('ele')?.innerText;
    final time = n.getElement('time')?.innerText;
    result.add((
    lat: double.parse(n.getAttribute('lat')!),
    lon: double.parse(n.getAttribute('lon')!),
    ele: ele == null ? 0.0 : double.tryParse(ele) ?? 0.0,
    time: time == null ? null : DateTime.tryParse(time),
    ));
  }
  return result;
}