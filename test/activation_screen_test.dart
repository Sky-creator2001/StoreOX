import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:storeox/app/theme.dart';
import 'package:storeox/core/licensing/license_key.dart';
import 'package:storeox/core/licensing/license_providers.dart';
import 'package:storeox/core/licensing/license_record.dart';
import 'package:storeox/core/licensing/license_service.dart';
import 'package:storeox/core/licensing/license_store.dart';
import 'package:storeox/features/activation/presentation/activation_screen.dart';

class _MemoryStore extends LicenseStore {
  _MemoryStore();

  LicenseRecord? record;

  @override
  Future<LicenseRecord?> read() async => record;

  @override
  Future<bool> write(LicenseRecord record) async {
    this.record = record;
    return true;
  }

  @override
  Future<void> clear() async => record = null;
}

Future<void> _pumpActivation(
  WidgetTester tester, {
  LicenseState state = LicenseState.notActivated,
  VoidCallback? onActivated,
}) async {
  await tester.binding.setSurfaceSize(const Size(1280, 900));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        licenseServiceProvider.overrideWithValue(
          LicenseService(_MemoryStore()),
        ),
      ],
      child: MaterialApp(
        theme: StoreOxTheme.light,
        home: ActivationScreen(
          status: LicenseStatus(state: state, deviceCode: 'WK4Q-D9MW-XR4P'),
          onActivated: onActivated ?? () {},
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('shows the Aventech brand and contact details', (tester) async {
    await _pumpActivation(tester);

    expect(find.text('Activate StoreOX'), findsOneWidget);
    expect(find.text('StoreOX'), findsOneWidget);
    expect(find.text('Powered by Aventech'), findsWidgets);
    expect(find.text('Gagandeep Singh'), findsWidgets);
    expect(find.text('8360717294'), findsWidgets);
    expect(
      find.text('Contact us to activate the application.'),
      findsWidgets,
    );
    expect(find.text('WK4Q-D9MW-XR4P'), findsOneWidget);
  });

  testWidgets('Activate stays disabled until the whole key is typed',
      (tester) async {
    await _pumpActivation(tester);

    final button = find.widgetWithText(FilledButton, 'Activate');
    expect(tester.widget<FilledButton>(button).onPressed, isNull);

    final boxes = find.byType(TextField);
    expect(boxes, findsNWidgets(4));
    for (var index = 0; index < 4; index++) {
      await tester.enterText(boxes.at(index), 'ABCDE');
      await tester.pump();
    }
    expect(tester.widget<FilledButton>(button).onPressed, isNotNull);
  });

  testWidgets('a whole key pasted into one box fills the rest',
      (tester) async {
    await _pumpActivation(tester);

    await tester.enterText(
      find.byType(TextField).first,
      'stox-abcde-fghjk-lmnpq-rstuv',
    );
    await tester.pump();

    final texts = tester
        .widgetList<TextField>(find.byType(TextField))
        .map((field) => field.controller!.text)
        .toList();
    expect(texts, ['ABCDE', 'FGHJK', 'LMNPQ', 'RSTUV']);
  });

  testWidgets('a key StoreOX did not issue is refused with the contact number',
      (tester) async {
    var activated = false;
    await _pumpActivation(tester, onActivated: () => activated = true);

    final unissued = LicenseKey.completePayload('A' * 19);
    final boxes = find.byType(TextField);
    for (var index = 0; index < 4; index++) {
      await tester.enterText(
        boxes.at(index),
        unissued.substring(index * 5, index * 5 + 5),
      );
      await tester.pump();
    }
    await tester.tap(find.widgetWithText(FilledButton, 'Activate'));
    await tester.pumpAndSettle();

    expect(activated, isFalse);
    expect(
      find.textContaining('not valid for StoreOX'),
      findsOneWidget,
    );
    expect(find.textContaining('8360717294'), findsWidgets);
  });

  testWidgets('a copied installation is told it was activated elsewhere',
      (tester) async {
    await _pumpActivation(tester, state: LicenseState.otherDevice);

    expect(
      find.textContaining('activated on a different computer'),
      findsOneWidget,
    );
  });
}
