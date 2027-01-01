import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:kreta_api/kreta_api.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/kreta_auth_config.dart';
import '../theme/custom_skin_config.dart';
import '../utils/mommy_helper.dart';
import '../utils/platform_support.dart';
import '../utils/uwu_helper.dart';

/// Supported visual theme styles in Tinta Napló.
enum AppThemeStyle {
  oledPureBlack,
  standardDark,
  light,
}

/// Controls which pager horizontal swipe gestures drive across the app.
enum HorizontalSwipeTarget {
  subTabs,
  mainTabs;

  String get key => name;

  static HorizontalSwipeTarget fromKey(String? raw) {
    if (raw == mainTabs.name) return HorizontalSwipeTarget.mainTabs;
    return HorizontalSwipeTarget.subTabs;
  }
}

/// Customizable bottom navigation bar destinations.
enum BottomNavDestination {
  home(
    id: 'home',
    label: 'Főoldal',
    description: 'Áttekintés, közelgő órák és napi hírfolyam',
    icon: Icons.home_outlined,
    selectedIcon: Icons.home_rounded,
  ),
  grades(
    id: 'grades',
    label: 'Jegyek',
    description: 'Tantárgyi átlagok és érdemjegyek',
    icon: Icons.star_outline_rounded,
    selectedIcon: Icons.star_rounded,
  ),
  timetable(
    id: 'timetable',
    label: 'Órarend',
    description: 'Napi és heti órarend nézet',
    icon: Icons.calendar_month_outlined,
    selectedIcon: Icons.calendar_month_rounded,
  ),
  absences(
    id: 'absences',
    label: 'Hiányzások',
    description: 'Mulasztott órák és késések összesítése',
    icon: Icons.timer_outlined,
    selectedIcon: Icons.timer_rounded,
  ),
  messages(
    id: 'messages',
    label: 'Üzenetek',
    description: 'KRÉTA beérkezett és elküldött üzenetek',
    icon: Icons.mail_outline_rounded,
    selectedIcon: Icons.mail_rounded,
  ),
  homeworks(
    id: 'homeworks',
    label: 'Házik',
    description: 'Aktív és elvégzett házi feladatok',
    icon: Icons.menu_book_outlined,
    selectedIcon: Icons.menu_book_rounded,
  ),
  scholarship(
    id: 'scholarship',
    label: 'Ösztöndíj',
    description: 'Szakképzési ösztöndíj és átlag kalkulátor',
    icon: Icons.account_balance_wallet_outlined,
    selectedIcon: Icons.account_balance_wallet_rounded,
  );

  static const int minTabs = 2;
  static const int maxTabs = 5;
  static const List<BottomNavDestination> defaultTabs = <BottomNavDestination>[
    BottomNavDestination.home,
    BottomNavDestination.grades,
    BottomNavDestination.timetable,
    BottomNavDestination.absences,
  ];

  final String id;
  final String label;
  final String description;
  final IconData icon;
  final IconData selectedIcon;

  const BottomNavDestination({
    required this.id,
    required this.label,
    required this.description,
    required this.icon,
    required this.selectedIcon,
  });

  static BottomNavDestination? fromId(String? raw) {
    final norm = raw?.trim();
    if (norm == null || norm.isEmpty) return null;
    for (final d in values) {
      if (d.id == norm || d.name == norm) return d;
    }
    return null;
  }

  static List<BottomNavDestination> sanitize(
    Iterable<BottomNavDestination> raw,
  ) {
    final seen = <BottomNavDestination>{};
    final out = <BottomNavDestination>[];
    for (final d in raw) {
      if (seen.add(d)) {
        out.add(d);
        if (out.length >= maxTabs) break;
      }
    }
    if (out.length < minTabs) {
      return List<BottomNavDestination>.from(defaultTabs);
    }
    return out;
  }
}

/// Physical-optics Liquid Glass rendering & spring physics presets selectable
/// in Developer Options (`Fejlesztői beállítások`).
enum LiquidGlassMode {
  classicFrost(
    label: 'Classic Frost',
    subtitle: 'Alapértelmezett matt üveg',
    description:
        'Kiegyensúlyozott matt üvegfelület, simán csillapított rugófizika és lágy felső peremfény.',
    stiffnessX: 380.0,
    dampingX: 26.0,
    stiffnessY: 380.0,
    dampingY: 26.0,
    stretchMultiplier: 1.0,
  ),
  hydroMercury(
    label: 'Hydro Mercury',
    subtitle: 'Folyékony Higany',
    description:
        'Nagy felületi feszültségű higanycsepp fizika, élénk nyújtás és fémes peremtükröződés.',
    stiffnessX: 400.0,
    dampingX: 25.0,
    stiffnessY: 380.0,
    dampingY: 25.5,
    stretchMultiplier: 1.05,
  ),
  opticalPrism(
    label: 'Optical Prism',
    subtitle: 'Optikai Prizma',
    description:
        'Kristálytiszta üveg finom meleg-borostyán és jégkék kromatikus élszóródással.',
    stiffnessX: 380.0,
    dampingX: 26.0,
    stiffnessY: 380.0,
    dampingY: 26.0,
    stretchMultiplier: 1.02,
  ),
  smokedObsidian(
    label: 'Smoked Obsidian',
    subtitle: 'Füstölt Obszidián',
    description:
        'ND füstölt stúdióüveg kritikusan csillapított viszkózus csúszással és 1px csiszolt éllel.',
    stiffnessX: 340.0,
    dampingX: 36.9,
    stiffnessY: 340.0,
    dampingY: 36.9,
    stretchMultiplier: 0.25,
  ),
  rippleGel(
    label: 'Ripple Gel',
    subtitle: 'Hidrogél',
    description:
        'Puha rugalmas zselé összenyomódás érintéspontból sugárzó koncentrikus fényhullámmal.',
    stiffnessX: 360.0,
    dampingX: 25.0,
    stiffnessY: 360.0,
    dampingY: 25.0,
    stretchMultiplier: 1.04,
  );

  final String label;
  final String subtitle;
  final String description;
  final double stiffnessX;
  final double dampingX;
  final double stiffnessY;
  final double dampingY;
  final double stretchMultiplier;

  const LiquidGlassMode({
    required this.label,
    required this.subtitle,
    required this.description,
    required this.stiffnessX,
    required this.dampingX,
    required this.stiffnessY,
    required this.dampingY,
    required this.stretchMultiplier,
  });

  static LiquidGlassMode fromName(String? name) {
    return LiquidGlassMode.values.firstWhere(
      (e) => e.name == name,
      orElse: () => LiquidGlassMode.classicFrost,
    );
  }
}

/// Experimental GPU-friendly animated backdrop scenes selectable in
/// Developer Options (`Fejlesztői beállítások`).
enum AnimatedBackdropPreset {
  off(
    label: 'Off',
    subtitle: 'Statikus stúdió háttér',
    baseColor: Colors.black,
    luminance: 0.0,
  ),
  gyroLiquidHorizon(
    label: 'Gyro Liquid Horizon',
    subtitle: 'Giroszkóp + érintés parallaxis [Ultra]',
    baseColor: Color(0xFF0A0D12),
    luminance: 0.012,
  ),
  causticWater(
    label: 'Caustic Water',
    subtitle: 'Fénytöréses víz',
    baseColor: Color(0xFF0B1319),
    luminance: 0.016,
  ),
  ferrofluidDrift(
    label: 'Ferrofluid Drift',
    subtitle: 'Ferrofluid',
    baseColor: Color(0xFF0E1014),
    luminance: 0.014,
  ),
  sunbeamDust(
    label: 'Sunbeam Dust',
    subtitle: 'Napsugár',
    baseColor: Color(0xFF121110),
    luminance: 0.018,
  ),
  topographicPulse(
    label: 'Topographic Pulse',
    subtitle: 'Élő szintvonalak',
    baseColor: Color(0xFF0B0E14),
    luminance: 0.010,
  ),
  analogFilmLight(
    label: 'Analog Film Light',
    subtitle: 'Analóg fényjáték',
    baseColor: Color(0xFF110F0E),
    luminance: 0.015,
  );

  final String label;
  final String subtitle;
  final Color baseColor;
  final double luminance;

  const AnimatedBackdropPreset({
    required this.label,
    required this.subtitle,
    required this.baseColor,
    required this.luminance,
  });

  static AnimatedBackdropPreset fromName(String? name) {
    return AnimatedBackdropPreset.values.firstWhere(
      (e) => e.name == name,
      orElse: () => AnimatedBackdropPreset.off,
    );
  }
}

/// Configurable close button display modes for inspection & detail modals.
enum ModalCloseButtonMode {
  onlyX,
  onlyBottom,
  both,
  neither;

  String get label {
    switch (this) {
      case ModalCloseButtonMode.onlyX:
        return "Csak 'X' gomb";
      case ModalCloseButtonMode.onlyBottom:
        return 'Csak alsó bezárás gomb';
      case ModalCloseButtonMode.both:
        return 'Mindkettő';
      case ModalCloseButtonMode.neither:
        return 'Egyik se';
    }
  }

  bool get showTopX =>
      this == ModalCloseButtonMode.onlyX || this == ModalCloseButtonMode.both;

  bool get showBottomButton =>
      this == ModalCloseButtonMode.onlyBottom ||
      this == ModalCloseButtonMode.both;
}

/// Configurable subtitle modes shown beneath the Főoldal greeting header.
enum GreetingSubtitleMode {
  finishTime(
    id: 'finish_time',
    label: 'Mikor végzel ma',
    description:
        'Mutatja az utolsó mai tanóra végét (pl. „Ma 14:15-kor végzel”).',
  ),
  date(
    id: 'date',
    label: 'Dátum',
    description: 'Letisztult magyar dátum (pl. „November 23., hétfő”).',
  ),
  tomorrowExams(
    id: 'tomorrow_exams',
    label: 'Holnapi számonkérések',
    description: 'A holnapi napra kiírt KRÉTA számonkérések száma.',
  ),
  funFacts(
    id: 'fun_facts',
    label: 'Haszontalan fun factek',
    description:
        'Rövid, abszurd hülyeségek, koppints rá a teljes szöveghez és az újhoz!',
  ),
  schoolName(
    id: 'school_name',
    label: 'Iskola neve',
    description: 'A KRÉTA intézményed neve a köszönés alatt.',
  ),
  none(
    id: 'none',
    label: 'Rejtett',
    description: 'Nem jelenik meg szöveg a köszönés alatt.',
  );

  final String id;
  final String label;
  final String description;

  const GreetingSubtitleMode({
    required this.id,
    required this.label,
    required this.description,
  });

  static GreetingSubtitleMode fromId(String? raw) {
    final normalized = raw?.trim().toLowerCase();
    for (final mode in GreetingSubtitleMode.values) {
      if (mode.id == normalized || mode.name.toLowerCase() == normalized) {
        return mode;
      }
    }
    return GreetingSubtitleMode.finishTime;
  }
}

/// Configurable grade rounding thresholds (minimum average required for each grade).
class GradeRoundingConfig {
  final double threshold5;
  final double threshold4;
  final double threshold3;
  final double threshold2;

  const GradeRoundingConfig({
    this.threshold5 = 4.50,
    this.threshold4 = 3.50,
    this.threshold3 = 2.50,
    this.threshold2 = 1.50,
  });

  /// Evaluates the rounded integer grade (1..5) for a given [average].
  int evaluateRoundedGrade(double average) {
    if (average >= threshold5) return 5;
    if (average >= threshold4) return 4;
    if (average >= threshold3) return 3;
    if (average >= threshold2) return 2;
    return 1;
  }

  /// Returns the threshold required for [targetGrade] (2..5).
  double thresholdForGrade(int targetGrade) {
    switch (targetGrade) {
      case 5:
        return threshold5;
      case 4:
        return threshold4;
      case 3:
        return threshold3;
      case 2:
        return threshold2;
      default:
        return 1.0;
    }
  }

  GradeRoundingConfig copyWith({
    double? threshold5,
    double? threshold4,
    double? threshold3,
    double? threshold2,
  }) {
    return GradeRoundingConfig(
      threshold5: threshold5 ?? this.threshold5,
      threshold4: threshold4 ?? this.threshold4,
      threshold3: threshold3 ?? this.threshold3,
      threshold2: threshold2 ?? this.threshold2,
    );
  }

  Map<String, double> toJson() => {
        '5': threshold5,
        '4': threshold4,
        '3': threshold3,
        '2': threshold2,
      };

  static double _parseThreshold(dynamic raw, double fallback) {
    if (raw is num) return raw.toDouble();
    return double.tryParse(raw?.toString() ?? '') ?? fallback;
  }

  factory GradeRoundingConfig.fromJson(Map<String, dynamic> json) {
    return GradeRoundingConfig(
      threshold5: _parseThreshold(json['5'], 4.50),
      threshold4: _parseThreshold(json['4'], 3.50),
      threshold3: _parseThreshold(json['3'], 2.50),
      threshold2: _parseThreshold(json['2'], 1.50),
    );
  }
}

/// User customization & personalization preferences persisted in secure storage.
/// Survives logout/relogin and supports full JSON export/import.
class UserProfilePrefs {
  static ModalCloseButtonMode activeModalCloseMode = ModalCloseButtonMode.onlyX;
  static bool activeLiquidGlassEnabled = false;
  static bool activeLiquidGlassBubblePhysicsEnabled = false;
  static bool activeDevRealLiquidGlassEnabled = false;
  static Map<String, double> activeDevLiquidGlassTuning = const <String, double>{
    'refraction': 16.0,
    'chromaticAberration': 0.15,
    'blur': 6.0,
    'lightIntensity': 0.60,
  };
  static bool get activeSoftBlurEnabled => activeLiquidGlassEnabled;
  static LiquidGlassMode activeLiquidGlassMode = LiquidGlassMode.classicFrost;
  static double activeSoftBlurSigma = 4.0;
  static bool activeMinimalistModeEnabled = false;
  static bool activeDemoModeEnabled = false;
  static bool activeFitymaModeEnabled = false;
  static bool activeMommyModeUnlocked = false;
  static bool activeDevMommyModeEnabled = false;
  static MommyModeTier activeDevMommyModeTier = MommyModeTier.basic;
  static bool activeChristmasModeEnabled = false;
  static String activeAppIconPreset = 'default';
  static String activeResolvedAppIconId = 'icon_normal';
  static String globalAppIconAsset = 'assets/images/tinta_icon.png';
  static CustomSkinConfig activeCustomSkin = const CustomSkinConfig();

  static const Set<String> newChristmasIconIds = <String>{
    'icon_christmas_cookies_oled',
    'icon_christmas_cookies_red',
  };

  static const Set<String> allChristmasIconIds = <String>{
    'icon_christmas_cookies_oled',
    'icon_christmas_cookies_red',
  };

  static bool isNewChristmasIconId(String id) {
    final norm = id.trim();
    return norm == 'icon_christmas_cookies_oled' ||
        norm == 'christmas_cookies_oled' ||
        norm == 'icon_christmas_oled' ||
        norm == 'christmas_oled' ||
        norm == '.MainActivityIconChristmasCookiesOled' ||
        norm == 'icon_christmas_cookies_red' ||
        norm == 'christmas_cookies_red' ||
        norm == 'icon_christmas' ||
        norm == 'christmas' ||
        norm == '.MainActivityIconChristmasCookiesRed';
  }

  static bool isChristmasIconId(String id) => isNewChristmasIconId(id);

  static void syncActiveGlobals(UserProfilePrefs prefs) {
    final effective = prefs.effectiveForPlatform();
    activeModalCloseMode = effective.modalCloseMode;
    activeLiquidGlassEnabled = effective.liquidGlassEnabled;
    activeLiquidGlassBubblePhysicsEnabled =
        effective.effectiveBubblePhysicsEnabled;
    activeDevRealLiquidGlassEnabled = effective.devRealLiquidGlassEnabled;
    activeDevLiquidGlassTuning = effective.devLiquidGlassTuningMap;
    activeLiquidGlassMode = effective.liquidGlassMode;
    activeSoftBlurSigma = effective.cardBlurSigma;
    activeMinimalistModeEnabled = effective.minimalistModeEnabled;
    activeDemoModeEnabled = effective.demoModeEnabled;
    activeFitymaModeEnabled = effective.fitymaModeEnabled;
    activeMommyModeUnlocked = effective.mommyModeUnlocked;
    activeDevMommyModeEnabled = effective.devMommyModeEnabled;
    activeDevMommyModeTier = effective.devMommyModeTier;
    activeChristmasModeEnabled = effective.christmasModeEnabled;
    activeAppIconPreset = effective.appIconPreset;
    activeResolvedAppIconId = effective.resolvedAppIconId;
    globalAppIconAsset = effective.activeAppIconAsset;
    activeCustomSkin = effective.customSkinConfig;
    UwuHelper.isEnabled = effective.uwuModeEnabled;
    UwuHelper.isFitymaEnabled = effective.fitymaModeEnabled;
    MommyHelper.isUnlocked = effective.mommyModeUnlocked;
    MommyHelper.isEnabled =
        effective.devMommyModeEnabled && !effective.uwuModeEnabled;
    MommyHelper.activeTier = effective.devMommyModeTier;
  }

  static bool _parseBool(dynamic value) => value == true || value == 'true';

  final String? nickname;
  final int avatarIconIndex;
  final int avatarColorIndex;
  final String? customPhotoPath;
  final AppThemeStyle themeStyle;
  final bool useDynamicColor;
  final int seedColorValue;
  final bool showWeekends;
  final bool showCancelledLessons;
  final Map<int, int> customGradeColors;
  final GradeRoundingConfig roundingConfig;
  final bool developerModeUnlocked;
  final bool uwuModeEnabled;
  final bool christmasModeEnabled;

  /// Reactive card snow ("Reaktív hóesés a kártyákon"): snow accumulates along
  /// the top edge of Home day cards and can be brushed off with a horizontal
  /// swipe. Only applies while [christmasModeEnabled]; default `false`.
  final bool christmasReactiveCardSnowEnabled;
  final String appIconPreset;
  final String backgroundPreset;
  final ModalCloseButtonMode modalCloseMode;
  final String transitHomeStation;
  final String transitSchoolStation;
  final bool transitAllowCoach;
  final bool transitAllowTrain;
  final bool transitAllowLocalBus;
  final double walkingSpeedKmh;
  final int walkingDurationMinutes;
  final int transitAlertBufferMinutes;
  final bool transitNotificationsEnabled;
  final bool transitCardEnabled;
  final int walkHomeToBusMinutes;
  final int walkHomeToTrainMinutes;
  final int walkSchoolToBusMinutes;
  final int walkSchoolToTrainMinutes;
  final bool calcAllow200Weight;
  final bool liquidGlassEnabled;
  bool get cardBlurEnabled => liquidGlassEnabled;
  final LiquidGlassMode liquidGlassMode;
  final String? customBackdropPath;
  final double customBackdropDim;
  final double customBackdropLuminance;
  final AnimatedBackdropPreset animatedBackdropPreset;
  final double cardOpacity;
  final double cardBlurSigma;

  bool get hasCustomBackdrop =>
      customBackdropPath != null && customBackdropPath!.trim().isNotEmpty;

  bool get hasAnimatedBackdrop =>
      animatedBackdropPreset != AnimatedBackdropPreset.off;
  final String favoriteRoute1stPeriod;
  final String favoriteRoute2ndPeriod;
  final Map<String, GradeRoundingConfig> subjectRoundingOverrides;
  final Map<String, int> subjectCustomColors;
  final Map<String, String> subjectCustomNames;
  final Map<String, String> teacherCustomNames;

  /// Forward-compatible bag for v1.0.0 settings (timetable filters, scholarship
  /// mode, exact commute addresses, per-day commute plans). Persisted as JSON.
  final Map<String, dynamic> extras;

  static const Map<int, int> defaultGradeColors = {
    5: 0xFF2E7D32, // Green
    4: 0xFF1565C0, // Blue
    3: 0xFFEAB308, // Warm Yellow (clearly distinct from Grade 2 Orange)
    2: 0xFFF97316, // Distinct Orange
    1: 0xFFEF4444, // Red
  };

  const UserProfilePrefs({
    this.nickname,
    this.avatarIconIndex = 0,
    this.avatarColorIndex = 0,
    this.customPhotoPath,
    this.themeStyle = AppThemeStyle.oledPureBlack,
    this.useDynamicColor = false,
    this.seedColorValue = 0xFF4DA3FF,
    this.showWeekends = false,
    this.showCancelledLessons = true,
    this.customGradeColors = defaultGradeColors,
    this.roundingConfig = const GradeRoundingConfig(),
    this.developerModeUnlocked = false,
    this.uwuModeEnabled = false,
    this.christmasModeEnabled = false,
    this.christmasReactiveCardSnowEnabled = false,
    this.appIconPreset = 'default',
    this.backgroundPreset = 'pure_oled',
    this.modalCloseMode = ModalCloseButtonMode.onlyX,
    this.transitHomeStation = '',
    this.transitSchoolStation = '',
    this.transitAllowCoach = true,
    this.transitAllowTrain = true,
    this.transitAllowLocalBus = true,
    this.walkingSpeedKmh = 5.0,
    this.walkingDurationMinutes = 10,
    this.transitAlertBufferMinutes = 5,
    this.transitNotificationsEnabled = true,
    this.transitCardEnabled = false,
    this.walkHomeToBusMinutes = 8,
    this.walkHomeToTrainMinutes = 12,
    this.walkSchoolToBusMinutes = 5,
    this.walkSchoolToTrainMinutes = 15,
    this.calcAllow200Weight = false,
    bool? liquidGlassEnabled,
    @Deprecated('Use liquidGlassEnabled instead') bool? cardBlurEnabled,
    this.liquidGlassMode = LiquidGlassMode.classicFrost,
    this.customBackdropPath,
    this.customBackdropDim = 0.35,
    this.customBackdropLuminance = 0.15,
    this.animatedBackdropPreset = AnimatedBackdropPreset.off,
    this.cardOpacity = 0.9,
    this.cardBlurSigma = 4.0,
    this.favoriteRoute1stPeriod = '',
    this.favoriteRoute2ndPeriod = '',
    this.subjectRoundingOverrides = const {},
    this.subjectCustomColors = const {},
    this.subjectCustomNames = const {},
    this.teacherCustomNames = const {},
    this.extras = const {},
  }) : liquidGlassEnabled = liquidGlassEnabled ?? cardBlurEnabled ?? false;

  // ---- v1.0.0 typed accessors over [extras] --------------------------------
  /// "Elmaradó órák elrejtése" (falls back to the legacy single filter).
  bool get hideCancelledLessons =>
      (extras['hideCancelledLessons'] as bool?) ?? !showCancelledLessons;

  /// "Lyukas / szabad órák elrejtése" (falls back to the legacy single filter).
  bool get hideFreeLessons =>
      (extras['hideFreeLessons'] as bool?) ?? !showCancelledLessons;

  /// Timetable: "Számonkérések mutatása az órarenden" (enabled by default).
  bool get showTimetableExams => (extras['showTimetableExams'] as bool?) ?? true;

  UserProfilePrefs withShowTimetableExams(bool show) =>
      withExtra('showTimetableExams', show);

  /// Timetable: "Házik mutatása az órarenden" (enabled by default).
  bool get showTimetableHomework =>
      (extras['showTimetableHomework'] as bool?) ?? true;

  UserProfilePrefs withShowTimetableHomework(bool show) =>
      withExtra('showTimetableHomework', show);

  /// Developer Options: "Minimalista mód" (stripped-down expanded cards/modals).
  bool get minimalistModeEnabled => extras['minimalistModeEnabled'] == true;

  UserProfilePrefs withMinimalistMode(bool enabled) =>
      withExtra('minimalistModeEnabled', enabled);

  /// Developer Options: Isolated "Demó mód" (Kovács Bence showcase dataset).
  bool get demoModeEnabled => extras['demoModeEnabled'] == true;

  UserProfilePrefs withDemoMode(bool enabled) =>
      withExtra('demoModeEnabled', enabled);

  /// Developer Options: Live Activity / Samsung Now Bar ongoing lesson notification.
  bool get liveActivityEnabled => extras['liveActivityEnabled'] == true;

  UserProfilePrefs withLiveActivityEnabled(bool enabled) =>
      withExtra('liveActivityEnabled', enabled);

  /// Developer Options: Easter-egg "Fityma Napló" branding & cartoon mascot mode.
  bool get fitymaModeEnabled => extras['fitymaModeEnabled'] == true;

  UserProfilePrefs withFitymaMode(bool enabled) =>
      withExtra('fitymaModeEnabled', enabled);

  /// Persisted unlock gate for Mommy mód tiers ("Alap" & "Explicit mommy").
  bool get mommyModeUnlocked => extras['mommy_mode_unlocked'] == true;

  /// Developer Options: App-wide playful "Mommy mód" copy & reactions.
  /// Remains strictly inactive while [mommyModeUnlocked] is `false` and is
  /// mutually exclusive with [uwuModeEnabled].
  bool get devMommyModeEnabled =>
      mommyModeUnlocked &&
      extras['devMommyModeEnabled'] == true &&
      !uwuModeEnabled;

  /// Active Mommy mód tier (`Alap` vs `Explicit mommy (18+)`).
  MommyModeTier get devMommyModeTier =>
      MommyModeTier.fromKey(extras['devMommyModeTier'] as String?);

  /// Whether the user explicitly confirmed the 18+ age gate for Explicit mommy.
  bool get devMommyExplicitAgeConfirmed =>
      extras['devMommyExplicitAgeConfirmed'] == true;

  bool get isDevMommyExplicitActive =>
      devMommyModeEnabled && devMommyModeTier == MommyModeTier.explicit;

  UserProfilePrefs withMommyModeUnlocked(bool unlocked) {
    final nextExtras = Map<String, dynamic>.from(extras)
      ..['mommy_mode_unlocked'] = unlocked;
    if (!unlocked) {
      nextExtras['devMommyModeEnabled'] = false;
      nextExtras['devMommyModeTier'] = MommyModeTier.basic.key;
    }
    return copyWith(extras: nextExtras);
  }

  UserProfilePrefs withDevMommyModeEnabled(bool enabled) {
    final effectiveEnabled = enabled && mommyModeUnlocked;
    final nextExtras = Map<String, dynamic>.from(extras)
      ..['devMommyModeEnabled'] = effectiveEnabled;
    return copyWith(
      uwuModeEnabled: effectiveEnabled ? false : uwuModeEnabled,
      extras: nextExtras,
    );
  }

  UserProfilePrefs withDevMommyModeTier(
    MommyModeTier tier, {
    bool ageConfirmed = false,
  }) {
    final nextExtras = Map<String, dynamic>.from(extras)
      ..['devMommyModeTier'] = tier.key;
    if (tier == MommyModeTier.explicit && ageConfirmed) {
      nextExtras['devMommyExplicitAgeConfirmed'] = true;
    }
    return copyWith(extras: nextExtras);
  }

  /// Developer Options: Collapses top summary tiles on Home screen into a
  /// compact swipeable/scrollable card stack.
  bool get devStackedHomeTilesEnabled =>
      extras['devStackedHomeTilesEnabled'] == true;

  UserProfilePrefs withDevStackedHomeTilesEnabled(bool enabled) =>
      withExtra('devStackedHomeTilesEnabled', enabled);

  /// Appearance: On iOS, defaults to following system Light/Dark mode unless the
  /// user explicitly chooses Dark or Light.
  bool get followSystemTheme =>
      (extras['followSystemTheme'] as bool?) ?? isIOSPlatform;

  UserProfilePrefs withFollowSystemTheme(bool enabled) =>
      withExtra('followSystemTheme', enabled);

  /// Appearance: Enables tactile Liquid Glass spring/droplet bubble physics
  /// in Material 3 mode without enabling glass transparency, blur, or color
  /// overrides.
  bool get liquidGlassBubblePhysicsEnabled =>
      extras['liquidGlassBubblePhysicsEnabled'] == true;

  UserProfilePrefs withLiquidGlassBubblePhysicsEnabled(bool enabled) =>
      withExtra('liquidGlassBubblePhysicsEnabled', enabled);

  /// Whether interactive bubble spring/droplet physics are active (either via
  /// full Liquid Glass mode or via the Material 3 physics-only toggle).
  bool get effectiveBubblePhysicsEnabled =>
      liquidGlassEnabled || liquidGlassBubblePhysicsEnabled;

  /// Experimental Developer Settings flag: enables `liquid_glass_renderer`
  /// Impeller refraction & spring physics on floating chrome. Defaults to
  /// `false` (zero overhead).
  bool get devRealLiquidGlassEnabled =>
      extras['devRealLiquidGlassEnabled'] == true;

  UserProfilePrefs withDevRealLiquidGlassEnabled(bool enabled) =>
      withExtra('devRealLiquidGlassEnabled', enabled);

  /// Developer Options flag simulating the 1st day of the month so the
  /// Monthly Recap Play button appears in the Home header for testing.
  bool get devMonthlyRecapSimulated =>
      extras['devMonthlyRecapSimulated'] == true;

  UserProfilePrefs withDevMonthlyRecapSimulated(bool enabled) =>
      withExtra('devMonthlyRecapSimulated', enabled);

  /// Live-tuning optical parameters (`refraction`, `chromaticAberration`,
  /// `blur`, `lightIntensity`) persisted in JSON export/import with safe
  /// clamped bounds for `liquid_glass_renderer`'s [LiquidGlassSettings].
  Map<String, double> get devLiquidGlassTuningMap {
    final raw = extras['devLiquidGlassTuning'];
    double readParam({
      required String key,
      List<String> legacyKeys = const <String>[],
      required double fallback,
      required double min,
      required double max,
      double legacyDivisor = 1.0,
    }) {
      if (raw is Map) {
        final v = raw[key];
        if (v is num && v.isFinite) return v.toDouble().clamp(min, max);
        for (final lk in legacyKeys) {
          final lv = raw[lk];
          if (lv is num && lv.isFinite) {
            return (lv.toDouble() / legacyDivisor).clamp(min, max);
          }
        }
      }
      return fallback;
    }

    return <String, double>{
      'refraction': readParam(
        key: 'refraction',
        legacyKeys: const <String>['refractionScale'],
        fallback: 16.0,
        min: 0.0,
        max: 30.0,
      ),
      'chromaticAberration': readParam(
        key: 'chromaticAberration',
        legacyKeys: const <String>['dispersion', 'dispersionScale'],
        fallback: 0.15,
        min: 0.0,
        max: 1.0,
        legacyDivisor: 3.0,
      ),
      'blur': readParam(
        key: 'blur',
        legacyKeys: const <String>['blurScale'],
        fallback: 6.0,
        min: 0.0,
        max: 20.0,
      ),
      'lightIntensity': readParam(
        key: 'lightIntensity',
        legacyKeys: const <String>['highlight', 'highlightScale'],
        fallback: 0.60,
        min: 0.0,
        max: 1.0,
      ),
    };
  }

  UserProfilePrefs withDevLiquidGlassTuning({
    double? refraction,
    double? chromaticAberration,
    double? blur,
    double? lightIntensity,
  }) {
    final current = devLiquidGlassTuningMap;
    return withExtra('devLiquidGlassTuning', <String, double>{
      'refraction': (refraction ?? current['refraction']!).clamp(0.0, 30.0),
      'chromaticAberration':
          (chromaticAberration ?? current['chromaticAberration']!)
              .clamp(0.0, 1.0),
      'blur': (blur ?? current['blur']!).clamp(0.0, 20.0),
      'lightIntensity':
          (lightIntensity ?? current['lightIntensity']!).clamp(0.0, 1.0),
    });
  }

  /// Remembers the user's last non-Christmas launcher icon so disabling
  /// Christmas Mode restores it automatically.
  String get previousNormalIcon {
    final raw = (extras['previousNormalIcon'] as String?)?.trim() ?? '';
    if (raw.isEmpty || isChristmasIconId(raw)) {
      return 'default';
    }
    return raw;
  }

  UserProfilePrefs withPreviousNormalIcon(String iconId) {
    final clean = iconId.trim();
    if (clean.isEmpty || isChristmasIconId(clean) || clean == 'icon_fityma') {
      return this;
    }
    return withExtra('previousNormalIcon', clean);
  }

  /// Enforces platform-native UI constraints (Liquid Glass always active on iOS,
  /// Android-only visual overrides stripped) AND seasonal Christmas restrictions
  /// (strictly December 1–31 unless forced via Developer Settings).
  UserProfilePrefs effectiveForPlatform({DateTime? now}) {
    final allowChristmas = isChristmasToggleAvailableAt(now: now);
    final effectiveChristmas = christmasModeEnabled && allowChristmas;

    if (!isIOSPlatform) {
      if (effectiveChristmas == christmasModeEnabled) return this;
      return copyWith(christmasModeEnabled: false);
    }
    final sanitizedExtras = Map<String, dynamic>.from(extras);
    sanitizedExtras['minimalistModeEnabled'] = false;
    sanitizedExtras['customSkinEnabled'] = false;
    sanitizedExtras['fitymaModeEnabled'] = false;
    sanitizedExtras['devRealLiquidGlassEnabled'] = false;
    final allowedIosIcon = appIconPreset == 'default' ||
        appIconPreset == 'icon_normal' ||
        appIconPreset == 'classic' ||
        appIconPreset == 'icon_classic' ||
        isChristmasIconId(appIconPreset);
    return copyWith(
      useDynamicColor: false,
      liquidGlassEnabled: true,
      christmasModeEnabled: effectiveChristmas,
      clearCustomBackdropPath: true,
      appIconPreset: allowedIosIcon ? appIconPreset : 'default',
      extras: sanitizedExtras,
    );
  }

  static String _normalizeAccountBucketKey(String? accountKey) {
    final trimmed = accountKey?.trim() ?? '';
    return trimmed.isEmpty ? 'default' : trimmed;
  }

  Map<String, String> get accountNicknames {
    final raw = extras['accountNicknames'];
    if (raw is! Map) return const <String, String>{};
    final out = <String, String>{};
    for (final entry in raw.entries) {
      final k = entry.key.toString().trim();
      final v = entry.value?.toString().trim() ?? '';
      if (k.isNotEmpty && v.isNotEmpty) {
        out[k] = v;
      }
    }
    return out;
  }

  Map<String, String> get accountPhotoPaths {
    final raw = extras['accountPhotoPaths'];
    if (raw is! Map) return const <String, String>{};
    final out = <String, String>{};
    for (final entry in raw.entries) {
      final k = entry.key.toString().trim();
      final v = entry.value?.toString().trim() ?? '';
      if (k.isNotEmpty && v.isNotEmpty) {
        out[k] = v;
      }
    }
    return out;
  }

  bool get _hasMigratedAccountProfiles =>
      extras['accountProfileMigrated'] == true;

  String? nicknameForAccount(String? accountKey) {
    final key = _normalizeAccountBucketKey(accountKey);
    final map = accountNicknames;
    if (map.containsKey(key)) return map[key];
    if (!_hasMigratedAccountProfiles) {
      final clean = nickname?.trim() ?? '';
      if (clean.isNotEmpty) return clean;
    }
    return null;
  }

  String? photoPathForAccount(String? accountKey) {
    final key = _normalizeAccountBucketKey(accountKey);
    final map = accountPhotoPaths;
    if (map.containsKey(key)) return map[key];
    if (!_hasMigratedAccountProfiles) {
      final clean = customPhotoPath?.trim() ?? '';
      if (clean.isNotEmpty) return clean;
    }
    return null;
  }

  UserProfilePrefs withAccountNickname(
    String? accountKey,
    String? nextNickname,
  ) {
    final key = _normalizeAccountBucketKey(accountKey);
    final nextMap = Map<String, String>.from(accountNicknames);
    final clean = nextNickname?.trim() ?? '';
    if (clean.isEmpty) {
      nextMap.remove(key);
    } else {
      nextMap[key] = clean;
    }
    final nextExtras = Map<String, dynamic>.from(extras)
      ..['accountNicknames'] = nextMap
      ..['accountProfileMigrated'] = true
      ..['_scopedAccountKey'] = key;
    return copyWith(
      nickname: clean.isEmpty ? null : clean,
      clearNickname: clean.isEmpty,
      extras: nextExtras,
    );
  }

  UserProfilePrefs withAccountPhotoPath(
    String? accountKey,
    String? nextPhotoPath,
  ) {
    final key = _normalizeAccountBucketKey(accountKey);
    final nextMap = Map<String, String>.from(accountPhotoPaths);
    final clean = nextPhotoPath?.trim() ?? '';
    if (clean.isEmpty) {
      nextMap.remove(key);
    } else {
      nextMap[key] = clean;
    }
    final nextExtras = Map<String, dynamic>.from(extras)
      ..['accountPhotoPaths'] = nextMap
      ..['accountProfileMigrated'] = true
      ..['_scopedAccountKey'] = key;
    return copyWith(
      customPhotoPath: clean.isEmpty ? null : clean,
      clearCustomPhoto: clean.isEmpty,
      extras: nextExtras,
    );
  }

  /// Projects [nickname] and [customPhotoPath] strictly for [accountKey],
  /// migrating any legacy global values once into that account's bucket so
  /// separate accounts maintain independent nicknames and profile photos.
  UserProfilePrefs scopedForAccount(String? accountKey) {
    final key = _normalizeAccountBucketKey(accountKey);
    final nextNickMap = Map<String, String>.from(accountNicknames);
    final nextPhotoMap = Map<String, String>.from(accountPhotoPaths);
    if (!_hasMigratedAccountProfiles) {
      final legacyNick = nickname?.trim() ?? '';
      if (legacyNick.isNotEmpty &&
          !nextNickMap.containsKey(key) &&
          nextNickMap.isEmpty) {
        nextNickMap[key] = legacyNick;
      }
      final legacyPhoto = customPhotoPath?.trim() ?? '';
      if (legacyPhoto.isNotEmpty &&
          !nextPhotoMap.containsKey(key) &&
          nextPhotoMap.isEmpty) {
        nextPhotoMap[key] = legacyPhoto;
      }
    }
    final scopedNick = nextNickMap[key];
    final scopedPhoto = nextPhotoMap[key];
    final nextExtras = Map<String, dynamic>.from(extras)
      ..['accountNicknames'] = nextNickMap
      ..['accountPhotoPaths'] = nextPhotoMap
      ..['accountProfileMigrated'] = true
      ..['_scopedAccountKey'] = key;
    return copyWith(
      nickname: scopedNick,
      clearNickname: scopedNick == null || scopedNick.isEmpty,
      customPhotoPath: scopedPhoto,
      clearCustomPhoto: scopedPhoto == null || scopedPhoto.isEmpty,
      extras: nextExtras,
    );
  }

  /// Keeps the active account's profile bucket synchronized when callers
  /// mutate top-level [nickname] or [customPhotoPath] via `copyWith`, while
  /// preventing stale snapshots from an outgoing account from overwriting the
  /// newly active account's nickname or avatar during rapid switches.
  UserProfilePrefs syncActiveAccountProfileBucket(
    String? accountKey, {
    UserProfilePrefs? previous,
  }) {
    final key = _normalizeAccountBucketKey(accountKey);
    final taggedKey = extras['_scopedAccountKey']?.toString().trim() ?? '';
    if (taggedKey.isNotEmpty && taggedKey != key && previous != null) {
      final preservedNickMap =
          Map<String, String>.from(previous.accountNicknames);
      final preservedPhotoMap =
          Map<String, String>.from(previous.accountPhotoPaths);
      final scopedNick = preservedNickMap[key];
      final scopedPhoto = preservedPhotoMap[key];
      final nextExtras = Map<String, dynamic>.from(extras)
        ..['accountNicknames'] = preservedNickMap
        ..['accountPhotoPaths'] = preservedPhotoMap
        ..['accountProfileMigrated'] = true
        ..['_scopedAccountKey'] = key;
      return copyWith(
        nickname: scopedNick,
        clearNickname: scopedNick == null || scopedNick.isEmpty,
        customPhotoPath: scopedPhoto,
        clearCustomPhoto: scopedPhoto == null || scopedPhoto.isEmpty,
        extras: nextExtras,
      );
    }

    final nextNickMap = Map<String, String>.from(accountNicknames);
    final nextPhotoMap = Map<String, String>.from(accountPhotoPaths);
    final prevNick = previous?.nickname?.trim() ?? '';
    final currNick = nickname?.trim() ?? '';
    final prevPhoto = previous?.customPhotoPath?.trim() ?? '';
    final currPhoto = customPhotoPath?.trim() ?? '';
    final nickChanged = previous == null || currNick != prevNick;
    final photoChanged = previous == null || currPhoto != prevPhoto;
    if (!nickChanged &&
        !photoChanged &&
        _hasMigratedAccountProfiles &&
        taggedKey == key) {
      return this;
    }
    if (nickChanged) {
      if (currNick.isEmpty) {
        nextNickMap.remove(key);
      } else {
        nextNickMap[key] = currNick;
      }
    }
    if (photoChanged) {
      if (currPhoto.isEmpty) {
        nextPhotoMap.remove(key);
      } else {
        nextPhotoMap[key] = currPhoto;
      }
    }
    final nextExtras = Map<String, dynamic>.from(extras)
      ..['accountNicknames'] = nextNickMap
      ..['accountPhotoPaths'] = nextPhotoMap
      ..['accountProfileMigrated'] = true
      ..['_scopedAccountKey'] = key;
    return copyWith(extras: nextExtras);
  }

  /// Appearance: "Fun üdvözlő üzenetek" playful greeting pool toggle.
  bool get funGreetingsEnabled => extras['funGreetingsEnabled'] == true;

  UserProfilePrefs withFunGreetings(bool enabled) =>
      withExtra('funGreetingsEnabled', enabled);

  /// Customizable afternoon homework due-date reminder toggle (enabled by default).
  bool get homeworkReminderEnabled =>
      extras['homeworkReminderEnabled'] != false;

  /// Hours after the student's last class ends to fire tomorrow's homework
  /// reminder (default: 2h, configurable 1h–4h).
  int get homeworkReminderHoursAfterSchool {
    final raw = extras['homeworkReminderHoursAfterSchool'];
    if (raw is num) return raw.toInt().clamp(1, 6);
    if (raw is String) return (int.tryParse(raw) ?? 2).clamp(1, 6);
    return 2;
  }

  UserProfilePrefs withHomeworkReminderEnabled(bool enabled) =>
      withExtra('homeworkReminderEnabled', enabled);

  UserProfilePrefs withHomeworkReminderHoursAfterSchool(int hours) =>
      withExtra('homeworkReminderHoursAfterSchool', hours.clamp(1, 6));

  /// Optional test-only clock override for deterministic seasonal checks.
  static DateTime? debugChristmasClockOverride;

  /// Returns `true` strictly between December 1 and December 31 (inclusive).
  static bool isChristmasSeason({DateTime? now}) {
    final current = (now ?? debugChristmasClockOverride ?? DateTime.now()).toLocal();
    return current.month == DateTime.december;
  }

  /// Developer Settings override that unlocks & forces Christmas Mode outside Dec 1–31.
  bool get devForceChristmasModeEnabled =>
      extras['devForceChristmasModeEnabled'] == true;

  UserProfilePrefs withDevForceChristmasMode(bool enabled) {
    final nextExtras = Map<String, dynamic>.from(extras)
      ..['devForceChristmasModeEnabled'] = enabled;
    return copyWith(
      christmasModeEnabled: enabled
          ? true
          : (UserProfilePrefs.isChristmasSeason() ? christmasModeEnabled : false),
      extras: nextExtras,
    );
  }

  /// Whether Christmas Mode toggles and activation are allowed right now.
  bool isChristmasToggleAvailableAt({DateTime? now}) =>
      devForceChristmasModeEnabled || isChristmasSeason(now: now);

  bool get isChristmasToggleAvailable => isChristmasToggleAvailableAt();

  bool get effectiveChristmasModeEnabled =>
      christmasModeEnabled && isChristmasToggleAvailable;

  /// Developer Settings preview override for Home Screen break/holiday cards:
  /// `'none'`, `'winter_break'`, `'christmas'`, or `'new_year'`.
  String get devHomeCardPreviewMode =>
      (extras['devHomeCardPreviewMode'] as String?)?.trim() ?? 'none';

  UserProfilePrefs withDevHomeCardPreviewMode(String mode) =>
      withExtra('devHomeCardPreviewMode', mode.trim().isEmpty ? 'none' : mode.trim());

  /// Grades: whether class averages are shown alongside overall average,
  /// subject rows, subject details, and grade trend charts (default `true`).
  bool get showClassAverages => (extras['showClassAverages'] as bool?) ?? true;

  UserProfilePrefs withShowClassAverages(bool enabled) =>
      withExtra('showClassAverages', enabled);

  /// Grades: "Meglepetés jegyek" — hides new grade values until tapped/swiped
  /// open in a surprise reveal modal and strips spoilers from notifications.
  bool get surpriseGradesEnabled => extras['surpriseGradesEnabled'] == true;

  UserProfilePrefs withSurpriseGradesEnabled(bool enabled) =>
      withExtra('surpriseGradesEnabled', enabled);

  static const Map<int, String> defaultSurpriseGradeMessages = <int, String>{
    5: 'Zseniális ötös! Csak így tovább! 🎉',
    4: 'Szép munka, erős négyes! 👏',
    3: 'Megvan a hármas, legközelebb még jobb lesz! 💪',
    2: 'Megúsztad, legközelebb húzz bele! 📚',
    1: 'Ajjaj... de semmi gond, ki fogod javítani! ❤️‍🩹',
  };

  /// Custom reveal messages per grade value (`1`–`5`) for Surprise Grades.
  Map<int, String> get surpriseGradeMessages {
    final result = Map<int, String>.from(defaultSurpriseGradeMessages);
    final raw = extras['surpriseGradeMessages'];
    if (raw is Map) {
      for (final entry in raw.entries) {
        final grade = int.tryParse(entry.key.toString().trim());
        final text = entry.value?.toString().trim() ?? '';
        if (grade != null && grade >= 1 && grade <= 5 && text.isNotEmpty) {
          result[grade] = text;
        }
      }
    }
    return result;
  }

  String surpriseGradeMessageFor(int? gradeValue) {
    if (gradeValue == null || gradeValue < 1 || gradeValue > 5) {
      return 'Új értékelés érkezett!';
    }
    return surpriseGradeMessages[gradeValue] ??
        defaultSurpriseGradeMessages[gradeValue] ??
        'Új értékelés érkezett!';
  }

  UserProfilePrefs withSurpriseGradeMessages(Map<int, String> messages) {
    final encoded = <String, String>{};
    for (int g = 1; g <= 5; g++) {
      final clean = (messages[g] ?? '').trim();
      if (clean.isNotEmpty) {
        encoded['$g'] = clean;
      }
    }
    return withExtra('surpriseGradeMessages', encoded);
  }

  /// Whether the user has explicitly toggled Christmas Mode on or off.
  /// When `false`, December seasonal auto-enable may activate Christmas Mode
  /// without ever overriding an explicit user opt-out.
  bool get christmasModeUserToggled =>
      extras['christmasModeUserToggled'] == true;

  /// Updates [christmasModeEnabled], persists explicit user opt-in/opt-out,
  /// and automatically syncs the Christmas launcher icon:
  /// - Outside December 1–31 (unless [devForceChristmasModeEnabled] is true),
  ///   manual activation is blocked and [christmasModeEnabled] stays `false`.
  /// - Turning ON in December saves the current non-Christmas icon to
  ///   [previousNormalIcon] and switches to a Christmas icon.
  /// - Turning OFF restores [previousNormalIcon].
  UserProfilePrefs withChristmasMode(
    bool enabled, {
    bool userExplicit = true,
    DateTime? now,
  }) {
    if (enabled && !isChristmasToggleAvailableAt(now: now)) {
      return copyWith(christmasModeEnabled: false);
    }
    final nextExtras = Map<String, dynamic>.from(extras);
    if (userExplicit) {
      nextExtras['christmasModeUserToggled'] = true;
    }
    String nextIcon = appIconPreset;
    if (enabled) {
      if (!isChristmasIconId(appIconPreset) &&
          appIconPreset != 'icon_fityma') {
        nextExtras['previousNormalIcon'] =
            appIconPreset.trim().isEmpty ? 'default' : appIconPreset.trim();
      }
      if (!isNewChristmasIconId(appIconPreset)) {
        nextIcon = themeStyle == AppThemeStyle.oledPureBlack
            ? 'icon_christmas_cookies_oled'
            : 'icon_christmas_cookies_red';
      }
    } else {
      final restored = (nextExtras['previousNormalIcon'] as String?)?.trim();
      if (restored != null &&
          restored.isNotEmpty &&
          !isChristmasIconId(restored)) {
        nextIcon = restored;
      } else if (isChristmasIconId(appIconPreset)) {
        nextIcon = 'default';
      }
    }
    return copyWith(
      christmasModeEnabled: enabled,
      appIconPreset: nextIcon,
      extras: nextExtras,
    );
  }

  /// Gracefully enables Christmas Mode during December if the user hasn't
  /// explicitly turned it off, and strictly disables it outside December 1–31
  /// (unless Developer Settings forces it for testing).
  UserProfilePrefs applySeasonalChristmasDefault({DateTime? now}) {
    final inSeason = isChristmasSeason(now: now);
    if (!inSeason && !devForceChristmasModeEnabled) {
      if (christmasModeEnabled) {
        return copyWith(christmasModeEnabled: false);
      }
      return this;
    }
    if (inSeason && !christmasModeEnabled && !christmasModeUserToggled) {
      return withChristmasMode(true, userExplicit: false, now: now);
    }
    return this;
  }

  /// Navigation: whether horizontal swipe gestures switch sub-tabs (default)
  /// or switch the main bottom-navigation tabs.
  HorizontalSwipeTarget get horizontalSwipeTarget =>
      HorizontalSwipeTarget.fromKey(extras['horizontalSwipeTarget'] as String?);

  UserProfilePrefs withHorizontalSwipeTarget(HorizontalSwipeTarget target) =>
      withExtra('horizontalSwipeTarget', target.key);

  /// Active bottom navigation bar destinations (min 2, max 5, ordered).
  List<BottomNavDestination> get bottomNavDestinations {
    final raw = extras['bottomNavDestinations'];
    if (raw is List) {
      final parsed = raw
          .map((e) => BottomNavDestination.fromId(e?.toString()))
          .whereType<BottomNavDestination>()
          .toList(growable: false);
      if (parsed.length >= BottomNavDestination.minTabs) {
        return BottomNavDestination.sanitize(parsed);
      }
    }
    return BottomNavDestination.defaultTabs;
  }

  UserProfilePrefs withBottomNavDestinations(
    List<BottomNavDestination> destinations,
  ) {
    final sanitized = BottomNavDestination.sanitize(destinations);
    return withExtra(
      'bottomNavDestinations',
      sanitized.map((d) => d.id).toList(growable: false),
    );
  }

  /// Grades: whether the vocational Scholarship Calculator (`Ösztöndíj kalkulátor`)
  /// is enabled. When disabled, replaced with a clean overall average & grade
  /// count summary card/sheet (ideal for elementary and gimnázium students).
  bool get scholarshipCalculatorEnabled =>
      (extras['scholarshipCalculatorEnabled'] as bool?) ?? true;

  UserProfilePrefs withScholarshipCalculatorEnabled(bool enabled) =>
      withExtra('scholarshipCalculatorEnabled', enabled);

  /// Appearance: "Köszönés alatti szöveg" subtitle mode below the Főoldal greeting.
  GreetingSubtitleMode get greetingSubtitleMode {
    final raw = extras['greetingSubtitleMode'];
    return raw is String
        ? GreetingSubtitleMode.fromId(raw)
        : GreetingSubtitleMode.finishTime;
  }

  UserProfilePrefs withGreetingSubtitleMode(GreetingSubtitleMode mode) =>
      withExtra('greetingSubtitleMode', mode.id);

  /// Developer Options: CSS-style Custom Skin Engine toggle & raw CSS variables.
  bool get customSkinEnabled => extras['customSkinEnabled'] == true;

  String get customSkinCss {
    final raw = extras['customSkinCss'];
    if (raw is String && raw.trim().isNotEmpty) return raw;
    return CustomSkinConfig.defaultTemplateCss;
  }

  CustomSkinConfig get customSkinConfig =>
      CustomSkinConfig.parse(customSkinCss, enabled: customSkinEnabled);

  UserProfilePrefs withCustomSkin({bool? enabled, String? css}) {
    final updatedExtras = Map<String, dynamic>.from(extras);
    if (enabled != null) {
      updatedExtras['customSkinEnabled'] = enabled;
    }
    if (css != null) {
      updatedExtras['customSkinCss'] = css;
    }
    return copyWith(extras: updatedExtras);
  }

  /// `true` => "Ágazati alapoktatás (9-10. évf.)", `false` => "Szakirányú oktatás".
  bool get scholarshipBasicEducation => extras['scholarshipBasic'] == true;

  /// `technikum` or `szakkepzo`.
  String get scholarshipSchoolType =>
      extras['scholarshipSchoolType'] == 'szakkepzo' ? 'szakkepzo' : 'technikum';

  /// Configured scholarship target tier index (0-based into ScholarshipTier.tiers), if any.
  int? get scholarshipTargetTierIdx {
    final raw = extras['scholarshipTargetTierIdx'];
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    return null;
  }

  /// Configured explicit scholarship target average, if saved.
  double? get scholarshipTargetAverage {
    final raw = extras['scholarshipTargetAverage'];
    if (raw is num) return raw.toDouble();
    return null;
  }

  String get homeAddress => (extras['homeAddress'] as String?)?.trim() ?? '';
  double? get homeAddressLat => (extras['homeAddressLat'] as num?)?.toDouble();
  double? get homeAddressLon => (extras['homeAddressLon'] as num?)?.toDouble();

  String get schoolAddress => (extras['schoolAddress'] as String?)?.trim() ?? '';
  double? get schoolAddressLat =>
      (extras['schoolAddressLat'] as num?)?.toDouble();
  double? get schoolAddressLon =>
      (extras['schoolAddressLon'] as num?)?.toDouble();

  String get homeBusStop => transitHomeStation.trim();
  String get homeTrainStation =>
      (extras['homeTrainStation'] as String?)?.trim() ?? '';

  String get schoolBusStop => transitSchoolStation.trim();
  String get schoolTrainStation =>
      (extras['schoolTrainStation'] as String?)?.trim() ?? '';

  String get primaryHomeStop => homeBusStop.isNotEmpty
      ? homeBusStop
      : (homeTrainStation.isNotEmpty ? homeTrainStation : homeAddress);

  String get primarySchoolStop => schoolBusStop.isNotEmpty
      ? schoolBusStop
      : (schoolTrainStation.isNotEmpty ? schoolTrainStation : schoolAddress);

  /// Whether tram / metro / HÉV routes are permitted in MenetrendGO itineraries.
  bool get transitAllowTramSubway =>
      (extras['transitAllowTramSubway'] as bool?) ?? true;

  UserProfilePrefs withTransitAllowTramSubway(bool allow) =>
      withExtra('transitAllowTramSubway', allow);

  /// Per-weekday commute plan (1 = Hétfő … 5 = Péntek).
  /// Supports bidirectional keys:
  /// - Morning (`Odafele`): `morningLine`, `morningUseLocalBus` (falls back to `line` / `useLocalBus`)
  /// - Afternoon (`Hazafele`): `afternoonLine`, `afternoonUseLocalBus` (falls back to `line` / `useLocalBus`)
  Map<String, dynamic> commutePlanForWeekday(int weekday) {
    final raw = extras['commuteDays'];
    if (raw is Map && raw['$weekday'] is Map) {
      return Map<String, dynamic>.from(raw['$weekday'] as Map);
    }
    return const {};
  }

  UserProfilePrefs withExtra(String key, Object? value) {
    final next = Map<String, dynamic>.from(extras);
    if (value == null) {
      next.remove(key);
    } else {
      next[key] = value;
    }
    return copyWith(extras: next);
  }

  UserProfilePrefs withExtras(Map<String, Object?> updates) {
    final next = Map<String, dynamic>.from(extras);
    updates.forEach((key, value) {
      if (value == null) {
        next.remove(key);
      } else {
        next[key] = value;
      }
    });
    return copyWith(extras: next);
  }

  UserProfilePrefs withCommutePlan(int weekday, Map<String, dynamic> plan) {
    final days = <String, dynamic>{};
    final raw = extras['commuteDays'];
    if (raw is Map) {
      raw.forEach((k, v) => days[k.toString()] = v);
    }
    days['$weekday'] = plan;
    return withExtra('commuteDays', days);
  }

  /// True when both the home and school stops/addresses have been configured.
  bool get transitConfigured =>
      (homeBusStop.isNotEmpty ||
          homeTrainStation.isNotEmpty ||
          homeAddress.isNotEmpty) &&
      (schoolBusStop.isNotEmpty ||
          schoolTrainStation.isNotEmpty ||
          schoolAddress.isNotEmpty);

  Color colorForGrade(int? numericValue) {
    if (numericValue == null) return const Color(0xFF37474F);
    final argb =
        customGradeColors[numericValue] ?? defaultGradeColors[numericValue];
    return argb != null ? Color(argb) : const Color(0xFF37474F);
  }

  Color colorForAverage(double average) {
    final rounded = roundingConfig.evaluateRoundedGrade(average);
    return colorForGrade(rounded);
  }

  /// Resolves the rounding configuration for a specific subject key (`uid` or `name`),
  /// falling back to the global [roundingConfig].
  GradeRoundingConfig roundingForSubject(String subjectKey, [String? altKey]) {
    if (subjectRoundingOverrides.containsKey(subjectKey)) {
      return subjectRoundingOverrides[subjectKey]!;
    }
    if (altKey != null && subjectRoundingOverrides.containsKey(altKey)) {
      return subjectRoundingOverrides[altKey]!;
    }
    return roundingConfig;
  }

  /// Evaluates the rounded standing grade (1..5) for a subject using any per-subject override.
  int evaluateSubjectRoundedGrade(
    double average,
    String subjectKey, [
    String? altKey,
  ]) {
    return roundingForSubject(subjectKey, altKey).evaluateRoundedGrade(average);
  }

  /// Returns a custom accent color for a subject if set, or null.
  Color? customColorForSubject(String subjectKey, [String? altKey]) {
    final argb = subjectCustomColors[subjectKey] ??
        (altKey != null ? subjectCustomColors[altKey] : null);
    return argb != null ? Color(argb) : null;
  }

  /// Returns the display name for a subject, honoring local custom renames.
  String resolveSubjectName(String originalName, [String? subjectUid]) {
    if (subjectUid != null && subjectUid.isNotEmpty) {
      final byUid = subjectCustomNames[subjectUid]?.trim();
      if (byUid != null && byUid.isNotEmpty) return byUid;
    }
    final byName = subjectCustomNames[originalName]?.trim();
    if (byName != null && byName.isNotEmpty) return byName;
    return originalName;
  }

  /// Returns the display name for a teacher, honoring local custom renames.
  String resolveTeacherName(String? originalTeacher) {
    if (originalTeacher == null) return '';
    final trimmed = originalTeacher.trim();
    if (trimmed.isEmpty || trimmed.toLowerCase() == 'null') {
      return '';
    }
    final custom = teacherCustomNames[trimmed]?.trim();
    if (custom != null &&
        custom.isNotEmpty &&
        custom.toLowerCase() != 'null') {
      return custom;
    }
    return trimmed;
  }

  bool get isClassicAppIcon =>
      appIconPreset == 'classic' ||
      appIconPreset == 'icon_classic' ||
      appIconPreset == '.MainActivityClassic' ||
      appIconPreset == 'MainActivityClassic';

  bool get isChristmasCookiesOledAppIcon =>
      appIconPreset == 'icon_christmas_cookies_oled' ||
      appIconPreset == 'christmas_cookies_oled' ||
      appIconPreset == '.MainActivityIconChristmasCookiesOled' ||
      appIconPreset == 'MainActivityIconChristmasCookiesOled' ||
      appIconPreset == 'icon_christmas_oled' ||
      appIconPreset == 'christmas_oled' ||
      appIconPreset == '.MainActivityIconChristmasOled';

  bool get isChristmasCookiesRedAppIcon =>
      appIconPreset == 'icon_christmas_cookies_red' ||
      appIconPreset == 'christmas_cookies_red' ||
      appIconPreset == '.MainActivityIconChristmasCookiesRed' ||
      appIconPreset == 'MainActivityIconChristmasCookiesRed' ||
      appIconPreset == 'icon_christmas' ||
      appIconPreset == 'christmas' ||
      appIconPreset == '.MainActivityIconChristmas';

  String get resolvedAppIconId {
    if (fitymaModeEnabled) return 'icon_fityma';
    if (isClassicAppIcon) return 'classic';
    if (appIconPreset == 'icon_oled' ||
        appIconPreset == 'oled' ||
        appIconPreset == 'minimal_oled' ||
        appIconPreset == '.MainActivityOled') {
      return 'icon_oled';
    }
    if (isChristmasCookiesOledAppIcon) return 'icon_christmas_cookies_oled';
    if (isChristmasCookiesRedAppIcon) return 'icon_christmas_cookies_red';
    if (appIconPreset == 'icon_normal' ||
        appIconPreset == 'normal' ||
        appIconPreset == '.MainActivityNormal') {
      return 'icon_normal';
    }
    if (christmasModeEnabled) {
      return themeStyle == AppThemeStyle.oledPureBlack
          ? 'icon_christmas_cookies_oled'
          : 'icon_christmas_cookies_red';
    }
    return 'icon_normal';
  }

  String get activeAppIconAsset {
    if (fitymaModeEnabled) return 'assets/images/fityma-icon.png';
    if (isClassicAppIcon) return 'assets/images/tinta_icon_classic.png';
    if (isChristmasCookiesOledAppIcon) {
      return 'assets/icons/icon_christmas_cookies_oled.png';
    }
    if (isChristmasCookiesRedAppIcon) {
      return 'assets/icons/icon_christmas_cookies_red.png';
    }
    if (christmasModeEnabled &&
        (appIconPreset == 'default' || appIconPreset.isEmpty)) {
      return themeStyle == AppThemeStyle.oledPureBlack
          ? 'assets/icons/icon_christmas_cookies_oled.png'
          : 'assets/icons/icon_christmas_cookies_red.png';
    }
    return 'assets/images/tinta_icon.png';
  }

  UserProfilePrefs copyWith({
    String? nickname,
    bool clearNickname = false,
    int? avatarIconIndex,
    int? avatarColorIndex,
    String? customPhotoPath,
    bool clearCustomPhoto = false,
    AppThemeStyle? themeStyle,
    bool? useDynamicColor,
    int? seedColorValue,
    bool? showWeekends,
    bool? showCancelledLessons,
    Map<int, int>? customGradeColors,
    GradeRoundingConfig? roundingConfig,
    bool? developerModeUnlocked,
    bool? uwuModeEnabled,
    bool? christmasModeEnabled,
    bool? christmasReactiveCardSnowEnabled,
    String? appIconPreset,
    String? backgroundPreset,
    ModalCloseButtonMode? modalCloseMode,
    String? transitHomeStation,
    String? transitSchoolStation,
    bool? transitAllowCoach,
    bool? transitAllowTrain,
    bool? transitAllowLocalBus,
    double? walkingSpeedKmh,
    int? walkingDurationMinutes,
    int? transitAlertBufferMinutes,
    bool? transitNotificationsEnabled,
    bool? transitCardEnabled,
    int? walkHomeToBusMinutes,
    int? walkHomeToTrainMinutes,
    int? walkSchoolToBusMinutes,
    int? walkSchoolToTrainMinutes,
    bool? calcAllow200Weight,
    bool? liquidGlassEnabled,
    @Deprecated('Use liquidGlassEnabled instead') bool? cardBlurEnabled,
    LiquidGlassMode? liquidGlassMode,
    String? customBackdropPath,
    bool clearCustomBackdropPath = false,
    double? customBackdropDim,
    double? customBackdropLuminance,
    AnimatedBackdropPreset? animatedBackdropPreset,
    double? cardOpacity,
    double? cardBlurSigma,
    String? favoriteRoute1stPeriod,
    String? favoriteRoute2ndPeriod,
    Map<String, GradeRoundingConfig>? subjectRoundingOverrides,
    Map<String, int>? subjectCustomColors,
    Map<String, String>? subjectCustomNames,
    Map<String, String>? teacherCustomNames,
    Map<String, dynamic>? extras,
    bool? funGreetingsEnabled,
    GreetingSubtitleMode? greetingSubtitleMode,
  }) {
    final bool resolvedLiquidGlass =
        liquidGlassEnabled ?? cardBlurEnabled ?? this.liquidGlassEnabled;
    final bool nextUwu = uwuModeEnabled ?? this.uwuModeEnabled;
    final Map<String, dynamic> resolvedExtras;
    final bool needsExtrasCopy = funGreetingsEnabled != null ||
        greetingSubtitleMode != null ||
        (uwuModeEnabled == true &&
            (extras ?? this.extras)['devMommyModeEnabled'] == true);
    if (needsExtrasCopy) {
      resolvedExtras = Map<String, dynamic>.from(extras ?? this.extras);
      if (funGreetingsEnabled != null) {
        resolvedExtras['funGreetingsEnabled'] = funGreetingsEnabled;
      }
      if (greetingSubtitleMode != null) {
        resolvedExtras['greetingSubtitleMode'] = greetingSubtitleMode.id;
      }
      if (uwuModeEnabled == true) {
        resolvedExtras['devMommyModeEnabled'] = false;
      }
    } else {
      resolvedExtras = extras ?? this.extras;
    }
    return UserProfilePrefs(
      nickname: clearNickname ? null : (nickname ?? this.nickname),
      avatarIconIndex: avatarIconIndex ?? this.avatarIconIndex,
      avatarColorIndex: avatarColorIndex ?? this.avatarColorIndex,
      customPhotoPath:
          clearCustomPhoto ? null : (customPhotoPath ?? this.customPhotoPath),
      themeStyle: themeStyle ?? this.themeStyle,
      useDynamicColor: useDynamicColor ?? this.useDynamicColor,
      seedColorValue: seedColorValue ?? this.seedColorValue,
      showWeekends: showWeekends ?? this.showWeekends,
      showCancelledLessons: showCancelledLessons ?? this.showCancelledLessons,
      customGradeColors: customGradeColors ?? this.customGradeColors,
      roundingConfig: roundingConfig ?? this.roundingConfig,
      developerModeUnlocked:
          developerModeUnlocked ?? this.developerModeUnlocked,
      uwuModeEnabled: nextUwu,
      christmasModeEnabled: christmasModeEnabled ?? this.christmasModeEnabled,
      christmasReactiveCardSnowEnabled: christmasReactiveCardSnowEnabled ??
          this.christmasReactiveCardSnowEnabled,
      appIconPreset: appIconPreset ?? this.appIconPreset,
      backgroundPreset: backgroundPreset ?? this.backgroundPreset,
      modalCloseMode: modalCloseMode ?? this.modalCloseMode,
      transitHomeStation: transitHomeStation ?? this.transitHomeStation,
      transitSchoolStation: transitSchoolStation ?? this.transitSchoolStation,
      transitAllowCoach: transitAllowCoach ?? this.transitAllowCoach,
      transitAllowTrain: transitAllowTrain ?? this.transitAllowTrain,
      transitAllowLocalBus: transitAllowLocalBus ?? this.transitAllowLocalBus,
      walkingSpeedKmh: walkingSpeedKmh ?? this.walkingSpeedKmh,
      walkingDurationMinutes:
          walkingDurationMinutes ?? this.walkingDurationMinutes,
      transitAlertBufferMinutes:
          transitAlertBufferMinutes ?? this.transitAlertBufferMinutes,
      transitNotificationsEnabled:
          transitNotificationsEnabled ?? this.transitNotificationsEnabled,
      transitCardEnabled: transitCardEnabled ?? this.transitCardEnabled,
      walkHomeToBusMinutes: walkHomeToBusMinutes ?? this.walkHomeToBusMinutes,
      walkHomeToTrainMinutes: walkHomeToTrainMinutes ?? this.walkHomeToTrainMinutes,
      walkSchoolToBusMinutes: walkSchoolToBusMinutes ?? this.walkSchoolToBusMinutes,
      walkSchoolToTrainMinutes: walkSchoolToTrainMinutes ?? this.walkSchoolToTrainMinutes,
      calcAllow200Weight: calcAllow200Weight ?? this.calcAllow200Weight,
      liquidGlassEnabled: resolvedLiquidGlass,
      liquidGlassMode: liquidGlassMode ?? this.liquidGlassMode,
      customBackdropPath: clearCustomBackdropPath
          ? null
          : (customBackdropPath ?? this.customBackdropPath),
      customBackdropDim:
          (customBackdropDim ?? this.customBackdropDim).clamp(0.0, 0.75),
      customBackdropLuminance:
          (customBackdropLuminance ?? this.customBackdropLuminance)
              .clamp(0.0, 1.0),
      animatedBackdropPreset:
          animatedBackdropPreset ?? this.animatedBackdropPreset,
      cardOpacity: cardOpacity ?? this.cardOpacity,
      cardBlurSigma: cardBlurSigma ?? this.cardBlurSigma,
      favoriteRoute1stPeriod:
          favoriteRoute1stPeriod ?? this.favoriteRoute1stPeriod,
      favoriteRoute2ndPeriod:
          favoriteRoute2ndPeriod ?? this.favoriteRoute2ndPeriod,
      subjectRoundingOverrides:
          subjectRoundingOverrides ?? this.subjectRoundingOverrides,
      subjectCustomColors: subjectCustomColors ?? this.subjectCustomColors,
      subjectCustomNames: subjectCustomNames ?? this.subjectCustomNames,
      teacherCustomNames: teacherCustomNames ?? this.teacherCustomNames,
      extras: resolvedExtras,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'schemaVersion': 3,
      'nickname': nickname,
      'avatarIconIndex': avatarIconIndex,
      'avatarColorIndex': avatarColorIndex,
      'customPhotoPath': customPhotoPath,
      'themeStyle': themeStyle.name,
      'useDynamicColor': useDynamicColor,
      'seedColorValue': seedColorValue,
      'showWeekends': showWeekends,
      'showCancelledLessons': showCancelledLessons,
      'customGradeColors':
          customGradeColors.map((k, v) => MapEntry(k.toString(), v)),
      'roundingConfig': roundingConfig.toJson(),
      'developerModeUnlocked': developerModeUnlocked,
      'uwuModeEnabled': uwuModeEnabled,
      'christmasModeEnabled': christmasModeEnabled,
      'christmasReactiveCardSnowEnabled': christmasReactiveCardSnowEnabled,
      'appIconPreset': appIconPreset,
      'backgroundPreset': backgroundPreset,
      'modalCloseMode': modalCloseMode.name,
      'transitHomeStation': transitHomeStation,
      'transitSchoolStation': transitSchoolStation,
      'transitAllowCoach': transitAllowCoach,
      'transitAllowTrain': transitAllowTrain,
      'transitAllowLocalBus': transitAllowLocalBus,
      'walkingSpeedKmh': walkingSpeedKmh,
      'walkingDurationMinutes': walkingDurationMinutes,
      'transitAlertBufferMinutes': transitAlertBufferMinutes,
      'transitNotificationsEnabled': transitNotificationsEnabled,
      'transitCardEnabled': transitCardEnabled,
      'walkHomeToBusMinutes': walkHomeToBusMinutes,
      'walkHomeToTrainMinutes': walkHomeToTrainMinutes,
      'walkSchoolToBusMinutes': walkSchoolToBusMinutes,
      'walkSchoolToTrainMinutes': walkSchoolToTrainMinutes,
      'calcAllow200Weight': calcAllow200Weight,
      'liquidGlassEnabled': liquidGlassEnabled,
      'liquidGlassMode': liquidGlassMode.name,
      'customBackdropPath': customBackdropPath,
      'customBackdropDim': customBackdropDim,
      'customBackdropLuminance': customBackdropLuminance,
      'animatedBackdropPreset': animatedBackdropPreset.name,
      'cardOpacity': cardOpacity,
      'cardBlurSigma': cardBlurSigma,
      'favoriteRoute1stPeriod': favoriteRoute1stPeriod,
      'favoriteRoute2ndPeriod': favoriteRoute2ndPeriod,
      'subjectRoundingOverrides':
          subjectRoundingOverrides.map((k, v) => MapEntry(k, v.toJson())),
      'subjectCustomColors': subjectCustomColors,
      'subjectCustomNames': subjectCustomNames,
      'teacherCustomNames': teacherCustomNames,
      'extras': extras,
    };
  }

  String toExportJsonString() =>
      const JsonEncoder.withIndent('  ').convert(toJson());

  factory UserProfilePrefs.fromJson(Map<String, dynamic> json) {
    final rawNick = (json['nickname'] as String?)?.trim();
    final photoPath = (json['customPhotoPath'] as String?)?.trim();
    final themeName = json['themeStyle'] as String?;
    final themeStyle = AppThemeStyle.values.firstWhere(
      (e) => e.name == themeName,
      orElse: () => AppThemeStyle.oledPureBlack,
    );
    final modalCloseName = json['modalCloseMode'] as String?;
    final modalCloseMode = ModalCloseButtonMode.values.firstWhere(
      (e) => e.name == modalCloseName,
      orElse: () => ModalCloseButtonMode.onlyX,
    );

    final gradeColors = Map<int, int>.from(defaultGradeColors);
    final rawGradeColors = json['customGradeColors'];
    if (rawGradeColors is Map) {
      for (final entry in rawGradeColors.entries) {
        final k = int.tryParse(entry.key.toString());
        final v = entry.value;
        if (k != null && v is num) {
          final parsed = v.toInt();
          if (k == 3 && (parsed == 0xFFF9A825 || parsed == 0xFFD97706)) {
            gradeColors[k] = 0xFFEAB308;
          } else if (k == 2 && parsed == 0xFFEF6C00) {
            gradeColors[k] = 0xFFF97316;
          } else if (k == 1 && parsed == 0xFFC62828) {
            gradeColors[k] = 0xFFEF4444;
          } else {
            gradeColors[k] = parsed;
          }
        }
      }
    }

    GradeRoundingConfig rounding = const GradeRoundingConfig();
    if (json['roundingConfig'] is Map<String, dynamic>) {
      rounding = GradeRoundingConfig.fromJson(
        json['roundingConfig'] as Map<String, dynamic>,
      );
    } else if (json['roundingConfig'] is Map) {
      rounding = GradeRoundingConfig.fromJson(
        Map<String, dynamic>.from(json['roundingConfig'] as Map),
      );
    }

    final subjRounding = <String, GradeRoundingConfig>{};
    if (json['subjectRoundingOverrides'] is Map) {
      for (final entry in (json['subjectRoundingOverrides'] as Map).entries) {
        if (entry.value is Map) {
          subjRounding[entry.key.toString()] = GradeRoundingConfig.fromJson(
            Map<String, dynamic>.from(entry.value as Map),
          );
        }
      }
    }

    final subjColors = <String, int>{};
    if (json['subjectCustomColors'] is Map) {
      for (final entry in (json['subjectCustomColors'] as Map).entries) {
        if (entry.value is num) {
          subjColors[entry.key.toString()] = (entry.value as num).toInt();
        }
      }
    }

    final subjNames = <String, String>{};
    if (json['subjectCustomNames'] is Map) {
      for (final entry in (json['subjectCustomNames'] as Map).entries) {
        final v = entry.value?.toString().trim() ?? '';
        if (v.isNotEmpty) {
          subjNames[entry.key.toString()] = v;
        }
      }
    }

    final teacherNames = <String, String>{};
    if (json['teacherCustomNames'] is Map) {
      for (final entry in (json['teacherCustomNames'] as Map).entries) {
        final v = entry.value?.toString().trim() ?? '';
        if (v.isNotEmpty) {
          teacherNames[entry.key.toString()] = v;
        }
      }
    }

    return UserProfilePrefs(
      nickname: (rawNick != null && rawNick.isNotEmpty) ? rawNick : null,
      avatarIconIndex: (json['avatarIconIndex'] as num?)?.toInt() ?? 0,
      avatarColorIndex: (json['avatarColorIndex'] as num?)?.toInt() ?? 0,
      customPhotoPath:
          (photoPath != null && photoPath.isNotEmpty) ? photoPath : null,
      themeStyle: themeStyle,
      useDynamicColor: json['useDynamicColor'] == true,
      seedColorValue: (json['seedColorValue'] as num?)?.toInt() ?? 0xFF4DA3FF,
      showWeekends: json['showWeekends'] == true,
      showCancelledLessons: json['showCancelledLessons'] != false,
      customGradeColors: gradeColors,
      roundingConfig: rounding,
      developerModeUnlocked: json['developerModeUnlocked'] == true,
      uwuModeEnabled: json['uwuModeEnabled'] == true,
      christmasModeEnabled: json['christmasModeEnabled'] == true,
      christmasReactiveCardSnowEnabled:
          json['christmasReactiveCardSnowEnabled'] == true,
      appIconPreset: (json['appIconPreset'] as String?) ?? 'default',
      backgroundPreset: (json['backgroundPreset'] as String?) ?? 'pure_oled',
      modalCloseMode: modalCloseMode,
      transitHomeStation:
          (json['transitHomeStation'] as String?)?.trim().isNotEmpty == true
              ? (json['transitHomeStation'] as String).trim()
              : '',
      transitSchoolStation:
          (json['transitSchoolStation'] as String?)?.trim().isNotEmpty == true
              ? (json['transitSchoolStation'] as String).trim()
              : '',
      transitAllowCoach: json['transitAllowCoach'] != false,
      transitAllowTrain: json['transitAllowTrain'] != false,
      transitAllowLocalBus: json['transitAllowLocalBus'] != false,
      walkingSpeedKmh: (json['walkingSpeedKmh'] as num?)?.toDouble() ?? 5.0,
      walkingDurationMinutes:
          (json['walkingDurationMinutes'] as num?)?.toInt() ?? 10,
      transitAlertBufferMinutes:
          (json['transitAlertBufferMinutes'] as num?)?.toInt() ?? 5,
      transitNotificationsEnabled: json['transitNotificationsEnabled'] != false,
      transitCardEnabled: json['transitCardEnabled'] == true,
      walkHomeToBusMinutes: (json['walkHomeToBusMinutes'] as num?)?.toInt().clamp(0, 60) ?? 8,
      walkHomeToTrainMinutes: (json['walkHomeToTrainMinutes'] as num?)?.toInt().clamp(0, 60) ?? 12,
      walkSchoolToBusMinutes: (json['walkSchoolToBusMinutes'] as num?)?.toInt().clamp(0, 60) ?? 5,
      walkSchoolToTrainMinutes: (json['walkSchoolToTrainMinutes'] as num?)?.toInt().clamp(0, 60) ?? 15,
      calcAllow200Weight: json['calcAllow200Weight'] == true,
      liquidGlassEnabled: _parseBool(
        json['liquidGlassEnabled'] ??
            json['cardBlurEnabled'] ??
            json['softBlur'],
      ),
      liquidGlassMode: LiquidGlassMode.fromName(json['liquidGlassMode'] as String?),
      customBackdropPath:
          (json['customBackdropPath'] as String?)?.trim().isNotEmpty == true
              ? (json['customBackdropPath'] as String).trim()
              : null,
      customBackdropDim:
          ((json['customBackdropDim'] as num?)?.toDouble() ?? 0.35)
              .clamp(0.0, 0.75),
      customBackdropLuminance:
          ((json['customBackdropLuminance'] as num?)?.toDouble() ?? 0.15)
              .clamp(0.0, 1.0),
      animatedBackdropPreset: AnimatedBackdropPreset.fromName(
        json['animatedBackdropPreset'] as String?,
      ),
      cardOpacity: ((json['cardOpacity'] as num?)?.toDouble() ?? 0.9).clamp(0.0, 1.0),
      cardBlurSigma: ((json['cardBlurSigma'] as num?)?.toDouble() ?? 4.0).clamp(2.0, 8.0),
      favoriteRoute1stPeriod:
          (json['favoriteRoute1stPeriod'] as String?) ?? '',
      favoriteRoute2ndPeriod:
          (json['favoriteRoute2ndPeriod'] as String?) ?? '',
      subjectRoundingOverrides: subjRounding,
      subjectCustomColors: subjColors,
      subjectCustomNames: subjNames,
      teacherCustomNames: teacherNames,
      extras: () {
        final map = json['extras'] is Map
            ? Map<String, dynamic>.from(json['extras'] as Map)
            : <String, dynamic>{};
        if (json['greetingSubtitleMode'] is String &&
            !map.containsKey('greetingSubtitleMode')) {
          map['greetingSubtitleMode'] = json['greetingSubtitleMode'];
        }
        return map;
      }(),
    );
  }

  factory UserProfilePrefs.fromExportJsonString(String rawJson) {
    final decoded = jsonDecode(rawJson);
    if (decoded is! Map) {
      throw const FormatException('Érvénytelen JSON beállításfájl.');
    }
    return UserProfilePrefs.fromJson(Map<String, dynamic>.from(decoded));
  }
}

/// Represents an authenticated E-Kréta session persisted in secure storage.
class StoredSession {
  final String accessToken;
  final String refreshToken;
  final String idToken;
  final String instituteCode;
  final String? userName;
  final DateTime expiresAt;

  const StoredSession({
    required this.accessToken,
    required this.refreshToken,
    required this.idToken,
    required this.instituteCode,
    this.userName,
    required this.expiresAt,
  });

  bool get isExpired =>
      DateTime.now().isAfter(expiresAt.subtract(const Duration(minutes: 2)));

  /// Creates a [StoredSession] from a [TokenGrantResponse] and extracts
  /// `kreta:institute_code` and `kreta:user_name` from the JWT claims.
  factory StoredSession.fromTokenGrant(
    TokenGrantResponse grant, {
    String? fallbackInstituteCode,
    String? fallbackIdToken,
    String? fallbackUserName,
  }) {
    final effectiveIdToken = grant.idToken.trim().isNotEmpty
        ? grant.idToken.trim()
        : (fallbackIdToken?.trim() ?? '');
    final accessClaims = KretaAuthConfig.decodeJwtPayload(grant.accessToken);
    final claims = <String, dynamic>{
      ...KretaAuthConfig.decodeJwtPayload(effectiveIdToken),
      ...accessClaims,
    };

    final claimIss =
        (claims['kreta:institute_code'] ?? claims['institute_code'])
            ?.toString()
            .trim();
    final resolvedIss = (claimIss != null && claimIss.isNotEmpty)
        ? claimIss
        : (fallbackInstituteCode?.trim() ?? '');

    if (resolvedIss.isEmpty) {
      throw const FormatException(
        'Could not determine institution code (kreta:institute_code) from JWT token.',
      );
    }

    final claimUser =
        (claims['kreta:user_name'] ?? claims['sub'])?.toString().trim();
    final resolvedUser = (claimUser != null && claimUser.isNotEmpty)
        ? claimUser
        : (fallbackUserName?.trim().isNotEmpty == true
            ? fallbackUserName!.trim()
            : null);

    final fallbackDuration =
        Duration(seconds: grant.expiresIn > 0 ? grant.expiresIn : 1800);
    DateTime expiresAt = DateTime.now().add(fallbackDuration);
    final accessExpClaim = accessClaims['exp'];
    if (accessExpClaim is num) {
      final parsedExp =
          DateTime.fromMillisecondsSinceEpoch(accessExpClaim.toInt() * 1000);
      if (parsedExp.isAfter(DateTime.now())) {
        expiresAt = parsedExp;
      }
    }

    return StoredSession(
      accessToken: grant.accessToken,
      refreshToken: refreshTokenOrEmpty(grant.refreshToken),
      idToken: effectiveIdToken,
      instituteCode: resolvedIss,
      userName: resolvedUser,
      expiresAt: expiresAt,
    );
  }

  static String refreshTokenOrEmpty(String token) => token;
}

/// Permanent, retry-verified `invalid_grant` response returned by the KRÉTA
/// OAuth2 token endpoint after cross-checking local & external token stores
/// and retrying once to rule out concurrent rotation or transient glitches.
class VerifiedInvalidGrantException extends InvalidGrantException {
  final int httpStatusCode;
  final String responseBody;
  final String caller;

  const VerifiedInvalidGrantException({
    required this.httpStatusCode,
    required this.responseBody,
    this.caller = 'TokenStorageService.refreshToken',
  }) : super();

  @override
  String toString() =>
      'VerifiedInvalidGrantException(caller: $caller, httpStatus: $httpStatusCode, body: $responseBody)';
}

/// Diagnostic snapshot persisted under SharedPreferences key
/// `'last_logout_reason'` whenever a session is cleared or redirected to
/// `LoginScreen`.
class LogoutDiagnosticEntry {
  final DateTime timestamp;
  final String caller;
  final String reason;
  final int? httpStatusCode;
  final String? errorBody;

  const LogoutDiagnosticEntry({
    required this.timestamp,
    required this.caller,
    required this.reason,
    this.httpStatusCode,
    this.errorBody,
  });

  Map<String, dynamic> toJson() => {
        'timestamp': timestamp.toIso8601String(),
        'caller': caller,
        'reason': reason,
        if (httpStatusCode != null) 'httpStatusCode': httpStatusCode,
        if (errorBody != null && errorBody!.isNotEmpty) 'errorBody': errorBody,
      };

  factory LogoutDiagnosticEntry.fromJson(Map<String, dynamic> json) {
    return LogoutDiagnosticEntry(
      timestamp: DateTime.tryParse(json['timestamp']?.toString() ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
      caller: json['caller']?.toString() ?? 'unknown',
      reason: json['reason']?.toString() ?? 'Ismeretlen ok',
      httpStatusCode: json['httpStatusCode'] is num
          ? (json['httpStatusCode'] as num).toInt()
          : int.tryParse(json['httpStatusCode']?.toString() ?? ''),
      errorBody: json['errorBody']?.toString(),
    );
  }

  String toDiagnosticSummary() {
    final buf = StringBuffer()
      ..writeln('Időpont: ${timestamp.toLocal().toIso8601String()}')
      ..writeln('Hívó: $caller')
      ..writeln('Ok: $reason');
    if (httpStatusCode != null) {
      buf.writeln('HTTP státusz: $httpStatusCode');
    }
    if (errorBody != null && errorBody!.trim().isNotEmpty) {
      buf.writeln('Válasz / hiba: ${errorBody!.trim()}');
    }
    return buf.toString().trim();
  }
}

/// Single auth lifecycle event persisted in the rolling 25-entry timeline in
/// [SharedPreferences] for debugging in Developer Options.
class AuthEventEntry {
  final DateTime timestamp;
  final String caller;
  final String action;
  final int? httpStatus;
  final String? errorSnippet;

  const AuthEventEntry({
    required this.timestamp,
    required this.caller,
    required this.action,
    this.httpStatus,
    this.errorSnippet,
  });

  Map<String, dynamic> toJson() => {
        'timestamp': timestamp.toIso8601String(),
        'caller': caller,
        'action': action,
        if (httpStatus != null) 'httpStatus': httpStatus,
        if (errorSnippet != null && errorSnippet!.isNotEmpty)
          'errorSnippet': errorSnippet,
      };

  factory AuthEventEntry.fromJson(Map<String, dynamic> json) {
    return AuthEventEntry(
      timestamp: DateTime.tryParse(json['timestamp']?.toString() ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
      caller: json['caller']?.toString() ?? 'unknown',
      action: json['action']?.toString() ?? 'event',
      httpStatus: json['httpStatus'] is num
          ? (json['httpStatus'] as num).toInt()
          : int.tryParse(json['httpStatus']?.toString() ?? ''),
      errorSnippet: json['errorSnippet']?.toString(),
    );
  }

  String toCompactLine() {
    final ts = timestamp.toLocal().toIso8601String();
    final statusPart = httpStatus != null ? ' [HTTP $httpStatus]' : '';
    final errPart = (errorSnippet != null && errorSnippet!.trim().isNotEmpty)
        ? ' - ${errorSnippet!.trim()}'
        : '';
    return '[$ts] $caller :: $action$statusPart$errPart';
  }
}

/// Manages encrypted persistence of OAuth2 tokens and user profile preferences
/// via [FlutterSecureStorage].
class TokenStorageService {
  static const _keyAccessToken = 'kreta_access_token';
  static const _keyRefreshToken = 'kreta_refresh_token';
  static const _keyIdToken = 'kreta_id_token';
  static const _keyInstituteCode = 'kreta_institute_code';
  static const _keyUserName = 'kreta_user_name';
  static const _keyExpiresAt = 'kreta_expires_at';

  static const _keyCustomNickname = 'kreta_custom_nickname';
  static const _keyAvatarIconIndex = 'kreta_avatar_icon_idx';
  static const _keyAvatarColorIndex = 'kreta_avatar_color_idx';
  static const _keyCustomPhotoPath = 'kreta_custom_photo_path';
  static const _keyThemeStyle = 'kreta_theme_style';
  static const _keyUseDynamicColor = 'kreta_use_dynamic_color';
  static const _keySeedColorValue = 'kreta_seed_color_val';
  static const _keyShowWeekends = 'kreta_show_weekends';
  static const _keyShowCancelledLessons = 'kreta_show_cancelled_lessons';
  static const _keyCustomGradeColors = 'kreta_custom_grade_colors';
  static const _keyRoundingConfig = 'kreta_rounding_config';
  static const _keyDeveloperModeUnlocked = 'kreta_dev_mode_unlocked';
  static const _keyUwuModeEnabled = 'kreta_uwu_mode_enabled';
  static const _keyChristmasModeEnabled = 'kreta_christmas_mode_enabled';
  static const _keyChristmasReactiveCardSnow =
      'kreta_christmas_reactive_card_snow';
  static const _keyAppIconPreset = 'kreta_app_icon_preset';
  static const _keyBackgroundPreset = 'kreta_background_preset';
  static const _keyModalCloseMode = 'kreta_modal_close_mode';
  static const _keyTransitHomeStation = 'kreta_transit_home_station';
  static const _keyTransitSchoolStation = 'kreta_transit_school_station';
  static const _keyTransitAllowCoach = 'kreta_transit_allow_coach';
  static const _keyTransitAllowTrain = 'kreta_transit_allow_train';
  static const _keyTransitAllowLocalBus = 'kreta_transit_allow_local_bus';
  static const _keyWalkingSpeedKmh = 'kreta_walking_speed_kmh';
  static const _keyWalkingDurationMinutes = 'kreta_walking_duration_min';
  static const _keyTransitAlertBufferMinutes = 'kreta_transit_alert_buffer_min';
  static const _keyTransitNotificationsEnabled = 'kreta_transit_notifs_enabled';
  static const _keyTransitCardEnabled = 'kreta_transit_card_enabled';
  static const _keyWalkHomeToBusMinutes = 'kreta_walk_home_bus';
  static const _keyWalkHomeToTrainMinutes = 'kreta_walk_home_train';
  static const _keyWalkSchoolToBusMinutes = 'kreta_walk_school_bus';
  static const _keyWalkSchoolToTrainMinutes = 'kreta_walk_school_train';
  static const _keyCalcAllow200Weight = 'kreta_calc_allow_200';
  static const _keyLiquidGlassEnabled = 'kreta_liquid_glass_enabled';
  static const _keyCardBlurEnabled = 'kreta_card_blur_enabled';
  static const _keyLiquidGlassMode = 'kreta_liquid_glass_mode';
  static const _keyCustomBackdropPath = 'kreta_custom_backdrop_path';
  static const _keyCustomBackdropDim = 'kreta_custom_backdrop_dim';
  static const _keyCustomBackdropLuminance = 'kreta_custom_backdrop_luminance';
  static const _keyAnimatedBackdropPreset = 'kreta_animated_backdrop_preset';
  static const _keyCardOpacity = 'kreta_card_opacity';
  static const _keyCardBlurSigma = 'kreta_card_blur_sigma';
  static const _keyFavoriteRoute1stPeriod = 'kreta_fav_route_1st';
  static const _keyFavoriteRoute2ndPeriod = 'kreta_fav_route_2nd';
  static const _keySubjectRoundingOverrides = 'kreta_subj_rounding_overrides';
  static const _keySubjectCustomColors = 'kreta_subj_custom_colors';
  static const _keySubjectCustomNames = 'kreta_subj_custom_names';
  static const _keyTeacherCustomNames = 'kreta_teacher_custom_names';
  static const _keyExtras = 'kreta_extras_json';
  static const _keyReadMessageIds = 'kreta_read_message_ids';
  static const _keyDashboardCachePrefix = 'kreta_dashboard_cache_v1_';
  static const String sharedPrefsProfileKey = 'tinta_profile_prefs_v1';
  static const String _keySharedPrefsSessionBackup = 'kreta_session_backup_v2';
  static const List<String> _legacySharedPrefsTokenKeys = <String>[
    _keySharedPrefsSessionBackup,
    _keyAccessToken,
    _keyRefreshToken,
    _keyIdToken,
  ];
  static const String lastLogoutReasonKey = 'last_logout_reason';
  static const String authEventTimelineKey = 'tinta_auth_event_timeline_v1';
  static const int maxAuthEventTimelineEntries = 25;
  static const String _keyHasEverLoggedIn = 'tinta_has_ever_logged_in_v1';

  static final Map<String, Completer<bool>> _refreshCompleters =
      <String, Completer<bool>>{};
  static final Map<String, Object?> _lastRefreshErrors =
      <String, Object?>{};
  static int _sessionGeneration = 0;
  static StoredSession? _lastRefreshedSession;
  static StoredSession? get latestSession => _lastRefreshedSession;
  static final ValueNotifier<StoredSession?> sessionNotifier =
      ValueNotifier<StoredSession?>(null);

  /// Non-null whenever the KRÉTA auth server has permanently rejected our
  /// refresh token (`invalid_grant`) after retries. Under our Zero Auto-Kick
  /// Policy, the user stays inside the app viewing cached data and sees a
  /// non-destructive re-authentication banner instead of being kicked out.
  static final ValueNotifier<String?> reauthRequiredNotifier =
      ValueNotifier<String?>(null);

  static void markReauthRequired(String reason) {
    reauthRequiredNotifier.value = reason;
  }

  static void clearReauthRequired() {
    if (reauthRequiredNotifier.value != null) {
      reauthRequiredNotifier.value = null;
    }
  }

  /// Optional external fallback loader (registered on Android by
  /// `WearSyncService`) to recover rotated tokens cached natively in
  /// `WearSessionBridge` when KeyStore or Dart storage lags behind.
  static Future<StoredSession?> Function()? externalSessionFallbackLoader;

  /// Delay before retrying a suspected `invalid_grant` once to rule out
  /// concurrent rotation or transient IdP races.
  static Duration invalidGrantRetryDelay = const Duration(milliseconds: 400);

  /// Exponential backoff delays for up to 3 transient refresh retries
  /// (network failures, timeouts, 429, 5xx, or non-`invalid_grant` glitches).
  /// Configurable in unit tests for deterministic fast execution.
  static List<Duration> transientRefreshRetryDelays = const [
    Duration(seconds: 1),
    Duration(seconds: 3),
    Duration(seconds: 5),
  ];

  /// Backoff delays used when Android KeyStore / EncryptedSharedPreferences
  /// throws or returns transient `null` during Doze/background wakeup.
  static List<Duration> keyStoreRetryDelays = const [
    Duration(milliseconds: 150),
    Duration(milliseconds: 400),
  ];

  /// Last transient storage exception encountered during [loadSession], if any.
  static String? lastStorageReadError;

  static DateTime? _lastLogoutRecordedAt;

  static String? _sanitizeDiagnosticBody(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final scrubbed = trimmed
        .replaceAll(
          RegExp(
            r'(access_token|refresh_token|id_token)"?\s*[:=]\s*"?[^",\s\}]+',
            caseSensitive: false,
          ),
          r'$1=[REDACTED]',
        )
        .replaceAll(
          RegExp(r'Bearer\s+[A-Za-z0-9._\-]+', caseSensitive: false),
          'Bearer [REDACTED]',
        );
    return scrubbed.length > 500
        ? '${scrubbed.substring(0, 500)}…'
        : scrubbed;
  }

  /// Appends an entry to the rolling 25-entry Auth Event Timeline persisted in
  /// [SharedPreferences] so Developer Options can inspect and copy the exact
  /// sequence of auth actions without ever leaking raw tokens.
  static Future<void> recordAuthEvent({
    required String caller,
    required String action,
    int? httpStatus,
    String? errorSnippet,
  }) async {
    final entry = AuthEventEntry(
      timestamp: DateTime.now(),
      caller: caller,
      action: action,
      httpStatus: httpStatus,
      errorSnippet: _sanitizeDiagnosticBody(errorSnippet),
    );
    try {
      final sp = await _safeSharedPrefs();
      if (sp == null) return;
      final existing = <Map<String, dynamic>>[];
      final raw = sp.getString(authEventTimelineKey);
      if (raw != null && raw.trim().isNotEmpty) {
        try {
          final decoded = jsonDecode(raw);
          if (decoded is List) {
            for (final item in decoded) {
              if (item is Map) {
                existing.add(Map<String, dynamic>.from(item));
              }
            }
          }
        } catch (_) {}
      }
      existing.add(entry.toJson());
      final trimmed = existing.length > maxAuthEventTimelineEntries
          ? existing.sublist(existing.length - maxAuthEventTimelineEntries)
          : existing;
      await sp.setString(authEventTimelineKey, jsonEncode(trimmed));
    } catch (_) {
      // Ignore in unmocked headless unit tests.
    }
  }

  /// Loads the persisted rolling Auth Event Timeline (newest last, capped at 25).
  static Future<List<AuthEventEntry>> loadAuthEventTimeline() async {
    try {
      final sp = await _safeSharedPrefs();
      if (sp == null) return const [];
      final raw = sp.getString(authEventTimelineKey);
      if (raw == null || raw.trim().isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      final out = <AuthEventEntry>[];
      for (final item in decoded) {
        if (item is Map) {
          out.add(AuthEventEntry.fromJson(Map<String, dynamic>.from(item)));
        }
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  static Future<void> clearAuthEventTimeline() async {
    try {
      final sp = await _safeSharedPrefs();
      if (sp == null) return;
      await sp.remove(authEventTimelineKey);
    } catch (_) {}
  }

  static String formatAuthEventTimeline(List<AuthEventEntry> entries) {
    if (entries.isEmpty) return 'Nincs rögzített hitelesítési esemény.';
    return entries.reversed.map((e) => e.toCompactLine()).join('\n');
  }

  /// Persists a timestamped `last_logout_reason` entry in [SharedPreferences]
  /// so Developer Options can display the exact root cause of any logout.
  static Future<void> recordLogoutReason({
    required String caller,
    required String reason,
    int? httpStatusCode,
    String? errorBody,
  }) async {
    _lastLogoutRecordedAt = DateTime.now();
    final entry = LogoutDiagnosticEntry(
      timestamp: DateTime.now(),
      caller: caller,
      reason: reason,
      httpStatusCode: httpStatusCode,
      errorBody: _sanitizeDiagnosticBody(errorBody),
    );
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setString(lastLogoutReasonKey, jsonEncode(entry.toJson()));
    } catch (_) {
      // Ignore in unmocked unit tests.
    }
    await recordAuthEvent(
      caller: caller,
      action: 'logout_reason: $reason',
      httpStatus: httpStatusCode,
      errorSnippet: errorBody,
    );
  }

  static Future<LogoutDiagnosticEntry?> loadLastLogoutReason() async {
    try {
      final sp = await SharedPreferences.getInstance();
      final raw = sp.getString(lastLogoutReasonKey);
      if (raw == null || raw.trim().isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return LogoutDiagnosticEntry.fromJson(
          Map<String, dynamic>.from(decoded),
        );
      }
      return LogoutDiagnosticEntry(
        timestamp: DateTime.fromMillisecondsSinceEpoch(0),
        caller: 'legacy',
        reason: raw,
      );
    } catch (_) {
      return null;
    }
  }

  static Future<void> clearLastLogoutReason() async {
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.remove(lastLogoutReasonKey);
    } catch (_) {}
  }

  static Future<bool> hadPreviousLogin() async {
    try {
      final sp = await SharedPreferences.getInstance();
      return sp.getBool(_keyHasEverLoggedIn) == true;
    } catch (_) {
      return false;
    }
  }

  static Future<void> setPreviousLoginMarker(bool loggedIn) async {
    try {
      final sp = await SharedPreferences.getInstance();
      if (loggedIn) {
        await sp.setBool(_keyHasEverLoggedIn, true);
      } else {
        await sp.remove(_keyHasEverLoggedIn);
      }
    } catch (_) {}
  }

  /// Picks the valid [StoredSession] with non-empty credentials and the latest
  /// [StoredSession.expiresAt].
  static StoredSession? pickNewestSession(Iterable<StoredSession?> candidates) {
    StoredSession? best;
    for (final c in candidates) {
      if (c == null ||
          c.accessToken.trim().isEmpty ||
          c.refreshToken.trim().isEmpty ||
          c.instituteCode.trim().isEmpty) {
        continue;
      }
      if (best == null || c.expiresAt.isAfter(best.expiresAt)) {
        best = c;
      }
    }
    return best;
  }

  final FlutterSecureStorage _storage;

  const TokenStorageService({FlutterSecureStorage? storage})
      : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(encryptedSharedPreferences: true),
              iOptions: IOSOptions(
                accessibility: KeychainAccessibility.first_unlock_this_device,
              ),
            );

  Future<StoredSession?> _readLegacySessionBackupFromSharedPrefs() async {
    try {
      final sp = await SharedPreferences.getInstance();
      try {
        await sp.reload();
      } catch (_) {}
      final raw = sp.getString(_keySharedPrefsSessionBackup);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final accessToken = decoded['accessToken']?.toString() ?? '';
      final refreshToken = decoded['refreshToken']?.toString() ?? '';
      final instituteCode = decoded['instituteCode']?.toString() ?? '';
      if (accessToken.isEmpty || refreshToken.isEmpty || instituteCode.isEmpty) {
        return null;
      }
      final userName = decoded['userName']?.toString();
      final expiresAt = DateTime.tryParse(
            decoded['expiresAt']?.toString() ?? '',
          ) ??
          DateTime.fromMillisecondsSinceEpoch(0);
      return StoredSession(
        accessToken: accessToken,
        refreshToken: refreshToken,
        idToken: decoded['idToken']?.toString() ?? '',
        instituteCode: instituteCode,
        userName: (userName != null && userName.isNotEmpty) ? userName : null,
        expiresAt: expiresAt,
      );
    } catch (_) {
      return null;
    }
  }

  /// Removes legacy unencrypted session/token backups from [SharedPreferences].
  /// For `_keySavedAccounts`, migrates into secure storage first only when
  /// secure storage has no saved accounts entry yet, then deletes the plaintext
  /// [SharedPreferences] key immediately.
  Future<void> _removeLegacySharedPrefsTokenKeys() async {
    try {
      final sp = await SharedPreferences.getInstance();
      if (sp.containsKey(_keySavedAccounts)) {
        final legacyAccounts = sp.getString(_keySavedAccounts);
        if (legacyAccounts != null && legacyAccounts.isNotEmpty) {
          String? secureAccounts;
          try {
            secureAccounts = await _storage
                .read(key: _keySavedAccounts)
                .timeout(const Duration(milliseconds: 500));
          } catch (_) {}
          if (secureAccounts == null || secureAccounts.isEmpty) {
            try {
              await _storage
                  .write(key: _keySavedAccounts, value: legacyAccounts)
                  .timeout(const Duration(milliseconds: 500));
            } catch (_) {}
          }
        }
        await sp.remove(_keySavedAccounts);
      }
      for (final key in _legacySharedPrefsTokenKeys) {
        if (sp.containsKey(key)) {
          await sp.remove(key);
        }
      }
    } catch (_) {
      // Ignore in unmocked unit tests or platform failures.
    }
  }

  Future<void> _writeSessionToSecureStorage(StoredSession session) async {
    // Write sequentially to avoid Android EncryptedSharedPreferences concurrency races.
    final entries = <MapEntry<String, String>>[
      MapEntry(_keyAccessToken, session.accessToken),
      MapEntry(_keyRefreshToken, session.refreshToken),
      MapEntry(_keyIdToken, session.idToken),
      MapEntry(_keyInstituteCode, session.instituteCode),
      MapEntry(_keyUserName, session.userName ?? ''),
      MapEntry(_keyExpiresAt, session.expiresAt.toIso8601String()),
    ];
    for (final entry in entries) {
      try {
        await _storage.write(key: entry.key, value: entry.value);
      } catch (e) {
        lastStorageReadError = e.toString();
      }
    }
  }

  Future<void> saveSession(
    StoredSession session, {
    bool notify = true,
  }) async {
    _lastRefreshedSession = session;
    if (notify) {
      sessionNotifier.value = session;
    }
    clearReauthRequired();
    await setPreviousLoginMarker(true);
    await _writeSessionToSecureStorage(session);
    await _removeLegacySharedPrefsTokenKeys();
    await _syncSessionIntoSavedAccounts(session);
    await recordAuthEvent(
      caller: 'TokenStorageService.saveSession',
      action: 'session_saved (${session.instituteCode})',
    );
  }

  StoredSession? _parseSessionFromMap(Map<String, String?> values) {
    final accessToken = values[_keyAccessToken];
    final refreshToken = values[_keyRefreshToken];
    final instituteCode = values[_keyInstituteCode];

    if (accessToken == null ||
        accessToken.isEmpty ||
        refreshToken == null ||
        refreshToken.isEmpty ||
        instituteCode == null ||
        instituteCode.isEmpty) {
      return null;
    }

    final expiresRaw = values[_keyExpiresAt];
    final expiresAt =
        (expiresRaw != null ? DateTime.tryParse(expiresRaw) : null) ??
            DateTime.fromMillisecondsSinceEpoch(0);
    final userName = values[_keyUserName];
    return StoredSession(
      accessToken: accessToken,
      refreshToken: refreshToken,
      idToken: values[_keyIdToken] ?? '',
      instituteCode: instituteCode,
      userName: (userName != null && userName.isNotEmpty) ? userName : null,
      expiresAt: expiresAt,
    );
  }

  Future<StoredSession?> _readAuthKeysIndividually() async {
    final map = <String, String?>{};
    for (final key in const [
      _keyAccessToken,
      _keyRefreshToken,
      _keyIdToken,
      _keyInstituteCode,
      _keyUserName,
      _keyExpiresAt,
    ]) {
      try {
        map[key] = await _storage.read(key: key);
      } catch (keyErr) {
        lastStorageReadError = keyErr.toString();
      }
    }
    return _parseSessionFromMap(map);
  }

  Future<StoredSession?> _readSessionFromSecureStorageResilient() async {
    lastStorageReadError = null;
    try {
      final values = await _storage.readAll();
      final parsed = _parseSessionFromMap(values);
      if (parsed != null) return parsed;
      // On Android Doze/KeyStore hiccups, readAll() can transiently return an
      // empty map without throwing. If the user was previously logged in,
      // retry reading individual auth keys before giving up on KeyStore.
      if (await hadPreviousLogin()) {
        for (final delay in keyStoreRetryDelays) {
          if (delay > Duration.zero) {
            await Future<void>.delayed(delay);
          }
          final retried = await _readAuthKeysIndividually();
          if (retried != null) return retried;
        }
      }
      return null;
    } catch (e) {
      lastStorageReadError = e.toString();
      await recordAuthEvent(
        caller: 'TokenStorageService.loadSession',
        action: 'keystore_read_error_retry',
        errorSnippet: e.toString(),
      );
      // Never wipe credentials on transient Android KeyStore / EncryptedSharedPreferences
      // exceptions. Retry reading only the 6 auth keys individually with backoff.
      for (final delay in keyStoreRetryDelays) {
        if (delay > Duration.zero) {
          await Future<void>.delayed(delay);
        }
        try {
          final retried = await _readAuthKeysIndividually();
          if (retried != null) return retried;
        } catch (retryErr) {
          lastStorageReadError = retryErr.toString();
        }
      }
      return null;
    }
  }

  Future<String?> loadActiveAccountKey() async {
    try {
      final sp = await _safeSharedPrefs();
      final raw = sp?.getString(_keyActiveAccountKey)?.trim();
      if (raw != null && raw.isNotEmpty) return raw;
    } catch (_) {}
    return null;
  }

  static bool _matchesAccountKey(StoredSession? candidate, String? accountKey) {
    if (candidate == null) return false;
    if (accountKey == null || accountKey.trim().isEmpty) return true;
    return accountKeyForSession(candidate) == accountKey.trim();
  }

  Future<StoredSession?> loadSession() async {
    final activeKey = await loadActiveAccountKey();
    final fromSecure = await _readSessionFromSecureStorageResilient();
    StoredSession? migratedLegacy;
    if (fromSecure == null) {
      final legacyBackup = await _readLegacySessionBackupFromSharedPrefs();
      if (legacyBackup != null && _matchesAccountKey(legacyBackup, activeKey)) {
        await _writeSessionToSecureStorage(legacyBackup);
        migratedLegacy = legacyBackup;
      }
    }
    // Always purge legacy unencrypted token backups from SharedPreferences once
    // checked/migrated (startup cleanup).
    await _removeLegacySharedPrefsTokenKeys();
    StoredSession? fromExternal;
    final extLoader = externalSessionFallbackLoader;
    if (extLoader != null) {
      try {
        fromExternal =
            await Future<StoredSession?>.value(extLoader()).timeout(
          const Duration(seconds: 2),
          onTimeout: () => null,
        );
      } catch (_) {
        fromExternal = null;
      }
    }

    final scopedCandidates = <StoredSession?>[
      if (_matchesAccountKey(fromSecure, activeKey)) fromSecure,
      if (_matchesAccountKey(migratedLegacy, activeKey)) migratedLegacy,
      if (_matchesAccountKey(_lastRefreshedSession, activeKey))
        _lastRefreshedSession,
      if (_matchesAccountKey(fromExternal, activeKey)) fromExternal,
    ];

    StoredSession? chosen = pickNewestSession(scopedCandidates);
    if (chosen == null && activeKey != null && activeKey.isNotEmpty) {
      try {
        final accounts = await loadSavedAccounts();
        for (final acc in accounts) {
          if (acc.accountKey == activeKey) {
            chosen = acc.session;
            break;
          }
        }
      } catch (_) {}
    }
    if (chosen != null) {
      _lastRefreshedSession = chosen;
      if (sessionNotifier.value?.accessToken != chosen.accessToken ||
          sessionNotifier.value?.refreshToken != chosen.refreshToken ||
          sessionNotifier.value?.expiresAt != chosen.expiresAt) {
        sessionNotifier.value = chosen;
      }
      // If we recovered a fresher token from a one-time legacy migration or
      // encrypted native WearSessionBridge (e.g. after Watch token rotation or
      // KeyStore hiccup), backfill FlutterSecureStorage so secure storage stays
      // authoritative.
      final needsSecureBackfill = fromSecure == null ||
          !_matchesAccountKey(fromSecure, activeKey) ||
          chosen.refreshToken != fromSecure.refreshToken ||
          chosen.accessToken != fromSecure.accessToken ||
          chosen.expiresAt.isAfter(fromSecure.expiresAt);
      if (needsSecureBackfill) {
        await _writeSessionToSecureStorage(chosen);
      }
      await setPreviousLoginMarker(true);
    }
    return chosen;
  }

  static bool _isExplicitInvalidGrantResponse(http.Response response) {
    if (response.statusCode != 400 && response.statusCode != 401) {
      return false;
    }
    String? errorCode;
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is Map) {
        errorCode = decoded['error']?.toString().toLowerCase().trim();
      }
    } catch (_) {}
    final bodyLower = response.body.toLowerCase();
    return errorCode == 'invalid_grant' || bodyLower.contains('invalid_grant');
  }

  static bool _isRetryableTransientStatus(int statusCode) {
    return statusCode == 408 ||
        statusCode == 425 ||
        statusCode == 429 ||
        statusCode == 500 ||
        statusCode == 502 ||
        statusCode == 503 ||
        statusCode == 504;
  }

  /// Transparently refreshes the OAuth2 access & refresh tokens using a strict
  /// single-flight lock (`_refreshCompleter`) so concurrent callers never race
  /// KRÉTA's single-use refresh token rotation.
  ///
  /// - Retries up to 3 times with exponential backoff (`1s`, `3s`, `5s`) on
  ///   transient network, timeout, 429, or 5xx KRÉTA server glitches.
  /// - Cross-checks local & external token stores (including reloaded
  ///   SharedPreferences and native WearSessionBridge) before confirming
  ///   `invalid_grant`.
  /// - On confirmed permanent `invalid_grant`, marks [reauthRequiredNotifier]
  ///   WITHOUT wiping tokens or local cached data, then throws
  ///   [VerifiedInvalidGrantException].
  Future<StoredSession> refreshToken({
    StoredSession? session,
    http.Client? httpClient,
    String clientId = KretaAuthConfig.clientIdIos,
  }) async {
    final targetKey = session != null
        ? accountKeyForSession(session)
        : (await loadActiveAccountKey() ??
            accountKeyForSession(_lastRefreshedSession ?? sessionNotifier.value));
    bool isTargetAccount(StoredSession? candidate) {
      if (candidate == null) return false;
      if (targetKey == 'default') return true;
      return accountKeyForSession(candidate) == targetKey;
    }

    Future<StoredSession?> loadSavedAccountSession() async {
      try {
        final accounts = await loadSavedAccounts();
        for (final acc in accounts) {
          if (acc.accountKey == targetKey) return acc.session;
        }
      } catch (_) {}
      return null;
    }

    final existingCompleter = _refreshCompleters[targetKey];
    if (existingCompleter != null) {
      final succeeded = await existingCompleter.future.timeout(
        const Duration(seconds: 45),
        onTimeout: () => false,
      );
      StoredSession? storedAfterWait;
      try {
        storedAfterWait = await loadSession();
      } catch (_) {}
      final savedAfterWait = await loadSavedAccountSession();
      final latest = pickNewestSession([
        if (isTargetAccount(storedAfterWait)) storedAfterWait,
        if (isTargetAccount(savedAfterWait)) savedAfterWait,
        if (isTargetAccount(_lastRefreshedSession)) _lastRefreshedSession,
        session,
      ]);
      if (succeeded &&
          latest != null &&
          (!latest.isExpired ||
              session == null ||
              latest.accessToken != session.accessToken ||
              latest.refreshToken != session.refreshToken)) {
        return latest;
      }
      if (latest != null && !latest.isExpired) {
        return latest;
      }
      final leaderErr = _lastRefreshErrors[targetKey];
      if (leaderErr is VerifiedInvalidGrantException) {
        throw leaderErr;
      }
      throw Exception('Concurrent token refresh did not succeed.');
    }

    final completer = Completer<bool>();
    _refreshCompleters[targetKey] = completer;
    _lastRefreshErrors[targetKey] = null;
    final startGeneration = _sessionGeneration;
    final ownedClient = httpClient == null;
    final client = httpClient ?? http.Client();

    try {
      StoredSession? stored;
      try {
        stored = await loadSession();
      } catch (_) {
        stored = null;
      }
      final savedAccountSession = await loadSavedAccountSession();

      final active = pickNewestSession([
        if (isTargetAccount(stored)) stored,
        if (isTargetAccount(savedAccountSession)) savedAccountSession,
        if (isTargetAccount(_lastRefreshedSession)) _lastRefreshedSession,
        session,
      ]);

      // If another caller already rotated and persisted a non-expired session with a
      // newer refresh/access token while we waited, return it cleanly.
      if (active != null &&
          session != null &&
          (active.accessToken != session.accessToken ||
              active.refreshToken != session.refreshToken) &&
          !active.isExpired) {
        final activeKey = await loadActiveAccountKey();
        if (activeKey == null || activeKey == targetKey) {
          _lastRefreshedSession = active;
          sessionNotifier.value = active;
          clearReauthRequired();
        }
        if (!completer.isCompleted) {
          completer.complete(true);
        }
        return active;
      }

      // Never treat a transient local storage read miss as a server invalid_grant.
      if (active == null || active.refreshToken.trim().isEmpty) {
        await recordAuthEvent(
          caller: 'TokenStorageService.refreshToken',
          action: 'refresh_skipped_no_local_token',
          errorSnippet: lastStorageReadError ?? 'none',
        );
        throw Exception(
          'Refresh token unavailable locally (storageError: ${lastStorageReadError ?? 'none'}).',
        );
      }

      Future<http.Response> postRefreshOnce(
        String instituteCode,
        String refreshTokenStr,
      ) {
        return client
            .post(
              Uri.parse(KretaAuthConfig.tokenEndpoint),
              headers: const {
                'Content-Type':
                    'application/x-www-form-urlencoded; charset=UTF-8',
                'Accept': '*/*',
                'User-Agent': KretaAuthConfig.userAgent,
              },
              body: {
                'institute_code': instituteCode,
                'refresh_token': refreshTokenStr,
                'grant_type': 'refresh_token',
                'client_id': clientId,
              },
            )
            .timeout(const Duration(seconds: 12));
      }

      /// Posts a refresh request with up to 3 exponential-backoff retries
      /// (`1s`, `3s`, `5s`) for transient network / timeout / 429 / 5xx errors.
      Future<http.Response> postRefreshWithBackoff(
        String instituteCode,
        String refreshTokenStr,
      ) async {
        final maxRetries = transientRefreshRetryDelays.length;
        Object? lastError;
        http.Response? lastResponse;
        for (var attempt = 0; attempt <= maxRetries; attempt++) {
          if (attempt > 0) {
            final delay = transientRefreshRetryDelays[attempt - 1];
            await recordAuthEvent(
              caller: 'TokenStorageService.refreshToken',
              action: 'transient_retry_$attempt/$maxRetries',
              httpStatus: lastResponse?.statusCode,
              errorSnippet: lastError?.toString() ?? lastResponse?.body,
            );
            if (delay > Duration.zero) {
              await Future<void>.delayed(delay);
            }
            // Before retrying, check if another component rotated the token.
            final fresherStored = await loadSession();
            final fresherSaved = await loadSavedAccountSession();
            final fresher = pickNewestSession([
              if (isTargetAccount(fresherStored)) fresherStored,
              if (isTargetAccount(fresherSaved)) fresherSaved,
            ]);
            if (fresher != null &&
                fresher.refreshToken != refreshTokenStr &&
                !fresher.isExpired) {
              return http.Response(
                jsonEncode({
                  'access_token': fresher.accessToken,
                  'refresh_token': fresher.refreshToken,
                  'id_token': fresher.idToken,
                  'expires_in': fresher.expiresAt
                      .difference(DateTime.now())
                      .inSeconds
                      .clamp(60, 86400),
                  'token_type': 'Bearer',
                }),
                200,
              );
            }
          }
          try {
            final resp = await postRefreshOnce(instituteCode, refreshTokenStr);
            lastResponse = resp;
            lastError = null;
            if (!_isRetryableTransientStatus(resp.statusCode)) {
              return resp;
            }
          } catch (e) {
            lastError = e;
            lastResponse = null;
          }
        }
        if (lastResponse != null) return lastResponse;
        throw lastError ?? Exception('Transient token refresh failed.');
      }

      var effectiveActive = active;
      var response = await postRefreshWithBackoff(
        effectiveActive.instituteCode,
        effectiveActive.refreshToken,
      );

      if (response.statusCode == 400 || response.statusCode == 401) {
        // 1. Check if another caller, background isolate, saved account roster, or
        // Wear OS watch already rotated and saved a newer refresh_token in the meantime.
        final latestStored = await loadSession();
        final latestSaved = await loadSavedAccountSession();
        final latestCheck = pickNewestSession([
          if (isTargetAccount(latestStored)) latestStored,
          if (isTargetAccount(latestSaved)) latestSaved,
          if (isTargetAccount(_lastRefreshedSession)) _lastRefreshedSession,
        ]);
        if (latestCheck != null &&
            latestCheck.refreshToken != effectiveActive.refreshToken) {
          await recordAuthEvent(
            caller: 'TokenStorageService.refreshToken',
            action: 'recovered_rotated_token_from_storage',
            httpStatus: response.statusCode,
          );
          if (!latestCheck.isExpired) {
            final activeKey = await loadActiveAccountKey();
            if (activeKey == null || activeKey == targetKey) {
              _lastRefreshedSession = latestCheck;
              sessionNotifier.value = latestCheck;
              clearReauthRequired();
            }
            if (!completer.isCompleted) {
              completer.complete(true);
            }
            return latestCheck;
          }
          effectiveActive = latestCheck;
          response = await postRefreshWithBackoff(
            effectiveActive.instituteCode,
            effectiveActive.refreshToken,
          );
        }
      }

      if (_isExplicitInvalidGrantResponse(response)) {
        // 2. Wait briefly to let any in-flight Watch/background sync settle, re-check
        // storage (including reloaded SharedPreferences + saved accounts + native WearSessionBridge),
        // and retry once before confirming permanent invalid_grant.
        await recordAuthEvent(
          caller: 'TokenStorageService.refreshToken',
          action: 'suspected_invalid_grant_settling_retry',
          httpStatus: response.statusCode,
          errorSnippet: response.body,
        );
        if (invalidGrantRetryDelay > Duration.zero) {
          await Future<void>.delayed(invalidGrantRetryDelay);
        }
        final settledStored = await loadSession();
        final settledSaved = await loadSavedAccountSession();
        final settledCheck = pickNewestSession([
          if (isTargetAccount(settledStored)) settledStored,
          if (isTargetAccount(settledSaved)) settledSaved,
          if (isTargetAccount(_lastRefreshedSession)) _lastRefreshedSession,
        ]);
        if (settledCheck != null &&
            settledCheck.refreshToken != effectiveActive.refreshToken) {
          await recordAuthEvent(
            caller: 'TokenStorageService.refreshToken',
            action: 'recovered_rotated_token_after_settle',
          );
          if (!settledCheck.isExpired) {
            final activeKey = await loadActiveAccountKey();
            if (activeKey == null || activeKey == targetKey) {
              _lastRefreshedSession = settledCheck;
              sessionNotifier.value = settledCheck;
              clearReauthRequired();
            }
            if (!completer.isCompleted) {
              completer.complete(true);
            }
            return settledCheck;
          }
          effectiveActive = settledCheck;
        }
        response = await postRefreshWithBackoff(
          effectiveActive.instituteCode,
          effectiveActive.refreshToken,
        );
      }

      if (response.statusCode == 400 || response.statusCode == 401) {
        if (_isExplicitInvalidGrantResponse(response)) {
          final verifiedErr = VerifiedInvalidGrantException(
            httpStatusCode: response.statusCode,
            responseBody: response.body,
            caller: 'TokenStorageService.refreshToken',
          );
          _lastRefreshErrors[targetKey] = verifiedErr;
          final currentActiveKey = await loadActiveAccountKey();
          if (currentActiveKey == null || currentActiveKey == targetKey) {
            // ZERO AUTO-KICK: mark re-auth required WITHOUT wiping tokens or cache.
            markReauthRequired(
              'A KRÉTA munkamenet lejárt (HTTP ${response.statusCode}, invalid_grant).',
            );
          }
          await recordAuthEvent(
            caller: 'TokenStorageService.refreshToken',
            action: 'verified_invalid_grant_reauth_required',
            httpStatus: response.statusCode,
            errorSnippet: response.body,
          );
          throw verifiedErr;
        }
        await recordAuthEvent(
          caller: 'TokenStorageService.refreshToken',
          action: 'refresh_transient_rejected',
          httpStatus: response.statusCode,
          errorSnippet: response.body,
        );
        throw Exception(
          'Token refresh rejected transiently (HTTP ${response.statusCode}): ${response.body}',
        );
      }
      if (response.statusCode != 200) {
        await recordAuthEvent(
          caller: 'TokenStorageService.refreshToken',
          action: 'refresh_transient_http_error',
          httpStatus: response.statusCode,
          errorSnippet: response.body,
        );
        throw Exception(
          'Transient token refresh failed (HTTP ${response.statusCode}): ${response.body}',
        );
      }

      final decodedBody = jsonDecode(utf8.decode(response.bodyBytes));
      if (decodedBody is! Map) {
        throw Exception('Unexpected non-JSON-object token refresh response.');
      }
      final jsonMap = Map<String, dynamic>.from(decodedBody);
      final rawGrant = TokenGrantResponse.fromJson(jsonMap);
      final effectiveGrant = rawGrant.refreshToken.trim().isEmpty
          ? TokenGrantResponse(
              idToken: rawGrant.idToken,
              accessToken: rawGrant.accessToken,
              expiresIn: rawGrant.expiresIn,
              tokenType: rawGrant.tokenType,
              refreshToken: effectiveActive.refreshToken,
              scope: rawGrant.scope,
            )
          : rawGrant;
      final refreshed = StoredSession.fromTokenGrant(
        effectiveGrant,
        fallbackInstituteCode: effectiveActive.instituteCode,
        fallbackIdToken: effectiveActive.idToken,
        fallbackUserName: effectiveActive.userName,
      );

      // Guard against session resurrection if user explicitly logged out while
      // this refresh was in flight, or cross-account overwrite on account switch.
      if (_sessionGeneration != startGeneration) {
        await recordAuthEvent(
          caller: 'TokenStorageService.refreshToken',
          action: 'aborted_after_clear_session',
        );
        throw Exception('Session cleared while token refresh was in flight.');
      }
      final currentActiveKey = await loadActiveAccountKey();
      if (currentActiveKey != null &&
          currentActiveKey.isNotEmpty &&
          currentActiveKey != targetKey &&
          targetKey != 'default') {
        await _syncSessionIntoSavedAccounts(refreshed);
        await recordAuthEvent(
          caller: 'TokenStorageService.refreshToken',
          action: 'refresh_synced_to_saved_account_only',
        );
        if (!completer.isCompleted) {
          completer.complete(true);
        }
        return refreshed;
      }

      await saveSession(refreshed);
      await recordAuthEvent(
        caller: 'TokenStorageService.refreshToken',
        action: 'refresh_succeeded',
        httpStatus: 200,
      );
      if (!completer.isCompleted) {
        completer.complete(true);
      }
      return refreshed;
    } catch (e) {
      _lastRefreshErrors[targetKey] = e;
      rethrow;
    } finally {
      if (ownedClient) {
        client.close();
      }
      if (!completer.isCompleted) {
        completer.complete(false);
      }
      if (identical(_refreshCompleters[targetKey], completer)) {
        _refreshCompleters.remove(targetKey);
      }
    }
  }

  /// Clears only the authentication tokens while preserving all user
  /// preferences, colors, nicknames, subject renames, rounding configs, and
  /// the diagnostic `last_logout_reason` record.
  ///
  /// Under our Zero Auto-Kick Policy, this should ONLY be invoked by the
  /// user's explicit "Kijelentkezés" action.
  Future<void> clearSession({
    String caller = 'TokenStorageService.clearSession',
    String reason = 'Munkamenet törölve',
    int? httpStatusCode,
    String? errorBody,
    bool isUserInitiated = false,
  }) async {
    _sessionGeneration++;
    clearReauthRequired();
    final recentlyRecorded = _lastLogoutRecordedAt != null &&
        DateTime.now().difference(_lastLogoutRecordedAt!).inSeconds < 2;
    if (!recentlyRecorded) {
      await recordLogoutReason(
        caller: caller,
        reason: reason,
        httpStatusCode: httpStatusCode,
        errorBody: errorBody,
      );
    } else {
      await recordAuthEvent(
        caller: caller,
        action: isUserInitiated ? 'explicit_user_logout' : 'session_cleared',
        httpStatus: httpStatusCode,
        errorSnippet: reason,
      );
    }
    if (isUserInitiated) {
      await setPreviousLoginMarker(false);
    }
    _lastRefreshedSession = null;
    sessionNotifier.value = null;
    await _removeLegacySharedPrefsTokenKeys();
    final keys = [
      _keyAccessToken,
      _keyRefreshToken,
      _keyIdToken,
      _keyInstituteCode,
      _keyUserName,
      _keyExpiresAt,
    ];
    for (final k in keys) {
      try {
        await _storage.delete(key: k);
      } catch (_) {}
    }
  }

  static Future<SharedPreferences?> _safeSharedPrefs() async {
    try {
      return await SharedPreferences.getInstance()
          .then<SharedPreferences?>((sp) => sp)
          .timeout(
            const Duration(milliseconds: 800),
            onTimeout: () => null,
          );
    } catch (_) {
      // Ignore in headless unit tests where platform channels are unmocked.
      return null;
    }
  }

  static const String sharedPrefsMommyUnlockedKey = 'mommy_mode_unlocked';

  /// Reads the standalone unlock flag for Mommy mód from [SharedPreferences].
  static Future<bool> loadMommyModeUnlocked() async {
    try {
      final sp = await _safeSharedPrefs();
      return sp?.getBool(sharedPrefsMommyUnlockedKey) ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Persists [unlocked] into [SharedPreferences] under [sharedPrefsMommyUnlockedKey].
  static Future<void> saveMommyModeUnlocked(bool unlocked) async {
    try {
      final sp = await _safeSharedPrefs();
      if (sp == null) return;
      await sp.setBool(sharedPrefsMommyUnlockedKey, unlocked);
    } catch (_) {}
  }

  static const String sharedPrefsBottomNavKey =
      'tinta_bottom_nav_destinations_v1';

  /// Persists [prefs] immediately into [SharedPreferences] so UI rebuilds and
  /// restarts see updates synchronously without awaiting slow secure-storage I/O.
  static Future<void> saveProfilePrefsToSharedPrefs(
    UserProfilePrefs prefs,
  ) async {
    try {
      final sp = await _safeSharedPrefs();
      if (sp == null) return;
      await sp.setBool(sharedPrefsMommyUnlockedKey, prefs.mommyModeUnlocked);
      await sp.setStringList(
        sharedPrefsBottomNavKey,
        prefs.bottomNavDestinations.map((d) => d.id).toList(growable: false),
      );
      await sp.setString(sharedPrefsProfileKey, jsonEncode(prefs.toJson()));
    } catch (_) {
      // Ignore in headless unit tests where platform channels are unmocked.
    }
  }

  /// Loads persisted [UserProfilePrefs] from [SharedPreferences] if present.
  static Future<UserProfilePrefs?> loadProfilePrefsFromSharedPrefs() async {
    try {
      final sp = await _safeSharedPrefs();
      if (sp == null) return null;
      final unlockedFlag = sp.getBool(sharedPrefsMommyUnlockedKey) ?? false;
      final raw = sp.getString(sharedPrefsProfileKey);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      UserProfilePrefs? loaded;
      if (decoded is Map<String, dynamic>) {
        loaded = UserProfilePrefs.fromJson(decoded);
      } else if (decoded is Map) {
        loaded = UserProfilePrefs.fromJson(Map<String, dynamic>.from(decoded));
      }
      if (loaded == null) return null;
      if (loaded.extras['bottomNavDestinations'] == null) {
        final navIds = sp.getStringList(sharedPrefsBottomNavKey);
        if (navIds != null && navIds.isNotEmpty) {
          final parsedNav = navIds
              .map(BottomNavDestination.fromId)
              .whereType<BottomNavDestination>()
              .toList(growable: false);
          if (parsedNav.length >= BottomNavDestination.minTabs) {
            loaded = loaded.withBottomNavDestinations(parsedNav);
          }
        }
      }
      if (!unlockedFlag &&
          (loaded.mommyModeUnlocked ||
              loaded.extras['devMommyModeEnabled'] == true)) {
        loaded = loaded.withMommyModeUnlocked(false);
      } else if (unlockedFlag && !loaded.mommyModeUnlocked) {
        loaded = loaded.withMommyModeUnlocked(true);
      }
      UserProfilePrefs.syncActiveGlobals(loaded);
      return loaded;
    } catch (_) {}
    return null;
  }

  Future<UserProfilePrefs> loadProfilePrefs() async {
    final fromShared = await loadProfilePrefsFromSharedPrefs();
    if (fromShared != null) {
      return fromShared;
    }

    Map<String, String> values = const <String, String>{};
    try {
      values = await _storage.readAll();
    } catch (_) {
      values = const <String, String>{};
    }
    final rawNick = values[_keyCustomNickname]?.trim();
    final iconIdx = int.tryParse(values[_keyAvatarIconIndex] ?? '') ?? 0;
    final colorIdx = int.tryParse(values[_keyAvatarColorIndex] ?? '') ?? 0;
    final photoPath = values[_keyCustomPhotoPath]?.trim();

    final themeName = values[_keyThemeStyle];
    final themeStyle = AppThemeStyle.values.firstWhere(
      (e) => e.name == themeName,
      orElse: () => AppThemeStyle.oledPureBlack,
    );

    final useDynamic = values[_keyUseDynamicColor] == 'true';
    final seedColor =
        int.tryParse(values[_keySeedColorValue] ?? '') ?? 0xFF4DA3FF;
    final showWeekends = values[_keyShowWeekends] == 'true';
    final showCancelledRaw = values[_keyShowCancelledLessons];
    final showCancelledLessons =
        showCancelledRaw == null ? true : (showCancelledRaw == 'true');
    final devUnlocked = values[_keyDeveloperModeUnlocked] == 'true';
    final uwuEnabled = values[_keyUwuModeEnabled] == 'true';
    final christmasEnabled = values[_keyChristmasModeEnabled] == 'true';
    final christmasReactiveCardSnow =
        values[_keyChristmasReactiveCardSnow] == 'true';
    final appIconPreset = values[_keyAppIconPreset] ?? 'default';
    final backgroundPreset = values[_keyBackgroundPreset] ?? 'pure_oled';
    final modalCloseName = values[_keyModalCloseMode];
    final modalCloseMode = ModalCloseButtonMode.values.firstWhere(
      (e) => e.name == modalCloseName,
      orElse: () => ModalCloseButtonMode.onlyX,
    );
    final transitHomeStation =
        values[_keyTransitHomeStation]?.trim().isNotEmpty == true
            ? values[_keyTransitHomeStation]!.trim()
            : '';
    final transitSchoolStation =
        values[_keyTransitSchoolStation]?.trim().isNotEmpty == true
            ? values[_keyTransitSchoolStation]!.trim()
            : '';
    final transitAllowCoach =
        values[_keyTransitAllowCoach] == null || values[_keyTransitAllowCoach] == 'true';
    final transitAllowTrain =
        values[_keyTransitAllowTrain] == null || values[_keyTransitAllowTrain] == 'true';
    final transitAllowLocalBus =
        values[_keyTransitAllowLocalBus] == null || values[_keyTransitAllowLocalBus] == 'true';
    final walkingSpeedKmh =
        double.tryParse(values[_keyWalkingSpeedKmh] ?? '') ?? 5.0;
    final walkingDurationMinutes =
        int.tryParse(values[_keyWalkingDurationMinutes] ?? '') ?? 10;
    final transitAlertBufferMinutes =
        int.tryParse(values[_keyTransitAlertBufferMinutes] ?? '') ?? 5;
    final transitNotificationsEnabled =
        values[_keyTransitNotificationsEnabled] == null ||
            values[_keyTransitNotificationsEnabled] == 'true';
    final favoriteRoute1stPeriod =
        values[_keyFavoriteRoute1stPeriod] ?? '';
    final favoriteRoute2ndPeriod =
        values[_keyFavoriteRoute2ndPeriod] ?? '';

    UwuHelper.isEnabled = uwuEnabled;
    UserProfilePrefs.activeModalCloseMode = modalCloseMode;

    final Map<int, int> gradeColors = Map<int, int>.from(
      UserProfilePrefs.defaultGradeColors,
    );
    final rawGradeColors = values[_keyCustomGradeColors];
    if (rawGradeColors != null && rawGradeColors.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawGradeColors) as Map<String, dynamic>;
        for (final entry in decoded.entries) {
          final k = int.tryParse(entry.key);
          final v = entry.value;
          if (k != null && v is int) {
            if (k == 3 && (v == 0xFFF9A825 || v == 0xFFD97706)) {
              gradeColors[k] = 0xFFEAB308;
            } else if (k == 2 && v == 0xFFEF6C00) {
              gradeColors[k] = 0xFFF97316;
            } else if (k == 1 && v == 0xFFC62828) {
              gradeColors[k] = 0xFFEF4444;
            } else {
              gradeColors[k] = v;
            }
          }
        }
      } catch (_) {}
    }

    GradeRoundingConfig rounding = const GradeRoundingConfig();
    final rawRounding = values[_keyRoundingConfig];
    if (rawRounding != null && rawRounding.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawRounding) as Map<String, dynamic>;
        rounding = GradeRoundingConfig.fromJson(decoded);
      } catch (_) {}
    }

    final Map<String, GradeRoundingConfig> subjRounding = {};
    final rawSubjRounding = values[_keySubjectRoundingOverrides];
    if (rawSubjRounding != null && rawSubjRounding.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawSubjRounding) as Map<String, dynamic>;
        for (final entry in decoded.entries) {
          if (entry.value is Map<String, dynamic>) {
            subjRounding[entry.key] = GradeRoundingConfig.fromJson(
              entry.value as Map<String, dynamic>,
            );
          } else if (entry.value is Map) {
            subjRounding[entry.key] = GradeRoundingConfig.fromJson(
              Map<String, dynamic>.from(entry.value as Map),
            );
          }
        }
      } catch (_) {}
    }

    final Map<String, int> subjColors = {};
    final rawSubjColors = values[_keySubjectCustomColors];
    if (rawSubjColors != null && rawSubjColors.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawSubjColors) as Map<String, dynamic>;
        for (final entry in decoded.entries) {
          if (entry.value is num) {
            subjColors[entry.key] = (entry.value as num).toInt();
          }
        }
      } catch (_) {}
    }

    final Map<String, String> subjNames = {};
    final rawSubjNames = values[_keySubjectCustomNames];
    if (rawSubjNames != null && rawSubjNames.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawSubjNames) as Map<String, dynamic>;
        for (final entry in decoded.entries) {
          final v = entry.value?.toString().trim() ?? '';
          if (v.isNotEmpty) subjNames[entry.key] = v;
        }
      } catch (_) {}
    }

    final Map<String, String> teacherNames = {};
    final rawTeacherNames = values[_keyTeacherCustomNames];
    if (rawTeacherNames != null && rawTeacherNames.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawTeacherNames) as Map<String, dynamic>;
        for (final entry in decoded.entries) {
          final v = entry.value?.toString().trim() ?? '';
          if (v.isNotEmpty) teacherNames[entry.key] = v;
        }
      } catch (_) {}
    }

    final loaded = UserProfilePrefs(
      nickname: (rawNick != null && rawNick.isNotEmpty) ? rawNick : null,
      avatarIconIndex: iconIdx,
      avatarColorIndex: colorIdx,
      customPhotoPath:
          (photoPath != null && photoPath.isNotEmpty) ? photoPath : null,
      themeStyle: themeStyle,
      useDynamicColor: useDynamic,
      seedColorValue: seedColor,
      showWeekends: showWeekends,
      showCancelledLessons: showCancelledLessons,
      customGradeColors: gradeColors,
      roundingConfig: rounding,
      developerModeUnlocked: devUnlocked,
      uwuModeEnabled: uwuEnabled,
      christmasModeEnabled: christmasEnabled,
      christmasReactiveCardSnowEnabled: christmasReactiveCardSnow,
      appIconPreset: appIconPreset,
      backgroundPreset: backgroundPreset,
      modalCloseMode: modalCloseMode,
      transitHomeStation: transitHomeStation,
      transitSchoolStation: transitSchoolStation,
      transitAllowCoach: transitAllowCoach,
      transitAllowTrain: transitAllowTrain,
      transitAllowLocalBus: transitAllowLocalBus,
      walkingSpeedKmh: walkingSpeedKmh,
      walkingDurationMinutes: walkingDurationMinutes,
      transitAlertBufferMinutes: transitAlertBufferMinutes,
      transitNotificationsEnabled: transitNotificationsEnabled,
      transitCardEnabled: values[_keyTransitCardEnabled] == 'true',
      walkHomeToBusMinutes: (int.tryParse(values[_keyWalkHomeToBusMinutes] ?? '') ?? 8).clamp(0, 60),
      walkHomeToTrainMinutes: (int.tryParse(values[_keyWalkHomeToTrainMinutes] ?? '') ?? 12).clamp(0, 60),
      walkSchoolToBusMinutes: (int.tryParse(values[_keyWalkSchoolToBusMinutes] ?? '') ?? 5).clamp(0, 60),
      walkSchoolToTrainMinutes: (int.tryParse(values[_keyWalkSchoolToTrainMinutes] ?? '') ?? 15).clamp(0, 60),
      calcAllow200Weight: values[_keyCalcAllow200Weight] == 'true',
      liquidGlassEnabled:
          (values[_keyLiquidGlassEnabled] ?? values[_keyCardBlurEnabled]) ==
              'true',
      liquidGlassMode:
          LiquidGlassMode.fromName(values[_keyLiquidGlassMode]),
      customBackdropPath:
          (values[_keyCustomBackdropPath]?.trim().isNotEmpty ?? false)
              ? values[_keyCustomBackdropPath]!.trim()
              : null,
      customBackdropDim:
          (double.tryParse(values[_keyCustomBackdropDim] ?? '') ?? 0.35)
              .clamp(0.0, 0.75),
      customBackdropLuminance:
          (double.tryParse(values[_keyCustomBackdropLuminance] ?? '') ?? 0.15)
              .clamp(0.0, 1.0),
      animatedBackdropPreset: AnimatedBackdropPreset.fromName(
        values[_keyAnimatedBackdropPreset],
      ),
      cardOpacity:
          (double.tryParse(values[_keyCardOpacity] ?? '') ?? 0.9).clamp(0.0, 1.0),
      cardBlurSigma:
          (double.tryParse(values[_keyCardBlurSigma] ?? '') ?? 4.0).clamp(2.0, 8.0),
      favoriteRoute1stPeriod: favoriteRoute1stPeriod,
      favoriteRoute2ndPeriod: favoriteRoute2ndPeriod,
      subjectRoundingOverrides: subjRounding,
      subjectCustomColors: subjColors,
      subjectCustomNames: subjNames,
      teacherCustomNames: teacherNames,
      extras: _decodeExtras(values[_keyExtras]),
    );
    UserProfilePrefs.syncActiveGlobals(loaded);
    if (values.isNotEmpty) {
      await saveProfilePrefsToSharedPrefs(loaded);
    }
    return loaded;
  }

  static Map<String, dynamic> _decodeExtras(String? raw) {
    if (raw == null || raw.isEmpty) return const {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return const {};
  }

  Future<void> saveProfilePrefs(UserProfilePrefs prefs) async {
    UwuHelper.isEnabled = prefs.uwuModeEnabled;
    UserProfilePrefs.syncActiveGlobals(prefs);
    await saveProfilePrefsToSharedPrefs(prefs);

    final trimmedNick = prefs.nickname?.trim() ?? '';
    final trimmedPhoto = prefs.customPhotoPath?.trim() ?? '';
    final serializedColors = jsonEncode(
      prefs.customGradeColors.map((k, v) => MapEntry(k.toString(), v)),
    );
    final serializedRounding = jsonEncode(prefs.roundingConfig.toJson());
    final serializedSubjRounding = jsonEncode(
      prefs.subjectRoundingOverrides.map((k, v) => MapEntry(k, v.toJson())),
    );
    final serializedSubjColors = jsonEncode(prefs.subjectCustomColors);
    final serializedSubjNames = jsonEncode(prefs.subjectCustomNames);
    final serializedTeacherNames = jsonEncode(prefs.teacherCustomNames);

    try {
      // Serialize writes sequentially behind the secure-storage lock instead of
      // firing ~48 parallel writes into Android EncryptedSharedPreferences,
      // preventing KeyStore/XML races with auth tokens.
      final writeOps = <MapEntry<String, String?>>[
        MapEntry(_keyExtras, jsonEncode(prefs.extras)),
        MapEntry(_keyCustomNickname, trimmedNick.isEmpty ? null : trimmedNick),
        MapEntry(_keyAvatarIconIndex, prefs.avatarIconIndex.toString()),
        MapEntry(_keyAvatarColorIndex, prefs.avatarColorIndex.toString()),
        MapEntry(_keyCustomPhotoPath, trimmedPhoto.isEmpty ? null : trimmedPhoto),
        MapEntry(_keyThemeStyle, prefs.themeStyle.name),
        MapEntry(_keyUseDynamicColor, prefs.useDynamicColor.toString()),
        MapEntry(_keySeedColorValue, prefs.seedColorValue.toString()),
        MapEntry(_keyShowWeekends, prefs.showWeekends.toString()),
        MapEntry(_keyShowCancelledLessons, prefs.showCancelledLessons.toString()),
        MapEntry(_keyCustomGradeColors, serializedColors),
        MapEntry(_keyRoundingConfig, serializedRounding),
        MapEntry(
          _keyDeveloperModeUnlocked,
          prefs.developerModeUnlocked.toString(),
        ),
        MapEntry(_keyUwuModeEnabled, prefs.uwuModeEnabled.toString()),
        MapEntry(_keyChristmasModeEnabled, prefs.christmasModeEnabled.toString()),
        MapEntry(
          _keyChristmasReactiveCardSnow,
          prefs.christmasReactiveCardSnowEnabled.toString(),
        ),
        MapEntry(_keyAppIconPreset, prefs.appIconPreset),
        MapEntry(_keyBackgroundPreset, prefs.backgroundPreset),
        MapEntry(_keyModalCloseMode, prefs.modalCloseMode.name),
        MapEntry(_keyTransitHomeStation, prefs.transitHomeStation.trim()),
        MapEntry(_keyTransitSchoolStation, prefs.transitSchoolStation.trim()),
        MapEntry(_keyTransitAllowCoach, prefs.transitAllowCoach.toString()),
        MapEntry(_keyTransitAllowTrain, prefs.transitAllowTrain.toString()),
        MapEntry(
          _keyTransitAllowLocalBus,
          prefs.transitAllowLocalBus.toString(),
        ),
        MapEntry(_keyWalkingSpeedKmh, prefs.walkingSpeedKmh.toString()),
        MapEntry(
          _keyWalkingDurationMinutes,
          prefs.walkingDurationMinutes.toString(),
        ),
        MapEntry(
          _keyTransitAlertBufferMinutes,
          prefs.transitAlertBufferMinutes.toString(),
        ),
        MapEntry(
          _keyTransitNotificationsEnabled,
          prefs.transitNotificationsEnabled.toString(),
        ),
        MapEntry(
          _keyWalkHomeToBusMinutes,
          prefs.walkHomeToBusMinutes.toString(),
        ),
        MapEntry(
          _keyWalkHomeToTrainMinutes,
          prefs.walkHomeToTrainMinutes.toString(),
        ),
        MapEntry(
          _keyWalkSchoolToBusMinutes,
          prefs.walkSchoolToBusMinutes.toString(),
        ),
        MapEntry(
          _keyWalkSchoolToTrainMinutes,
          prefs.walkSchoolToTrainMinutes.toString(),
        ),
        MapEntry(_keyCalcAllow200Weight, prefs.calcAllow200Weight.toString()),
        MapEntry(_keyTransitCardEnabled, prefs.transitCardEnabled.toString()),
        MapEntry(_keyLiquidGlassEnabled, prefs.liquidGlassEnabled.toString()),
        MapEntry(_keyLiquidGlassMode, prefs.liquidGlassMode.name),
        MapEntry(
          _keyCustomBackdropPath,
          (prefs.customBackdropPath == null ||
                  prefs.customBackdropPath!.trim().isEmpty)
              ? null
              : prefs.customBackdropPath!.trim(),
        ),
        MapEntry(_keyCustomBackdropDim, prefs.customBackdropDim.toString()),
        MapEntry(
          _keyCustomBackdropLuminance,
          prefs.customBackdropLuminance.toString(),
        ),
        MapEntry(_keyAnimatedBackdropPreset, prefs.animatedBackdropPreset.name),
        MapEntry(_keyCardOpacity, prefs.cardOpacity.toString()),
        MapEntry(_keyCardBlurSigma, prefs.cardBlurSigma.toString()),
        MapEntry(_keyFavoriteRoute1stPeriod, prefs.favoriteRoute1stPeriod.trim()),
        MapEntry(_keyFavoriteRoute2ndPeriod, prefs.favoriteRoute2ndPeriod.trim()),
        MapEntry(_keySubjectRoundingOverrides, serializedSubjRounding),
        MapEntry(_keySubjectCustomColors, serializedSubjColors),
        MapEntry(_keySubjectCustomNames, serializedSubjNames),
        MapEntry(_keyTeacherCustomNames, serializedTeacherNames),
      ];
      for (final op in writeOps) {
        try {
          if (op.value == null) {
            await _storage.delete(key: op.key);
          } else {
            await _storage.write(key: op.key, value: op.value!);
          }
        } catch (_) {}
      }
    } catch (_) {
      // SharedPreferences mirror above has already succeeded.
    }
  }

  static const _keySavedAccounts = 'kreta_saved_accounts_v1';
  static const _keyActiveAccountKey = 'kreta_active_account_key_v1';
  static final ValueNotifier<List<SavedKretaAccount>> savedAccountsNotifier =
      ValueNotifier<List<SavedKretaAccount>>(const <SavedKretaAccount>[]);

  /// Builds a stable per-account key used to scope locally cached read message IDs.
  static String accountKeyForSession(StoredSession? session) {
    if (session == null) return 'default';
    final inst = session.instituteCode.trim();
    final user = (session.userName ?? 'default').trim();
    return '${inst.isEmpty ? 'default' : inst}|${user.isEmpty ? 'default' : user}';
  }

  /// Loads all saved KRÉTA accounts for Multi-Account switching.
  /// Automatically migrates an existing single active session on first read.
  Future<List<SavedKretaAccount>> loadSavedAccounts({
    StoredSession? activeFallback,
  }) async {
    final result = <SavedKretaAccount>[];
    String? raw;
    try {
      raw = await _storage
          .read(key: _keySavedAccounts)
          .timeout(const Duration(milliseconds: 500));
    } catch (_) {}
    try {
      final sp = await SharedPreferences.getInstance()
          .timeout(const Duration(milliseconds: 500));
      if (sp.containsKey(_keySavedAccounts)) {
        final legacyRaw = sp.getString(_keySavedAccounts);
        if ((raw == null || raw.isEmpty) &&
            legacyRaw != null &&
            legacyRaw.isNotEmpty) {
          raw = legacyRaw;
          try {
            await _storage
                .write(key: _keySavedAccounts, value: legacyRaw)
                .timeout(const Duration(milliseconds: 500));
          } catch (_) {}
        }
        await sp.remove(_keySavedAccounts);
      }
    } catch (_) {}
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is Map) {
              final parsed = SavedKretaAccount.fromJson(
                Map<String, dynamic>.from(item),
              );
              if (parsed != null) {
                result.add(parsed);
              }
            }
          }
        }
      } catch (_) {}
    }
    if (result.isEmpty && activeFallback != null) {
      final migrated = SavedKretaAccount(
        accountKey: accountKeyForSession(activeFallback),
        session: activeFallback,
      );
      result.add(migrated);
      await _persistSavedAccounts(result);
    }
    savedAccountsNotifier.value = List<SavedKretaAccount>.unmodifiable(result);
    return result;
  }

  Future<void> _persistSavedAccounts(List<SavedKretaAccount> accounts) async {
    final encoded = jsonEncode(accounts.map((a) => a.toJson()).toList());
    savedAccountsNotifier.value =
        List<SavedKretaAccount>.unmodifiable(accounts);
    try {
      await _storage
          .write(key: _keySavedAccounts, value: encoded)
          .timeout(const Duration(milliseconds: 500));
    } catch (_) {}
    try {
      final sp = await SharedPreferences.getInstance()
          .timeout(const Duration(milliseconds: 500));
      if (sp.containsKey(_keySavedAccounts)) {
        await sp.remove(_keySavedAccounts);
      }
    } catch (_) {}
  }

  Future<void> _syncSessionIntoSavedAccounts(StoredSession session) async {
    try {
      final key = accountKeyForSession(session);
      final accounts = List<SavedKretaAccount>.from(await loadSavedAccounts());
      final idx = accounts.indexWhere((a) => a.accountKey == key);
      if (idx < 0) return;
      final existing = accounts[idx];
      if (existing.session.accessToken == session.accessToken &&
          existing.session.refreshToken == session.refreshToken &&
          existing.session.expiresAt == session.expiresAt) {
        return;
      }
      accounts[idx] = SavedKretaAccount(
        accountKey: existing.accountKey,
        session: session,
        studentName: existing.studentName,
        instituteName: existing.instituteName,
        nickname: existing.nickname,
        customPhotoPath: existing.customPhotoPath,
      );
      await _persistSavedAccounts(accounts);
    } catch (_) {}
  }

  /// Inserts or updates [session] in the saved multi-account roster.
  Future<List<SavedKretaAccount>> upsertSavedAccount(
    StoredSession session, {
    String? studentName,
    String? instituteName,
    String? nickname,
    String? customPhotoPath,
    bool setAsActive = true,
  }) async {
    final key = accountKeyForSession(session);
    final accounts = List<SavedKretaAccount>.from(await loadSavedAccounts());
    final idx = accounts.indexWhere((a) => a.accountKey == key);
    final existing = idx >= 0 ? accounts[idx] : null;
    final updated = SavedKretaAccount(
      accountKey: key,
      session: session,
      studentName: (studentName != null && studentName.trim().isNotEmpty)
          ? studentName.trim()
          : existing?.studentName,
      instituteName: (instituteName != null && instituteName.trim().isNotEmpty)
          ? instituteName.trim()
          : existing?.instituteName,
      nickname: nickname ?? existing?.nickname,
      customPhotoPath: customPhotoPath ?? existing?.customPhotoPath,
    );
    if (idx >= 0) {
      accounts[idx] = updated;
    } else {
      accounts.add(updated);
    }
    await _persistSavedAccounts(accounts);
    if (setAsActive) {
      try {
        final sp = await SharedPreferences.getInstance();
        await sp.setString(_keyActiveAccountKey, key);
      } catch (_) {}
      await saveSession(session);
    }
    return accounts;
  }

  /// Monotonically increasing generation token incremented on every account
  /// switch so stale async responses from rapid consecutive switches are
  /// cleanly discarded.
  static int _accountSwitchGeneration = 0;

  static int get accountSwitchGeneration => _accountSwitchGeneration;

  /// Switches the active KRÉTA session to [accountKey], flushing any rotated
  /// outgoing tokens into saved accounts, isolating caches, and updating active
  /// storage so background sync & Wear sync track the switch cleanly.
  Future<StoredSession?> switchActiveAccount(
    String accountKey, {
    bool notifySession = true,
  }) async {
    final gen = ++_accountSwitchGeneration;
    // Flush the outgoing account's newest rotated tokens before switching away.
    final outgoing = _lastRefreshedSession ?? sessionNotifier.value;
    if (outgoing != null && accountKeyForSession(outgoing) != accountKey) {
      await _syncSessionIntoSavedAccounts(outgoing);
      if (gen != _accountSwitchGeneration) return null;
    }

    final accounts = await loadSavedAccounts();
    if (gen != _accountSwitchGeneration) return null;
    final match = accounts.cast<SavedKretaAccount?>().firstWhere(
          (a) => a?.accountKey == accountKey,
          orElse: () => null,
        );
    if (match == null) return null;
    _sessionGeneration++;
    _lastRefreshedSession = null;
    clearReauthRequired();
    try {
      final sp = await SharedPreferences.getInstance();
      if (gen != _accountSwitchGeneration) return null;
      await sp.setString(_keyActiveAccountKey, accountKey);
    } catch (_) {}
    if (gen != _accountSwitchGeneration) return null;
    await saveSession(match.session, notify: notifySession);
    if (gen != _accountSwitchGeneration) return null;
    return match.session;
  }

  /// Removes [accountKey] and wipes ONLY its per-account dashboard cache,
  /// read-message bucket, and notification snapshot. Returns the next active
  /// session if another account remains, or `null` if no accounts remain.
  Future<StoredSession?> removeSavedAccount(
    String accountKey, {
    String? currentActiveKey,
  }) async {
    final accounts = List<SavedKretaAccount>.from(await loadSavedAccounts());
    accounts.removeWhere((a) => a.accountKey == accountKey);
    await _persistSavedAccounts(accounts);
    await clearDashboardCache(accountKey);
    try {
      final sp = await SharedPreferences.getInstance();
      final snapRaw = sp.getString('kreta_notification_snapshot_v1');
      if (snapRaw != null && snapRaw.isNotEmpty) {
        final decoded = jsonDecode(snapRaw);
        if (decoded is Map && decoded.containsKey(accountKey)) {
          decoded.remove(accountKey);
          await sp.setString(
            'kreta_notification_snapshot_v1',
            jsonEncode(decoded),
          );
        }
      }
    } catch (_) {}

    if (accounts.isEmpty) {
      await clearSession(isUserInitiated: true);
      return null;
    }
    final bool removedActive = currentActiveKey == null ||
        currentActiveKey == accountKey ||
        !accounts.any((a) => a.accountKey == currentActiveKey);
    if (removedActive) {
      return switchActiveAccount(accounts.first.accountKey);
    }
    return accounts
        .firstWhere((a) => a.accountKey == currentActiveKey)
        .session;
  }

  /// Loads locally persisted read message keys for [accountKey].
  Future<Set<String>> loadReadMessageIds({String? accountKey}) async {
    final key = (accountKey == null || accountKey.trim().isEmpty)
        ? 'default'
        : accountKey.trim();
    try {
      final raw = await _storage.read(key: _keyReadMessageIds);
      if (raw == null || raw.isEmpty) return <String>{};
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        final bucket = decoded[key];
        if (bucket is List) {
          return bucket
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .toSet();
        }
      }
    } catch (_) {}
    return <String>{};
  }

  /// Persists [messageKeys] as read locally for [accountKey] so system messages
  /// and offline views stay marked read across app restarts.
  Future<void> markMessagesReadLocally(
    Iterable<String> messageKeys, {
    String? accountKey,
  }) async {
    final cleanKeys = messageKeys
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    if (cleanKeys.isEmpty) return;

    final acct = (accountKey == null || accountKey.trim().isEmpty)
        ? 'default'
        : accountKey.trim();
    try {
      final map = <String, List<String>>{};
      final raw = await _storage.read(key: _keyReadMessageIds);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          for (final entry in decoded.entries) {
            if (entry.value is List) {
              map[entry.key.toString()] = (entry.value as List)
                  .map((e) => e.toString().trim())
                  .where((e) => e.isNotEmpty)
                  .toList();
            }
          }
        }
      }
      final existing = map[acct] ?? <String>[];
      final merged = <String>{...existing, ...cleanKeys}.toList();
      const maxStoredIds = 2500;
      map[acct] = merged.length > maxStoredIds
          ? merged.sublist(merged.length - maxStoredIds)
          : merged;
      await _storage.write(
        key: _keyReadMessageIds,
        value: jsonEncode(map),
      );
    } catch (_) {}
  }

  /// Persists serialized dashboard cache JSON scoped per account.
  Future<void> saveDashboardCacheJson(
    String accountKey,
    String jsonPayload,
  ) async {
    try {
      await _storage.write(
        key: '$_keyDashboardCachePrefix$accountKey',
        value: jsonPayload,
      );
    } catch (_) {}
  }

  /// Loads cached dashboard JSON scoped per account, or `null` if unavailable.
  Future<String?> loadDashboardCacheJson(String accountKey) async {
    try {
      return await _storage.read(key: '$_keyDashboardCachePrefix$accountKey');
    } catch (_) {
      return null;
    }
  }

  /// Removes cached dashboard JSON for [accountKey].
  Future<void> clearDashboardCache(String accountKey) async {
    try {
      await _storage.delete(key: '$_keyDashboardCachePrefix$accountKey');
    } catch (_) {}
  }

  static const String prefsReporterTokenKey = 'bug_report_reporter_token_v1';
  static const String prefsSubmittedTicketIdsKey =
      'bug_report_submitted_ticket_ids_v1';
  static const String prefsCachedTicketsJsonKey =
      'bug_report_cached_tickets_v1';

  static String? _inMemoryReporterToken;
  static List<String> _inMemorySubmittedTicketIds = <String>[];
  static String? _inMemoryCachedTicketsJson;

  static String _generateUuidV4() {
    Random rng;
    try {
      rng = Random.secure();
    } catch (_) {
      rng = Random();
    }
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    String hex(int b) => b.toRadixString(16).padLeft(2, '0');
    final b = bytes.map(hex).join();
    return '${b.substring(0, 8)}-${b.substring(8, 12)}-${b.substring(12, 16)}-${b.substring(16, 20)}-${b.substring(20, 32)}';
  }

  /// Returns a stable anonymous UUID reporter identifier persisted in
  /// `SharedPreferences` so users can track and delete tickets they submitted
  /// from this device without a separate login.
  Future<String> getOrCreateReporterToken() async {
    final sp = await _safeSharedPrefs();
    final stored = sp?.getString(prefsReporterTokenKey)?.trim();
    if (stored != null && stored.isNotEmpty) {
      _inMemoryReporterToken = stored;
      return stored;
    }
    if (_inMemoryReporterToken != null && _inMemoryReporterToken!.isNotEmpty) {
      if (sp != null) {
        try {
          await sp.setString(prefsReporterTokenKey, _inMemoryReporterToken!);
        } catch (_) {}
      }
      return _inMemoryReporterToken!;
    }
    final fresh = _generateUuidV4();
    _inMemoryReporterToken = fresh;
    if (sp != null) {
      try {
        await sp.setString(prefsReporterTokenKey, fresh);
      } catch (_) {}
    }
    return fresh;
  }

  /// Loads the persisted list of ticket IDs submitted from this device.
  Future<List<String>> loadSubmittedTicketIds() async {
    final sp = await _safeSharedPrefs();
    final stored = sp?.getStringList(prefsSubmittedTicketIdsKey);
    if (stored != null) {
      final clean = stored
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
      _inMemorySubmittedTicketIds = clean;
      return clean;
    }
    return List<String>.from(_inMemorySubmittedTicketIds);
  }

  /// Persists the list of ticket IDs submitted from this device.
  Future<void> saveSubmittedTicketIds(List<String> ids) async {
    final seen = <String>{};
    final clean = <String>[];
    for (final raw in ids) {
      final trimmed = raw.trim();
      if (trimmed.isNotEmpty && seen.add(trimmed)) {
        clean.add(trimmed);
      }
    }
    _inMemorySubmittedTicketIds = clean;
    final sp = await _safeSharedPrefs();
    if (sp != null) {
      try {
        await sp.setStringList(prefsSubmittedTicketIdsKey, clean);
      } catch (_) {}
    }
  }

  /// Loads the serialized JSON cache of submitted bug tickets.
  Future<String?> loadCachedTicketsJson() async {
    final sp = await _safeSharedPrefs();
    final stored = sp?.getString(prefsCachedTicketsJsonKey);
    if (stored != null && stored.isNotEmpty) {
      _inMemoryCachedTicketsJson = stored;
      return stored;
    }
    return _inMemoryCachedTicketsJson;
  }

  /// Persists the serialized JSON cache of submitted bug tickets.
  Future<void> saveCachedTicketsJson(String jsonPayload) async {
    _inMemoryCachedTicketsJson = jsonPayload;
    final sp = await _safeSharedPrefs();
    if (sp != null) {
      try {
        await sp.setString(prefsCachedTicketsJsonKey, jsonPayload);
      } catch (_) {}
    }
  }

  /// Clears in-memory ticket caches (useful in unit tests).
  static void resetTicketMemoryCacheForTest() {
    _inMemoryReporterToken = null;
    _inMemorySubmittedTicketIds = <String>[];
    _inMemoryCachedTicketsJson = null;
  }
}

/// Saved KRÉTA account entry for Multi-Account switching.
class SavedKretaAccount {
  final String accountKey;
  final StoredSession session;
  final String? studentName;
  final String? instituteName;
  final String? nickname;
  final String? customPhotoPath;

  const SavedKretaAccount({
    required this.accountKey,
    required this.session,
    this.studentName,
    this.instituteName,
    this.nickname,
    this.customPhotoPath,
  });

  String get displayLabel {
    if (nickname != null && nickname!.trim().isNotEmpty) {
      return nickname!.trim();
    }
    if (studentName != null && studentName!.trim().isNotEmpty) {
      return studentName!.trim();
    }
    if (session.userName != null && session.userName!.trim().isNotEmpty) {
      return session.userName!.trim();
    }
    return session.instituteCode;
  }

  String get displaySubtitle {
    if (instituteName != null && instituteName!.trim().isNotEmpty) {
      return instituteName!.trim();
    }
    return session.instituteCode;
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'accountKey': accountKey,
        'accessToken': session.accessToken,
        'refreshToken': session.refreshToken,
        'idToken': session.idToken,
        'instituteCode': session.instituteCode,
        'userName': session.userName,
        'expiresAt': session.expiresAt.toUtc().toIso8601String(),
        'studentName': studentName,
        'instituteName': instituteName,
        if (nickname != null && nickname!.trim().isNotEmpty) 'nickname': nickname,
        if (customPhotoPath != null && customPhotoPath!.trim().isNotEmpty)
          'customPhotoPath': customPhotoPath,
      };

  static SavedKretaAccount? fromJson(Map<String, dynamic> json) {
    final accessToken = (json['accessToken'] as String?)?.trim() ?? '';
    final refreshToken = (json['refreshToken'] as String?)?.trim() ?? '';
    final instituteCode = (json['instituteCode'] as String?)?.trim() ?? '';
    if (accessToken.isEmpty || refreshToken.isEmpty || instituteCode.isEmpty) {
      return null;
    }
    final expiresAt = DateTime.tryParse(json['expiresAt']?.toString() ?? '') ??
        DateTime.now().toUtc();
    final userName = (json['userName'] as String?)?.trim();
    final session = StoredSession(
      accessToken: accessToken,
      refreshToken: refreshToken,
      idToken: (json['idToken'] as String?) ?? '',
      instituteCode: instituteCode,
      userName: (userName != null && userName.isNotEmpty) ? userName : null,
      expiresAt: expiresAt,
    );
    final rawKey = (json['accountKey'] as String?)?.trim();
    final key = (rawKey != null && rawKey.isNotEmpty)
        ? rawKey
        : TokenStorageService.accountKeyForSession(session);
    return SavedKretaAccount(
      accountKey: key,
      session: session,
      studentName: (json['studentName'] as String?)?.trim(),
      instituteName: (json['instituteName'] as String?)?.trim(),
      nickname: (json['nickname'] as String?)?.trim(),
      customPhotoPath: (json['customPhotoPath'] as String?)?.trim(),
    );
  }
}
