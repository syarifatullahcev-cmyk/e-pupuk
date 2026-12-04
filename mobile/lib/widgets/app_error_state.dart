import 'package:flutter/material.dart';
import '../config/theme.dart';
import 'app_primary_button.dart';

class AppErrorState extends StatelessWidget {
  final String message;
  final VoidCallback? onRetry;
  const AppErrorState({super.key, this.message = 'Data gagal dimuat. Silakan coba lagi.', this.onRetry});

  @override
  Widget build(BuildContext context) => Center(child: Padding(padding: const EdgeInsets.all(AppTheme.spacingXl), child: Column(mainAxisSize: MainAxisSize.min, children: [
    const Icon(Icons.cloud_off_outlined, size: 48, color: AppTheme.dangerRed),
    const SizedBox(height: AppTheme.spacingMd),
    Text(message, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: AppTheme.textSecondary)),
    if (onRetry != null) ...[const SizedBox(height: AppTheme.spacingMd), AppPrimaryButton(label: 'Coba lagi', onPressed: onRetry, compact: true)],
  ])));
}
