import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kreta_api/kreta_api.dart';
import 'package:tinta_naplo/services/kreta_client.dart';
import 'package:tinta_naplo/services/school_year_schedule_service.dart';
import 'package:tinta_naplo/widgets/animation_helpers.dart';
import 'package:tinta_naplo/widgets/new_year_fireworks_overlay.dart';

void main() {
  test('KretaEndpoints.getClassGroupAvg encodes studyGroupId once', () {
    final url = KretaEndpoints.getClassGroupAvg('demo', 'grp 1');
    expect(
      'oktatasiNevelesiFeladatUid'.allMatches(url).length,
      1,
    );
    expect(url, contains('oktatasiNevelesiFeladatUid=grp+1'));
  });

  test('DashboardData.resolveClassAverageForSubject matches diacritic-insensitively', () {
    final avgs = <String, double>{'name:tortenelem': 3.74};
    expect(
      DashboardData.resolveClassAverageForSubject(
        avgs,
        subjectName: 'Történelem',
      ),
      3.74,
    );
  });

  test('NewYearFireworksOverlay.isFireworksSeason covers Dec 31 through Jan 7', () {
    expect(NewYearFireworksOverlay.isFireworksSeason(DateTime(2026, 12, 30)), isFalse);
    expect(NewYearFireworksOverlay.isFireworksSeason(DateTime(2026, 12, 31)), isTrue);
    expect(NewYearFireworksOverlay.isFireworksSeason(DateTime(2027, 1, 1)), isTrue);
    expect(NewYearFireworksOverlay.isFireworksSeason(DateTime(2027, 1, 7)), isTrue);
    expect(NewYearFireworksOverlay.isFireworksSeason(DateTime(2027, 1, 8)), isFalse);
  });

  test('SchoolYearScheduleService handles Sunday break countdown and upcoming breaks', () {
    final schedule = SchoolYearScheduleService.buildNationalHungarianSchedule(2026);
    // Sunday Jan 3, 2027 is the last day of 2026/27 winter break (Dec 19..Jan 3).
    final sunBreak = SchoolYearScheduleService.resolveActiveBreakOn(
      schedule,
      DateTime(2027, 1, 3),
      referenceDate: DateTime(2027, 1, 3),
    );
    expect(sunBreak, isNotNull);
    expect(sunBreak!.breakName, 'Téli szünet');
    expect(sunBreak.daysRemaining, 1);
    expect(sunBreak.nextSchoolDay, DateTime(2027, 1, 4));

    final upcoming = SchoolYearScheduleService.resolveUpcomingBreakOn(
      schedule,
      DateTime(2027, 3, 20),
    );
    expect(upcoming, isNotNull);
    expect(upcoming!.breakName, 'Tavaszi szünet');
    expect(upcoming.daysUntilStart, 5);
  });

  testWidgets('NewYearFireworksOverlay renders layer and ticks when enabled', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: NewYearFireworksOverlay(
          enabled: true,
          child: SizedBox.expand(),
        ),
      ),
    );
    expect(
      find.byKey(const ValueKey<String>('new-year-fireworks-overlay')),
      findsOneWidget,
    );
    await tester.pump(const Duration(milliseconds: 500));
  });

  testWidgets('LiquidBubbleTabBar strictly clamps pill bounds inside track on far drags', (tester) async {
    int selected = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(useMaterial3: true),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => Center(
              child: SizedBox(
                width: 340,
                child: LiquidBubbleTabBar(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  selectedIndex: selected,
                  onSelected: (idx) => setState(() => selected = idx),
                  items: const [
                    LiquidBubbleTabItem(label: 'Első'),
                    LiquidBubbleTabItem(label: 'Második'),
                    LiquidBubbleTabItem(label: 'Harmadik'),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final barFinder = find.byType(LiquidBubbleTabBar);
    final stackFinder = find.descendant(of: barFinder, matching: find.byType(Stack));
    for (final s in tester.widgetList<Stack>(stackFinder)) {
      expect(s.clipBehavior, Clip.hardEdge);
    }

    final pillFinder = find.descendant(
      of: barFinder,
      matching: find.byWidgetPredicate((w) => w is Positioned && w.width != null),
    );
    final trackSize = tester.getSize(
      find.descendant(of: barFinder, matching: find.byType(LayoutBuilder)).first,
    );

    final g = await tester.startGesture(tester.getCenter(find.text('Első')));
    await tester.pump(const Duration(milliseconds: 110));
    await g.moveBy(const Offset(-220, -60));
    await tester.pump(const Duration(milliseconds: 64));

    var pill = tester.widget<Positioned>(pillFinder);
    expect(pill.left!, greaterThanOrEqualTo(0.0));
    expect(pill.top!, greaterThanOrEqualTo(0.0));
    expect(pill.left! + pill.width!, lessThanOrEqualTo(trackSize.width + 0.01));

    await g.moveBy(const Offset(520, 90));
    await tester.pump(const Duration(milliseconds: 64));
    pill = tester.widget<Positioned>(pillFinder);
    expect(pill.left!, greaterThanOrEqualTo(0.0));
    expect(pill.top!, greaterThanOrEqualTo(0.0));
    expect(pill.left! + pill.width!, lessThanOrEqualTo(trackSize.width + 0.01));

    await g.up();
    await tester.pumpAndSettle();
  });
}
