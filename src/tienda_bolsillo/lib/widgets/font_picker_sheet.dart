import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/service/font_preference_service.dart';

Future<void> showFontPickerSheet(BuildContext context) {
  return showModalBottomSheet(
    context: context,
    backgroundColor: AppTheme.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(AppTheme.dialogRadius),
      ),
    ),
    builder: (sheetCtx) => const _FontPickerSheet(),
  );
}

class _FontPickerSheet extends StatelessWidget {
  const _FontPickerSheet();

  @override
  Widget build(BuildContext context) {
    final service = context.watch<FontPreferenceService>();
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.symmetric(
          vertical: AppTheme.scale(context, AppTheme.spacing12),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: AppTheme.scale(context, AppTheme.spacing20),
                vertical: AppTheme.scale(context, AppTheme.spacing8),
              ),
              child: Text('Tipo de letra', style: AppTheme.titleMedium),
            ),
            for (final option in AppFontOption.values)
              ListTile(
                title: Text(option.label, style: AppTheme.bodyMedium),
                trailing: option == service.current
                    ? const Icon(
                        LucideIcons.check,
                        color: AppTheme.primaryColor,
                      )
                    : null,
                onTap: () {
                  context.read<FontPreferenceService>().setFont(option);
                  Navigator.pop(context);
                },
              ),
          ],
        ),
      ),
    );
  }
}
