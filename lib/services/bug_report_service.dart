import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../theme/oled_theme.dart';
import '../utils/platform_support.dart';
import '../utils/uwu_helper.dart';
import 'ticket_service.dart';
import 'token_storage_service.dart';

/// Metadata describing an optional screenshot or screen recording attached to a
/// bug report.
class BugAttachment {
  final String path;
  final String name;
  final int sizeBytes;
  final bool isVideo;

  const BugAttachment({
    required this.path,
    required this.name,
    required this.sizeBytes,
    required this.isVideo,
  });

  String get formattedSizeMb =>
      '${(sizeBytes / (1024 * 1024)).toStringAsFixed(2)} MB';
}

/// Outcome of validating an optional media attachment on the client.
class AttachmentValidationResult {
  final BugAttachment? attachment;
  final String? errorMessage;

  const AttachmentValidationResult._({this.attachment, this.errorMessage});

  const AttachmentValidationResult.ok(BugAttachment value)
      : this._(attachment: value);

  const AttachmentValidationResult.error(String message)
      : this._(errorMessage: message);

  bool get isValid => attachment != null && errorMessage == null;
}

/// Outcome of submitting a bug report to `https://ticket.tintanaplo.hu/api/tickets`.
class BugReportSubmitResult {
  final bool success;
  final int? statusCode;
  final String? errorMessage;
  final BugTicket? ticket;

  const BugReportSubmitResult._({
    required this.success,
    this.statusCode,
    this.errorMessage,
    this.ticket,
  });

  const BugReportSubmitResult.ok({int? statusCode, BugTicket? ticket})
      : this._(success: true, statusCode: statusCode, ticket: ticket);

  const BugReportSubmitResult.failure(
    String message, {
    int? statusCode,
  }) : this._(
          success: false,
          statusCode: statusCode,
          errorMessage: message,
        );
}

class _ProgressForwardingRequest extends http.BaseRequest {
  final Stream<List<int>> _stream;

  _ProgressForwardingRequest(
    super.method,
    super.url, {
    required Map<String, String> headers,
    required Stream<List<int>> stream,
    required int contentLength,
  }) : _stream = stream {
    this.headers.addAll(headers);
    this.contentLength = contentLength;
  }

  @override
  http.ByteStream finalize() {
    super.finalize();
    return http.ByteStream(_stream);
  }
}

/// Privacy-first bug report serializer & uploader for `ticket.tintanaplo.hu`.
class BugReportService {
  BugReportService._();

  static const String endpointUrl = 'https://ticket.tintanaplo.hu/api/tickets';

  static const List<String> categories = <String>[
    'Hiba / Bug',
    'UI / Megjelenés',
    'Ötlet / Javaslat',
  ];

  static const int maxImageBytes = 10 * 1024 * 1024;
  static const int maxVideoBytes = 20 * 1024 * 1024;
  static const int maxTotalAttachmentsBytes = 25 * 1024 * 1024;
  static const int maxAttachmentCount = 8;

  /// Privacy-masks the KRÉTA full student name so full surname and student
  /// identifiers are never sent: `"Albert Milán"` -> `"A. Milán"`,
  /// `"Nagy Anna Eszter"` -> `"N. Anna Eszter"`.
  static String maskReporterName(String? fullName) {
    final raw = fullName?.trim() ?? '';
    if (raw.isEmpty) return 'Névtelen felhasználó';
    final parts = raw.split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return 'Névtelen felhasználó';

    final firstRunes = parts.first.runes;
    if (firstRunes.isEmpty) return 'Névtelen felhasználó';
    final firstInitial = String.fromCharCode(firstRunes.first).toUpperCase();
    if (parts.length == 1) {
      return '$firstInitial.';
    }
    final givenNames = parts.sublist(1).join(' ');
    return '$firstInitial. $givenNames';
  }

  /// Concise description of the active theme, backdrop, and Liquid Glass mode.
  static String describeThemeMode(
    UserProfilePrefs prefs, {
    Brightness? platformBrightness,
  }) {
    final effective = prefs.effectiveForPlatform();
    if (isIOSPlatform) {
      final modeLabel = effective.followSystemTheme
          ? 'Rendszer'
          : (effective.themeStyle == AppThemeStyle.light
              ? 'Világos'
              : 'Sötét');
      return '$modeLabel • Liquid Glass';
    }
    final styleLabel = switch (effective.themeStyle) {
      AppThemeStyle.oledPureBlack => 'OLED Fekete',
      AppThemeStyle.standardDark => 'Sötét',
      AppThemeStyle.light => 'Világos',
    };
    final glassPart = effective.liquidGlassEnabled
        ? 'Liquid Glass (${effective.liquidGlassMode.label})'
        : 'Material mód';
    if (effective.hasAnimatedBackdrop) {
      return '$styleLabel • $glassPart • ${effective.animatedBackdropPreset.label}';
    }
    if (effective.hasCustomBackdrop) {
      return '$styleLabel • $glassPart • Saját háttér';
    }
    final preset = BackgroundPresetInfo.resolve(effective);
    if (preset.id != 'pure_oled') {
      return '$styleLabel • $glassPart • ${preset.label}';
    }
    return '$styleLabel • $glassPart';
  }

  /// Human-readable OS version label without collecting device serials or IDs.
  static String resolveOsVersionLabel() {
    if (kIsWeb) return 'Web';
    final osVer = Platform.operatingSystemVersion.trim();
    if (Platform.isIOS || isIOSPlatform) {
      return osVer.isNotEmpty ? 'iOS ($osVer)' : 'iOS';
    }
    if (Platform.isAndroid) {
      return osVer.isNotEmpty ? 'Android ($osVer)' : 'Android';
    }
    final osName = Platform.operatingSystem;
    return osVer.isNotEmpty ? '$osName ($osVer)' : osName;
  }

  /// Validates client-side size caps (`10 MB` per image, `20 MB` per video,
  /// and `25 MB` combined payload across all attachments).
  static AttachmentValidationResult validateAttachment({
    required String path,
    required String name,
    required int sizeBytes,
    required bool isVideo,
    int currentTotalBytes = 0,
  }) {
    final limit = isVideo ? maxVideoBytes : maxImageBytes;
    final limitMb = isVideo ? 20 : 10;
    if (sizeBytes > limit) {
      final actualMb = (sizeBytes / (1024 * 1024)).toStringAsFixed(1);
      final mediaWord = isVideo ? 'videó' : 'kép';
      return AttachmentValidationResult.error(
        'A kiválasztott $mediaWord túl nagy ($actualMb MB). Maximum $limitMb MB csatolható.',
      );
    }
    final combinedBytes = currentTotalBytes + sizeBytes;
    if (combinedBytes > maxTotalAttachmentsBytes) {
      final combinedMb = (combinedBytes / (1024 * 1024)).toStringAsFixed(1);
      return AttachmentValidationResult.error(
        'A csatolmányok összmérete túl nagy ($combinedMb MB). Összesen maximum 25 MB csatolható.',
      );
    }
    return AttachmentValidationResult.ok(
      BugAttachment(
        path: path,
        name: name,
        sizeBytes: sizeBytes,
        isVideo: isVideo,
      ),
    );
  }

  static List<BugAttachment> _mergeAttachments(
    BugAttachment? attachment,
    List<BugAttachment> attachments,
  ) {
    final merged = <BugAttachment>[];
    final seenPaths = <String>{};
    if (attachment != null && seenPaths.add(attachment.path)) {
      merged.add(attachment);
    }
    for (final item in attachments) {
      if (seenPaths.add(item.path)) {
        merged.add(item);
      }
    }
    return merged;
  }

  /// Builds a clipboard-ready fallback summary if the user is offline or upload fails.
  static String buildCopyableDetails({
    required String reporter,
    required String category,
    required String description,
    required String appVersion,
    required String osVersion,
    required String themeMode,
    BugAttachment? attachment,
    List<BugAttachment> attachments = const <BugAttachment>[],
  }) {
    final mergedAttachments = _mergeAttachments(attachment, attachments);
    final buf = StringBuffer()
      ..writeln('${UwuHelper.brandName()} - Hibajelentés')
      ..writeln('Kategória: $category')
      ..writeln('Beküldő: $reporter')
      ..writeln('Verzió: $appVersion')
      ..writeln('Rendszer: $osVersion')
      ..writeln('Téma: $themeMode');
    if (mergedAttachments.length == 1) {
      final item = mergedAttachments.first;
      buf.writeln('Csatolmány: ${item.name} (${item.formattedSizeMb})');
    } else if (mergedAttachments.length > 1) {
      final summary = mergedAttachments
          .map((item) => '${item.name} (${item.formattedSizeMb})')
          .join(', ');
      buf.writeln('Csatolmányok (${mergedAttachments.length}): $summary');
    }
    buf
      ..writeln()
      ..writeln('Leírás:')
      ..writeln(description.trim());
    return buf.toString();
  }

  static bool _isTransientGatewayStatus(int code) =>
      code == 502 || code == 503 || code == 504 || (code >= 520 && code <= 524);

  /// Submits the bug report as `multipart/form-data` to [endpointUrl].
  ///
  /// Retries transient gateway errors (HTTP 502/503/504/52x) and temporary
  /// network/timeout failures up to [maxAttempts] times unless an immutable
  /// [attachmentFileOverride] stream is supplied.
  static Future<BugReportSubmitResult> submitTicket({
    required String reporter,
    required String category,
    required String description,
    required String appVersion,
    required String osVersion,
    required String themeMode,
    String? reporterToken,
    BugAttachment? attachment,
    List<BugAttachment> attachments = const <BugAttachment>[],
    void Function(double progress)? onProgress,
    http.Client? client,
    Duration timeout = const Duration(seconds: 25),
    int maxAttempts = 3,
    Duration retryDelay = const Duration(milliseconds: 600),
    http.MultipartFile? attachmentFileOverride,
  }) async {
    final mergedAttachments = _mergeAttachments(attachment, attachments);
    if (attachmentFileOverride == null && mergedAttachments.isNotEmpty) {
      var runningBytes = 0;
      for (final item in mergedAttachments) {
        final check = validateAttachment(
          path: item.path,
          name: item.name,
          sizeBytes: item.sizeBytes,
          isVideo: item.isVideo,
          currentTotalBytes: runningBytes,
        );
        if (!check.isValid) {
          return BugReportSubmitResult.failure(
            check.errorMessage ?? 'A csatolmány mérete meghaladja a korlátot.',
          );
        }
        runningBytes += item.sizeBytes;
      }
    }

    final ownClient = client == null;
    final httpClient = client ?? http.Client();
    final effectiveAttempts =
        attachmentFileOverride != null ? 1 : maxAttempts.clamp(1, 5);
    final candidateEndpoints = attachmentFileOverride != null
        ? const <String>[endpointUrl]
        : const <String>[
            endpointUrl,
            '$endpointUrl/',
            'https://ticket.tintanaplo.hu/tickets',
          ];
    final cleanReporterToken = reporterToken?.trim() ?? '';

    try {
      BugReportSubmitResult? lastFailure;
      for (final candidateUrl in candidateEndpoints) {
        final endpointUri = Uri.parse(candidateUrl);
        var routeNotFound = false;

        for (int attempt = 1; attempt <= effectiveAttempts; attempt++) {
          try {
            final request = http.MultipartRequest('POST', endpointUri)
              ..headers['Accept'] = 'application/json'
              ..headers['User-Agent'] = 'TintaNaplo-App'
              ..headers['X-Client'] = 'Tinta-Naplo'
              ..fields['reporter'] = reporter
              ..fields['category'] = category
              ..fields['description'] = description.trim()
              ..fields['app_version'] = appVersion
              ..fields['os_version'] = osVersion
              ..fields['theme_mode'] = themeMode;

            if (cleanReporterToken.isNotEmpty) {
              request.headers['X-Reporter-Token'] = cleanReporterToken;
              request.fields['reporter_token'] = cleanReporterToken;
            }

            if (attachmentFileOverride != null) {
              request.files.add(attachmentFileOverride);
            } else if (mergedAttachments.isNotEmpty) {
              request.fields['attachment_count'] =
                  mergedAttachments.length.toString();
              request.fields['attachment_metadata'] = jsonEncode(
                mergedAttachments
                    .map(
                      (a) => <String, dynamic>{
                        'name': a.name,
                        'size_bytes': a.sizeBytes,
                        'is_video': a.isVideo,
                      },
                    )
                    .toList(),
              );
              for (final item in mergedAttachments) {
                final f = File(item.path);
                if (f.existsSync() && f.lengthSync() <= 2 * 1024 * 1024) {
                  request.files.add(
                    http.MultipartFile.fromBytes(
                      'attachment',
                      f.readAsBytesSync(),
                      filename: item.name,
                    ),
                  );
                } else {
                  request.files.add(
                    await http.MultipartFile.fromPath(
                      'attachment',
                      item.path,
                      filename: item.name,
                    ),
                  );
                }
              }
            }

            final http.StreamedResponse streamed;
            if (onProgress != null && request.files.isNotEmpty) {
              final totalBytes = request.contentLength;
              final baseStream = request.finalize();
              var sentBytes = 0;
              final trackedStream = baseStream.transform(
                StreamTransformer<List<int>, List<int>>.fromHandlers(
                  handleData: (chunk, sink) {
                    sentBytes += chunk.length;
                    if (totalBytes > 0) {
                      onProgress((sentBytes / totalBytes).clamp(0.0, 1.0));
                    }
                    sink.add(chunk);
                  },
                ),
              );
              final forwarded = _ProgressForwardingRequest(
                request.method,
                request.url,
                headers: request.headers,
                stream: trackedStream,
                contentLength: totalBytes,
              );
              streamed = await httpClient.send(forwarded).timeout(timeout);
            } else {
              streamed = await httpClient.send(request).timeout(timeout);
            }

            final responseBytes =
                await streamed.stream.toBytes().timeout(timeout);
            final responseBody =
                TicketService.decodeResponseBytes(responseBytes);
            if (streamed.statusCode >= 200 && streamed.statusCode < 300) {
              final localAttachments = mergedAttachments
                  .map(
                    (a) => BugTicketAttachment(
                      name: a.name,
                      localPath: a.path,
                      sizeBytes: a.sizeBytes,
                      isVideo: a.isVideo,
                    ),
                  )
                  .toList();
              final createdTicket = BugTicket.fromSubmitResponse(
                responseBody: responseBody,
                category: category,
                description: description,
                localAttachments: localAttachments,
              );
              return BugReportSubmitResult.ok(
                statusCode: streamed.statusCode,
                ticket: createdTicket,
              );
            }
            if ((streamed.statusCode == 404 || streamed.statusCode == 405) &&
                candidateUrl != candidateEndpoints.last) {
              routeNotFound = true;
              final detail =
                  TicketService.extractServerErrorDetail(responseBody);
              lastFailure = BugReportSubmitResult.failure(
                TicketService.describeHttpStatusError(
                  streamed.statusCode,
                  actionLabel: 'a hibajelentés beküldése',
                  serverDetail: detail,
                ),
                statusCode: streamed.statusCode,
              );
              break;
            }
            if (_isTransientGatewayStatus(streamed.statusCode) &&
                attempt < effectiveAttempts) {
              if (retryDelay > Duration.zero) {
                await Future<void>.delayed(retryDelay * attempt);
              }
              continue;
            }
            final detail = TicketService.extractServerErrorDetail(responseBody);
            return BugReportSubmitResult.failure(
              TicketService.describeHttpStatusError(
                streamed.statusCode,
                actionLabel: 'a hibajelentés beküldése',
                serverDetail: detail,
              ),
              statusCode: streamed.statusCode,
            );
          } on TimeoutException {
            if (attempt < effectiveAttempts) {
              if (retryDelay > Duration.zero) {
                await Future<void>.delayed(retryDelay * attempt);
              }
              continue;
            }
            return const BugReportSubmitResult.failure(
              'A beküldés időtúllépés miatt megszakadt. Ellenőrizd az internetkapcsolatot.',
            );
          } on SocketException {
            if (attempt < effectiveAttempts) {
              if (retryDelay > Duration.zero) {
                await Future<void>.delayed(retryDelay * attempt);
              }
              continue;
            }
            return const BugReportSubmitResult.failure(
              'Nincs internetkapcsolat vagy a hibajelentő szerver nem elérhető.',
            );
          } on http.ClientException {
            if (attempt < effectiveAttempts) {
              if (retryDelay > Duration.zero) {
                await Future<void>.delayed(retryDelay * attempt);
              }
              continue;
            }
            return const BugReportSubmitResult.failure(
              'Hálózati hiba a beküldés közben. Másold ki a részleteket, hogy ne vesszen el.',
            );
          } catch (e) {
            return BugReportSubmitResult.failure(
              'Váratlan hiba történt: $e',
            );
          }
        }
        if (!routeNotFound) break;
      }
      return lastFailure ??
          const BugReportSubmitResult.failure(
            'Hálózati hiba a beküldés közben. Másold ki a részleteket, hogy ne vesszen el.',
          );
    } finally {
      if (ownClient) {
        httpClient.close();
      }
    }
  }
}
