import 'package:be_on_top/businesslayer/peakProvider.dart';
import 'package:be_on_top/domainlayer/peakEntry.dart';
import 'package:be_on_top/domainlayer/overpassPeak.dart';
import 'package:be_on_top/state/peak/peakEvent.dart';
import 'package:dio/dio.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class PeakState {
  const PeakState({
    this.selectedTab = PeakEntryTab.own,
    this.entries = const [],
    this.isLoading = false,
    this.errorMessage,
    this.nearbyPeaks = const [],
    this.isLoadingNearbyPeaks = false,
    this.nearbyPeaksError,
  });

  final PeakEntryTab selectedTab;
  final List<PeakEntry> entries;
  final bool isLoading;
  final String? errorMessage;
  final List<OverpassPeak> nearbyPeaks;
  final bool isLoadingNearbyPeaks;
  final String? nearbyPeaksError;

  PeakState copyWith({
    PeakEntryTab? selectedTab,
    List<PeakEntry>? entries,
    bool? isLoading,
    String? errorMessage,
    bool clearError = false,
    List<OverpassPeak>? nearbyPeaks,
    bool? isLoadingNearbyPeaks,
    String? nearbyPeaksError,
    bool clearNearbyPeaksError = false,
  }) => PeakState(
    selectedTab: selectedTab ?? this.selectedTab,
    entries: entries ?? this.entries,
    isLoading: isLoading ?? this.isLoading,
    errorMessage: clearError ? null : errorMessage ?? this.errorMessage,
    nearbyPeaks: nearbyPeaks ?? this.nearbyPeaks,
    isLoadingNearbyPeaks: isLoadingNearbyPeaks ?? this.isLoadingNearbyPeaks,
    nearbyPeaksError: clearNearbyPeaksError
        ? null
        : nearbyPeaksError ?? this.nearbyPeaksError,
  );
}

class PeakBloc extends Bloc<PeakEvent, PeakState> {
  PeakBloc({required PeakDataSource dataSource})
    : _dataSource = dataSource,
      super(const PeakState()) {
    on<PeakTabSelected>(_onTabSelected);
    on<PeakRefreshRequested>(_onRefreshRequested);
    on<PeakNearbyPeaksRequested>(_onNearbyPeaksRequested);
    add(const PeakTabSelected(PeakEntryTab.own));
  }

  final PeakDataSource _dataSource;
  int _requestId = 0;
  int _nearbyPeaksRequestId = 0;

  Future<void> _onTabSelected(
    PeakTabSelected event,
    Emitter<PeakState> emit,
  ) async {
    emit(
      state.copyWith(
        selectedTab: event.tab,
        entries: const [],
        isLoading: true,
        clearError: true,
      ),
    );
    await _loadEntries(event.tab, emit);
  }

  Future<void> _onRefreshRequested(
    PeakRefreshRequested event,
    Emitter<PeakState> emit,
  ) async {
    emit(state.copyWith(isLoading: true, clearError: true));
    await _loadEntries(state.selectedTab, emit);
  }

  Future<void> _onNearbyPeaksRequested(
    PeakNearbyPeaksRequested event,
    Emitter<PeakState> emit,
  ) async {
    final requestId = ++_nearbyPeaksRequestId;
    emit(
      state.copyWith(
        nearbyPeaks: const [],
        isLoadingNearbyPeaks: true,
        clearNearbyPeaksError: true,
      ),
    );
    try {
      final peaks = await _dataSource.loadNearbyPeaks(
        latitude: event.latitude,
        longitude: event.longitude,
        radiusMeters: event.radiusMeters,
      );
      if (requestId != _nearbyPeaksRequestId || isClosed) return;
      emit(
        state.copyWith(
          nearbyPeaks: peaks,
          isLoadingNearbyPeaks: false,
          clearNearbyPeaksError: true,
        ),
      );
    } on Exception catch (error) {
      if (requestId != _nearbyPeaksRequestId || isClosed) return;
      emit(
        state.copyWith(
          isLoadingNearbyPeaks: false,
          nearbyPeaksError: 'Gipfel konnten nicht geladen werden: $error',
        ),
      );
    }
  }

  bool isWithinFiveMetersOfPeak(double latitude, double longitude) {
    return _dataSource.isWithinFiveMetersOfPeak(latitude, longitude);
  }

  Future<void> _loadEntries(PeakEntryTab tab, Emitter<PeakState> emit) async {
    final requestId = ++_requestId;
    try {
      final entries = await _dataSource.loadEntries(tab);
      if (requestId != _requestId || isClosed) return;
      emit(
        state.copyWith(
          selectedTab: tab,
          entries: entries,
          isLoading: false,
          clearError: true,
        ),
      );
    } on Exception catch (error) {
      if (requestId != _requestId || isClosed) return;
      emit(
        state.copyWith(
          isLoading: false,
          errorMessage:
              error is DioException &&
                  error.response?.statusCode == 401 &&
                  tab == PeakEntryTab.own
              ? 'Bitte anmelden, um eigene Gipfelbucheinträge zu sehen.'
              : 'Gipfelbucheinträge konnten nicht geladen werden: $error',
        ),
      );
    }
  }
}
