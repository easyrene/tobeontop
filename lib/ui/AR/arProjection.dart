import 'dart:math' as math;
import 'dart:ui';

import 'package:be_on_top/state/ar/arstate.dart';

const _earthRadiusMeters = 6371000.0;
const _nearPlaneMeters = 1.0;

/// Default pose is sensor-based. A future visual pose can supply corrected
/// coordinates, altitude in the outdoor data's datum, and true-north attitude.
class ArCameraPose {
  const ArCameraPose({
    required this.latitude,
    required this.longitude,
    required this.attitude,
    this.elevationMeters,
  });

  final double latitude;
  final double longitude;
  final double? elevationMeters;
  final ArAttitude attitude;
}

class ArProjector {
  ArProjector({
    required this.size,
    required this.pose,
    required Size portraitPreview,
    double verticalFovDegrees = 65,
  }) : _focalLengthPx = math.max(
         size.width / portraitPreview.width,
         size.height / portraitPreview.height,
       ) * portraitPreview.height / (2 * math.tan(verticalFovDegrees * math.pi / 360));

  final Size size;
  final ArCameraPose pose;
  final double _focalLengthPx;

  ArVec3 localPoint(double latitude, double longitude, double? elevationMeters) {
    final deltaLon = (longitude - pose.longitude + 540) % 360 - 180;
    final north = (latitude - pose.latitude) * math.pi / 180 * _earthRadiusMeters;
    final east = deltaLon * math.pi / 180 * _earthRadiusMeters *
        math.cos((pose.latitude + latitude) * math.pi / 360);
    final originHeight = pose.elevationMeters;
    final up = (originHeight != null && elevationMeters != null
        ? elevationMeters - originHeight
        : -1.6) - (east * east + north * north) / (2 * _earthRadiusMeters);
    return ArVec3(east, north, up);
  }

  ArVec3 cameraPoint(ArVec3 local) {
    final point = pose.attitude.worldToDevice(local.x, local.y, local.z);
    return ArVec3(point.x, point.y, -point.z);
  }

  Offset? visiblePoint(ArVec3 local) {
    final point = cameraPoint(local);
    if (point.z < _nearPlaneMeters) return null;
    final screen = _toScreen(point);
    return (Offset.zero & size).contains(screen) ? screen : null;
  }

  ArProjectedSegment? visibleSegment(ArVec3 a, ArVec3 b) {
    final start = cameraPoint(a);
    final end = cameraPoint(b);
    var low = 0.0;
    var high = 1.0;

    // Clip in camera space before the perspective divide. A line can cross
    // the entire view even if neither of its vertices is visible.
    bool clip(double from, double to) {
      if (from < 0 && to < 0) return false;
      if (from < 0) low = math.max(low, from / (from - to));
      if (to < 0) high = math.min(high, from / (from - to));
      return low <= high;
    }

    final halfWidth = size.width / (2 * _focalLengthPx);
    final halfHeight = size.height / (2 * _focalLengthPx);
    if (!clip(start.z - _nearPlaneMeters, end.z - _nearPlaneMeters) ||
        !clip(start.z * halfWidth + start.x, end.z * halfWidth + end.x) ||
        !clip(start.z * halfWidth - start.x, end.z * halfWidth - end.x) ||
        !clip(start.z * halfHeight + start.y, end.z * halfHeight + end.y) ||
        !clip(start.z * halfHeight - start.y, end.z * halfHeight - end.y)) {
      return null;
    }
    final clippedStart = start + (end - start) * low;
    final clippedEnd = start + (end - start) * high;
    return ArProjectedSegment(
      start: _toScreen(clippedStart),
      end: _toScreen(clippedEnd),
      startDepth: clippedStart.z,
      endDepth: clippedEnd.z,
      localStart: a + (b - a) * low,
      localEnd: a + (b - a) * high,
    );
  }

  Offset _toScreen(ArVec3 c) => Offset(
    size.width / 2 + _focalLengthPx * c.x / c.z,
    size.height / 2 - _focalLengthPx * c.y / c.z,
  );
}

class ArProjectedSegment {
  const ArProjectedSegment({
    required this.start,
    required this.end,
    required this.startDepth,
    required this.endDepth,
    required this.localStart,
    required this.localEnd,
  });

  final Offset start;
  final Offset end;
  final double startDepth;
  final double endDepth;
  final ArVec3 localStart;
  final ArVec3 localEnd;

  (Offset, ArVec3) closestTo(Offset target) {
    final delta = end - start;
    final relative = target - start;
    final fraction = delta.distanceSquared == 0 ? 0.0 :
        ((relative.dx * delta.dx + relative.dy * delta.dy) / delta.distanceSquared)
            .clamp(0.0, 1.0).toDouble();
    final perspectiveFraction = fraction * startDepth /
        ((1 - fraction) * endDepth + fraction * startDepth);
    return (start + delta * fraction, localStart + (localEnd - localStart) * perspectiveFraction);
  }
}
