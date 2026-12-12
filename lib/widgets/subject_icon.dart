import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Semantic categories for Hungarian school and technical subjects, mapped to
/// crisp minimalist monochrome vector glyphs on a uniform 24x24 grid.
enum SubjectIconKind {
  math,
  literature,
  history,
  foreignLanguage,
  computerScience,
  database,
  networking,
  physics,
  chemistry,
  biology,
  geography,
  pe,
  music,
  art,
  homeroom,
  fallback,
}

/// Normalizes a Hungarian subject or category label to lowercase ASCII tokens
/// so keyword matching is accent-, punctuation-, and case-insensitive.
String normalizeHungarianSubjectText(String? input) {
  if (input == null || input.isEmpty) return '';
  final buffer = StringBuffer();
  final lower = input.toLowerCase();
  for (int i = 0; i < lower.length; i++) {
    final ch = lower[i];
    switch (ch) {
      case 'á':
      case 'à':
      case 'â':
      case 'ä':
        buffer.write('a');
      case 'é':
      case 'è':
      case 'ê':
      case 'ë':
        buffer.write('e');
      case 'í':
      case 'ì':
      case 'î':
      case 'ï':
        buffer.write('i');
      case 'ó':
      case 'ò':
      case 'ô':
      case 'ö':
      case 'ő':
        buffer.write('o');
      case 'ú':
      case 'ù':
      case 'û':
      case 'ü':
      case 'ű':
        buffer.write('u');
      default:
        final code = ch.codeUnitAt(0);
        final isAsciiAlphaNum =
            (code >= 97 && code <= 122) || (code >= 48 && code <= 57);
        buffer.write(isAsciiAlphaNum ? ch : ' ');
    }
  }
  return buffer.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
}

bool _containsAnyPrefix(String padded, List<String> prefixes) {
  for (final p in prefixes) {
    if (padded.contains(' $p')) return true;
  }
  return false;
}

bool _containsAnyWord(String padded, List<String> words) {
  for (final w in words) {
    if (padded.contains(' $w ')) return true;
  }
  return false;
}

/// Resolves a Hungarian subject name (and optional KRÉTA category name) into its
/// matching [SubjectIconKind] using accent-insensitive keyword matching.
SubjectIconKind resolveSubjectIconKind(
  String? subjectName, {
  String? categoryName,
}) {
  final primary = normalizeHungarianSubjectText(subjectName);
  final secondary = normalizeHungarianSubjectText(categoryName);
  final combined = [
    if (primary.isNotEmpty) primary,
    if (secondary.isNotEmpty && secondary != primary) secondary,
  ].join(' ');
  if (combined.isEmpty) return SubjectIconKind.fallback;

  final padded = ' $combined ';

  // 1. Database subjects before generic IT
  if (_containsAnyPrefix(padded, const ['adatbazis', 'dbms']) ||
      _containsAnyWord(padded, const ['sql', 'nosql'])) {
    return SubjectIconKind.database;
  }

  // 2. Networking / telecommunications before generic IT
  if (_containsAnyPrefix(
        padded,
        const ['halozat', 'cisco', 'routing', 'switching', 'telekommunikac'],
      ) ||
      _containsAnyWord(padded, const ['ccna', 'lan', 'wan', 'tcp'])) {
    return SubjectIconKind.networking;
  }

  // 3. Informatics / Programming / IKT / Digital Culture
  if (_containsAnyPrefix(
        padded,
        const [
          'informatik',
          'programoz',
          'szoftver',
          'asztali',
          'webprogramoz',
          'webfejleszt',
          'alkalmazasfejleszt',
          'backend',
          'frontend',
          'digitalis',
          'algoritm',
          'szamitogep',
          'rendszeruzemeltet',
          'kiberbiztonsag',
          'robotika',
          'kodolas',
          'mobilalkalmazas',
          'hardver',
          'operacios rendszer',
        ],
      ) ||
      _containsAnyWord(padded, const ['ikt', 'it', 'web', 'info'])) {
    return SubjectIconKind.computerScience;
  }

  // 4. Mathematics
  if (_containsAnyPrefix(
        padded,
        const [
          'matemat',
          'matek',
          'geometria',
          'algebra',
          'analizis',
          'statisztika',
          'valoszinuseg',
          'szamtan',
        ],
      )) {
    return SubjectIconKind.math;
  }

  // 5. Hungarian language & literature (checked before generic foreign language)
  if (_containsAnyPrefix(
        padded,
        const [
          'magyar',
          'irodalom',
          'nyelvtan',
          'helyesiras',
          'szovegertes',
          'fogalmazas',
          'retorika',
          'olvasas',
          'iras',
        ],
      )) {
    return SubjectIconKind.literature;
  }

  // 6. History & civics
  if (_containsAnyPrefix(
        padded,
        const [
          'tortenel',
          'tarsadalomismeret',
          'allampolgari',
          'honismeret',
          'filozofia',
          'kozgazdasag',
          'gazdasagi',
          'penzugy',
          'vallalkozas',
          'jogi',
        ],
      ) ||
      _containsAnyWord(padded, const ['tori'])) {
    return SubjectIconKind.history;
  }

  // 7. Foreign languages
  if (_containsAnyPrefix(
        padded,
        const [
          'angol',
          'nemet',
          'francia',
          'spanyol',
          'olasz',
          'orosz',
          'latin',
          'kinai',
          'japan',
          'idegen nyelv',
          'masodik nyelv',
          'elso nyelv',
          'szaknyelv',
        ],
      ) ||
      _containsAnyWord(padded, const ['nyelv', 'nyelvek'])) {
    return SubjectIconKind.foreignLanguage;
  }

  // 8. Physics & electronics
  if (_containsAnyPrefix(
        padded,
        const [
          'fizik',
          'elektronik',
          'elektrotechnik',
          'mechanik',
          'villamossag',
          'csillagaszat',
          'gepeszet',
          'automatizal',
        ],
      )) {
    return SubjectIconKind.physics;
  }

  // 9. Chemistry
  if (_containsAnyPrefix(
        padded,
        const ['kemi', 'vegyeszet', 'biokemia'],
      )) {
    return SubjectIconKind.chemistry;
  }

  // 10. Biology & nature / environmental science
  if (_containsAnyPrefix(
        padded,
        const [
          'biolog',
          'kornyezet',
          'termeszet',
          'egeszsegtan',
          'anatomia',
          'embertan',
          'okologia',
          'novenytan',
          'allattan',
        ],
      )) {
    return SubjectIconKind.biology;
  }

  // 11. Geography
  if (_containsAnyPrefix(
        padded,
        const ['foldrajz', 'geograf', 'terkepeszet'],
      )) {
    return SubjectIconKind.geography;
  }

  // 12. Physical education / sports
  if (_containsAnyPrefix(
        padded,
        const ['testnevel', 'sport', 'torna', 'uszas', 'mozgas', 'atletika'],
      ) ||
      _containsAnyWord(padded, const ['tesi', 'tn'])) {
    return SubjectIconKind.pe;
  }

  // 13. Music
  if (_containsAnyPrefix(
        padded,
        const ['enek', 'zene', 'szolfezs', 'hangszer', 'karol'],
      )) {
    return SubjectIconKind.music;
  }

  // 14. Art & visual culture
  if (_containsAnyPrefix(
        padded,
        const [
          'rajz',
          'vizualis',
          'muveszet',
          'festeszet',
          'grafik',
          'technika',
          'tervezes',
          'drama',
          'szinhaz',
          'media',
          'filmmuveszet',
          'tanc',
          'design',
        ],
      )) {
    return SubjectIconKind.art;
  }

  // 15. Homeroom / ethics / religious studies
  if (_containsAnyPrefix(
        padded,
        const [
          'osztalyfonok',
          'etika',
          'erkolcstan',
          'hittan',
          'hit es erkolcs',
          'vallas',
          'kozosseg',
          'eletvitel',
        ],
      ) ||
      _containsAnyWord(padded, const ['ofo'])) {
    return SubjectIconKind.homeroom;
  }

  return SubjectIconKind.fallback;
}

/// Crisp minimalist monochrome vector icon on a 24x24 viewBox with uniform
/// 1.8px stroke width, rounded caps/joins, and `ColorFilter.mode(..., srcIn)`
/// monochrome tinting so it adapts seamlessly to OLED, Light, and Christmas UI.
class SubjectIcon extends StatelessWidget {
  final SubjectIconKind kind;
  final double size;
  final Color color;
  final double strokeWidth;

  const SubjectIcon({
    super.key,
    required this.kind,
    this.size = 20.0,
    this.color = const Color(0xFFF1F3F5),
    this.strokeWidth = 1.8,
  });

  factory SubjectIcon.forSubject(
    String? subjectName, {
    Key? key,
    String? categoryName,
    double size = 20.0,
    Color color = const Color(0xFFF1F3F5),
    double strokeWidth = 1.8,
  }) {
    return SubjectIcon(
      key: key,
      kind: resolveSubjectIconKind(subjectName, categoryName: categoryName),
      size: size,
      color: color,
      strokeWidth: strokeWidth,
    );
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: ColorFiltered(
        colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
        child: CustomPaint(
          size: Size.square(size),
          painter: _SubjectVectorPainter(
            kind: kind,
            strokeWidth: strokeWidth,
          ),
        ),
      ),
    );
  }
}

/// Elevated neutral monochrome squircle badge housing a matching [SubjectIcon].
///
/// Uses a proportional corner radius (`size * 0.30`) and icon-to-box ratio
/// (`size * 0.50`) so Hero transitions between feed cards (`40px`) and detail
/// popup headers (`48px`) interpolate cleanly without shape or scale jumps.
class SubjectIconBadge extends StatelessWidget {
  static const Color darkSurfaceColor = Color(0xFF222429);
  static const Color darkGlyphColor = Color(0xFFF1F3F5);
  static const Color lightSurfaceColor = Color(0xFFEEF1F5);
  static const Color lightGlyphColor = Color(0xFF181A1F);

  final String? subjectName;
  final String? categoryName;
  final SubjectIconKind? kindOverride;
  final double size;
  final double? iconSize;
  final BorderRadius? borderRadius;
  final Color? backgroundColor;
  final Color? glyphColor;
  final Color? borderColor;
  final bool circular;
  final bool showBorder;

  const SubjectIconBadge({
    super.key,
    this.subjectName,
    this.categoryName,
    this.kindOverride,
    this.size = 40.0,
    this.iconSize,
    this.borderRadius,
    this.backgroundColor,
    this.glyphColor,
    this.borderColor,
    this.circular = false,
    this.showBorder = true,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final resolvedBg =
        backgroundColor ?? (isDark ? darkSurfaceColor : lightSurfaceColor);
    final resolvedGlyph =
        glyphColor ?? (isDark ? darkGlyphColor : lightGlyphColor);
    final resolvedBorder = borderColor ??
        (isDark
            ? Colors.white.withValues(alpha: 0.08)
            : Colors.black.withValues(alpha: 0.06));
    final resolvedRadius = circular
        ? BorderRadius.circular(size)
        : (borderRadius ?? BorderRadius.circular(size * 0.30));
    final resolvedIconSize = iconSize ?? (size * (circular ? 0.54 : 0.50));
    final kind = kindOverride ??
        resolveSubjectIconKind(subjectName, categoryName: categoryName);

    return Material(
      type: MaterialType.transparency,
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: resolvedBg,
          borderRadius: circular ? null : resolvedRadius,
          shape: circular ? BoxShape.circle : BoxShape.rectangle,
          border: showBorder
              ? Border.all(color: resolvedBorder, width: 1.0)
              : null,
        ),
        child: SubjectIcon(
          kind: kind,
          size: resolvedIconSize,
          color: resolvedGlyph,
        ),
      ),
    );
  }
}

class _SubjectVectorPainter extends CustomPainter {
  final SubjectIconKind kind;
  final double strokeWidth;

  const _SubjectVectorPainter({
    required this.kind,
    required this.strokeWidth,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final scale = math.min(size.width, size.height) / 24.0;
    canvas.save();
    canvas.translate(
      (size.width - 24.0 * scale) * 0.5,
      (size.height - 24.0 * scale) * 0.5,
    );
    canvas.scale(scale, scale);

    final stroke = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;

    final fill = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    switch (kind) {
      case SubjectIconKind.math:
        _paintMath(canvas, stroke);
      case SubjectIconKind.literature:
        _paintLiterature(canvas, stroke);
      case SubjectIconKind.history:
        _paintHistory(canvas, stroke);
      case SubjectIconKind.foreignLanguage:
        _paintForeignLanguage(canvas, stroke);
      case SubjectIconKind.computerScience:
        _paintComputerScience(canvas, stroke);
      case SubjectIconKind.database:
        _paintDatabase(canvas, stroke);
      case SubjectIconKind.networking:
        _paintNetworking(canvas, stroke);
      case SubjectIconKind.physics:
        _paintPhysics(canvas, stroke, fill);
      case SubjectIconKind.chemistry:
        _paintChemistry(canvas, stroke);
      case SubjectIconKind.biology:
        _paintBiology(canvas, stroke);
      case SubjectIconKind.geography:
        _paintGeography(canvas, stroke);
      case SubjectIconKind.pe:
        _paintPe(canvas, stroke, fill);
      case SubjectIconKind.music:
        _paintMusic(canvas, stroke);
      case SubjectIconKind.art:
        _paintArt(canvas, stroke, fill);
      case SubjectIconKind.homeroom:
        _paintHomeroom(canvas, stroke);
      case SubjectIconKind.fallback:
        _paintFallback(canvas, stroke);
    }

    canvas.restore();
  }

  /// Minimalist pi symbol on 24x24 grid.
  void _paintMath(Canvas canvas, Paint stroke) {
    final topBar = Path()
      ..moveTo(4.4, 8.2)
      ..quadraticBezierTo(11.4, 5.8, 19.6, 7.2);
    canvas.drawPath(topBar, stroke);

    final leftLeg = Path()
      ..moveTo(9.0, 7.2)
      ..quadraticBezierTo(8.8, 13.8, 7.0, 18.8);
    canvas.drawPath(leftLeg, stroke);

    final rightLeg = Path()
      ..moveTo(15.2, 6.8)
      ..lineTo(15.2, 16.4)
      ..quadraticBezierTo(15.2, 18.8, 17.5, 18.8)
      ..quadraticBezierTo(18.8, 18.8, 19.3, 17.7);
    canvas.drawPath(rightLeg, stroke);
  }

  /// Open book.
  void _paintLiterature(Canvas canvas, Paint stroke) {
    canvas.drawLine(const Offset(12.0, 6.6), const Offset(12.0, 19.0), stroke);

    final leftPage = Path()
      ..moveTo(12.0, 6.6)
      ..cubicTo(10.2, 5.2, 7.0, 4.8, 3.8, 5.6)
      ..lineTo(3.8, 17.8)
      ..cubicTo(7.0, 17.0, 10.2, 17.4, 12.0, 19.0);
    canvas.drawPath(leftPage, stroke);

    final rightPage = Path()
      ..moveTo(12.0, 6.6)
      ..cubicTo(13.8, 5.2, 17.0, 4.8, 20.2, 5.6)
      ..lineTo(20.2, 17.8)
      ..cubicTo(17.0, 17.0, 13.8, 17.4, 12.0, 19.0);
    canvas.drawPath(rightPage, stroke);
  }

  /// Classical temple facade with pediment and 3 pillars.
  void _paintHistory(Canvas canvas, Paint stroke) {
    final pediment = Path()
      ..moveTo(3.8, 8.4)
      ..lineTo(12.0, 3.8)
      ..lineTo(20.2, 8.4)
      ..close();
    canvas.drawPath(pediment, stroke);

    canvas.drawLine(const Offset(6.8, 8.6), const Offset(6.8, 17.0), stroke);
    canvas.drawLine(const Offset(12.0, 8.6), const Offset(12.0, 17.0), stroke);
    canvas.drawLine(const Offset(17.2, 8.6), const Offset(17.2, 17.0), stroke);

    canvas.drawLine(const Offset(4.8, 17.2), const Offset(19.2, 17.2), stroke);
    canvas.drawLine(const Offset(3.6, 20.0), const Offset(20.4, 20.0), stroke);
  }

  /// Clean speech bubble with language lines.
  void _paintForeignLanguage(Canvas canvas, Paint stroke) {
    final bubble = Path()
      ..moveTo(7.2, 4.6)
      ..lineTo(16.8, 4.6)
      ..quadraticBezierTo(20.2, 4.6, 20.2, 8.0)
      ..lineTo(20.2, 13.0)
      ..quadraticBezierTo(20.2, 16.4, 16.8, 16.4)
      ..lineTo(10.6, 16.4)
      ..lineTo(6.0, 19.8)
      ..lineTo(6.8, 16.4)
      ..quadraticBezierTo(3.8, 16.2, 3.8, 13.0)
      ..lineTo(3.8, 8.0)
      ..quadraticBezierTo(3.8, 4.6, 7.2, 4.6)
      ..close();
    canvas.drawPath(bubble, stroke);

    canvas.drawLine(const Offset(7.8, 9.2), const Offset(16.2, 9.2), stroke);
    canvas.drawLine(const Offset(7.8, 12.4), const Offset(13.4, 12.4), stroke);
  }

  /// Minimalist terminal prompt (`>_`).
  void _paintComputerScience(Canvas canvas, Paint stroke) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTRB(3.4, 4.8, 20.6, 19.2),
        const Radius.circular(3.2),
      ),
      stroke,
    );
    final chevron = Path()
      ..moveTo(7.2, 9.6)
      ..lineTo(10.2, 12.0)
      ..lineTo(7.2, 14.4);
    canvas.drawPath(chevron, stroke);
    canvas.drawLine(const Offset(12.6, 14.4), const Offset(16.8, 14.4), stroke);
  }

  /// Three-tiered database cylinder.
  void _paintDatabase(Canvas canvas, Paint stroke) {
    canvas.drawOval(const Rect.fromLTRB(4.6, 3.8, 19.4, 9.0), stroke);
    canvas.drawLine(const Offset(4.6, 6.4), const Offset(4.6, 17.6), stroke);
    canvas.drawLine(const Offset(19.4, 6.4), const Offset(19.4, 17.6), stroke);
    canvas.drawArc(
      const Rect.fromLTRB(4.6, 9.4, 19.4, 14.6),
      0.0,
      math.pi,
      false,
      stroke,
    );
    canvas.drawArc(
      const Rect.fromLTRB(4.6, 15.0, 19.4, 20.2),
      0.0,
      math.pi,
      false,
      stroke,
    );
  }

  /// Connected network nodes.
  void _paintNetworking(Canvas canvas, Paint stroke) {
    const top = Offset(12.0, 5.8);
    const left = Offset(5.8, 17.6);
    const right = Offset(18.2, 17.6);
    const r = 2.4;

    canvas.drawCircle(top, r, stroke);
    canvas.drawCircle(left, r, stroke);
    canvas.drawCircle(right, r, stroke);

    void drawLink(Offset a, Offset b) {
      final dir = b - a;
      final dist = dir.distance;
      if (dist <= r * 2.1) return;
      final unit = dir / dist;
      canvas.drawLine(a + unit * r, b - unit * r, stroke);
    }

    drawLink(top, left);
    drawLink(top, right);
    drawLink(left, right);
  }

  /// Atom with two tilted orbits and nucleus.
  void _paintPhysics(Canvas canvas, Paint stroke, Paint fill) {
    const orbit = Rect.fromLTRB(-9.0, -3.6, 9.0, 3.6);
    canvas.save();
    canvas.translate(12.0, 12.0);
    canvas.rotate(math.pi / 4.0);
    canvas.drawOval(orbit, stroke);
    canvas.rotate(-math.pi / 2.0);
    canvas.drawOval(orbit, stroke);
    canvas.restore();
    canvas.drawCircle(const Offset(12.0, 12.0), 1.5, fill);
  }

  /// Erlenmeyer flask with meniscus.
  void _paintChemistry(Canvas canvas, Paint stroke) {
    canvas.drawLine(const Offset(8.8, 3.8), const Offset(15.2, 3.8), stroke);
    final flask = Path()
      ..moveTo(9.8, 3.8)
      ..lineTo(9.8, 9.2)
      ..lineTo(5.0, 17.6)
      ..quadraticBezierTo(4.3, 19.8, 6.7, 19.8)
      ..lineTo(17.3, 19.8)
      ..quadraticBezierTo(19.7, 19.8, 19.0, 17.6)
      ..lineTo(14.2, 9.2)
      ..lineTo(14.2, 3.8);
    canvas.drawPath(flask, stroke);
    canvas.drawLine(const Offset(7.3, 14.8), const Offset(16.7, 14.8), stroke);
  }

  /// Minimalist botanical leaf with central vein.
  void _paintBiology(Canvas canvas, Paint stroke) {
    final leaf = Path()
      ..moveTo(5.8, 18.2)
      ..cubicTo(4.2, 11.8, 8.6, 5.2, 19.2, 4.8)
      ..cubicTo(18.8, 15.4, 12.2, 19.8, 5.8, 18.2)
      ..close();
    canvas.drawPath(leaf, stroke);
    canvas.drawLine(const Offset(4.2, 19.8), const Offset(13.8, 10.2), stroke);
    canvas.drawLine(const Offset(10.0, 14.0), const Offset(10.0, 10.6), stroke);
  }

  /// Globe with meridian and equator.
  void _paintGeography(Canvas canvas, Paint stroke) {
    canvas.drawCircle(const Offset(12.0, 12.0), 8.2, stroke);
    canvas.drawOval(const Rect.fromLTRB(8.1, 3.8, 15.9, 20.2), stroke);
    canvas.drawLine(const Offset(3.9, 12.0), const Offset(20.1, 12.0), stroke);
  }

  /// Minimalist athletic stopwatch.
  void _paintPe(Canvas canvas, Paint stroke, Paint fill) {
    canvas.drawLine(const Offset(9.6, 3.4), const Offset(14.4, 3.4), stroke);
    canvas.drawLine(const Offset(12.0, 3.4), const Offset(12.0, 5.8), stroke);
    canvas.drawLine(const Offset(17.2, 7.0), const Offset(18.8, 5.4), stroke);
    canvas.drawCircle(const Offset(12.0, 13.2), 7.2, stroke);
    canvas.drawLine(const Offset(12.0, 13.2), const Offset(15.2, 10.2), stroke);
    canvas.drawCircle(const Offset(12.0, 13.2), 1.0, fill);
  }

  /// Beamed pair of eighth notes.
  void _paintMusic(Canvas canvas, Paint stroke) {
    canvas.drawOval(const Rect.fromLTRB(4.6, 15.6, 9.4, 19.4), stroke);
    canvas.drawOval(const Rect.fromLTRB(14.2, 13.8, 19.0, 17.6), stroke);
    final stemsAndBeam = Path()
      ..moveTo(9.4, 17.2)
      ..lineTo(9.4, 6.4)
      ..lineTo(19.0, 4.6)
      ..lineTo(19.0, 15.4);
    canvas.drawPath(stemsAndBeam, stroke);
  }

  /// Artist palette with thumb recess and paint dots.
  void _paintArt(Canvas canvas, Paint stroke, Paint fill) {
    final palette = Path()
      ..moveTo(12.0, 3.8)
      ..cubicTo(17.0, 3.8, 20.4, 7.2, 20.4, 11.4)
      ..cubicTo(20.4, 13.8, 18.8, 14.8, 16.8, 14.8)
      ..cubicTo(15.5, 14.8, 14.8, 15.5, 14.8, 16.6)
      ..cubicTo(14.8, 17.4, 15.2, 18.0, 15.2, 18.6)
      ..cubicTo(15.2, 19.6, 14.0, 20.2, 12.2, 20.2)
      ..cubicTo(7.2, 20.2, 3.6, 16.6, 3.6, 11.8)
      ..cubicTo(3.6, 7.2, 7.4, 3.8, 12.0, 3.8)
      ..close();
    canvas.drawPath(palette, stroke);

    canvas.drawCircle(const Offset(8.2, 10.2), 1.0, fill);
    canvas.drawCircle(const Offset(11.6, 7.6), 1.0, fill);
    canvas.drawCircle(const Offset(15.4, 9.6), 1.0, fill);
  }

  /// Class community / users silhouette for homeroom.
  void _paintHomeroom(Canvas canvas, Paint stroke) {
    canvas.drawCircle(const Offset(9.4, 8.2), 2.8, stroke);
    final primaryShoulders = Path()
      ..moveTo(4.0, 19.2)
      ..cubicTo(4.0, 15.8, 6.4, 14.2, 9.4, 14.2)
      ..cubicTo(12.4, 14.2, 14.8, 15.8, 14.8, 19.2);
    canvas.drawPath(primaryShoulders, stroke);

    final peerHead = Path()
      ..moveTo(15.0, 6.0)
      ..cubicTo(16.8, 6.3, 18.0, 7.6, 18.0, 9.2)
      ..cubicTo(18.0, 10.8, 16.8, 12.0, 15.0, 12.3);
    canvas.drawPath(peerHead, stroke);

    final peerShoulder = Path()
      ..moveTo(16.4, 14.6)
      ..cubicTo(18.5, 15.2, 19.8, 16.8, 19.8, 19.2);
    canvas.drawPath(peerShoulder, stroke);
  }

  /// Clean academic notebook fallback.
  void _paintFallback(Canvas canvas, Paint stroke) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTRB(5.2, 3.8, 18.8, 20.2),
        const Radius.circular(2.4),
      ),
      stroke,
    );
    canvas.drawLine(const Offset(9.0, 3.8), const Offset(9.0, 20.2), stroke);
    canvas.drawLine(const Offset(11.6, 9.0), const Offset(15.8, 9.0), stroke);
    canvas.drawLine(const Offset(11.6, 12.8), const Offset(15.8, 12.8), stroke);
  }

  @override
  bool shouldRepaint(covariant _SubjectVectorPainter oldDelegate) {
    return oldDelegate.kind != kind || oldDelegate.strokeWidth != strokeWidth;
  }
}
