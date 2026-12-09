import 'package:termote_api_client/termote_api_client.dart';
import 'package:test/test.dart';

void main() {
  group(AuthUser, () {
    test('supports value equality', () {
      expect(
        const AuthUser(username: 'alice'),
        equals(const AuthUser(username: 'alice')),
      );
      expect(
        const AuthUser(username: 'alice').hashCode,
        equals(const AuthUser(username: 'alice').hashCode),
      );
      expect(
        const AuthUser(username: 'alice'),
        isNot(equals(const AuthUser(username: 'bob'))),
      );
    });

    test('fromJson parses the username', () {
      expect(
        AuthUser.fromJson(const {'username': 'alice'}),
        equals(const AuthUser(username: 'alice')),
      );
    });

    test('fromJson throws FormatException when username is missing', () {
      expect(
        () => AuthUser.fromJson(const {}),
        throwsA(isA<FormatException>()),
      );
    });

    test('toJson round trips', () {
      const user = AuthUser(username: 'alice');
      expect(AuthUser.fromJson(user.toJson()), equals(user));
    });

    test('toString includes the username', () {
      expect(
        const AuthUser(username: 'alice').toString(),
        equals('AuthUser(username: alice)'),
      );
    });
  });
}
