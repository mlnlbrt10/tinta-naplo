/// App-wide playful "Mommy mód" copy & reaction engine (mutually exclusive with
/// UwU mód). Provides consistent affectionate / dommy-mommy greetings,
/// grade-specific praise & scolding (1–5), homework/exam/absence/scholarship
/// reactions, empty-state placeholders, and notification phrasing across the
/// entire application.
class MommyHelper {
  MommyHelper._();

  static bool isEnabled = false;

  /// Time-of-day affectionate dommy-mommy greeting for `Főoldal`.
  static String greeting(String name, DateTime now) {
    final clean = name.trim().isEmpty ? 'kicsim' : name.trim();
    final hour = now.toLocal().hour;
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
  }) {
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
      return '$rawSubtitle — készülj fel ügyesen Mommy kedvéért~ 💖';
    }
    return '$rawSubtitle • Mommy büszke rád~ 💕';
  }

  /// Grade-specific praise & scolding for numeric grades 1–5.
  static String gradeReaction(int? numericGrade) {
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
  static String shortGradeReaction(int? numericGrade) {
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
  static String homeworkReaction({required bool isCompleted}) {
    return isCompleted
        ? 'Kész a házi~ Jó fiú vagy, Mommy büszke rád 💕'
        : 'Csináld meg ügyesen a házit Mommy kedvéért~ ✨';
  }

  /// Exam reaction for inspection popups and cards.
  static String examReaction() =>
      'Készülj fel rá ügyesen, Mommy büszke lesz rád~ 💖';

  /// Absence reaction based on unexcused count.
  static String absenceReaction(int unexcusedCount) {
    if (unexcusedCount <= 0) {
      return 'Egyetlen igazolatlanod sincs, minta jó fiú vagy~ 💕';
    }
    return '$unexcusedCount igazolatlan?! Intézd el gyorsan Mommy kedvéért~ 🖤';
  }

  /// Scholarship feedback based on calculated monthly HUF amount.
  static String scholarshipReaction(int monthlyAmountFt, {double? average}) {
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
  }) {
    final subj = (subject ?? '').trim();
    final subjPrefix = subj.isNotEmpty ? '$subj: ' : '';
    switch (categoryId) {
      case 'new_grade':
      case 'newGrade':
        final reaction = gradeReaction(gradeValue);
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
  /// playful Mommy mód copy across all screens when [isEnabled] is true.
  static String rewriteUiPhrase(String source) {
    if (source.isEmpty) return source;
    final trimmed = source.trim();
    final exact = _exactPhraseMap[trimmed];
    if (exact != null) return exact;

    final lower = trimmed.toLowerCase();
    if (lower.startsWith('nincs több óra ma')) {
      return 'Ma már nincs több órád, ügyes fiú vagy~ ✨';
    }
    if (lower.contains('nincs megjeleníthető jegy') ||
        lower.contains('még nincsenek jegyeid') ||
        lower.contains('nincs még rögzített jegy')) {
      return 'Még nincs jegyed itt — Mommy alig várja az első 5-ösöd~ 💖';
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
}
