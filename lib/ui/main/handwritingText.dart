import 'dart:async';

import 'package:material_ui/material_ui.dart';

/// Schreibt "Be on Top" in Schreibschrift auf den Bildschirm.
///
/// Der Text wird mit einer Zickzack-Maske von links nach rechts aufgedeckt,
/// sodass es aussieht, als würde er von Hand geschrieben.
///
/// Voraussetzung: Die Schrift "MrDafoe" ist in der pubspec.yaml eingebunden.
class HandwritingText extends StatefulWidget {
  const HandwritingText({
    super.key,
    this.delay = const Duration(milliseconds: 300),
    this.duration = const Duration(milliseconds: 3200),
  });

  final Duration delay;
  final Duration duration;

  @override
  State<HandwritingText> createState() => _HandwritingTextState();
}

class _HandwritingTextState extends State<HandwritingText>
    with SingleTickerProviderStateMixin {
  static const double _fontSize = 64;
  static const double _pad = 16;
  static const double _zigzagStep = 13;
  static const Color _blue = Color(0xFF018EDE);

  late final AnimationController _controller;
  late final Animation<double> _progress;
  late final TextPainter _textPainter;
  late final Path _zigzag;
  late final double _zigzagLength;
  Timer? _timer;

  @override
  void initState() {
    super.initState();

    _textPainter = TextPainter(
      text: const TextSpan(
        text: 'Be on ',
        style: TextStyle(
          fontFamily: 'MrDafoe',
          fontSize: _fontSize,
          color: Colors.black,
        ),
        children: [
          TextSpan(text: 'Top', style: TextStyle(color: _blue)),
        ],
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    final top = _pad;
    final bottom = _pad + _textPainter.height;
    final x0 = _pad - 6;
    final x1 = _pad + _textPainter.width + 6;

    final path = Path()..moveTo(x0, bottom);
    var up = true;
    var x = x0;
    while (x < x1) {
      x += _zigzagStep;
      path.lineTo(x, up ? top : bottom);
      up = !up;
    }
    _zigzag = path;
    _zigzagLength = path.computeMetrics().first.length;

    _controller = AnimationController(vsync: this, duration: widget.duration);
    _progress = CurvedAnimation(
      parent: _controller,
      curve: const Cubic(.4, .1, .3, 1),
    );
    _timer = Timer(widget.delay, _controller.forward);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    _textPainter.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = Size(
      _textPainter.width + 2 * _pad,
      _textPainter.height + 2 * _pad,
    );

    return Semantics(
      label: 'Be on Top',
      child: ExcludeSemantics(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: CustomPaint(
            size: size,
            painter: _HandwritingPainter(
              textPainter: _textPainter,
              zigzag: _zigzag,
              zigzagLength: _zigzagLength,
              progress: _progress,
              pad: _pad,
            ),
          ),
        ),
      ),
    );
  }
}

class _HandwritingPainter extends CustomPainter {
  _HandwritingPainter({
    required this.textPainter,
    required this.zigzag,
    required this.zigzagLength,
    required this.progress,
    required this.pad,
  }) : super(repaint: progress);

  final TextPainter textPainter;
  final Path zigzag;
  final double zigzagLength;
  final Animation<double> progress;
  final double pad;

  @override
  void paint(Canvas canvas, Size size) {
    final t = progress.value;
    if (t <= 0) return;

    final textOffset = Offset(pad, pad);

    // Fertig geschrieben: Text ohne Maske zeichnen.
    if (t >= 1) {
      textPainter.paint(canvas, textOffset);
      return;
    }

    final rect = Offset.zero & size;
    final revealed = zigzag.computeMetrics().first.extractPath(
      0,
      zigzagLength * t,
    );

    // Äußere Ebene: der Text. Innere Ebene mit dstIn: nur dort sichtbar,
    // wo der Zickzack-Strich bereits "geschrieben" wurde.
    canvas.saveLayer(rect, Paint());
    textPainter.paint(canvas, textOffset);

    canvas.saveLayer(rect, Paint()..blendMode = BlendMode.dstIn);
    canvas.drawPath(
      revealed,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = textPainter.height * 0.42
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.butt
        ..color = Colors.white,
    );
    canvas.restore();
    canvas.restore();
  }

  @override
  bool shouldRepaint(_HandwritingPainter oldDelegate) =>
      oldDelegate.textPainter != textPainter ||
          oldDelegate.zigzag != zigzag ||
          oldDelegate.progress != progress;
}