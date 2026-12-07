import 'package:be_on_top/state/map/mapBloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mapsforge_flutter_core/model.dart';
import 'package:mapsforge_flutter_mapfile/mapfile.dart';
import 'package:mapsforge_flutter_rendertheme/rendertheme.dart';


class MapsforgeMapView extends StatelessWidget{
  /// Pfad zu deiner lokalen .map-Datei (z. B. von OpenAndroMaps),
  /// z. B. "${appDocumentsDir}/deine-region.map".
  final String offlineMapFilePath;

  /// Asset-Pfad zum Render-Theme (z. B. das mitgelieferte defaultrender.xml,
  /// oder ein entpacktes OpenAndroMaps "Elevate"-Theme).
  final String offlineThemeAssetPath;

  final double initialLat;
  final double initialLon;
  final int initialZoom;

  const MapsforgeMapView({
    super.key,
    required this.offlineMapFilePath,
    this.offlineThemeAssetPath = 'assets/render_themes/defaultrender.xml',
    this.initialLat = 48.2082,
    this.initialLon = 16.3738,
    this.initialZoom = 13,
  });

  @override
  Widget build(BuildContext context) {
    // TODO: implement build
    return Scaffold();
  }

  /*@override
  State<MapsforgeMapView> createState() => _MapsforgeMapViewState();

  @override
  Widget build(BuildContext context) {
    // TODO: implement build
    throw UnimplementedError();
  }
}

class _MapsforgeMapViewState extends State<MapsforgeMapView> {
  late final DisplayModel _displayModel;

  MapMode? _builtForMode;
  Future<MapModel>? _mapModelFuture;
  Future<ViewModel>? _viewModelFuture;

  @override
  void initState() {
    super.initState();
    _displayModel = DisplayModel(deviceScaleFactor: 1.0, maxZoomLevel: 20);
  }

  void _rebuildModelsIfNeeded(MapMode mode) {
    if (_builtForMode == mode) return;
    _builtForMode = mode;
    _mapModelFuture = _createMapModel(mode);
    _viewModelFuture = _createViewModel();
  }

  Future<MapModel> _createMapModel(MapMode mode) async {
    final JobRenderer renderer = mode == MapMode.online
        ? OnlineRenderer(
      urlTemplate: kTileUrlTemplate,
      httpHeaders: const {'User-Agent': kUserAgent},
    )
        : await _createOfflineRenderer();

    final TileBitmapCache bitmapCache =
    await FileTileBitmapCache.create(renderer.getRenderKey());

    return MapModel(
      displayModel: _displayModel,
      renderer: renderer,
      tileBitmapCache: bitmapCache,
    );
  }

  Future<JobRenderer> _createOfflineRenderer() async {
    // Liest die .map-Datei direkt vom Gerätespeicher - kein Netzwerk nötig.
    final mapFile = await MapFile.from(widget.offlineMapFilePath, null, null);

    final renderThemeBuilder = RenderThemeBuilder();
    final themeXml = await rootBundle.loadString(widget.offlineThemeAssetPath);
    renderThemeBuilder.parseXml(_displayModel, themeXml);
    final renderTheme = renderThemeBuilder.build();

    return MapDataStoreRenderer(mapFile, renderTheme, true);
  }

  Future<ViewModel> _createViewModel() async {
    final viewModel = ViewModel(displayModel: _displayModel);
    viewModel.setMapViewPosition(widget.initialLat, widget.initialLon);
    viewModel.setZoomLevel(widget.initialZoom);
    return viewModel;
  }

  @override
  Widget build(BuildContext context) {
    final mode = context.select((MapBloc bloc) => bloc.state.mode);
    _rebuildModelsIfNeeded(mode);

    return MapviewWidget(
      // Erzwingt einen sauberen Neuaufbau des Widgetbaums beim Online/
      // Offline-Wechsel, statt Renderer/Modelle "unter der Hand" zu tauschen.
      key: ValueKey(mode),
      displayModel: _displayModel,
      createMapModel: () => _mapModelFuture!,
      createViewModel: () => _viewModelFuture!,
    );
  }*/
}