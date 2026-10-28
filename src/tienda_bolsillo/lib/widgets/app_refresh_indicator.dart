import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';

class AppRefreshIndicator extends StatelessWidget {
  final Widget child;
  final Future<void> Function() onRefresh;

  const AppRefreshIndicator({
    super.key,
    required this.child,
    required this.onRefresh,
  });

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      color: AppTheme.primaryColor,
      backgroundColor: AppTheme.white,
      strokeWidth: 2.5,
      displacement: AppTheme.scale(context, 48),
      onRefresh: onRefresh,
      child: child,
    );
  }
}

class AppListSkeleton extends StatefulWidget {
  final int itemCount;

  const AppListSkeleton({super.key, this.itemCount = 4});

  @override
  State<AppListSkeleton> createState() => _AppListSkeletonState();
}

class _AppListSkeletonState extends State<AppListSkeleton>
    with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;
  late Animation<double> _anim;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);
    _anim = Tween<double>(
      begin: 0.25,
      end: 0.55,
    ).animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeInOut));
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _anim,
      builder: (context, _) {
        return ListView.builder(
          padding: EdgeInsets.zero,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: widget.itemCount,
          itemBuilder: (_, i) => _buildItem(_anim.value),
        );
      },
    );
  }

  Widget _buildItem(double opacity) {
    return Container(
      color: AppTheme.surfaceSubtle,
      padding: EdgeInsets.fromLTRB(
        AppTheme.scale(context, AppTheme.spacing12),
        AppTheme.scale(context, AppTheme.spacing14),
        AppTheme.scale(context, AppTheme.spacing14),
        AppTheme.scale(context, AppTheme.spacing14),
      ),
      margin: EdgeInsets.only(
        bottom: AppTheme.scale(context, AppTheme.spacing4),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: AppTheme.scale(context, 78),
            height: AppTheme.scale(context, 78),
            color: AppTheme.textSecondary.withValues(alpha: opacity),
          ),
          SizedBox(width: AppTheme.scale(context, AppTheme.spacing12)),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _SkeletonBar(widthFactor: 0.65, height: 14, opacity: opacity),
                SizedBox(height: AppTheme.scale(context, AppTheme.spacing6)),
                _SkeletonBar(
                  widthFactor: 0.40,
                  height: 11,
                  opacity: opacity * 0.7,
                ),
                SizedBox(height: AppTheme.scale(context, AppTheme.spacing10)),
                _SkeletonBar(widthFactor: 0.30, height: 22, opacity: opacity),
                SizedBox(height: AppTheme.scale(context, AppTheme.spacing10)),
                Row(
                  children: [
                    Expanded(
                      child: _SkeletonBar(
                        widthFactor: 0.9,
                        height: 22,
                        opacity: opacity * 0.65,
                      ),
                    ),
                    SizedBox(width: AppTheme.scale(context, AppTheme.spacing8)),
                    Expanded(
                      child: _SkeletonBar(
                        widthFactor: 0.7,
                        height: 22,
                        opacity: opacity * 0.65,
                      ),
                    ),
                    SizedBox(width: AppTheme.scale(context, AppTheme.spacing8)),
                    Expanded(child: const SizedBox()),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SkeletonBar extends StatelessWidget {
  final double widthFactor;
  final double height;
  final double opacity;

  const _SkeletonBar({
    required this.widthFactor,
    required this.height,
    required this.opacity,
  });

  @override
  Widget build(BuildContext context) {
    return FractionallySizedBox(
      widthFactor: widthFactor,
      alignment: Alignment.centerLeft,
      child: Container(
        height: AppTheme.scale(context, height),
        decoration: BoxDecoration(
          color: AppTheme.textSecondary.withValues(alpha: opacity),
          borderRadius: BorderRadius.circular(AppTheme.radius4),
        ),
      ),
    );
  }
}
