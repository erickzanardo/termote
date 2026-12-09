import 'package:authentication_repository/authentication_repository.dart';
import 'package:test/test.dart';

void main() {
  group(AuthenticationFailure, () {
    test('keeps the underlying error', () {
      const error = 'oops';
      expect(const InvalidCredentialsFailure(error).error, equals(error));
    });

    test('subclasses have a readable toString', () {
      expect(
        const InvalidCredentialsFailure('e').toString(),
        equals('InvalidCredentialsFailure(e)'),
      );
      expect(
        const TooManyAttemptsFailure('e').toString(),
        equals('TooManyAttemptsFailure(e)'),
      );
      expect(const NetworkFailure('e').toString(), equals('NetworkFailure(e)'));
      expect(const ServerFailure('e').toString(), equals('ServerFailure(e)'));
    });
  });
}
