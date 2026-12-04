import 'package:flutter/material.dart';
import '../config/theme.dart';

class AppCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final VoidCallback? onTap;
  final Color? color;

  const AppCard({super.key, required this.child, this.padding = const EdgeInsets.all(AppTheme.spacingMd), this.margin = EdgeInsets.zero, this.onTap, this.color});

  @override
  Widget build(BuildContext context) {
    final card = Container(
      margin: margin,
      padding: padding,
      decoration: BoxDecoration(color: color ?? AppTheme.cardBg, borderRadius: BorderRadius.circular(AppTheme.radiusLg), border: Border.all(color: AppTheme.borderSubtle), boxShadow: AppTheme.cardShadow),
      child: child,
    );
    return onTap == null ? card : InkWell(onTap: onTap, borderRadius: BorderRadius.circular(AppTheme.radiusLg), child: card);
  }
}
