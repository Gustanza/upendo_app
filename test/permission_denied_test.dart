import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:upendo_app/services/conversation_service.dart';

void main() {
  test('a rules rejection from Firestore or Storage counts as "not allowed"', () {
    expect(
        isPermissionDenied(FirebaseException(
            plugin: 'cloud_firestore', code: 'permission-denied')),
        isTrue);
    // storage.rules refuses a blocked sender's attachment upload first.
    expect(
        isPermissionDenied(
            FirebaseException(plugin: 'firebase_storage', code: 'unauthorized')),
        isTrue);
    expect(
        isPermissionDenied(
            FirebaseException(plugin: 'firebase_storage', code: 'canceled')),
        isFalse);
    expect(isPermissionDenied(Exception('x')), isFalse);
  });
}
