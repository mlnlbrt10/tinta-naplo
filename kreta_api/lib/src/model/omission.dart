import '../extensions.dart';
import 'generic.dart';
import 'subject.dart';

class Omission extends UidObj {
  final Subject subject;
  final OmittedLesson? lesson;
  final DateTime date;
  final String teacher;
  final NameUidDesc? type;
  final NameUidDesc? mode;
  final int? lateForMin;
  final DateTime createdAt;
  final OmissionState state;
  final NameUidDesc? proofType;
  final UidObj? classGroup;

  Omission({
    required super.uid,
    required this.subject,
    required this.lesson,
    required this.date,
    required this.teacher,
    this.type,
    this.mode,
    this.lateForMin,
    required this.createdAt,
    required this.state,
    required this.proofType,
    this.classGroup,
  });

  static const String unknownSubjectName = 'Egyéb / Ismeretlen tantárgy';

  static String _cleanString(Object? raw) {
    if (raw == null) return '';
    final trimmed = raw.toString().trim();
    if (trimmed.isEmpty) return '';
    final lower = trimmed.toLowerCase();
    if (lower == 'null' || lower == 'undefined') return '';
    return trimmed;
  }

  factory Omission.fromJson(Map<String, dynamic> json) {
    final rawSubject = json['Tantargy'];
    final Subject subject;
    if (rawSubject is Map) {
      final parsed = Subject.fromJson(Map<String, dynamic>.from(rawSubject));
      final cleanUid = _cleanString(parsed.uid);
      final cleanName = _cleanString(parsed.name);
      final fallbackName = _cleanString(json['TantargyNev'] ?? json['TantargyNeve']);
      final resolvedName = cleanName.isNotEmpty
          ? cleanName
          : (fallbackName.isNotEmpty ? fallbackName : unknownSubjectName);
      subject = Subject(
        uid: cleanUid,
        name: resolvedName,
        category: parsed.category,
        sortIndex: parsed.sortIndex,
      );
    } else {
      final fallbackName = _cleanString(json['TantargyNev'] ?? json['TantargyNeve']);
      subject = Subject(
        uid: '',
        name: fallbackName.isNotEmpty ? fallbackName : unknownSubjectName,
        category: NameUidDesc(uid: '', name: '', description: ''),
        sortIndex: 0,
      );
    }
    final rawOra = json['Ora'];
    return Omission(
      uid: _cleanString(json['Uid']),
      subject: subject,
      lesson: rawOra is Map
          ? OmittedLesson.fromJson(Map<String, dynamic>.from(rawOra))
          : null,
      date: json.localDate('Datum') ?? DateTime.now(),
      teacher: _cleanString(json['RogzitoTanarNeve']),
      type: json.nameUidDesc('Tipus'),
      mode: json.nameUidDesc('Mod'),
      lateForMin: (json['KesesPercben'] as num?)?.toInt(),
      createdAt: json.localDate('KeszitesDatuma') ?? DateTime.now(),
      state: OmissionState.fromString(
        _cleanString(json['IgazolasAllapota']),
      ),
      proofType: json.nameUidDesc('IgazolasTipusa'),
      classGroup: json.uid('OsztalyCsoport'),
    );
  }

  @override
  Map<String, dynamic> toJson() => {
        'Uid': uid,
        'Tantargy': subject.toJson(),
        'Ora': lesson?.toJson(),
        'Datum': date.toUtc().toIso8601String(),
        'RogzitoTanarNeve': teacher,
        'Tipus': type?.toJson(),
        'Mod': mode?.toJson(),
        'KesesPercben': lateForMin,
        'KeszitesDatuma': createdAt.toUtc().toIso8601String(),
        'IgazolasAllapota': state.key,
        'IgazolasTipusa': proofType?.toJson(),
        'OsztalyCsoport': classGroup?.toJson(),
      };

  @override
  String toString() {
    return 'Omission('
        'uid: "$uid", '
        'subject: $subject, '
        'c: $lesson, '
        'date: $date, '
        'teacher: "$teacher", '
        'type: $type, '
        'mode: $mode, '
        'lateForMin: $lateForMin, '
        'createdAt: $createdAt, '
        'state: "$state", '
        'proofType: $proofType, '
        'classGroup: $classGroup'
        ')';
  }
}

enum OmissionState {
  excused("Igazolt"),
  unexcused("Igazolatlan"),
  pending("Igazolando"),
  unknown("");

  final String key;
  const OmissionState(this.key);

  static fromString(String string) {
    for (final state in OmissionState.values) {
      if (state.key == string) {
        return state;
      }
    }
    print("Unknown omission state: ${string}");
    return OmissionState.unknown;
  }
}

class OmittedLesson {
  final DateTime start;
  final DateTime end;
  final int? classNo;

  const OmittedLesson({
    required this.start,
    required this.end,
    required this.classNo,
  });

  factory OmittedLesson.fromJson(Map<String, dynamic> json) {
    return OmittedLesson(
      start: json.localDate('KezdoDatum') ?? DateTime.now(),
      end: json.localDate('VegDatum') ?? DateTime.now(),
      classNo: (json['Oraszam'] as num?)?.toInt(),
    );
  }

  Map<String, dynamic> toJson() => {
        'KezdoDatum': start.toUtc().toIso8601String(),
        'VegDatum': end.toUtc().toIso8601String(),
        'Oraszam': classNo,
      };

  @override
  String toString() {
    return 'OmittedLesson('
        'start: "$start", '
        'end: "$end", '
        'classNo: $classNo'
        ')';
  }
}
