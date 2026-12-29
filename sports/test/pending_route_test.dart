import 'package:actiscore/data/repository.dart';
import 'package:actiscore/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _link = '/invite/tournament/token_1234567890';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('a link opened straight away is not saved for the next launch', () async {
    final state = AppState(CricketRepository());
    // HomeShell does this: it opens the link as soon as it is told about it.
    state.addListener(() {
      if (state.pendingRoute != null) state.consumePendingRoute();
    });
    await state.setPendingRoute(_link);
    await Future<void>.delayed(Duration.zero);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('pending_route'), isNull);
  });

  test('a link nobody opened yet is kept through login', () async {
    final state = AppState(CricketRepository());
    await state.setPendingRoute(_link);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('pending_route'), _link);
  });
}
