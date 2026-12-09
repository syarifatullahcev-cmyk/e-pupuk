import '../../widgets/app_logo.dart';
import 'dart:math';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../models/subsidy_models.dart';
import '../../models/user_model.dart';
import '../../services/auth_service.dart';
import '../../services/location_service.dart';
import '../../config/api_config.dart';
import '../../services/subsidy_service.dart';
import '../../services/ppl_service.dart';
import '../../widgets/petani_qr_wizard.dart';
import '../landing/landing_screen.dart';

class PetaniDashboardScreen extends StatefulWidget {
  final UserModel user;
  final bool loadData;

  const PetaniDashboardScreen({
    super.key,
    required this.user,
    this.loadData = true,
  });

  @override
  State<PetaniDashboardScreen> createState() => _PetaniDashboardScreenState();
}

class _PetaniDashboardScreenState extends State<PetaniDashboardScreen> {
  // Palet Warna Resmi E-Pupuk Mojokerto (Persis seperti di desain & Web)
  static const Color darkEmerald = Color(0xFF064E3B);
  static const Color primaryGreen = Color(0xFF009B69);
  static const Color textDark = Color(0xFF0F172A);
  static const Color slateBg = Color(0xFFF8FAFC);
  static const Color borderGray = Color(0xFFE2E8F0);

  // Tab Navigasi Aktif (0: Dashboard, 1: Profil, 2: Lahan, 3: Pengajuan, 4: Status, 5: Kuota, 6: Pembukaan, 7: Riwayat)
  int _activeNav = 0;
  // Bottom Bar Selected Index (0: Beranda, 1: Lahan, 2: Scan QR, 3: Status, 4: Akun)
  int _bottomNavIndex = 0;

  bool _isLoading = true;
  List<Map<String, dynamic>> _notifications = [];
  int _unreadNotificationsCount = 0;

  // Data State
  DashboardStatsModel? _stats;
  FarmerProfileModel? _farmer;
  String? _accountEmail;
  List<LandModel> _lands = [];
  List<ApplicationModel> _applications = [];
  List<FertilizerModel> _fertilizers = [];
  List<CommodityModel> _commodities = [];
  List<DistributionModel> _distributions = [];
  List<ScanHistoryModel> _scans = [];

  // Form Pengajuan Subsidi State
  int? _formLandId;
  int? _formFertilizerId;
  final TextEditingController _formJumlahCtrl = TextEditingController();
  bool _isSubmittingApp = false;

  // Pembukaan Pupuk Flow State ('gps' | 'scan' | 'result' | 'success') persis Screenshot
  String _pembukaanStep = 'gps';
  final MobileScannerController _qrScannerController = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    autoStart: false,
  );
  final ImagePicker _imagePicker = ImagePicker();
  DistributionModel? _selectedDistribution;
  LocationResult? _scanLocation;
  XFile? _pupukPhoto;
  String? _scanQrToken;
  String? _scanError;
  Map<String, dynamic>? _scanResult;
  bool _isValidatingLocation = false;
  bool _isSubmittingScan = false;

  @override
  void initState() {
    super.initState();
    if (widget.loadData) {
      _loadAllData();
    } else {
      _isLoading = false;
    }
  }

  @override
  void dispose() {
    _formJumlahCtrl.dispose();
    _qrScannerController.dispose();
    super.dispose();
  }

  Future<void> _loadAllData() async {
    final token = await AuthService.getToken();
    if (token == null || token.isEmpty) {
      if (mounted) {
        Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(builder: (context) => const LandingScreen()),
          (route) => false,
        );
      }
      return;
    }
    setState(() => _isLoading = true);
    try {
      final results = await Future.wait([
        SubsidyService.getFarmerProfile(),
        SubsidyService.getAccountEmail().catchError((_) => null),
        SubsidyService.getStats(),
        SubsidyService.getLands(),
        SubsidyService.getApplications(),
        SubsidyService.getFertilizers(),
        SubsidyService.getCommodities(),
        SubsidyService.getDistributions(),
        SubsidyService.getMyScans(),
        PPLService.getNotifications()
            .catchError((_) => <Map<String, dynamic>>[]),
      ]);

      if (mounted) {
        setState(() {
          _farmer = results[0] as FarmerProfileModel?;
          _accountEmail = results[1] as String?;
          _stats = results[2] as DashboardStatsModel?;
          _lands = results[3] as List<LandModel>;
          _applications = results[4] as List<ApplicationModel>;
          _fertilizers = results[5] as List<FertilizerModel>;
          _commodities = results[6] as List<CommodityModel>;
          _distributions = results[7] as List<DistributionModel>;
          _scans = results[8] as List<ScanHistoryModel>;
          final notifs = results[9];
          if (notifs is List) {
            _notifications = notifs.whereType<Map<String, dynamic>>().toList();
            _unreadNotificationsCount =
                _notifications.where((n) => n['is_read'] != true).length;
          }
          final availableDistributions = _distributions
              .where((distribution) =>
                  distribution.statusPenyaluran == 'MENUNGGU_PENGAMBILAN' &&
                  distribution.qrCodeHash.isNotEmpty)
              .toList();
          if (_selectedDistribution == null ||
              !availableDistributions
                  .any((item) => item.id == _selectedDistribution!.id)) {
            _selectedDistribution = availableDistributions.isEmpty
                ? null
                : availableDistributions.first;
          }

          if (_lands.isNotEmpty && _formLandId == null) {
            _formLandId = _lands.first.id;
          }
          if (_fertilizers.isNotEmpty && _formFertilizerId == null) {
            _formFertilizerId = _fertilizers.first.id;
          }
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<XFile?> _pickImageWithSourceChoice(BuildContext context) async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Pilih Sumber Foto',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: textDark,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Anda dapat memotret langsung dengan kamera atau memilih file dari galeri.',
                style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
              ),
              const SizedBox(height: 16),
              ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFDCFCE7),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child:
                      const Icon(Icons.camera_alt_rounded, color: primaryGreen),
                ),
                title: const Text('Ambil Foto Langsung (Kamera)',
                    style:
                        TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
                subtitle: const Text('Buka kamera dan ambil foto saat ini',
                    style: TextStyle(fontSize: 11)),
                onTap: () => Navigator.pop(ctx, ImageSource.camera),
              ),
              const Divider(height: 1),
              ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFE0F2FE),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.photo_library_rounded,
                      color: Color(0xFF0284C7)),
                ),
                title: const Text('Pilih dari Galeri / Dokumen',
                    style:
                        TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
                subtitle: const Text(
                    'Pilih gambar yang sudah tersimpan di memori HP',
                    style: TextStyle(fontSize: 11)),
                onTap: () => Navigator.pop(ctx, ImageSource.gallery),
              ),
            ],
          ),
        ),
      ),
    );

    if (source == null) return null;
    return await _imagePicker.pickImage(
      source: source,
      imageQuality: 85,
    );
  }

  String get _currentHeaderTitle {
    if (_bottomNavIndex == 4 || _activeNav == 1) return 'Profil Saya';
    if (_bottomNavIndex == 1 || _activeNav == 2) return 'Data Lahan';
    if (_bottomNavIndex == 2 || _activeNav == 6) return 'Scan QR Pupuk';
    if (_bottomNavIndex == 3 || _activeNav == 4) return 'Status Pengajuan';
    if (_activeNav == 3) return 'Pengajuan Subsidi';
    if (_activeNav == 5) return 'Kuota Pupuk';
    if (_activeNav == 7) return 'Riwayat Pembukaan';
    return 'Beranda';
  }

  Future<void> _pickAndSaveKtpPhoto() async {
    final farmer = _farmer;
    if (farmer == null) return;

    final image = await _pickImageWithSourceChoice(context);
    if (image == null || !mounted) return;

    final upload = await SubsidyService.uploadImage(image, 'ktp');
    if (upload['success'] != true) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text(upload['message'] ?? 'Gagal mengunggah foto KTP.')),
        );
      }
      return;
    }

    final update = await SubsidyService.updateFarmerPhoto(
      farmer.id,
      upload['url'].toString(),
    );
    if (update['success'] != true) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text(update['message'] ?? 'Gagal menyimpan foto KTP.')),
        );
      }
      return;
    }

    await _loadAllData();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Foto KTP berhasil diperbarui.')),
      );
    }
  }

  Future<void> _pickCertificateImage(
    StateSetter setDialogState,
    BuildContext dialogContext,
    TextEditingController certificateController,
    void Function(bool) setUploading, {
    ImageSource? directSource,
  }) async {
    final XFile? image;
    if (directSource != null) {
      image = await _imagePicker.pickImage(
        source: directSource,
        imageQuality: 85,
      );
    } else {
      image = await _pickImageWithSourceChoice(dialogContext);
    }
    if (image == null || !dialogContext.mounted) return;

    setUploading(true);
    final upload = await SubsidyService.uploadImage(image, 'sertifikat');
    if (!dialogContext.mounted) return;
    setUploading(false);
    if (upload['success'] == true && upload['url'] is String) {
      setDialogState(() {
        certificateController.text = upload['url'] as String;
      });
      return;
    }

    ScaffoldMessenger.of(dialogContext).showSnackBar(
      SnackBar(
        content: Text(upload['message'] ?? 'Gagal mengunggah dokumen.'),
      ),
    );
  }

  void _showEditLandDocuments(LandModel land) {
    XFile? replacementLandPhoto;
    XFile? replacementCertificate;
    var removeCertificate = false;
    var isSaving = false;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) {
          Future<void> saveDocuments() async {
            setSheetState(() => isSaving = true);
            var landPhotoUrl = land.fotoLahanUrl;
            var certificateUrl =
                removeCertificate ? null : land.dokumenSertifikatUrl;

            if (replacementLandPhoto != null) {
              final result = await SubsidyService.uploadImage(
                replacementLandPhoto!,
                'lahan',
              );
              if (!sheetContext.mounted) return;
              if (!mounted) return;
              if (result['success'] != true) {
                setSheetState(() => isSaving = false);
                ScaffoldMessenger.of(this.context).showSnackBar(
                  SnackBar(
                    content: Text(
                        result['message'] ?? 'Gagal mengunggah foto lahan.'),
                  ),
                );
                return;
              }
              landPhotoUrl = result['url'] as String;
            }

            if (replacementCertificate != null) {
              final result = await SubsidyService.uploadImage(
                replacementCertificate!,
                'sertifikat',
              );
              if (!sheetContext.mounted) return;
              if (!mounted) return;
              if (result['success'] != true) {
                setSheetState(() => isSaving = false);
                ScaffoldMessenger.of(this.context).showSnackBar(
                  SnackBar(
                    content: Text(
                        result['message'] ?? 'Gagal mengunggah sertifikat.'),
                  ),
                );
                return;
              }
              certificateUrl = result['url'] as String;
            }

            final result = await SubsidyService.updateLandDocuments(
              landId: land.id,
              fotoLahanUrl: landPhotoUrl,
              dokumenSertifikatUrl: certificateUrl,
            );
            if (!sheetContext.mounted) return;
            if (!mounted) return;
            if (result['success'] != true) {
              setSheetState(() => isSaving = false);
              ScaffoldMessenger.of(this.context).showSnackBar(
                SnackBar(
                  content: Text(
                      result['message'] ?? 'Gagal menyimpan dokumen lahan.'),
                ),
              );
              return;
            }

            Navigator.pop(sheetContext);
            await _loadAllData();
            if (mounted) {
              ScaffoldMessenger.of(this.context).showSnackBar(
                const SnackBar(
                  content: Text(
                    'Dokumen lahan diperbarui. Pengajuan yang menunggu akan ditinjau ulang Admin.',
                  ),
                ),
              );
            }
          }

          return SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                12,
                20,
                MediaQuery.of(context).viewInsets.bottom + 20,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 14),
                      decoration: BoxDecoration(
                        color: const Color(0xFFCBD5E1),
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: const Color(0xFFECFDF5),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(
                          Icons.folder_copy_outlined,
                          color: primaryGreen,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Perbarui Dokumen Lahan',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 16,
                                color: textDark,
                              ),
                            ),
                            SizedBox(height: 2),
                            Text(
                              'Unggah foto lahan atau sertifikat kepemilikan terbaru',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              'Foto Lahan',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                                color: textDark,
                              ),
                            ),
                            Flexible(
                              child: Text(
                                replacementLandPhoto?.name ??
                                    (land.fotoLahanUrl != null
                                        ? 'Sudah terunggah'
                                        : 'Belum ada'),
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: (replacementLandPhoto != null ||
                                          land.fotoLahanUrl != null)
                                      ? primaryGreen
                                      : const Color(0xFF94A3B8),
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        OutlinedButton.icon(
                          onPressed: isSaving
                              ? null
                              : () async {
                                  final image = await _pickImageWithSourceChoice(
                                      sheetContext);
                                  if (image != null && sheetContext.mounted) {
                                    setSheetState(
                                        () => replacementLandPhoto = image);
                                  }
                                },
                          icon: const Icon(Icons.photo_camera_outlined, size: 18),
                          label: const Text('Pilih / Ganti Foto Lahan'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: primaryGreen,
                            backgroundColor: Colors.white,
                            side: const BorderSide(color: Color(0xFFA7F3D0)),
                            padding: const EdgeInsets.symmetric(vertical: 11),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              'Sertifikat / SPPT Lahan',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                                color: textDark,
                              ),
                            ),
                            Flexible(
                              child: Text(
                                removeCertificate
                                    ? 'Akan dihapus'
                                    : replacementCertificate?.name ??
                                        (land.dokumenSertifikatUrl != null
                                            ? 'Sudah terunggah'
                                            : 'Opsional'),
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: removeCertificate
                                      ? Colors.red
                                      : (replacementCertificate != null ||
                                              land.dokumenSertifikatUrl != null)
                                          ? primaryGreen
                                          : const Color(0xFF94A3B8),
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: isSaving
                                    ? null
                                    : () async {
                                        final image =
                                            await _pickImageWithSourceChoice(
                                                sheetContext);
                                        if (image != null &&
                                            sheetContext.mounted) {
                                          setSheetState(() {
                                            replacementCertificate = image;
                                            removeCertificate = false;
                                          });
                                        }
                                      },
                                icon: const Icon(Icons.description_outlined,
                                    size: 18),
                                label: const Text('Pilih / Ganti Sertifikat'),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: primaryGreen,
                                  backgroundColor: Colors.white,
                                  side:
                                      const BorderSide(color: Color(0xFFA7F3D0)),
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 11),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                              ),
                            ),
                            if (land.dokumenSertifikatUrl != null &&
                                !removeCertificate) ...[
                              const SizedBox(width: 8),
                              Container(
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFEF2F2),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                      color: const Color(0xFFFECACA)),
                                ),
                                child: IconButton(
                                  onPressed: isSaving
                                      ? null
                                      : () => setSheetState(() {
                                            replacementCertificate = null;
                                            removeCertificate = true;
                                          }),
                                  icon: const Icon(Icons.delete_outline,
                                      color: Colors.red, size: 20),
                                  tooltip: 'Hapus Sertifikat',
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  ElevatedButton(
                    onPressed: isSaving ? null : saveDocuments,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: primaryGreen,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      minimumSize: const Size.fromHeight(46),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: isSaving
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Text(
                            'Simpan Perubahan',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
                            ),
                          ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  // Kalkulasi Kuota Dinamis
  double get _totalUreaUsed => _scans
      .where((s) =>
          s.statusValidasi == 'VALID' &&
          s.jenisPupuk.toLowerCase().contains('urea'))
      .fold(0.0, (sum, s) => sum + s.jumlahKg);

  double get _totalNpkUsed => _scans
      .where((s) =>
          s.statusValidasi == 'VALID' &&
          s.jenisPupuk.toLowerCase().contains('npk'))
      .fold(0.0, (sum, s) => sum + s.jumlahKg);

  double get _totalPupukDigunakan => _totalUreaUsed + _totalNpkUsed;

  double get _kuotaDisetujuiUrea => _applications
      .where((a) => ['DISETUJUI', 'DIJADWALKAN_DISTRIBUSI', 'TERSALURKAN']
          .contains(a.status))
      .where((a) => (a.namaPupuk ?? '').toLowerCase().contains('urea'))
      .fold(0.0, (sum, a) => sum + (a.jumlahDisetujui ?? a.jumlahDiajukan));

  double get _sisaKuotaUrea =>
      _stats?.kuotaTersediaUrea ??
      max(0.0, _kuotaDisetujuiUrea - _totalUreaUsed);

  double get _kuotaDisetujuiNpk => _applications
      .where((a) => ['DISETUJUI', 'DIJADWALKAN_DISTRIBUSI', 'TERSALURKAN']
          .contains(a.status))
      .where((a) => (a.namaPupuk ?? '').toLowerCase().contains('npk'))
      .fold(0.0, (sum, a) => sum + (a.jumlahDisetujui ?? a.jumlahDiajukan));

  double get _sisaKuotaNpk =>
      _stats?.kuotaTersediaNpk ?? max(0.0, _kuotaDisetujuiNpk - _totalNpkUsed);

  double? get _distanceFromSelectedLand {
    final position = _scanLocation?.position;
    final land = _selectedDistribution;
    if (position == null || land?.latitude == null || land?.longitude == null) {
      return null;
    }
    return const Distance().as(
      LengthUnit.Meter,
      position,
      LatLng(land!.latitude!, land.longitude!),
    );
  }

  Future<void> _validateScanLocation() async {
    if (_selectedDistribution == null) {
      setState(() => _scanError = 'Tidak ada karung pupuk yang siap dibuka.');
      return;
    }
    setState(() {
      _isValidatingLocation = true;
      _scanError = null;
    });
    final location = await LocationService.getCurrentLocation();
    if (!mounted) return;
    if (!location.isSuccess) {
      setState(() {
        _scanLocation = location;
        _isValidatingLocation = false;
        _scanError = location.message;
      });
      return;
    }

    setState(() {
      _scanLocation = location;
      _isValidatingLocation = false;
      _pembukaanStep = 'scan';
      _scanQrToken = null;
      _pupukPhoto = null;
      _scanResult = null;
    });

    // Pastikan izin kamera diberikan dan kamera langsung aktif otomatis saat masuk langkah scan QR.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _pembukaanStep == 'scan' && _scanQrToken == null) {
        _restartQrScanner();
      }
    });
  }

  Future<bool> _ensureCameraPermission() async {
    final status = await Permission.camera.status;
    if (status.isGranted) return true;
    final requested = await Permission.camera.request();
    if (requested.isGranted) return true;
    if (requested.isPermanentlyDenied && mounted) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Izin kamera diperlukan'),
          content: const Text(
            'Izin kamera diblokir dari pengaturan perangkat. Buka Pengaturan lalu aktifkan Kamera untuk E-Pupuk.',
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Batal')),
            ElevatedButton(
              onPressed: () {
                Navigator.pop(context);
                openAppSettings();
              },
              child: const Text('Buka Pengaturan'),
            ),
          ],
        ),
      );
    }
    return false;
  }

  Future<void> _restartQrScanner() async {
    if (!await _ensureCameraPermission()) return;
    try {
      await _qrScannerController.start();
    } catch (_) {
      if (mounted) {
        setState(() => _scanError =
            'Kamera tidak dapat digunakan. Tutup aplikasi kamera lain lalu coba lagi.');
      }
    }
  }

  void _handleQrDetected(BarcodeCapture capture) {
    if (_scanQrToken != null) return;
    final token = capture.barcodes
        .map((barcode) => barcode.rawValue)
        .whereType<String>()
        .firstWhere((value) => value.trim().isNotEmpty, orElse: () => '');
    if (token.isEmpty) return;
    setState(() {
      _scanQrToken = token.trim();
      _scanError = null;
    });
    _qrScannerController.stop();
  }

  Future<void> _capturePupukPhoto() async {
    final image = await _imagePicker.pickImage(
      source: ImageSource.camera,
      imageQuality: 85,
    );
    if (!mounted || image == null) return;
    setState(() {
      _pupukPhoto = image;
      _scanError = null;
    });
  }

  Future<void> _submitBagOpening() async {
    final location = _scanLocation?.position;
    if (_scanQrToken == null || location == null || _pupukPhoto == null) {
      setState(() => _scanError =
          'Scan QR, ambil foto karung, dan validasi GPS terlebih dahulu.');
      return;
    }
    setState(() {
      _isSubmittingScan = true;
      _scanError = null;
    });
    final upload = await SubsidyService.uploadPupukPhoto(_pupukPhoto!.path);
    if (upload['success'] != true) {
      if (mounted) {
        setState(() {
          _isSubmittingScan = false;
          _scanError = upload['message']?.toString() ?? 'Foto gagal diunggah.';
        });
      }
      return;
    }

    final result = await SubsidyService.scanQrBag(
      qrToken: _scanQrToken!,
      latitude: location.latitude,
      longitude: location.longitude,
      fotoPupukUrl: upload['url'].toString(),
    );
    if (!mounted) return;
    setState(() {
      _scanResult = result;
      _isSubmittingScan = false;
      _pembukaanStep = result['success'] == true ? 'success' : 'result';
      _scanError = result['success'] == true
          ? null
          : result['message']?.toString() ?? 'Pembukaan karung ditolak.';
    });
    if (result['success'] == true) {
      await _loadAllData();
    }
  }

  void _handleLogout() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Konfirmasi Keluar'),
        content:
            const Text('Apakah Anda yakin ingin keluar dari Portal Petani?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Batal')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Keluar', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await AuthService.logout();
      if (mounted) {
        Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(builder: (context) => const LandingScreen()),
          (route) => false,
        );
      }
    }
  }

  // =========================================================================
  // APPBAR PERSIS SEPERTI DI GAMBAR
  // =========================================================================
  PreferredSizeWidget _buildCustomAppBar() {
    final displayName = _farmer?.nama ?? widget.user.nama;
    final initialLetter =
        displayName.isNotEmpty ? displayName[0].toUpperCase() : 'B';

    return AppBar(
      automaticallyImplyLeading: false,
      backgroundColor: Colors.white,
      elevation: 0,
      scrolledUnderElevation: 0,
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(1),
        child: Container(color: const Color(0xFFF1F5F9), height: 1),
      ),
      titleSpacing: 16,
      title: Row(
        children: [
          const AppLogo(size: 36, borderRadius: 10),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Text(
                  'E-PUPUK • KAB. MOJOKERTO',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.8,
                    color: Color(0xFF065F46),
                  ),
                ),
                Text(
                  _currentHeaderTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: textDark,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      actions: [
        // Bell Notification with dynamic badge
        Stack(
          alignment: Alignment.center,
          children: [
            IconButton(
              icon: const Icon(Icons.notifications_outlined,
                  color: Color(0xFF334155), size: 22),
              onPressed: _showNotificationsSheet,
            ),
            if (_unreadNotificationsCount > 0)
              Positioned(
                top: 8,
                right: 10,
                child: Container(
                  padding: const EdgeInsets.all(3),
                  decoration: const BoxDecoration(
                    color: Color(0xFFE11D48),
                    shape: BoxShape.circle,
                  ),
                  constraints:
                      const BoxConstraints(minWidth: 16, minHeight: 16),
                  child: Center(
                    child: Text(
                      '$_unreadNotificationsCount',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 9,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        // Avatar Circle "(B)" - ketuk untuk buka profil Akun persis PPL
        GestureDetector(
          onTap: () {
            setState(() {
              _bottomNavIndex = 4;
              _activeNav = 1;
            });
          },
          child: Container(
            width: 34,
            height: 34,
            margin: const EdgeInsets.symmetric(horizontal: 6),
            decoration: BoxDecoration(
              color: const Color(0xFFDCFCE7),
              shape: BoxShape.circle,
              border: Border.all(color: const Color(0xFF86EFAC), width: 1),
            ),
            child: Center(
              child: Text(
                initialLetter,
                style: const TextStyle(
                  color: Color(0xFF166534),
                  fontWeight: FontWeight.w900,
                  fontSize: 13,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
      ],
    );
  }

  void _showNotificationsSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (context, setSheetState) => SafeArea(
          top: false,
          child: Container(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.78,
            ),
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: const Color(0xFFCBD5E1),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(7),
                            decoration: BoxDecoration(
                              color: const Color(0xFFDCFCE7),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(Icons.notifications_active_rounded,
                                size: 18, color: primaryGreen),
                          ),
                          const SizedBox(width: 10),
                          const Flexible(
                            child: Text(
                              'Pemberitahuan & Status',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                                color: textDark,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (_unreadNotificationsCount > 0) ...[
                      const SizedBox(width: 8),
                      TextButton(
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 6),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: () async {
                          for (final n in _notifications) {
                            if (n['is_read'] != true && n['id'] is int) {
                              await PPLService.markNotificationRead(
                                      n['id'] as int)
                                  .catchError((_) {});
                            }
                          }
                          if (mounted) {
                            setState(() {
                              for (var n in _notifications) {
                                n['is_read'] = true;
                              }
                              _unreadNotificationsCount = 0;
                            });
                            setSheetState(() {});
                          }
                        },
                        child: const Text('Tandai Dibaca',
                            style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.bold,
                                color: primaryGreen)),
                      ),
                    ],
                  ],
                ),
              const Divider(height: 20),
              if (_notifications.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 36),
                  child: Center(
                    child: Column(
                      children: [
                        Icon(Icons.notifications_off_outlined,
                            size: 42, color: Color(0xFF94A3B8)),
                        SizedBox(height: 8),
                        Text(
                          'Belum ada notifikasi baru',
                          style: TextStyle(
                            fontSize: 13,
                            color: Color(0xFF64748B),
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              else
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: _notifications.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final notif = _notifications[index];
                      final isRead = notif['is_read'] == true;
                      final title =
                          notif['judul']?.toString() ?? 'Pemberitahuan Subsidi';
                      final body = notif['pesan']?.toString() ?? '';
                      final createdAt = notif['created_at']?.toString() ?? '';

                      return ListTile(
                        contentPadding: const EdgeInsets.symmetric(vertical: 4),
                        leading: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: isRead
                                ? const Color(0xFFF1F5F9)
                                : const Color(0xFFDCFCE7),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            isRead ? Icons.check : Icons.campaign_rounded,
                            size: 16,
                            color:
                                isRead ? const Color(0xFF94A3B8) : primaryGreen,
                          ),
                        ),
                        title: Text(
                          title,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight:
                                isRead ? FontWeight.w500 : FontWeight.bold,
                            color: textDark,
                          ),
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SizedBox(height: 2),
                            Text(
                              body,
                              style: const TextStyle(
                                  fontSize: 11.5, color: Color(0xFF475569)),
                            ),
                            if (createdAt.isNotEmpty) ...[
                              const SizedBox(height: 3),
                              Text(
                                createdAt.split('T').first,
                                style: const TextStyle(
                                    fontSize: 10, color: Color(0xFF94A3B8)),
                              ),
                            ],
                          ],
                        ),
                        onTap: isRead
                            ? null
                            : () async {
                                final id = notif['id'];
                                if (id is int) {
                                  await PPLService.markNotificationRead(id)
                                      .catchError((_) {});
                                  if (mounted) {
                                    setState(() {
                                      notif['is_read'] = true;
                                      _unreadNotificationsCount = _notifications
                                          .where((n) => n['is_read'] != true)
                                          .length;
                                    });
                                    setSheetState(() {});
                                  }
                                }
                              },
                      );
                    },
                  ),
                ),
            ],
          ),
          ),
        ),
      ),
    );
  }

  // =========================================================================
  // 3. 4 KPI CARDS (2x2 GRID) PERSIS SEPERTI DI GAMBAR
  // =========================================================================
  Widget _buildKpiGrid() {
    final activeCount = _stats?.aktif ??
        _applications
            .where((a) => !['TERSALURKAN', 'DITOLAK_BERKAS', 'DITOLAK_LAPANGAN']
                .contains(a.status))
            .length;

    return GridView.count(
      crossAxisCount: 2,
      crossAxisSpacing: 10,
      mainAxisSpacing: 10,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      childAspectRatio: 1.15,
      children: [
        // 1. Sisa Kuota Urea
        _buildExactKpiCard(
          title: 'SISA KUOTA UREA',
          valueNumber: '${_sisaKuotaUrea.toInt()}',
          unit: 'kg',
          subtitle: 'Dari kuota ${_kuotaDisetujuiUrea.toInt()} kg',
          icon: Icons.eco_rounded,
          iconBg: const Color(0xFFDCFCE7),
          iconColor: const Color(0xFF009B69),
          badgeText: 'Subsidi',
          badgeBg: const Color(0xFFF1F5F9),
          badgeTextColor: const Color(0xFF475569),
        ),
        // 2. Sisa Kuota NPK
        _buildExactKpiCard(
          title: 'SISA KUOTA NPK',
          valueNumber: '${_sisaKuotaNpk.toInt()}',
          unit: 'kg',
          subtitle: 'Dari kuota ${_kuotaDisetujuiNpk.toInt()} kg',
          icon: Icons.person_rounded,
          iconBg: const Color(0xFFE0F2FE),
          iconColor: const Color(0xFF0284C7),
          badgeText: 'Subsidi',
          badgeBg: const Color(0xFFE0F2FE),
          badgeTextColor: const Color(0xFF0369A1),
        ),
        // 3. Pengajuan Aktif
        _buildExactKpiCard(
          title: 'PENGAJUAN AKTIF',
          valueNumber: '$activeCount',
          unit: 'berkas',
          subtitle: 'Verifikasi & survei',
          icon: Icons.sync_rounded,
          iconBg: const Color(0xFFFEF3C7),
          iconColor: const Color(0xFFD97706),
          badgeText: 'Aktif',
          badgeBg: const Color(0xFFFEF3C7),
          badgeTextColor: const Color(0xFFB45309),
        ),
        // 4. Pupuk Digunakan
        _buildExactKpiCard(
          title: 'PUPUK DIGUNAKAN',
          valueNumber: '${_totalPupukDigunakan.toInt()}',
          unit: 'kg',
          subtitle: 'GPS Terverifikasi',
          icon: Icons.verified_user_rounded,
          iconBg: const Color(0xFFF3E8FF),
          iconColor: const Color(0xFF7C3AED),
          badgeText: 'Tervalidasi',
          badgeBg: const Color(0xFFF3E8FF),
          badgeTextColor: const Color(0xFF6D28D9),
        ),
      ],
    );
  }

  Widget _buildExactKpiCard({
    required String title,
    required String valueNumber,
    required String unit,
    required String subtitle,
    required IconData icon,
    required Color iconBg,
    required Color iconColor,
    required String badgeText,
    required Color badgeBg,
    required Color badgeTextColor,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderGray),
        boxShadow: const [
          BoxShadow(
            color: Color(0x05000000),
            blurRadius: 4,
            offset: Offset(0, 1),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          // Top Row: Title + Circular Icon
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF64748B),
                    letterSpacing: 0.3,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  color: iconBg,
                  shape: BoxShape.circle,
                ),
                child: Center(
                  child: Icon(icon, color: iconColor, size: 14),
                ),
              ),
            ],
          ),
          // Value Number + Unit
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Flexible(
                child: Text(
                  valueNumber,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.w900,
                    color: textDark,
                    letterSpacing: -0.5,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Text(
                unit,
                maxLines: 1,
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                  color: Color(0xFF64748B),
                ),
              ),
            ],
          ),
          // Bottom Row: Subtitle + Badge
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 9.5,
                    color: Color(0xFF94A3B8),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                decoration: BoxDecoration(
                  color: badgeBg,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  badgeText,
                  style: TextStyle(
                    color: badgeTextColor,
                    fontSize: 8.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // =========================================================================
  // 4b. RINGKASAN KUOTA DASHBOARD PERSIS SCREENSHOT DASHBOARD
  // =========================================================================
  Widget _buildDashboardRingkasanKuotaCard() {
    final double ureaPercent =
        _kuotaDisetujuiUrea > 0 ? (_totalUreaUsed / _kuotaDisetujuiUrea) : 0.0;
    final double npkPercent =
        _kuotaDisetujuiNpk > 0 ? (_totalNpkUsed / _kuotaDisetujuiNpk) : 0.0;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderGray),
        boxShadow: const [
          BoxShadow(
            color: Color(0x05000000),
            blurRadius: 4,
            offset: Offset(0, 1),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header: Icon + Title + Detail >
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Expanded(
                child: Row(
                  children: [
                    Icon(Icons.pie_chart_outline_rounded,
                        color: primaryGreen, size: 18),
                    SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        'Ringkasan Kuota (Musim Tanam 2026)',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 12.5,
                          color: textDark,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              InkWell(
                onTap: () => setState(() => _activeNav = 5),
                borderRadius: BorderRadius.circular(6),
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Detail',
                        style: TextStyle(
                          color: primaryGreen,
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      SizedBox(width: 2),
                      Icon(Icons.chevron_right_rounded,
                          size: 15, color: primaryGreen),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // 1. UREA BERSUBSIDI
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFF1F5F9)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Expanded(
                      child: Text(
                        'UREA BERSUBSIDI',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 12,
                          color: textDark,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 2.5),
                        decoration: BoxDecoration(
                          color: const Color(0xFFDCFCE7),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                              color: const Color(0xFF86EFAC), width: 0.8),
                        ),
                        child: Text(
                          'Sisa ${_sisaKuotaUrea.toInt()} kg',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xFF166534),
                            fontSize: 9.5,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Text(
                        'Kuota Disetujui: ${_kuotaDisetujuiUrea.toInt()} kg',
                        style: const TextStyle(
                            color: Color(0xFF64748B), fontSize: 10),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        'Sudah Digunakan: ${_totalUreaUsed.toInt()} kg',
                        style: const TextStyle(
                            color: textDark,
                            fontWeight: FontWeight.bold,
                            fontSize: 10),
                        textAlign: TextAlign.end,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: ureaPercent.clamp(0.0, 1.0),
                    minHeight: 6,
                    backgroundColor: const Color(0xFFE2E8F0),
                    color: primaryGreen,
                  ),
                ),
                const SizedBox(height: 3),
                Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    '${(ureaPercent * 100).toInt()}% kuota terpakai',
                    style: const TextStyle(
                        color: Color(0xFF94A3B8), fontSize: 9.5),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),

          // 2. NPK PHONSKA
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFF1F5F9)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Expanded(
                      child: Text(
                        'NPK PHONSKA',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 12,
                          color: textDark,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 2.5),
                        decoration: BoxDecoration(
                          color: const Color(0xFFE0F2FE),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                              color: const Color(0xFFBAE6FD), width: 0.8),
                        ),
                        child: Text(
                          'Sisa ${_sisaKuotaNpk.toInt()} kg',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xFF0369A1),
                            fontSize: 9.5,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Text(
                        'Kuota Disetujui: ${_kuotaDisetujuiNpk.toInt()} kg',
                        style: const TextStyle(
                            color: Color(0xFF64748B), fontSize: 10),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        'Sudah Digunakan: ${_totalNpkUsed.toInt()} kg',
                        style: const TextStyle(
                            color: textDark,
                            fontWeight: FontWeight.bold,
                            fontSize: 10),
                        textAlign: TextAlign.end,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: npkPercent.clamp(0.0, 1.0),
                    minHeight: 6,
                    backgroundColor: const Color(0xFFE2E8F0),
                    color: const Color(0xFF2563EB),
                  ),
                ),
                const SizedBox(height: 3),
                Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    '${(npkPercent * 100).toInt()}% kuota terpakai',
                    style: const TextStyle(
                        color: Color(0xFF94A3B8), fontSize: 9.5),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // =========================================================================
  // 4c. STATUS PENGAJUAN TERKINI DASHBOARD PERSIS SCREENSHOT DASHBOARD & WEB
  // =========================================================================
  Widget _buildDashboardStatusPengajuanTerkini() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Section Header
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Status Pengajuan Terkini',
                    style: TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 14,
                      color: textDark,
                    ),
                  ),
                  SizedBox(height: 2),
                  Text(
                    'Lacak perkembangan verifikasi & survei lahan',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Color(0xFF64748B),
                      fontSize: 10.5,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            InkWell(
              onTap: () => setState(() => _activeNav = 4),
              borderRadius: BorderRadius.circular(6),
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Lihat Semua',
                      style: TextStyle(
                        color: primaryGreen,
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    SizedBox(width: 2),
                    Icon(Icons.chevron_right_rounded,
                        size: 15, color: primaryGreen),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),

        if (_applications.isNotEmpty) ...[
          for (int i = 0; i < _applications.take(2).length; i++) ...[
            if (i > 0) const SizedBox(height: 12),
            _buildDashboardApplicationCard(
              id: '#${_applications[i].id}',
              title: 'Pupuk ${_applications[i].namaPupuk ?? "Urea Bersubsidi"}',
              weightChange:
                  '— ${(_applications[i].jumlahDisetujui ?? _applications[i].jumlahDiajukan).toStringAsFixed(2)} kg',
              location:
                  'Lahan: ${_applications[i].lokasiLahan ?? "Lokasi belum tercatat"}',
              status: _applications[i].status,
            ),
          ],
        ] else
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 18),
            child: Text('Belum ada pengajuan pupuk.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Color(0xFF64748B), fontSize: 12)),
          ),
      ],
    );
  }

  Widget _buildMiniStatusBadge(String status) {
    Color bg;
    Color border;
    Color textColor;
    IconData icon;
    String label;

    switch (status) {
      case 'DIAJUKAN':
        bg = const Color(0xFFF1F5F9);
        border = const Color(0xFFCBD5E1);
        textColor = const Color(0xFF475569);
        icon = Icons.send_rounded;
        label = 'Diajukan';
        break;
      case 'MENUNGGU_VERIFIKASI_BERKAS':
        bg = const Color(0xFFFFFBEB);
        border = const Color(0xFFFDE68A);
        textColor = const Color(0xFFD97706);
        icon = Icons.access_time_rounded;
        label = 'Menunggu Verifikasi';
        break;
      case 'PERLU_PERBAIKAN_BERKAS':
        bg = const Color(0xFFFFEDD5);
        border = const Color(0xFFFDBA74);
        textColor = const Color(0xFFC2410C);
        icon = Icons.warning_amber_rounded;
        label = 'Perlu Perbaikan';
        break;
      case 'DITOLAK_BERKAS':
      case 'DITOLAK_LAPANGAN':
        bg = const Color(0xFFFFE4E6);
        border = const Color(0xFFFDA4AF);
        textColor = const Color(0xFFBE123C);
        icon = Icons.cancel_outlined;
        label = 'Ditolak';
        break;
      case 'BERKAS_TERVERIFIKASI':
        bg = const Color(0xFFCCFBF1);
        border = const Color(0xFF5EEAD4);
        textColor = const Color(0xFF0F766E);
        icon = Icons.verified_user_outlined;
        label = 'Berkas Terverifikasi';
        break;
      case 'DITUGASKAN_KE_PPL':
        bg = const Color(0xFFE0F2FE);
        border = const Color(0xFF7DD3FC);
        textColor = const Color(0xFF0369A1);
        icon = Icons.person_outline_rounded;
        label = 'Ditugaskan ke PPL';
        break;
      case 'SURVEI_LAPANGAN':
        bg = const Color(0xFFE0E7FF);
        border = const Color(0xFFA5B4FC);
        textColor = const Color(0xFF4338CA);
        icon = Icons.location_on_outlined;
        label = 'Sedang Survei Fisik';
        break;
      case 'MENUNGGU_PERSETUJUAN_AKHIR':
        bg = const Color(0xFFF3E8FF);
        border = const Color(0xFFD8B4FE);
        textColor = const Color(0xFF7E22CE);
        icon = Icons.access_time_rounded;
        label = 'Persetujuan Akhir';
        break;
      case 'DISETUJUI':
      case 'DIJADWALKAN_DISTRIBUSI':
        bg = const Color(0xFFDCFCE7);
        border = const Color(0xFF86EFAC);
        textColor = const Color(0xFF166534);
        icon = Icons.check_circle_outline_rounded;
        label = 'Siap Diambil (QR Terbit)';
        break;
      case 'TERSALURKAN':
        bg = const Color(0xFF009B69);
        border = const Color(0xFF009B69);
        textColor = Colors.white;
        icon = Icons.check_circle_rounded;
        label = 'Telah Disalurkan';
        break;
      default:
        bg = const Color(0xFFDCFCE7);
        border = const Color(0xFF86EFAC);
        textColor = const Color(0xFF166534);
        icon = Icons.check_circle_outline_rounded;
        label = 'Siap Diambil (QR Terbit)';
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: border, width: 0.8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 10, color: textColor),
          const SizedBox(width: 3.5),
          Text(
            label,
            style: TextStyle(
              color: textColor,
              fontSize: 9,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDashboardApplicationCard({
    required String id,
    required String title,
    required String weightChange,
    required String location,
    required String status,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderGray),
        boxShadow: const [
          BoxShadow(
            color: Color(0x05000000),
            blurRadius: 4,
            offset: Offset(0, 1),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top Row: #id title — weight on left, badge on right
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          '$id ',
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF64748B),
                            fontSize: 12,
                          ),
                        ),
                        Expanded(
                          child: Text(
                            '$title $weightChange',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 12.5,
                              color: textDark,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        const Icon(Icons.location_on_outlined,
                            size: 12, color: Color(0xFF94A3B8)),
                        const SizedBox(width: 3),
                        Expanded(
                          child: Text(
                            location,
                            style: const TextStyle(
                                color: Color(0xFF64748B), fontSize: 10),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _buildMiniStatusBadge(status),
            ],
          ),
          const SizedBox(height: 14),

          // Stepper persis web ProgressStepper
          _buildDashboardMiniStepper(status: status),
        ],
      ),
    );
  }

  Widget _buildDashboardMiniStepper({required String status}) {
    return _buildWebProgressStepper(status);
  }

  // =========================================================================
  // 5. RINGKASAN KUOTA (MUSIM TANAM 2026) PERSIS SEPERTI DI GAMBAR
  // =========================================================================
  Widget _buildRingkasanKuotaCard() {
    final double ureaPercent =
        _kuotaDisetujuiUrea > 0 ? (_totalUreaUsed / _kuotaDisetujuiUrea) : 0.0;
    final double npkPercent =
        _kuotaDisetujuiNpk > 0 ? (_totalNpkUsed / _kuotaDisetujuiNpk) : 0.0;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: borderGray),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Row persis Screenshot 3
          const Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.access_time_rounded, size: 22, color: primaryGreen),
              SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Kuota Pupuk Saya (Tahun Anggaran 2026)',
                      style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 14,
                          color: textDark),
                    ),
                    SizedBox(height: 2),
                    Text(
                      'Pantau kuota alokasi resmi dari RDKK Dinas Pertanian Kabupaten Mojokerto dan rincian penggunaan di lahan',
                      style: TextStyle(
                          color: Color(0xFF64748B),
                          fontSize: 10.5,
                          height: 1.3),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // 1. Card UREA BERSUBSIDI
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: const Color(0xFF00875A),
                              borderRadius: BorderRadius.circular(9),
                            ),
                            child: const Center(
                              child: Text(
                                'Ur',
                                style: TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 14),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          const Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'UREA BERSUBSIDI',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      fontWeight: FontWeight.w900,
                                      fontSize: 12.5,
                                      color: textDark),
                                ),
                                SizedBox(height: 1),
                                Text(
                                  'Pupuk Tunggal Nitrogen',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      color: Color(0xFF64748B), fontSize: 10),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: const Color(0xFFDCFCE7),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                            color: const Color(0xFF86EFAC), width: 0.8),
                      ),
                      child: const Text(
                        'Musim Tanam',
                        style: TextStyle(
                            color: Color(0xFF166534),
                            fontSize: 9.5,
                            fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFF1F5F9)),
                  ),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('Kuota Disetujui:',
                              style: TextStyle(
                                  color: Color(0xFF64748B), fontSize: 11)),
                          Text(
                            '${_kuotaDisetujuiUrea > 0 ? _kuotaDisetujuiUrea.toInt() : 0} kg',
                            style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                color: textDark,
                                fontSize: 11.5),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('Sudah Digunakan:',
                              style: TextStyle(
                                  color: Color(0xFF64748B), fontSize: 11)),
                          Text(
                            '${_totalUreaUsed.toInt()} kg',
                            style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                color: textDark,
                                fontSize: 11.5),
                          ),
                        ],
                      ),
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 6),
                        child: Divider(height: 1, color: Color(0xFFE2E8F0)),
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('Sisa Kuota:',
                              style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: textDark,
                                  fontSize: 11.5)),
                          Text(
                            '${_sisaKuotaUrea.toInt()} kg',
                            style: const TextStyle(
                                fontWeight: FontWeight.w900,
                                color: textDark,
                                fontSize: 12.5),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Kemajuan Penggunaan',
                        style:
                            TextStyle(fontSize: 10, color: Color(0xFF64748B))),
                    Text('${(ureaPercent * 100).toInt()}%',
                        style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: textDark)),
                  ],
                ),
                const SizedBox(height: 4),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: ureaPercent.clamp(0.0, 1.0),
                    backgroundColor: const Color(0xFFE2E8F0),
                    color: primaryGreen,
                    minHeight: 5,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // 2. Card NPK PHONSKA
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: const Color(0xFF2563EB),
                              borderRadius: BorderRadius.circular(9),
                            ),
                            child: const Center(
                              child: Text(
                                'NPK',
                                style: TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 11.5),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          const Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'NPK PHONSKA',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      fontWeight: FontWeight.w900,
                                      fontSize: 12.5,
                                      color: textDark),
                                ),
                                SizedBox(height: 1),
                                Text(
                                  'Pupuk Majemuk N-P-K',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      color: Color(0xFF64748B), fontSize: 10),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: const Color(0xFFDBEAFE),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                            color: const Color(0xFF93C5FD), width: 0.8),
                      ),
                      child: const Text(
                        'Musim Tanam',
                        style: TextStyle(
                            color: Color(0xFF1E40AF),
                            fontSize: 9.5,
                            fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFF1F5F9)),
                  ),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('Kuota Disetujui:',
                              style: TextStyle(
                                  color: Color(0xFF64748B), fontSize: 11)),
                          Text(
                            '${_kuotaDisetujuiNpk > 0 ? _kuotaDisetujuiNpk.toInt() : 0} kg',
                            style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                color: textDark,
                                fontSize: 11.5),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('Sudah Digunakan:',
                              style: TextStyle(
                                  color: Color(0xFF64748B), fontSize: 11)),
                          Text(
                            '${_totalNpkUsed.toInt()} kg',
                            style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                color: textDark,
                                fontSize: 11.5),
                          ),
                        ],
                      ),
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 6),
                        child: Divider(height: 1, color: Color(0xFFE2E8F0)),
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('Sisa Kuota:',
                              style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: textDark,
                                  fontSize: 11.5)),
                          Text(
                            '${_sisaKuotaNpk.toInt()} kg',
                            style: const TextStyle(
                                fontWeight: FontWeight.w900,
                                color: textDark,
                                fontSize: 12.5),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Kemajuan Penggunaan',
                        style:
                            TextStyle(fontSize: 10, color: Color(0xFF64748B))),
                    Text('${(npkPercent * 100).toInt()}%',
                        style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: textDark)),
                  ],
                ),
                const SizedBox(height: 4),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: npkPercent.clamp(0.0, 1.0),
                    backgroundColor: const Color(0xFFE2E8F0),
                    color: const Color(0xFF2563EB),
                    minHeight: 5,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // 3. Info Banner Edukasi SK Bupati & e-RDKK
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFF0FDF4),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFBBF7D0)),
            ),
            child: const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.info_outline_rounded,
                    color: Color(0xFF16A34A), size: 18),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Alokasi kuota pupuk diperbarui secara berkala sesuai SK Bupati dan penetapan definitif e-RDKK per siklus musim tanam berjalan.',
                    style: TextStyle(
                        color: Color(0xFF166534), fontSize: 10.5, height: 1.35),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // =========================================================================
  // 6. STATUS PENGAJUAN TERKINI + STEPPER BERES (TIDAK OVERFLOW/RUSAK)
  // =========================================================================
  Widget _buildStatusPengajuanTerkiniSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.access_time_rounded,
                      size: 22, color: primaryGreen),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Status & Progres Pengajuan (${_applications.length})',
                          style: const TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 14.5,
                              color: textDark),
                        ),
                        const SizedBox(height: 2),
                        const Text(
                          'Pantau alur verifikasi berkas hingga penerbitan QR karung',
                          style: TextStyle(
                              color: Color(0xFF64748B),
                              fontSize: 10,
                              height: 1.2),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(
            color: const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _buildStagePill('1', 'Pengajuan'),
                const Icon(Icons.chevron_right,
                    size: 13, color: Color(0xFF94A3B8)),
                _buildStagePill('2', 'Verif Berkas'),
                const Icon(Icons.chevron_right,
                    size: 13, color: Color(0xFF94A3B8)),
                _buildStagePill('3', 'PPL Lapangan'),
                const Icon(Icons.chevron_right,
                    size: 13, color: Color(0xFF94A3B8)),
                _buildStagePill('4', 'Survei Fisik'),
                const Icon(Icons.chevron_right,
                    size: 13, color: Color(0xFF94A3B8)),
                _buildStagePill('5', 'Persetujuan'),
                const Icon(Icons.chevron_right,
                    size: 13, color: Color(0xFF94A3B8)),
                _buildStagePill('6', 'Ambil Pupuk'),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        if (_applications.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 20),
            child: Text('Belum ada pengajuan pupuk.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Color(0xFF64748B), fontSize: 12)),
          )
        else
          for (int i = 0; i < _applications.take(3).length; i++) ...[
            if (i > 0) const SizedBox(height: 12),
            _buildExactWebStepperCard(
              id: '#${_applications[i].id}',
              name: _applications[i].namaPupuk ?? 'Jenis pupuk',
              weight:
                  '${(_applications[i].jumlahDisetujui ?? _applications[i].jumlahDiajukan).toStringAsFixed(0)} kg',
              date: _applications[i].createdAt ?? '-',
              location:
                  'Lahan: ${_applications[i].lokasiLahan ?? "Lokasi belum tercatat"}',
              status: _applications[i].status,
              adminNote: _applications[i].catatanAdminBerkas,
              hasPplSurvey: _applications[i].surveyRekomendasi != null,
              surveyPhotoUrl: _applications[i].surveyFotoUrl,
            ),
          ],
      ],
    );
  }

  Widget _buildStagePill(String number, String title) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 2),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: const Color(0xFFCBD5E1), width: 0.8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircleAvatar(
            radius: 6.5,
            backgroundColor: primaryGreen,
            child: Text(
              number,
              style: const TextStyle(
                fontSize: 8,
                color: Colors.white,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          const SizedBox(width: 4),
          Text(
            title,
            style: const TextStyle(
              fontSize: 9.5,
              fontWeight: FontWeight.w600,
              color: textDark,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildExactWebStepperCard({
    required String id,
    required String name,
    required String weight,
    String? date,
    required String location,
    required String status,
    String? adminNote,
    bool hasPplSurvey = false,
    String? surveyPhotoUrl,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: borderGray),
        boxShadow: const [
          BoxShadow(
            color: Color(0x05000000),
            blurRadius: 6,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top Row: Title + Weight on Left, Status Badge on Right
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    RichText(
                      text: TextSpan(
                        style: const TextStyle(fontSize: 13, color: textDark),
                        children: [
                          TextSpan(
                            text: '$id ',
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF64748B),
                            ),
                          ),
                          TextSpan(
                            text: '$name — ',
                            style: const TextStyle(fontWeight: FontWeight.w900),
                          ),
                          TextSpan(
                            text: weight,
                            style: const TextStyle(fontWeight: FontWeight.w900),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${date != null ? "Diajukan: $date • " : ""}$location',
                      style: const TextStyle(
                          color: Color(0xFF64748B), fontSize: 11),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _buildExactStatusBadge(status),
            ],
          ),
          const SizedBox(height: 18),

          // THE EXACT PROGRESS STEPPER WITH LINES AND CIRCLES
          _buildWebProgressStepper(status),

          // Alert Catatan Verifikasi Admin persis Screenshot 1
          if (adminNote != null) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFFDE68A)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.warning_amber_rounded,
                      size: 17, color: Color(0xFFD97706)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: RichText(
                      text: TextSpan(
                        style: const TextStyle(
                            fontSize: 11, color: Color(0xFF92400E)),
                        children: [
                          const TextSpan(
                              text: 'Catatan Verifikasi Admin: ',
                              style: TextStyle(fontWeight: FontWeight.bold)),
                          TextSpan(text: adminNote),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          // Box Hasil Survei Petugas PPL persis Screenshot 1
          if (hasPplSurvey) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFF0F9FF),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFBAE6FD)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Hasil Survei Petugas PPL:',
                      style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 11.5,
                          color: Color(0xFF0369A1))),
                  const SizedBox(height: 3),
                  const Text(
                      'Kondisi Lahan: BAIK | Tanaman: SESUAI | Rekomendasi: SETUJU',
                      style:
                          TextStyle(fontSize: 10.5, color: Color(0xFF0284C7))),
                  const SizedBox(height: 8),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      side:
                          const BorderSide(color: Color(0xFF0284C7), width: 1),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(6)),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: () {
                      _showSurveyPhotoDialog(
                        appId: id,
                        lokasi: location,
                        photoUrl: surveyPhotoUrl,
                      );
                    },
                    child: const Text('Lihat Foto Survei',
                        style: TextStyle(
                            fontSize: 10.5,
                            color: Color(0xFF0284C7),
                            fontWeight: FontWeight.w600)),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  void _showSurveyPhotoDialog({
    required String appId,
    required String lokasi,
    String? photoUrl,
  }) {
    final fullUrl = photoUrl == null || photoUrl.isEmpty
        ? null
        : (photoUrl.startsWith('http')
            ? photoUrl
            : Uri.parse(ApiConfig.baseUrl).resolve(photoUrl).toString());

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        titlePadding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        contentPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: const Color(0xFFE0F2FE),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(Icons.photo_camera_back_outlined,
                  size: 18, color: Color(0xFF0284C7)),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Dokumentasi Survei PPL',
                      style:
                          TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
                  Text('$appId • $lokasi',
                      style: const TextStyle(
                          fontSize: 11, color: Color(0xFF64748B))),
                ],
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: fullUrl != null
                  ? Image.network(
                      fullUrl,
                      height: 220,
                      fit: BoxFit.cover,
                      loadingBuilder: (context, child, progress) {
                        if (progress == null) return child;
                        return Container(
                          height: 220,
                          color: const Color(0xFFF1F5F9),
                          child: const Center(
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        );
                      },
                      errorBuilder: (context, error, stackTrace) =>
                          _buildFallbackSurveyPhotoCard(appId, lokasi),
                    )
                  : _buildFallbackSurveyPhotoCard(appId, lokasi),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFF0FDF4),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFBBF7D0)),
              ),
              child: const Row(
                children: [
                  Icon(Icons.verified_rounded, size: 16, color: primaryGreen),
                  SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Verifikasi fisik poligon sawah dan komoditas cocok dengan peta satelit.',
                      style: TextStyle(
                          fontSize: 10.5,
                          color: Color(0xFF166534),
                          fontWeight: FontWeight.w500),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Tutup',
                style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  Widget _buildFallbackSurveyPhotoCard(String appId, String lokasi) {
    return Container(
      height: 200,
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(12),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF064E3B), Color(0xFF042F2E)],
        ),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.satellite_alt_rounded,
              size: 40, color: Color(0xFF6EE7B7)),
          const SizedBox(height: 10),
          const Text(
            'Survei Citra & Fisik PPL',
            style: TextStyle(
                color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
          ),
          const SizedBox(height: 4),
          Text(
            'Lahan: $lokasi\nStatus Geofence: Terverifikasi PPL',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFFD1FAE5), fontSize: 10.5),
          ),
        ],
      ),
    );
  }

  Widget _buildExactStatusBadge(String status) {
    Color bg;
    Color border;
    Color textColor;
    IconData icon;
    String label;

    switch (status) {
      case 'DIAJUKAN':
        bg = const Color(0xFFF1F5F9);
        border = const Color(0xFFCBD5E1);
        textColor = const Color(0xFF475569);
        icon = Icons.send_rounded;
        label = 'Diajukan';
        break;
      case 'MENUNGGU_VERIFIKASI_BERKAS':
        bg = const Color(0xFFFFFBEB);
        border = const Color(0xFFFDE68A);
        textColor = const Color(0xFFD97706);
        icon = Icons.access_time_rounded;
        label = 'Menunggu Verifikasi Berkas';
        break;
      case 'PERLU_PERBAIKAN_BERKAS':
        bg = const Color(0xFFFFEDD5);
        border = const Color(0xFFFDBA74);
        textColor = const Color(0xFFC2410C);
        icon = Icons.warning_amber_rounded;
        label = 'Perlu Perbaikan Berkas';
        break;
      case 'DITOLAK_BERKAS':
      case 'DITOLAK_LAPANGAN':
        bg = const Color(0xFFFFE4E6);
        border = const Color(0xFFFDA4AF);
        textColor = const Color(0xFFBE123C);
        icon = Icons.cancel_outlined;
        label = 'Ditolak';
        break;
      case 'BERKAS_TERVERIFIKASI':
        bg = const Color(0xFFCCFBF1);
        border = const Color(0xFF5EEAD4);
        textColor = const Color(0xFF0F766E);
        icon = Icons.verified_user_outlined;
        label = 'Berkas Terverifikasi';
        break;
      case 'DITUGASKAN_KE_PPL':
        bg = const Color(0xFFE0F2FE);
        border = const Color(0xFF7DD3FC);
        textColor = const Color(0xFF0369A1);
        icon = Icons.person_outline_rounded;
        label = 'Ditugaskan ke PPL';
        break;
      case 'SURVEI_LAPANGAN':
        bg = const Color(0xFFE0E7FF);
        border = const Color(0xFFA5B4FC);
        textColor = const Color(0xFF4338CA);
        icon = Icons.location_on_outlined;
        label = 'Sedang Survei Fisik PPL';
        break;
      case 'MENUNGGU_PERSETUJUAN_AKHIR':
        bg = const Color(0xFFFAF5FF);
        border = const Color(0xFFD8B4FE);
        textColor = const Color(0xFF7E22CE);
        icon = Icons.access_time_rounded;
        label = 'Menunggu Persetujuan Akhir';
        break;
      case 'DISETUJUI':
      case 'DIJADWALKAN_DISTRIBUSI':
        bg = const Color(0xFFDCFCE7);
        border = const Color(0xFF86EFAC);
        textColor = const Color(0xFF166534);
        icon = Icons.check_circle_outline_rounded;
        label = 'Siap Diambil (QR Terbit)';
        break;
      case 'TERSALURKAN':
        bg = const Color(0xFF009B69);
        border = const Color(0xFF009B69);
        textColor = Colors.white;
        icon = Icons.check_circle_rounded;
        label = 'Telah Disalurkan';
        break;
      default:
        bg = const Color(0xFFF1F5F9);
        border = const Color(0xFFCBD5E1);
        textColor = const Color(0xFF475569);
        icon = Icons.info_outline;
        label = status.replaceAll('_', ' ');
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: border, width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: textColor),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              color: textColor,
              fontSize: 10,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWebProgressStepper(String status) {
    int currentStage = 1;
    switch (status) {
      case 'DIAJUKAN':
        currentStage = 1;
        break;
      case 'MENUNGGU_VERIFIKASI_BERKAS':
      case 'PERLU_PERBAIKAN_BERKAS':
        currentStage = 2;
        break;
      case 'BERKAS_TERVERIFIKASI':
      case 'DITUGASKAN_KE_PPL':
        currentStage = 3;
        break;
      case 'SURVEI_LAPANGAN':
        currentStage = 4;
        break;
      case 'MENUNGGU_PERSETUJUAN_AKHIR':
        currentStage = 5;
        break;
      case 'DISETUJUI':
      case 'DIJADWALKAN_DISTRIBUSI':
        currentStage = 6;
        break;
      case 'TERSALURKAN':
        currentStage = 7; // All 6 stages completed!
        break;
      default:
        currentStage = 1;
    }

    final stages = [
      {
        'id': 1,
        'line1': 'Pengajuan',
        'line2': '',
        'icon': Icons.access_time_rounded
      },
      {
        'id': 2,
        'line1': 'Verifikasi',
        'line2': 'Berkas',
        'icon': Icons.shield_outlined
      },
      {
        'id': 3,
        'line1': 'Penugasan',
        'line2': 'PPL',
        'icon': Icons.person_outline_rounded
      },
      {
        'id': 4,
        'line1': 'Survei',
        'line2': 'Lapangan',
        'icon': Icons.location_on_outlined
      },
      {
        'id': 5,
        'line1': 'Persetujuan',
        'line2': 'Admin',
        'icon': Icons.workspace_premium_rounded
      },
      {
        'id': 6,
        'line1': 'Penggunaan',
        'line2': 'Pupuk',
        'icon': Icons.inventory_2_outlined
      },
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        // Lebar minimum 560px agar garis horisontal panjang dan proporsional persis tampilan web
        const double minWidth = 560.0;
        final double contentWidth =
            constraints.maxWidth < minWidth ? minWidth : constraints.maxWidth;

        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          child: SizedBox(
            width: contentWidth,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ...stages.map((stage) {
                  final int id = stage['id'] as int;
                  final bool isDone = currentStage > id;
                  final bool isActive = currentStage == id;
                  final String line1 = stage['line1'] as String;
                  final String line2 = stage['line2'] as String;
                  final IconData defaultIcon = stage['icon'] as IconData;

                  final Color lineBg = isDone || isActive
                      ? const Color(0xFF009B69)
                      : const Color(0xFFE2E8F0);
                  Color circleBg;
                  Color circleBorder;
                  Widget iconWidget;

                  if (isDone) {
                    circleBg = const Color(0xFF009B69);
                    circleBorder = const Color(0xFF009B69);
                    iconWidget = const Icon(Icons.check_rounded,
                        color: Colors.white, size: 15);
                  } else if (isActive) {
                    circleBg = const Color(0xFF2563EB); // Vibrant Blue
                    circleBorder = const Color(0xFF93C5FD); // Ring
                    iconWidget =
                        Icon(defaultIcon, color: Colors.white, size: 14);
                  } else {
                    circleBg = Colors.white;
                    circleBorder = const Color(0xFFCBD5E1);
                    iconWidget = Icon(defaultIcon,
                        color: const Color(0xFF94A3B8), size: 13.5);
                  }

                  return Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        // Top: Track line leading to Circle Checkpoint
                        SizedBox(
                          height: 30,
                          child: Row(
                            children: [
                              // Line segment to the left of the node
                              Expanded(
                                child: Container(
                                  height: 2.5,
                                  color: lineBg,
                                ),
                              ),
                              // Node Checkpoint Circle
                              Container(
                                width: 26,
                                height: 26,
                                decoration: BoxDecoration(
                                  color: circleBg,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: circleBorder,
                                    width: isActive ? 2.5 : 1.5,
                                  ),
                                  boxShadow: isActive
                                      ? [
                                          BoxShadow(
                                            color: const Color(0xFF2563EB)
                                                .withValues(alpha: 0.35),
                                            blurRadius: 8,
                                            spreadRadius: 2,
                                          ),
                                        ]
                                      : null,
                                ),
                                child: Center(child: iconWidget),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),
                        // Bottom: Stage label placed under the line segment to the left
                        Padding(
                          padding: const EdgeInsets.only(right: 14),
                          child: Text(
                            line2.isEmpty ? line1 : '$line1\n$line2',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 10,
                              height: 1.25,
                              fontWeight: isDone || isActive
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: isActive
                                  ? const Color(0xFF2563EB)
                                  : (isDone
                                      ? textDark
                                      : const Color(0xFF94A3B8)),
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                }),
                // Trailing end tail after step 6 (persis seperti di web!)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      height: 30,
                      child: Center(
                        child: Container(
                          width: 20,
                          height: 2.5,
                          color: currentStage >= 6
                              ? const Color(0xFF009B69)
                              : const Color(0xFFE2E8F0),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    const SizedBox(width: 20, height: 26),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // =========================================================================
  // BOTTOM NAVIGATION BAR DENGAN TOMBOL SCAN QR DI TENGAH PERSIS GAMBAR
  // =========================================================================
  Widget _buildCustomBottomBar() {
    return SafeArea(
      top: false,
      child: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: Color(0xFFF1F5F9), width: 1)),
          boxShadow: [
            BoxShadow(
              color: Color(0x0A000000),
              blurRadius: 10,
              offset: Offset(0, -3),
            ),
          ],
        ),
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        child: Row(
          children: [
            // 1. Beranda
            Expanded(
              child: _bottomNavItem(
                index: 0,
                label: 'Beranda',
                icon: Icons.home_rounded,
                isSelected: _bottomNavIndex == 0,
                onTap: () {
                  setState(() {
                    _bottomNavIndex = 0;
                    _activeNav = 0;
                  });
                },
              ),
            ),
            // 2. Lahan
            Expanded(
              child: _bottomNavItem(
                index: 1,
                label: 'Lahan',
                icon: Icons.location_on_outlined,
                isSelected: _bottomNavIndex == 1,
                onTap: () {
                  setState(() {
                    _bottomNavIndex = 1;
                    _activeNav = 2; // Data Lahan
                  });
                },
              ),
            ),
            // 3. Scan QR (TOMBOL TENGAH BESAR ELEVATED HIJAU)
            Expanded(
              child: InkWell(
                onTap: () {
                  setState(() {
                    _bottomNavIndex = 2;
                    _activeNav = 6; // Pembukaan Pupuk / Scan QR
                  });
                },
                borderRadius: BorderRadius.circular(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: primaryGreen,
                        borderRadius: BorderRadius.circular(14),
                        boxShadow: [
                          BoxShadow(
                            color: primaryGreen.withValues(alpha: 0.35),
                            blurRadius: 8,
                            offset: const Offset(0, 3),
                          ),
                        ],
                      ),
                      child: const Center(
                        child: Icon(Icons.qr_code_scanner_rounded,
                            color: Colors.white, size: 24),
                      ),
                    ),
                    const SizedBox(height: 3),
                    const Text(
                      'Scan QR',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        color: primaryGreen,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            // 4. Status
            Expanded(
              child: _bottomNavItem(
                index: 3,
                label: 'Status',
                icon: Icons.assignment_outlined,
                isSelected: _bottomNavIndex == 3,
                onTap: () {
                  setState(() {
                    _bottomNavIndex = 3;
                    _activeNav = 4; // Status Pengajuan
                  });
                },
              ),
            ),
            // 5. Akun
            Expanded(
              child: _bottomNavItem(
                index: 4,
                label: 'Akun',
                icon: Icons.person_outline_rounded,
                isSelected: _bottomNavIndex == 4,
                onTap: () {
                  setState(() {
                    _bottomNavIndex = 4;
                    _activeNav = 1; // Profil Saya
                  });
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _bottomNavItem({
    required int index,
    required String label,
    required IconData icon,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              height: 28,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              decoration: BoxDecoration(
                color:
                    isSelected ? const Color(0xFFDCFCE7) : Colors.transparent,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                icon,
                color: isSelected ? primaryGreen : const Color(0xFF94A3B8),
                size: 20,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                color: isSelected ? primaryGreen : const Color(0xFF64748B),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // =========================================================================
  // KONTEN TIAP TAB LAINNYA (Lahan, Profil, Pengajuan, Kuota, Pembukaan, Riwayat)
  // =========================================================================
  Widget _buildProfileTabContent() {
    final farmerName = _farmer?.nama ?? widget.user.nama;
    final farmerNik = _farmer?.nik ?? 'Belum tersedia';
    final farmerKontak = _farmer?.kontak ?? 'Belum tersedia';
    final farmerPoktan = _farmer?.kelompokTani ?? 'Belum tersedia';
    final farmerAlamat = _farmer?.alamat ?? 'Belum tersedia';
    final wilayahPoktan = _farmer?.wilayahPoktan;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Header Box
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: borderGray),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Row(
                children: [
                  Icon(Icons.person_rounded, size: 20, color: primaryGreen),
                  SizedBox(width: 8),
                  Text(
                    'Data Diri & Profil Petani',
                    style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 14,
                        color: textDark),
                  ),
                ],
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
                decoration: BoxDecoration(
                  color: const Color(0xFFDCFCE7),
                  borderRadius: BorderRadius.circular(16),
                  border:
                      Border.all(color: const Color(0xFF86EFAC), width: 0.8),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.check, size: 11, color: Color(0xFF166534)),
                    SizedBox(width: 4),
                    Text(
                      'Profil Petani',
                      style: TextStyle(
                        color: Color(0xFF166534),
                        fontSize: 9.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        _buildKtpPhotoCard(_farmer?.fotoKtpUrl),
        const SizedBox(height: 14),

        // 3. 7 KARTU RINCIAN DATA DIRI PERSIS SCREENSHOT 4
        _buildProfileDetailCard(
          title: 'Nama Lengkap',
          value: farmerName,
          icon: Icons.person_outline_rounded,
        ),
        const SizedBox(height: 10),
        _buildProfileDetailCard(
          title: 'Nomor Induk Kependudukan (NIK)',
          value: farmerNik,
          icon: Icons.badge_outlined,
          isMonospace: true,
        ),
        const SizedBox(height: 10),
        _buildProfileDetailCard(
          title: 'Nomor Handphone / WhatsApp',
          value: farmerKontak,
          icon: Icons.phone_outlined,
          isMonospace: true,
        ),
        const SizedBox(height: 10),
        _buildProfileDetailCard(
          title: 'Email Terdaftar',
          value: _accountEmail ?? 'Belum tersedia',
          icon: Icons.mail_outline_rounded,
        ),
        const SizedBox(height: 10),
        _buildProfileDetailCard(
          title: 'Kelompok Tani (Poktan)',
          value: wilayahPoktan == null || wilayahPoktan.isEmpty
              ? farmerPoktan
              : '$farmerPoktan • Wilayah $wilayahPoktan',
          icon: Icons.groups_outlined,
        ),
        const SizedBox(height: 10),
        _buildProfileDetailCard(
          title: 'Status Verifikasi Sistem',
          value: 'Status verifikasi akun belum tersedia.',
          icon: Icons.verified_outlined,
        ),
        const SizedBox(height: 10),
        _buildProfileDetailCard(
          title: 'Alamat Domisili KTP',
          value: farmerAlamat,
          icon: Icons.location_on_outlined,
        ),
        const SizedBox(height: 24),
        // Tombol Keluar dari Akun (Persis seperti PPL)
        SizedBox(
          width: double.infinity,
          height: 48,
          child: ElevatedButton.icon(
            onPressed: _handleLogout,
            icon:
                const Icon(Icons.logout_rounded, color: Colors.white, size: 18),
            label: const Text(
              'Keluar dari Akun',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ),
        const SizedBox(height: 32),
      ],
    );
  }

  Widget _buildKtpPhotoCard(String? photoUrl) {
    final imageUrl = ApiConfig.nullableFileUrl(photoUrl);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: borderGray),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'FOTO KTP TERDAFTAR',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w900,
                  color: Color(0xFF64748B),
                ),
              ),
              TextButton.icon(
                onPressed: _farmer == null ? null : _pickAndSaveKtpPhoto,
                icon: const Icon(Icons.camera_alt_outlined, size: 15),
                label: Text(
                  photoUrl == null || photoUrl.isEmpty
                      ? 'Unggah Foto'
                      : 'Ubah Foto',
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (imageUrl == null)
            buildLegacyKtpCardGraphic(
              farmerName: _farmer?.nama ?? widget.user.nama,
              farmerNik: _farmer?.nik ?? 'NIK Terdaftar',
              farmerAlamat: _farmer?.alamat ?? 'Kabupaten Mojokerto',
            )
          else
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.network(
                imageUrl,
                height: 190,
                fit: BoxFit.contain,
                errorBuilder: (context, error, stackTrace) =>
                    buildLegacyKtpCardGraphic(
                  farmerName: _farmer?.nama ?? widget.user.nama,
                  farmerNik: _farmer?.nik ?? 'NIK Terdaftar',
                  farmerAlamat: _farmer?.alamat ?? 'Kabupaten Mojokerto',
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget buildLegacyKtpCardGraphic({
    required String farmerName,
    required String farmerNik,
    required String farmerAlamat,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: borderGray),
        boxShadow: const [
          BoxShadow(
            color: Color(0x06000000),
            blurRadius: 6,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Section Label
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Row(
                  children: [
                    Icon(Icons.credit_card_rounded,
                        size: 16, color: primaryGreen),
                    SizedBox(width: 6),
                    Text(
                      'FOTO KTP TERDAFTAR',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w900,
                        color: Color(0xFF64748B),
                        letterSpacing: 0.5,
                      ),
                    ),
                  ],
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: const Color(0xFFBFDBFE)),
                  ),
                  child: const Text(
                    'e-KTP Asli',
                    style: TextStyle(
                      color: Color(0xFF1E40AF),
                      fontSize: 9.5,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
          ),

          // THE REALISTIC INDONESIAN E-KTP CARD
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 14),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [
                  Color(0xFF1E3A8A), // Deep Navy Blue
                  Color(0xFF2563EB), // Vibrant Royal Blue
                  Color(0xFF0284C7), // Bright Ocean Cyan
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(14),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x281E3A8A),
                  blurRadius: 8,
                  offset: Offset(0, 3),
                ),
              ],
            ),
            child: Column(
              children: [
                // Header e-KTP
                const Column(
                  children: [
                    Text(
                      'REPUBLIK INDONESIA',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                        fontSize: 11.5,
                        letterSpacing: 1.5,
                      ),
                    ),
                    SizedBox(height: 1),
                    Text(
                      'PROVINSI JAWA TIMUR',
                      style: TextStyle(
                        color: Color(0xFFE0F2FE),
                        fontWeight: FontWeight.bold,
                        fontSize: 9.5,
                        letterSpacing: 1.2,
                      ),
                    ),
                    Text(
                      'KABUPATEN MOJOKERTO',
                      style: TextStyle(
                        color: Color(0xFFBAE6FD),
                        fontWeight: FontWeight.bold,
                        fontSize: 9.5,
                        letterSpacing: 1.2,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Container(
                    height: 1, color: Colors.white.withValues(alpha: 0.25)),
                const SizedBox(height: 8),

                // Data Rows + Photo
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Left Column: Texts
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _ktpTextRow('NIK', farmerNik,
                              isBold: true, isMono: true, fontSize: 11),
                          const SizedBox(height: 3),
                          _ktpTextRow('Nama', farmerName.toUpperCase(),
                              isBold: true),
                          const SizedBox(height: 2),
                          _ktpTextRow('Domisili', 'KABUPATEN MOJOKERTO'),
                          const SizedBox(height: 2),
                          _ktpTextRow('Jenis Kelamin', 'LAKI-LAKI'),
                          const SizedBox(height: 2),
                          _ktpTextRow('Alamat', farmerAlamat.toUpperCase()),
                          const SizedBox(height: 1),
                          _ktpSubTextRow('Kabupaten', 'MOJOKERTO'),
                          const SizedBox(height: 1),
                          _ktpSubTextRow('Provinsi', 'JAWA TIMUR'),
                          const SizedBox(height: 2),
                          _ktpTextRow('Agama', 'ISLAM'),
                          const SizedBox(height: 2),
                          _ktpTextRow('Status Kawin', 'KAWIN'),
                          const SizedBox(height: 2),
                          _ktpTextRow('Pekerjaan', 'PETANI / PEKEBUN'),
                          const SizedBox(height: 2),
                          _ktpTextRow('Kewarganegaraan', 'WNI'),
                          const SizedBox(height: 3),
                          _ktpTextRow('Berlaku Hingga', 'SEUMUR HIDUP',
                              isBold: true),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),

                    // Right Column: Pasfoto e-KTP Box
                    Column(
                      children: [
                        Container(
                          width: 66,
                          height: 84,
                          decoration: BoxDecoration(
                            color: const Color(
                                0xFFDC2626), // Latar Merah Pasfoto Resmi
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: Colors.white, width: 1.5),
                            boxShadow: const [
                              BoxShadow(
                                  color: Color(0x33000000),
                                  blurRadius: 4,
                                  offset: Offset(0, 2)),
                            ],
                          ),
                          child: const Stack(
                            alignment: Alignment.center,
                            children: [
                              Positioned(
                                bottom: 0,
                                child: Icon(Icons.person,
                                    size: 55, color: Colors.white),
                              ),
                              Positioned(
                                top: 4,
                                child: Icon(Icons.account_circle,
                                    size: 30, color: Color(0xFFFEE2E2)),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 5, vertical: 2),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(
                                color: Colors.white.withValues(alpha: 0.3)),
                          ),
                          child: const Column(
                            children: [
                              Text(
                                'MOJOKERTO',
                                style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 6.5,
                                    fontWeight: FontWeight.bold),
                              ),
                              Text(
                                '14-10-2021',
                                style: TextStyle(
                                    color: Color(0xFFE0F2FE), fontSize: 6),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),

          // Sub-footer: Status sinkronisasi & Ubah Foto button
          Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Row(
                  children: [
                    Icon(Icons.check_circle_rounded,
                        size: 14, color: primaryGreen),
                    SizedBox(width: 4),
                    Text(
                      'Tersinkronisasi Dukcapil & Simluhtan',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF166534),
                      ),
                    ),
                  ],
                ),
                InkWell(
                  onTap: _farmer == null ? null : _pickAndSaveKtpPhoto,
                  borderRadius: BorderRadius.circular(6),
                  child: const Row(
                    children: [
                      Icon(Icons.camera_alt_outlined,
                          size: 13, color: Color(0xFF2563EB)),
                      SizedBox(width: 4),
                      Text(
                        'Ubah Foto',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF2563EB),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _ktpTextRow(String label, String value,
      {bool isBold = false, bool isMono = false, double fontSize = 9}) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 82,
          child: Text(
            label,
            style: TextStyle(
                color: const Color(0xFFE0F2FE),
                fontSize: fontSize,
                fontWeight: FontWeight.w500),
          ),
        ),
        const Text(': ', style: TextStyle(color: Colors.white, fontSize: 9)),
        Expanded(
          child: Text(
            value,
            style: TextStyle(
              color: Colors.white,
              fontSize: fontSize,
              fontWeight: isBold ? FontWeight.w900 : FontWeight.w600,
              fontFamily: isMono ? 'monospace' : null,
              letterSpacing: isMono ? 0.3 : null,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }

  Widget _ktpSubTextRow(String label, String value) {
    return Row(
      children: [
        const SizedBox(width: 14),
        SizedBox(
          width: 68,
          child: Text(
            label,
            style: const TextStyle(color: Color(0xFFBAE6FD), fontSize: 8),
          ),
        ),
        const Text(': ', style: TextStyle(color: Colors.white, fontSize: 8)),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(
                color: Colors.white, fontSize: 8, fontWeight: FontWeight.w600),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }

  Widget _buildProfileDetailCard({
    required String title,
    required String value,
    required IconData icon,
    bool isMonospace = false,
    bool isVerifiedStatus = false,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderGray),
        boxShadow: const [
          BoxShadow(
            color: Color(0x04000000),
            blurRadius: 4,
            offset: Offset(0, 1),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: isVerifiedStatus
                  ? const Color(0xFFDCFCE7)
                  : const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(
              icon,
              size: 17,
              color: isVerifiedStatus ? primaryGreen : const Color(0xFF475569),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF64748B),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    fontFamily: isMonospace ? 'monospace' : null,
                    color:
                        isVerifiedStatus ? const Color(0xFF166534) : textDark,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLandsTabContent() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Header Row + Tombol Tambah Lahan
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Daftar Lahan Pertanian (${_lands.length})',
                    style: const TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 14.5,
                        color: textDark),
                  ),
                  const SizedBox(height: 2),
                  const Text(
                    'Data petak sawah terdaftar & status verifikasi PPL',
                    style: TextStyle(
                        color: Color(0xFF64748B), fontSize: 10.5, height: 1.25),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            ElevatedButton.icon(
              icon: const Icon(Icons.add_location_alt_rounded,
                  size: 15, color: Colors.white),
              label: const Text('Tambah Lahan',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.bold)),
              style: ElevatedButton.styleFrom(
                backgroundColor: primaryGreen,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10)),
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              ),
              onPressed: _showAddLandDialog,
            ),
          ],
        ),
        const SizedBox(height: 12),

        // Info Banner Edukasi Pengukuran Spasial
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFF0FDF4),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFBBF7D0)),
          ),
          child: const Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.info_outline_rounded,
                  color: Color(0xFF16A34A), size: 18),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Luas yang Anda daftarkan adalah luas laporan awal. Batas fisik pematang sawah akan diverifikasi oleh petugas PPL menggunakan peta citra satelit.',
                  style: TextStyle(
                      color: Color(0xFF166534), fontSize: 10.5, height: 1.35),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        if (_lands.isEmpty)
          Container(
            padding: const EdgeInsets.all(28),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: borderGray),
            ),
            child: const Center(
              child: Column(
                children: [
                  Icon(Icons.landscape_rounded,
                      size: 40, color: Color(0xFFCBD5E1)),
                  SizedBox(height: 8),
                  Text('Belum ada lahan pertanian terdaftar.',
                      style: TextStyle(
                          color: Color(0xFF64748B),
                          fontWeight: FontWeight.bold,
                          fontSize: 13)),
                  SizedBox(height: 4),
                  Text(
                      'Ketuk tombol "Tambah Lahan" di atas untuk mendaftarkan petak sawah Anda.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Color(0xFF94A3B8), fontSize: 11)),
                ],
              ),
            ),
          )
        else
          ..._lands.map((land) => _buildLandCard(land)),

        const SizedBox(height: 12),

        // Notice Box Pendaftaran Lahan Baru persis Screenshot 5
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: const Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.description_outlined,
                  color: Color(0xFF64748B), size: 16),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Pendaftaran Lahan Baru: Pastikan Anda melampirkan nomor SPPT PBB atau surat keterangan garap dari kepala desa untuk mempercepat verifikasi lapangan PPL.',
                  style: TextStyle(
                      color: Color(0xFF475569), fontSize: 10.5, height: 1.35),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildLandPill(String text, Color bg, Color textColor,
      {IconData? icon}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        boxShadow: const [
          BoxShadow(
              color: Color(0x10000000), blurRadius: 2, offset: Offset(0, 1))
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 10, color: textColor),
            const SizedBox(width: 3),
          ],
          Text(text,
              style: TextStyle(
                  color: textColor,
                  fontSize: 9.5,
                  fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }

  Widget _buildLandCard(LandModel land) {
    final bool isVerified = land.isTerverifikasi;
    final bool hasPolygon = land.parsedPolygonPoints.isNotEmpty;
    final double? selisih = land.selisihLuasM2;

    Color badgeColor = const Color(0xFFFEF3C7);
    Color badgeTextColor = const Color(0xFFB45309);
    String badgeText = 'Menunggu Survei PPL';
    IconData badgeIcon = Icons.hourglass_top_rounded;

    if (isVerified) {
      badgeColor = const Color(0xFFDCFCE7);
      badgeTextColor = const Color(0xFF15803D);
      badgeText = 'Terverifikasi PPL';
      badgeIcon = Icons.check_circle_rounded;
    } else if (land.statusVerifikasi == 'DITOLAK') {
      badgeColor = const Color(0xFFFFE4E6);
      badgeTextColor = const Color(0xFFBE123C);
      badgeText = 'Verifikasi Ditolak';
      badgeIcon = Icons.cancel_rounded;
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
            color: isVerified ? const Color(0xFF86EFAC) : borderGray,
            width: isVerified ? 1.2 : 1),
        boxShadow: const [
          BoxShadow(
              color: Color(0x06000000), blurRadius: 6, offset: Offset(0, 2)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Mountain landscape illustration banner with 4 badges persis Screenshot 5
          Container(
            height: 75,
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  Color(0xFF064E3B),
                  Color(0xFF047857),
                  Color(0xFF059669)
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.vertical(top: Radius.circular(15)),
            ),
            child: Stack(
              children: [
                // Sun
                Positioned(
                  right: 25,
                  top: 10,
                  child: Container(
                    width: 24,
                    height: 24,
                    decoration: const BoxDecoration(
                      color: Color(0xFFFDE047),
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
                // Mountains
                Positioned(
                  right: -10,
                  bottom: -15,
                  child: Icon(
                    Icons.landscape_rounded,
                    size: 90,
                    color: Colors.white.withValues(alpha: 0.18),
                  ),
                ),
                Positioned(
                  left: 10,
                  bottom: -20,
                  child: Icon(
                    Icons.terrain_rounded,
                    size: 80,
                    color: Colors.white.withValues(alpha: 0.12),
                  ),
                ),
                // Floating Pills Overlaid
                Positioned(
                  top: 10,
                  left: 12,
                  right: 12,
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      _buildLandPill(land.namaKomoditas ?? 'Padi Ciherang',
                          const Color(0xFFDCFCE7), const Color(0xFF166534)),
                      _buildLandPill(land.statusKepemilikan.toUpperCase(),
                          const Color(0xFFFEF3C7), const Color(0xFFB45309)),
                      _buildLandPill(
                          isVerified ? 'Terverifikasi PPL' : 'Menunggu PPL',
                          const Color(0xFFE0F2FE),
                          const Color(0xFF0369A1)),
                      _buildLandPill('Geofence Aktif', const Color(0xFFCCFBF1),
                          const Color(0xFF0F766E),
                          icon: Icons.gps_fixed_rounded),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 1. Header Card: Nama & Badge Status
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: isVerified
                                  ? const Color(0xFFDCFCE7)
                                  : const Color(0xFFF1F5F9),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(
                              isVerified
                                  ? Icons.verified_rounded
                                  : Icons.terrain_rounded,
                              color: isVerified
                                  ? primaryGreen
                                  : const Color(0xFF64748B),
                              size: 20,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  land.lokasiDeskripsi,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w900,
                                      fontSize: 13.5,
                                      color: textDark),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${land.namaKomoditas ?? 'Padi'} • Status ${land.statusKepemilikan}',
                                  style: const TextStyle(
                                      color: Color(0xFF64748B),
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w500),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: badgeColor,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(badgeIcon, color: badgeTextColor, size: 12),
                          const SizedBox(width: 4),
                          Text(
                            badgeText,
                            style: TextStyle(
                                color: badgeTextColor,
                                fontSize: 10,
                                fontWeight: FontWeight.bold),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // 2. Alamat & Pin Geografis
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.location_on_rounded,
                        size: 14, color: Color(0xFF94A3B8)),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        land.alamatLahan,
                        style: const TextStyle(
                            color: Color(0xFF64748B), fontSize: 11),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                if (land.latitude != null && land.longitude != null) ...[
                  const SizedBox(height: 4),
                  Padding(
                    padding: const EdgeInsets.only(left: 19),
                    child: Text(
                      'Koordinat: ${land.latitude!.toStringAsFixed(6)}, ${land.longitude!.toStringAsFixed(6)}',
                      style: const TextStyle(
                          fontFamily: 'monospace',
                          color: Color(0xFF94A3B8),
                          fontSize: 9.5),
                    ),
                  ),
                ],
                const SizedBox(height: 12),

                // 3. Grid Komparasi Luas (Luas Lapor Petani vs Luas Ukur PPL vs Selisih)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFF1F5F9)),
                  ),
                  child: Row(
                    children: [
                      // Kolom 1: Luas Lapor Petani
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Luas Lapor (Awal)',
                                style: TextStyle(
                                    color: Color(0xFF64748B),
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w500)),
                            const SizedBox(height: 2),
                            Text(
                              '${land.luasM2.toInt()} m²',
                              style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13,
                                  color: textDark),
                            ),
                            Text(
                              '${(land.luasM2 / 10000).toStringAsFixed(2)} Ha',
                              style: const TextStyle(
                                  color: Color(0xFF94A3B8), fontSize: 9.5),
                            ),
                          ],
                        ),
                      ),
                      Container(
                          height: 32, width: 1, color: const Color(0xFFE2E8F0)),
                      const SizedBox(width: 10),

                      // Kolom 2: Luas Hasil Ukur PPL
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Hasil Ukur PPL',
                                style: TextStyle(
                                    color: Color(0xFF64748B),
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w500)),
                            const SizedBox(height: 2),
                            if (land.luasVerifikasiM2 != null) ...[
                              Text(
                                '${land.luasVerifikasiM2!.toStringAsFixed(1)} m²',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w900,
                                    fontSize: 13,
                                    color: Color(0xFF15803D)),
                              ),
                              Text(
                                '${(land.luasVerifikasiM2! / 10000).toStringAsFixed(3)} Ha',
                                style: const TextStyle(
                                    color: Color(0xFF15803D),
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.bold),
                              ),
                            ] else ...[
                              const Text(
                                'Belum diukur',
                                style: TextStyle(
                                    color: Color(0xFF94A3B8),
                                    fontSize: 11,
                                    fontStyle: FontStyle.italic),
                              ),
                            ],
                          ],
                        ),
                      ),
                      Container(
                          height: 32, width: 1, color: const Color(0xFFE2E8F0)),
                      const SizedBox(width: 10),

                      // Kolom 3: Selisih Luas
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Selisih Luas',
                                style: TextStyle(
                                    color: Color(0xFF64748B),
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w500)),
                            const SizedBox(height: 2),
                            if (selisih != null) ...[
                              Text(
                                '${selisih >= 0 ? '+' : ''}${selisih.toStringAsFixed(1)} m²',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                  color: selisih.abs() < 50
                                      ? const Color(0xFF16A34A)
                                      : const Color(0xFFEA580C),
                                ),
                              ),
                              Text(
                                selisih == 0
                                    ? 'Sesuai'
                                    : (selisih > 0 ? 'Lebih Luas' : 'Kurang'),
                                style: TextStyle(
                                    color: selisih.abs() < 50
                                        ? const Color(0xFF16A34A)
                                        : const Color(0xFFEA580C),
                                    fontSize: 9,
                                    fontWeight: FontWeight.bold),
                              ),
                            ] else ...[
                              const Text('—',
                                  style: TextStyle(
                                      color: Color(0xFF94A3B8),
                                      fontSize: 13,
                                      fontWeight: FontWeight.bold)),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                // 4. Catatan Verifikasi PPL jika ada
                if (land.catatanVerifikasi != null &&
                    land.catatanVerifikasi!.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.assignment_turned_in_rounded,
                            size: 14, color: Color(0xFF475569)),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'Catatan PPL: ${land.catatanVerifikasi}',
                            style: const TextStyle(
                                color: Color(0xFF334155),
                                fontSize: 10.5,
                                fontStyle: FontStyle.italic),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                // 5. Dokumen Sertifikat Lampiran
                if (land.dokumenSertifikatUrl != null &&
                    land.dokumenSertifikatUrl!.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      const Icon(Icons.verified_user_rounded,
                          color: Color(0xFF2563EB), size: 13),
                      const SizedBox(width: 4),
                      Text(
                        'Dokumen Sertifikat: ${land.dokumenSertifikatUrl!.split('/').last}',
                        style: const TextStyle(
                            color: Color(0xFF2563EB),
                            fontSize: 10,
                            fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  height: 38,
                  child: OutlinedButton.icon(
                    onPressed: () => _showEditLandDocuments(land),
                    icon: const Icon(Icons.edit_outlined, size: 16),
                    label: const Text(
                      'Ubah Foto / Sertifikat',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: primaryGreen,
                      backgroundColor: const Color(0xFFF0FDF4),
                      side: const BorderSide(color: Color(0xFFBBF7D0)),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                ),

                // 6. Tombol Aksi: Buka Peta Poligon Lahan
                if (hasPolygon) ...[
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    height: 40,
                    child: ElevatedButton.icon(
                      icon: const Icon(Icons.map_rounded,
                          color: Colors.white, size: 16),
                      label: Text(
                        'Lihat Peta Bidang Sawah (${land.parsedPolygonPoints.length} Titik Sudut)',
                        style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 12),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: darkEmerald,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10)),
                        elevation: 0,
                      ),
                      onPressed: () => _showPolygonViewerDialog(land),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildApplicationTabContent() {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: borderGray),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Form Pengajuan Subsidi Pupuk',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
          const Text(
              'Ajukan alokasi pupuk bersubsidi sesuai kebutuhan lahan Anda',
              style: TextStyle(color: Color(0xFF64748B), fontSize: 11)),
          const Divider(height: 20),

          // Lahan
          const Text('Pilih Lahan Pertanian *',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          if (_lands.isEmpty)
            const Text('Belum ada data lahan terdaftar.',
                style: TextStyle(color: Colors.red, fontSize: 11))
          else
            DropdownButtonFormField<int>(
              initialValue: _lands.any((l) => l.id == _formLandId)
                  ? _formLandId
                  : (_lands.isNotEmpty ? _lands.first.id : null),
              isExpanded: true,
              decoration: const InputDecoration(
                  isDense: true, border: OutlineInputBorder()),
              items: _lands
                  .map((l) => DropdownMenuItem(
                      value: l.id,
                      child: Text(
                          '${l.lokasiDeskripsi} (${l.luasM2.toInt()} m²)',
                          style: const TextStyle(fontSize: 12))))
                  .toList(),
              onChanged: (v) => setState(() => _formLandId = v),
            ),
          const SizedBox(height: 14),

          // Pupuk
          const Text('Pilih Jenis Pupuk *',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          DropdownButtonFormField<int>(
            initialValue: _fertilizers.any((f) => f.id == _formFertilizerId)
                ? _formFertilizerId
                : (_fertilizers.isNotEmpty ? _fertilizers.first.id : null),
            isExpanded: true,
            decoration: const InputDecoration(
                isDense: true, border: OutlineInputBorder()),
            items: _fertilizers
                .map((f) => DropdownMenuItem(
                    value: f.id,
                    child: Text(
                        '${f.namaPupuk} — Rp ${f.hargaSubsidi.toInt()}/kg',
                        style: const TextStyle(fontSize: 12))))
                .toList(),
            onChanged: (v) => setState(() => _formFertilizerId = v),
          ),
          const SizedBox(height: 14),

          // Jumlah
          const Text('Jumlah Diajukan (Kg) *',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          TextField(
            controller: _formJumlahCtrl,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
                hintText: 'Contoh: 150',
                suffixText: 'Kg',
                isDense: true,
                border: OutlineInputBorder()),
          ),
          const SizedBox(height: 18),

          SizedBox(
            height: 44,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                  backgroundColor: primaryGreen,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10))),
              onPressed: _isSubmittingApp ? null : _handleSubmitApplication,
              child: _isSubmittingApp
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                          color: Colors.white, strokeWidth: 2))
                  : const Text('Kirim Pengajuan Subsidi',
                      style: TextStyle(
                          color: Colors.white, fontWeight: FontWeight.bold)),
            ),
          ),
        ],
      ),
    );
  }

  // =========================================================================
  // 1. DIALOG VIEWER PETA POLIGON LAHAN HASIL UKUR PPL
  // =========================================================================
  void _showPolygonViewerDialog(LandModel land) {
    final points = land.parsedPolygonPoints;
    if (points.isEmpty) return;

    bool isSat = true;
    final mapCtrl = MapController();
    final centerLat =
        points.map((p) => p.latitude).reduce((a, b) => a + b) / points.length;
    final centerLng =
        points.map((p) => p.longitude).reduce((a, b) => a + b) / points.length;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setSheetState) => Container(
          height: MediaQuery.of(context).size.height * 0.88,
          decoration: const BoxDecoration(
            color: Color(0xFF0F172A),
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            children: [
              // Top Drag Handle & Title
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Row(
                            children: [
                              Icon(Icons.satellite_alt_rounded,
                                  color: Color(0xFF4ADE80), size: 18),
                              SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  'Peta Bidang Sawah (Hasil Ukur PPL)',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${land.lokasiDeskripsi} • ${points.length} Titik Sudut',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                color: Color(0xFF94A3B8), fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 4),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'Ganti Layer Peta',
                          icon: Icon(
                              isSat ? Icons.satellite_alt : Icons.map_outlined,
                              color: Colors.white),
                          onPressed: () => setSheetState(() => isSat = !isSat),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded,
                              color: Colors.white),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              // Interactive FlutterMap
              Expanded(
                child: Stack(
                  children: [
                    FlutterMap(
                      mapController: mapCtrl,
                      options: MapOptions(
                        initialCenter: LatLng(centerLat, centerLng),
                        initialZoom: 18.0,
                        maxZoom: 19.5,
                        minZoom: 12.0,
                      ),
                      children: [
                        // Tile Satelit Esri / OSM
                        TileLayer(
                          urlTemplate: isSat
                              ? 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}'
                              : 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                          userAgentPackageName: 'com.epupuk.mobile',
                        ),

                        // Polyline Batas Pematang
                        PolylineLayer(
                          polylines: [
                            Polyline(
                              points: [...points, points.first],
                              color: const Color(0xFF22C55E),
                              strokeWidth: 3.5,
                            ),
                          ],
                        ),

                        // Polygon Hijau Fill Transparan
                        PolygonLayer(
                          polygons: [
                            Polygon(
                              points: points,
                              color: const Color(0x6616A34A),
                              borderColor: const Color(0xFF16A34A),
                              borderStrokeWidth: 2.0,
                              isFilled: true,
                            ),
                          ],
                        ),

                        // Pin Sudut Pematang Sawah
                        MarkerLayer(
                          markers: points.asMap().entries.map((entry) {
                            final idx = entry.key + 1;
                            final pt = entry.value;
                            return Marker(
                              point: pt,
                              width: 28,
                              height: 28,
                              child: Container(
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  shape: BoxShape.circle,
                                  border:
                                      Border.all(color: primaryGreen, width: 2),
                                  boxShadow: const [
                                    BoxShadow(
                                        color: Colors.black26, blurRadius: 4)
                                  ],
                                ),
                                child: Center(
                                  child: Text(
                                    '$idx',
                                    style: const TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.bold,
                                        color: primaryGreen),
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ],
                    ),

                    // Reset Center Button
                    Positioned(
                      right: 14,
                      top: 14,
                      child: FloatingActionButton.small(
                        backgroundColor: const Color(0xDD0F172A),
                        foregroundColor: Colors.white,
                        onPressed: () =>
                            mapCtrl.move(LatLng(centerLat, centerLng), 18.0),
                        child: const Icon(Icons.my_location_rounded, size: 18),
                      ),
                    ),
                  ],
                ),
              ),

              // Bottom Info Panel
              Container(
                padding: const EdgeInsets.all(16),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Luas Hasil Ukur PPL (Satelit)',
                                style: TextStyle(
                                    color: Color(0xFF64748B),
                                    fontSize: 11,
                                    fontWeight: FontWeight.w500)),
                            const SizedBox(height: 2),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.baseline,
                              textBaseline: TextBaseline.alphabetic,
                              children: [
                                Text(
                                  land.luasVerifikasiM2 != null
                                      ? land.luasVerifikasiM2!
                                          .toStringAsFixed(1)
                                      : '—',
                                  style: const TextStyle(
                                      fontSize: 22,
                                      fontWeight: FontWeight.w900,
                                      color: Color(0xFF15803D)),
                                ),
                                const SizedBox(width: 4),
                                const Text('m²',
                                    style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        color: primaryGreen)),
                                const SizedBox(width: 10),
                                Text(
                                  land.luasVerifikasiM2 != null
                                      ? '(${(land.luasVerifikasiM2! / 10000).toStringAsFixed(3)} Ha)'
                                      : '',
                                  style: const TextStyle(
                                      fontSize: 12, color: Color(0xFF64748B)),
                                ),
                              ],
                            ),
                          ],
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: const Color(0xFFDCFCE7),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Row(
                            children: [
                              Icon(Icons.verified_rounded,
                                  color: Color(0xFF166534), size: 14),
                              SizedBox(width: 4),
                              Text('Terverifikasi',
                                  style: TextStyle(
                                      color: Color(0xFF166534),
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold)),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const Divider(height: 18),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Luas Dilaporkan: ${land.luasM2.toInt()} m²',
                            style: const TextStyle(
                                color: Color(0xFF64748B), fontSize: 11.5)),
                        if (land.selisihLuasM2 != null)
                          Text(
                            'Selisih: ${land.selisihLuasM2! >= 0 ? '+' : ''}${land.selisihLuasM2!.toStringAsFixed(1)} m²',
                            style: TextStyle(
                              color: land.selisihLuasM2!.abs() < 50
                                  ? const Color(0xFF16A34A)
                                  : const Color(0xFFEA580C),
                              fontSize: 11.5,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                      ],
                    ),
                    if (land.catatanVerifikasi != null &&
                        land.catatanVerifikasi!.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'Catatan PPL: ${land.catatanVerifikasi}',
                          style: const TextStyle(
                              color: Color(0xFF475569),
                              fontSize: 10.5,
                              fontStyle: FontStyle.italic),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // =========================================================================
  // 2. DIALOG PEMILIH LOKASI SAWAH (MAP PICKER PETANI)
  // =========================================================================
  Future<LatLng?> _showLocationPickerMap(
      double initialLat, double initialLng) async {
    LatLng picked = LatLng(initialLat, initialLng);
    final mapCtrl = MapController();
    bool isSat = true;

    return showModalBottomSheet<LatLng>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setPickerState) => Container(
          height: MediaQuery.of(context).size.height * 0.85,
          decoration: const BoxDecoration(
            color: Color(0xFF0F172A),
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            children: [
              // Header
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.pin_drop_rounded,
                            color: primaryGreen, size: 20),
                        SizedBox(width: 8),
                        Text(
                          'Tandai Lokasi Sawah',
                          style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 14),
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        IconButton(
                          tooltip: 'Ganti Layer Peta',
                          icon: Icon(
                              isSat ? Icons.satellite_alt : Icons.map_outlined,
                              color: Colors.white,
                              size: 20),
                          onPressed: () => setPickerState(() => isSat = !isSat),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded,
                              color: Colors.white, size: 20),
                          onPressed: () => Navigator.pop(ctx, null),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              // Interactive Map
              Expanded(
                child: Stack(
                  children: [
                    FlutterMap(
                      mapController: mapCtrl,
                      options: MapOptions(
                        initialCenter: picked,
                        initialZoom: 16.5,
                        onTap: (tapPosition, point) {
                          setPickerState(() {
                            picked = point;
                          });
                        },
                      ),
                      children: [
                        TileLayer(
                          urlTemplate: isSat
                              ? 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}'
                              : 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                          userAgentPackageName: 'com.epupuk.mobile',
                        ),
                        MarkerLayer(
                          markers: [
                            Marker(
                              point: picked,
                              width: 44,
                              height: 44,
                              child: const Icon(
                                Icons.location_pin,
                                color: Colors.redAccent,
                                size: 44,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    Positioned(
                      bottom: 12,
                      left: 12,
                      right: 12,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: const Color(0xDD0F172A),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: Colors.white12),
                        ),
                        child: Text(
                          'Koordinat: ${picked.latitude.toStringAsFixed(6)}, ${picked.longitude.toStringAsFixed(6)}\n(Ketuk pada peta untuk menggeser pin lokasi)',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              color: Colors.white, fontSize: 10.5, height: 1.3),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // Bottom Action
              Container(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                color: const Color(0xFF1E293B),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          side: const BorderSide(color: Colors.white24),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10)),
                        ),
                        onPressed: () => Navigator.pop(ctx, null),
                        child: const Text('Batal'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: ElevatedButton.icon(
                        icon: const Icon(Icons.check_rounded,
                            color: Colors.white, size: 18),
                        label: const Text('Gunakan Titik Ini',
                            style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 12)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: primaryGreen,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10)),
                        ),
                        onPressed: () => Navigator.pop(ctx, picked),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // =========================================================================
  // 3. BOTTOM SHEET TAMBAH LAHAN (RESPONSIF MOBILE DENGAN GPS, PETA, & SERTIFIKAT)
  // =========================================================================
  void _showAddLandDialog() {
    final deskripsiCtrl = TextEditingController();
    final luasCtrl = TextEditingController();
    final alamatCtrl = TextEditingController();
    final sertifikatCtrl = TextEditingController();
    const defaultMapLat = -7.536000;
    const defaultMapLng = 112.446000;
    double? currentLat;
    double? currentLng;
    String kepemilikan = 'MILIK';
    int selectedComId = _commodities.isNotEmpty ? _commodities.first.id : 1;
    bool isLocating = false;
    bool isUploadingCertificate = false;
    bool isSaving = false;
    XFile? landPhoto;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) => Container(
          height: MediaQuery.of(context).size.height * 0.92,
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            children: [
              // 1. Top Drag Handle & Title Bar
              Container(
                padding: const EdgeInsets.fromLTRB(20, 12, 12, 12),
                decoration: const BoxDecoration(
                  border: Border(bottom: BorderSide(color: Color(0xFFF1F5F9))),
                ),
                child: Column(
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        margin: const EdgeInsets.only(bottom: 12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFCBD5E1),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(7),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFDCFCE7),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: const Icon(
                                    Icons.add_location_alt_rounded,
                                    color: primaryGreen,
                                    size: 20),
                              ),
                              const SizedBox(width: 10),
                              const Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('Tambah Lahan Pertanian',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 15,
                                            color: textDark)),
                                    Text(
                                        'Pendaftaran petak sawah untuk kuota subsidi pupuk',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                            color: Color(0xFF64748B),
                                            fontSize: 10.5)),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded,
                              color: Color(0xFF64748B)),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              // 2. Scrollable Form Body
              Expanded(
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(20, 16, 20,
                      MediaQuery.of(context).viewInsets.bottom + 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Nama Lahan
                      const Text('Nama / Blok Lahan *',
                          style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.bold,
                              color: textDark)),
                      const SizedBox(height: 6),
                      TextField(
                        controller: deskripsiCtrl,
                        decoration: InputDecoration(
                          hintText: 'Contoh: Sawah Blok B Kebondalem',
                          hintStyle: const TextStyle(
                              fontSize: 11, color: Color(0xFF94A3B8)),
                          prefixIcon: const Icon(Icons.landscape_outlined,
                              size: 18, color: Color(0xFF64748B)),
                          isDense: true,
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10)),
                        ),
                      ),
                      const SizedBox(height: 14),

                      // Luas Lahan & Kepemilikan (Stacked or clear row)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            flex: 5,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('Luas Dilaporkan *',
                                    style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.bold,
                                        color: textDark)),
                                const SizedBox(height: 6),
                                TextField(
                                  controller: luasCtrl,
                                  keyboardType: TextInputType.number,
                                  decoration: InputDecoration(
                                    hintText: '2000',
                                    suffixText: 'm²',
                                    prefixIcon: const Icon(
                                        Icons.straighten_rounded,
                                        size: 18,
                                        color: Color(0xFF64748B)),
                                    isDense: true,
                                    border: OutlineInputBorder(
                                        borderRadius:
                                            BorderRadius.circular(10)),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            flex: 6,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('Status Hak *',
                                    style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.bold,
                                        color: textDark)),
                                const SizedBox(height: 6),
                                DropdownButtonFormField<String>(
                                  initialValue: kepemilikan,
                                  isDense: true,
                                  isExpanded: true,
                                  decoration: InputDecoration(
                                    border: OutlineInputBorder(
                                        borderRadius:
                                            BorderRadius.circular(10)),
                                    isDense: true,
                                  ),
                                  items: const [
                                    DropdownMenuItem(
                                        value: 'MILIK',
                                        child: Text('Milik Sendiri',
                                            style: TextStyle(fontSize: 11))),
                                    DropdownMenuItem(
                                        value: 'GARAP',
                                        child: Text('Garap',
                                            style: TextStyle(fontSize: 11))),
                                    DropdownMenuItem(
                                        value: 'SEWA',
                                        child: Text('Sewa',
                                            style: TextStyle(fontSize: 11))),
                                  ],
                                  onChanged: (v) {
                                    if (v != null) {
                                      setDlgState(() => kepemilikan = v);
                                    }
                                  },
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),

                      // Komoditas
                      const Text('Komoditas Pertanian *',
                          style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.bold,
                              color: textDark)),
                      const SizedBox(height: 6),
                      DropdownButtonFormField<int>(
                        initialValue:
                            _commodities.any((c) => c.id == selectedComId)
                                ? selectedComId
                                : (_commodities.isNotEmpty
                                    ? _commodities.first.id
                                    : null),
                        isDense: true,
                        isExpanded: true,
                        decoration: InputDecoration(
                          prefixIcon: const Icon(Icons.eco_outlined,
                              size: 18, color: Color(0xFF16A34A)),
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10)),
                          isDense: true,
                        ),
                        items: _commodities
                            .map((c) => DropdownMenuItem(
                                  value: c.id,
                                  child: Text(c.namaKomoditas,
                                      style: const TextStyle(fontSize: 11.5)),
                                ))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setDlgState(() => selectedComId = v);
                        },
                      ),
                      const SizedBox(height: 14),

                      // Alamat Lengkap Lahan
                      const Text('Alamat Lengkap Lahan *',
                          style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.bold,
                              color: textDark)),
                      const SizedBox(height: 6),
                      TextField(
                        controller: alamatCtrl,
                        maxLines: 2,
                        decoration: InputDecoration(
                          hintText: 'Dusun, Desa, Kecamatan di Kab. Mojokerto',
                          hintStyle: const TextStyle(
                              fontSize: 11, color: Color(0xFF94A3B8)),
                          prefixIcon: const Padding(
                            padding: EdgeInsets.only(bottom: 20),
                            child: Icon(Icons.location_on_outlined,
                                size: 18, color: Color(0xFF64748B)),
                          ),
                          isDense: true,
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10)),
                        ),
                      ),
                      const SizedBox(height: 14),

                      // Titik Koordinat (Peta & GPS)
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: borderGray),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Row(
                                  children: [
                                    Icon(Icons.my_location_rounded,
                                        size: 14, color: primaryGreen),
                                    SizedBox(width: 6),
                                    Text('Titik Koordinat Lahan',
                                        style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 11.5)),
                                  ],
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                        color: const Color(0xFFE2E8F0)),
                                  ),
                                  child: Text(
                                    currentLat == null || currentLng == null
                                        ? 'Belum dipilih'
                                        : '${currentLat!.toStringAsFixed(5)}, ${currentLng!.toStringAsFixed(5)}',
                                    style: const TextStyle(
                                      fontFamily: 'monospace',
                                      fontSize: 10,
                                      color: Color(0xFF475569),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  child: OutlinedButton.icon(
                                    icon: isLocating
                                        ? const SizedBox(
                                            width: 14,
                                            height: 14,
                                            child: CircularProgressIndicator(
                                                strokeWidth: 2))
                                        : const Icon(Icons.gps_fixed_rounded,
                                            size: 15),
                                    label: const Text('Gunakan GPS',
                                        style: TextStyle(fontSize: 11)),
                                    style: OutlinedButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 10),
                                      shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(8)),
                                    ),
                                    onPressed: isLocating
                                        ? null
                                        : () async {
                                            setDlgState(
                                                () => isLocating = true);
                                            final result = await LocationService
                                                .getCurrentLocation();
                                            if (!ctx.mounted) return;
                                            setDlgState(() {
                                              isLocating = false;
                                              if (result.isSuccess &&
                                                  result.position != null) {
                                                currentLat =
                                                    result.position!.latitude;
                                                currentLng =
                                                    result.position!.longitude;
                                              }
                                            });
                                            if (!result.isSuccess) {
                                              ScaffoldMessenger.of(context)
                                                  .showSnackBar(
                                                SnackBar(
                                                  content: Text(result.message),
                                                ),
                                              );
                                            }
                                          },
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: ElevatedButton.icon(
                                    icon: const Icon(Icons.map_rounded,
                                        size: 15, color: Colors.white),
                                    label: const Text('Tandai di Peta',
                                        style: TextStyle(
                                            fontSize: 11,
                                            color: Colors.white,
                                            fontWeight: FontWeight.bold)),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: primaryGreen,
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 10),
                                      shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(8)),
                                    ),
                                    onPressed: () async {
                                      final selected =
                                          await _showLocationPickerMap(
                                        currentLat ?? defaultMapLat,
                                        currentLng ?? defaultMapLng,
                                      );
                                      if (!ctx.mounted) return;
                                      if (selected != null) {
                                        setDlgState(() {
                                          currentLat = selected.latitude;
                                          currentLng = selected.longitude;
                                        });
                                      }
                                    },
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),

                      const Text('Foto Lahan *',
                          style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.bold,
                              color: textDark)),
                      const SizedBox(height: 6),
                      OutlinedButton.icon(
                        onPressed: isSaving || isUploadingCertificate
                            ? null
                            : () async {
                                final image =
                                    await _pickImageWithSourceChoice(ctx);
                                if (image != null && ctx.mounted) {
                                  setDlgState(() => landPhoto = image);
                                }
                              },
                        icon: const Icon(Icons.add_a_photo_outlined, size: 18),
                        label: Text(
                          landPhoto?.name ??
                              'Pilih foto lahan (Kamera / Galeri)',
                          overflow: TextOverflow.ellipsis,
                        ),
                        style: OutlinedButton.styleFrom(
                          alignment: Alignment.centerLeft,
                          minimumSize: const Size(double.infinity, 44),
                        ),
                      ),
                      const SizedBox(height: 14),

                      // Bukti Sertifikat / SPPT
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('Sertifikat / Bukti Kepemilikan Lahan',
                              style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.bold,
                                  color: textDark)),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 7, vertical: 2.5),
                            decoration: BoxDecoration(
                              color: sertifikatCtrl.text.isNotEmpty
                                  ? const Color(0xFFDCFCE7)
                                  : const Color(0xFFF1F5F9),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              sertifikatCtrl.text.isNotEmpty
                                  ? 'Terlampir'
                                  : 'Opsional',
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.bold,
                                color: sertifikatCtrl.text.isNotEmpty
                                    ? const Color(0xFF166534)
                                    : const Color(0xFF64748B),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),

                      if (sertifikatCtrl.text.isNotEmpty) ...[
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF0FDF4),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: const Color(0xFFBBF7D0)),
                          ),
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFDCFCE7),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: const Icon(Icons.description_rounded,
                                    color: Color(0xFF16A34A), size: 22),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      sertifikatCtrl.text.split('/').last,
                                      style: const TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.bold,
                                          color: Color(0xFF14532D)),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    const SizedBox(height: 2),
                                    const Text(
                                      'Berkas siap diverifikasi Admin & PPL',
                                      style: TextStyle(
                                          fontSize: 10,
                                          color: Color(0xFF15803D)),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                icon: const Icon(Icons.close_rounded,
                                    size: 20, color: Color(0xFF94A3B8)),
                                splashRadius: 18,
                                onPressed: () {
                                  setDlgState(() {
                                    sertifikatCtrl.clear();
                                  });
                                },
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),
                      ] else ...[
                        OutlinedButton.icon(
                          onPressed: isUploadingCertificate
                              ? null
                              : () {
                                  showModalBottomSheet(
                                    context: context,
                                    shape: const RoundedRectangleBorder(
                                      borderRadius: BorderRadius.vertical(
                                          top: Radius.circular(20)),
                                    ),
                                    builder: (bCtx) => SafeArea(
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 16, vertical: 14),
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Center(
                                              child: Container(
                                                width: 40,
                                                height: 4,
                                                margin: const EdgeInsets.only(
                                                    bottom: 12),
                                                decoration: BoxDecoration(
                                                  color: Colors.grey.shade300,
                                                  borderRadius:
                                                      BorderRadius.circular(2),
                                                ),
                                              ),
                                            ),
                                            const Text(
                                              'Pilih Dokumen Bukti Kepemilikan Lahan',
                                              style: TextStyle(
                                                  fontWeight: FontWeight.bold,
                                                  fontSize: 13),
                                            ),
                                            const SizedBox(height: 4),
                                            const Text(
                                              'Pilih foto bukti sertifikat atau SPPT PBB asli:',
                                              style: TextStyle(
                                                  color: Color(0xFF64748B),
                                                  fontSize: 11),
                                            ),
                                            const SizedBox(height: 12),
                                            ListTile(
                                              dense: true,
                                              leading: const CircleAvatar(
                                                backgroundColor:
                                                    Color(0xFFDCFCE7),
                                                child: Icon(
                                                    Icons.camera_alt_rounded,
                                                    color: Color(0xFF16A34A),
                                                    size: 18),
                                              ),
                                              title: const Text(
                                                  'Foto Langsung dari Kamera',
                                                  style: TextStyle(
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      fontSize: 12)),
                                              subtitle: const Text(
                                                  'Buka kamera dan foto dokumen sertifikat fisik',
                                                  style: TextStyle(
                                                      fontSize: 10.5)),
                                              onTap: () async {
                                                Navigator.pop(bCtx);
                                                await _pickCertificateImage(
                                                  setDlgState,
                                                  context,
                                                  sertifikatCtrl,
                                                  (value) => setDlgState(() =>
                                                      isUploadingCertificate =
                                                          value),
                                                  directSource:
                                                      ImageSource.camera,
                                                );
                                              },
                                            ),
                                            ListTile(
                                              dense: true,
                                              leading: const CircleAvatar(
                                                backgroundColor:
                                                    Color(0xFFEFF6FF),
                                                child: Icon(
                                                    Icons.photo_library_rounded,
                                                    color: Color(0xFF2563EB),
                                                    size: 18),
                                              ),
                                              title: const Text(
                                                  'Pilih Foto dari Galeri HP',
                                                  style: TextStyle(
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      fontSize: 12)),
                                              subtitle: const Text(
                                                  'Ambil foto sertifikat/SPPT yang tersimpan di HP',
                                                  style: TextStyle(
                                                      fontSize: 10.5)),
                                              onTap: () async {
                                                Navigator.pop(bCtx);
                                                await _pickCertificateImage(
                                                  setDlgState,
                                                  context,
                                                  sertifikatCtrl,
                                                  (value) => setDlgState(() =>
                                                      isUploadingCertificate =
                                                          value),
                                                  directSource:
                                                      ImageSource.gallery,
                                                );
                                              },
                                            ),
                                            const Divider(height: 12),
                                            ListTile(
                                              dense: true,
                                              leading: const CircleAvatar(
                                                backgroundColor:
                                                    Color(0xFFFEF3C7),
                                                child: Icon(
                                                    Icons.receipt_long_rounded,
                                                    color: Color(0xFFD97706),
                                                    size: 18),
                                              ),
                                              title: const Text(
                                                  'SPPT PBB / Girik / SHM',
                                                  style: TextStyle(
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      fontSize: 12)),
                                              subtitle: const Text(
                                                  'Pilih jenis dokumen kepemilikan lain',
                                                  style: TextStyle(
                                                      fontSize: 10.5)),
                                              onTap: () async {
                                                Navigator.pop(bCtx);
                                                await _pickCertificateImage(
                                                  setDlgState,
                                                  context,
                                                  sertifikatCtrl,
                                                  (value) => setDlgState(() =>
                                                      isUploadingCertificate =
                                                          value),
                                                );
                                              },
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  );
                                },
                          icon: isUploadingCertificate
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child:
                                      CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.description_outlined,
                                  size: 18),
                          label: Text(
                            isUploadingCertificate
                                ? 'Mengunggah dokumen...'
                                : 'Pilih foto bukti sertifikat / SPPT',
                            overflow: TextOverflow.ellipsis,
                          ),
                          style: OutlinedButton.styleFrom(
                            alignment: Alignment.centerLeft,
                            minimumSize: const Size(double.infinity, 44),
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],

                      const SizedBox(height: 6),
                      const Text(
                        '* Catatan: Sertifikat & SPPT digunakan Admin Disperta untuk verifikasi kuota subsidi. Batas fisik poligon sawah akan dipetakan langsung oleh PPL di lapangan.',
                        style: TextStyle(
                            color: Color(0xFF94A3B8),
                            fontSize: 9.5,
                            fontStyle: FontStyle.italic),
                      ),
                      const SizedBox(height: 20),

                      // Submit Button
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: primaryGreen,
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12)),
                            elevation: 2,
                          ),
                          onPressed: isSaving
                              ? null
                              : () async {
                                  if (deskripsiCtrl.text.trim().isEmpty ||
                                      luasCtrl.text.trim().isEmpty ||
                                      alamatCtrl.text.trim().isEmpty) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                          content: Text(
                                              'Nama lahan, luas, dan alamat wajib diisi!')),
                                    );
                                    return;
                                  }
                                  if (landPhoto == null) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content:
                                            Text('Foto lahan wajib diunggah.'),
                                      ),
                                    );
                                    return;
                                  }
                                  if (currentLat == null ||
                                      currentLng == null) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text(
                                          'Tentukan koordinat lahan melalui GPS atau peta.',
                                        ),
                                      ),
                                    );
                                    return;
                                  }
                                  final luas =
                                      double.tryParse(luasCtrl.text.trim());
                                  if (luas == null || luas <= 0) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text(
                                            'Luas lahan harus lebih dari 0.'),
                                      ),
                                    );
                                    return;
                                  }
                                  setDlgState(() => isSaving = true);

                                  final photoUpload =
                                      await SubsidyService.uploadImage(
                                    landPhoto!,
                                    'lahan',
                                  );
                                  if (!ctx.mounted) return;
                                  if (photoUpload['success'] != true) {
                                    setDlgState(() => isSaving = false);
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(photoUpload['message'] ??
                                            'Gagal mengunggah foto lahan.'),
                                      ),
                                    );
                                    return;
                                  }

                                  final res = await SubsidyService.createLand(
                                    lokasiDeskripsi: deskripsiCtrl.text.trim(),
                                    luasM2: luas,
                                    alamatLahan: alamatCtrl.text.trim(),
                                    statusKepemilikan: kepemilikan,
                                    commodityId: selectedComId,
                                    latitude: currentLat,
                                    longitude: currentLng,
                                    fotoLahanUrl: photoUpload['url'] as String,
                                    dokumenSertifikatUrl:
                                        sertifikatCtrl.text.trim().isNotEmpty
                                            ? sertifikatCtrl.text.trim()
                                            : null,
                                  );

                                  if (!ctx.mounted) return;
                                  if (res['success'] == true) {
                                    Navigator.pop(ctx);
                                    if (!mounted) return;
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                          content: Text(
                                              'Lahan berhasil didaftarkan dan siap disurvei PPL!')),
                                    );
                                    _loadAllData();
                                  } else {
                                    setDlgState(() => isSaving = false);
                                    if (!mounted) return;
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                          content: Text(res['message'] ??
                                              'Gagal mendaftarkan lahan.')),
                                    );
                                  }
                                },
                          child: isSaving
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    color: Colors.white,
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Text(
                                  'Simpan Lahan Pertanian',
                                  style: TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13),
                                ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _handleSubmitApplication() async {
    if (_formLandId == null ||
        _formFertilizerId == null ||
        _formJumlahCtrl.text.isEmpty) {
      return;
    }
    final double? jumlah = double.tryParse(_formJumlahCtrl.text.trim());
    if (jumlah == null || jumlah <= 0 || jumlah % 25 != 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Jumlah pengajuan harus kelipatan 25 kg.')),
      );
      return;
    }

    final selectedLand = _lands.firstWhere((l) => l.id == _formLandId,
        orElse: () => _lands.first);

    final farmerPhotoUrl = _farmer?.fotoKtpUrl;
    if (farmerPhotoUrl == null || farmerPhotoUrl.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Unggah foto KTP pada menu Profil sebelum mengajukan.'),
        ),
      );
      setState(() => _activeNav = 1);
      return;
    }
    if (selectedLand.fotoLahanUrl == null ||
        selectedLand.fotoLahanUrl!.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content:
              Text('Unggah foto lahan pada Data Lahan sebelum mengajukan.'),
        ),
      );
      setState(() => _activeNav = 2);
      return;
    }

    setState(() => _isSubmittingApp = true);
    final res = await SubsidyService.submitApplication(
      landId: _formLandId!,
      fertilizerId: _formFertilizerId!,
      jumlahDiajukan: jumlah,
      alamatLahan: selectedLand.alamatLahan,
      latitude: selectedLand.latitude,
      longitude: selectedLand.longitude,
    );
    setState(() => _isSubmittingApp = false);

    if (res['success'] == true) {
      _formJumlahCtrl.clear();
      await _loadAllData();
      setState(() => _activeNav = 4);
    }
  }

  // =========================================================================
  // TAB 6: PEMBUKAAN PUPUK (SCANNER & GEOFENCING VALIDATION PERSIS WEB)
  // =========================================================================
  // =========================================================================
  // TAB 6: PEMBUKAAN PUPUK (WIZARD 4-TAHAP GEOFENCING PERSIS SCREENSHOT 2, 3, 4, 5)
  // =========================================================================
  Widget _buildPembukaanPupukTabContent() {
    final available = _distributions
        .where((distribution) =>
            distribution.statusPenyaluran == 'MENUNGGU_PENGAMBILAN' &&
            distribution.qrCodeHash.isNotEmpty)
        .toList();
    return PetaniQrWizard(
      available: available,
      selectedDistribution: _selectedDistribution,
      scanLocation: _scanLocation,
      pupukPhoto: _pupukPhoto,
      scanQrToken: _scanQrToken,
      scanError: _scanError,
      scanResult: _scanResult,
      step: _pembukaanStep,
      isValidatingLocation: _isValidatingLocation,
      isSubmitting: _isSubmittingScan,
      distanceMeters: _distanceFromSelectedLand,
      scannerController: _qrScannerController,
      onDistributionChanged: (id) {
        final matches = available.where((item) => item.id == id);
        final nextDist = matches.isEmpty ? null : matches.first;
        _qrScannerController.stop();
        setState(() {
          _selectedDistribution = nextDist;
          _scanLocation = null;
          _scanQrToken = null;
          _pupukPhoto = null;
          _scanResult = null;
          _scanError = null;
          _pembukaanStep = 'gps';
        });
        if (nextDist != null) {
          _validateScanLocation();
        }
      },
      onValidateLocation: _validateScanLocation,
      onRestartScanner: _restartQrScanner,
      onUseSelectedQr: () {
        if (_selectedDistribution == null) return;
        setState(() {
          _scanQrToken = _selectedDistribution!.qrCodeHash;
          _scanError = null;
        });
        _qrScannerController.stop();
      },
      onQrDetected: _handleQrTokenDetected,
      onCapturePhoto: _capturePupukPhoto,
      onSubmit: _submitBagOpening,
      onReset: () => setState(() {
        _pembukaanStep = 'gps';
        _scanLocation = null;
        _scanQrToken = null;
        _pupukPhoto = null;
        _scanResult = null;
        _scanError = null;
      }),
    );
  }

  void _handleQrTokenDetected(String token) {
    if (_scanQrToken != null) return;
    setState(() {
      _scanQrToken = token.trim();
      _scanError = null;
    });
    _qrScannerController.stop();
  }

  // Kept below for staged migration reference; the active flow is PetaniQrWizard.
  // ignore: unused_element
  Widget _buildPembukaanPupukTabContentLegacy() {
    final available = _distributions
        .where((distribution) =>
            distribution.statusPenyaluran == 'MENUNGGU_PENGAMBILAN' &&
            distribution.qrCodeHash.isNotEmpty)
        .toList();
    final selectedId =
        available.any((item) => item.id == _selectedDistribution?.id)
            ? _selectedDistribution!.id
            : null;
    final distanceMeters = _distanceFromSelectedLand;
    final position = _scanLocation?.position;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: borderGray),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Pembukaan Pupuk di Lahan',
            style: TextStyle(
                fontSize: 18, fontWeight: FontWeight.w900, color: textDark),
          ),
          const SizedBox(height: 4),
          const Text(
            'Pilih QR karung milik Anda, ambil lokasi GPS dan foto karung yang dibuka. Server akan memvalidasi lokasi lahan.',
            style:
                TextStyle(fontSize: 11, height: 1.4, color: Color(0xFF64748B)),
          ),
          const SizedBox(height: 14),
          if (available.isEmpty)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFFDE68A)),
              ),
              child: const Text(
                'Belum ada karung ber-QR yang siap dibuka. QR akan muncul setelah pengajuan disetujui Admin.',
                style: TextStyle(fontSize: 12, color: Color(0xFF92400E)),
              ),
            )
          else ...[
            DropdownButtonFormField<int>(
              initialValue: selectedId,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: 'Pilih karung pupuk',
                border:
                    OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              ),
              items: available
                  .map((distribution) => DropdownMenuItem(
                        value: distribution.id,
                        child: Text(
                          '#${distribution.applicationId} - ${distribution.namaPupuk} (${distribution.jumlahDisalurkan.toStringAsFixed(0)} kg)',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ))
                  .toList(),
              onChanged: (id) {
                final matches = available.where((item) => item.id == id);
                final selected = matches.isEmpty ? null : matches.first;
                setState(() {
                  _selectedDistribution = selected;
                  _scanLocation = null;
                  _scanQrToken = null;
                  _pupukPhoto = null;
                  _scanResult = null;
                  _scanError = null;
                  _pembukaanStep = 'gps';
                });
              },
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                _buildStepRibbon('1. GPS',
                    isChecked: _scanLocation?.isSuccess == true,
                    isActive: _pembukaanStep == 'gps'),
                const SizedBox(width: 4),
                _buildStepRibbon('2. Scan QR',
                    isChecked: _scanQrToken != null,
                    isActive: _pembukaanStep == 'scan'),
                const SizedBox(width: 4),
                _buildStepRibbon('3. Hasil',
                    isChecked: _scanResult?['success'] == true,
                    isActive: _pembukaanStep == 'result' ||
                        _pembukaanStep == 'success'),
              ],
            ),
            const SizedBox(height: 14),
            if (_pembukaanStep == 'gps') ...[
              if (_scanLocation?.isSuccess == true && position != null) ...[
                _infoCard(
                  'GPS perangkat',
                  '${position.latitude.toStringAsFixed(6)}, ${position.longitude.toStringAsFixed(6)}',
                  distanceMeters == null
                      ? 'Server akan memeriksa titik/poligon lahan.'
                      : 'Jarak dari titik lahan: ${distanceMeters.toStringAsFixed(0)} m',
                  Icons.location_on_outlined,
                ),
                const SizedBox(height: 10),
              ],
              ElevatedButton.icon(
                onPressed: _isValidatingLocation ? null : _validateScanLocation,
                icon: _isValidatingLocation
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.my_location, size: 18),
                label: Text(_isValidatingLocation
                    ? 'Mengambil GPS...'
                    : 'Ambil GPS dan lanjutkan'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: primaryGreen,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
              ),
            ],
            if (_pembukaanStep == 'scan') ...[
              if (_scanQrToken == null) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: SizedBox(
                    height: 260,
                    child: MobileScanner(
                      controller: _qrScannerController,
                      onDetect: _handleQrDetected,
                      errorBuilder: (context, error, child) {
                        return Container(
                          color: const Color(0xFF0F172A),
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(Icons.qr_code_scanner_outlined,
                                  color: Colors.white70, size: 40),
                              const SizedBox(height: 8),
                              const Text(
                                'Kamera belum aktif atau izin belum diberikan.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                    color: Colors.white, fontSize: 12),
                              ),
                              const SizedBox(height: 12),
                              if (_selectedDistribution
                                      ?.qrCodeHash.isNotEmpty ??
                                  false)
                                ElevatedButton.icon(
                                  onPressed: () {
                                    setState(() {
                                      _scanQrToken =
                                          _selectedDistribution!.qrCodeHash;
                                      _scanError = null;
                                    });
                                  },
                                  icon: const Icon(Icons.check_circle_outline,
                                      size: 16),
                                  label:
                                      const Text('Gunakan QR Karung Terpilih'),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: primaryGreen,
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 14, vertical: 8),
                                  ),
                                ),
                              const SizedBox(height: 6),
                              TextButton.icon(
                                onPressed: _restartQrScanner,
                                icon: const Icon(Icons.refresh,
                                    size: 14, color: Colors.white70),
                                label: const Text('Coba Hidupkan Kamera Lagi',
                                    style: TextStyle(
                                        color: Colors.white70, fontSize: 11)),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ),
                if (_selectedDistribution?.qrCodeHash.isNotEmpty ?? false) ...[
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () {
                      setState(() {
                        _scanQrToken = _selectedDistribution!.qrCodeHash;
                        _scanError = null;
                      });
                      try {
                        _qrScannerController.stop();
                      } catch (_) {}
                    },
                    icon: const Icon(Icons.qr_code_2, size: 18),
                    label:
                        const Text('Gunakan QR Karung Terpilih (Tanpa Kamera)'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: primaryGreen,
                      side: const BorderSide(color: primaryGreen),
                      padding: const EdgeInsets.symmetric(vertical: 10),
                    ),
                  ),
                ],
              ] else
                _infoCard('QR terdeteksi', _scanQrToken!,
                    'Pastikan QR pada karung fisik sesuai.', Icons.qr_code_2),
              const SizedBox(height: 10),
              if (_pupukPhoto == null)
                OutlinedButton.icon(
                  onPressed: _capturePupukPhoto,
                  icon: const Icon(Icons.camera_alt_outlined),
                  label: const Text('Ambil foto karung yang dibuka'),
                )
              else ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.file(File(_pupukPhoto!.path),
                      height: 180, fit: BoxFit.cover),
                ),
                TextButton.icon(
                  onPressed: _capturePupukPhoto,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Ambil ulang foto'),
                ),
              ],
              const SizedBox(height: 10),
              ElevatedButton.icon(
                onPressed: _isSubmittingScan ||
                        _scanQrToken == null ||
                        _pupukPhoto == null
                    ? null
                    : _submitBagOpening,
                icon: _isSubmittingScan
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.verified_outlined),
                label: Text(_isSubmittingScan
                    ? 'Memvalidasi...'
                    : 'Validasi GPS dan catat pembukaan'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: primaryGreen,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
              ),
            ],
            if (_pembukaanStep == 'result' || _pembukaanStep == 'success') ...[
              _infoCard(
                _scanResult?['success'] == true
                    ? 'Pembukaan berhasil'
                    : 'Pembukaan belum berhasil',
                _scanResult?['status']?.toString() ?? 'Tidak diketahui',
                _scanResult?['message']?.toString() ??
                    'Server tidak memberikan hasil validasi.',
                _scanResult?['success'] == true
                    ? Icons.check_circle_outline
                    : Icons.error_outline,
              ),
              if (_scanQrToken != null) ...[
                const SizedBox(height: 8),
                SelectableText('QR: $_scanQrToken',
                    style:
                        const TextStyle(fontSize: 10, fontFamily: 'monospace')),
              ],
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () => setState(() {
                  _pembukaanStep = 'gps';
                  _scanLocation = null;
                  _scanQrToken = null;
                  _pupukPhoto = null;
                  _scanResult = null;
                  _scanError = null;
                }),
                icon: const Icon(Icons.restart_alt),
                label: const Text('Mulai pembukaan karung lain'),
              ),
            ],
            if (_scanError != null) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF1F2),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFFECDD3)),
                ),
                child: Text(_scanError!,
                    style: const TextStyle(
                        color: Color(0xFF9F1239), fontSize: 11)),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _infoCard(String title, String value, String detail, IconData icon) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderGray),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: primaryGreen, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(
                        fontSize: 10, color: Color(0xFF64748B))),
                const SizedBox(height: 3),
                Text(value,
                    style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                        color: textDark)),
                const SizedBox(height: 3),
                Text(detail,
                    style: const TextStyle(
                        fontSize: 10, color: Color(0xFF64748B))),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStepRibbon(
    String label, {
    required bool isChecked,
    required bool isActive,
  }) {
    final background = isActive
        ? darkEmerald
        : isChecked
            ? const Color(0xFFDCFCE7)
            : const Color(0xFFF1F5F9);
    final foreground = isActive
        ? Colors.white
        : isChecked
            ? const Color(0xFF166534)
            : const Color(0xFF64748B);
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 3),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: isActive ? darkEmerald : borderGray),
        ),
        child: Text(
          label,
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
              fontSize: 9, fontWeight: FontWeight.bold, color: foreground),
        ),
      ),
    );
  }

  Widget _buildRiwayatPembukaanTabContent() {
    final validScans =
        _scans.where((scan) => scan.statusValidasi == 'VALID').toList();
    final totalUsed =
        validScans.fold<double>(0, (total, scan) => total + scan.jumlahKg);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: borderGray),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Riwayat Pembukaan Pupuk (${_scans.length})',
              style: const TextStyle(
                  fontWeight: FontWeight.w900, fontSize: 15, color: textDark)),
          const SizedBox(height: 4),
          const Text(
              'Riwayat ini diambil dari catatan pemindaian server, termasuk scan yang ditolak.',
              style: TextStyle(color: Color(0xFF64748B), fontSize: 10.5)),
          const SizedBox(height: 10),
          Text('Total berhasil dibuka: ${totalUsed.toStringAsFixed(0)} kg',
              style: const TextStyle(
                  color: Color(0xFF166534),
                  fontWeight: FontWeight.bold,
                  fontSize: 11)),
          const SizedBox(height: 14),
          if (_scans.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Text('Belum ada riwayat pembukaan karung.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Color(0xFF64748B), fontSize: 12)),
            )
          else
            for (final scan in _scans)
              Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: borderGray),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                            child: Text(
                                '${scan.jenisPupuk} ? ${scan.jumlahPupuk}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12,
                                    color: textDark))),
                        Text(scan.statusValidasi,
                            style: TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.bold,
                                color: scan.statusValidasi == 'VALID'
                                    ? const Color(0xFF166534)
                                    : const Color(0xFF9F1239))),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text('${scan.tanggal} ? ${scan.waktu}',
                        style: const TextStyle(
                            fontSize: 10, color: Color(0xFF64748B))),
                    const SizedBox(height: 4),
                    Text('Lahan: ${scan.namaLahan} ? ${scan.alamatLahan}',
                        style: const TextStyle(
                            fontSize: 10, color: Color(0xFF64748B))),
                    if (scan.latitude != null && scan.longitude != null)
                      Text(
                          'GPS: ${scan.latitude!.toStringAsFixed(6)}, ${scan.longitude!.toStringAsFixed(6)}',
                          style: const TextStyle(
                              fontSize: 9, color: Color(0xFF64748B))),
                    if (scan.fotoPupukUrl != null) ...[
                      const SizedBox(height: 8),
                      Image.network(
                        ApiConfig.fileUrl(scan.fotoPupukUrl),
                        height: 140,
                        width: double.infinity,
                        fit: BoxFit.cover,
                        errorBuilder: (context, error, stackTrace) =>
                            const Text('Foto tidak dapat dimuat.',
                                style: TextStyle(
                                    fontSize: 10, color: Color(0xFF64748B))),
                      ),
                    ],
                  ],
                ),
              ),
        ],
      ),
    );
  }

  // =========================================================================
  // COMPACT NAVIGATION & QUICK ACTION HELPERS
  // =========================================================================
  Widget _buildQuickActionsRow() {
    return Row(
      children: [
        Expanded(
          child: _buildQuickActionTile(
            icon: Icons.add_circle_outline_rounded,
            label: 'Ajukan\nSubsidi',
            color: primaryGreen,
            bgColor: const Color(0xFFECFDF5),
            onTap: () => setState(() {
              _activeNav = 3;
              _bottomNavIndex = 3;
            }),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _buildQuickActionTile(
            icon: Icons.qr_code_scanner_rounded,
            label: 'Scan QR\nPupuk',
            color: const Color(0xFF0284C7),
            bgColor: const Color(0xFFE0F2FE),
            onTap: () => setState(() {
              _activeNav = 6;
              _bottomNavIndex = 2;
            }),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _buildQuickActionTile(
            icon: Icons.pie_chart_outline_rounded,
            label: 'Detail\nKuota',
            color: const Color(0xFFD97706),
            bgColor: const Color(0xFFFEF3C7),
            onTap: () => setState(() {
              _activeNav = 5;
              _bottomNavIndex = 0;
            }),
          ),
        ),
      ],
    );
  }

  Widget _buildQuickActionTile({
    required IconData icon,
    required String label,
    required Color color,
    required Color bgColor,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: borderGray),
          boxShadow: const [
            BoxShadow(
              color: Color(0x06000000),
              blurRadius: 6,
              offset: Offset(0, 2),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: bgColor,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, size: 20, color: color),
            ),
            const SizedBox(height: 6),
            Text(
              label,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 11,
                height: 1.15,
                fontWeight: FontWeight.w600,
                color: textDark,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSubViewHeader({
    required String title,
    required String backLabel,
    required VoidCallback onBack,
  }) {
    return Row(
      children: [
        InkWell(
          onTap: onBack,
          borderRadius: BorderRadius.circular(10),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: borderGray),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.arrow_back_ios_new_rounded,
                    size: 13, color: textDark),
                const SizedBox(width: 5),
                Text(
                  backLabel,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: textDark,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.bold,
              color: textDark,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildStatusActionBanner() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFFECFDF5),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFA7F3D0)),
      ),
      child: Row(
        children: [
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Butuh pupuk subsidi baru?',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: darkEmerald,
                  ),
                ),
                SizedBox(height: 2),
                Text(
                  'Ajukan permohonan sesuai luas lahan terdaftar.',
                  style: TextStyle(fontSize: 11.5, color: Color(0xFF047857)),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          ElevatedButton.icon(
            onPressed: () => setState(() {
              _activeNav = 3;
              _bottomNavIndex = 3;
            }),
            icon: const Icon(Icons.add_rounded, size: 16),
            label: const Text('Ajukan', style: TextStyle(fontSize: 12)),
            style: ElevatedButton.styleFrom(
              backgroundColor: primaryGreen,
              foregroundColor: Colors.white,
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQrSegmentedToggle() {
    final isScan = _activeNav == 6;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderGray),
      ),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              onTap: () => setState(() => _activeNav = 6),
              borderRadius: BorderRadius.circular(9),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 9),
                decoration: BoxDecoration(
                  color: isScan ? primaryGreen : Colors.transparent,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.qr_code_scanner_rounded,
                      size: 16,
                      color: isScan ? Colors.white : const Color(0xFF64748B),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Scan QR Pupuk',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: isScan ? Colors.white : const Color(0xFF475569),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Expanded(
            child: InkWell(
              onTap: () => setState(() => _activeNav = 7),
              borderRadius: BorderRadius.circular(9),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 9),
                decoration: BoxDecoration(
                  color: !isScan ? primaryGreen : Colors.transparent,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.history_rounded,
                      size: 16,
                      color: !isScan ? Colors.white : const Color(0xFF64748B),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Riwayat Scan',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: !isScan ? Colors.white : const Color(0xFF475569),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // =========================================================================
  // MAIN SCAFFOLD & BODY
  // =========================================================================
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: slateBg,
      appBar: _buildCustomAppBar(),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: primaryGreen))
          : RefreshIndicator(
              color: primaryGreen,
              onRefresh: _loadAllData,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // 1. Beranda (Dashboard)
                    if (_activeNav == 0) ...[
                      _buildQuickActionsRow(),
                      const SizedBox(height: 14),
                      _buildKpiGrid(),
                      const SizedBox(height: 14),
                      _buildDashboardRingkasanKuotaCard(),
                      const SizedBox(height: 16),
                      _buildDashboardStatusPengajuanTerkini(),
                    ] else if (_activeNav == 1) ...[
                      _buildProfileTabContent(),
                    ] else if (_activeNav == 2) ...[
                      _buildLandsTabContent(),
                    ] else if (_activeNav == 3) ...[
                      _buildSubViewHeader(
                        title: 'Pengajuan Subsidi',
                        backLabel: 'Kembali ke Status',
                        onBack: () => setState(() {
                          _activeNav = 4;
                          _bottomNavIndex = 3;
                        }),
                      ),
                      const SizedBox(height: 12),
                      _buildApplicationTabContent(),
                    ] else if (_activeNav == 4) ...[
                      _buildStatusActionBanner(),
                      const SizedBox(height: 14),
                      _buildStatusPengajuanTerkiniSection(),
                    ] else if (_activeNav == 5) ...[
                      _buildSubViewHeader(
                        title: 'Detail Kuota Pupuk',
                        backLabel: 'Kembali ke Beranda',
                        onBack: () => setState(() {
                          _activeNav = 0;
                          _bottomNavIndex = 0;
                        }),
                      ),
                      const SizedBox(height: 12),
                      _buildRingkasanKuotaCard(),
                    ] else if (_activeNav == 6 || _activeNav == 7) ...[
                      _buildQrSegmentedToggle(),
                      const SizedBox(height: 14),
                      if (_activeNav == 6)
                        _buildPembukaanPupukTabContent()
                      else
                        _buildRiwayatPembukaanTabContent(),
                    ] else ...[
                      _buildKpiGrid(),
                      const SizedBox(height: 14),
                      _buildStatusPengajuanTerkiniSection(),
                    ],

                    const SizedBox(height: 30),
                  ],
                ),
              ),
            ),
      // 4. Bottom Navigation Bar Persis Gambar
      bottomNavigationBar: _buildCustomBottomBar(),
    );
  }
}
