import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'owner_realtime_notifier.dart';
import 'session_manager.dart';

/// Status sinkronisasi antara brankas sesi lokal ([SessionManager]) dan
/// sesi autentikasi aktif di [FirebaseAuth].
enum SessionSyncStatus {
  /// Sesi lokal dan FirebaseAuth aktif serta cocok dengan `storeId` yang diakses.
  valid,

  /// Tidak ada sesi lokal yang sedang login.
  notLoggedIn,

  /// Sesi lokal masih tercatat login, namun FirebaseAuth sudah keluar (`currentUser == null`).
  missingFirebaseAuth,

  /// `storeId` di sesi lokal kosong atau `UNKNOWN_STORE`.
  missingStoreId,

  /// UID di sesi lokal tidak sama dengan UID pengguna yang sedang login di FirebaseAuth.
  uidMismatch,
}

/// Penjaga konsistensi sesi & pembersih jejak akun saat logout agar aplikasi tidak pernah
/// membuka Dashboard dengan UID/token yang tidak sinkron (yang menyebabkan Firestore
/// menolak akses `permission-denied` dan membuat semua menu terlihat kosong/Rp 0).
class SessionSyncGuard {
  static const List<String> accountPreferenceKeys = <String>[
    'saved_store_id',
    'saved_owner_pin',
    'boss_session_timestamp',
    'is_biometric_linked_to_boss',
  ];

  /// Evaluasi murni (mudah diuji unit test) untuk memastikan sesi lokal & FirebaseAuth selaras.
  static SessionSyncStatus evaluate({
    required bool isLoggedIn,
    required bool isOwner,
    required bool isStandaloneEmployee,
    required String? sessionUid,
    required String? employeeAuthUid,
    required String? firebaseAuthUid,
  }) {
    if (!isLoggedIn) {
      return SessionSyncStatus.notLoggedIn;
    }

    final String cleanStoreId = (sessionUid ?? '').trim();
    if (cleanStoreId.isEmpty || cleanStoreId == 'UNKNOWN_STORE') {
      return SessionSyncStatus.missingStoreId;
    }

    final String cleanAuthUid = (firebaseAuthUid ?? '').trim();
    if (cleanAuthUid.isEmpty) {
      return SessionSyncStatus.missingFirebaseAuth;
    }

    if (isStandaloneEmployee) {
      final String cleanEmpAuthUid = (employeeAuthUid ?? '').trim();
      if (cleanEmpAuthUid.isEmpty || cleanEmpAuthUid != cleanAuthUid) {
        return SessionSyncStatus.uidMismatch;
      }
      return SessionSyncStatus.valid;
    }

    // Mode Pemilik (Owner) maupun Kasir tablet bersama (memakai login Google Bos):
    // `FirebaseAuth.currentUser.uid` WAJIB sama persis dengan `storeId` (`SessionManager().uid`).
    if (cleanAuthUid != cleanStoreId) {
      return SessionSyncStatus.uidMismatch;
    }

    return SessionSyncStatus.valid;
  }

  /// Mengevaluasi sesi aktif saat ini secara langsung dari [SessionManager] & [FirebaseAuth].
  static SessionSyncStatus validateCurrentSession({
    SessionManager? session,
    User? firebaseUser,
  }) {
    final SessionManager sm = session ?? SessionManager();
    final User? user = firebaseUser ?? FirebaseAuth.instance.currentUser;
    return evaluate(
      isLoggedIn: sm.isLoggedIn,
      isOwner: sm.isOwner,
      isStandaloneEmployee: sm.isStandaloneEmployee,
      sessionUid: sm.uid,
      employeeAuthUid: sm.employeeAuthUid,
      firebaseAuthUid: user?.uid,
    );
  }

  /// Pesan ramah pengguna ketika sesi ditemukan tidak sinkron.
  static String describeIssue(SessionSyncStatus status) {
    switch (status) {
      case SessionSyncStatus.missingFirebaseAuth:
        return 'Sesi akun Google/Cloud telah berakhir. Silakan login ulang agar data toko termuat kembali.';
      case SessionSyncStatus.uidMismatch:
        return 'Sesi lokal tidak cocok dengan akun yang sedang aktif. Silakan login ulang untuk menyinkronkan data toko.';
      case SessionSyncStatus.missingStoreId:
        return 'Identitas toko pada sesi lokal tidak ditemukan. Silakan login ulang.';
      case SessionSyncStatus.notLoggedIn:
        return 'Anda belum login. Silakan masuk terlebih dahulu.';
      case SessionSyncStatus.valid:
        return 'Sesi akun aktif dan sinkron.';
    }
  }

  /// Deteksi apakah error Firestore berasal dari masalah izin/autentikasi
  /// (`permission-denied` / `unauthenticated`) atau kuota (`resource-exhausted`)
  /// yang sebelumnya tertelan diam-diam dan membuat UI tampak kosong.
  static bool isPermissionOrAuthError(Object error) {
    if (error is FirebaseException) {
      final String code = error.code.toLowerCase();
      return code == 'permission-denied' || code == 'unauthenticated';
    }
    final String lower = error.toString().toLowerCase();
    return lower.contains('permission-denied') ||
        lower.contains('permission_denied') ||
        lower.contains('unauthenticated') ||
        lower.contains('missing or insufficient permissions');
  }

  /// Deteksi apakah error berasal dari kuota harian Firestore habis (`resource-exhausted`).
  static bool isQuotaError(Object error) {
    if (error is FirebaseException) {
      return error.code.toLowerCase() == 'resource-exhausted';
    }
    final String lower = error.toString().toLowerCase();
    return lower.contains('resource-exhausted') ||
        lower.contains('quota exceeded');
  }

  /// Pesan banner yang jelas untuk ditampilkan di UI saat terjadi error akses/kuota Firestore.
  static String? userFacingSyncErrorMessage(Object error) {
    if (isPermissionOrAuthError(error)) {
      return 'Izin akses Cloud ditolak (sesi akun tidak sinkron atau kedaluwarsa). Data Anda aman di server — ketuk "Login Ulang" untuk memuat kembali.';
    }
    if (isQuotaError(error)) {
      return 'Kuota baca harian server Firebase sedang penuh. Data Anda tetap aman di server dan akan kembali normal setelah kuota direset.';
    }
    return null;
  }

  /// Menghapus key preferensi milik akun sebelumnya saat logout penuh agar tidak
  /// membocorkan `saved_store_id` / PIN / status biometrik ke akun berikutnya.
  static Future<void> clearAccountPreferences(SharedPreferences prefs) async {
    for (final String key in accountPreferenceKeys) {
      await prefs.remove(key);
    }
  }

  /// Refresh token ID Firebase Auth secara best-effort dengan timeout singkat
  /// agar mode offline tetap berjalan mulus tanpa hang.
  static Future<bool> refreshAuthTokenBestEffort({
    User? user,
    bool forceRefresh = false,
    Duration timeout = const Duration(seconds: 4),
  }) async {
    final User? target = user ?? FirebaseAuth.instance.currentUser;
    if (target == null) return false;
    try {
      final String? token = await target.getIdToken(forceRefresh).timeout(timeout);
      return token != null && token.isNotEmpty;
    } catch (e) {
      debugPrint('Best-effort token refresh dilewati (mungkin offline): $e');
      return false;
    }
  }

  /// Logout akun penuh secara terpusat & bersih:
  /// 1. Hentikan listener realtime milik pemilik.
  /// 2. Sign-out dari GoogleSignIn & FirebaseAuth.
  /// 3. Hancurkan brankas sesi lokal ([SessionManager]).
  /// 4. Bersihkan jejak preferensi akun lama (`saved_store_id`, `saved_owner_pin`, dll).
  static Future<void> performFullAccountLogout({
    bool clearNotifications = true,
  }) async {
    try {
      await OwnerRealtimeNotifier().stopListening(
        clearNotifications: clearNotifications,
      );
    } catch (_) {}

    try {
      await GoogleSignIn().signOut();
    } catch (_) {}

    try {
      await FirebaseAuth.instance.signOut();
    } catch (_) {}

    try {
      await SessionManager().logout();
    } catch (_) {}

    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await clearAccountPreferences(prefs);
    } catch (_) {}
  }
}
