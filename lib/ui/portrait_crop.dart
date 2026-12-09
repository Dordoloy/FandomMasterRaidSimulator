import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Returns a square PNG, or null when the user cancels.
Future<Uint8List?> cropPortrait(BuildContext context, Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  final frame = await codec.getNextFrame();
  codec.dispose();
  if (!context.mounted) {
    frame.image.dispose();
    return null;
  }
  try {
    return await showDialog<Uint8List>(
      context: context,
      builder: (_) => _PortraitCropDialog(image: frame.image),
    );
  } finally {
    frame.image.dispose();
  }
}

class _PortraitCropDialog extends StatefulWidget {
  const _PortraitCropDialog({required this.image});
  final ui.Image image;

  @override
  State<_PortraitCropDialog> createState() => _PortraitCropDialogState();
}

class _PortraitCropDialogState extends State<_PortraitCropDialog> {
  double zoom = 1;
  Offset offset = Offset.zero;
  bool saving = false;

  // Offset is expressed as a fraction of the square's side.
  Offset clampOffset(Offset value, double scale) {
    final image = widget.image;
    final base = 1 / (image.width < image.height ? image.width : image.height);
    final maxX = (image.width * base * scale - 1) / 2;
    final maxY = (image.height * base * scale - 1) / 2;
    return Offset(value.dx.clamp(-maxX, maxX), value.dy.clamp(-maxY, maxY));
  }

  Future<void> save() async {
    setState(() => saving = true);
    try {
      const side = 512.0;
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      _paintPortrait(canvas, Size.square(side), widget.image, zoom, offset);
      final picture = recorder.endRecording();
      final image = await picture.toImage(side.toInt(), side.toInt());
      picture.dispose();
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (!mounted) return;
      if (data == null) throw StateError('Image encoding failed');
      Navigator.pop(context, data.buffer.asUint8List());
    } catch (_) {
      if (!mounted) return;
      setState(() => saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Impossible de cadrer cette image.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Cadrer l’image'),
    content: SizedBox(
      width: 360,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('Déplacez l’image et ajustez le zoom.'),
          const SizedBox(height: 12),
          Flexible(
            child: AspectRatio(
              aspectRatio: 1,
              child: LayoutBuilder(
                builder: (context, constraints) => GestureDetector(
                  onPanUpdate: saving
                      ? null
                      : (details) => setState(() {
                          offset = clampOffset(
                            offset + details.delta / constraints.maxWidth,
                            zoom,
                          );
                        }),
                  child: ClipRect(
                    child: CustomPaint(
                      painter: _PortraitPainter(widget.image, zoom, offset),
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Row(
            children: [
              const Icon(Icons.zoom_out),
              Expanded(
                child: Slider(
                  value: zoom,
                  min: 1,
                  max: 4,
                  onChanged: saving
                      ? null
                      : (value) => setState(() {
                          zoom = value;
                          offset = clampOffset(offset, zoom);
                        }),
                ),
              ),
              const Icon(Icons.zoom_in),
            ],
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: saving ? null : () => Navigator.pop(context),
        child: const Text('Annuler'),
      ),
      FilledButton(
        onPressed: saving ? null : save,
        child: const Text('Valider'),
      ),
    ],
  );
}

void _paintPortrait(
  Canvas canvas,
  Size size,
  ui.Image image,
  double zoom,
  Offset offset,
) {
  final side = size.width;
  final scale =
      side / (image.width < image.height ? image.width : image.height) * zoom;
  final width = image.width * scale;
  final height = image.height * scale;
  canvas.clipRect(Offset.zero & size);
  canvas.drawImageRect(
    image,
    Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
    Rect.fromLTWH(
      (side - width) / 2 + offset.dx * side,
      (side - height) / 2 + offset.dy * side,
      width,
      height,
    ),
    Paint()..filterQuality = FilterQuality.high,
  );
}

class _PortraitPainter extends CustomPainter {
  _PortraitPainter(this.image, this.zoom, this.offset);
  final ui.Image image;
  final double zoom;
  final Offset offset;

  @override
  void paint(Canvas canvas, Size size) =>
      _paintPortrait(canvas, size, image, zoom, offset);

  @override
  bool shouldRepaint(_PortraitPainter oldDelegate) =>
      oldDelegate.image != image ||
      oldDelegate.zoom != zoom ||
      oldDelegate.offset != offset;
}
