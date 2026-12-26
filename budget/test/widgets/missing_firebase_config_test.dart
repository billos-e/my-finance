import 'package:budget/firebase_options.dart';
import 'package:budget/widgets/missingFirebaseConfig.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('a build without Firebase config says so instead of hanging',
      (tester) async {
    // Tests run without --dart-define-from-file, like a misconfigured build.
    final message = DefaultFirebaseOptions.missingWebConfig;
    expect(message, contains('--dart-define-from-file=firebase-config.json'));

    await tester.pumpWidget(MissingFirebaseConfigApp(message: message!));

    expect(find.text(message), findsOneWidget);
  });
}
