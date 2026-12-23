import 'package:flutter_test/flutter_test.dart';
import 'package:storeox/app/storeox_app.dart';

void main() {
  testWidgets('StoreOX workspace shell loads', (tester) async {
    await tester.pumpWidget(const StoreOxApp());
    expect(find.text('StoreOX'), findsOneWidget);
    expect(find.text('Overview'), findsWidgets);
  });
}
