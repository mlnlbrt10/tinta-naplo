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
      case 'kesz':
      case 'closed':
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
      case 'open':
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

  factory BugTicketAttachment.fromDynamic(dynamic raw) {
    if (raw is String) {
      final trimmed = raw.trim();
      final isUrl = trimmed.startsWith('http://') ||
          trimmed.startsWith('https://');
      final fileName = trimmed.split('/').last.split('?').first;
      return BugTicketAttachment(
        name: fileName.isNotEmpty ? fileName : 'csatolmany',
        url: isUrl ? trimmed : null,
        localPath: isUrl ? null : trimmed,
        isVideo: _looksLikeVideo(trimmed),
      );
    }
    if (raw is Map) {
      final map = Map<String, dynamic>.from(raw);
      final url = (map['url'] ?? map['download_url'] ?? map['href'])?.toString().trim();
      final localPath = (map['localPath'] ?? map['local_path'] ?? map['path'])?.toString().trim();
      final rawName = (map['name'] ?? map['filename'] ?? map['file_name'])?.toString().trim();
      final fallbackName = (url ?? localPath ?? 'csatolmany').split('/').last.split('?').first;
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
          (url != null && _looksLikeVideo(url));
      return BugTicketAttachment(
        name: name,
        url: (url != null && url.isNotEmpty) ? url : null,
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
    required this.createdAt,
    required this.updatedAt,
    this.attachments = const <BugTicketAttachment>[],
    this.adminReply,
    this.statusHistory = const <String>[],
    this.syncedFromServer = false,
  });

  bool get hasAttachments => attachments.isNotEmpty;
  bool get hasAdminReply => adminReply != null && adminReply!.trim().isNotEmpty;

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
    final status = BugTicketStatus.parse(
      (json['status'] ?? json['state'])?.toString(),
    );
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

    final rawReply = (json['adminReply'] ??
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
          statusHistory.add(note.isNotEmpty ? '$st — $note' : st);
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
  final String? errorMessage;

  const TicketSyncResult({
    required this.tickets,
    required this.fromServer,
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

  final TokenStorageService _storage;
  final http.Client? _injectedClient;

  const TicketService({
    TokenStorageService? storage,
    http.Client? client,
  })  : _storage = storage ?? const TokenStorageService(),
        _injectedClient = client;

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

  /// Queries `GET /api/tickets` filtered by `reporter_token` (and stored `ids`
  /// when available), merging live statuses with the local cache and falling
  /// back gracefully to cached tickets when offline.
  Future<TicketSyncResult> fetchMyTickets({
    Duration timeout = const Duration(seconds: 15),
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
    final uri = Uri.parse(ticketsEndpoint).replace(queryParameters: queryParams);

    final ownClient = _injectedClient == null;
    final client = _injectedClient ?? http.Client();
    try {
      final response = await client.get(
        uri,
        headers: <String, String>{
          'Accept': 'application/json',
          'X-Client': 'Tinta-Naplo',
          'X-Reporter-Token': reporterToken,
        },
      ).timeout(timeout);

      if (response.statusCode < 200 || response.statusCode >= 300) {
        return TicketSyncResult(
          tickets: cached,
          fromServer: false,
          errorMessage:
              'Nem sikerült frissíteni a hibajegyeket (HTTP ${response.statusCode}).',
        );
      }

      final serverTickets = _parseTicketList(response.body);
      final merged = _mergeServerAndLocal(serverTickets, cached);
      await _persistTickets(merged);
      return TicketSyncResult(tickets: merged, fromServer: true);
    } on TimeoutException {
      return TicketSyncResult(
        tickets: cached,
        fromServer: false,
        errorMessage: 'Időtúllépés — a gyorsítótárazott hibajegyek láthatók.',
      );
    } on SocketException {
      return TicketSyncResult(
        tickets: cached,
        fromServer: false,
        errorMessage: 'Offline mód — a mentett hibajegyek láthatók.',
      );
    } on http.ClientException {
      return TicketSyncResult(
        tickets: cached,
        fromServer: false,
        errorMessage: 'Hálózati hiba — a mentett hibajegyek láthatók.',
      );
    } catch (_) {
      return TicketSyncResult(
        tickets: cached,
        fromServer: false,
        errorMessage: 'Nem sikerült szinkronizálni a hibajegyeket.',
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

    final ownClient = _injectedClient == null;
    final client = _injectedClient ?? http.Client();
    try {
      final response = await client.delete(
        uri,
        headers: <String, String>{
          'Accept': 'application/json',
          'X-Client': 'Tinta-Naplo',
          'X-Reporter-Token': reporterToken,
        },
      ).timeout(timeout);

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

      return TicketDeleteResult(
        success: false,
        syncedWithServer: false,
        errorMessage:
            'A szerver elutasította a törlést (HTTP ${response.statusCode}).',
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
}
