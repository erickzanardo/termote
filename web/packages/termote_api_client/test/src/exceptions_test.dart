import 'package:termote_api_client/termote_api_client.dart';
import 'package:test/test.dart';

void main() {
  group(TermoteApiException, () {
    test('toString describes each exception', () {
      expect(
        const UnauthorizedException().toString(),
        equals('UnauthorizedException()'),
      );
      expect(
        const TooManyRequestsException().toString(),
        equals('TooManyRequestsException()'),
      );
      expect(
        const ServerException(
          statusCode: 500,
          code: 'internal_error',
          message: 'boom',
        ).toString(),
        equals(
          'ServerException(statusCode: 500, code: internal_error, '
          'message: boom)',
        ),
      );
      expect(
        const NetworkException('offline').toString(),
        equals('NetworkException(offline)'),
      );
      expect(
        const MalformedResponseException('bad').toString(),
        equals('MalformedResponseException(bad)'),
      );
    });
  });
}
