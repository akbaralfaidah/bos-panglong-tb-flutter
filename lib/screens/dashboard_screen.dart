import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'dart:io';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../data/datasources/firebase/core_firebase_datasource.dart';
import '../data/datasources/firebase/employee_firebase_datasource.dart';
import '../controllers/dashboard_controller.dart';
import '../controllers/product_controller.dart';
import '../helpers/app_notification.dart';
import '../helpers/employee_access_policy.dart';
import '../helpers/owner_realtime_notifier.dart';
import '../helpers/session_manager.dart';
import '../helpers/session_sync_guard.dart';
import '../helpers/theme_controller.dart';
import '../theme/app_colors.dart';
import '../theme/glass_widgets.dart';
import '../widgets/employee_dashboard_view.dart';
import 'auth_screen.dart';
import 'employee_lock_screen.dart';
import 'profit_history_screen.dart';
import 'product_list_screen.dart';
import 'cashier_screen.dart';
import 'settings_screen.dart';
import 'report_screen.dart';
import 'login_screen.dart';
import 'transaction_history_screen.dart';
import 'debt_history_screen.dart';
import 'operational_management_screen.dart';
import 'stock_history_screen.dart';
import 'cash_flow_screen.dart';
import 'customer_screen.dart';
import 'capital_management_screen.dart';
import 'legacy_titipan_sheet.dart';
import 'product_weight_management_screen.dart';
import '../models/product.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});
  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen>
    with WidgetsBindingObserver {
  final DashboardController _controller = DashboardController();
  final ProductController _productController = ProductController();
  final CoreFirebaseDataSource _coreDataSource = CoreFirebaseDataSource();

  int _profitBersih = 0;
  int _omsetKotor = 0;
  int _uangOperasional = 0;
  int _totalPiutang = 0;
  int _totalBeliStok = 0;
  int _titipanCount = 0;
  int _todayPaidCount = 0;
  int _todayDebtCount = 0;
  int _weightConfiguredCount = 0;
  int _totalProductCount = 0;

  String _storeName = "Bos Depot & TB";
  String? _logoPath;
  String _activeDateKey = '';
  String? _syncErrorMessage;
  bool _isRedirectingInvalidSession = false;

  StreamSubscription<DashboardStats>? _statsSub;
  StreamSubscription<EmployeeShiftStats>? _employeeStatsSub;
  StreamSubscription<OwnerTransactionAlert>? _ownerAlertSub;
  StreamSubscription<List<Product>>? _weightProductsSub;
  StreamSubscription<User?>? _authStateSub;

  bool get _isOwner => SessionManager().isOwner;

  String get _firstName {
    String fullName = SessionManager().userName ?? "Karyawan";
    return fullName.split(' ')[0];
  }

  @override
  void initState() {
    super.initState();
    _checkSessionTimeout();
    WidgetsBinding.instance.addObserver(this);
    _authStateSub = FirebaseAuth.instance.authStateChanges().listen((user) {
      if (!mounted || _isRedirectingInvalidSession) return;
      final status = SessionSyncGuard.validateCurrentSession(
        firebaseUser: user,
      );
      if (status != SessionSyncStatus.valid &&
          status != SessionSyncStatus.notLoggedIn) {
        _handleInvalidSession(status);
      }
    });
    initializeDateFormatting('id_ID', null).then((_) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _startRealtimeSync();
          _loadStoreIdentity();
        }
      });
    });
  }

  Future<void> _handleInvalidSession(SessionSyncStatus status) async {
    if (_isRedirectingInvalidSession) return;
    _isRedirectingInvalidSession = true;
    await _statsSub?.cancel();
    await _employeeStatsSub?.cancel();
    await _ownerAlertSub?.cancel();
    await _weightProductsSub?.cancel();
    await SessionSyncGuard.performFullAccountLogout();
    if (!mounted) return;
    AppNotification.show(
      context,
      message: SessionSyncGuard.describeIssue(status),
      type: AppNotificationType.warning,
      duration: const Duration(seconds: 5),
    );
    Navigator.pushAndRemoveUntil(
      context,
      GlassPageRoute(builder: (_) => const AuthScreen()),
      (route) => false,
    );
  }

  void _handleRealtimeStreamError(Object error) {
    debugPrint('Realtime Dashboard sync error: $error');
    final String? friendly = SessionSyncGuard.userFacingSyncErrorMessage(error);
    if (friendly != null && mounted && _syncErrorMessage != friendly) {
      setState(() => _syncErrorMessage = friendly);
    }
  }

  Future<void> _retryCloudSync() async {
    final status = SessionSyncGuard.validateCurrentSession();
    if (status != SessionSyncStatus.valid) {
      await _handleInvalidSession(status);
      return;
    }
    await SessionSyncGuard.refreshAuthTokenBestEffort(forceRefresh: true);
    if (!mounted) return;
    setState(() => _syncErrorMessage = null);
    await _startRealtimeSync(forceRebind: true);
    await _loadStoreIdentity();
    await _refreshStats();
  }

  Future<void> _startRealtimeSync({bool forceRebind = false}) async {
    final SessionSyncStatus syncStatus =
        SessionSyncGuard.validateCurrentSession();
    if (syncStatus != SessionSyncStatus.valid) {
      await _handleInvalidSession(syncStatus);
      return;
    }

    final String todayKey = DateFormat('yyyy-MM-dd').format(DateTime.now());
    if (!forceRebind &&
        _activeDateKey == todayKey &&
        (_statsSub != null || _employeeStatsSub != null)) {
      return;
    }

    await _statsSub?.cancel();
    await _employeeStatsSub?.cancel();
    await _ownerAlertSub?.cancel();
    await _weightProductsSub?.cancel();
    _statsSub = null;
    _employeeStatsSub = null;
    _ownerAlertSub = null;
    _weightProductsSub = null;
    _activeDateKey = todayKey;

    if (_isOwner) {
      // Mulai notifikasi otomatis khusus Pemilik Toko (Android & iOS)
      OwnerRealtimeNotifier().startListeningIfEligible();
      _ownerAlertSub = OwnerRealtimeNotifier().onAlert.listen((alert) {
        if (!mounted) return;
        AppNotification.show(
          context,
          message: '${alert.title}\n${alert.body}',
          type: AppNotificationType.success,
        );
      });

      _weightProductsSub = _productController.watchAllProducts().listen(
        (products) {
          if (!mounted) return;
          setState(() {
            _totalProductCount = products.length;
            _weightConfiguredCount =
                products.where((p) => p.hasAnyWeight).length;
            if (_syncErrorMessage != null) _syncErrorMessage = null;
          });
        },
        onError: _handleRealtimeStreamError,
      );

      _statsSub = _controller.watchTodayStats(dateOverride: todayKey).listen(
        (stats) {
          if (!mounted) return;
          setState(() {
            _omsetKotor = stats.omsetKotor;
            _profitBersih = stats.profitBersih;
            _uangOperasional = stats.uangOperasional;
            _totalPiutang = stats.totalPiutang;
            _totalBeliStok = stats.totalBeliStok;
            _titipanCount = stats.titipanCount;
            if (_syncErrorMessage != null) _syncErrorMessage = null;
          });
        },
        onError: _handleRealtimeStreamError,
      );
    } else {
      // Pastikan pegawai TIDAK pernah menerima notifikasi khusus Pemilik
      OwnerRealtimeNotifier().stopListening();
      _employeeStatsSub = _controller
          .watchEmployeeShiftStats(dateOverride: todayKey)
          .listen(
            (shift) {
              if (!mounted) return;
              setState(() {
                _todayPaidCount = shift.todayPaidCount;
                _todayDebtCount = shift.todayDebtCount;
                _titipanCount = shift.activeTitipanCount;
                if (_syncErrorMessage != null) _syncErrorMessage = null;
              });
            },
            onError: _handleRealtimeStreamError,
          );
    }
  }

  // SESSION TIMEOUT PER HARI & VALIDASI SINKRONISASI AKUN CLOUD
  Future<void> _checkSessionTimeout() async {
    final SessionSyncStatus syncStatus =
        SessionSyncGuard.validateCurrentSession();
    if (syncStatus != SessionSyncStatus.valid) {
      await _handleInvalidSession(syncStatus);
      return;
    }

    final prefs = await SharedPreferences.getInstance();

    if (SessionManager().isStandaloneEmployee) {
      try {
        final link = await EmployeeFirebaseDataSource()
            .getEmployeeAccountByAuthUid(
          SessionManager().employeeAuthUid!,
          forceServer: true,
        );
        if (link == null || !link.isActive) {
          await SessionSyncGuard.performFullAccountLogout();
          if (mounted) {
            AppNotification.show(
              context,
              message:
                  "Akses akun karyawan ini telah dinonaktifkan oleh Pemilik Toko.",
              type: AppNotificationType.error,
            );
            Navigator.pushAndRemoveUntil(
              context,
              GlassPageRoute(builder: (context) => const AuthScreen()),
              (route) => false,
            );
          }
          return;
        }
      } catch (_) {
        // Offline: tetap izinkan kasir bekerja dari cache
      }
      return;
    }

    if (SessionManager().isOwner) {
      int? loginTime = prefs.getInt('boss_session_timestamp');

      if (loginTime != null) {
        DateTime loginDate = DateTime.fromMillisecondsSinceEpoch(loginTime);
        DateTime now = DateTime.now();

        bool isDifferentDay = now.year != loginDate.year ||
            now.month != loginDate.month ||
            now.day != loginDate.day;

        if (isDifferentDay) {
          await SessionManager().logout();
          await prefs.remove('boss_session_timestamp');

          if (mounted) {
            Navigator.pushReplacement(
              context,
              GlassPageRoute(builder: (context) => const LoginScreen()),
            );
          }
        }
      }
    }
  }

  @override
  void dispose() {
    _statsSub?.cancel();
    _employeeStatsSub?.cancel();
    _ownerAlertSub?.cancel();
    _weightProductsSub?.cancel();
    _authStateSub?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkSessionTimeout();
      if (mounted) {
        final String todayKey = DateFormat('yyyy-MM-dd').format(DateTime.now());
        if (todayKey != _activeDateKey) {
          _startRealtimeSync(forceRebind: true);
        }
        if (_isOwner) {
          OwnerRealtimeNotifier().startListeningIfEligible();
        }
      }
    }
  }

  void _logout() {
    final bool isStandaloneEmp = SessionManager().isStandaloneEmployee;

    if (isStandaloneEmp) {
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: AppColors.pureWhite,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Text(
            "Kunci Layar atau Ganti Akun?",
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: AppColors.primaryNavy,
              fontSize: 17,
            ),
          ),
          content: Text(
            "Pilih Kunci Layar agar nanti cukup masuk lagi pakai Sidik Jari / Kunci Layar HP tanpa ketik ulang email & password.",
            style: TextStyle(color: AppColors.textGrey, fontSize: 13),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(
                "Batal",
                style: TextStyle(color: AppColors.textGrey),
              ),
            ),
            TextButton(
              onPressed: () async {
                await SessionSyncGuard.performFullAccountLogout();
                if (!ctx.mounted) return;
                Navigator.pop(ctx);
                if (!mounted) return;
                Navigator.pushAndRemoveUntil(
                  context,
                  GlassPageRoute(builder: (_) => const AuthScreen()),
                  (route) => false,
                );
              },
              child: const Text(
                "Ganti Akun",
                style: TextStyle(
                  color: AppColors.menuRoseIcon,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.menuTealIcon,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onPressed: () async {
                await SessionManager().lockEmployeeSession();
                if (!ctx.mounted) return;
                Navigator.pop(ctx);
                if (!mounted) return;
                Navigator.pushAndRemoveUntil(
                  context,
                  GlassPageRoute(
                    builder: (_) =>
                        const EmployeeLockScreen(autoPromptBiometric: false),
                  ),
                  (route) => false,
                );
              },
              icon: const Icon(
                LucideIcons.lock,
                color: Colors.white,
                size: 16,
              ),
              label: const Text(
                "Kunci Layar",
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
      );
      return;
    }

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.cardSurface,
        title: Row(
          children: [
            const Icon(LucideIcons.logOut, color: AppColors.menuRoseIcon, size: 22),
            const SizedBox(width: 10),
            Text(
              "Logout Akun?",
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: AppColors.textDark,
              ),
            ),
          ],
        ),
        content: Text(
          "Anda akan keluar dari akun saat ini dan diarahkan ke halaman masuk akun.",
          style: TextStyle(color: AppColors.textGrey, fontSize: 13.5),
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              "Batal",
              style: TextStyle(color: AppColors.textGrey),
            ),
          ),
          TextButton(
            onPressed: () async {
              await OwnerRealtimeNotifier().stopListening(
                clearNotifications: true,
              );
              await SessionManager().logout();
              if (!ctx.mounted) return;
              Navigator.pop(ctx);
              if (!mounted) return;
              Navigator.pushAndRemoveUntil(
                context,
                GlassPageRoute(builder: (context) => const LoginScreen()),
                (route) => false,
              );
            },
            child: const Text(
              "Ganti Peran",
              style: TextStyle(
                color: AppColors.menuBlueIcon,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.menuRoseIcon,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onPressed: () async {
              await SessionSyncGuard.performFullAccountLogout(
                clearNotifications: true,
              );
              if (!ctx.mounted) return;
              Navigator.pop(ctx);
              if (!mounted) return;
              Navigator.pushAndRemoveUntil(
                context,
                GlassPageRoute(builder: (context) => const AuthScreen()),
                (route) => false,
              );
            },
            child: const Text(
              "Logout Akun",
              style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }

  void _nav(Widget page) async {
    await Navigator.push(context, GlassPageRoute(builder: (_) => page));
    _refreshStats();
    _loadStoreIdentity();
  }

  String _formatCompactRp(int value) {
    final bool isNeg = value < 0;
    final int absVal = value.abs();
    String body;
    if (absVal >= 1000000000) {
      final double b = absVal / 1000000000;
      body =
          "${b >= 10 ? b.toStringAsFixed(1) : b.toStringAsFixed(2).replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '')}M";
    } else if (absVal >= 1000000) {
      final double m = absVal / 1000000;
      body =
          "${m >= 10 ? m.toStringAsFixed(1) : m.toStringAsFixed(2).replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '')}jt";
    } else if (absVal >= 1000) {
      final double k = absVal / 1000;
      body =
          "${k >= 100 ? k.round() : k.toStringAsFixed(k % 1 == 0 ? 0 : 1)}rb";
    } else {
      body = absVal.toString();
    }
    return "${isNeg ? '-' : ''}Rp $body".replaceAll('.', ',');
  }

  Future<void> _loadStoreIdentity() async {
    String? name = await _coreDataSource.getSetting('store_name');
    String? logo = await _coreDataSource.getSetting('store_logo');
    if (mounted) {
      setState(() {
        if (name != null && name.isNotEmpty) _storeName = name;
        _logoPath = logo;
      });
    }
  }

  Future<void> _refreshStats() async {
    if (!_isOwner) {
      final shift = await _controller.getEmployeeShiftStats();
      if (mounted) {
        setState(() {
          _todayPaidCount = shift.todayPaidCount;
          _todayDebtCount = shift.todayDebtCount;
          _titipanCount = shift.activeTitipanCount;
        });
      }
      return;
    }
    final stats = await _controller.getTodayStats();
    if (!mounted) return;
    setState(() {
      _omsetKotor = stats.omsetKotor;
      _profitBersih = stats.profitBersih;
      _uangOperasional = stats.uangOperasional;
      _totalPiutang = stats.totalPiutang;
      _totalBeliStok = stats.totalBeliStok;
      _titipanCount = stats.titipanCount;
    });
  }

  String _formatTodayIndoDate() {
    try {
      return DateFormat('EEEE, d MMM yyyy', 'id_ID').format(DateTime.now());
    } catch (_) {
      return DateFormat('d MMM yyyy').format(DateTime.now());
    }
  }

  Future<void> _quickLockOrSwitchShift() async {
    if (SessionManager().isStandaloneEmployee) {
      await SessionManager().lockEmployeeSession();
      if (!mounted) return;
      Navigator.pushAndRemoveUntil(
        context,
        GlassPageRoute(
          builder: (_) => const EmployeeLockScreen(autoPromptBiometric: false),
        ),
        (route) => false,
      );
      return;
    }
    _logout();
  }

  Widget _buildThemeModeButton() {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: ThemeController().modeNotifier,
      builder: (context, currentMode, _) {
        final IconData modeIcon = ThemeController.iconFor(currentMode);
        return PopupMenuButton<ThemeMode>(
          tooltip: "Tema: ${ThemeController.labelFor(currentMode)}",
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(color: AppColors.borderLight, width: 1.1),
          ),
          color: AppColors.cardSurface,
          offset: const Offset(0, 44),
          onSelected: (selected) async {
            await ThemeController().setThemeMode(selected);
            if (!context.mounted) return;
            AppNotification.show(
              context,
              message: "Tema diubah ke ${ThemeController.labelFor(selected)}",
              type: AppNotificationType.info,
            );
          },
          itemBuilder: (_) => [
            _buildThemePopupItem(
              mode: ThemeMode.system,
              currentMode: currentMode,
              label: "Ikuti Sistem HP",
              icon: LucideIcons.monitorSmartphone,
            ),
            _buildThemePopupItem(
              mode: ThemeMode.light,
              currentMode: currentMode,
              label: "Mode Terang",
              icon: LucideIcons.sun,
            ),
            _buildThemePopupItem(
              mode: ThemeMode.dark,
              currentMode: currentMode,
              label: "Mode Gelap",
              icon: LucideIcons.moon,
            ),
          ],
          child: Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: AppColors.menuBlueBg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.menuBlueBorder, width: 1.0),
            ),
            child: Icon(
              modeIcon,
              color: AppColors.menuBlueIcon,
              size: 18,
            ),
          ),
        );
      },
    );
  }

  PopupMenuItem<ThemeMode> _buildThemePopupItem({
    required ThemeMode mode,
    required ThemeMode currentMode,
    required String label,
    required IconData icon,
  }) {
    final bool selected = mode == currentMode;
    return PopupMenuItem<ThemeMode>(
      value: mode,
      child: Row(
        children: [
          Icon(
            icon,
            size: 17,
            color: selected ? AppColors.menuBlueIcon : AppColors.textGrey,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                color: selected ? AppColors.primaryInk : AppColors.textDark,
              ),
            ),
          ),
          if (selected)
            const Icon(
              LucideIcons.check,
              size: 16,
              color: AppColors.menuBlueIcon,
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool isTablet = ResponsiveLayout.isTablet(context);
    final bool isDark = Theme.of(context).brightness == Brightness.dark;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: AppColors.liquidBackground,
        appBar: PreferredSize(
          preferredSize: const Size.fromHeight(74),
          child: Container(
            decoration: BoxDecoration(
              color: AppColors.cardSurface,
              border: Border(
                bottom: BorderSide(color: AppColors.borderLight, width: 1.0),
              ),
            ),
            child: SafeArea(
              bottom: false,
              child: ResponsiveLayout.constrained(
                context: context,
                maxWidth: 1080,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      if (_logoPath != null && File(_logoPath!).existsSync())
                        Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            color: AppColors.cardSurface,
                            borderRadius: BorderRadius.circular(13),
                            border: Border.all(
                              color: AppColors.borderLight,
                              width: 1.0,
                            ),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: Image.file(
                              File(_logoPath!),
                              fit: BoxFit.cover,
                            ),
                          ),
                        )
                      else
                        Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(13),
                            border: Border.all(
                              color: AppColors.menuBlueBorder,
                              width: 1.0,
                            ),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: Image.asset(
                              'assets/images/logo.png',
                              fit: BoxFit.cover,
                            ),
                          ),
                        ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    "Halo, $_firstName",
                                    style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 17.5,
                                      color: AppColors.textDark,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const SizedBox(width: 7),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 2.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: _isOwner
                                        ? AppColors.menuAmberBg
                                        : AppColors.menuCyanBg,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: _isOwner
                                          ? AppColors.menuVioletBorder
                                          : AppColors.menuCyanBorder,
                                    ),
                                  ),
                                  child: Text(
                                    _isOwner ? "Pemilik" : "Kasir",
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      color: _isOwner
                                          ? AppColors.menuAmberIcon
                                          : AppColors.menuCyanIcon,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Row(
                              children: [
                                Container(
                                  width: 7,
                                  height: 7,
                                  decoration: const BoxDecoration(
                                    color: AppColors.statusGreen,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    "$_storeName • Live",
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: AppColors.textGrey,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      _buildThemeModeButton(),
                      if (_isOwner) ...[
                        const SizedBox(width: 7),
                        _headerActionBtn(
                          icon: LucideIcons.settings,
                          bgColor: AppColors.menuAmberBg,
                          iconColor: AppColors.menuAmberIcon,
                          borderColor: AppColors.menuVioletBorder,
                          tooltip: "Pengaturan Toko",
                          onTap: () => _nav(const SettingsScreen()),
                        ),
                      ],
                      const SizedBox(width: 7),
                      _headerActionBtn(
                        icon: LucideIcons.logOut,
                        bgColor: AppColors.menuRoseBg,
                        iconColor: AppColors.menuRoseIcon,
                        borderColor: AppColors.menuRoseBorder,
                        tooltip: "Logout Akun",
                        onTap: _logout,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        body: LiquidAmbientBackground(
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 36),
            child: ResponsiveLayout.constrained(
              context: context,
              maxWidth: 1080,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_syncErrorMessage != null) ...[
                    _buildSyncErrorBanner(_syncErrorMessage!),
                    const SizedBox(height: 14),
                  ],
                  if (!_isOwner)
                    EmployeeDashboardView(
                      firstName: _firstName,
                      storeName: _storeName,
                      formattedDate: _formatTodayIndoDate(),
                      todayPaidCount: _todayPaidCount,
                      todayDebtCount: _todayDebtCount,
                      activeTitipanCount: _titipanCount,
                      isStandaloneEmployee:
                          SessionManager().isStandaloneEmployee,
                      onOpenCashier: () => _nav(const CashierScreen()),
                      onOpenTodayPaid: () => _nav(
                        const TransactionHistoryScreen(initialTabIndex: 0),
                      ),
                      onOpenTodayDebt: () => _nav(
                        const TransactionHistoryScreen(initialTabIndex: 1),
                      ),
                      onOpenTitipan: () => _nav(
                        const TransactionHistoryScreen(initialTabIndex: 2),
                      ),
                      onLockOrSwitchShift: _quickLockOrSwitchShift,
                    )
                  else ...[
                    // 1. KARTU RINGKASAN PROFIT UTAMA (HANGAT, BERWARNA, BERANIMASI)
                    LiquidEntrance(
                      delayMs: 50,
                      durationMs: 480,
                      offsetY: 26,
                      child: _buildOwnerHeroCard(),
                    ),

                    const SizedBox(height: 22),

                    // 2. RINGKASAN BISNIS — 4 KARTU PASTEL MULTI-WARNA
                    LiquidEntrance(
                      delayMs: 110,
                      durationMs: 420,
                      offsetY: 18,
                      child: _sectionHeader(
                        title: "Ringkasan Bisnis",
                        pillLabel: "Hari ini",
                        pillBg: AppColors.menuBlueBg,
                        pillTextColor: AppColors.menuBlueIcon,
                      ),
                    ),
                    const SizedBox(height: 12),
                    _buildKpiGrid(isTablet),
                    const SizedBox(height: 22),

                    // 3. MENU UTAMA — KASIR (BIRU) & GUDANG (HIJAU EMERALD)
                    LiquidEntrance(
                      delayMs: 320,
                      durationMs: 440,
                      offsetY: 24,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _sectionHeader(
                            title: "Menu Utama",
                            pillLabel: "Akses cepat",
                            pillBg: AppColors.menuTealBg,
                            pillTextColor: AppColors.menuTealIcon,
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: _wondrMenuBtnWide(
                                  "Kasir",
                                  "Transaksi & Cetak Struk",
                                  LucideIcons.calculator,
                                  const Color(0xFF2563EB),
                                  const Color(0xFF3B82F6),
                                  "Buka Kasir",
                                  () => _nav(const CashierScreen()),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: _wondrMenuBtnWide(
                                      "Gudang",
                                      "Stok, Modal & Harga",
                                      LucideIcons.package,
                                      const Color(0xFF059669),
                                      const Color(0xFF10B981),
                                      "Kelola Stok",
                                      () => _nav(const ProductListScreen()),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),

                        const SizedBox(height: 20),

                        // 4. KELOLA & LAPORAN — DOCK MULTI-WARNA HARIAN
                        LiquidEntrance(
                          delayMs: 400,
                          durationMs: 460,
                          offsetY: 24,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _sectionHeader(
                                title: "Kelola & Laporan",
                                pillLabel: "Manajemen",
                                pillBg: AppColors.menuAmberBg,
                                pillTextColor: AppColors.menuAmberIcon,
                              ),
                              const SizedBox(height: 10),
                              GlassContainer(
                                borderRadius: 22,
                                padding: const EdgeInsets.symmetric(
                                  vertical: 16,
                                  horizontal: 8,
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(
                                      child: _wondrMenuBtn(
                                        "Laporan",
                                        LucideIcons.chartColumn,
                                        AppColors.menuBlueBg,
                                        AppColors.menuBlueIcon,
                                        () => _nav(const ReportScreen()),
                                      ),
                                    ),
                                    Expanded(
                                      child: _wondrMenuBtn(
                                        "Riwayat",
                                        LucideIcons.history,
                                        AppColors.menuAmberBg,
                                        AppColors.menuAmberIcon,
                                        () => _nav(const CashFlowScreen()),
                                      ),
                                    ),
                                    Expanded(
                                      child: _wondrMenuBtn(
                                        "Pelanggan",
                                        LucideIcons.users,
                                        AppColors.menuCyanBg,
                                        AppColors.menuCyanIcon,
                                        () => _nav(const CustomerScreen()),
                                      ),
                                    ),
                                    Expanded(
                                      child: _wondrMenuBtn(
                                        "Modal",
                                        LucideIcons.piggyBank,
                                        AppColors.menuRoseBg,
                                        AppColors.menuRoseIcon,
                                        () => _nav(
                                          const CapitalManagementScreen(),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),

                        const SizedBox(height: 18),

                        // 4B. BERAT BARANG (KARTU TERSENDIRI KHUSUS PEMILIK)
                        if (EmployeeAccessPolicy.canAccessWarehouse(
                          isOwner: _isOwner,
                        )) ...[
                          LiquidEntrance(
                            delayMs: 435,
                            durationMs: 460,
                            offsetY: 24,
                            child: _buildWeightMasterCard(),
                          ),
                          const SizedBox(height: 18),
                        ],

                        // 5. BARANG TITIPAN (TETAP PALING BAWAH, PASTEL UNGU HANGAT)
                        LiquidEntrance(
                          delayMs: 470,
                          durationMs: 460,
                          offsetY: 24,
                          child: Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [
                                  AppColors.menuVioletTint,
                                  AppColors.cardSurface,
                                ],
                              ),
                              borderRadius: BorderRadius.circular(22),
                              border: Border.all(
                                color: AppColors.menuVioletBorder,
                                width: 1.2,
                              ),
                              boxShadow: const [
                                BoxShadow(
                                  color: Color(0x0C7C3AED),
                                  blurRadius: 14,
                                  offset: Offset(0, 4),
                                ),
                              ],
                            ),
                            child: Column(
                              children: [
                                InkWell(
                                  onTap: () => _nav(
                                    const TransactionHistoryScreen(
                                      initialTabIndex: 2,
                                    ),
                                  ),
                                  borderRadius: BorderRadius.circular(12),
                                  child: Row(
                                    children: [
                                      GlassIconBadge(
                                        icon: LucideIcons.warehouse,
                                        iconColor: AppColors.menuAmberIcon,
                                        bgColor: AppColors.menuAmberBg,
                                        isSolid: _titipanCount > 0,
                                        size: 44,
                                        iconSize: 21,
                                        radius: 13,
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              "Barang Titipan",
                                              style: TextStyle(
                                                fontWeight: FontWeight.w800,
                                                fontSize: 14.5,
                                                color: AppColors.textDark,
                                              ),
                                            ),
                                            SizedBox(height: 2),
                                            Text(
                                              "Kontrol pesanan yang masih disimpan di gudang",
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                color: AppColors.textGrey,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 11,
                                          vertical: 5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: _titipanCount > 0
                                              ? AppColors.menuAmberIcon
                                              : AppColors.menuAmberBg,
                                          borderRadius:
                                              BorderRadius.circular(12),
                                        ),
                                        child: Text(
                                          "$_titipanCount Nota",
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w800,
                                            color: _titipanCount > 0
                                                ? Colors.white
                                                : AppColors.menuAmberIcon,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 14),
                                Row(
                                  children: [
                                    Expanded(
                                      child: OutlinedButton.icon(
                                        onPressed: () => _nav(
                                          const TransactionHistoryScreen(
                                            initialTabIndex: 2,
                                          ),
                                        ),
                                        icon: const Icon(
                                          LucideIcons.clipboardList,
                                          size: 16,
                                          color: AppColors.menuAmberIcon,
                                        ),
                                        label: const FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Text(
                                            "Lihat Daftar Titipan",
                                            maxLines: 1,
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                              color: AppColors.menuAmberIcon,
                                            ),
                                          ),
                                        ),
                                        style: OutlinedButton.styleFrom(
                                          backgroundColor: Colors.white,
                                          side: BorderSide(
                                            color: AppColors.menuVioletBorder,
                                          ),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 11,
                                          ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius:
                                                BorderRadius.circular(13),
                                          ),
                                        ),
                                      ),
                                    ),
                                    if (EmployeeAccessPolicy
                                        .canInputLegacyTitipan(
                                      isOwner: _isOwner,
                                    )) ...[
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: ElevatedButton.icon(
                                          onPressed: () async {
                                            final saved =
                                                await showLegacyTitipanDialog(
                                              context,
                                            );
                                            if (saved == true) _refreshStats();
                                          },
                                          icon: const Icon(
                                            LucideIcons.circlePlus,
                                            size: 16,
                                            color: Colors.white,
                                          ),
                                          label: const FittedBox(
                                            fit: BoxFit.scaleDown,
                                            child: Text(
                                              "Input Titipan Lama",
                                              maxLines: 1,
                                              style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w700,
                                                color: Colors.white,
                                              ),
                                            ),
                                          ),
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor:
                                                AppColors.menuAmberIcon,
                                            elevation: 0,
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 11,
                                            ),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(13),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSyncErrorBanner(String message) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.menuRoseBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: AppColors.menuRoseIcon.withValues(alpha: 0.45),
          width: 1.3,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(top: 1),
                child: Icon(
                  LucideIcons.triangleAlert,
                  color: AppColors.menuRoseIcon,
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      "Sinkronisasi Cloud Terhambat",
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 13.5,
                        color: AppColors.menuRoseIcon,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      message,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.35,
                        color: AppColors.textDark,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _retryCloudSync,
                  icon: const Icon(
                    LucideIcons.refreshCw,
                    size: 14,
                    color: AppColors.primaryNavy,
                  ),
                  label: const Text(
                    "Sinkron Ulang",
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: AppColors.primaryNavy,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    backgroundColor: AppColors.cardSurface,
                    side: BorderSide(color: AppColors.borderLight),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () => _handleInvalidSession(
                    SessionSyncStatus.uidMismatch,
                  ),
                  icon: const Icon(
                    LucideIcons.logOut,
                    size: 14,
                    color: Colors.white,
                  ),
                  label: const Text(
                    "Login Ulang",
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.menuRoseIcon,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // --- HERO CARDS ---
  Widget _buildWeightMasterCard() {
    final int missingCount =
        (_totalProductCount - _weightConfiguredCount).clamp(0, _totalProductCount);
    final String badgeText = _totalProductCount > 0
        ? "$_weightConfiguredCount/$_totalProductCount Diatur"
        : "Atur Berat";

    return LiquidPressWrapper(
      onTap: () => _nav(const ProductWeightManagementScreen()),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              AppColors.menuCyanBg,
              AppColors.cardSurface,
            ],
          ),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(
            color: AppColors.menuCyanBorder,
            width: 1.2,
          ),
          boxShadow: const [
            BoxShadow(
              color: Color(0x0C0891B2),
              blurRadius: 14,
              offset: Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          children: [
            Row(
              children: [
                GlassIconBadge(
                  icon: Icons.scale_rounded,
                  iconColor: AppColors.menuCyanIcon,
                  bgColor: AppColors.menuCyanBg,
                  isSolid: true,
                  size: 44,
                  iconSize: 21,
                  radius: 13,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        "Berat Barang",
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 14.5,
                          color: AppColors.textDark,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        missingCount > 0
                            ? "Atur berat per satuan & grosir ($missingCount belum diisi)"
                            : "Atur berat per Kodi, Keping, Lembar, Pcs, Ikat & m³",
                        style: TextStyle(
                          fontSize: 11.5,
                          color: AppColors.textGrey,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.menuCyanIcon,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    badgeText,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => _nav(const ProductWeightManagementScreen()),
                icon: const Icon(
                  Icons.tune_rounded,
                  size: 16,
                  color: AppColors.menuCyanIcon,
                ),
                label: const Text(
                  "Kelola Berat Barang & Satuan Ongkir",
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.menuCyanIcon,
                  ),
                ),
                style: OutlinedButton.styleFrom(
                  backgroundColor: AppColors.cardSurface,
                  side: BorderSide(color: AppColors.menuCyanBorder),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 11,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(13),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOwnerHeroCard() {
    return LiquidShimmerSweep(
      initialDelayMs: 520,
      child: LiquidPressWrapper(
        onTap: () => _nav(const ProfitHistoryScreen()),
        child: Container(
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              stops: [0.0, 0.55, 1.0],
              colors: [
                Color(0xFF2563EB),
                Color(0xFF1D4ED8),
                Color(0xFF0D9488),
              ],
            ),
            borderRadius: BorderRadius.circular(24),
            boxShadow: const [
              BoxShadow(
                color: Color(0x2B2563EB),
                blurRadius: 20,
                offset: Offset(0, 8),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: Stack(
              children: [
                Positioned(
                  right: -28,
                  top: -28,
                  child: IgnorePointer(
                    child: Container(
                      width: 130,
                      height: 130,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white.withValues(alpha: 0.09),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: -24,
                  bottom: -36,
                  child: IgnorePointer(
                    child: Container(
                      width: 110,
                      height: 110,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white.withValues(alpha: 0.06),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 32,
                                height: 32,
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.18),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: const Icon(
                                  LucideIcons.wallet,
                                  color: Colors.white,
                                  size: 16,
                                ),
                              ),
                              const SizedBox(width: 9),
                              const Text(
                                "Profit Bersih Hari Ini",
                                style: TextStyle(
                                  color: Color(0xFFEFF6FF),
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                LivePulseDot(color: Color(0xFF6EE7B7), size: 7),
                                SizedBox(width: 6),
                                Text(
                                  "Aktif",
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: AnimatedMoneyText(
                          value: _profitBersih,
                          style: TextStyle(
                            fontSize: 32,
                            fontWeight: FontWeight.w800,
                            color: _profitBersih >= 0
                                ? Colors.white
                                : const Color(0xFFFFE4E6),
                            letterSpacing: -0.3,
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: _heroMiniPill(
                              dotColor: const Color(0xFF93C5FD),
                              label: "Omset",
                              amount: _formatCompactRp(_omsetKotor),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _heroMiniPill(
                              dotColor: const Color(0xFFFDA4AF),
                              label: "Operasional",
                              amount: _formatCompactRp(_uangOperasional),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Expanded(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  "Lihat Rincian Profit & Alokasi Modal",
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.primaryNavy,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              width: 26,
                              height: 26,
                              decoration: BoxDecoration(
                                color: AppColors.menuBlueBg,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Icon(
                                LucideIcons.arrowRight,
                                color: AppColors.secondaryNavy,
                                size: 15,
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
          ),
        ),
      ),
    );
  }

  Widget _heroMiniPill({
    required Color dotColor,
    required String label,
    required String amount,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(12),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                color: dotColor,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 6),
            Text(
              "$label: ",
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: Colors.white.withValues(alpha: 0.85),
              ),
            ),
            Text(
              amount,
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // --- HELPER WIDGETS ---
  Widget _sectionHeader({
    required String title,
    required String pillLabel,
    required Color pillBg,
    required Color pillTextColor,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          title,
          style: TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 16,
            color: AppColors.textDark,
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: pillBg,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(
            pillLabel,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: pillTextColor,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildKpiGrid(bool isTablet) {
    final List<Widget> kpiCards = [
      LiquidEntrance(
        delayMs: 130,
        durationMs: 440,
        offsetY: 22,
        child: _statCardClean(
          title: "Piutang Total",
          value: _totalPiutang,
          cardTint: AppColors.menuVioletTint,
          borderColor: AppColors.menuVioletBorder,
          iconColor: AppColors.menuAmberIcon,
          chipBg: AppColors.menuAmberBg,
          icon: LucideIcons.bookOpen,
          onTap: () => _nav(const DebtHistoryScreen()),
        ),
      ),
      LiquidEntrance(
        delayMs: 190,
        durationMs: 440,
        offsetY: 22,
        child: _statCardClean(
          title: "Omset Harian",
          value: _omsetKotor,
          cardTint: AppColors.menuBlueTint,
          borderColor: AppColors.menuBlueBorder,
          iconColor: AppColors.menuBlueIcon,
          chipBg: AppColors.menuBlueBg,
          icon: LucideIcons.store,
          onTap: () => _nav(const TransactionHistoryScreen()),
        ),
      ),
      LiquidEntrance(
        delayMs: 250,
        durationMs: 440,
        offsetY: 22,
        child: _statCardClean(
          title: "Operasional Harian",
          value: _uangOperasional,
          cardTint: AppColors.menuRoseTint,
          borderColor: AppColors.menuRoseBorder,
          iconColor: AppColors.menuRoseIcon,
          chipBg: AppColors.menuRoseBg,
          icon: LucideIcons.wallet,
          onTap: () => _nav(const OperationalManagementScreen()),
        ),
      ),
      LiquidEntrance(
        delayMs: 310,
        durationMs: 440,
        offsetY: 22,
        child: _statCardClean(
          title: "Stok Masuk Harian",
          value: _totalBeliStok,
          cardTint: AppColors.menuEmeraldTint,
          borderColor: AppColors.menuEmeraldBorder,
          iconColor: AppColors.menuTealIcon,
          chipBg: AppColors.menuTealBg,
          icon: LucideIcons.shoppingCart,
          onTap: () => _nav(const StockHistoryScreen()),
        ),
      ),
    ];

    if (isTablet) {
      return Row(
        children: [
          for (int i = 0; i < kpiCards.length; i++) ...[
            Expanded(child: kpiCards[i]),
            if (i < kpiCards.length - 1) const SizedBox(width: 12),
          ],
        ],
      );
    }

    return Column(
      children: [
        Row(
          children: [
            Expanded(child: kpiCards[0]),
            const SizedBox(width: 12),
            Expanded(child: kpiCards[1]),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(child: kpiCards[2]),
            const SizedBox(width: 12),
            Expanded(child: kpiCards[3]),
          ],
        ),
      ],
    );
  }

  Widget _headerActionBtn({
    required IconData icon,
    required Color bgColor,
    required Color iconColor,
    required Color borderColor,
    required VoidCallback onTap,
    String? tooltip,
  }) {
    final Widget btn = LiquidPressWrapper(
      pressedScale: 0.90,
      onTap: onTap,
      child: Container(
        width: 39,
        height: 39,
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: borderColor, width: 1.0),
        ),
        child: Icon(icon, color: iconColor, size: 18),
      ),
    );
    if (tooltip != null && tooltip.isNotEmpty) {
      return Tooltip(message: tooltip, child: btn);
    }
    return btn;
  }

  Widget _statCardClean({
    required String title,
    required int value,
    required Color cardTint,
    required Color borderColor,
    required Color iconColor,
    required Color chipBg,
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return LiquidPressWrapper(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [cardTint, AppColors.cardSurface],
          ),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: borderColor, width: 1.2),
          boxShadow: [
            BoxShadow(
              color: iconColor.withValues(alpha: 0.07),
              blurRadius: 14,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                GlassIconBadge(
                  icon: icon,
                  iconColor: iconColor,
                  bgColor: chipBg,
                  isSolid: true,
                  size: 40,
                  iconSize: 19,
                  radius: 13,
                ),
                Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: chipBg,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    LucideIcons.chevronRight,
                    size: 16,
                    color: iconColor,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                title,
                style: TextStyle(
                  fontSize: 12,
                  color: AppColors.textGrey,
                  fontWeight: FontWeight.w600,
                ),
                maxLines: 1,
              ),
            ),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: AnimatedMoneyText(
                value: value,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textDark,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _wondrMenuBtn(
    String label,
    IconData icon,
    Color bgColor,
    Color iconColor,
    VoidCallback onTap,
  ) {
    return LiquidPressWrapper(
      pressedScale: 0.90,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          children: [
            GlassIconBadge(
              icon: icon,
              iconColor: iconColor,
              bgColor: bgColor,
              size: 50,
              iconSize: 22,
              radius: 16,
            ),
            const SizedBox(height: 8),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textDark,
                ),
                textAlign: TextAlign.center,
                maxLines: 1,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _wondrMenuBtnWide(
    String label,
    String subtitle,
    IconData icon,
    Color startColor,
    Color endColor,
    String ctaLabel,
    VoidCallback onTap,
  ) {
    return LiquidPressWrapper(
      pressedScale: 0.96,
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [startColor, endColor],
          ),
          borderRadius: BorderRadius.circular(22),
          boxShadow: [
            BoxShadow(
              color: startColor.withValues(alpha: 0.25),
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(22),
          child: Stack(
            children: [
              Positioned(
                right: -20,
                bottom: -20,
                child: IgnorePointer(
                  child: Container(
                    width: 84,
                    height: 84,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white.withValues(alpha: 0.10),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.20),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(icon, color: Colors.white, size: 22),
                    ),
                    const SizedBox(height: 14),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        label,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                        maxLines: 1,
                      ),
                    ),
                    const SizedBox(height: 2),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          color: Colors.white.withValues(alpha: 0.90),
                        ),
                        maxLines: 1,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            ctaLabel,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              color: startColor,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            LucideIcons.arrowRight,
                            size: 13,
                            color: startColor,
                          ),
                        ],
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
}
