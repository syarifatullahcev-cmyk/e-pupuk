import 'package:flutter/material.dart';
import '../config/theme.dart';

class AppStatusBadge extends StatelessWidget {
  final String label;
  final String? status;
  const AppStatusBadge({super.key, required this.label, this.status});

  @override
  Widget build(BuildContext context) {
    final key = (status ?? label).toUpperCase();
    final (bg, fg) = key.contains('TOLAK') || key.contains('BATAL') || key.contains('INVALID') ? (AppTheme.dangerBg, AppTheme.dangerRed) : key.contains('SELESAI') || key.contains('SETUJU') || key.contains('VALID') || key.contains('BERHASIL') ? (AppTheme.successBg, AppTheme.successGreen) : key.contains('PROSES') || key.contains('JADWAL') || key.contains('MENUNGGU') ? (AppTheme.warningBg, AppTheme.warningOrange) : (AppTheme.infoBg, AppTheme.infoBlue);
    return Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5), decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(AppTheme.radiusPill)), child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: fg, fontSize: 11, fontWeight: FontWeight.w700)));
  }
}
