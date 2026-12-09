import 'package:termote/app/app.dart';
import 'package:termote/bootstrap.dart';

Future<void> main() async {
  await bootstrap(() => const App());
}
