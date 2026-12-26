import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bos_panglong_app/helpers/session_sync_guard.dart';

void main() {
  group('SessionSyncGuard.evaluate', () {
    test('returns valid when owner session UID matches FirebaseAuth UID', () {
      final status = SessionSyncGuard.evaluate(
        isLoggedIn: true,
        isOwner: true,
        isStandaloneEmployee: false,
        sessionUid: 'ZyvfQFSwJZZ6bWMfIFo5PlNZJxl2',
        employeeAuthUid: null,
        firebaseAuthUid: 'ZyvfQFSwJZZ6bWMfIFo5PlNZJxl2',
      );
      expect(status, SessionSyncStatus.valid);
    });

    test('returns valid when shared-tablet employee session matches boss FirebaseAuth UID', () {
      final status = SessionSyncGuard.evaluate(
        isLoggedIn: true,
        isOwner: false,
        isStandaloneEmployee: false,
        sessionUid: 'boss-uid-123',
        employeeAuthUid: null,
        firebaseAuthUid: 'boss-uid-123',
      );
      expect(status, SessionSyncStatus.valid);
    });

    test('returns valid when standalone employee authUid matches FirebaseAuth UID', () {
      final status = SessionSyncGuard.evaluate(
        isLoggedIn: true,
        isOwner: false,
        isStandaloneEmployee: true,
        sessionUid: 'boss-store-uid-123',
        employeeAuthUid: 'emp-auth-uid-999',
        firebaseAuthUid: 'emp-auth-uid-999',
      );
      expect(status, SessionSyncStatus.valid);
    });

    test('detects missing FirebaseAuth when local session is still logged in', () {
      final status = SessionSyncGuard.evaluate(
        isLoggedIn: true,
        isOwner: true,
        isStandaloneEmployee: false,
        sessionUid: 'ZyvfQFSwJZZ6bWMfIFo5PlNZJxl2',
        employeeAuthUid: null,
        firebaseAuthUid: null,
      );
      expect(status, SessionSyncStatus.missingFirebaseAuth);
    });

    test('detects UID mismatch between local owner session and active FirebaseAuth user', () {
      final status = SessionSyncGuard.evaluate(
        isLoggedIn: true,
        isOwner: true,
        isStandaloneEmployee: false,
        sessionUid: 'ZyvfQFSwJZZ6bWMfIFo5PlNZJxl2',
        employeeAuthUid: null,
        firebaseAuthUid: 'CC03DF09otherAccountUid',
      );
      expect(status, SessionSyncStatus.uidMismatch);
    });

    test('detects UID mismatch for standalone employee when FirebaseAuth changed', () {
      final status = SessionSyncGuard.evaluate(
        isLoggedIn: true,
        isOwner: false,
        isStandaloneEmployee: true,
        sessionUid: 'boss-store-uid-123',
        employeeAuthUid: 'emp-auth-uid-999',
        firebaseAuthUid: 'different-emp-uid',
      );
      expect(status, SessionSyncStatus.uidMismatch);
    });

    test('detects empty or UNKNOWN_STORE storeId', () {
      expect(
        SessionSyncGuard.evaluate(
          isLoggedIn: true,
          isOwner: true,
          isStandaloneEmployee: false,
          sessionUid: 'UNKNOWN_STORE',
          employeeAuthUid: null,
          firebaseAuthUid: 'boss-uid-123',
        ),
        SessionSyncStatus.missingStoreId,
      );
      expect(
        SessionSyncGuard.evaluate(
          isLoggedIn: true,
          isOwner: true,
          isStandaloneEmployee: false,
          sessionUid: '   ',
          employeeAuthUid: null,
          firebaseAuthUid: 'boss-uid-123',
        ),
        SessionSyncStatus.missingStoreId,
      );
    });

    test('returns notLoggedIn when local session is inactive', () {
      final status = SessionSyncGuard.evaluate(
        isLoggedIn: false,
        isOwner: false,
        isStandaloneEmployee: false,
        sessionUid: null,
        employeeAuthUid: null,
        firebaseAuthUid: 'some-uid',
      );
      expect(status, SessionSyncStatus.notLoggedIn);
    });
  });

  group('SessionSyncGuard error detection', () {
    test('detects permission-denied and unauthenticated FirebaseExceptions', () {
      final permErr = FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
        message: 'Missing or insufficient permissions.',
      );
      final authErr = FirebaseException(
        plugin: 'cloud_firestore',
        code: 'unauthenticated',
      );
      final networkErr = FirebaseException(
        plugin: 'cloud_firestore',
        code: 'unavailable',
      );

      expect(SessionSyncGuard.isPermissionOrAuthError(permErr), isTrue);
      expect(SessionSyncGuard.isPermissionOrAuthError(authErr), isTrue);
      expect(SessionSyncGuard.isPermissionOrAuthError(networkErr), isFalse);
      expect(
        SessionSyncGuard.userFacingSyncErrorMessage(permErr),
        contains('Login Ulang'),
      );
      expect(SessionSyncGuard.userFacingSyncErrorMessage(networkErr), isNull);
    });

    test('detects resource-exhausted quota errors', () {
      final quotaErr = FirebaseException(
        plugin: 'cloud_firestore',
        code: 'resource-exhausted',
      );
      expect(SessionSyncGuard.isQuotaError(quotaErr), isTrue);
      expect(
        SessionSyncGuard.userFacingSyncErrorMessage(quotaErr),
        contains('Kuota'),
      );
    });
  });

  group('SessionSyncGuard.clearAccountPreferences', () {
    test('clears stale account keys while preserving non-account device settings', () async {
      SharedPreferences.setMockInitialValues({
        'saved_store_id': 'old-store-uid',
        'saved_owner_pin': '260679',
        'boss_session_timestamp': 1775040527000,
        'is_biometric_linked_to_boss': true,
        'printer_paper_width_mm': 80,
        'app_theme_mode': 'dark',
      });

      final prefs = await SharedPreferences.getInstance();
      await SessionSyncGuard.clearAccountPreferences(prefs);

      expect(prefs.getString('saved_store_id'), isNull);
      expect(prefs.getString('saved_owner_pin'), isNull);
      expect(prefs.getInt('boss_session_timestamp'), isNull);
      expect(prefs.getBool('is_biometric_linked_to_boss'), isNull);

      // Device preferences remain intact
      expect(prefs.getInt('printer_paper_width_mm'), 80);
      expect(prefs.getString('app_theme_mode'), 'dark');
    });
  });
}
