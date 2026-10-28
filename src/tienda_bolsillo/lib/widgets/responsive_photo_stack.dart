import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/widgets/app_refresh_indicator.dart';

class ResponsivePhotoStack extends StatelessWidget {
  final List<Widget> items;
  final Future<void> Function() onRefresh;
  final ScrollController? controller;
  final Widget? header;
  final Widget? footer;

  const ResponsivePhotoStack({
    super.key,
    required this.items,
    required this.onRefresh,
    this.controller,
    this.header,
    this.footer,
  });

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();

    return Column(
      children: [
        if (header != null) header!,
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final itemCount = items.length + (footer != null ? 1 : 0);
              return AppRefreshIndicator(
                onRefresh: onRefresh,
                child: ListView.builder(
                  controller: controller,
                  physics: const PageScrollPhysics(
                    parent: AlwaysScrollableScrollPhysics(),
                  ),
                  itemExtent: constraints.maxHeight,
                  itemCount: itemCount,
                  itemBuilder: (context, i) {
                    if (i >= items.length) return footer!;
                    return items[i];
                  },
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
