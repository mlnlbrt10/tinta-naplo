import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'token_storage_service.dart';

/// Lifecycle states for in-app bug report tickets synced with `ticket.tintanaplo.hu`.
enum BugTicketStatus {
  submitted,
  inProgress,
  done,
  deleted;

  String get apiValue => switch (this) {
        BugTicketStatus.submitted => 'submitted',
        BugTicketStatus.inProgress => 'in_progress',
        BugTicketStatus.done => 'done',
        BugTicketStatus.deleted => 'deleted',
      };

  String get label => switch (this) {
        BugTicketStatus.submitted => 'Beküldve',
        BugTicketStatus.inProgress => 'Folyamatban',
        BugTicketStatus.done => 'Kész',
        BugTicketStatus.deleted => 'Törölve',
      };

  IconData get icon => switch (this) {
        BugTicketStatus.submitted => Icons.schedule_send_rounded,
        BugTicketStatus.inProgress => Icons.engineering_rounded,
        BugTicketStatus.done => Icons.check_circle_rounded,
        BugTicketStatus.deleted => Icons.delete_outline_rounded,
      };

  Color badgeColor(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    return switch (this) {
      BugTicketStatus.submitted =>
        isDark ? const Color(0xFF6B9CF2) : const Color(0xFF2563EB),
      BugTicketStatus.inProgress =>
        isDark ? const Color(0xFFF59E0B) : const Color(0xFFD97706),
      BugTicketStatus.done =>
        isDark ? const Color(0xFF34A86B) : const Color(0xFF1F6E43),
      BugTicketStatus.deleted =>
        isDark ? const Color(0xFFD95353) : const Color(0xFFB91C1C),
    };
  }

  static String _normalizeToken(String raw) {
    return raw
        .trim()
        .toLowerCase()
        .replaceAll('á', 'a')
        .replaceAll('é', 'e')
        .replaceAll('í', 'i')
        .replaceAll('ó', 'o')
        .replaceAll('ö', 'o')
        .replaceAll('ő', 'o')
        .replaceAll('ú', 'u')
        .replaceAll('ü', 'u')
        .replaceAll('ű', 'u')
        .replaceAll('-', '_')
        .replaceAll(' ', '_');
  }

  static BugTicketStatus parse(String? raw) {
    if (raw == null || raw.trim().isEmpty) return BugTicketStatus.submitted;
    final norm = _normalizeToken(raw);
    switch (norm) {
      case 'open':
      case 'nyitott':
        return BugTicketStatus.submitted;
      case 'in_progress':
      case 'inprogress':
      case 'folyamatban':
      case 'working':
      case 'investigating':
      case 'processing':
      case 'assigned':
        return BugTicketStatus.inProgress;
      case 'done':
      case 'resolved':
      case 'megoldva':
      case 'kesz':
      case 'closed':
      case 'lezarva':
      case 'fixed':
      case 'completed':
        return BugTicketStatus.done;
      case 'deleted':
      case 'torolve':
      case 'removed':
      case 'cancelled':
      case 'canceled':
        return BugTicketStatus.deleted;
      case 'submitted':
      case 'bekuldve':
      case 'new':
      case 'pending':
      default:
        return BugTicketStatus.submitted;
    }
  }
}

/// Metadata for a media attachment linked to a [BugTicket].
class BugTicketAttachment {
  final String name;
  final String? url;
  final String? localPath;
  final int? sizeBytes;
  final bool isVideo;

  const BugTicketAttachment({
    required this.name,
    this.url,
    this.localPath,
    this.sizeBytes,
    this.isVideo = false,
  });

  String? get formattedSizeMb => sizeBytes == null
      ? null
      : '${(sizeBytes! / (1024 * 1024)).toStringAsFixed(2)} MB';

  Map<String, dynamic> toJson() => <String, dynamic>{
        'name': name,
        if (url != null) 'url': url,
        if (localPath != null) 'localPath': localPath,
        if (sizeBytes != null) 'sizeBytes': sizeBytes,
        'isVideo': isVideo,
      };

  static bool _looksLikeVideo(String text) {
    final lower = text.toLowerCase();
    return lower.endsWith('.mp4') ||
        lower.endsWith('.mov') ||
        lower.endsWith('.mkv') ||
        lower.endsWith('.webm') ||
        lower.endsWith('.avi') ||
        lower.contains('video/');
  }

  static String? _resolveAttachmentUrl(String? raw) {
    final trimmed = raw?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    if (trimmed.startsWith('/')) {
      return '${TicketService.baseUrl}$trimmed';
    }
    return null;
  }

  factory BugTicketAttachment.fromDynamic(dynamic raw) {
    if (raw is String) {
      final trimmed = raw.trim();
      final resolvedUrl = _resolveAttachmentUrl(trimmed);
      final fileName = trimmed.split('/').last.split('?').first;
      return BugTicketAttachment(
        name: fileName.isNotEmpty ? fileName : 'csatolmany',
        url: resolvedUrl,
        localPath: resolvedUrl == null ? trimmed : null,
        isVideo: _looksLikeVideo(trimmed),
      );
    }
    if (raw is Map) {
      final map = Map<String, dynamic>.from(raw);
      final rawUrl = (map['url'] ?? map['download_url'] ?? map['href'])?.toString().trim();
      final resolvedUrl = _resolveAttachmentUrl(rawUrl);
      final localPath = (map['localPath'] ?? map['local_path'] ?? map['path'])?.toString().trim();
      final rawName = (map['name'] ?? map['filename'] ?? map['file_name'])?.toString().trim();
      final fallbackName = (resolvedUrl ?? rawUrl ?? localPath ?? 'csatolmany').split('/').last.split('?').first;
      final name = (rawName != null && rawName.isNotEmpty)
          ? rawName
          : (fallbackName.isNotEmpty ? fallbackName : 'csatolmany');
      final mime = (map['mime_type'] ?? map['mimeType'] ?? map['content_type'])?.toString() ?? '';
      final rawSize = map['sizeBytes'] ?? map['size_bytes'] ?? map['size'];
      final sizeBytes = rawSize is int
          ? rawSize
          : (rawSize is num ? rawSize.toInt() : int.tryParse(rawSize?.toString() ?? ''));
      final isVideo = map['isVideo'] == true ||
          map['is_video'] == true ||
          _looksLikeVideo(mime) ||
          _looksLikeVideo(name) ||
          (resolvedUrl != null && _looksLikeVideo(resolvedUrl));
      return BugTicketAttachment(
        name: name,
        url: resolvedUrl,
        localPath: (localPath != null && localPath.isNotEmpty) ? localPath : null,
        sizeBytes: sizeBytes,
        isVideo: isVideo,
      );
    }
    return const BugTicketAttachment(name: 'csatolmany');
  }
}

/// Representation of a user-submitted bug report ticket synced with
/// `https://ticket.tintanaplo.hu`.
class BugTicket {
  final String id;
  final String title;
  final String category;
  final String description;
  final BugTicketStatus status;
  final String? rawStatus;
  final String? priority;
  final DateTime createdAt;
  final DateTime updatedAt;
  final List<BugTicketAttachment> attachments;
  final String? adminReply;
  final List<String> statusHistory;
  final bool syncedFromServer;

  const BugTicket({
    required this.id,
    required this.title,
    required this.category,
    required this.description,
    required this.status,
    this.rawStatus,
    this.priority,
    required this.createdAt,
    required this.updatedAt,
    this.attachments = const <BugTicketAttachment>[],
    this.adminReply,
    this.statusHistory = const <String>[],
    this.syncedFromServer = false,
  });

  bool get hasAttachments => attachments.isNotEmpty;
  bool get hasAdminReply => adminReply != null && adminReply!.trim().isNotEmpty;

  /// Human-readable Hungarian status label distinguishing live backend ticket
  /// states (`open` -> `Nyitott`, `in_progress` -> `Folyamatban`,
  /// `resolved` -> `Megoldva`, `closed` -> `Lezárva`) while staying compatible
  /// with cached [BugTicketStatus] values.
  String get displayStatusLabel {
    final norm = BugTicketStatus._normalizeToken(rawStatus ?? '');
    switch (norm) {
      case 'open':
      case 'nyitott':
        return 'Nyitott';
      case 'in_progress':
      case 'inprogress':
      case 'folyamatban':
      case 'working':
      case 'investigating':
      case 'processing':
      case 'assigned':
        return 'Folyamatban';
      case 'resolved':
      case 'megoldva':
      case 'fixed':
      case 'completed':
        return 'Megoldva';
      case 'closed':
      case 'lezarva':
        return 'Lezárva';
      default:
        return status.label;
    }
  }

  static String deriveTitle({
    String? explicitTitle,
    required String category,
    required String description,
  }) {
    final cleanTitle = explicitTitle?.trim() ?? '';
    if (cleanTitle.isNotEmpty) return cleanTitle;
    final firstLine = description
        .trim()
        .split('\n')
        .map((l) => l.trim())
        .firstWhere((l) => l.isNotEmpty, orElse: () => '');
    if (firstLine.isNotEmpty) {
      return firstLine.length > 68
          ? '${firstLine.substring(0, 65).trimRight()}...'
          : firstLine;
    }
    return category.trim().isNotEmpty ? category.trim() : 'Hibajelentés';
  }

  BugTicket copyWith({
    String? id,
    String? title,
    String? category,
    String? description,
    BugTicketStatus? status,
    String? rawStatus,
    String? priority,
    DateTime? createdAt,
    DateTime? updatedAt,
    List<BugTicketAttachment>? attachments,
    String? adminReply,
    bool clearAdminReply = false,
    List<String>? statusHistory,
    bool? syncedFromServer,
  }) {
    return BugTicket(
      id: id ?? this.id,
      title: title ?? this.title,
      category: category ?? this.category,
      description: description ?? this.description,
      status: status ?? this.status,
      rawStatus: rawStatus ?? this.rawStatus,
      priority: priority ?? this.priority,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      attachments: attachments ?? this.attachments,
      adminReply: clearAdminReply ? null : (adminReply ?? this.adminReply),
      statusHistory: statusHistory ?? this.statusHistory,
      syncedFromServer: syncedFromServer ?? this.syncedFromServer,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'title': title,
        'category': category,
        'description': description,
        'status': status.apiValue,
        if (rawStatus != null && rawStatus!.trim().isNotEmpty)
          'rawStatus': rawStatus!.trim(),
        if (priority != null && priority!.trim().isNotEmpty)
          'priority': priority!.trim(),
        'createdAt': createdAt.toUtc().toIso8601String(),
        'updatedAt': updatedAt.toUtc().toIso8601String(),
        'attachments': attachments.map((a) => a.toJson()).toList(),
        if (adminReply != null) 'adminReply': adminReply,
        if (statusHistory.isNotEmpty) 'statusHistory': statusHistory,
        'syncedFromServer': syncedFromServer,
      };

  static DateTime _parseDate(dynamic raw, DateTime fallback) {
    if (raw is int) {
      final ms = raw > 100000000000 ? raw : raw * 1000;
      return DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).toLocal();
    }
    if (raw is String && raw.trim().isNotEmpty) {
      final parsed = DateTime.tryParse(raw.trim());
      if (parsed != null) return parsed.toLocal();
    }
    return fallback;
  }

  factory BugTicket.fromJson(
    Map<String, dynamic> json, {
    bool syncedFromServer = true,
  }) {
    final now = DateTime.now();
    final rawId = (json['id'] ??
            json['_id'] ??
            json['ticket_id'] ??
            json['ticketId'] ??
            json['uid'] ??
            '')
        .toString()
        .trim();
    final category = (json['category'] ?? 'Hiba / Bug').toString().trim();
    final description = (json['description'] ?? json['message'] ?? json['body'] ?? '')
        .toString()
        .trim();
    final explicitTitle = (json['title'] ?? json['subject'] ?? json['summary'])?.toString();
    final rawStatusToken = (json['rawStatus'] ?? json['status'] ?? json['state'])
        ?.toString()
        .trim();
    final status = BugTicketStatus.parse(
      (json['status'] ?? json['state'])?.toString(),
    );
    final rawPriority = json['priority']?.toString().trim();
    final createdAt = _parseDate(
      json['createdAt'] ?? json['created_at'] ?? json['submitted_at'],
      now,
    );
    final updatedAt = _parseDate(
      json['updatedAt'] ?? json['updated_at'] ?? json['modified_at'],
      createdAt,
    );

    final rawAttachments = json['attachments'] ?? json['files'] ?? json['media'];
    final attachments = <BugTicketAttachment>[];
    if (rawAttachments is List) {
      for (final item in rawAttachments) {
        attachments.add(BugTicketAttachment.fromDynamic(item));
      }
    }

    final rawReply = (json['note'] ??
            json['adminReply'] ??
            json['admin_reply'] ??
            json['developer_reply'] ??
            json['developerReply'] ??
            json['reply'] ??
            json['response'])
        ?.toString()
        .trim();

    final rawHistory = json['statusHistory'] ?? json['status_history'] ?? json['history'];
    final statusHistory = <String>[];
    if (rawHistory is List) {
      for (final entry in rawHistory) {
        if (entry is String && entry.trim().isNotEmpty) {
          statusHistory.add(entry.trim());
        } else if (entry is Map) {
          final st = BugTicketStatus.parse(entry['status']?.toString()).label;
          final note = (entry['note'] ?? entry['message'] ?? '').toString().trim();
          statusHistory.add(note.isNotEmpty ? '$st - $note' : st);
        }
      }
    }

    return BugTicket(
      id: rawId.isNotEmpty
          ? rawId
          : 'local-${createdAt.microsecondsSinceEpoch}',
      title: deriveTitle(
        explicitTitle: explicitTitle,
        category: category,
        description: description,
      ),
      category: category.isNotEmpty ? category : 'Hiba / Bug',
      description: description,
      status: status,
      rawStatus: (rawStatusToken != null && rawStatusToken.isNotEmpty)
          ? rawStatusToken
          : null,
      priority: (rawPriority != null && rawPriority.isNotEmpty)
          ? rawPriority
          : null,
      createdAt: createdAt,
      updatedAt: updatedAt,
      attachments: attachments,
      adminReply: (rawReply != null && rawReply.isNotEmpty) ? rawReply : null,
      statusHistory: statusHistory,
      syncedFromServer: json['syncedFromServer'] == true || syncedFromServer,
    );
  }

  /// Parses a single ticket from a `POST /api/tickets` response body, falling
  /// back cleanly to local submission fields when the backend responds with
  /// minimal JSON or an empty 200/201 body.
  static BugTicket fromSubmitResponse({
    required String responseBody,
    required String category,
    required String description,
    List<BugTicketAttachment> localAttachments = const <BugTicketAttachment>[],
    DateTime? submittedAt,
  }) {
    final now = submittedAt ?? DateTime.now();
    try {
      final trimmed = responseBody.trim();
      if (trimmed.isNotEmpty) {
        final decoded = jsonDecode(trimmed);
        Map<String, dynamic>? ticketMap;
        if (decoded is Map) {
          final map = Map<String, dynamic>.from(decoded);
          if (map['ticket'] is Map) {
            ticketMap = Map<String, dynamic>.from(map['ticket'] as Map);
          } else if (map['data'] is Map) {
            ticketMap = Map<String, dynamic>.from(map['data'] as Map);
          } else if (map.containsKey('id') ||
              map.containsKey('ticket_id') ||
              map.containsKey('ticketId') ||
              map.containsKey('status')) {
            ticketMap = map;
          }
        }
        if (ticketMap != null) {
          final parsed = BugTicket.fromJson(
            <String, dynamic>{
              'category': category,
              'description': description,
              if (!ticketMap.containsKey('status') &&
                  !ticketMap.containsKey('state') &&
                  ticketMap['ok'] == true)
                'status': 'open',
              ...ticketMap,
            },
            syncedFromServer: true,
          );
          final mergedAttachments = parsed.attachments.isNotEmpty
              ? _mergeLocalPaths(parsed.attachments, localAttachments)
              : localAttachments;
          return parsed.copyWith(
            category: parsed.category.isNotEmpty ? parsed.category : category,
            description:
                parsed.description.isNotEmpty ? parsed.description : description,
            attachments: mergedAttachments,
          );
        }
      }
    } catch (_) {}

    return BugTicket(
      id: 'local-${now.microsecondsSinceEpoch}',
      title: deriveTitle(category: category, description: description),
      category: category,
      description: description.trim(),
      status: BugTicketStatus.submitted,
      createdAt: now,
      updatedAt: now,
      attachments: localAttachments,
      syncedFromServer: false,
    );
  }

  static List<BugTicketAttachment> _mergeLocalPaths(
    List<BugTicketAttachment> serverAttachments,
    List<BugTicketAttachment> localAttachments,
  ) {
    if (localAttachments.isEmpty) return serverAttachments;
    final byName = <String, BugTicketAttachment>{
      for (final item in localAttachments) item.name.toLowerCase(): item,
    };
    return serverAttachments.map((att) {
      final local = byName[att.name.toLowerCase()];
      if (local == null) return att;
      return BugTicketAttachment(
        name: att.name,
        url: att.url,
        localPath: att.localPath ?? local.localPath,
        sizeBytes: att.sizeBytes ?? local.sizeBytes,
        isVideo: att.isVideo || local.isVideo,
      );
    }).toList();
  }
}

/// Outcome of syncing the user's tickets with `https://ticket.tintanaplo.hu`.
class TicketSyncResult {
  final List<BugTicket> tickets;
  final bool fromServer;
  final bool endpointUnsupported;
  final bool serverOnline;
  final String? errorMessage;

  const TicketSyncResult({
    required this.tickets,
    required this.fromServer,
    this.endpointUnsupported = false,
    this.serverOnline = false,
    this.errorMessage,
  });
}

/// Outcome of deleting a user-owned ticket.
class TicketDeleteResult {
  final bool success;
  final bool syncedWithServer;
  final String? errorMessage;

  const TicketDeleteResult({
    required this.success,
    required this.syncedWithServer,
    this.errorMessage,
  });
}

/// Client service synchronizing in-app bug report tickets with
/// `https://ticket.tintanaplo.hu`.
class TicketService {
  static const String baseUrl = 'https://ticket.tintanaplo.hu';
  static const String ticketsEndpoint = '$baseUrl/api/tickets';
  static const String statusEndpoint = '$baseUrl/api/tickets/status';

  /// Ordered fallback routes attempted if the primary `/api/tickets` route
  /// returns HTTP 404/405.
  static const List<String> listEndpointCandidates = <String>[
    '$baseUrl/api/tickets',
    '$baseUrl/api/tickets/',
    '$baseUrl/api/tickets/mine',
    '$baseUrl/tickets',
  ];

  static Map<String, String> buildRequestHeaders(String reporterToken) =>
      <String, String>{
        'Accept': 'application/json',
        'User-Agent': 'TintaNaplo-App',
        'X-Client': 'Tinta-Naplo',
        if (reporterToken.trim().isNotEmpty)
          'X-Reporter-Token': reporterToken.trim(),
      };

  final TokenStorageService _storage;
  final http.Client? _injectedClient;

  const TicketService({
    TokenStorageService? storage,
    http.Client? client,
  })  : _storage = storage ?? const TokenStorageService(),
        _injectedClient = client;

  /// Decodes HTTP response bytes cleanly as UTF-8 with Latin-1 fallback so
  /// accented Hungarian characters never produce mojibake or throw.
  static String decodeResponseBytes(List<int> bytes) {
    try {
      return utf8.decode(bytes);
    } on FormatException {
      return latin1.decode(bytes);
    }
  }

  /// Extracts a human-readable error message from a JSON server payload when
  /// available, ignoring HTML error pages.
  static String? extractServerErrorDetail(String body) {
    final trimmed = body.trim();
    if (trimmed.isEmpty ||
        trimmed.startsWith('<!DOCTYPE') ||
        trimmed.startsWith('<html')) {
      return null;
    }
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map) {
        final raw = decoded['message'] ?? decoded['error'] ?? decoded['detail'];
        if (raw is String && raw.trim().isNotEmpty) {
          return raw.trim();
        }
      }
    } catch (_) {}
    return null;
  }

  /// Formats a clear, user-friendly Hungarian diagnostic for unexpected HTTP
  /// status codes instead of exposing raw `HTTP 404` exceptions.
  static String describeHttpStatusError(
    int statusCode, {
    required String actionLabel,
    String? serverDetail,
  }) {
    final detailSuffix =
        (serverDetail != null && serverDetail.isNotEmpty) ? ' ($serverDetail)' : '';
    switch (statusCode) {
      case 400:
        return 'Hibás kérés $actionLabel közben$detailSuffix.';
      case 401:
      case 403:
        return 'Nincs jogosultság $actionLabel művelethez$detailSuffix.';
      case 404:
      case 405:
        return 'A hibajegy-szinkronizációs végpont jelenleg nem elérhető a szerveren.';
      case 413:
        return 'A csatolt fájlok túl nagyok a szerver számára.';
      case 429:
        return 'Túl sok kérés rövid idő alatt, próbáld újra kicsit később.';
      default:
        if (statusCode >= 500) {
          return 'A hibajelentő szerver átmenetileg nem elérhető ($statusCode). Próbáld meg később.';
        }
        return 'Váratlan szerverválasz $actionLabel közben ($statusCode)$detailSuffix.';
    }
  }

  /// Returns or creates the anonymous device reporter token persisted in
  /// `SharedPreferences`.
  Future<String> getReporterToken() => _storage.getOrCreateReporterToken();

  /// Loads cached local tickets sorted newest-first.
  Future<List<BugTicket>> loadCachedTickets() async {
    final raw = await _storage.loadCachedTicketsJson();
    if (raw == null || raw.trim().isEmpty) return const <BugTicket>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const <BugTicket>[];
      final list = <BugTicket>[];
      for (final item in decoded) {
        if (item is Map) {
          list.add(
            BugTicket.fromJson(
              Map<String, dynamic>.from(item),
              syncedFromServer: item['syncedFromServer'] == true,
            ),
          );
        }
      }
      list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return list;
    } catch (_) {
      return const <BugTicket>[];
    }
  }

  Future<void> _persistTickets(List<BugTicket> tickets) async {
    final sorted = List<BugTicket>.from(tickets)
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    await _storage.saveCachedTicketsJson(
      jsonEncode(sorted.map((t) => t.toJson()).toList()),
    );
    await _storage.saveSubmittedTicketIds(
      sorted.map((t) => t.id).toList(),
    );
  }

  /// Immediately stores or updates a newly submitted ticket in local cache.
  Future<List<BugTicket>> saveLocalTicket(BugTicket ticket) async {
    final existing = await loadCachedTickets();
    final updated = <BugTicket>[
      ticket,
      ...existing.where((t) => t.id != ticket.id),
    ];
    await _persistTickets(updated);
    return updated;
  }

  /// Queries `GET /api/tickets/status?ids=<comma_separated_ids>` first for
  /// stored ticket IDs (8s timeout), updating `status`, `priority`, and `note`,
  /// with fallback to collection/per-ID endpoints and graceful offline caching.
  Future<TicketSyncResult> fetchMyTickets({
    Duration timeout = const Duration(seconds: 8),
  }) async {
    final reporterToken = await getReporterToken();
    final cached = await loadCachedTickets();
    final storedIds = await _storage.loadSubmittedTicketIds();
    final remoteIds = <String>{
      ...storedIds,
      ...cached.map((t) => t.id),
    }.where((id) => id.isNotEmpty && !id.startsWith('local-')).toList();

    final queryParams = <String, String>{
      'reporter_token': reporterToken,
      if (remoteIds.isNotEmpty) 'ids': remoteIds.join(','),
    };

    final headers = buildRequestHeaders(reporterToken);

    final ownClient = _injectedClient == null;
    final client = _injectedClient ?? http.Client();
    try {
      // 1. Primary live status sync via GET /api/tickets/status?ids=...
      if (remoteIds.isNotEmpty) {
        final statusUri = Uri.parse(statusEndpoint).replace(
          queryParameters: <String, String>{'ids': remoteIds.join(',')},
        );
        final statusResp = await _getWithSafeRedirects(
          client: client,
          uri: statusUri,
          headers: headers,
          timeout: timeout,
        );
        if (statusResp.statusCode >= 200 && statusResp.statusCode < 300) {
          final decodedBody = decodeResponseBytes(statusResp.bodyBytes);
          if (!_looksLikeHtml(decodedBody)) {
            final statusMerged = _mergeStatusEndpointResponse(
              decodedBody,
              cached,
              remoteIds,
            );
            if (statusMerged != null) {
              await _persistTickets(statusMerged);
              return TicketSyncResult(
                tickets: statusMerged,
                fromServer: true,
                serverOnline: true,
              );
            }
          }
        }
      }

      http.Response? lastResponse;
      var allNotFoundOrNotAllowed = true;

      for (final endpoint in listEndpointCandidates) {
        final uri = Uri.parse(endpoint).replace(queryParameters: queryParams);
        final response = await _getWithSafeRedirects(
          client: client,
          uri: uri,
          headers: headers,
          timeout: timeout,
        );
        lastResponse = response;

        if (response.statusCode >= 200 && response.statusCode < 300) {
          final decodedBody = decodeResponseBytes(response.bodyBytes);
          if (_looksLikeHtml(decodedBody)) {
            // Proxies or admin dashboards redirect unknown GET routes to HTML /login.
            continue;
          }
          final serverTickets = _parseTicketList(decodedBody);
          final merged = _mergeServerAndLocal(serverTickets, cached);
          await _persistTickets(merged);
          return TicketSyncResult(
            tickets: merged,
            fromServer: true,
            serverOnline: true,
          );
        }

        if (response.statusCode == 404 ||
            response.statusCode == 405 ||
            response.statusCode == 302) {
          // Try next resilient candidate route before concluding listing is unavailable.
          continue;
        }

        allNotFoundOrNotAllowed = false;
        break;
      }

      // Per-ticket lookup fallback when public list routes return 404/405/HTML:
      // attempt `GET /api/tickets/:id?reporter_token=...` for synced IDs.
      if (allNotFoundOrNotAllowed && remoteIds.isNotEmpty) {
        final fetchedById = <BugTicket>[];
        var anyPerTicketSuccess = false;
        for (final id in remoteIds.take(12)) {
          final itemUri = Uri.parse(
            '$ticketsEndpoint/${Uri.encodeComponent(id)}',
          ).replace(
            queryParameters: <String, String>{'reporter_token': reporterToken},
          );
          final itemResp = await _getWithSafeRedirects(
            client: client,
            uri: itemUri,
            headers: headers,
            timeout: timeout,
          );
          if (itemResp.statusCode >= 200 && itemResp.statusCode < 300) {
            final itemBody = decodeResponseBytes(itemResp.bodyBytes);
            if (!_looksLikeHtml(itemBody)) {
              final parsed = _parseSingleTicket(itemBody);
              if (parsed != null) {
                anyPerTicketSuccess = true;
                fetchedById.add(parsed);
              }
            }
          }
        }
        if (anyPerTicketSuccess) {
          final merged = _mergeServerAndLocal(fetchedById, cached);
          await _persistTickets(merged);
          return TicketSyncResult(
            tickets: merged,
            fromServer: true,
            serverOnline: true,
          );
        }
      }

      if (allNotFoundOrNotAllowed) {
        final healthOk = await _checkHealth(
          client: client,
          headers: headers,
          timeout: const Duration(seconds: 4),
        );
        // Server accepts POST /api/tickets & PATCH/DELETE /api/tickets/:id while
        // public GET ticket listing/lookup routes are not exposed yet; preserve
        // cached submitted tickets cleanly without raw HTTP 404 errors.
        return TicketSyncResult(
          tickets: cached,
          fromServer: false,
          endpointUnsupported: true,
          serverOnline: healthOk,
          errorMessage: cached.isEmpty
              ? null
              : 'A helyben mentett beküldött hibajegyeid láthatók (az élő állapot-szinkronizálás jelenleg nem elérhető a szerveren).',
        );
      }

      final code = lastResponse?.statusCode ?? 500;
      final detail =
          lastResponse != null ? extractServerErrorDetail(lastResponse.body) : null;
      return TicketSyncResult(
        tickets: cached,
        fromServer: false,
        errorMessage: describeHttpStatusError(
          code,
          actionLabel: 'a hibajegyek frissítése',
          serverDetail: detail,
        ),
      );
    } on TimeoutException {
      return TicketSyncResult(
        tickets: cached,
        fromServer: false,
        errorMessage: 'Időtúllépés, a gyorsítótárazott hibajegyek láthatók.',
      );
    } on SocketException {
      return TicketSyncResult(
        tickets: cached,
        fromServer: false,
        errorMessage: 'Offline mód, a mentett hibajegyek láthatók.',
      );
    } on http.ClientException {
      return TicketSyncResult(
        tickets: cached,
        fromServer: false,
        errorMessage: 'Hálózati hiba, a mentett hibajegyek láthatók.',
      );
    } catch (_) {
      return TicketSyncResult(
        tickets: cached,
        fromServer: false,
        errorMessage: 'Nem sikerült szinkronizálni a hibajegyeket, a mentett hibajegyek láthatók.',
      );
    } finally {
      if (ownClient) {
        client.close();
      }
    }
  }

  /// Calls `DELETE /api/tickets/{id}` with `reporterToken` authorization and
  /// removes the ticket from local storage immediately.
  Future<TicketDeleteResult> deleteTicket(
    String ticketId, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final cleanId = ticketId.trim();
    if (cleanId.isEmpty) {
      return const TicketDeleteResult(
        success: false,
        syncedWithServer: false,
        errorMessage: 'Érvénytelen hibajegy azonosító.',
      );
    }

    final reporterToken = await getReporterToken();

    // Local-only placeholder tickets only need local removal.
    if (cleanId.startsWith('local-')) {
      await _removeLocally(cleanId);
      return const TicketDeleteResult(
        success: true,
        syncedWithServer: false,
      );
    }

    final uri = Uri.parse(
      '$ticketsEndpoint/${Uri.encodeComponent(cleanId)}',
    ).replace(
      queryParameters: <String, String>{'reporter_token': reporterToken},
    );

    final headers = buildRequestHeaders(reporterToken);
    final ownClient = _injectedClient == null;
    final client = _injectedClient ?? http.Client();
    try {
      var response = await client
          .delete(uri, headers: headers)
          .timeout(timeout);

      if (response.statusCode == 405 || response.statusCode == 308) {
        final trailingUri = Uri.parse(
          '$ticketsEndpoint/${Uri.encodeComponent(cleanId)}/',
        ).replace(
          queryParameters: <String, String>{'reporter_token': reporterToken},
        );
        response = await client
            .delete(trailingUri, headers: headers)
            .timeout(timeout);
      }

      final serverAccepted = (response.statusCode >= 200 &&
              response.statusCode < 300) ||
          response.statusCode == 404 ||
          response.statusCode == 410;

      if (serverAccepted) {
        await _removeLocally(cleanId);
        return const TicketDeleteResult(
          success: true,
          syncedWithServer: true,
        );
      }

      final detail = extractServerErrorDetail(response.body);
      return TicketDeleteResult(
        success: false,
        syncedWithServer: false,
        errorMessage: describeHttpStatusError(
          response.statusCode,
          actionLabel: 'a hibajegy törlése',
          serverDetail: detail,
        ),
      );
    } on TimeoutException {
      await _removeLocally(cleanId);
      return const TicketDeleteResult(
        success: true,
        syncedWithServer: false,
        errorMessage: 'Helyileg törölve (a szerver időtúllépés miatt nem válaszolt).',
      );
    } on SocketException {
      await _removeLocally(cleanId);
      return const TicketDeleteResult(
        success: true,
        syncedWithServer: false,
        errorMessage: 'Helyileg törölve (offline állapot).',
      );
    } on http.ClientException {
      await _removeLocally(cleanId);
      return const TicketDeleteResult(
        success: true,
        syncedWithServer: false,
        errorMessage: 'Helyileg törölve (hálózati hiba).',
      );
    } catch (e) {
      return TicketDeleteResult(
        success: false,
        syncedWithServer: false,
        errorMessage: 'Nem sikerült törölni a hibajegyet: $e',
      );
    } finally {
      if (ownClient) {
        client.close();
      }
    }
  }

  Future<void> _removeLocally(String ticketId) async {
    final cached = await loadCachedTickets();
    final remaining = cached.where((t) => t.id != ticketId).toList();
    await _persistTickets(remaining);
  }

  static bool _looksLikeHtml(String body) {
    final lower = body.trimLeft().toLowerCase();
    return lower.startsWith('<!doctype') || lower.startsWith('<html');
  }

  /// Sends a GET request while following same-origin non-`/login` redirects
  /// manually so `X-Reporter-Token` and `Accept` headers are preserved, and
  /// `/login` HTML redirects are treated safely as unsupported routes (404).
  Future<http.Response> _getWithSafeRedirects({
    required http.Client client,
    required Uri uri,
    required Map<String, String> headers,
    required Duration timeout,
    int maxRedirects = 2,
  }) async {
    var currentUri = uri;
    late http.Response response;
    for (int hop = 0; hop <= maxRedirects; hop++) {
      response = await client.get(currentUri, headers: headers).timeout(timeout);
      if (response.statusCode >= 300 && response.statusCode < 400) {
        final location = response.headers['location'] ?? '';
        if (location.isEmpty) break;
        final nextUri = currentUri.resolve(location);
        if (nextUri.path.contains('/login') || nextUri.host != currentUri.host) {
          return http.Response('Redirected to login', 404);
        }
        currentUri = nextUri;
        continue;
      }
      break;
    }
    return response;
  }

  Future<bool> _checkHealth({
    required http.Client client,
    required Map<String, String> headers,
    required Duration timeout,
  }) async {
    try {
      final healthResp = await client
          .get(Uri.parse('$baseUrl/health'), headers: headers)
          .timeout(timeout);
      if (healthResp.statusCode >= 200 && healthResp.statusCode < 300) {
        final decoded = jsonDecode(decodeResponseBytes(healthResp.bodyBytes));
        return decoded is Map && decoded['ok'] == true;
      }
    } catch (_) {}
    return false;
  }

  BugTicket? _parseSingleTicket(String body) {
    final trimmed = body.trim();
    if (trimmed.isEmpty) return null;
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map) {
        final map = Map<String, dynamic>.from(decoded);
        final inner = map['ticket'] ?? map['data'];
        final target =
            inner is Map ? Map<String, dynamic>.from(inner) : map;
        if (target.containsKey('id') ||
            target.containsKey('_id') ||
            target.containsKey('ticket_id') ||
            target.containsKey('ticketId') ||
            target.containsKey('status')) {
          return BugTicket.fromJson(target, syncedFromServer: true);
        }
      }
    } catch (_) {}
    return null;
  }

  List<BugTicket> _parseTicketList(String body) {
    final trimmed = body.trim();
    if (trimmed.isEmpty) return const <BugTicket>[];
    final decoded = jsonDecode(trimmed);
    final List<dynamic> rawItems;
    if (decoded is List) {
      rawItems = decoded;
    } else if (decoded is Map) {
      final listCandidate =
          decoded['tickets'] ?? decoded['data'] ?? decoded['items'];
      rawItems = listCandidate is List ? listCandidate : const <dynamic>[];
    } else {
      rawItems = const <dynamic>[];
    }

    final parsed = <BugTicket>[];
    for (final item in rawItems) {
      if (item is Map) {
        parsed.add(
          BugTicket.fromJson(
            Map<String, dynamic>.from(item),
            syncedFromServer: true,
          ),
        );
      }
    }
    return parsed;
  }

  List<BugTicket> _mergeServerAndLocal(
    List<BugTicket> serverTickets,
    List<BugTicket> localTickets,
  ) {
    final localById = <String, BugTicket>{
      for (final t in localTickets) t.id: t,
    };
    final seenIds = <String>{};
    final merged = <BugTicket>[];

    for (final server in serverTickets) {
      seenIds.add(server.id);
      final local = localById[server.id];
      if (local != null && local.attachments.isNotEmpty) {
        final mergedAtts = server.attachments.isNotEmpty
            ? BugTicket._mergeLocalPaths(server.attachments, local.attachments)
            : local.attachments;
        merged.add(server.copyWith(attachments: mergedAtts));
      } else {
        merged.add(server);
      }
    }

    // Preserve local-only tickets not yet indexed on server.
    for (final local in localTickets) {
      if (!seenIds.contains(local.id) && local.id.startsWith('local-')) {
        merged.add(local);
      }
    }

    merged.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return merged;
  }

  /// Parses `GET /api/tickets/status?ids=...` (`{ "tickets": { "<id>": { status, priority, note } } }`)
  /// and overlays live server status & developer notes onto cached local tickets.
  List<BugTicket>? _mergeStatusEndpointResponse(
    String body,
    List<BugTicket> localTickets,
    List<String> requestedIds,
  ) {
    final trimmed = body.trim();
    if (trimmed.isEmpty) return null;
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is! Map) return null;
      final ticketsPayload = decoded['tickets'];
      if (ticketsPayload is! Map) return null;

      final localById = <String, BugTicket>{
        for (final t in localTickets) t.id: t,
      };
      final seen = <String>{};
      final merged = <BugTicket>[];

      for (final local in localTickets) {
        seen.add(local.id);
        final rawEntry = ticketsPayload[local.id];
        if (rawEntry is Map) {
          final entry = Map<String, dynamic>.from(rawEntry);
          final rawStatus = (entry['status'] ?? entry['state'])?.toString().trim();
          final parsedStatus = rawStatus != null && rawStatus.isNotEmpty
              ? BugTicketStatus.parse(rawStatus)
              : local.status;
          final rawPriority = entry['priority']?.toString().trim();
          final rawNote = (entry['note'] ??
                  entry['adminReply'] ??
                  entry['admin_reply'] ??
                  entry['developer_reply'])
              ?.toString()
              .trim();
          final updatedAt = entry.containsKey('updatedAt') ||
                  entry.containsKey('updated_at')
              ? BugTicket._parseDate(
                  entry['updatedAt'] ?? entry['updated_at'],
                  DateTime.now(),
                )
              : (parsedStatus != local.status ||
                      (rawNote != null && rawNote != local.adminReply)
                  ? DateTime.now()
                  : local.updatedAt);

          merged.add(
            local.copyWith(
              status: parsedStatus,
              rawStatus:
                  rawStatus != null && rawStatus.isNotEmpty ? rawStatus : null,
              priority: rawPriority != null && rawPriority.isNotEmpty
                  ? rawPriority
                  : null,
              adminReply: rawNote != null && rawNote.isNotEmpty
                  ? rawNote
                  : local.adminReply,
              updatedAt: updatedAt,
              syncedFromServer: true,
            ),
          );
        } else {
          merged.add(local);
        }
      }

      for (final id in requestedIds) {
        if (seen.contains(id) || localById.containsKey(id)) continue;
        final rawEntry = ticketsPayload[id];
        if (rawEntry is Map) {
          final entry = Map<String, dynamic>.from(rawEntry);
          merged.add(
            BugTicket.fromJson(
              <String, dynamic>{'id': id, ...entry},
              syncedFromServer: true,
            ),
          );
        }
      }

      merged.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return merged;
    } catch (_) {
      return null;
    }
  }
}
