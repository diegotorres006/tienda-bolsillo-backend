import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';

class ScreenHeroHeader extends StatelessWidget {
  final String title;

  const ScreenHeroHeader(this.title, {super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      color: AppTheme.white,
      padding: EdgeInsets.fromLTRB(
        AppTheme.scale(context, AppTheme.spacing9),
        0,
        AppTheme.scale(context, AppTheme.spacing9),
        AppTheme.scale(context, AppTheme.spacing6),
      ),
      child: Text(
        title,
        textAlign: TextAlign.center,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: AppTheme.displayLarge,
      ),
    );
  }
}
