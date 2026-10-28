import 'dart:async';

import 'package:flutter/material.dart';

class LiveTicker extends StatefulWidget {
  final WidgetBuilder builder;
  final Duration interval;

  const LiveTicker({
    super.key,
    required this.builder,
    this.interval = const Duration(seconds: 30),
  });

  @override
  State<LiveTicker> createState() => _LiveTickerState();
}

class _LiveTickerState extends State<LiveTicker> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(widget.interval, (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context);
}
