import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';

import '../controllers/settings_controller.dart';
import '../helpers/session_manager.dart';
import '../helpers/session_sync_guard.dart';
import '../theme/app_colors.dart';
import '../theme/glass_widgets.dart';
import 'auth_screen.dart';
import 'employee_management_screen.dart';
import '../data/datasources/firebase/core_firebase_datasource.dart';
import '../helpers/app_notification.dart';
import '../helpers/owner_realtime_notifier.dart';
import '../helpers/printer_helper.dart';
import '../helpers/theme_controller.dart';
import '../helpers/thermal_receipt_encoder.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen>
    with WidgetsBindingObserver {
  bool _isLoading = false;

  final SettingsController _controller = SettingsController();

  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _addressController = TextEditingController();
  File? _logoFile;
  final ImagePicker _picker = ImagePicker();

  String _ownerPin = "260679";
  int _paperWidthMm = ThermalReceiptEncoder.paper80mm;
  double _receiptScale = 1.0;
  bool _showBarcodeOnSticker = true;
  ThermalPrintBoldness _printBoldness = ThermalPrintBoldness.bold;
  bool _notifyEmployeeTx = true;
  bool _batteryOptIgnored = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadStoreSettings();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _nameController.dispose();
    _phoneController.dispose();
    _addressController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && Platform.isAndroid && mounted) {
      _refreshBatteryOptimizationStatus();
    }
  }

  Future<void> _refreshBatteryOptimizationStatus() async {
    final ignored = await OwnerRealtimeNotifier.isBatteryOptimizationIgnored();
    if (mounted) {
      setState(() => _batteryOptIgnored = ignored);
    }
  }

  Future<void> _loadStoreSettings() async {
    setState(() => _isLoading = true);
    final data = await _controller.loadSettings();
    final savedPaperMm = await PrinterHelper.getPaperWidthMm();
    final savedReceiptScale = await PrinterHelper.getReceiptScale();
    final savedShowBarcode = await PrinterHelper.getShowBarcodeOnSticker();
    final savedPrintBoldness = await PrinterHelper.getPrintBoldness();
    final savedNotifyEmp = await OwnerRealtimeNotifier.isEnabled();
    final batteryIgnored =
        await OwnerRealtimeNotifier.isBatteryOptimizationIgnored();

    if (mounted) {
      setState(() {
        _nameController.text = data['name'] ?? "Bos Depot & TB";
        _phoneController.text = data['phone'] ?? "";
        _addressController.text = data['address'] ?? "";
        if (data['logo'] != null && data['logo']!.isNotEmpty) {
          _logoFile = File(data['logo']!);
        }

        if (data['pin'] != null && data['pin']!.isNotEmpty) {
          _ownerPin = data['pin']!;
        }

        _paperWidthMm = savedPaperMm;
        _receiptScale = savedReceiptScale;
        _showBarcodeOnSticker = savedShowBarcode;
        _printBoldness = savedPrintBoldness;
        _notifyEmployeeTx = savedNotifyEmp;
        _batteryOptIgnored = batteryIgnored;
        _isLoading = false;
      });
    }
  }

  Future<void> _toggleEmployeeTxNotification(bool enabled) async {
    await OwnerRealtimeNotifier.setEnabled(enabled);
    if (!mounted) return;
    setState(() => _notifyEmployeeTx = enabled);
    AppNotification.show(
      context,
      message: enabled
          ? "Notifikasi transaksi karyawan diaktifkan untuk Pemilik."
          : "Notifikasi transaksi karyawan dimatikan.",
      type: enabled ? AppNotificationType.success : AppNotificationType.info,
    );
  }

  Future<void> _updatePaperWidth(int paperMm) async {
    await PrinterHelper.setPaperWidthMm(paperMm);
    if (!mounted) return;
    setState(() => _paperWidthMm = paperMm);
    AppNotification.show(
      context,
      message: "Ukuran kertas printer diatur ke ${paperMm}mm (${ThermalReceiptEncoder.dotsForPaperMm(paperMm)} dot)",
      type: AppNotificationType.success,
    );
  }

  Future<void> _updateReceiptScale(ThermalPrintSize preset) async {
    final scale = ThermalReceiptEncoder.scaleForPreset(preset);
    await PrinterHelper.setReceiptScale(scale);
    if (!mounted) return;
    setState(() => _receiptScale = scale);
    final label = preset == ThermalPrintSize.small
        ? "Kecil (Hemat Kertas)"
        : preset == ThermalPrintSize.large
            ? "Besar (Jelas)"
            : "Normal (Standar)";
    AppNotification.show(
      context,
      message: "Ukuran huruf nota diatur ke $label",
      type: AppNotificationType.success,
    );
  }

  Future<void> _toggleShowBarcodeOnSticker(bool show) async {
    await PrinterHelper.setShowBarcodeOnSticker(show);
    if (!mounted) return;
    setState(() => _showBarcodeOnSticker = show);
    AppNotification.show(
      context,
      message: show
          ? "Stiker harga akan menampilkan Barcode"
          : "Stiker harga hanya menampilkan Nama Barang & Harga saja",
      type: AppNotificationType.success,
    );
  }

  Future<void> _updatePrintBoldness(ThermalPrintBoldness boldness) async {
    await PrinterHelper.setPrintBoldness(boldness);
    if (!mounted) return;
    setState(() => _printBoldness = boldness);
    final label = boldness == ThermalPrintBoldness.extraBold
        ? "Ekstra Tebal (Paling Hitam)"
        : boldness == ThermalPrintBoldness.bold
            ? "Tebal (Jelas & Tegas)"
            : "Normal (Standar)";
    AppNotification.show(
      context,
      message: "Ketebalan tulisan cetak diatur ke $label",
      type: AppNotificationType.success,
    );
  }

  Future<void> _pickLogo() async {
    final XFile? image = await _picker.pickImage(source: ImageSource.gallery);
    if (image != null) {
      final appDir = await getApplicationDocumentsDirectory();
      final fileName =
          'store_logo_${DateTime.now().millisecondsSinceEpoch}.png';
      final savedImage = await File(
        image.path,
      ).copy('${appDir.path}/$fileName');

      setState(() {
        _logoFile = savedImage;
      });
    }
  }

  Future<void> _saveSettings() async {
    setState(() => _isLoading = true);
    await _controller.saveSettings(
      _nameController.text,
      _phoneController.text,
      _addressController.text,
      _logoFile?.path,
    );
    if (mounted) {
      setState(() => _isLoading = false);
      AppNotification.show(context, message: "Identitas Toko Berhasil Disimpan di Cloud!", type: AppNotificationType.success);
    }
  }

  void _showEditNameDialog() {
    final TextEditingController nameCtrl = TextEditingController(
      text: SessionManager().userName,
    );

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.pureWhite,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text(
          "Edit Nama Pengguna",
          style: TextStyle(
            color: AppColors.primaryNavy,
            fontWeight: FontWeight.bold,
          ),
        ),
        content: TextField(
          controller: nameCtrl,
          decoration: InputDecoration(
            labelText: "Nama Tampilan Baru",
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              "Batal",
              style: TextStyle(color: AppColors.textGrey),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primaryNavy,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            onPressed: () async {
              if (nameCtrl.text.isNotEmpty) {
                setState(() => _isLoading = true);
                Navigator.pop(ctx);

                bool success = await _controller.updateUserName(nameCtrl.text);

                if (!mounted) return;

                setState(() => _isLoading = false);
                if (success) {
                  AppNotification.show(context, message: "Nama berhasil diperbarui secara permanen!", type: AppNotificationType.success);
                  // 🔥 FIX UI: Paksa render ulang layar biar nama baru langsung muncul!
                  setState(() {});
                }
              }
            },
            child: const Text(
              "SIMPAN",
              style: TextStyle(
                color: AppColors.pureWhite,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showChangePinDialog() async {
    final TextEditingController oldPinCtrl = TextEditingController();
    final TextEditingController newPinCtrl = TextEditingController();
    String errorMsg = "";

    await showDialog(
      context: context,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (innerCtx, setDialogState) {
            return AlertDialog(
              backgroundColor: AppColors.pureWhite,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              title: const Text(
                "Ganti PIN Pemilik",
                style: TextStyle(
                  color: AppColors.primaryNavy,
                  fontWeight: FontWeight.bold,
                ),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: oldPinCtrl,
                    keyboardType: TextInputType.number,
                    maxLength: 6,
                    obscureText: true,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: InputDecoration(
                      labelText: "PIN Lama",
                      counterText: "",
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                  const SizedBox(height: 15),
                  TextField(
                    controller: newPinCtrl,
                    keyboardType: TextInputType.number,
                    maxLength: 6,
                    obscureText: true,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: InputDecoration(
                      labelText: "PIN Baru (6 Angka)",
                      counterText: "",
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                  if (errorMsg.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        errorMsg,
                        style: const TextStyle(
                          color: AppColors.statusRed,
                          fontSize: 12,
                        ),
                      ),
                    ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogCtx),
                  child: Text(
                    "Batal",
                    style: TextStyle(color: AppColors.textGrey),
                  ),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primaryNavy,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  onPressed: () async {
                    if (oldPinCtrl.text.isEmpty || newPinCtrl.text.isEmpty) {
                      setDialogState(
                        () => errorMsg = "Semua kolom wajib diisi!",
                      );
                      return;
                    }

                    if (newPinCtrl.text.length < 6) {
                      setDialogState(
                        () => errorMsg = "PIN Baru wajib 6 Angka!",
                      );
                      return;
                    }

                    String? result = await _controller.changePin(
                      oldPinCtrl.text,
                      newPinCtrl.text,
                    );

                    if (!mounted) return;

                    if (result != null) {
                      setDialogState(() => errorMsg = result);
                    } else {
                      setState(() {
                        _ownerPin = newPinCtrl.text;
                      });
                      Navigator.pop(dialogCtx);
                      AppNotification.show(context, message: "PIN Berhasil Diganti di Cloud!", type: AppNotificationType.success);
                    }
                  },
                  child: const Text(
                    "SIMPAN",
                    style: TextStyle(
                      color: AppColors.pureWhite,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _showOnlineInfoDialog(String title, String message) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.pureWhite,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          title,
          style: const TextStyle(
            color: AppColors.primaryNavy,
            fontWeight: FontWeight.bold,
          ),
        ),
        content: Text(
          message,
          style: TextStyle(color: AppColors.textDark),
        ),
        actions: [
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primaryNavy,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            onPressed: () => Navigator.pop(ctx),
            child: const Text(
              "MENGERTI",
              style: TextStyle(color: AppColors.pureWhite),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _resyncCloudSession() async {
    setState(() => _isLoading = true);
    try {
      final status = SessionSyncGuard.validateCurrentSession();
      if (status != SessionSyncStatus.valid) {
        await SessionSyncGuard.performFullAccountLogout();
        if (!mounted) return;
        AppNotification.show(
          context,
          message: SessionSyncGuard.describeIssue(status),
          type: AppNotificationType.warning,
          duration: const Duration(seconds: 5),
        );
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (context) => const AuthScreen()),
          (Route<dynamic> route) => false,
        );
        return;
      }

      final bool refreshed =
          await SessionSyncGuard.refreshAuthTokenBestEffort(forceRefresh: true);
      await _loadStoreSettings();
      if (!mounted) return;
      AppNotification.show(
        context,
        message: refreshed
            ? "Sesi Cloud & data toko berhasil disinkronkan ulang dari server!"
            : "Perangkat sedang offline atau jaringan lambat. Menampilkan data cache lokal.",
        type: refreshed
            ? AppNotificationType.success
            : AppNotificationType.warning,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      AppNotification.show(
        context,
        message: "Gagal sinkronisasi ulang: $e",
        type: AppNotificationType.error,
      );
    }
  }

  void _logout() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.cardSurface,
        title: Text(
          "Logout Akun?",
          style: TextStyle(
            fontWeight: FontWeight.bold,
            color: AppColors.primaryInk,
          ),
        ),
        content: Text(
          "Akun Google / Karyawan akan keluar dari perangkat ini dan Anda akan diarahkan ke halaman masuk akun.",
          style: TextStyle(color: AppColors.textDark),
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              "Batal",
              style: TextStyle(color: AppColors.textGrey),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.statusRed,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onPressed: () async {
              await SessionSyncGuard.performFullAccountLogout(
                clearNotifications: true,
              );
              await Future.delayed(const Duration(milliseconds: 150));

              if (!mounted) return;

              Navigator.of(context).pushAndRemoveUntil(
                MaterialPageRoute(
                  builder: (context) => const AuthScreen(),
                ),
                (Route<dynamic> route) => false,
              );
            },
            child: const Text(
              "YA, LOGOUT AKUN",
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showFactoryResetDialog() async {
    final TextEditingController pinCtrl = TextEditingController();
    final TextEditingController hapusCtrl = TextEditingController();
    bool isPinValid = false;
    bool isResetting = false;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (innerCtx, setDialogState) {
          if (!isPinValid) {
            return AlertDialog(
              backgroundColor: AppColors.pureWhite,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              title: const Row(
                children: [
                  Icon(Icons.lock, color: AppColors.statusRed),
                  SizedBox(width: 10),
                  Text(
                    "Otorisasi Reset",
                    style: TextStyle(
                      color: AppColors.statusRed,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    "Fitur ini akan MENGHAPUS PERMANEN seluruh data operasional toko (Barang, Transaksi, Kas, dll). \n\nMasukkan PIN Bos untuk melanjutkan:",
                  ),
                  const SizedBox(height: 15),
                  TextField(
                    controller: pinCtrl,
                    keyboardType: TextInputType.number,
                    obscureText: true,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 24,
                      letterSpacing: 8,
                      fontWeight: FontWeight.bold,
                    ),
                    decoration: InputDecoration(
                      hintText: "••••••",
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogCtx),
                  child: Text(
                    "Batal",
                    style: TextStyle(color: AppColors.textGrey),
                  ),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.statusRed,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onPressed: () {
                    if (pinCtrl.text == _ownerPin) {
                      setDialogState(() => isPinValid = true);
                    } else {
                      AppNotification.show(context, message: "PIN SALAH!", type: AppNotificationType.error);
                    }
                  },
                  child: const Text(
                    "LANJUT",
                    style: TextStyle(
                      color: AppColors.pureWhite,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            );
          } else {
            return AlertDialog(
              backgroundColor: AppColors.pureWhite,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              title: const Row(
                children: [
                  Icon(
                    Icons.warning_amber_rounded,
                    color: AppColors.statusRed,
                    size: 28,
                  ),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      "PERINGATAN KERAS!",
                      style: TextStyle(
                        color: AppColors.statusRed,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
              content: isResetting
                  ? const Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircularProgressIndicator(color: AppColors.statusRed),
                        SizedBox(height: 15),
                        Text(
                          "Membakar semua data...",
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: AppColors.statusRed,
                          ),
                        ),
                      ],
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          "Semua data Produk, Transaksi, Uang Kas, Pengeluaran Bensin, Riwayat Stok, dan Pelanggan akan hangus rata dengan tanah menjadi 0.\n\nKetik kata HAPUS (Huruf Kapital) di bawah ini untuk mengeksekusi:",
                          style: TextStyle(
                            color: AppColors.textDark,
                            height: 1.4,
                          ),
                        ),
                        const SizedBox(height: 15),
                        TextField(
                          controller: hapusCtrl,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 18,
                            color: AppColors.statusRed,
                          ),
                          decoration: InputDecoration(
                            hintText: "HAPUS",
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                      ],
                    ),
              actions: isResetting
                  ? []
                  : [
                      TextButton(
                        onPressed: () => Navigator.pop(dialogCtx),
                        child: Text(
                          "Batal",
                          style: TextStyle(color: AppColors.textGrey),
                        ),
                      ),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.statusRed,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        onPressed: () async {
                          if (hapusCtrl.text == "HAPUS") {
                            setDialogState(() => isResetting = true);
                            try {
                              await CoreFirebaseDataSource().factoryReset();

                              if (!mounted) return;

                              Navigator.pop(dialogCtx);
                              AppNotification.show(context, message: "RESET PABRIK BERHASIL! Aplikasi bersih kembali seperti baru.", type: AppNotificationType.success, duration: Duration(seconds: 4));
                            } catch (e) {
                              setDialogState(() => isResetting = false);

                              if (!mounted) return;
                              AppNotification.show(context, message: "Gagal reset: $e", type: AppNotificationType.error);
                            }
                          } else {
                            AppNotification.show(context, message: "Kata konfirmasi tidak cocok atau huruf kecil!", type: AppNotificationType.error);
                          }
                        },
                        child: const Text(
                          "HAPUS DATA SEKARANG",
                          style: TextStyle(
                            color: AppColors.pureWhite,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
            );
          }
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final User? activeFirebaseUser = FirebaseAuth.instance.currentUser;
    String userName =
        activeFirebaseUser?.displayName ??
        SessionManager().userName ??
        "Pengguna Cloud";
    String userEmail = (SessionManager().isOwner
            ? activeFirebaseUser?.email
            : SessionManager().userEmail) ??
        SessionManager().userEmail ??
        "email@tidak.diketahui";

    return Scaffold(
      backgroundColor: AppColors.liquidBackground,
      appBar: AppBar(
        title: const Text(
          "Pengaturan & Data",
          style: TextStyle(color: AppColors.pureWhite, fontWeight: FontWeight.bold),
        ),
        backgroundColor: AppColors.navyGlassStart,
        flexibleSpace: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [AppColors.navyGlassStart, AppColors.navyGlassMid],
            ),
          ),
        ),
        iconTheme: const IconThemeData(color: AppColors.pureWhite),
        elevation: 0,
      ),
      body: LiquidAmbientBackground(
        child: DepotLoadingGate(
          isLoading: _isLoading,
          message: "Memproses data pengaturan...",
          child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  GlassContainer(
                    borderRadius: 20,
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      children: [
                        Container(
                          width: 60,
                          height: 60,
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [AppColors.navyGlassStart, AppColors.navyGlassMid],
                            ),
                            borderRadius: BorderRadius.circular(18),
                            boxShadow: [
                              BoxShadow(
                                color: AppColors.primaryNavy.withValues(alpha: 0.25),
                                blurRadius: 10,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          child: const Icon(
                            Icons.person,
                            size: 32,
                            color: AppColors.pureWhite,
                          ),
                        ),
                        const SizedBox(width: 15),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(
                                    child: Text(
                                      userName,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 18,
                                        color: AppColors.primaryNavy,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  GestureDetector(
                                    onTap: _showEditNameDialog,
                                    child: Icon(
                                      Icons.edit,
                                      size: 18,
                                      color: AppColors.textGrey,
                                    ),
                                  ),
                                ],
                              ),
                              Text(
                                userEmail,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: AppColors.textGrey,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 5),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.statusGreen.withOpacity(0.2),
                                  borderRadius: BorderRadius.circular(5),
                                ),
                                child: const Text(
                                  "Terkoneksi ke Cloud",
                                  style: TextStyle(
                                    color: AppColors.statusGreen,
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 25),
                  const Text(
                    "Identitas Toko",
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                      color: AppColors.primaryNavy,
                    ),
                  ),
                  const SizedBox(height: 10),

                  GlassContainer(
                    borderRadius: 22,
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      children: [
                        GestureDetector(
                          onTap: _pickLogo,
                          child: Center(
                            child: CircleAvatar(
                              radius: 45,
                              backgroundColor: AppColors.menuTealBg,
                              backgroundImage: _logoFile != null
                                  ? FileImage(_logoFile!)
                                  : null,
                              child: _logoFile == null
                                  ? const Icon(
                                      Icons.camera_alt,
                                      size: 30,
                                      color: AppColors.menuTealIcon,
                                    )
                                  : null,
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Center(
                          child: Text(
                            "Ketuk untuk ganti logo",
                            style: TextStyle(
                              color: AppColors.textGrey,
                              fontSize: 11,
                            ),
                          ),
                        ),
                        const SizedBox(height: 25),

                        _buildTextField(
                          "Nama Toko",
                          Icons.store,
                          _nameController,
                        ),
                        const SizedBox(height: 15),
                        _buildTextField(
                          "Nomor HP (Untuk di Nota)",
                          Icons.phone,
                          _phoneController,
                          isPhone: true,
                        ),
                        const SizedBox(height: 15),
                        _buildTextField(
                          "Alamat Toko",
                          Icons.location_on,
                          _addressController,
                        ),

                        const SizedBox(height: 25),
                        SizedBox(
                          width: double.infinity,
                          height: 50,
                          child: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.primaryNavy,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            onPressed: _saveSettings,
                            child: const Text(
                              "SIMPAN IDENTITAS",
                              style: TextStyle(
                                color: AppColors.pureWhite,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 30),
                  const Text(
                    "Printer Thermal",
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                      color: AppColors.primaryNavy,
                    ),
                  ),
                  const SizedBox(height: 10),

                  GlassContainer(
                    borderRadius: 20,
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            GlassIconBadge(
                              icon: Icons.print_rounded,
                              iconColor: AppColors.menuBlueIcon,
                              bgColor: AppColors.menuBlueBg,
                              size: 44,
                              iconSize: 22,
                              radius: 12,
                            ),
                            SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    "Ukuran Kertas Nota",
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 15,
                                      color: AppColors.textDark,
                                    ),
                                  ),
                                  SizedBox(height: 2),
                                  Text(
                                    "Sesuaikan dengan lebar gulungan printer (HP & Tablet otomatis presisi)",
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: AppColors.textGrey,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              child: ChoiceChip(
                                selectedColor: AppColors.menuBlueBg,
                                checkmarkColor: AppColors.primaryNavy,
                                side: BorderSide(
                                  color: _paperWidthMm == ThermalReceiptEncoder.paper80mm
                                      ? AppColors.primaryNavy
                                      : AppColors.borderLight,
                                  width: _paperWidthMm == ThermalReceiptEncoder.paper80mm
                                      ? 1.5
                                      : 1.0,
                                ),
                                label: Center(
                                  child: Text(
                                    "80mm (576 dot)",
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: _paperWidthMm == ThermalReceiptEncoder.paper80mm
                                          ? AppColors.primaryNavy
                                          : AppColors.textDark,
                                    ),
                                  ),
                                ),
                                selected: _paperWidthMm == ThermalReceiptEncoder.paper80mm,
                                onSelected: (selected) {
                                  if (selected) {
                                    _updatePaperWidth(ThermalReceiptEncoder.paper80mm);
                                  }
                                },
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: ChoiceChip(
                                selectedColor: AppColors.menuTealBg,
                                checkmarkColor: AppColors.menuTealDark,
                                side: BorderSide(
                                  color: _paperWidthMm == ThermalReceiptEncoder.paper58mm
                                      ? AppColors.menuTealIcon
                                      : AppColors.borderLight,
                                  width: _paperWidthMm == ThermalReceiptEncoder.paper58mm
                                      ? 1.5
                                      : 1.0,
                                ),
                                label: Center(
                                  child: Text(
                                    "58mm (384 dot)",
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: _paperWidthMm == ThermalReceiptEncoder.paper58mm
                                          ? AppColors.menuTealDark
                                          : AppColors.textDark,
                                    ),
                                  ),
                                ),
                                selected: _paperWidthMm == ThermalReceiptEncoder.paper58mm,
                                onSelected: (selected) {
                                  if (selected) {
                                    _updatePaperWidth(ThermalReceiptEncoder.paper58mm);
                                  }
                                },
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        const Divider(height: 1),
                        const SizedBox(height: 14),
                        Text(
                          "Besar-Kecil Huruf Nota",
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13.5,
                            color: AppColors.textDark,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: ChoiceChip(
                                selectedColor: AppColors.menuBlueBg,
                                checkmarkColor: AppColors.primaryNavy,
                                label: const Center(child: Text("Kecil")),
                                selected:
                                    ThermalReceiptEncoder.presetForScale(_receiptScale) ==
                                        ThermalPrintSize.small,
                                onSelected: (s) {
                                  if (s) {
                                    _updateReceiptScale(ThermalPrintSize.small);
                                  }
                                },
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: ChoiceChip(
                                selectedColor: AppColors.menuBlueBg,
                                checkmarkColor: AppColors.primaryNavy,
                                label: const Center(child: Text("Normal")),
                                selected:
                                    ThermalReceiptEncoder.presetForScale(_receiptScale) ==
                                        ThermalPrintSize.normal,
                                onSelected: (s) {
                                  if (s) {
                                    _updateReceiptScale(ThermalPrintSize.normal);
                                  }
                                },
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: ChoiceChip(
                                selectedColor: AppColors.menuBlueBg,
                                checkmarkColor: AppColors.primaryNavy,
                                label: const Center(child: Text("Besar")),
                                selected:
                                    ThermalReceiptEncoder.presetForScale(_receiptScale) ==
                                        ThermalPrintSize.large,
                                onSelected: (s) {
                                  if (s) {
                                    _updateReceiptScale(ThermalPrintSize.large);
                                  }
                                },
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        const Divider(height: 1),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            GlassIconBadge(
                              icon: Icons.qr_code_2_rounded,
                              iconColor: _showBarcodeOnSticker
                                  ? AppColors.menuBlueIcon
                                  : AppColors.textGrey,
                              bgColor: _showBarcodeOnSticker
                                  ? AppColors.menuBlueBg
                                  : AppColors.surfaceGrey,
                              size: 40,
                              iconSize: 20,
                              radius: 11,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    "Tampilkan Barcode di Stiker Harga",
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13.5,
                                      color: AppColors.textDark,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    _showBarcodeOnSticker
                                        ? "Cetak Nama Barang, Harga, dan Barcode"
                                        : "Cukup Nama Barang dan Harga saja (tanpa barcode)",
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: AppColors.textGrey,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Switch(
                              value: _showBarcodeOnSticker,
                              activeThumbColor: AppColors.menuBlueIcon,
                              onChanged: _toggleShowBarcodeOnSticker,
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        const Divider(height: 1),
                        const SizedBox(height: 14),
                        Text(
                          "Ketebalan Tulisan Cetak",
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13.5,
                            color: AppColors.textDark,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          "Membuat teks label & nota tercetak lebih hitam dan jelas di kertas thermal.",
                          style: TextStyle(
                            fontSize: 11.5,
                            color: AppColors.textGrey,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: ChoiceChip(
                                selectedColor: AppColors.menuBlueBg,
                                checkmarkColor: AppColors.primaryNavy,
                                label: const Center(child: Text("Normal")),
                                selected:
                                    _printBoldness == ThermalPrintBoldness.normal,
                                onSelected: (s) {
                                  if (s) {
                                    _updatePrintBoldness(
                                      ThermalPrintBoldness.normal,
                                    );
                                  }
                                },
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: ChoiceChip(
                                selectedColor: AppColors.menuBlueBg,
                                checkmarkColor: AppColors.primaryNavy,
                                label: const Center(child: Text("Tebal")),
                                selected:
                                    _printBoldness == ThermalPrintBoldness.bold,
                                onSelected: (s) {
                                  if (s) {
                                    _updatePrintBoldness(
                                      ThermalPrintBoldness.bold,
                                    );
                                  }
                                },
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: ChoiceChip(
                                selectedColor: AppColors.menuBlueBg,
                                checkmarkColor: AppColors.primaryNavy,
                                label: const Center(child: Text("Ekstra Tebal")),
                                selected: _printBoldness ==
                                    ThermalPrintBoldness.extraBold,
                                onSelected: (s) {
                                  if (s) {
                                    _updatePrintBoldness(
                                      ThermalPrintBoldness.extraBold,
                                    );
                                  }
                                },
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  if (SessionManager().isOwner) ...[
                    const SizedBox(height: 30),
                    const Text(
                      "Keamanan & Akses Tim",
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                        color: AppColors.primaryNavy,
                      ),
                    ),
                    const SizedBox(height: 10),

                    _buildMenuCard(
                      title: "Ganti PIN Pemilik",
                      subtitle: "Akses menu penting hanya dengan PIN",
                      icon: Icons.lock,
                      iconColor: AppColors.menuAmberIcon,
                      bgColor: AppColors.menuAmberBg,
                      onTap: _showChangePinDialog,
                    ),

                    const SizedBox(height: 10),
                    _buildMenuCard(
                      title: "Kelola Karyawan",
                      subtitle: "Buat akun login karyawan (Email & Password) & atur akses",
                      icon: Icons.people_alt,
                      iconColor: AppColors.menuIndigoIcon,
                      bgColor: AppColors.menuIndigoBg,
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const EmployeeManagementScreen(),
                          ),
                        );
                      },
                    ),

                    if (Platform.isAndroid || Platform.isIOS) ...[
                      const SizedBox(height: 10),
                      Container(
                        decoration: AppColors.liquidGlassCard(radius: 18),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                GlassIconBadge(
                                  icon: _notifyEmployeeTx
                                      ? Icons.notifications_active_rounded
                                      : Icons.notifications_off_outlined,
                                  iconColor: _notifyEmployeeTx
                                      ? AppColors.menuTealIcon
                                      : AppColors.textGrey,
                                  bgColor: _notifyEmployeeTx
                                      ? AppColors.menuTealBg
                                      : AppColors.surfaceGrey,
                                  size: 44,
                                  iconSize: 22,
                                  radius: 12,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        "Notifikasi Transaksi Karyawan",
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 14.5,
                                          color: AppColors.textDark,
                                        ),
                                      ),
                                      SizedBox(height: 2),
                                      Text(
                                        "Khusus Pemilik (Android & iOS) • Berbunyi otomatis saat kasir transaksi",
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          color: AppColors.textGrey,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Switch(
                                  value: _notifyEmployeeTx,
                                  activeThumbColor: AppColors.menuTealIcon,
                                  onChanged: _toggleEmployeeTxNotification,
                                ),
                              ],
                            ),
                            if (_notifyEmployeeTx) ...[
                              if (Platform.isAndroid) ...[
                                const SizedBox(height: 10),
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(11),
                                  decoration: BoxDecoration(
                                    color: _batteryOptIgnored
                                        ? AppColors.menuTealBg
                                        : AppColors.menuAmberBg,
                                    borderRadius: BorderRadius.circular(13),
                                    border: Border.all(
                                      color: _batteryOptIgnored
                                          ? AppColors.menuEmeraldBorder
                                          : AppColors.menuVioletBorder,
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        _batteryOptIgnored
                                            ? Icons.verified_rounded
                                            : Icons.battery_alert_rounded,
                                        size: 19,
                                        color: _batteryOptIgnored
                                            ? AppColors.menuTealIcon
                                            : AppColors.menuAmberIcon,
                                      ),
                                      const SizedBox(width: 9),
                                      Expanded(
                                        child: Text(
                                          _batteryOptIgnored
                                              ? "Bebas Penghemat Baterai • Notif tetap masuk 24 jam saat HP terkunci atau aplikasi lama tidak dibuka."
                                              : "Penghemat baterai aktif (bisa menunda notif saat HP dikunci). Ketuk Izinkan agar aktif 24 jam.",
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w600,
                                            color: _batteryOptIgnored
                                                ? AppColors.menuTealDark
                                                : AppColors.textDark,
                                            height: 1.35,
                                          ),
                                        ),
                                      ),
                                      if (!_batteryOptIgnored) ...[
                                        const SizedBox(width: 8),
                                        ElevatedButton(
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor:
                                                AppColors.menuAmberIcon,
                                            foregroundColor: Colors.white,
                                            elevation: 0,
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 7,
                                            ),
                                            minimumSize: Size.zero,
                                            tapTargetSize: MaterialTapTargetSize
                                                .shrinkWrap,
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(10),
                                            ),
                                          ),
                                          onPressed: () async {
                                            await OwnerRealtimeNotifier
                                                .requestIgnoreBatteryOptimization();
                                          },
                                          child: const Text(
                                            "Izinkan",
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ],
                              const SizedBox(height: 8),
                              Wrap(
                                alignment: WrapAlignment.end,
                                spacing: 6,
                                runSpacing: 4,
                                children: [
                                  TextButton.icon(
                                    onPressed: () async {
                                      await OwnerRealtimeNotifier
                                          .openNotificationSettings();
                                    },
                                    icon: const Icon(
                                      Icons.volume_up_rounded,
                                      size: 15,
                                      color: AppColors.menuAmberIcon,
                                    ),
                                    label: const Text(
                                      "Atur Suara & Layar Kunci",
                                      style: TextStyle(
                                        color: AppColors.menuAmberIcon,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                  TextButton.icon(
                                    onPressed: () async {
                                      final ok = await OwnerRealtimeNotifier()
                                          .sendTestNotification();
                                      if (!mounted) return;
                                      AppNotification.show(
                                        context,
                                        message: ok
                                            ? "Notifikasi percobaan dikirim dengan suara & getar!"
                                            : "Pastikan izin notifikasi aplikasi sudah diizinkan di pengaturan HP.",
                                        type: ok
                                            ? AppNotificationType.success
                                            : AppNotificationType.warning,
                                      );
                                    },
                                    icon: const Icon(
                                      Icons.send_rounded,
                                      size: 15,
                                      color: AppColors.primaryNavy,
                                    ),
                                    label: const Text(
                                      "Tes Notifikasi",
                                      style: TextStyle(
                                        color: AppColors.primaryNavy,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ],

                  const SizedBox(height: 30),
                  const Text(
                    "Manajemen Database (Online)",
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                      color: AppColors.primaryNavy,
                    ),
                  ),
                  const SizedBox(height: 10),

                  _buildMenuCard(
                    title: "Backup Data",
                    subtitle: "Data otomatis aman di Cloud",
                    icon: Icons.cloud_done,
                    iconColor: AppColors.menuTealIcon,
                    bgColor: AppColors.menuTealBg,
                    onTap: () => _showOnlineInfoDialog(
                      "Backup Otomatis",
                      "Aplikasi ini beroperasi secara Online. Semua data toko, produk, dan transaksi otomatis dicadangkan (backup) di server awan Google.\n\nAnda tidak perlu melakukan backup manual lagi.",
                    ),
                  ),

                  const SizedBox(height: 10),
                  _buildMenuCard(
                    title: "Sinkronisasi Ulang Cloud",
                    subtitle: "Segarkan sesi login & tarik data terbaru dari server",
                    icon: Icons.sync_rounded,
                    iconColor: AppColors.menuBlueIcon,
                    bgColor: AppColors.menuBlueBg,
                    onTap: _resyncCloudSession,
                  ),

                  if (SessionManager().isOwner) ...[
                    const SizedBox(height: 10),
                    _buildMenuCard(
                      title: "Reset Data",
                      subtitle: "Kembalikan semua data ke 0",
                      icon: Icons.delete_forever,
                      iconColor: AppColors.statusRed,
                      bgColor: AppColors.statusRed.withOpacity(0.1),
                      isDestructive: true,
                      onTap: _showFactoryResetDialog,
                    ),
                  ],

                  const SizedBox(height: 28),

                  // MODE TAMPILAN (OTOMATIS SISTEM / TERANG / GELAP)
                  ValueListenableBuilder<ThemeMode>(
                    valueListenable: ThemeController().modeNotifier,
                    builder: (context, currentMode, _) {
                      Widget buildPill(
                        ThemeMode mode,
                        String label,
                        IconData icon,
                      ) {
                        final bool active = currentMode == mode;
                        return Expanded(
                          child: InkWell(
                            onTap: () => ThemeController().setThemeMode(mode),
                            borderRadius: BorderRadius.circular(12),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 180),
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              decoration: BoxDecoration(
                                color: active
                                    ? AppColors.menuBlueIcon
                                    : AppColors.surfaceGrey,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    icon,
                                    size: 18,
                                    color: active
                                        ? Colors.white
                                        : AppColors.textGrey,
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    label,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w800,
                                      color: active
                                          ? Colors.white
                                          : AppColors.textGrey,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      }

                      return Container(
                        padding: const EdgeInsets.all(15),
                        decoration: AppColors.liquidGlassCard(radius: 18),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                GlassIconBadge(
                                  icon: ThemeController.iconFor(currentMode),
                                  iconColor: AppColors.menuBlueIcon,
                                  bgColor: AppColors.menuBlueBg,
                                  size: 38,
                                  iconSize: 19,
                                  radius: 11,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        "Mode Tampilan",
                                        style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 14.5,
                                          color: AppColors.textDark,
                                        ),
                                      ),
                                      Text(
                                        "Otomatis mengikuti tema HP atau atur manual",
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          color: AppColors.textGrey,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                buildPill(
                                  ThemeMode.system,
                                  "Sistem",
                                  Icons.brightness_auto_rounded,
                                ),
                                const SizedBox(width: 8),
                                buildPill(
                                  ThemeMode.light,
                                  "Terang",
                                  Icons.light_mode_rounded,
                                ),
                                const SizedBox(width: 8),
                                buildPill(
                                  ThemeMode.dark,
                                  "Gelap",
                                  Icons.dark_mode_rounded,
                                ),
                              ],
                            ),
                          ],
                        ),
                      );
                    },
                  ),

                  const SizedBox(height: 20),

                  // TOMBOL LOGOUT AKUN (MENGGANTIKAN TOMBOL KELUAR APLIKASI)
                  SizedBox(
                    width: double.infinity,
                    height: 55,
                    child: OutlinedButton.icon(
                      icon: const Icon(
                        Icons.logout_rounded,
                        color: AppColors.statusRed,
                      ),
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(
                          color: AppColors.statusRed,
                          width: 2,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(15),
                        ),
                      ),
                      onPressed: _logout,
                      label: const Text(
                        "LOGOUT AKUN",
                        style: TextStyle(
                          color: AppColors.statusRed,
                          fontWeight: FontWeight.bold,
                          fontSize: 15.5,
                        ),
                      ),
                    ),
                  ),

                  const SizedBox(height: 40),
                ],
              ),
            ),
        ),
      ),
    );
  }

  Widget _buildTextField(
    String label,
    IconData icon,
    TextEditingController controller, {
    bool isPhone = false,
  }) {
    return TextField(
      controller: controller,
      keyboardType: isPhone ? TextInputType.phone : TextInputType.text,
      decoration: InputDecoration(
        labelText: label,
        labelStyle: TextStyle(color: AppColors.textGrey, fontSize: 13),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: AppColors.borderLight),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: AppColors.borderLight),
        ),
        focusedBorder: const OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(14)),
          borderSide: BorderSide(color: AppColors.primaryNavy, width: 2),
        ),
        prefixIcon: Icon(icon, color: AppColors.textGrey),
        filled: true,
        fillColor: AppColors.isDark
            ? AppColors.surfaceGrey
            : Colors.white.withValues(alpha: 0.85),
      ),
    );
  }

  Widget _buildMenuCard({
    required String title,
    required String subtitle,
    required IconData icon,
    required Color iconColor,
    required Color bgColor,
    required VoidCallback onTap,
    bool isDestructive = false,
  }) {
    return Container(
      decoration: AppColors.liquidGlassCard(
        radius: 18,
        borderColor: isDestructive
            ? AppColors.statusRed.withValues(alpha: 0.35)
            : null,
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        leading: GlassIconBadge(
          icon: icon,
          iconColor: iconColor,
          bgColor: bgColor,
          size: 44,
          iconSize: 22,
          radius: 12,
        ),
        title: Text(
          title,
          style: TextStyle(
            fontWeight: FontWeight.bold,
            color: isDestructive ? AppColors.statusRed : AppColors.textDark,
          ),
        ),
        subtitle: Text(
          subtitle,
          style: TextStyle(fontSize: 12, color: AppColors.textGrey),
        ),
        trailing: Icon(
          Icons.arrow_forward_ios,
          size: 14,
          color: Colors.grey.shade400,
        ),
        onTap: onTap,
      ),
    );
  }
}
