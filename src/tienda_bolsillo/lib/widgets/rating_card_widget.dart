import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class RatingCardWidget extends StatefulWidget {
  final String title;
  final String? question;
  final int? selectedRating;
  final Function(int) onRatingChanged;
  final Color headerColor;
  final Color headerTextColor;
  final bool compact;

  const RatingCardWidget({
    super.key,
    required this.title,
    required this.question,
    this.selectedRating,
    required this.onRatingChanged,
    this.headerColor = AppTheme.primaryColor,
    this.headerTextColor = AppTheme.white,
    this.compact = false,
  });

  @override
  State<RatingCardWidget> createState() => _RatingCardWidgetState();
}

class _RatingCardWidgetState extends State<RatingCardWidget> {
  @override
  Widget build(BuildContext context) {
    final compact = widget.compact;

    return Column(
      children: [
        if (compact)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                LucideIcons.smartphone,
                size: AppTheme.icon14,
                color: AppTheme.textTertiary,
              ),
              SizedBox(width: AppTheme.scale(context, AppTheme.spacing6)),
              Text(
                widget.title,
                style: TextStyle(
                  fontSize: AppTheme.scaleText(context, 12),
                  fontWeight: FontWeight.w600,
                  color: AppTheme.textTertiary,
                ),
              ),
            ],
          )
        else
          Container(
            width: double.infinity,
            padding: EdgeInsets.symmetric(
              horizontal: AppTheme.scale(context, AppTheme.spacing20),
              vertical: AppTheme.scale(context, AppTheme.spacing12),
            ),
            decoration: BoxDecoration(
              color: widget.headerColor,
              borderRadius: BorderRadius.circular(AppTheme.radius8),
            ),
            child: Text(
              widget.title,
              style: TextStyle(
                color: widget.headerTextColor,
                fontSize: AppTheme.scaleText(context, 16),
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        SizedBox(
          height: AppTheme.scale(
            context,
            compact ? AppTheme.spacing8 : AppTheme.spacing15,
          ),
        ),

        // Pregunta (opcional)
        if (widget.question != null) ...[
          Text(
            widget.question!,
            style: TextStyle(
              fontSize: AppTheme.scaleText(context, compact ? 13 : 15),
              color: compact ? AppTheme.textSecondary : AppTheme.textPrimary,
            ),
          ),
          SizedBox(
            height: AppTheme.scale(
              context,
              compact ? AppTheme.spacing8 : AppTheme.spacing15,
            ),
          ),
        ],

        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: List.generate(5, (index) {
            return GestureDetector(
              onTap: () {
                widget.onRatingChanged(index + 1);
              },
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: AppTheme.scale(
                    context,
                    compact ? AppTheme.spacing4 : AppTheme.spacing8,
                  ),
                ),
                child: _buildEmojiRating(index + 1),
              ),
            );
          }),
        ),
        SizedBox(
          height: AppTheme.scale(
            context,
            compact ? AppTheme.spacing8 : AppTheme.spacing30,
          ),
        ),
      ],
    );
  }

  Widget _buildEmojiRating(int level) {
    IconData emojiIcon;
    Color emojiColor;
    final isSelected = widget.selectedRating == level;

    switch (level) {
      case 1:
        emojiIcon = LucideIcons.smile;
        emojiColor = AppTheme.primaryColor;
        break;
      case 2:
        emojiIcon = LucideIcons.smile;
        emojiColor = AppTheme.primaryColor;
        break;
      case 3:
        emojiIcon = LucideIcons.smile;
        emojiColor = AppTheme.ratingStar;
        break;
      case 4:
        emojiIcon = LucideIcons.smile;
        emojiColor = AppTheme.secondaryColor;
        break;
      case 5:
        emojiIcon = LucideIcons.smile;
        emojiColor = AppTheme.secondaryColor;
        break;
      default:
        emojiIcon = LucideIcons.smile;
        emojiColor = AppTheme.textSecondary;
    }

    return Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: isSelected ? emojiColor : AppTheme.border,
          width: widget.compact ? 1.5 : 2,
        ),
      ),
      child: Icon(
        emojiIcon,
        size: widget.compact ? AppTheme.icon30 : AppTheme.icon45,
        color: isSelected ? emojiColor : AppTheme.border,
      ),
    );
  }
}
