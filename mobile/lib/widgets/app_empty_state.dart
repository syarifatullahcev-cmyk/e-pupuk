import 'package:flutter/material.dart';
import '../config/theme.dart';
import 'app_primary_button.dart';

class AppEmptyState extends StatelessWidget {
  final String title;
  final String? message;
  final IconData icon;
  final VoidCallback? onAction;
  final String actionLabel;
  const AppEmptyState({super.key, required this.title, this.message, this.icon = Icons.inbox_outlined, this.onAction, this.actionLabel = 'Muat ulang'});

  @override
  Widget build(BuildContext context) => Center(child: Padding(padding: const EdgeInsets.all(AppTheme.spacingXl), child: Column(mainAxisSize: MainAxisSize.min, children: [
    Icon(icon, size: 48, color: AppTheme.textMuted),
    const SizedBox(height: AppTheme.spacingMd),
    Text(title, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
    if (message != null) ...[const SizedBox(height: 6), Text(message!, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppTheme.textSecondary))],
    if (onAction != null) ...[const SizedBox(height: AppTheme.spacingMd), AppPrimaryButton(label: actionLabel, onPressed: onAction, compact: true)],
  ])));
}
