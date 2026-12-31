import 'dart:async';

import 'package:tinta_naplo/widgets/new_year_fireworks_overlay.dart';

/// Shared test harness configuration so ambient seasonal fireworks never stall
/// unrelated `pumpAndSettle()` tests between Dec 31 and Jan 7.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  NewYearFireworksOverlay.autoSeasonEnabled = false;
  await testMain();
}
