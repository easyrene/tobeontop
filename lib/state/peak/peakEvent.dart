import 'package:be_on_top/businesslayer/peakProvider.dart';

const double defaultPeakSearchRadiusMeters = 10000;

abstract class PeakEvent {
  const PeakEvent();
}

class PeakTabSelected extends PeakEvent {
  const PeakTabSelected(this.tab);

  final PeakEntryTab tab;
}

class PeakRefreshRequested extends PeakEvent {
  const PeakRefreshRequested();
}

class PeakNearbyPeaksRequested extends PeakEvent {
  const PeakNearbyPeaksRequested({
    required this.latitude,
    required this.longitude,
    this.radiusMeters = defaultPeakSearchRadiusMeters,
  });

  final double latitude;
  final double longitude;
  final double radiusMeters;
}