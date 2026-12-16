import 'package:flutter_test/flutter_test.dart';
import 'package:guard_mobile_app/main.dart';

void main() {
  testWidgets('SGVS Standalone app smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(const SGVSStandaloneApp());
    expect(find.byType(SGVSStandaloneApp), findsOneWidget);
  });
}
