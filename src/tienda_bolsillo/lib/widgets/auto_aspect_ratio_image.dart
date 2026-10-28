import 'dart:typed_data';

import 'package:flutter/material.dart';

class AutoAspectRatioImage extends StatefulWidget {
  final Uint8List bytes;
  final BoxFit fit;
  final double fallbackAspectRatio;

  const AutoAspectRatioImage({
    super.key,
    required this.bytes,
    this.fit = BoxFit.cover,
    this.fallbackAspectRatio = 16 / 9,
  });

  @override
  State<AutoAspectRatioImage> createState() => _AutoAspectRatioImageState();
}

class _AutoAspectRatioImageState extends State<AutoAspectRatioImage> {
  double? _ratio;

  @override
  void initState() {
    super.initState();
    _decode();
  }

  @override
  void didUpdateWidget(AutoAspectRatioImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.bytes.length != widget.bytes.length) {
      _ratio = null;
      _decode();
    }
  }

  Future<void> _decode() async {
    try {
      final image = await decodeImageFromList(widget.bytes);
      if (!mounted) return;
      setState(() => _ratio = image.width / image.height);
    } catch (_) {
      // Imagen no decodificable: se queda con fallbackAspectRatio.
    }
  }

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: _ratio ?? widget.fallbackAspectRatio,
      child: Image.memory(widget.bytes, fit: widget.fit),
    );
  }
}
