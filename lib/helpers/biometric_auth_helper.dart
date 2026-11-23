import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:local_auth/local_auth.dart';

/// Klasifikasi kemampuan biometrik perangkat terhadap aplikasi pihak ketiga.
enum BiometricCapabilityKind {
  /// OS menyediakan biometrik siap pakai (Face ID, Sidik Jari, atau Face Unlock Class 2/3).
  biometricReady,

  /// Perangkat punya hardware biometrik/Face ID, tapi belum didaftarkan atau izin aplikasi ditolak.
  biometricAvailableButUnenrolledOrDenied,

  /// Perangkat hanya membuka Kunci Layar (PIN/Pola/Sandi) untuk aplikasi pihak ketiga
  /// (misalnya tablet Android dengan Face Unlock kamera 2D Class 1 yang dibatasi OS).
  deviceCredentialOnly,

  /// Perangkat tidak mengaktifkan biometrik maupun kunci layar sama sekali.
  unsupported,
}

@immutable
class BiometricCapability {
  final bool canCheckBiometrics;
  final bool isDeviceSupported;
  final List<BiometricType> enrolledBiometrics;
  final bool isIOS;
  final bool isAndroid;

  const BiometricCapability({
    required this.canCheckBiometrics,
    required this.isDeviceSupported,
    required this.enrolledBiometrics,
    required this.isIOS,
    required this.isAndroid,
  });

  const BiometricCapability.unknown()
    : canCheckBiometrics = false,
      isDeviceSupported = false,
      enrolledBiometrics = const <BiometricType>[],
      isIOS = false,
      isAndroid = false;

  bool get hasEnrolledBiometrics => enrolledBiometrics.isNotEmpty;

  bool get canAttemptAnyAuth => hasEnrolledBiometrics || isDeviceSupported;

  bool get hasFaceOnly =>
      enrolledBiometrics.contains(BiometricType.face) &&
      !enrolledBiometrics.contains(BiometricType.fingerprint);

  bool get hasFingerprintOnly =>
      enrolledBiometrics.contains(BiometricType.fingerprint) &&
      !enrolledBiometrics.contains(BiometricType.face);

  BiometricCapabilityKind get kind {
    if (hasEnrolledBiometrics) {
      return BiometricCapabilityKind.biometricReady;
    }
    if (isDeviceSupported && canCheckBiometrics) {
      return BiometricCapabilityKind.biometricAvailableButUnenrolledOrDenied;
    }
    if (isDeviceSupported) {
      return BiometricCapabilityKind.deviceCredentialOnly;
    }
    return BiometricCapabilityKind.unsupported;
  }

  /// Pesan edukasi singkat saat sistem OS membatasi Face Unlock 2D atau izin Face ID mati.
  /// Mengembalikan null saat biometrik siap pakai secara normal (HP sidik jari / iPhone Face ID / tablet Class 2+).
  String? get limitationNotice {
    switch (kind) {
      case BiometricCapabilityKind.biometricReady:
      case BiometricCapabilityKind.unsupported:
        return null;
      case BiometricCapabilityKind.biometricAvailableButUnenrolledOrDenied:
        if (isIOS) {
          return 'Face ID / Touch ID belum diizinkan untuk aplikasi ini. Aktifkan di Pengaturan Perangkat → Face ID & Kode Sandi → Bos Depot TB agar tidak diminta kode sandi.';
        }
        return 'Biometrik belum terdaftar di sistem (Face Unlock kamera 2D dibatasi Android untuk aplikasi). Daftarkan Sidik Jari jika tersedia, atau gunakan PIN/Pola perangkat.';
      case BiometricCapabilityKind.deviceCredentialOnly:
        if (isIOS) {
          return 'Face ID / Touch ID tidak tersedia di perangkat ini. Login cepat menggunakan Kode Sandi perangkat.';
        }
        return 'Face Unlock 2D pada tablet ini dibatasi sistem Android hanya untuk buka layar kunci (tidak dibuka ke aplikasi). Login cepat otomatis memakai PIN/Pola tablet.';
    }
  }
}

@immutable
class BiometricAuthOutcome {
  final bool authenticated;
  final bool usedBiometric;
  final bool wasCanceled;
  final BiometricCapability capability;
  final String methodLabel;
  final String? errorMessage;

  const BiometricAuthOutcome({
    required this.authenticated,
    required this.usedBiometric,
    required this.wasCanceled,
    required this.capability,
    required this.methodLabel,
    this.errorMessage,
  });
}

/// Abstraksi tipis di atas [LocalAuthentication] agar alur 2-tahap dapat diuji penuh secara unit test.
abstract class BiometricAuthClient {
  Future<bool> canCheckBiometrics();
  Future<bool> isDeviceSupported();
  Future<List<BiometricType>> getAvailableBiometrics();
  Future<bool> authenticate({
    required String localizedReason,
    required bool biometricOnly,
    required bool sensitiveTransaction,
    required bool persistAcrossBackgrounding,
  });
}

class LocalAuthBiometricClient implements BiometricAuthClient {
  final LocalAuthentication _auth;

  LocalAuthBiometricClient([LocalAuthentication? auth])
    : _auth = auth ?? LocalAuthentication();

  @override
  Future<bool> canCheckBiometrics() => _auth.canCheckBiometrics;

  @override
  Future<bool> isDeviceSupported() => _auth.isDeviceSupported();

  @override
  Future<List<BiometricType>> getAvailableBiometrics() =>
      _auth.getAvailableBiometrics();

  @override
  Future<bool> authenticate({
    required String localizedReason,
    required bool biometricOnly,
    required bool sensitiveTransaction,
    required bool persistAcrossBackgrounding,
  }) {
    return _auth.authenticate(
      localizedReason: localizedReason,
      biometricOnly: biometricOnly,
      sensitiveTransaction: sensitiveTransaction,
      persistAcrossBackgrounding: persistAcrossBackgrounding,
    );
  }
}

/// Helper autentikasi biometrik lintas Android (HP & Tablet) dan iOS (iPhone & iPad).
///
/// Strategi 2-tahap:
/// 1. Jika OS melaporkan ada biometrik terdaftar (`strong`, `weak`, `face`, `fingerprint`, `iris`),
///    SELALU panggil `biometricOnly: true` + `sensitiveTransaction: false` + `persistAcrossBackgrounding: true`
///    lebih dulu. Ini mencegah tablet Android (Class 2 Weak Face) langsung melompat ke layar PIN
///    ketika `BIOMETRIC_WEAK` dicampur dengan `DEVICE_CREDENTIAL`.
/// 2. Jika user memilih fallback ke kode sandi, biometrik sedang terkunci/unavailable,
///    atau OS hanya membuka Device Credential (tablet Android dengan 2D Face Unlock Class 1),
///    barulah fallback mulus ke `biometricOnly: false` (PIN/Pola/Passcode perangkat).
class BiometricAuthHelper {
  final BiometricAuthClient _client;
  final bool _isIOS;
  final bool _isAndroid;

  BiometricAuthHelper({
    BiometricAuthClient? client,
    bool? isIOSOverride,
    bool? isAndroidOverride,
  }) : _client = client ?? LocalAuthBiometricClient(),
       _isIOS = isIOSOverride ?? (!kIsWeb && Platform.isIOS),
       _isAndroid = isAndroidOverride ?? (!kIsWeb && Platform.isAndroid);

  Future<BiometricCapability> inspectCapability() async {
    bool canCheck = false;
    bool supported = false;
    List<BiometricType> enrolled = const <BiometricType>[];

    try {
      canCheck = await _client.canCheckBiometrics();
    } catch (_) {}

    try {
      supported = await _client.isDeviceSupported();
    } catch (_) {}

    try {
      enrolled = await _client.getAvailableBiometrics();
    } catch (_) {}

    return BiometricCapability(
      canCheckBiometrics: canCheck,
      isDeviceSupported: supported,
      enrolledBiometrics: List<BiometricType>.unmodifiable(enrolled),
      isIOS: _isIOS,
      isAndroid: _isAndroid,
    );
  }

  static bool _shouldFallbackToDeviceCredential(LocalAuthExceptionCode code) {
    switch (code) {
      case LocalAuthExceptionCode.userRequestedFallback:
      case LocalAuthExceptionCode.biometricLockout:
      case LocalAuthExceptionCode.temporaryLockout:
      case LocalAuthExceptionCode.noBiometricsEnrolled:
      case LocalAuthExceptionCode.noBiometricHardware:
      case LocalAuthExceptionCode.biometricHardwareTemporarilyUnavailable:
      case LocalAuthExceptionCode.deviceError:
        return true;
      case LocalAuthExceptionCode.userCanceled:
      case LocalAuthExceptionCode.systemCanceled:
      case LocalAuthExceptionCode.timeout:
      case LocalAuthExceptionCode.authInProgress:
      case LocalAuthExceptionCode.uiUnavailable:
      case LocalAuthExceptionCode.noCredentialsSet:
      case LocalAuthExceptionCode.unknownError:
        return false;
    }
  }

  String _successLabelForBiometric(BiometricCapability cap) {
    if (cap.hasFaceOnly) return 'Verifikasi Face ID Berhasil';
    if (cap.hasFingerprintOnly) return 'Verifikasi Sidik Jari Berhasil';
    if (cap.enrolledBiometrics.contains(BiometricType.strong) &&
        !cap.enrolledBiometrics.contains(BiometricType.weak)) {
      return 'Verifikasi Sidik Jari Berhasil';
    }
    return 'Verifikasi Biometrik Berhasil';
  }

  String _friendlyErrorMessage(LocalAuthException e, BiometricCapability cap) {
    switch (e.code) {
      case LocalAuthExceptionCode.userCanceled:
      case LocalAuthExceptionCode.systemCanceled:
        return 'Autentikasi dibatalkan.';
      case LocalAuthExceptionCode.timeout:
        return 'Waktu verifikasi habis. Silakan coba lagi.';
      case LocalAuthExceptionCode.noCredentialsSet:
        return 'Kunci layar (PIN/Pola/Biometrik) belum aktif di pengaturan perangkat.';
      case LocalAuthExceptionCode.temporaryLockout:
        return 'Terlalu banyak percobaan gagal. Coba lagi sebentar atau gunakan PIN aplikasi.';
      case LocalAuthExceptionCode.biometricLockout:
        return 'Biometrik terkunci sementara. Buka kunci layar perangkat dulu lalu coba lagi.';
      case LocalAuthExceptionCode.noBiometricsEnrolled:
      case LocalAuthExceptionCode.noBiometricHardware:
      case LocalAuthExceptionCode.biometricHardwareTemporarilyUnavailable:
        return cap.limitationNotice ??
            'Sensor biometrik tidak tersedia di perangkat ini.';
      case LocalAuthExceptionCode.authInProgress:
        return 'Verifikasi masih berjalan, mohon tunggu sebentar.';
      case LocalAuthExceptionCode.uiUnavailable:
      case LocalAuthExceptionCode.deviceError:
      case LocalAuthExceptionCode.userRequestedFallback:
      case LocalAuthExceptionCode.unknownError:
        return 'Gagal memverifikasi biometrik. Silakan coba lagi atau gunakan PIN.';
    }
  }

  Future<BiometricAuthOutcome> authenticate({
    required String localizedReason,
    bool allowDeviceCredentialFallback = true,
  }) async {
    final BiometricCapability cap = await inspectCapability();

    if (!cap.canAttemptAnyAuth) {
      return BiometricAuthOutcome(
        authenticated: false,
        usedBiometric: false,
        wasCanceled: false,
        capability: cap,
        methodLabel: '',
        errorMessage:
            'Kunci layar / biometrik belum diaktifkan di pengaturan perangkat ini.',
      );
    }

    // TAHAP 1: Prioritaskan Biometrik Murni (Face ID / Class 2 Face / Sidik Jari)
    // tanpa mencampur DEVICE_CREDENTIAL agar Android tablet tidak langsung loncat ke PIN.
    bool shouldRunCredentialFallback = !cap.hasEnrolledBiometrics;

    if (cap.hasEnrolledBiometrics) {
      try {
        final bool ok = await _client.authenticate(
          localizedReason: localizedReason,
          biometricOnly: true,
          sensitiveTransaction: false,
          persistAcrossBackgrounding: true,
        );
        if (ok) {
          return BiometricAuthOutcome(
            authenticated: true,
            usedBiometric: true,
            wasCanceled: false,
            capability: cap,
            methodLabel: _successLabelForBiometric(cap),
          );
        }
        // Gagal scan (tanpa cancel) -> izinkan fallback ke PIN perangkat jika tersedia
        shouldRunCredentialFallback =
            allowDeviceCredentialFallback && cap.isDeviceSupported;
      } on LocalAuthException catch (e) {
        if (e.code == LocalAuthExceptionCode.userCanceled ||
            e.code == LocalAuthExceptionCode.systemCanceled) {
          return BiometricAuthOutcome(
            authenticated: false,
            usedBiometric: false,
            wasCanceled: true,
            capability: cap,
            methodLabel: '',
            errorMessage: _friendlyErrorMessage(e, cap),
          );
        }
        if (allowDeviceCredentialFallback &&
            cap.isDeviceSupported &&
            _shouldFallbackToDeviceCredential(e.code)) {
          shouldRunCredentialFallback = true;
        } else {
          return BiometricAuthOutcome(
            authenticated: false,
            usedBiometric: false,
            wasCanceled: false,
            capability: cap,
            methodLabel: '',
            errorMessage: _friendlyErrorMessage(e, cap),
          );
        }
      } catch (_) {
        shouldRunCredentialFallback =
            allowDeviceCredentialFallback && cap.isDeviceSupported;
      }
    }

    // TAHAP 2: Fallback ke Kunci Layar Perangkat (PIN / Pola / Passcode)
    if (shouldRunCredentialFallback &&
        allowDeviceCredentialFallback &&
        cap.isDeviceSupported) {
      try {
        final bool ok = await _client.authenticate(
          localizedReason: localizedReason,
          biometricOnly: false,
          sensitiveTransaction: false,
          persistAcrossBackgrounding: true,
        );
        if (ok) {
          return BiometricAuthOutcome(
            authenticated: true,
            usedBiometric: false,
            wasCanceled: false,
            capability: cap,
            methodLabel: 'Verifikasi Kunci Layar Perangkat Berhasil',
          );
        }
        return BiometricAuthOutcome(
          authenticated: false,
          usedBiometric: false,
          wasCanceled: true,
          capability: cap,
          methodLabel: '',
          errorMessage: 'Autentikasi dibatalkan.',
        );
      } on LocalAuthException catch (e) {
        final bool canceled =
            e.code == LocalAuthExceptionCode.userCanceled ||
            e.code == LocalAuthExceptionCode.systemCanceled;
        return BiometricAuthOutcome(
          authenticated: false,
          usedBiometric: false,
          wasCanceled: canceled,
          capability: cap,
          methodLabel: '',
          errorMessage: _friendlyErrorMessage(e, cap),
        );
      } catch (_) {
        return BiometricAuthOutcome(
          authenticated: false,
          usedBiometric: false,
          wasCanceled: false,
          capability: cap,
          methodLabel: '',
          errorMessage:
              'Gagal membuka verifikasi perangkat. Silakan masuk dengan PIN.',
        );
      }
    }

    return BiometricAuthOutcome(
      authenticated: false,
      usedBiometric: false,
      wasCanceled: false,
      capability: cap,
      methodLabel: '',
      errorMessage: 'Autentikasi dibatalkan.',
    );
  }
}
