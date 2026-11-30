import '../extensions.dart';
import 'generic.dart';
import 'subject.dart';

class Lesson extends NameUid {
  final String date;
  final DateTime start;
  final DateTime end;
  final int? lessonNumber;
  final int? lessonSeqNumber;
  final NameUid? classGroup;
  final String? teacher;
  final Subject? subject;
  final String? theme;
  final String? roomName;
  final NameUidDesc type;
  final NameUidDesc? studentPresence; // required?
  final NameUidDesc state;
  final String? substituteTeacher;
  final String? homeworkUid;
  final String? taskGroupUid;
  final String? languageTaskGroupUid;
  final String? assessmentUid;
  final bool canStudentEditHomework;
  final bool isHomeworkComplete;
  final List<NameUid> attachments;
  final bool isDigitalLesson;
  final String? digitalDeviceList;
  final String? digitalPlatformType;
  final List<String> digitalSupportDeviceTypeList;
  final DateTime createdAt;
  final DateTime lastModifiedAt;

  Lesson({
    required super.uid,
    required this.date,
    required this.start,
    required this.end,
    required super.name,
    this.lessonNumber,
    this.lessonSeqNumber,
    this.classGroup,
    this.teacher,
    this.subject,
    this.theme,
    this.roomName,
    required this.type,
    this.studentPresence,
    required this.state,
    this.substituteTeacher,
    this.homeworkUid,
    this.taskGroupUid,
    this.languageTaskGroupUid,
    this.assessmentUid,
    required this.canStudentEditHomework,
    required this.isHomeworkComplete,
    required this.attachments,
    required this.isDigitalLesson,
    this.digitalDeviceList,
    this.digitalPlatformType,
    required this.digitalSupportDeviceTypeList,
    required this.createdAt,
    required this.lastModifiedAt,
  });

  /// NameUid.id only keeps uid's leading comma-segment, which for lessons
  /// is a recurring slot id shared across weeks — different dated lessons
  /// in the same slot collided on the same cacheKey and overwrote each
  /// other. Hash the full uid instead.
  @override
  int get id => uid.hashCode;

  static String? _cleanNullableString(Object? raw) {
    if (raw == null) return null;
    final trimmed = raw.toString().trim();
    if (trimmed.isEmpty || trimmed.toLowerCase() == 'null') return null;
    return trimmed;
  }

  factory Lesson.fromJson(Map<String, dynamic> json) {
    var attachments = List<NameUid>.empty(growable: true);
    var rawAttachments = json['Csatolmanyok'];

    if (rawAttachments is List) {
      for (var attachment in rawAttachments) {
        if (attachment is Map) {
          attachments.add(
            NameUid.fromJson(Map<String, dynamic>.from(attachment)),
          );
        }
      }
    }
    final start = json.localDate('KezdetIdopont')!;
    final end = json.localDate('VegIdopont')!;
    final rawSubject = json['Tantargy'];
    return Lesson(
      uid: (json['Uid'] ?? '').toString(),
      date: (json['Datum'] ?? '').toString(),
      start: start,
      end: end,
      name: (json['Nev'] ?? '').toString(),
      lessonNumber: (json['Oraszam'] as num?)?.toInt(),
      lessonSeqNumber: (json['OraEvesSorszama'] as num?)?.toInt(),
      classGroup: json.nameUid('OsztalyCsoport'),
      teacher: _cleanNullableString(json['TanarNeve']),
      subject: rawSubject is Map
          ? Subject.fromJson(Map<String, dynamic>.from(rawSubject))
          : null,
      theme: _cleanNullableString(json['Tema']),
      roomName: _cleanNullableString(json['TeremNeve']),
      type: json.nameUidDesc('Tipus') ?? NameUidDesc.EMPTY,
      studentPresence: json.nameUidDesc('TanuloJelenlet'),
      state: json.nameUidDesc('Allapot') ?? NameUidDesc.EMPTY,
      substituteTeacher: _cleanNullableString(json['HelyettesTanarNeve']),
      homeworkUid: json['HaziFeladatUid'],
      taskGroupUid: json['FeladatGroupUid'],
      languageTaskGroupUid: json['NyelviFeladatGroupUid'],
      assessmentUid: json['BejelentettSzamonkeresUid'],
      canStudentEditHomework: json['IsTanuloHaziFeladatEnabled'] == true,
      isHomeworkComplete: json['IsHaziFeladatMegoldva'] == true,
      attachments: attachments,
      isDigitalLesson: json['IsDigitalisOra'] == true,
      digitalDeviceList: json['DigitalisEszkozTipus'],
      digitalPlatformType: json['DigitalisPlatformTipus'],
      digitalSupportDeviceTypeList:
          json['DigitalisTamogatoEszkozTipusList'] != null
          ? List<String>.from(json['DigitalisTamogatoEszkozTipusList'])
          : List<String>.empty(),
      createdAt: json.localDate('Letrehozas') ?? start,
      lastModifiedAt: json.localDate('UtolsoModositas') ?? start,
    );
  }

  Map<String, dynamic> toJson() {
    List<dynamic> rawAttachments = [];

    for (var item in attachments) {
      rawAttachments.add(item.toJson());
    }

    return {
      'Uid': uid,
      'Datum': date,
      'KezdetIdopont': start.toIso8601String(),
      'VegIdopont': end.toIso8601String(),
      'Nev': name,
      'Oraszam': lessonNumber,
      'OraEvesSorszama': lessonSeqNumber,
      'OsztalyCsoport': classGroup?.toJson(),
      'TanarNeve': teacher,
      'Tantargy': subject?.toJson(),
      'Tema': theme,
      'TeremNeve': roomName,
      'Tipus': type.toJson(),
      'TanuloJelenlet': studentPresence?.toJson(),
      'Allapot': state.toJson(),
      'HelyettesTanarNeve': substituteTeacher,
      'HaziFeladatUid': homeworkUid,
      'FeladatGroupUid': taskGroupUid,
      'NyelviFeladatGroupUid': languageTaskGroupUid,
      'BejelentettSzamonkeresUid': assessmentUid,
      'IsTanuloHaziFeladatEnabled': canStudentEditHomework,
      'IsHaziFeladatMegoldva': isHomeworkComplete,
      'Csatolmanyok': rawAttachments,
      'IsDigitalisOra': isDigitalLesson,
      'DigitalisEszkozTipus': digitalDeviceList,
      'DigitalisPlatformTipus': digitalPlatformType,
      'DigitalisTamogatoEszkozTipusList': digitalSupportDeviceTypeList,
      'Letrehozas': createdAt.toIso8601String(),
      'UtolsoModositas': lastModifiedAt.toIso8601String(),
    };
  }

  @override
  String toString() {
    return 'Lesson('
        'uid: "$uid", '
        'date: "$date", '
        'start: $start, '
        'end: $end, '
        'name: "$name", '
        'lessonNumber: $lessonNumber, '
        'lessonSeqNumber: $lessonSeqNumber, '
        'classGroup: $classGroup, '
        'teacher: "$teacher", '
        'subject: $subject, '
        'theme: "$theme", '
        'roomName: "$roomName", '
        'type: $type, '
        'studentPresence: $studentPresence, '
        'state: $state, '
        'substituteTeacher: "$substituteTeacher", '
        'homeworkUid: "$homeworkUid", '
        'taskGroupUid: "$taskGroupUid", '
        'languageTaskGroupUid: "$languageTaskGroupUid", '
        'assessmentUid: "$assessmentUid", '
        'canStudentEditHomework: $canStudentEditHomework, '
        'isHomeworkComplete: $isHomeworkComplete, '
        'attachments: $attachments, '
        'isDigitalLesson: $isDigitalLesson, '
        'digitalDeviceList: "$digitalDeviceList", '
        'digitalPlatformType: "$digitalPlatformType", '
        'digitalSupportDeviceTypeList: $digitalSupportDeviceTypeList, '
        'create: $createdAt, '
        'lastModified: $lastModifiedAt'
        ')';
  }
}
