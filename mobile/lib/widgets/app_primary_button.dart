import 'package:flutter/material.dart';
import '../config/theme.dart';

class AppPrimaryButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool loading;
  final bool compact;
  const AppPrimaryButton({super.key, required this.label, required this.onPressed, this.icon, this.loading = false, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final child = loading ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [if (icon != null) ...[Icon(icon, size: 18), const SizedBox(width: 8)], Text(label)]);
    return SizedBox(width: compact ? null : double.infinity, child: ElevatedButton(onPressed: loading ? null : onPressed, style: ElevatedButton.styleFrom(backgroundColor: AppTheme.primaryGreen, foregroundColor: Colors.white, disabledBackgroundColor: AppTheme.primaryGreen.withValues(alpha: .45), minimumSize: Size(0, compact ? 40 : 48), padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppTheme.radiusMd))), child: child));
  }
}
