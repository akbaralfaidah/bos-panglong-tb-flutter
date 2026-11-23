import 'package:flutter_test/flutter_test.dart';
import 'package:local_auth/local_auth.dart';
import 'package:bos_panglong_app/helpers/biometric_auth_helper.dart';

class _AuthCall {
  final bool biometricOnly;
  final bool sensitiveTransaction;
  final bool persistAcrossBackgrounding;

  const _AuthCall({
    required this.biometricOnly,
    required this.sensitiveTransaction,
    required this.persistAcrossBackgrounding,
  });
}

class _FakeBiometricClient implements BiometricAuthClient {
  final bool canCheck;
  final bool supported;
  final List<BiometricType> enrolled;
  final List<Future<bool> Function(_AuthCall call)> scriptedCalls;

  final List<_AuthCall> recordedCalls = [];
  int _callIndex = 0;

  _FakeBiometricClient({
    required this.canCheck,
    required this.supported,
    required this.enrolled,
    this.scriptedCalls = const [],
  });

  @override
  Future<bool> canCheckBiometrics() async => canCheck;

  @override
  Future<bool> isDeviceSupported() async => supported;

  @override
  Future<List<BiometricType>> getAvailableBiometrics() async => enrolled;

  @override
  Future<bool> authenticate({
    required String localizedReason,
    required bool biometricOnly,
    required bool sensitiveTransaction,
    required bool persistAcrossBackgrounding,
  }) async {
    final call = _AuthCall(
      biometricOnly: biometricOnly,
      sensitiveTransaction: sensitiveTransaction,
      persistAcrossBackgrounding: persistAcrossBackgrounding,
    );
    recordedCalls.add(call);
    if (_callIndex < scriptedCalls.length) {
      return scriptedCalls[_callIndex++](call);
    }
    return false;
  }
}

void main() {
  group('BiometricAuthHelper - Android Tablet, HP Android, iPhone & iPad', () {
    test(
      'Android tablet with Class 2 Weak Face Unlock prioritizes biometricOnly=true + sensitiveTransaction=false first (no premature PIN jump)',
      () async {
        final client = _FakeBiometricClient(
          canCheck: true,
          supported: true,
          enrolled: const [BiometricType.weak],
          scriptedCalls: [(_) async => true],
        );

        final helper = BiometricAuthHelper(
          client: client,
          isAndroidOverride: true,
          isIOSOverride: false,
        );

        final outcome = await helper.authenticate(
          localizedReason: 'Masuk Pemilik',
        );

        expect(outcome.authenticated, isTrue);
        expect(outcome.usedBiometric, isTrue);
        expect(outcome.capability.kind, BiometricCapabilityKind.biometricReady);
        expect(outcome.capability.limitationNotice, isNull);
        expect(client.recordedCalls.length, 1);
        expect(client.recordedCalls.first.biometricOnly, isTrue);
        expect(client.recordedCalls.first.sensitiveTransaction, isFalse);
        expect(client.recordedCalls.first.persistAcrossBackgrounding, isTrue);
      },
    );

    test(
      'Android tablet with Class 1 2D Face Unlock only (no OS-exposed biometrics) classifies as deviceCredentialOnly with clear Indonesian notice and uses device PIN cleanly',
      () async {
        final client = _FakeBiometricClient(
          canCheck: false,
          supported: true,
          enrolled: const [],
          scriptedCalls: [(_) async => true],
        );

        final helper = BiometricAuthHelper(
          client: client,
          isAndroidOverride: true,
          isIOSOverride: false,
        );

        final outcome = await helper.authenticate(
          localizedReason: 'Masuk Pemilik',
        );

        expect(outcome.authenticated, isTrue);
        expect(outcome.usedBiometric, isFalse);
        expect(
          outcome.capability.kind,
          BiometricCapabilityKind.deviceCredentialOnly,
        );
        expect(outcome.capability.limitationNotice, contains('Face Unlock 2D'));
        expect(
          outcome.methodLabel,
          'Verifikasi Kunci Layar Perangkat Berhasil',
        );
        expect(client.recordedCalls.length, 1);
        expect(client.recordedCalls.first.biometricOnly, isFalse);
      },
    );

    test(
      'iPhone / iPad with Face ID uses biometricOnly=true first and falls back smoothly to passcode when user taps fallback',
      () async {
        final client = _FakeBiometricClient(
          canCheck: true,
          supported: true,
          enrolled: const [BiometricType.face],
          scriptedCalls: [
            (_) async => throw const LocalAuthException(
              code: LocalAuthExceptionCode.userRequestedFallback,
            ),
            (_) async => true,
          ],
        );

        final helper = BiometricAuthHelper(
          client: client,
          isAndroidOverride: false,
          isIOSOverride: true,
        );

        final outcome = await helper.authenticate(
          localizedReason: 'Masuk Pemilik',
        );

        expect(outcome.authenticated, isTrue);
        expect(outcome.usedBiometric, isFalse);
        expect(outcome.capability.hasFaceOnly, isTrue);
        expect(client.recordedCalls.length, 2);
        expect(client.recordedCalls[0].biometricOnly, isTrue);
        expect(client.recordedCalls[1].biometricOnly, isFalse);
      },
    );

    test(
      'iPad with Face ID permission denied reports biometricAvailableButUnenrolledOrDenied with iOS Settings guide',
      () async {
        final client = _FakeBiometricClient(
          canCheck: true,
          supported: true,
          enrolled: const [],
        );

        final helper = BiometricAuthHelper(
          client: client,
          isAndroidOverride: false,
          isIOSOverride: true,
        );

        final cap = await helper.inspectCapability();
        expect(
          cap.kind,
          BiometricCapabilityKind.biometricAvailableButUnenrolledOrDenied,
        );
        expect(cap.limitationNotice, contains('Face ID & Kode Sandi'));
      },
    );

    test(
      'When user explicitly cancels biometric prompt, helper does NOT force device PIN fallback',
      () async {
        final client = _FakeBiometricClient(
          canCheck: true,
          supported: true,
          enrolled: const [BiometricType.strong],
          scriptedCalls: [
            (_) async => throw const LocalAuthException(
              code: LocalAuthExceptionCode.userCanceled,
            ),
          ],
        );

        final helper = BiometricAuthHelper(
          client: client,
          isAndroidOverride: true,
          isIOSOverride: false,
        );

        final outcome = await helper.authenticate(
          localizedReason: 'Masuk Pemilik',
        );

        expect(outcome.authenticated, isFalse);
        expect(outcome.wasCanceled, isTrue);
        expect(client.recordedCalls.length, 1);
        expect(client.recordedCalls.first.biometricOnly, isTrue);
      },
    );

    test(
      'When biometric is locked out, helper automatically falls back to device PIN/passcode',
      () async {
        final client = _FakeBiometricClient(
          canCheck: true,
          supported: true,
          enrolled: const [BiometricType.strong],
          scriptedCalls: [
            (_) async => throw const LocalAuthException(
              code: LocalAuthExceptionCode.biometricLockout,
            ),
            (_) async => true,
          ],
        );

        final helper = BiometricAuthHelper(
          client: client,
          isAndroidOverride: true,
          isIOSOverride: false,
        );

        final outcome = await helper.authenticate(
          localizedReason: 'Masuk Pemilik',
        );

        expect(outcome.authenticated, isTrue);
        expect(outcome.usedBiometric, isFalse);
        expect(client.recordedCalls.length, 2);
        expect(client.recordedCalls[0].biometricOnly, isTrue);
        expect(client.recordedCalls[1].biometricOnly, isFalse);
      },
    );
  });
}
