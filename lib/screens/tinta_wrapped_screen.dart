import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../services/tinta_wrapped_service.dart';
import '../services/token_storage_service.dart';
import '../utils/uwu_helper.dart';
import '../widgets/animation_helpers.dart';
import '../widgets/glass_card.dart';
import '../widgets/tinta_toast.dart';

/// Full-screen Spotify-Wrapped-style interactive story experience for both
/// `Félévi Wrapped` and `Év végi Wrapped`, featuring tap left/right navigation,
/// animated top progress bars, kinetic OLED typography, and PNG summary export.
class TintaWrappedScreen extends StatefulWidget {
  final TintaWrappedStats stats;
  final UserProfilePrefs prefs;

  const TintaWrappedScreen({
    super.key,
    required this.stats,
    required this.prefs,
  });

  @override
  State<TintaWrappedScreen> createState() => _TintaWrappedScreenState();
}

class _TintaWrappedScreenState extends State<TintaWrappedScreen>
    with TickerProviderStateMixin {
  static const int _slideCount = 6;
  static const Duration _slideDuration = Duration(milliseconds: 6500);

  int _currentSlide = 0;
  bool _isSharing = false;
  final GlobalKey _summaryCardKey = GlobalKey();

  late final AnimationController _progressCtrl = AnimationController(
    vsync: this,
    duration: _slideDuration,
  )..addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        if (_currentSlide < _slideCount - 1) {
          _goToSlide(_currentSlide + 1);
        }
      }
    });

  static const List<List<Color>> _slidePalettes = <List<Color>>[
    <Color>[Color(0xFF06B6D4), Color(0xFF3B82F6)], // Intro
    <Color>[Color(0xFF10B981), Color(0xFF22C55E)], // Best & Most Improved
    <Color>[Color(0xFFF97316), Color(0xFFEC4899)], // Distribution & Streak
    <Color>[Color(0xFF38BDF8), Color(0xFF818CF8)], // Attendance & Punctuality
    <Color>[Color(0xFFA855F7), Color(0xFFF43F5E)], // Fun Highlights
    <Color>[Color(0xFF0EA5E9), Color(0xFF6366F1)], // Shareable Summary
  ];

  @override
  void initState() {
    super.initState();
    _progressCtrl.forward(from: 0.0);
  }

  @override
  void dispose() {
    _progressCtrl.dispose();
    super.dispose();
  }

  void _goToSlide(int index) {
    final clamped = index.clamp(0, _slideCount - 1);
    HapticFeedback.selectionClick();
    setState(() => _currentSlide = clamped);
    if (clamped == _slideCount - 1) {
      _progressCtrl.value = 1.0;
    } else {
      _progressCtrl.forward(from: 0.0);
    }
  }

  void _nextSlide() {
    if (_currentSlide < _slideCount - 1) {
      _goToSlide(_currentSlide + 1);
    }
  }

  void _prevSlide() {
    if (_currentSlide > 0) {
      _goToSlide(_currentSlide - 1);
    } else {
      _progressCtrl.forward(from: 0.0);
    }
  }

  Future<void> _exportAndShareSummaryCard() async {
    if (_isSharing) return;
    HapticFeedback.mediumImpact();
    setState(() => _isSharing = true);
    try {
      final boundary = _summaryCardKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary == null) {
        if (mounted) {
          TintaToast.error(context, 'Nem sikerült elmenteni a kártyát.');
        }
        return;
      }
      final image = await boundary.toImage(pixelRatio: 3.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (byteData == null) {
        if (mounted) {
          TintaToast.error(context, 'Hiba történt a kép generálásakor.');
        }
        return;
      }
      final bytes = byteData.buffer.asUint8List();
      final ts = DateTime.now().millisecondsSinceEpoch;
      final ok = await TintaWrappedService.shareSummaryCardPng(
        bytes,
        fileName: 'tinta_wrapped_${widget.stats.period.key}_$ts.png',
        shareText:
            '${widget.stats.period.title} (${widget.stats.schoolYearLabel}) • Tinta Napló',
      );
      if (!mounted) return;
      if (ok) {
        TintaToast.success(context, 'Wrapped kártya készen áll a megosztásra!');
      } else {
        TintaToast.info(
          context,
          'A megosztás ezen az eszközön nem támogatott.',
        );
      }
    } catch (_) {
      if (mounted) {
        TintaToast.error(context, 'Sikertelen kép-exportálás.');
      }
    } finally {
      if (mounted) {
        setState(() => _isSharing = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = _slidePalettes[_currentSlide];
    final topPad = MediaQuery.paddingOf(context).top;
    final bottomPad = MediaQuery.paddingOf(context).bottom;
    final uwuOn = widget.prefs.uwuModeEnabled;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        key: const ValueKey<String>('tinta-wrapped-screen'),
        backgroundColor: const Color(0xFF05070C),
        body: Stack(
          fit: StackFit.expand,
          children: [
            // Animated OLED ambient radial background matching the current slide
            AnimatedContainer(
              duration: const Duration(milliseconds: 520),
              curve: Curves.easeOutCubic,
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(-0.55, -0.45),
                  radius: 1.25,
                  colors: [
                    palette[0].withValues(alpha: 0.34),
                    palette[1].withValues(alpha: 0.16),
                    const Color(0xFF05070C),
                  ],
                  stops: const [0.0, 0.45, 1.0],
                ),
              ),
            ),

            // Left/Right tap navigation + long-press pause gesture surface
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onLongPressStart: (_) => _progressCtrl.stop(canceled: false),
              onLongPressEnd: (_) {
                if (_currentSlide < _slideCount - 1) {
                  _progressCtrl.forward();
                }
              },
              onTapUp: (details) {
                final width = MediaQuery.sizeOf(context).width;
                if (details.localPosition.dx < width * 0.34) {
                  _prevSlide();
                } else {
                  _nextSlide();
                }
              },
              child: SafeArea(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    22,
                    12,
                    22,
                    bottomPad > 0 ? 14 : 24,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Animated story progress bars
                      Row(
                        children: [
                          for (int i = 0; i < _slideCount; i++) ...[
                            if (i > 0) const SizedBox(width: 5),
                            Expanded(
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(999),
                                child: SizedBox(
                                  height: 3.5,
                                  child: AnimatedBuilder(
                                    animation: _progressCtrl,
                                    builder: (_, __) {
                                      final val = i < _currentSlide
                                          ? 1.0
                                          : (i == _currentSlide
                                              ? _progressCtrl.value
                                              : 0.0);
                                      return LinearProgressIndicator(
                                        value: val,
                                        backgroundColor: Colors.white
                                            .withValues(alpha: 0.22),
                                        valueColor:
                                            const AlwaysStoppedAnimation<Color>(
                                          Colors.white,
                                        ),
                                      );
                                    },
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 14),
                      // Header bar
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.20),
                              ),
                            ),
                            child: Text(
                              '${widget.stats.period.badge} • ${widget.stats.schoolYearLabel}',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.9,
                              ),
                            ),
                          ),
                          if (widget.stats.isFallbackDemoData) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF59E0B)
                                    .withValues(alpha: 0.22),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: const Text(
                                'ELŐNÉZET',
                                style: TextStyle(
                                  color: Color(0xFFFBBF24),
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ],
                          const Spacer(),
                          IconButton(
                            key: const ValueKey<String>('tinta-wrapped-close'),
                            onPressed: () => Navigator.of(context).pop(),
                            icon: const Icon(
                              Icons.close_rounded,
                              color: Colors.white,
                            ),
                            tooltip: uwuLabel('Bezárás', enabled: uwuOn),
                          ),
                        ],
                      ),

                      // Slide content with smooth kinetic transition
                      Expanded(
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 380),
                          switchInCurve: Curves.easeOutCubic,
                          switchOutCurve: Curves.easeInCubic,
                          transitionBuilder: (child, anim) {
                            return FadeTransition(
                              opacity: anim,
                              child: SlideTransition(
                                position: Tween<Offset>(
                                  begin: const Offset(0.0, 0.05),
                                  end: Offset.zero,
                                ).animate(anim),
                                child: child,
                              ),
                            );
                          },
                          child: KeyedSubtree(
                            key: ValueKey<int>(_currentSlide),
                            child: _buildSlide(_currentSlide, palette),
                          ),
                        ),
                      ),

                      // Footer navigation hint
                      if (_currentSlide < _slideCount - 1)
                        Padding(
                          padding: EdgeInsets.only(top: topPad > 0 ? 6 : 8),
                          child: Text(
                            uwuLabel(
                              'Koppints jobbra a folytatáshoz • Tartsd lenyomva a szüneteltetéshez',
                              enabled: uwuOn,
                            ),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.45),
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSlide(int idx, List<Color> palette) {
    final s = widget.stats;
    final uwuOn = widget.prefs.uwuModeEnabled;
    switch (idx) {
      case 0:
        return _buildIntroSlide(s, palette, uwuOn);
      case 1:
        return _buildSubjectsSlide(s, palette, uwuOn);
      case 2:
        return _buildDistributionAndStreakSlide(s, palette, uwuOn);
      case 3:
        return _buildAttendanceSlide(s, palette, uwuOn);
      case 4:
        return _buildFunHighlightsSlide(s, palette, uwuOn);
      default:
        return _buildSummaryShareSlide(s, palette, uwuOn);
    }
  }

  // Slide 1: Intro — Total grades received this term/year
  Widget _buildIntroSlide(
    TintaWrappedStats s,
    List<Color> palette,
    bool uwuOn,
  ) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          uwuLabel('Szia, ${s.studentName}!', enabled: uwuOn),
          style: TextStyle(
            color: palette[0],
            fontSize: 18,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.2,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          uwuLabel(s.period.title, enabled: uwuOn),
          style: const TextStyle(
            color: Colors.white,
            fontSize: 38,
            fontWeight: FontWeight.w900,
            height: 1.05,
            letterSpacing: -1.1,
          ),
        ),
        const SizedBox(height: 28),
        Text(
          uwuLabel('Összesen ennyi jegyet gyűjtöttél:', enabled: uwuOn),
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.72),
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        TweenAnimationBuilder<double>(
          tween: Tween<double>(begin: 0, end: s.totalGradesCount.toDouble()),
          duration: const Duration(milliseconds: 900),
          curve: Curves.easeOutCubic,
          builder: (_, val, __) => Text(
            '${val.round()}',
            style: TextStyle(
              color: palette[0],
              fontSize: 82,
              fontWeight: FontWeight.w900,
              height: 1.0,
              letterSpacing: -2.0,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
        if (s.overallAverage != null) ...[
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
            ),
            child: Text(
              uwuLabel(
                'Összesített átlagod: ${s.overallAverage!.toStringAsFixed(2).replaceAll('.', ',')}',
                enabled: uwuOn,
              ),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ],
    );
  }

  // Slide 2: Best & Most Improved Subject
  Widget _buildSubjectsSlide(
    TintaWrappedStats s,
    List<Color> palette,
    bool uwuOn,
  ) {
    final deltaStr = s.mostImprovedDelta >= 0
        ? '+${s.mostImprovedDelta.toStringAsFixed(2).replaceAll('.', ',')}'
        : s.mostImprovedDelta.toStringAsFixed(2).replaceAll('.', ',');

    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          uwuLabel('A CSÚCSTANTÁRGYAID', enabled: uwuOn),
          style: TextStyle(
            color: palette[0],
            fontSize: 13,
            fontWeight: FontWeight.w900,
            letterSpacing: 1.4,
          ),
        ),
        const SizedBox(height: 18),
        _WrappedGlassTile(
          accent: palette[0],
          icon: Icons.workspace_premium_rounded,
          eyebrow: uwuLabel('Legjobb tantárgyad', enabled: uwuOn),
          headline: s.bestSubjectName,
          detail: s.bestSubjectAverage != null
              ? 'Átlag: ${s.bestSubjectAverage!.toStringAsFixed(2).replaceAll('.', ',')}'
              : 'Nincs elég adat',
        ),
        const SizedBox(height: 16),
        _WrappedGlassTile(
          accent: const Color(0xFF38BDF8),
          icon: Icons.trending_up_rounded,
          eyebrow: uwuLabel('Legnagyobb fejlődés', enabled: uwuOn),
          headline: s.mostImprovedSubjectName,
          detail: (s.mostImprovedStartAvg != null && s.mostImprovedEndAvg != null)
              ? '${s.mostImprovedStartAvg!.toStringAsFixed(2).replaceAll('.', ',')} → ${s.mostImprovedEndAvg!.toStringAsFixed(2).replaceAll('.', ',')} ($deltaStr)'
              : 'Stabil teljesítmény',
        ),
      ],
    );
  }

  // Slide 3: Grade Distribution & Highest Streak
  Widget _buildDistributionAndStreakSlide(
    TintaWrappedStats s,
    List<Color> palette,
    bool uwuOn,
  ) {
    final maxCount = [
      for (int g = 5; g >= 1; g--) s.gradeCounts[g] ?? 0,
    ].fold<int>(1, (a, b) => a > b ? a : b);

    const gradeColors = <int, Color>{
      5: Color(0xFF22C55E),
      4: Color(0xFF38BDF8),
      3: Color(0xFFF59E0B),
      2: Color(0xFFF97316),
      1: Color(0xFFEF4444),
    };

    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          uwuLabel('JEGYELOSZLÁS & SZÉRIA', enabled: uwuOn),
          style: TextStyle(
            color: palette[0],
            fontSize: 13,
            fontWeight: FontWeight.w900,
            letterSpacing: 1.4,
          ),
        ),
        const SizedBox(height: 16),
        for (int grade = 5; grade >= 1; grade--) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              children: [
                SizedBox(
                  width: 24,
                  child: Text(
                    '$grade',
                    style: TextStyle(
                      color: gradeColors[grade],
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: Container(
                      height: 18,
                      color: Colors.white.withValues(alpha: 0.08),
                      alignment: Alignment.centerLeft,
                      child: FractionallySizedBox(
                        widthFactor:
                            ((s.gradeCounts[grade] ?? 0) / maxCount)
                                .clamp(0.03, 1.0),
                        child: Container(
                          decoration: BoxDecoration(
                            color: gradeColors[grade],
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  width: 34,
                  child: Text(
                    '${s.gradeCounts[grade] ?? 0}',
                    textAlign: TextAlign.right,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 18),
        _WrappedGlassTile(
          accent: const Color(0xFFF97316),
          icon: Icons.local_fire_department_rounded,
          eyebrow: uwuLabel('Legnagyobb szériád', enabled: uwuOn),
          headline: '${s.highestStreak} jegy zsinórban',
          detail: uwuLabel(
            'Elérhető Szériamentő: ${s.availableFreezes} db',
            enabled: uwuOn,
          ),
        ),
      ],
    );
  }

  // Slide 4: Attendance / Punctuality
  Widget _buildAttendanceSlide(
    TintaWrappedStats s,
    List<Color> palette,
    bool uwuOn,
  ) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          uwuLabel('JELENLÉT & PONTOSSÁG', enabled: uwuOn),
          style: TextStyle(
            color: palette[0],
            fontSize: 13,
            fontWeight: FontWeight.w900,
            letterSpacing: 1.4,
          ),
        ),
        const SizedBox(height: 16),
        Text(
          '~${s.estimatedTotalLessons}',
          style: const TextStyle(
            color: Colors.white,
            fontSize: 64,
            fontWeight: FontWeight.w900,
            height: 1.0,
            letterSpacing: -1.6,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
        Text(
          uwuLabel('tanórán vettél részt ebben az időszakban', enabled: uwuOn),
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.72),
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 22),
        Row(
          children: [
            Expanded(
              child: _WrappedMiniStat(
                value: '${s.flawlessWeeks}',
                label: uwuLabel('Hibátlan hét', enabled: uwuOn),
                color: const Color(0xFF38BDF8),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _WrappedMiniStat(
                value: '${s.lateMinutes} p',
                label: uwuLabel('Összes késés', enabled: uwuOn),
                color: const Color(0xFFF59E0B),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _WrappedMiniStat(
                value: '${s.missedHours} óra',
                label: uwuLabel('Hiányzás', enabled: uwuOn),
                color: const Color(0xFFEC4899),
              ),
            ),
          ],
        ),
      ],
    );
  }

  // Slide 5: Fun Highlights
  Widget _buildFunHighlightsSlide(
    TintaWrappedStats s,
    List<Color> palette,
    bool uwuOn,
  ) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          uwuLabel('ÉRDEKESSÉGEK', enabled: uwuOn),
          style: TextStyle(
            color: palette[0],
            fontSize: 13,
            fontWeight: FontWeight.w900,
            letterSpacing: 1.4,
          ),
        ),
        const SizedBox(height: 16),
        _WrappedGlassTile(
          accent: palette[0],
          icon: Icons.calendar_month_rounded,
          eyebrow: uwuLabel('Legpörgősebb hónapod & napod', enabled: uwuOn),
          headline: '${s.busiestMonthLabel} • ${s.busiestWeekdayLabel}',
          detail: uwuLabel(
            '${s.busiestMonthGradesCount} jegy a hónapban, ${s.busiestWeekdayGradesCount} jegy ezen a napon',
            enabled: uwuOn,
          ),
        ),
        const SizedBox(height: 12),
        _WrappedGlassTile(
          accent: palette[1],
          icon: Icons.record_voice_over_rounded,
          eyebrow: uwuLabel('Legaktívabb tanárod', enabled: uwuOn),
          headline: s.mostActiveTeacherName,
          detail: uwuLabel(
            '${s.mostActiveTeacherGradesCount} osztályzatot rögzített',
            enabled: uwuOn,
          ),
        ),
        const SizedBox(height: 12),
        _WrappedGlassTile(
          accent: const Color(0xFF38BDF8),
          icon: Icons.menu_book_rounded,
          eyebrow: uwuLabel('Legtöbb jegy egy tárgyból', enabled: uwuOn),
          headline: s.mostActiveSubjectName,
          detail: uwuLabel(
            '${s.mostActiveSubjectGradesCount} db jegy összesen',
            enabled: uwuOn,
          ),
        ),
      ],
    );
  }

  // Slide 6: Final Shareable Summary Card
  Widget _buildSummaryShareSlide(
    TintaWrappedStats s,
    List<Color> palette,
    bool uwuOn,
  ) {
    final avgText = s.overallAverage != null
        ? s.overallAverage!.toStringAsFixed(2).replaceAll('.', ',')
        : '—';

    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RepaintBoundary(
          key: _summaryCardKey,
          child: Container(
            key: const ValueKey<String>('tinta-wrapped-summary-card'),
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(28),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  palette[0].withValues(alpha: 0.34),
                  const Color(0xFF0C101B),
                  palette[1].withValues(alpha: 0.28),
                ],
              ),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.22),
                width: 1.2,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      'TINTA WRAPPED',
                      style: TextStyle(
                        color: palette[0],
                        fontSize: 12,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.5,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      s.schoolYearLabel,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.72),
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  '${s.studentName} • ${s.period.title}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: _WrappedMiniStat(
                        value: avgText,
                        label: 'Átlag',
                        color: const Color(0xFF22C55E),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _WrappedMiniStat(
                        value: '${s.totalGradesCount}',
                        label: 'Jegy',
                        color: palette[0],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _WrappedMiniStat(
                        value: '🔥 ${s.highestStreak}',
                        label: 'Max széria',
                        color: const Color(0xFFF97316),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _SummaryDetailRow(
                  label: 'Legjobb tárgy',
                  value: s.bestSubjectAverage != null
                      ? '${s.bestSubjectName} (${s.bestSubjectAverage!.toStringAsFixed(2).replaceAll('.', ',')})'
                      : s.bestSubjectName,
                ),
                const SizedBox(height: 6),
                _SummaryDetailRow(
                  label: 'Ötösök száma',
                  value: '${s.fivesCount} db',
                ),
                const SizedBox(height: 6),
                _SummaryDetailRow(
                  label: 'Hibátlan hetek',
                  value: '${s.flawlessWeeks} hét',
                ),
                const SizedBox(height: 14),
                Text(
                  'Készült a Tinta Naplóban',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.45),
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 18),
        TactileBounce(
          key: const ValueKey<String>('tinta-wrapped-share-btn'),
          pressedScale: 0.96,
          onTap: _isSharing ? null : _exportAndShareSummaryCard,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 15),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              gradient: LinearGradient(colors: palette),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (_isSharing)
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      color: Colors.white,
                    ),
                  )
                else
                  const Icon(Icons.ios_share_rounded,
                      color: Colors.white, size: 19),
                const SizedBox(width: 8),
                Text(
                  uwuLabel(
                    _isSharing ? 'Exportálás...' : 'Megosztás képként',
                    enabled: uwuOn,
                  ),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Subtle seasonal banner automatically surfaced on Home during Félév / Év vége.
class TintaWrappedBannerCard extends StatelessWidget {
  final TintaWrappedPeriod period;
  final UserProfilePrefs prefs;
  final VoidCallback onOpen;
  final VoidCallback onDismiss;

  const TintaWrappedBannerCard({
    super.key,
    required this.period,
    required this.prefs,
    required this.onOpen,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final uwuOn = prefs.uwuModeEnabled;

    return TactileBounce(
      key: ValueKey<String>('tinta-wrapped-banner-${period.key}'),
      pressedScale: 0.98,
      onTap: onOpen,
      child: SoftGlassCard(
        prefs: prefs,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        border: Border.all(
          color: scheme.primary.withValues(alpha: 0.45),
          width: 1.2,
        ),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    scheme.primary,
                    const Color(0xFFA855F7),
                  ],
                ),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(
                Icons.auto_awesome_rounded,
                color: Colors.white,
                size: 20,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    uwuLabel('Megérkezett a ${period.title}!', enabled: uwuOn),
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    uwuLabel(period.subtitle, enabled: uwuOn),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurface.withValues(alpha: 0.70),
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              onPressed: onDismiss,
              icon: Icon(
                Icons.close_rounded,
                size: 18,
                color: scheme.onSurface.withValues(alpha: 0.55),
              ),
              visualDensity: VisualDensity.compact,
            ),
          ],
        ),
      ),
    );
  }
}

class _WrappedGlassTile extends StatelessWidget {
  final Color accent;
  final IconData icon;
  final String eyebrow;
  final String headline;
  final String detail;

  const _WrappedGlassTile({
    required this.accent,
    required this.icon,
    required this.eyebrow,
    required this.headline,
    required this.detail,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        color: Colors.white.withValues(alpha: 0.08),
        border: Border.all(color: accent.withValues(alpha: 0.42)),
      ),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(icon, color: accent, size: 24),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  eyebrow.toUpperCase(),
                  style: TextStyle(
                    color: accent,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.9,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  headline,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                    height: 1.15,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  detail,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.72),
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _WrappedMiniStat extends StatelessWidget {
  final String value;
  final String label;
  final Color color;

  const _WrappedMiniStat({
    required this.value,
    required this.label,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        color: Colors.white.withValues(alpha: 0.07),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Column(
        children: [
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: color,
              fontSize: 20,
              fontWeight: FontWeight.w900,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 3),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.72),
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _SummaryDetailRow extends StatelessWidget {
  final String label;
  final String value;

  const _SummaryDetailRow({
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(
          label,
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.65),
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
        const Spacer(),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.right,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ],
    );
  }
}
