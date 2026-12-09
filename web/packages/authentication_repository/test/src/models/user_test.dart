import 'package:authentication_repository/authentication_repository.dart';
import 'package:test/test.dart';

void main() {
  group(User, () {
    test('supports value equality', () {
      expect(
        const User(username: 'alice'),
        equals(const User(username: 'alice')),
      );
      expect(
        const User(username: 'alice'),
        isNot(equals(const User(username: 'bob'))),
      );
    });

    test('has a hashCode based on the username', () {
      expect(
        const User(username: 'alice').hashCode,
        equals(const User(username: 'alice').hashCode),
      );
    });

    test('has a readable toString', () {
      expect(
        const User(username: 'alice').toString(),
        equals('User(username: alice)'),
      );
    });
  });
}
