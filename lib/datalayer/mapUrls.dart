enum MapSource { beOnTop, openStreetMap, custom }

class MapUrls {
  static const String openStreetMap =
      'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
  static const String beOnTopMap =
      'http://212.227.170.15/styles/cycle/{z}/{x}/{y}.png';

  static String urlFor(MapSource source, {String customUrl = ''}) {
    switch (source) {
      case MapSource.beOnTop:
        return beOnTopMap;
      case MapSource.openStreetMap:
        return openStreetMap;
      case MapSource.custom:
        final url = customUrl.trim();
        return url.isEmpty ? '' : url;
    }
  }
}
