import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../models/subsidy_models.dart';
import '../services/location_service.dart';

class PetaniQrWizard extends StatelessWidget {
  final List<DistributionModel> available;
  final DistributionModel? selectedDistribution;
  final LocationResult? scanLocation;
  final XFile? pupukPhoto;
  final String? scanQrToken;
  final String? scanError;
  final Map<String, dynamic>? scanResult;
  final String step;
  final bool isValidatingLocation;
  final bool isSubmitting;
  final double? distanceMeters;
  final MobileScannerController scannerController;
  final ValueChanged<int?> onDistributionChanged;
  final VoidCallback onValidateLocation;
  final VoidCallback onRestartScanner;
  final VoidCallback onUseSelectedQr;
  final ValueChanged<String> onQrDetected;
  final VoidCallback onCapturePhoto;
  final VoidCallback onSubmit;
  final VoidCallback onReset;

  const PetaniQrWizard({
    super.key,
    required this.available,
    required this.selectedDistribution,
    required this.scanLocation,
    required this.pupukPhoto,
    required this.scanQrToken,
    required this.scanError,
    required this.scanResult,
    required this.step,
    required this.isValidatingLocation,
    required this.isSubmitting,
    required this.distanceMeters,
    required this.scannerController,
    required this.onDistributionChanged,
    required this.onValidateLocation,
    required this.onRestartScanner,
    required this.onUseSelectedQr,
    required this.onQrDetected,
    required this.onCapturePhoto,
    required this.onSubmit,
    required this.onReset,
  });

  static const primary = Color(0xFF009B69);
  static const dark = Color(0xFF064E3B);
  static const border = Color(0xFFE2E8F0);

  @override
  Widget build(BuildContext context) {
    final selectedId = available.any((item) => item.id == selectedDistribution?.id)
        ? selectedDistribution!.id
        : null;
    final position = scanLocation?.position;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Pembukaan Pupuk di Lahan', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
          const SizedBox(height: 4),
          const Text('Ikuti langkah berikut: pilih karung, validasi GPS, scan QR, lalu foto karung.', style: TextStyle(fontSize: 11, height: 1.4, color: Color(0xFF64748B))),
          const SizedBox(height: 14),
          if (available.isEmpty)
            _message('Belum ada karung ber-QR yang siap dibuka. QR akan muncul setelah pengajuan disetujui Admin.')
          else ...[
            DropdownButtonFormField<int>(
              initialValue: selectedId,
              isExpanded: true,
              decoration: InputDecoration(labelText: '1. Pilih karung pupuk', border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
              items: available.map((item) => DropdownMenuItem(value: item.id, child: Text('#${item.applicationId} - ${item.namaPupuk} (${item.jumlahDisalurkan.toStringAsFixed(0)} kg)', overflow: TextOverflow.ellipsis))).toList(),
              onChanged: onDistributionChanged,
            ),
            const SizedBox(height: 12),
            Row(children: [
              _step('1 GPS', scanLocation?.isSuccess == true, step == 'gps'),
              const SizedBox(width: 4),
              _step('2 QR', scanQrToken != null, step == 'scan'),
              const SizedBox(width: 4),
              _step('3 Hasil', scanResult != null, step == 'result' || step == 'success'),
            ]),
            const SizedBox(height: 14),
            if (step == 'gps') ...[
              if (position != null) ...[
                _info('Lokasi GPS', '${position.latitude.toStringAsFixed(6)}, ${position.longitude.toStringAsFixed(6)}', distanceMeters == null ? 'Server akan memeriksa titik/poligon lahan.' : 'Jarak dari lahan: ${distanceMeters!.toStringAsFixed(0)} m', Icons.location_on_outlined),
                const SizedBox(height: 10),
              ],
              ElevatedButton.icon(onPressed: isValidatingLocation ? null : onValidateLocation, icon: const Icon(Icons.my_location), label: Text(isValidatingLocation ? 'Mengambil GPS...' : 'Ambil GPS dan lanjutkan')),
            ],
            if (step == 'scan') ...[
              if (scanQrToken == null) _scanner() else _info('QR terdeteksi', scanQrToken!, 'Pastikan QR pada karung fisik sesuai.', Icons.qr_code_2),
              const SizedBox(height: 10),
              OutlinedButton.icon(onPressed: pupukPhoto == null ? onCapturePhoto : onCapturePhoto, icon: Icon(pupukPhoto == null ? Icons.camera_alt_outlined : Icons.refresh), label: Text(pupukPhoto == null ? 'Ambil foto karung yang dibuka' : 'Ambil ulang foto')),
              if (pupukPhoto != null) ...[const SizedBox(height: 8), ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.file(File(pupukPhoto!.path), height: 180, fit: BoxFit.cover))],
              const SizedBox(height: 10),
              ElevatedButton.icon(onPressed: isSubmitting || scanQrToken == null || pupukPhoto == null ? null : onSubmit, icon: isSubmitting ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.verified_outlined), label: Text(isSubmitting ? 'Memvalidasi...' : 'Validasi dan catat pembukaan')),
            ],
            if (step == 'result' || step == 'success') ...[
              _info(scanResult?['success'] == true ? 'Pembukaan berhasil' : 'Pembukaan belum berhasil', scanResult?['status']?.toString() ?? 'Tidak diketahui', scanResult?['message']?.toString() ?? 'Server tidak memberikan hasil validasi.', scanResult?['success'] == true ? Icons.check_circle_outline : Icons.error_outline),
              const SizedBox(height: 10),
              OutlinedButton.icon(onPressed: onReset, icon: const Icon(Icons.restart_alt), label: const Text('Mulai pembukaan karung lain')),
            ],
          ],
          if (scanError != null) ...[const SizedBox(height: 10), _message(scanError!, error: true)],
        ],
      ),
    );
  }

  Widget _scanner() => ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: SizedBox(
          height: 260,
          child: MobileScanner(
            controller: scannerController,
            onDetect: (capture) {
              final token = capture.barcodes.map((b) => b.rawValue).whereType<String>().firstWhere((v) => v.trim().isNotEmpty, orElse: () => '');
              if (token.isNotEmpty) onQrDetected(token);
            },
            errorBuilder: (_, __, ___) => Container(
              color: const Color(0xFF0F172A),
              padding: const EdgeInsets.all(16),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                const Icon(Icons.qr_code_scanner_outlined, color: Colors.white70, size: 40),
                const SizedBox(height: 8),
                const Text('Kamera belum aktif atau izin belum diberikan.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white)),
                const SizedBox(height: 10),
                if (selectedDistribution?.qrCodeHash.isNotEmpty ?? false) ElevatedButton(onPressed: onUseSelectedQr, child: const Text('Gunakan QR Karung Terpilih')),
                TextButton.icon(onPressed: onRestartScanner, icon: const Icon(Icons.refresh, color: Colors.white70), label: const Text('Coba lagi', style: TextStyle(color: Colors.white70))),
              ]),
            ),
          ),
        ),
      );

  Widget _step(String label, bool checked, bool active) {
    final foreground = active ? Colors.white : checked ? const Color(0xFF166534) : const Color(0xFF64748B);
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: active ? dark : checked ? const Color(0xFFDCFCE7) : const Color(0xFFF1F5F9),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: active ? dark : border),
        ),
        child: Text(label, textAlign: TextAlign.center, style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: foreground)),
      ),
    );
  }

  Widget _info(String title, String value, String detail, IconData icon) => Container(padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: const Color(0xFFF8FAFC), borderRadius: BorderRadius.circular(12), border: Border.all(color: border)), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Icon(icon, color: primary), const SizedBox(width: 10), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, style: const TextStyle(fontSize: 10, color: Color(0xFF64748B))), const SizedBox(height: 3), Text(value, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)), const SizedBox(height: 3), Text(detail, style: const TextStyle(fontSize: 10, color: Color(0xFF64748B))) ]))]));

  Widget _message(String text, {bool error = false}) => Container(padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: error ? const Color(0xFFFFF1F2) : const Color(0xFFFFFBEB), borderRadius: BorderRadius.circular(10), border: Border.all(color: error ? const Color(0xFFFECDD3) : const Color(0xFFFDE68A))), child: Text(text, style: TextStyle(fontSize: 12, color: error ? const Color(0xFF9F1239) : const Color(0xFF92400E))));
}
