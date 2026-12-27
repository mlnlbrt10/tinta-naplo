import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Transit vehicle mode for a planned commute leg.
enum CommuteTransitMode {
  bus('bus', 'Busz'),
  train('train', 'Vonat'),
  local('local', 'Helyi járat');

  final String id;
  final String label;

  const CommuteTransitMode(this.id, this.label);

  static CommuteTransitMode fromId(String? raw) {
    return switch (raw) {
      'train' => CommuteTransitMode.train,
      'local' => CommuteTransitMode.local,
      _ => CommuteTransitMode.bus,
    };
  }
}

/// Direction tag for a transit leg inside a school day.
enum CommuteLegDirection {
  outboundMorning('morning', 'Reggeli indulás'),
  returnAfternoon('afternoon', 'Hazautazás'),
  custom('custom', 'Egyéni járat');

  final String id;
  final String label;

  const CommuteLegDirection(this.id, this.label);

  static CommuteLegDirection fromId(String? raw) {
    return switch (raw) {
      'afternoon' => CommuteLegDirection.returnAfternoon,
      'custom' => CommuteLegDirection.custom,
      _ => CommuteLegDirection.outboundMorning,
    };
  }
}

/// Local feeder or transfer connection attached to a main transit leg
/// (e.g. local bus to reach the train station or long-distance stop).
@immutable
class CommuteFeederLeg {
  final String id;
  final CommuteTransitMode mode;
  final String line;
  final String fromStop;
  final String toStop;
  final String departureTime;
  final String? arrivalTime;

  const CommuteFeederLeg({
    required this.id,
    this.mode = CommuteTransitMode.local,
    required this.line,
    required this.fromStop,
    required this.toStop,
    required this.departureTime,
    this.arrivalTime,
  });

  CommuteFeederLeg copyWith({
    String? id,
    CommuteTransitMode? mode,
    String? line,
    String? fromStop,
    String? toStop,
    String? departureTime,
    String? arrivalTime,
    bool clearArrivalTime = false,
  }) {
    return CommuteFeederLeg(
      id: id ?? this.id,
      mode: mode ?? this.mode,
      line: line ?? this.line,
      fromStop: fromStop ?? this.fromStop,
      toStop: toStop ?? this.toStop,
      departureTime: departureTime ?? this.departureTime,
      arrivalTime: clearArrivalTime ? null : (arrivalTime ?? this.arrivalTime),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'mode': mode.id,
        'line': line,
        'fromStop': fromStop,
        'toStop': toStop,
        'departureTime': departureTime,
        if (arrivalTime != null && arrivalTime!.trim().isNotEmpty)
          'arrivalTime': arrivalTime!.trim(),
      };

  factory CommuteFeederLeg.fromJson(Map<String, dynamic> json) {
    final rawArrival = (json['arrivalTime'] as String?)?.trim();
    return CommuteFeederLeg(
      id: (json['id'] as String?)?.trim().isNotEmpty == true
          ? (json['id'] as String).trim()
          : 'feeder_${DateTime.now().microsecondsSinceEpoch}',
      mode: CommuteTransitMode.fromId(json['mode'] as String?),
      line: (json['line'] as String? ?? '').trim(),
      fromStop: (json['fromStop'] as String? ?? '').trim(),
      toStop: (json['toStop'] as String? ?? '').trim(),
      departureTime: (json['departureTime'] as String? ?? '07:00').trim(),
      arrivalTime:
          rawArrival != null && rawArrival.isNotEmpty ? rawArrival : null,
    );
  }
}

/// Backup departure option ("B-terv") attached to a transit leg when a class
/// ends earlier/later or a primary departure is missed.
@immutable
class CommuteAlternativeOption {
  final String id;
  final String line;
  final String stop;
  final String departureTime;
  final String note;

  const CommuteAlternativeOption({
    required this.id,
    required this.line,
    required this.stop,
    required this.departureTime,
    this.note = '',
  });

  CommuteAlternativeOption copyWith({
    String? id,
    String? line,
    String? stop,
    String? departureTime,
    String? note,
  }) {
    return CommuteAlternativeOption(
      id: id ?? this.id,
      line: line ?? this.line,
      stop: stop ?? this.stop,
      departureTime: departureTime ?? this.departureTime,
      note: note ?? this.note,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'line': line,
        'stop': stop,
        'departureTime': departureTime,
        if (note.trim().isNotEmpty) 'note': note.trim(),
      };

  factory CommuteAlternativeOption.fromJson(Map<String, dynamic> json) {
    return CommuteAlternativeOption(
      id: (json['id'] as String?)?.trim().isNotEmpty == true
          ? (json['id'] as String).trim()
          : 'alt_${DateTime.now().microsecondsSinceEpoch}',
      line: (json['line'] as String? ?? '').trim(),
      stop: (json['stop'] as String? ?? '').trim(),
      departureTime: (json['departureTime'] as String? ?? '').trim(),
      note: (json['note'] as String? ?? '').trim(),
    );
  }
}

/// Planned transit leg for a school day (morning outbound, afternoon return,
/// or custom departure).
@immutable
class CommuteTransitLeg {
  final String id;
  final CommuteLegDirection direction;
  final String? customLabel;
  final CommuteTransitMode mode;
  final String line;
  final String boardingStop;
  final String destinationStop;
  final String departureTime;
  final String? arrivalTime;
  final List<CommuteFeederLeg> feederLegs;
  final List<CommuteAlternativeOption> alternatives;

  const CommuteTransitLeg({
    required this.id,
    this.direction = CommuteLegDirection.outboundMorning,
    this.customLabel,
    this.mode = CommuteTransitMode.bus,
    required this.line,
    required this.boardingStop,
    required this.destinationStop,
    required this.departureTime,
    this.arrivalTime,
    this.feederLegs = const <CommuteFeederLeg>[],
    this.alternatives = const <CommuteAlternativeOption>[],
  });

  String get displayDirectionLabel {
    final custom = customLabel?.trim() ?? '';
    if (direction == CommuteLegDirection.custom && custom.isNotEmpty) {
      return custom;
    }
    return direction.label;
  }

  /// Minutes since midnight for chronological ordering; unknown formats sort last.
  int get departureMinutes {
    final parts = departureTime.trim().split(':');
    if (parts.length != 2) return 24 * 60 + 99;
    final h = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    if (h == null || m == null) return 24 * 60 + 99;
    return h * 60 + m;
  }

  CommuteTransitLeg copyWith({
    String? id,
    CommuteLegDirection? direction,
    String? customLabel,
    bool clearCustomLabel = false,
    CommuteTransitMode? mode,
    String? line,
    String? boardingStop,
    String? destinationStop,
    String? departureTime,
    String? arrivalTime,
    bool clearArrivalTime = false,
    List<CommuteFeederLeg>? feederLegs,
    List<CommuteAlternativeOption>? alternatives,
  }) {
    return CommuteTransitLeg(
      id: id ?? this.id,
      direction: direction ?? this.direction,
      customLabel:
          clearCustomLabel ? null : (customLabel ?? this.customLabel),
      mode: mode ?? this.mode,
      line: line ?? this.line,
      boardingStop: boardingStop ?? this.boardingStop,
      destinationStop: destinationStop ?? this.destinationStop,
      departureTime: departureTime ?? this.departureTime,
      arrivalTime: clearArrivalTime ? null : (arrivalTime ?? this.arrivalTime),
      feederLegs: feederLegs ?? this.feederLegs,
      alternatives: alternatives ?? this.alternatives,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'direction': direction.id,
        if (customLabel != null && customLabel!.trim().isNotEmpty)
          'customLabel': customLabel!.trim(),
        'mode': mode.id,
        'line': line,
        'boardingStop': boardingStop,
        'destinationStop': destinationStop,
        'departureTime': departureTime,
        if (arrivalTime != null && arrivalTime!.trim().isNotEmpty)
          'arrivalTime': arrivalTime!.trim(),
        'feederLegs': [for (final f in feederLegs) f.toJson()],
        'alternatives': [for (final a in alternatives) a.toJson()],
      };

  factory CommuteTransitLeg.fromJson(Map<String, dynamic> json) {
    final rawCustom = (json['customLabel'] as String?)?.trim();
    final rawArrival = (json['arrivalTime'] as String?)?.trim();
    final rawFeeders = json['feederLegs'] as List<dynamic>? ?? const [];
    final rawAlts = json['alternatives'] as List<dynamic>? ?? const [];
    return CommuteTransitLeg(
      id: (json['id'] as String?)?.trim().isNotEmpty == true
          ? (json['id'] as String).trim()
          : 'leg_${DateTime.now().microsecondsSinceEpoch}',
      direction: CommuteLegDirection.fromId(json['direction'] as String?),
      customLabel: rawCustom != null && rawCustom.isNotEmpty ? rawCustom : null,
      mode: CommuteTransitMode.fromId(json['mode'] as String?),
      line: (json['line'] as String? ?? '').trim(),
      boardingStop: (json['boardingStop'] as String? ?? '').trim(),
      destinationStop: (json['destinationStop'] as String? ?? '').trim(),
      departureTime: (json['departureTime'] as String? ?? '07:00').trim(),
      arrivalTime:
          rawArrival != null && rawArrival.isNotEmpty ? rawArrival : null,
      feederLegs: [
        for (final item in rawFeeders)
          if (item is Map<String, dynamic>) CommuteFeederLeg.fromJson(item),
      ],
      alternatives: [
        for (final item in rawAlts)
          if (item is Map<String, dynamic>)
            CommuteAlternativeOption.fromJson(item),
      ],
    );
  }
}

/// Complete transit schedule for either a weekday (`Hétfő`..`Vasárnap`) or
/// a specific date override (`YYYY-MM-DD`).
@immutable
class DailyCommuteSchedule {
  final String defaultBoardingStop;
  final List<CommuteTransitLeg> legs;

  const DailyCommuteSchedule({
    this.defaultBoardingStop = '',
    this.legs = const <CommuteTransitLeg>[],
  });

  bool get isEmpty => defaultBoardingStop.trim().isEmpty && legs.isEmpty;

  List<CommuteTransitLeg> get sortedLegs {
    final copy = List<CommuteTransitLeg>.from(legs);
    copy.sort((a, b) => a.departureMinutes.compareTo(b.departureMinutes));
    return copy;
  }

  List<CommuteTransitLeg> get morningLegs => sortedLegs
      .where((l) => l.direction == CommuteLegDirection.outboundMorning)
      .toList(growable: false);

  List<CommuteTransitLeg> get afternoonAndCustomLegs => sortedLegs
      .where((l) => l.direction != CommuteLegDirection.outboundMorning)
      .toList(growable: false);

  DailyCommuteSchedule copyWith({
    String? defaultBoardingStop,
    List<CommuteTransitLeg>? legs,
  }) {
    return DailyCommuteSchedule(
      defaultBoardingStop: defaultBoardingStop ?? this.defaultBoardingStop,
      legs: legs ?? this.legs,
    );
  }

  Map<String, dynamic> toJson() => {
        if (defaultBoardingStop.trim().isNotEmpty)
          'defaultBoardingStop': defaultBoardingStop.trim(),
        'legs': [for (final leg in legs) leg.toJson()],
      };

  factory DailyCommuteSchedule.fromJson(Map<String, dynamic> json) {
    final rawLegs = json['legs'] as List<dynamic>? ?? const [];
    return DailyCommuteSchedule(
      defaultBoardingStop:
          (json['defaultBoardingStop'] as String? ?? '').trim(),
      legs: [
        for (final item in rawLegs)
          if (item is Map<String, dynamic>) CommuteTransitLeg.fromJson(item),
      ],
    );
  }
}

/// Resolved commute plan result distinguishing weekday defaults from date overrides.
@immutable
class ResolvedDayCommute {
  final DailyCommuteSchedule schedule;
  final bool isDateOverride;

  const ResolvedDayCommute({
    required this.schedule,
    required this.isDateOverride,
  });
}

/// Persistent commute plan configuration containing weekly schedules (`1..7`)
/// plus optional specific-date overrides (`YYYY-MM-DD`).
@immutable
class CommutePlanConfig {
  final Map<int, DailyCommuteSchedule> weekdaySchedules;
  final Map<String, DailyCommuteSchedule> dateOverrides;

  const CommutePlanConfig({
    this.weekdaySchedules = const <int, DailyCommuteSchedule>{},
    this.dateOverrides = const <String, DailyCommuteSchedule>{},
  });

  static String dateKey(DateTime day) {
    final local = day.toLocal();
    final y = local.year.toString().padLeft(4, '0');
    final m = local.month.toString().padLeft(2, '0');
    final d = local.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  ResolvedDayCommute resolveForDate(DateTime day) {
    final key = dateKey(day);
    final override = dateOverrides[key];
    if (override != null) {
      return ResolvedDayCommute(schedule: override, isDateOverride: true);
    }
    return ResolvedDayCommute(
      schedule:
          weekdaySchedules[day.weekday] ?? const DailyCommuteSchedule(),
      isDateOverride: false,
    );
  }

  CommutePlanConfig copyWith({
    Map<int, DailyCommuteSchedule>? weekdaySchedules,
    Map<String, DailyCommuteSchedule>? dateOverrides,
  }) {
    return CommutePlanConfig(
      weekdaySchedules: weekdaySchedules ?? this.weekdaySchedules,
      dateOverrides: dateOverrides ?? this.dateOverrides,
    );
  }

  String toJsonString() => jsonEncode({
        'version': 1,
        'weekdays': {
          for (final entry in weekdaySchedules.entries)
            '${entry.key}': entry.value.toJson(),
        },
        'overrides': {
          for (final entry in dateOverrides.entries)
            entry.key: entry.value.toJson(),
        },
      });

  factory CommutePlanConfig.fromJsonString(String? raw) {
    if (raw == null || raw.trim().isEmpty) {
      return const CommutePlanConfig();
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return const CommutePlanConfig();
      final rawWeekdays = decoded['weekdays'] as Map<String, dynamic>? ?? const {};
      final rawOverrides =
          decoded['overrides'] as Map<String, dynamic>? ?? const {};
      final weekdays = <int, DailyCommuteSchedule>{};
      for (final entry in rawWeekdays.entries) {
        final wd = int.tryParse(entry.key);
        final val = entry.value;
        if (wd != null && wd >= 1 && wd <= 7 && val is Map<String, dynamic>) {
          weekdays[wd] = DailyCommuteSchedule.fromJson(val);
        }
      }
      final overrides = <String, DailyCommuteSchedule>{};
      for (final entry in rawOverrides.entries) {
        final val = entry.value;
        if (val is Map<String, dynamic>) {
          overrides[entry.key] = DailyCommuteSchedule.fromJson(val);
        }
      }
      return CommutePlanConfig(
        weekdaySchedules: weekdays,
        dateOverrides: overrides,
      );
    } catch (_) {
      return const CommutePlanConfig();
    }
  }
}

/// Account-scoped persistent manager for the daily `Utazási terv` planner.
class CommutePlanService extends ChangeNotifier {
  CommutePlanService._();

  static final CommutePlanService instance = CommutePlanService._();

  static const String _prefsKeyPrefix = 'tinta_commute_plan_v1_';

  final Map<String, CommutePlanConfig> _cache = <String, CommutePlanConfig>{};

  String _normalizeKey(String accountKey) {
    final trimmed = accountKey.trim();
    return trimmed.isEmpty ? 'default' : trimmed;
  }

  CommutePlanConfig getCached(String accountKey) =>
      _cache[_normalizeKey(accountKey)] ?? const CommutePlanConfig();

  Future<CommutePlanConfig> load(String accountKey) async {
    final key = _normalizeKey(accountKey);
    if (_cache.containsKey(key)) return _cache[key]!;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('$_prefsKeyPrefix$key');
      final parsed = CommutePlanConfig.fromJsonString(raw);
      _cache[key] = parsed;
      notifyListeners();
      return parsed;
    } catch (_) {
      return const CommutePlanConfig();
    }
  }

  Future<void> savePlan(String accountKey, CommutePlanConfig config) async {
    final key = _normalizeKey(accountKey);
    _cache[key] = config;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('$_prefsKeyPrefix$key', config.toJsonString());
    } catch (_) {}
  }

  Future<void> saveWeekdaySchedule(
    String accountKey,
    int weekday,
    DailyCommuteSchedule schedule,
  ) async {
    final current = getCached(accountKey);
    final nextWeekdays = Map<int, DailyCommuteSchedule>.from(
      current.weekdaySchedules,
    );
    if (schedule.isEmpty) {
      nextWeekdays.remove(weekday);
    } else {
      nextWeekdays[weekday] = schedule;
    }
    await savePlan(
      accountKey,
      current.copyWith(weekdaySchedules: nextWeekdays),
    );
  }

  Future<void> saveDateOverride(
    String accountKey,
    DateTime date,
    DailyCommuteSchedule? schedule,
  ) async {
    final current = getCached(accountKey);
    final nextOverrides = Map<String, DailyCommuteSchedule>.from(
      current.dateOverrides,
    );
    final dateStr = CommutePlanConfig.dateKey(date);
    if (schedule == null || schedule.isEmpty) {
      nextOverrides.remove(dateStr);
    } else {
      nextOverrides[dateStr] = schedule;
    }
    await savePlan(
      accountKey,
      current.copyWith(dateOverrides: nextOverrides),
    );
  }
}
