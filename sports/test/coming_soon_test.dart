import 'package:actiscore/data/repository.dart';
import 'package:actiscore/state/app_state.dart';
import 'package:actiscore/ui/coming_soon.dart';
import 'package:actiscore/ui/store_screen.dart';
import 'package:actiscore/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _wait(WidgetTester tester) async {
  for (var i = 0; i < 15; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('the Store is locked and says it opens soon', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(430, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      AppScope(
        state: AppState(CricketRepository()),
        child: MaterialApp(theme: AppTheme.build(), home: const StoreScreen()),
      ),
    );
    await _wait(tester);

    expect(kStoreLive, isFalse);
    expect(find.byKey(const Key('store-coming-soon')), findsOneWidget);
    expect(find.byIcon(Icons.add), findsNothing, reason: 'nothing can be added');

    // The first product's lock (the one before it is the PRO banner's tag).
    final lock = find.byIcon(Icons.lock_rounded).at(1);
    await tester.ensureVisible(lock);
    await _wait(tester);
    await tester.tap(lock);
    await _wait(tester);
    expect(find.text('ActiScore Store is coming soon'), findsOneWidget);
    await tester.tap(find.text('Got it'));
    await _wait(tester);
    expect(find.text('ActiScore Store is coming soon'), findsNothing);

    await tester.tap(find.byTooltip('Cart (coming soon)'));
    await _wait(tester);
    expect(find.text('ActiScore Store is coming soon'), findsOneWidget);
    expect(find.text('Your cart'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
