import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/widgets/app_bottom_sheet.dart';
import 'package:tienda_bolsillo/widgets/custom_button.dart';
import 'package:tienda_bolsillo/widgets/form_widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class ProductDescriptionSheet extends StatefulWidget {
  final String? initialText;

  const ProductDescriptionSheet({super.key, this.initialText});

  static Future<String?> show(BuildContext context, {String? initialText}) {
    return showModalBottomSheet<String?>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      isDismissible: true,
      enableDrag: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppTheme.dialogRadius),
        ),
      ),
      builder: (_) => ProductDescriptionSheet(initialText: initialText),
    );
  }

  @override
  State<ProductDescriptionSheet> createState() =>
      _ProductDescriptionSheetState();
}

class _ProductDescriptionSheetState extends State<ProductDescriptionSheet> {
  late final TextEditingController _textCtrl;
  final _sheetController = DraggableScrollableController();

  @override
  void initState() {
    super.initState();
    _textCtrl = TextEditingController(text: widget.initialText ?? '');
  }

  @override
  void dispose() {
    _textCtrl.dispose();
    _sheetController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      controller: _sheetController,
      initialChildSize: 0.62,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      expand: false,
      snap: true,
      snapSizes: const [0.62, 0.95],
      builder: (context, scrollController) {
        return Column(
          children: [
            _buildHandle(),
            _buildHeader(),
            const Divider(height: 1),
            Expanded(
              child: SingleChildScrollView(
                controller: scrollController,
                padding: EdgeInsets.fromLTRB(
                  AppTheme.scale(context, AppTheme.spacing16),
                  AppTheme.scale(context, AppTheme.spacing16),
                  AppTheme.scale(context, AppTheme.spacing16),
                  AppTheme.scale(context, 32),
                ),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Agrega cantidad, color, marca y otras características que ayuden a identificar el producto.',
                      style: TextStyle(
                        fontSize: AppTheme.scaleText(context, 13),
                        color: AppTheme.textSecondary,
                        height: 1.5,
                      ),
                    ),
                    SizedBox(
                      height: AppTheme.scale(context, AppTheme.spacing14),
                    ),
                    Container(
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        color: AppTheme.white,
                        borderRadius: BorderRadius.circular(AppTheme.radius10),
                        border: Border.all(color: AppTheme.border),
                      ),
                      child: TextField(
                        controller: _textCtrl,
                        minLines: 5,
                        maxLines: null,
                        maxLength: 1000,
                        keyboardType: TextInputType.multiline,
                        textCapitalization: TextCapitalization.none,
                        inputFormatters: [
                          SentenceStartCapitalizationFormatter(),
                        ],
                        autofocus: true,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          hintText: 'Escribe aquí la descripción.....',
                          hintStyle: TextStyle(
                            fontSize: AppTheme.scaleText(context, 14),
                            color: AppTheme.textTertiary,
                            height: 1.5,
                          ),
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: AppTheme.scale(
                              context,
                              AppTheme.spacing16,
                            ),
                            vertical: AppTheme.scale(
                              context,
                              AppTheme.spacing14,
                            ),
                          ),
                          border: InputBorder.none,
                          counterStyle: TextStyle(
                            fontSize: AppTheme.scaleText(context, 12),
                            color: AppTheme.textTertiary,
                          ),
                        ),
                        style: TextStyle(
                          fontSize: AppTheme.scaleText(context, 15),
                          color: AppTheme.textPrimary,
                          height: 1.6,
                        ),
                      ),
                    ),
                    SizedBox(
                      height: AppTheme.scale(context, AppTheme.spacing20),
                    ),
                    CustomButton(
                      text: 'Aceptar',
                      onPressed: () =>
                          Navigator.of(context).pop(_textCtrl.text.trim()),
                      customColor: AppTheme.primaryColor,
                      height: AppTheme.scale(
                        context,
                        AppTheme.buttonHeightLarge,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildHandle() => const SheetDragHandle();

  Widget _buildHeader() {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppTheme.scale(context, AppTheme.spacing16),
        AppTheme.scale(context, AppTheme.spacing4),
        AppTheme.scale(context, AppTheme.spacing8),
        AppTheme.scale(context, AppTheme.spacing8),
      ),
      child: SizedBox(
        height: AppTheme.scale(context, 40),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: AppTheme.scale(context, 44),
              ),
              child: Text(
                'Descripción del pedido',
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: AppTheme.scaleText(context, 16),
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Positioned(
              right: 0,
              child: IconButton(
                icon: const Icon(LucideIcons.x, size: AppTheme.icon20),
                onPressed: () => Navigator.of(context).pop(null),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
