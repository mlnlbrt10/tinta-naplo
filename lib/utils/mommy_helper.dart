import 'dart:convert';

import 'package:crypto/crypto.dart';

/// Intensity tier for Developer Options "Mommy mód".
enum MommyModeTier {
  basic('basic', 'Alap'),
  explicit('explicit', 'Explicit mommy (18+)');

  final String key;
  final String label;

  const MommyModeTier(this.key, this.label);

  static MommyModeTier fromKey(String? raw) {
    if (raw == 'explicit') return MommyModeTier.explicit;
    return MommyModeTier.basic;
  }
}

/// App-wide playful "Mommy mód" copy & reaction engine (mutually exclusive with
/// UwU mód). Supports two selectable tiers:
/// - [MommyModeTier.basic] ("Alap"): affectionate / dommy-mommy voice.
/// - [MommyModeTier.explicit] ("Explicit mommy (18+)"): strictly 18+, bolder,
///   stricter, more dominant, spicy, and punishing persona.
class MommyHelper {
  MommyHelper._();

  /// SHA-256 hex digest required to unlock special mode controls.
  static const String _unlockPinSha256 =
      'cfb397ff965ddb6075e72b031f61f42a6c04cb2ad2de6f14c8ecdcc2514f157d';

  static bool isUnlocked = false;
  static bool isEnabled = false;
  static MommyModeTier activeTier = MommyModeTier.basic;

  static bool get isExplicit =>
      isUnlocked && isEnabled && activeTier == MommyModeTier.explicit;

  /// Returns the lowercase SHA-256 hex digest for [input].
  static String hashPin(String input) =>
      sha256.convert(utf8.encode(input.trim())).toString();

  /// Validates a 6-digit numeric PIN against [_unlockPinSha256] (or
  /// [expectedHashOverride] in tests) using constant-time byte comparison.
  static bool verifyUnlockPin(String input, {String? expectedHashOverride}) {
    final trimmed = input.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(trimmed)) {
      return false;
    }
    final actual = hashPin(trimmed);
    final expected =
        (expectedHashOverride ?? _unlockPinSha256).trim().toLowerCase();
    if (actual.length != expected.length) {
      return false;
    }
    var diff = 0;
    for (int i = 0; i < actual.length; i++) {
      diff |= actual.codeUnitAt(i) ^ expected.codeUnitAt(i);
    }
    return diff == 0;
  }

  static bool _useExplicit(MommyModeTier? tierOverride) =>
      (tierOverride ?? activeTier) == MommyModeTier.explicit;

  /// Time-of-day greeting for `Főoldal`.
  static String greeting(
    String name,
    DateTime now, {
    MommyModeTier? tierOverride,
  }) {
    final clean = name.trim().isEmpty ? 'kicsim' : name.trim();
    final hour = now.toLocal().hour;
    if (_useExplicit(tierOverride)) {
      if (hour >= 4 && hour <= 7) {
        return 'Ébresztő, $clean. Térdre az órarend előtt, Mommy ma nem tűr kifogást 🔥🖤';
      } else if (hour >= 8 && hour <= 17) {
        return 'Jelentkezz, $clean. Mutasd mit hoztál ma, különben Mommy megbüntet ⛓️🔥';
      } else if (hour >= 18 && hour <= 21) {
        return 'Este van, $clean. Gyere ide Mommyhoz elszámolni a mai napoddal 💋🖤';
      } else {
        return 'Még ébren vagy, $clean?! Azonnal tedd le a telefont, mielőtt Mommy elveszi tőled ⛓️🔥';
      }
    }

    if (hour >= 4 && hour <= 7) {
      return 'Jó reggelt, $clean~ Jó fiú vagy, hogy felkeltél Mommy kedvéért 💕';
    } else if (hour >= 8 && hour <= 17) {
      return 'Szia $clean, Mommy büszke rád ma~ 💕';
    } else if (hour >= 18 && hour <= 21) {
      return 'Szép estét, $clean~ Pihenj egyet, Mommy figyel rád ✨';
    } else {
      return 'Késő van már, $clean... Mars aludni Mommy kedvéért~ 🖤';
    }
  }

  /// Hero greeting subtitle when Mommy mód is enabled.
  static String? greetingSubtitle({
    required String? rawSubtitle,
    required bool noMoreLessonsToday,
    MommyModeTier? tierOverride,
  }) {
    if (_useExplicit(tierOverride)) {
      if (noMoreLessonsToday) {
        return 'Mára vége az óráknak. Gyere ide, nézzük meg, jutalmat vagy büntetést kapsz 💋🔥';
      }
      if (rawSubtitle == null || rawSubtitle.trim().isEmpty) {
        return 'Engedelmeskedj, nézd az órarendet és ne okozz csalódást Mommynak ⛓️';
      }
      final lower = rawSubtitle.toLowerCase();
      if (lower.contains('nincs több óra') ||
          lower.contains('vége a tanításnak') ||
          lower.contains('nincs ma órád')) {
        return 'Mára vége az óráknak. Gyere ide, nézzük meg, jutalmat vagy büntetést kapsz 💋🔥';
      }
      if (lower.contains('számonkérés')) {
        return '$rawSubtitle - ha elrontod, este Mommy keményen számonkér rajtad 🔥🖤';
      }
      return '$rawSubtitle • Mommy minden lépésedet figyeli, ne hibázz ⛓️';
    }

    if (noMoreLessonsToday) {
      return 'Ma már nincs több órád, ügyes fiú vagy~ ✨';
    }
    if (rawSubtitle == null || rawSubtitle.trim().isEmpty) {
      return 'Jó fiú vagy, hogy ránéztél az órarendre~ 💕';
    }
    final lower = rawSubtitle.toLowerCase();
    if (lower.contains('nincs több óra') ||
        lower.contains('vége a tanításnak') ||
        lower.contains('nincs ma órád')) {
      return 'Ma már nincs több órád, ügyes fiú vagy~ ✨';
    }
    if (lower.contains('számonkérés')) {
      return '$rawSubtitle, készülj fel ügyesen Mommy kedvéért~ 💖';
    }
    return '$rawSubtitle • Mommy büszke rád~ 💕';
  }

  /// Grade-specific praise & scolding for numeric grades 1-5.
  static String gradeReaction(
    int? numericGrade, {
    MommyModeTier? tierOverride,
  }) {
    if (_useExplicit(tierOverride)) {
      switch (numericGrade) {
        case 5:
          return 'Tökéletes, engedelmes kiskutyám 🔥💋 Ezért az 5-ösért este Mommy külön jutalmat ad...';
        case 4:
          return '4-es? Elfogadható, de Mommy tökéletességet követel tőled. Legközelebb 5-ös legyen, vagy nincs jutalom 💋';
        case 3:
          return '3-as?! Ne játszd az eszed, ez gyenge. Ülj le és magyarázd meg Mommynak, miért nem voltál jobb ⛓️';
        case 2:
          return '2-es?! Megőrültél? Ma este szigorú fegyelmezés lesz, Mommy nagyon dühös rád 🔥🖤';
        case 1:
          return 'EGYES?! Térdre és kérj bocsánatot Mommytól! Ma este nincs kegyelem, kemény büntetést kapsz ⛓️🔥';
        default:
          return 'Mommy leellenőrizte a jegyedet. Remélem nem kell megbüntetnem 💋🖤';
      }
    }

    switch (numericGrade) {
      case 5:
        return 'Good boy~ 💖 Mommy annyira büszke az 5-ösödre!';
      case 4:
        return 'Ügyes fiú, szép 4-es~ 💕';
      case 3:
        return 'Hmm, 3-as... ennél többet tudsz Mommy kedvéért, ugye? 😏';
      case 2:
        return '2-es? Vigyázz, mert Mommy nem lesz elégedett... 🖤';
      case 1:
        return 'Bad boy... 1-es?! Ezt még megbeszéljük, kicsim 🥀';
      default:
        return 'Mommy megnézte az új értékelésed, kicsim~ 💕';
    }
  }

  /// Short grade tag reaction suitable for compact feed cards and subtitles.
  static String shortGradeReaction(
    int? numericGrade, {
    MommyModeTier? tierOverride,
  }) {
    if (_useExplicit(tierOverride)) {
      switch (numericGrade) {
        case 5:
          return 'Engedelmes jó fiú 🔥💋 Jutalmat kapsz Mommytól!';
        case 4:
          return '4-es... legközelebb 5-öst követel Mommy 💋';
        case 3:
          return '3-as?! Gyenge. Magyarázatot kérek ⛓️';
        case 2:
          return '2-es?! Este kemény fegyelmezés lesz 🔥🖤';
        case 1:
          return 'EGYES?! Azonnal térdre, nincs kegyelem ⛓️🔥';
        default:
          return 'Mommy figyel, ne hibázz 💋';
      }
    }

    switch (numericGrade) {
      case 5:
        return 'Good boy~ 💖 Mommy büszke rád!';
      case 4:
        return 'Ügyes fiú, szép 4-es~ 💕';
      case 3:
        return '3-as... ennél többet tudsz Mommy-nak 😏';
      case 2:
        return '2-es? Vigyázz, Mommy figyel... 🖤';
      case 1:
        return 'Bad boy... 1-es?! Megbeszéljük 🥀';
      default:
        return 'Mommy megnézte~ 💕';
    }
  }

  /// Homework status reaction.
  static String homeworkReaction({
    required bool isCompleted,
    MommyModeTier? tierOverride,
  }) {
    if (_useExplicit(tierOverride)) {
      return isCompleted
          ? 'Kész a házi, engedelmesen teljesítetted. Mommy megjutalmaz este 💋🔥'
          : 'Még nincs kész a házi?! Azonnal állj neki, különben Mommy megbüntet ⛓️🔥';
    }
    return isCompleted
        ? 'Kész a házi~ Jó fiú vagy, Mommy büszke rád 💕'
        : 'Csináld meg ügyesen a házit Mommy kedvéért~ ✨';
  }

  /// Exam reaction for inspection popups and cards.
  static String examReaction({MommyModeTier? tierOverride}) {
    if (_useExplicit(tierOverride)) {
      return 'Számonkérés jön. Tanuld meg tökéletesen, ha nem 5-ös lesz, este elszámolsz Mommynak ⛓️🔥';
    }
    return 'Készülj fel rá ügyesen, Mommy büszke lesz rád~ 💖';
  }

  /// Absence reaction based on unexcused count.
  static String absenceReaction(
    int unexcusedCount, {
    MommyModeTier? tierOverride,
  }) {
    if (_useExplicit(tierOverride)) {
      if (unexcusedCount <= 0) {
        return 'Nulla igazolatlan. Szépen engedelmeskedsz Mommynak, pont így szeretem 💋🔥';
      }
      return '$unexcusedCount igazolatlan?! Lógni mertél Mommy engedélye nélkül?! Azonnal intézd el, vagy szigorú büntetés jár ⛓️🔥';
    }
    if (unexcusedCount <= 0) {
      return 'Egyetlen igazolatlanod sincs, minta jó fiú vagy~ 💕';
    }
    return '$unexcusedCount igazolatlan?! Intézd el gyorsan Mommy kedvéért~ 🖤';
  }

  /// Scholarship feedback based on calculated monthly HUF amount.
  static String scholarshipReaction(
    int monthlyAmountFt, {
    double? average,
    MommyModeTier? tierOverride,
  }) {
    if (_useExplicit(tierOverride)) {
      if (monthlyAmountFt >= 42000 || (average != null && average >= 4.5)) {
        return 'Így kell ezt! Teljes odaadás és csúcsátlag, Mommy ma este extra jutalmat ad 🔥💋';
      }
      if (monthlyAmountFt >= 16000 || (average != null && average >= 3.5)) {
        return 'Nem rossz, de Mommy többre tart téged. Húzz bele, ha valódi elismerést akarsz 💋';
      }
      if (monthlyAmountFt > 0) {
        return 'Ennyivel beéred? Mommy keményebb tempót követel tőled ⛓️';
      }
      return 'Nulla ösztöndíj?! Szégyelld magad, holnaptól szigorú Mommy kontroll alatt tanulsz 🔥🖤';
    }

    if (monthlyAmountFt >= 42000 || (average != null && average >= 4.5)) {
      return 'Good boy~ 💖 Ezzel az átlaggal Mommy legbüszkébb kedvence vagy!';
    }
    if (monthlyAmountFt >= 16000 || (average != null && average >= 3.5)) {
      return 'Szép munka kicsim~ 💕 Még egy pici hajrá Mommy kedvéért!';
    }
    if (monthlyAmountFt > 0) {
      return 'Hmm, szép kezdet, de Mommy tudja, hogy többre vagy képes~ 😏';
    }
    return 'Szedd össze magad kicsim, Mommy magasabb átlagot vár tőled~ 🖤';
  }

  /// Transforms local notification titles & bodies into Mommy mód tone.
  static ({String title, String body}) transformNotification({
    required String categoryId,
    required String title,
    required String body,
    int? gradeValue,
    String? subject,
    MommyModeTier? tierOverride,
  }) {
    final subj = (subject ?? '').trim();
    final subjPrefix = subj.isNotEmpty ? '$subj: ' : '';
    final explicit = _useExplicit(tierOverride);

    if (explicit) {
      switch (categoryId) {
        case 'new_grade':
        case 'newGrade':
          final reaction = gradeReaction(gradeValue, tierOverride: MommyModeTier.explicit);
          final gradeTitle = gradeValue != null
              ? 'Mommy meglátta a $gradeValue-ösödet ⛓️🔥'
              : 'Mommy meglátta az új jegyedet ⛓️';
          return (title: gradeTitle, body: '$subjPrefix$reaction');
        case 'new_exam':
        case 'newExam':
          return (
            title: 'Új számonkérés! Készülj, nincs kifogás ⛓️🔥',
            body: '$body • Ha nem 5-ös lesz, Mommy megbüntet!',
          );
        case 'new_homework':
        case 'newHomework':
          return (
            title: 'Új házi feladat, azonnal láss neki ⛓️',
            body: '$body • Határidőre kész legyen, különben baj lesz!',
          );
        case 'cancelled_lesson':
        case 'cancelledLesson':
          return (
            title: 'Elmarad az órád, de ne lazíts 💋',
            body: '$body • Használd ki okosan, Mommy ellenőrzi!',
          );
        case 'substitution':
          return (
            title: 'Helyettesítés! Viselkedj rendesen ⛓️',
            body: '$body • Ne merj rosszalkodni Mommy háta mögött!',
          );
        case 'late_arrival':
        case 'lateArrival':
          return (
            title: 'ELKÉSTÉL?! Azonnal magyarázatot kérek 🔥🖤',
            body: '$body • Még egy késés, és Mommy keményen megbüntet!',
          );
        case 'absence':
          return (
            title: 'HIÁNYZÁS?! Engedély nélkül lógtál?! ⛓️🔥',
            body: '$body • Este elszámolsz Mommynak minden perccel!',
          );
        case 'new_message':
        case 'newMessage':
          return (
            title: 'Üzeneted jött, azonnal nyisd meg 💋🖤',
            body: body,
          );
        default:
          return (title: '$title ⛓️🔥', body: body);
      }
    }

    switch (categoryId) {
      case 'new_grade':
      case 'newGrade':
        final reaction = gradeReaction(gradeValue, tierOverride: MommyModeTier.basic);
        final gradeTitle = gradeValue != null
            ? 'Mommy látta az új $gradeValue-ösöd~ 💕'
            : 'Mommy látta az új jegyed~ 💕';
        return (
          title: gradeTitle,
          body: '$subjPrefix$reaction',
        );
      case 'new_exam':
      case 'newExam':
        return (
          title: 'Új számonkérés, kicsim~ 💖',
          body: '$body • Készülj fel ügyesen Mommy kedvéért!',
        );
      case 'new_homework':
      case 'newHomework':
        return (
          title: 'Új házid jött, kicsim~ ✨',
          body: '$body • Csináld meg ügyesen Mommy kedvéért!',
        );
      case 'cancelled_lesson':
      case 'cancelledLesson':
        return (
          title: 'Elmarad egy órád, kicsim~ ✨',
          body: '$body • Pihenj egyet, megérdemled 💕',
        );
      case 'substitution':
        return (
          title: 'Helyettesítésed lesz, jó fiú~ 💕',
          body: '$body • Légy ügyes az órán!',
        );
      case 'late_arrival':
      case 'lateArrival':
        return (
          title: 'Elkéstél, kicsim? 😏',
          body: '$body • Legközelebb érj oda időben Mommy kedvéért~ 🖤',
        );
      case 'absence':
        return (
          title: 'Hiányzást rögzítettek, kicsim~ 🖤',
          body: '$body • Ne felejtsd el igazoltatni Mommy-nak!',
        );
      case 'new_message':
      case 'newMessage':
        return (
          title: 'Új üzeneted jött, kicsim~ 💕',
          body: body,
        );
      default:
        return (title: '$title 💕', body: body);
    }
  }

  /// Rewrites common UI empty states, status banners, and placeholders into
  /// Mommy mód copy across all screens when [isEnabled] is true.
  static String rewriteUiPhrase(
    String source, {
    MommyModeTier? tierOverride,
  }) {
    if (source.isEmpty) return source;
    final trimmed = source.trim();
    final explicit = _useExplicit(tierOverride);
    final exact = explicit
        ? _explicitExactPhraseMap[trimmed]
        : _exactPhraseMap[trimmed];
    if (exact != null) return exact;

    final lower = trimmed.toLowerCase();
    if (explicit) {
      if (lower.startsWith('nincs több óra ma')) {
        return 'Vége a mai óráknak. Jelentkezz Mommynál elszámolásra 💋🔥';
      }
      if (lower.contains('nincs megjeleníthető jegy') ||
          lower.contains('még nincsenek jegyeid') ||
          lower.contains('nincs még rögzített jegy')) {
        return 'Még nincs jegyed itt. Ideje bizonyítanod Mommynak egy 5-össel ⛓️🔥';
      }
      if (lower.contains('nincs házi') || lower.contains('nincs aktív házi')) {
        return 'Nincs házi feladatod. Jó fiú, de ne bízd el magad 💋';
      }
      if (lower.contains('nincs számonkérés') ||
          lower.contains('nincs közelgő számonkérés')) {
        return 'Nincs közelgő számonkérés. Használd ki, mielőtt Mommy kikérdez ⛓️';
      }
      if (lower.contains('nincs hiányzás') || lower.contains('nincs mulasztás')) {
        return 'Nulla hiányzás. Pontosan így kell engedelmeskedni Mommynak 💋🔥';
      }
      if (lower.contains('nincs üzenet') || lower.contains('üres a postaláda')) {
        return 'Nincs új üzenet. Most csak Mommyra figyelj 🖤';
      }
      if (lower.contains('nincs tanóra') || lower.contains('ma nincs órád')) {
        return 'Ma nincs órád. Viselkedj rendesen, Mommy figyel 💋';
      }
      if (lower.contains('nincs friss esemény') ||
          lower.contains('nincs megjeleníthető esemény')) {
        return 'Minden tiszta. Maradj is ilyen engedelmes 💋🔥';
      }
      return source;
    }

    if (lower.startsWith('nincs több óra ma')) {
      return 'Ma már nincs több órád, ügyes fiú vagy~ ✨';
    }
    if (lower.contains('nincs megjeleníthető jegy') ||
        lower.contains('még nincsenek jegyeid') ||
        lower.contains('nincs még rögzített jegy')) {
      return 'Még nincs jegyed itt, Mommy alig várja az első 5-ösöd~ 💖';
    }
    if (lower.contains('nincs házi') || lower.contains('nincs aktív házi')) {
      return 'Nincs házi feladatod, jó fiú vagy~ 💕';
    }
    if (lower.contains('nincs számonkérés') ||
        lower.contains('nincs közelgő számonkérés')) {
      return 'Nincs közelgő számonkérés, pihenj kicsim~ ✨';
    }
    if (lower.contains('nincs hiányzás') || lower.contains('nincs mulasztás')) {
      return 'Egyetlen hiányzásod sincs, minta jó fiú vagy~ 💕';
    }
    if (lower.contains('nincs üzenet') || lower.contains('üres a postaláda')) {
      return 'Nincs új üzenet, csak Mommy figyel rád~ 💕';
    }
    if (lower.contains('nincs tanóra') || lower.contains('ma nincs órád')) {
      return 'Ma nincs órád, pihenj ügyesen Mommy kedvéért~ ✨';
    }
    if (lower.contains('nincs friss esemény') ||
        lower.contains('nincs megjeleníthető esemény')) {
      return 'Minden nyugodt, kicsim~ Mommy büszke rád 💕';
    }
    return source;
  }

  static const Map<String, String> _exactPhraseMap = <String, String>{
    'Nincs több óra ma': 'Ma már nincs több órád, ügyes fiú vagy~ ✨',
    'Ma már nincs több órád!': 'Ma már nincs több órád, ügyes fiú vagy~ ✨',
    'Mára vége a tanításnak': 'Ma már nincs több órád, ügyes fiú vagy~ ✨',
    'Szép délutánt!': 'Pihenj ügyesen délután, Mommy büszke rád~ 💕',
    'Következő óra': 'Következő órád, kicsim~ 💕',
    'Aktuális óra': 'Figyelj ügyesen az órán~ 💖',
    'Szünet': 'Szünet van, pihenj egyet kicsim~ ✨',
    'Minden rendben': 'Minden rendben, jó fiú vagy~ 💕',
    'Összes házi megjelölése készként': 'Minden házi kész Mommy kedvéért~ 💕',
    'Érdemjegyek': 'Jegyeid (Mommy figyeli~ 💖)',
    'Hiányzások': 'Hiányzások (légy jó fiú~ 🖤)',
    'Órarend': 'Órarended, kicsim~ ✨',
  };

  static const Map<String, String> _explicitExactPhraseMap = <String, String>{
    'Nincs több óra ma': 'Vége az óráknak. Jelentkezz Mommynál 💋🔥',
    'Ma már nincs több órád!': 'Vége az óráknak. Jelentkezz Mommynál 💋🔥',
    'Mára vége a tanításnak': 'Mára vége. Gyere elszámolni Mommynak 💋🔥',
    'Szép délutánt!': 'Viselkedj délután, Mommy számonkér este ⛓️',
    'Következő óra': 'Következő órád, ne merj elkésni ⛓️',
    'Aktuális óra': 'Figyelj rendesen, különben baj lesz 🔥',
    'Szünet': 'Rövid szünet. Készülj a következőre 💋',
    'Minden rendben': 'Engedelmes vagy, pontosan így jó 💋🔥',
    'Összes házi megjelölése készként': 'Minden házi teljesítve Mommy parancsára ⛓️',
    'Érdemjegyek': 'Jegyeid (Mommy ítélkezik ⛓️🔥)',
    'Hiányzások': 'Hiányzások (nincs lógás! 🔥🖤)',
    'Órarend': 'Órarended (engedelmeskedj ⛓️)',
  };
}
