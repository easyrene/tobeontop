// social_media_share.dart
//
// pubspec.yaml:
//   dependencies:
//     share_plus: ^11.0.0
//     url_launcher: ^6.3.0
//     path_provider: ^2.1.0
//
// AndroidManifest.xml (für canLaunchUrl / App-Erkennung):
//   <queries>
//     <package android:name="com.whatsapp" />
//     <package android:name="com.whatsapp.w4b" />
//     <package android:name="org.telegram.messenger" />
//     <package android:name="com.facebook.katana" />
//     <package android:name="com.facebook.orca" />
//     <intent><action android:name="android.intent.action.VIEW"/><data android:scheme="https"/></intent>
//     <intent><action android:name="android.intent.action.SENDTO"/><data android:scheme="mailto"/></intent>
//     <intent><action android:name="android.intent.action.SENDTO"/><data android:scheme="sms"/></intent>
//   </queries>
//
// iOS Info.plist (nur nötig, falls canLaunchUrl mit App-Schemes genutzt wird):
//   <key>LSApplicationQueriesSchemes</key>
//   <array>
//     <string>whatsapp</string><string>tg</string><string>fb-messenger</string>
//     <string>viber</string><string>mailto</string><string>sms</string>
//   </array>

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

/// Plattformen, für die ein Link direkt geteilt werden kann.
enum SocialPlatform {
  whatsapp,
  telegram,
  facebook,
  messenger,
  x,
  threads,
  bluesky,
  linkedin,
  reddit,
  pinterest,
  viber,
  email,
  sms,
}

/// Inhalt, der geteilt werden soll.
class ShareContent {
  /// Text/Beschreibung (z. B. "Ternberg Radrunde · 42,3 km").
  final String text;

  /// Öffentliche URL der Route (Seite mit Open-Graph-Tags).
  final String? url;

  /// Titel (E-Mail-Betreff, Reddit-Titel).
  final String? title;

  /// Hashtags ohne '#', z. B. ['radfahren', 'gps'].
  final List<String> hashtags;

  /// Öffentliche Bild-URL (nur für Pinterest zwingend nötig).
  final String? imageUrl;

  const ShareContent({
    required this.text,
    this.url,
    this.title,
    this.hashtags = const [],
    this.imageUrl,
  });

  /// Text + URL in einem String (für Plattformen ohne getrenntes URL-Feld).
  String get combined {
    final tags = hashtags.isEmpty ? '' : '\n${hashtags.map((h) => '#$h').join(' ')}';
    final link = (url == null || url!.isEmpty) ? '' : '\n$url';
    return '$text$link$tags';
  }
}

class SocialMediaShare {
  SocialMediaShare._();

  // ---------------------------------------------------------------------------
  // Konfiguration
  // ---------------------------------------------------------------------------

  /// Basis-URL deiner Web-Seite für öffentliche Routen.
  static const String routeBaseUrl = 'https://deinedomain.at/routen';

  /// Baut die öffentliche URL einer Route. Besser einen zufälligen Token
  /// statt der internen Datenbank-ID verwenden.
  static String routeUrl(String routeIdOrToken) => '$routeBaseUrl/$routeIdOrToken';

  // ---------------------------------------------------------------------------
  // Komfort-Methode für Routen
  // ---------------------------------------------------------------------------

  /// Teilt eine Route als Link über die gewählte Plattform.
  static Future<bool> shareRoute({
    required SocialPlatform platform,
    required String routeIdOrToken,
    required String name,
    double? distanceKm,
    int? ascentMeters,
    List<String> hashtags = const [],
    String? previewImageUrl,
    Rect? sharePositionOrigin,
  }) {
    final parts = <String>[name];
    if (distanceKm != null) parts.add('${distanceKm.toStringAsFixed(1)} km');
    if (ascentMeters != null) parts.add('$ascentMeters Hm');

    return shareLink(
      platform,
      ShareContent(
        text: parts.join(' · '),
        url: routeUrl(routeIdOrToken),
        title: name,
        hashtags: hashtags,
        imageUrl: previewImageUrl,
      ),
      sharePositionOrigin: sharePositionOrigin,
    );
  }

  // ---------------------------------------------------------------------------
  // Link teilen (direkt zu einer Plattform)
  // ---------------------------------------------------------------------------

  /// Öffnet die Teilen-Funktion der Plattform. Schlägt das fehl (App fehlt,
  /// Schema nicht verfügbar), wird auf das System-Teilen-Menü zurückgegriffen.
  /// Gibt true zurück, wenn der Teilen-Dialog geöffnet werden konnte.
  static Future<bool> shareLink(
      SocialPlatform platform,
      ShareContent content, {
        Rect? sharePositionOrigin,
      }) async {
    final uri = _buildUri(platform, content);
    if (uri != null) {
      final ok = await _launch(uri);
      if (ok) return true;
    }
    // Fallback: System-Teilen-Menü
    await shareViaSystem(content, sharePositionOrigin: sharePositionOrigin);
    return false;
  }

  static Uri? _buildUri(SocialPlatform platform, ShareContent c) {
    final text = Uri.encodeComponent(c.text);
    final combined = Uri.encodeComponent(c.combined);
    final url = c.url == null ? null : Uri.encodeComponent(c.url!);
    final tags = c.hashtags.join(',');

    switch (platform) {
      case SocialPlatform.whatsapp:
      // Funktioniert mit WhatsApp und WhatsApp Business, Fallback im Browser.
        return Uri.parse('https://wa.me/?text=$combined');

      case SocialPlatform.telegram:
        return Uri.parse(
          'https://t.me/share/url?url=${url ?? ''}&text=$text',
        );

      case SocialPlatform.facebook:
      // Facebook übernimmt nur die URL; Text ignoriert Facebook.
        if (url == null) return null;
        return Uri.parse('https://www.facebook.com/sharer/sharer.php?u=$url');

      case SocialPlatform.messenger:
      // Ohne eigene Facebook-App-ID gibt es nur das App-Scheme.
        if (url == null) return null;
        return Uri.parse('fb-messenger://share/?link=$url');

      case SocialPlatform.x:
        final buf = StringBuffer('https://x.com/intent/post?text=$text');
        if (url != null) buf.write('&url=$url');
        if (tags.isNotEmpty) buf.write('&hashtags=${Uri.encodeComponent(tags)}');
        return Uri.parse(buf.toString());

      case SocialPlatform.threads:
        return Uri.parse('https://www.threads.net/intent/post?text=$combined');

      case SocialPlatform.bluesky:
        return Uri.parse('https://bsky.app/intent/compose?text=$combined');

      case SocialPlatform.linkedin:
      // LinkedIn übernimmt nur die URL (Vorschau aus Open-Graph-Tags).
        if (url == null) return null;
        return Uri.parse('https://www.linkedin.com/sharing/share-offsite/?url=$url');

      case SocialPlatform.reddit:
        if (url == null) return null;
        final title = Uri.encodeComponent(c.title ?? c.text);
        return Uri.parse('https://www.reddit.com/submit?url=$url&title=$title');

      case SocialPlatform.pinterest:
      // Pinterest verlangt zwingend ein Bild (öffentliche URL).
        if (url == null || c.imageUrl == null) return null;
        final media = Uri.encodeComponent(c.imageUrl!);
        return Uri.parse(
          'https://pinterest.com/pin/create/button/?url=$url&media=$media&description=$text',
        );

      case SocialPlatform.viber:
        return Uri.parse('viber://forward?text=$combined');

      case SocialPlatform.email:
        return Uri(
          scheme: 'mailto',
          queryParameters: {
            'subject': c.title ?? c.text,
            'body': c.combined,
          },
        );

      case SocialPlatform.sms:
      // iOS erwartet "sms:&body=", Android "sms:?body=".
        final sep = (!kIsWeb && Platform.isIOS) ? '&' : '?';
        return Uri.parse('sms:${sep}body=$combined');
    }
  }

  static Future<bool> _launch(Uri uri) async {
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }

  // ---------------------------------------------------------------------------
  // System-Teilen-Menü (erreicht auch Instagram, Snapchat, TikTok, Signal, ...)
  // ---------------------------------------------------------------------------

  /// Öffnet das Teilen-Menü des Betriebssystems mit Text und Link.
  static Future<void> shareViaSystem(
      ShareContent content, {
        Rect? sharePositionOrigin,
      }) async {
    await SharePlus.instance.share(
      ShareParams(
        text: content.combined,
        subject: content.title,
        sharePositionOrigin: sharePositionOrigin,
      ),
    );
  }

  /// Teilt eine Bilddatei (PNG/JPG) über das System-Teilen-Menü.
  /// Hinweis: Facebook ignoriert dabei den Text, WhatsApp zeigt ihn als
  /// Bildunterschrift an.
  static Future<void> shareImageFile(
      String imagePath, {
        String? text,
        String? subject,
        Rect? sharePositionOrigin,
      }) async {
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(imagePath)],
        text: text,
        subject: subject,
        sharePositionOrigin: sharePositionOrigin,
      ),
    );
  }

  /// Rendert ein Widget (z. B. die Karte mit dem Track) als PNG und teilt es.
  /// Das Widget muss mit `RepaintBoundary(key: boundaryKey, ...)` umhüllt sein.
  static Future<void> shareWidgetAsImage(
      GlobalKey boundaryKey, {
        String? text,
        String? subject,
        double pixelRatio = 3,
        Rect? sharePositionOrigin,
      }) async {
    final path = await renderWidgetToPng(boundaryKey, pixelRatio: pixelRatio);
    await shareImageFile(
      path,
      text: text,
      subject: subject,
      sharePositionOrigin: sharePositionOrigin,
    );
  }

  /// Speichert ein RepaintBoundary als PNG im Temp-Ordner und gibt den Pfad zurück.
  static Future<String> renderWidgetToPng(
      GlobalKey boundaryKey, {
        double pixelRatio = 3,
        String fileName = 'route.png',
      }) async {
    final ctx = boundaryKey.currentContext;
    if (ctx == null) {
      throw StateError('RepaintBoundary nicht gefunden (Key nicht im Widget-Baum).');
    }
    final boundary = ctx.findRenderObject() as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: pixelRatio);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    if (data == null) throw StateError('Bild konnte nicht erzeugt werden.');

    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/$fileName');
    await file.writeAsBytes(data.buffer.asUint8List(), flush: true);
    return file.path;
  }

  /// Teilt eine GPX-Datei (z. B. an WhatsApp, Telegram, E-Mail).
  static Future<void> shareGpxFile(
      String gpxPath, {
        String? text,
        String? subject,
        Rect? sharePositionOrigin,
      }) async {
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(gpxPath, mimeType: 'application/gpx+xml')],
        text: text,
        subject: subject,
        sharePositionOrigin: sharePositionOrigin,
      ),
    );
  }

  /// Teilt GPX-Inhalt als Text, indem zuerst eine temporäre .gpx-Datei erzeugt wird.
  static Future<void> shareGpxString(
      String gpxXml, {
        String fileName = 'route.gpx',
        String? text,
        String? subject,
        Rect? sharePositionOrigin,
      }) async {
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/$fileName');
    await file.writeAsString(gpxXml, flush: true);
    await shareGpxFile(
      file.path,
      text: text,
      subject: subject,
      sharePositionOrigin: sharePositionOrigin,
    );
  }

  // ---------------------------------------------------------------------------
  // Sonstiges
  // ---------------------------------------------------------------------------

  /// Kopiert den Link in die Zwischenablage ("Link kopieren"-Button).
  static Future<void> copyLink(String url) =>
      Clipboard.setData(ClipboardData(text: url));

  /// Rechteck des Buttons, von dem aus geteilt wird. Auf dem iPad ist das
  /// für das Teilen-Menü zwingend nötig.
  static Rect? originFrom(BuildContext context) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  /// Plattformen, die sich sinnvoll in einer Auswahl anzeigen lassen.
  static String labelOf(SocialPlatform p) {
    switch (p) {
      case SocialPlatform.whatsapp:
        return 'WhatsApp';
      case SocialPlatform.telegram:
        return 'Telegram';
      case SocialPlatform.facebook:
        return 'Facebook';
      case SocialPlatform.messenger:
        return 'Messenger';
      case SocialPlatform.x:
        return 'X';
      case SocialPlatform.threads:
        return 'Threads';
      case SocialPlatform.bluesky:
        return 'Bluesky';
      case SocialPlatform.linkedin:
        return 'LinkedIn';
      case SocialPlatform.reddit:
        return 'Reddit';
      case SocialPlatform.pinterest:
        return 'Pinterest';
      case SocialPlatform.viber:
        return 'Viber';
      case SocialPlatform.email:
        return 'E-Mail';
      case SocialPlatform.sms:
        return 'SMS';
    }
  }
}

// -----------------------------------------------------------------------------
// Beispiele
// -----------------------------------------------------------------------------
//
// Link an WhatsApp:
//   await SocialMediaShare.shareRoute(
//     platform: SocialPlatform.whatsapp,
//     routeIdOrToken: 'a8f3k29x',
//     name: 'Ternberg Radrunde',
//     distanceKm: 42.3,
//     ascentMeters: 610,
//     hashtags: ['radfahren'],
//   );
//
// System-Menü (erreicht auch Instagram, Snapchat, Signal, ...):
//   await SocialMediaShare.shareViaSystem(
//     ShareContent(text: 'Meine Route', url: SocialMediaShare.routeUrl('a8f3k29x')),
//     sharePositionOrigin: SocialMediaShare.originFrom(context),
//   );
//
// Karte als Bild:
//   final mapKey = GlobalKey();
//   // RepaintBoundary(key: mapKey, child: FlutterMapView(...))
//   await SocialMediaShare.shareWidgetAsImage(mapKey, text: 'Meine Route');
//
// GPX senden:
//   await SocialMediaShare.shareGpxFile(gpxPfad, text: 'Route als GPX');
/*Instagram, TikTok und Snapchat haben keinen Link-Share ohne eigenes SDK und App-Registrierung. Sie sind nur über shareViaSystem oder shareImageFile erreichbar, der Nutzer wählt die App dort selbst.
Facebook und LinkedIn übernehmen nur die URL, der Text wird ignoriert. Die Vorschau kommt von den Open-Graph-Tags deiner Web-Seite.
Pinterest braucht zwingend eine öffentliche Bild-URL (imageUrl), sonst wird der Aufruf übersprungen und das System-Menü geöffnet.
Messenger funktioniert nur, wenn die App installiert ist.
Bei share_plus 10.x statt 11.x musst du SharePlus.instance.share(ShareParams(...)) durch Share.share(...) bzw. Share.shareXFiles(...) ersetzen.*/
