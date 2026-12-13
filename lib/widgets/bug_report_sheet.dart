import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:kreta_api/kreta_api.dart';

import '../services/bug_report_service.dart';
import '../services/github_updater_service.dart';
import '../services/ticket_service.dart';
import '../services/token_storage_service.dart';
import '../theme/oled_theme.dart';
import '../utils/uwu_helper.dart';
import 'frosted_inspection_modal.dart';
import 'glass_card.dart';
import 'real_liquid_glass.dart';
import 'tinta_liquid_glass.dart';
import 'tinta_toast.dart';

/// Opens the privacy-masked in-app bug report & ticket tracker bottom sheet.
Future<void> showBugReportSheet(
  BuildContext context, {
  Student? student,
  required UserProfilePrefs prefs,
  http.Client? httpClient,
  TicketService? ticketService,
  int initialTab = 0,
  Future<XFile?> Function()? pickImageOverride,
  Future<List<XFile>> Function()? pickMultiImageOverride,
  Future<XFile?> Function()? pickVideoOverride,
  Future<String> Function()? appVersionLoader,
}) {
  HapticFeedback.lightImpact();
  return showFloatingGlassSheet<void>(
    context: context,
    prefs: prefs,
    barrierColor: resolveSoftBlurBarrierColor(
      context,
      prefs: prefs,
      solidDarkAlpha: 0.62,
      solidLightAlpha: 0.42,
    ),
    builder: (sheetContext) => _BugReportModalSheet(
      student: student,
      prefs: prefs,
      httpClient: httpClient,
      ticketService: ticketService,
      initialTab: initialTab,
      pickImageOverride: pickImageOverride,
      pickMultiImageOverride: pickMultiImageOverride,
      pickVideoOverride: pickVideoOverride,
      appVersionLoader: appVersionLoader,
    ),
  );
}

class _BugReportModalSheet extends StatefulWidget {
  final Student? student;
  final UserProfilePrefs prefs;
  final http.Client? httpClient;
  final TicketService? ticketService;
  final int initialTab;
  final Future<XFile?> Function()? pickImageOverride;
  final Future<List<XFile>> Function()? pickMultiImageOverride;
  final Future<XFile?> Function()? pickVideoOverride;
  final Future<String> Function()? appVersionLoader;

  const _BugReportModalSheet({
    required this.student,
    required this.prefs,
    this.httpClient,
    this.ticketService,
    this.initialTab = 0,
    this.pickImageOverride,
    this.pickMultiImageOverride,
    this.pickVideoOverride,
    this.appVersionLoader,
  });

  @override
  State<_BugReportModalSheet> createState() => _BugReportModalSheetState();
}

class _BugReportModalSheetState extends State<_BugReportModalSheet> {
  final TextEditingController _descriptionController = TextEditingController();
  final ImagePicker _picker = ImagePicker();
  late final TicketService _ticketService;

  int _activeTab = 0;
  String _selectedCategory = BugReportService.categories.first;
  String _appVersion = GitHubUpdaterService.fallbackAppVersion;
  final List<BugAttachment> _attachments = <BugAttachment>[];
  String? _attachmentError;
  String? _validationError;
  String? _submitError;
  bool _isSubmitting = false;
  double? _uploadProgress;

  List<BugTicket> _tickets = const <BugTicket>[];
  bool _ticketsLoading = false;
  bool _ticketsSyncedOnce = false;
  String? _ticketsSyncNote;

  int get _totalAttachmentsBytes =>
      _attachments.fold<int>(0, (sum, item) => sum + item.sizeBytes);

  @override
  void initState() {
    super.initState();
    _activeTab = widget.initialTab.clamp(0, 1);
    _ticketService = widget.ticketService ??
        TicketService(client: widget.httpClient);
    _loadAppVersion();
    _loadCachedTickets();
    if (_activeTab == 1) {
      unawaited(_syncTicketsFromServer());
    }
  }

  Future<void> _loadAppVersion() async {
    try {
      final loaded = widget.appVersionLoader != null
          ? await widget.appVersionLoader!()
          : (await GitHubUpdaterService.getAppVersionInfo()).$1;
      if (mounted && loaded.trim().isNotEmpty) {
        setState(
          () => _appVersion =
              GitHubUpdaterService.formatDisplayVersion(loaded.trim()),
        );
      }
    } catch (_) {}
  }

  Future<void> _loadCachedTickets() async {
    try {
      final cached = await _ticketService.loadCachedTickets();
      if (!mounted) return;
      setState(() => _tickets = cached);
    } catch (_) {}
  }

  Future<void> _syncTicketsFromServer() async {
    if (_ticketsLoading) return;
    if (mounted) {
      setState(() {
        _ticketsLoading = true;
        _ticketsSyncNote = null;
      });
    }
    try {
      final result = await _ticketService.fetchMyTickets();
      if (!mounted) return;
      setState(() {
        _tickets = result.tickets;
        _ticketsSyncedOnce = true;
        _ticketsLoading = false;
        _ticketsSyncNote = result.fromServer ? null : result.errorMessage;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _ticketsLoading = false;
        _ticketsSyncNote = 'Offline mód, a mentett hibajegyek láthatók.';
      });
    }
  }

  void _switchTab(int index) {
    if (_isSubmitting || _activeTab == index) return;
    HapticFeedback.selectionClick();
    FocusScope.of(context).unfocus();
    setState(() => _activeTab = index);
    if (index == 1 && !_ticketsSyncedOnce) {
      unawaited(_syncTicketsFromServer());
    }
  }

  @override
  void dispose() {
    _descriptionController.dispose();
    super.dispose();
  }

  Future<void> _pickMedia({required bool isVideo}) async {
    if (_isSubmitting) return;
    setState(() => _attachmentError = null);
    try {
      final List<XFile> pickedFiles;
      if (isVideo) {
        final single = widget.pickVideoOverride != null
            ? await widget.pickVideoOverride!()
            : await _picker.pickVideo(source: ImageSource.gallery);
        pickedFiles = single != null ? <XFile>[single] : const <XFile>[];
      } else if (widget.pickMultiImageOverride != null) {
        pickedFiles = await widget.pickMultiImageOverride!();
      } else if (widget.pickImageOverride != null) {
        final single = await widget.pickImageOverride!();
        pickedFiles = single != null ? <XFile>[single] : const <XFile>[];
      } else {
        pickedFiles = await _picker.pickMultiImage();
      }
      if (pickedFiles.isEmpty) return;

      final added = <BugAttachment>[];
      final existingPaths = _attachments.map((e) => e.path).toSet();
      var runningBytes = _totalAttachmentsBytes;
      String? firstError;

      for (final picked in pickedFiles) {
        if (picked.path.trim().isEmpty) continue;
        if (existingPaths.contains(picked.path)) continue;
        if (_attachments.length + added.length >=
            BugReportService.maxAttachmentCount) {
          firstError ??=
              'Maximum ${BugReportService.maxAttachmentCount} csatolmány adható hozzá.';
          break;
        }
        final pickedFile = File(picked.path);
        final sizeBytes = pickedFile.existsSync()
            ? pickedFile.lengthSync()
            : await picked.length();
        final rawNameCandidate = picked.name.trim().isNotEmpty
            ? picked.name.trim()
            : picked.path;
        final nameParts = rawNameCandidate
            .split(RegExp(r'[/\\]'))
            .where((segment) => segment.isNotEmpty)
            .toList(growable: false);
        final rawName = nameParts.isNotEmpty ? nameParts.last : 'attachment';
        final validation = BugReportService.validateAttachment(
          path: picked.path,
          name: rawName,
          sizeBytes: sizeBytes,
          isVideo: isVideo,
          currentTotalBytes: runningBytes,
        );
        if (!validation.isValid) {
          firstError ??= validation.errorMessage;
          continue;
        }
        added.add(validation.attachment!);
        existingPaths.add(picked.path);
        runningBytes += sizeBytes;
      }

      if (!mounted) return;
      setState(() {
        if (added.isNotEmpty) {
          _attachments.addAll(added);
        }
        _attachmentError = firstError;
      });
    } catch (e) {
      if (!mounted) return;
      setState(
        () => _attachmentError = 'Nem sikerült megnyitni a fájlt: $e',
      );
    }
  }

  Future<void> _copyFallbackDetails({
    required String reporter,
    required String osVersion,
    required String themeMode,
  }) async {
    final text = BugReportService.buildCopyableDetails(
      reporter: reporter,
      category: _selectedCategory,
      description: _descriptionController.text,
      appVersion: _appVersion,
      osVersion: osVersion,
      themeMode: themeMode,
      attachments: _attachments,
    );
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    TintaToast.info(
      context,
      uwu('Hibajelentés részletei vágólapra másolva.'),
    );
  }

  Future<void> _submit({
    required String reporter,
    required String osVersion,
    required String themeMode,
  }) async {
    final desc = _descriptionController.text.trim();
    if (desc.isEmpty) {
      setState(
        () => _validationError = 'Kérjük, írj rövid leírást a beküldés előtt.',
      );
      return;
    }

    if (_totalAttachmentsBytes > BugReportService.maxTotalAttachmentsBytes) {
      final totalMb =
          (_totalAttachmentsBytes / (1024 * 1024)).toStringAsFixed(1);
      setState(
        () => _attachmentError =
            'A csatolmányok összmérete túl nagy ($totalMb MB). Összesen maximum 25 MB csatolható.',
      );
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _validationError = null;
      _submitError = null;
      _isSubmitting = true;
      _uploadProgress = _attachments.isNotEmpty ? 0.0 : null;
    });

    final reporterToken = await _ticketService.getReporterToken();
    final res = await BugReportService.submitTicket(
      reporter: reporter,
      category: _selectedCategory,
      description: desc,
      appVersion: _appVersion,
      osVersion: osVersion,
      themeMode: themeMode,
      reporterToken: reporterToken,
      attachments: List<BugAttachment>.unmodifiable(_attachments),
      client: widget.httpClient,
      onProgress: (p) {
        if (!mounted) return;
        setState(() => _uploadProgress = p);
      },
    );

    if (!mounted) return;
    if (res.success) {
      if (res.ticket != null) {
        try {
          await _ticketService.saveLocalTicket(res.ticket!);
        } catch (_) {}
      }
      if (!mounted) return;
      final rootOverlay = Overlay.maybeOf(context, rootOverlay: true) ??
          Overlay.maybeOf(context);
      TintaToast.success(
        context,
        uwu('Köszönjük! A hibajelentés sikeresen elküldve.'),
        overlayOverride: rootOverlay,
      );
      Navigator.of(context).pop();
      return;
    }

    setState(() {
      _isSubmitting = false;
      _uploadProgress = null;
      _submitError = res.errorMessage ?? 'Sikertelen küldés.';
    });
  }

  Future<void> _confirmAndDeleteTicket(
    BugTicket ticket, {
    required BuildContext detailSheetContext,
  }) async {
    final confirmed = await showDialog<bool>(
      context: detailSheetContext,
      builder: (dialogCtx) {
        final dScheme = Theme.of(dialogCtx).colorScheme;
        return RealGlassDialog(
          prefs: widget.prefs,
          title: Text(
            uwu('Hibajegy törlése'),
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          content: Text(
            uwu('Biztosan törlöd ezt a hibajegyet?'),
          ),
          actions: [
            RealGlassActionButton(
              prefs: widget.prefs,
              borderRadius: 999,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              onTap: () => Navigator.of(dialogCtx).pop(false),
              fallback: TextButton(
                onPressed: () => Navigator.of(dialogCtx).pop(false),
                child: Text(uwu('Mégse')),
              ),
              child: Text(
                uwu('Mégse'),
                style: TextStyle(
                  color: dScheme.onSurface,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            RealGlassActionButton(
              buttonKey: const ValueKey<String>('bug-ticket-delete-confirm'),
              prefs: widget.prefs,
              borderRadius: 999,
              tintColor: dScheme.error,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
              onTap: () => Navigator.of(dialogCtx).pop(true),
              fallback: FilledButton(
                key: const ValueKey<String>('bug-ticket-delete-confirm'),
                style: FilledButton.styleFrom(
                  backgroundColor: dScheme.error,
                  foregroundColor: dScheme.onError,
                ),
                onPressed: () => Navigator.of(dialogCtx).pop(true),
                child: Text(uwu('Törlés')),
              ),
              child: Text(
                uwu('Törlés'),
                style: TextStyle(
                  color: dScheme.error,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
          fallback: AlertDialog(
            title: Text(
              uwu('Hibajegy törlése'),
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            content: Text(
              uwu('Biztosan törlöd ezt a hibajegyet?'),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogCtx).pop(false),
                child: Text(uwu('Mégse')),
              ),
              FilledButton(
                key: const ValueKey<String>('bug-ticket-delete-confirm'),
                style: FilledButton.styleFrom(
                  backgroundColor: dScheme.error,
                  foregroundColor: dScheme.onError,
                ),
                onPressed: () => Navigator.of(dialogCtx).pop(true),
                child: Text(uwu('Törlés')),
              ),
            ],
          ),
        );
      },
    );
    if (confirmed != true) return;

    final result = await _ticketService.deleteTicket(ticket.id);
    if (!mounted) return;
    if (result.success) {
      setState(() {
        _tickets = _tickets.where((t) => t.id != ticket.id).toList();
      });
      if (detailSheetContext.mounted) {
        Navigator.of(detailSheetContext).pop();
      }
      final rootOverlay = Overlay.maybeOf(context, rootOverlay: true) ??
          Overlay.maybeOf(context);
      TintaToast.success(
        context,
        result.syncedWithServer
            ? uwu('Hibajegy törölve.')
            : uwu(result.errorMessage ?? 'Hibajegy helyileg törölve.'),
        overlayOverride: rootOverlay,
      );
    } else {
      TintaToast.error(
        context,
        result.errorMessage ?? uwu('Nem sikerült törölni a hibajegyet.'),
      );
    }
  }

  Future<void> _openTicketDetailModal(BugTicket ticket) {
    HapticFeedback.lightImpact();
    return showFloatingGlassSheet<void>(
      context: context,
      prefs: widget.prefs,
      barrierColor: resolveSoftBlurBarrierColor(
        context,
        prefs: widget.prefs,
        solidDarkAlpha: 0.62,
        solidLightAlpha: 0.42,
      ),
      builder: (detailCtx) {
        final theme = Theme.of(detailCtx);
        final scheme = theme.colorScheme;
        final statusColor = ticket.status.badgeColor(theme.brightness);
        final borderless =
            OledTheme.isOledBorderlessCardMode(widget.prefs, theme.brightness);

        return ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 540,
            maxHeight: MediaQuery.sizeOf(detailCtx).height * 0.84,
          ),
          child: FrostedBottomSheetSurface(
            key: ValueKey<String>('bug-ticket-detail-sheet-${ticket.id}'),
            prefs: widget.prefs,
            topRadius: 26,
            showDragHandle: true,
            includeSafeAreaBottom: true,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(22, 6, 22, 22),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              ticket.title,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w900,
                                color: OledTheme.cardTitleColor(
                                  scheme,
                                  theme.brightness,
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                _buildStatusPill(theme, ticket),
                                if (ticket.priority != null &&
                                    ticket.priority!.trim().isNotEmpty)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: scheme.surfaceContainerHigh,
                                      borderRadius: BorderRadius.circular(9),
                                    ),
                                    child: Text(
                                      uwu(ticket.priority!.trim()),
                                      style:
                                          theme.textTheme.labelSmall?.copyWith(
                                        fontWeight: FontWeight.w700,
                                        color: OledTheme.mutedMetadataColor(
                                          scheme,
                                          theme.brightness,
                                        ),
                                      ),
                                    ),
                                  ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: scheme.surfaceContainerHigh,
                                    borderRadius: BorderRadius.circular(9),
                                  ),
                                  child: Text(
                                    uwu(ticket.category),
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      fontWeight: FontWeight.w700,
                                      color: OledTheme.mutedMetadataColor(
                                        scheme,
                                        theme.brightness,
                                      ),
                                    ),
                                  ),
                                ),
                                Text(
                                  '#${ticket.id}',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: OledTheme.mutedMetadataColor(
                                      scheme,
                                      theme.brightness,
                                    ),
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      if (widget.prefs.modalCloseMode.showTopX) ...[
                        const SizedBox(width: 8),
                        PopupTopCloseButton(
                          onTap: () => Navigator.of(detailCtx).pop(),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHigh,
                      borderRadius: BorderRadius.circular(18),
                      border: borderless
                          ? null
                          : Border.all(
                              color: scheme.outlineVariant
                                  .withValues(alpha: 0.65),
                            ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          uwu('Leírás'),
                          style: theme.textTheme.labelMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: OledTheme.mutedMetadataColor(
                              scheme,
                              theme.brightness,
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          ticket.description.isNotEmpty
                              ? ticket.description
                              : uwu('Nincs megadott leírás.'),
                          style: theme.textTheme.bodyMedium?.copyWith(
                            height: 1.42,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 12,
                          runSpacing: 4,
                          children: [
                            Text(
                              uwu(
                                'Beküldve: ${_formatTimestamp(ticket.createdAt)}',
                              ),
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: OledTheme.mutedMetadataColor(
                                  scheme,
                                  theme.brightness,
                                ),
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                            if (ticket.updatedAt.isAfter(
                              ticket.createdAt.add(const Duration(seconds: 30)),
                            ))
                              Text(
                                uwu(
                                  'Frissítve: ${_formatTimestamp(ticket.updatedAt)}',
                                ),
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: OledTheme.mutedMetadataColor(
                                    scheme,
                                    theme.brightness,
                                  ),
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (ticket.hasAttachments) ...[
                    const SizedBox(height: 12),
                    Text(
                      uwu('Csatolmányok (${ticket.attachments.length})'),
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 86,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: ticket.attachments.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 8),
                        itemBuilder: (ctx, i) => _buildTicketAttachmentTile(
                          theme,
                          scheme,
                          ticket.attachments[i],
                        ),
                      ),
                    ),
                  ],
                  if (ticket.statusHistory.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            uwu('Állapot előzmények'),
                            style: theme.textTheme.labelMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                              color: statusColor,
                            ),
                          ),
                          const SizedBox(height: 6),
                          for (final item in ticket.statusHistory)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Icon(
                                    Icons.circle,
                                    size: 6,
                                    color: statusColor,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      item,
                                      style: theme.textTheme.bodySmall,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                  if (ticket.hasAdminReply) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: scheme.primary.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: scheme.primary.withValues(alpha: 0.34),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                Icons.support_agent_rounded,
                                size: 17,
                                color: scheme.primary,
                              ),
                              const SizedBox(width: 7),
                              Text(
                                uwu('Fejlesztői válasz'),
                                style: theme.textTheme.labelLarge?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  color: scheme.primary,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            ticket.adminReply!,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              height: 1.4,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  RealGlassActionButton(
                    buttonKey: const ValueKey<String>('bug-ticket-delete-btn'),
                    prefs: widget.prefs,
                    expandWidth: true,
                    borderRadius: 18,
                    tintColor: scheme.error,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    onTap: () => _confirmAndDeleteTicket(
                      ticket,
                      detailSheetContext: detailCtx,
                    ),
                    fallback: OutlinedButton.icon(
                      key: const ValueKey<String>('bug-ticket-delete-btn'),
                      onPressed: () => _confirmAndDeleteTicket(
                        ticket,
                        detailSheetContext: detailCtx,
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: scheme.error,
                        side: BorderSide(
                          color: scheme.error.withValues(alpha: 0.52),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                        ),
                      ),
                      icon: const Icon(Icons.delete_outline_rounded, size: 18),
                      label: Text(
                        uwu('Hibajegy törlése'),
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.delete_outline_rounded,
                          size: 18,
                          color: scheme.error,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          uwu('Hibajegy törlése'),
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: scheme.error,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final maskedReporter = BugReportService.maskReporterName(
      widget.student?.name,
    );
    final osVersion = BugReportService.resolveOsVersionLabel();
    final themeMode = BugReportService.describeThemeMode(
      widget.prefs,
      platformBrightness: theme.brightness,
    );

    return PopScope(
      canPop: !_isSubmitting,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: FrostedBottomSheetSurface(
          prefs: widget.prefs,
          topRadius: 26,
          showDragHandle: false,
          includeSafeAreaBottom: true,
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(22, 14, 22, 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 42,
                    height: 4,
                    decoration: BoxDecoration(
                      color: scheme.onSurface.withValues(alpha: 0.24),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(9),
                      decoration: BoxDecoration(
                        color: scheme.primary.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(
                        Icons.bug_report_outlined,
                        color: scheme.primary,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            uwu('Hibajelentés küldése'),
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          Text(
                            uwu('Hibák, javaslatok és beküldött hibajegyek'),
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: scheme.onSurface.withValues(alpha: 0.62),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (widget.prefs.modalCloseMode.showTopX) ...[
                      const SizedBox(width: 8),
                      PopupTopCloseButton(
                        onTap: _isSubmitting
                            ? () {}
                            : () => Navigator.of(context).pop(),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 14),
                _buildSegmentedTabBar(theme, scheme),
                const SizedBox(height: 14),
                if (_activeTab == 0)
                  _buildNewReportTab(
                    theme: theme,
                    scheme: scheme,
                    maskedReporter: maskedReporter,
                    osVersion: osVersion,
                    themeMode: themeMode,
                  )
                else
                  _buildMyTicketsTab(theme: theme, scheme: scheme),
                if (widget.prefs.modalCloseMode.showBottomButton) ...[
                  const SizedBox(height: 10),
                  PopupBottomCloseButton(
                    onTap: _isSubmitting
                        ? () {}
                        : () => Navigator.of(context).pop(),
                    uwuEnabled: widget.prefs.uwuModeEnabled,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSegmentedTabBar(ThemeData theme, ColorScheme scheme) {
    final ticketLabel = _tickets.isNotEmpty
        ? uwu('Beküldött hibajegyeim (${_tickets.length})')
        : uwu('Beküldött hibajegyeim');
    final isRealGlass = TintaLiquidGlassManager.isRealGlassActive(widget.prefs);

    Widget buildSegment({
      required Key key,
      required int index,
      required String label,
      required IconData icon,
    }) {
      final selected = _activeTab == index;
      if (isRealGlass) {
        return Expanded(
          child: RealGlassActionButton(
            buttonKey: key,
            prefs: widget.prefs,
            expandWidth: true,
            borderRadius: 14,
            tintColor: selected
                ? scheme.primary
                : Colors.white.withValues(alpha: 0.02),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            onTap: () => _switchTab(index),
            fallback: const SizedBox.shrink(),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  icon,
                  size: 15,
                  color: selected
                      ? scheme.primary
                      : scheme.onSurface.withValues(alpha: 0.65),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                      color: selected
                          ? scheme.primary
                          : scheme.onSurface.withValues(alpha: 0.78),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      }

      return Expanded(
        child: GestureDetector(
          key: key,
          behavior: HitTestBehavior.opaque,
          onTap: () => _switchTab(index),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            decoration: BoxDecoration(
              color: selected
                  ? scheme.primary.withValues(alpha: 0.18)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(13),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  icon,
                  size: 15,
                  color: selected
                      ? scheme.primary
                      : scheme.onSurface.withValues(alpha: 0.62),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                      color: selected
                          ? scheme.primary
                          : scheme.onSurface.withValues(alpha: 0.72),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: isRealGlass
            ? scheme.onSurface.withValues(
                alpha: theme.brightness == Brightness.dark ? 0.08 : 0.06,
              )
            : scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          buildSegment(
            key: const ValueKey<String>('bug-report-tab-new'),
            index: 0,
            label: uwu('Új hibajelentés'),
            icon: Icons.edit_note_rounded,
          ),
          const SizedBox(width: 4),
          buildSegment(
            key: const ValueKey<String>('bug-report-tab-my-tickets'),
            index: 1,
            label: ticketLabel,
            icon: Icons.confirmation_number_outlined,
          ),
        ],
      ),
    );
  }

  Widget _buildNewReportTab({
    required ThemeData theme,
    required ColorScheme scheme,
    required String maskedReporter,
    required String osVersion,
    required String themeMode,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          uwu('Kategória'),
          style: theme.textTheme.labelLarge?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: BugReportService.categories.map((cat) {
            final selected = _selectedCategory == cat;
            return RealGlassChip(
              prefs: widget.prefs,
              selected: selected,
              accentColor: scheme.primary,
              onTap: _isSubmitting
                  ? null
                  : () {
                      HapticFeedback.selectionClick();
                      setState(() => _selectedCategory = cat);
                    },
              label: Text(
                uwu(cat),
                style: TextStyle(
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                  fontSize: 12.5,
                ),
              ),
              fallback: ChoiceChip(
                label: Text(
                  uwu(cat),
                  style: TextStyle(
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                    fontSize: 12.5,
                  ),
                ),
                selected: selected,
                onSelected: _isSubmitting
                    ? null
                    : (_) {
                        HapticFeedback.selectionClick();
                        setState(() => _selectedCategory = cat);
                      },
              ),
            );
          }).toList(),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _descriptionController,
          scrollPadding: const EdgeInsets.only(bottom: 96.0),
          enabled: !_isSubmitting,
          autocorrect: true,
          enableSuggestions: true,
          minLines: 4,
          maxLines: 7,
          onChanged: (_) {
            if (_validationError != null) {
              setState(() => _validationError = null);
            }
          },
          decoration: InputDecoration(
            hintText: uwu('Írd le röviden, mit tapasztaltál...'),
            errorText: _validationError,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(18),
            ),
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: Text(
                uwu('Képernyőképek és videók csatolása'),
                style: theme.textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            if (_attachments.isNotEmpty)
              Text(
                uwuLabel(
                  '${_attachments.length} fájl • ${(_totalAttachmentsBytes / (1024 * 1024)).toStringAsFixed(1)} / 25 MB',
                  enabled: widget.prefs.uwuModeEnabled,
                ),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: scheme.onSurface.withValues(alpha: 0.65),
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
          ],
        ),
        const SizedBox(height: 3),
        Text(
          uwu('Kép: max. 10 MB • Videó: max. 20 MB • Összesen: max. 25 MB'),
          style: theme.textTheme.labelSmall?.copyWith(
            color: scheme.onSurface.withValues(alpha: 0.56),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            RealGlassActionButton(
              prefs: widget.prefs,
              borderRadius: 16,
              tintColor: scheme.primary,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              onTap: _isSubmitting ? null : () => _pickMedia(isVideo: false),
              fallback: FilledButton.tonalIcon(
                onPressed: _isSubmitting
                    ? null
                    : () => _pickMedia(isVideo: false),
                icon: const Icon(
                  Icons.add_photo_alternate_outlined,
                  size: 18,
                ),
                label: Text(uwu('Képernyőkép csatolása')),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.add_photo_alternate_outlined,
                    size: 18,
                    color: scheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    uwu('Képernyőkép csatolása'),
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurface,
                    ),
                  ),
                ],
              ),
            ),
            RealGlassActionButton(
              prefs: widget.prefs,
              borderRadius: 16,
              tintColor: scheme.primary,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              onTap: _isSubmitting ? null : () => _pickMedia(isVideo: true),
              fallback: FilledButton.tonalIcon(
                onPressed: _isSubmitting
                    ? null
                    : () => _pickMedia(isVideo: true),
                icon: const Icon(
                  Icons.video_library_outlined,
                  size: 18,
                ),
                label: Text(uwu('Képernyőfelvétel csatolása')),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.video_library_outlined,
                    size: 18,
                    color: scheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    uwu('Képernyőfelvétel csatolása'),
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurface,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        if (_attachmentError != null) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 8,
            ),
            decoration: BoxDecoration(
              color: scheme.errorContainer.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: scheme.error.withValues(alpha: 0.45),
              ),
            ),
            child: Text(
              _attachmentError!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.error,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
        if (_attachments.isNotEmpty) ...[
          const SizedBox(height: 10),
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (int i = 0; i < _attachments.length; i++) ...[
                _buildAttachmentPreviewChip(
                  theme,
                  scheme,
                  _attachments[i],
                  index: i,
                ),
                if (i < _attachments.length - 1) const SizedBox(height: 8),
              ],
            ],
          ),
        ],
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest.withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: scheme.outlineVariant),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.privacy_tip_outlined,
                    size: 16,
                    color: scheme.primary,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      uwu('Adatvédelmi előnézet (küldött adatok)'),
                      style: theme.textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: scheme.primary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  _metaChip(scheme, uwuLabel('Beküldő: $maskedReporter')),
                  _metaChip(scheme, uwuLabel('Verzió: $_appVersion')),
                  _metaChip(scheme, uwuLabel(osVersion)),
                  _metaChip(scheme, uwuLabel(themeMode)),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                uwu(
                  'A teljes vezetékneved és KRÉTA azonosítóid soha nem kerülnek elküldésre.',
                ),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: scheme.onSurface.withValues(alpha: 0.62),
                ),
              ),
            ],
          ),
        ),
        if (_isSubmitting) ...[
          const SizedBox(height: 14),
          LinearProgressIndicator(
            value: _uploadProgress,
            borderRadius: BorderRadius.circular(10),
          ),
          const SizedBox(height: 6),
          Text(
            _uploadProgress != null
                ? uwu(
                    'Feltöltés folyamatban: ${(_uploadProgress! * 100).round()}%',
                  )
                : uwu('Hibajelentés küldése...'),
            textAlign: TextAlign.center,
            style: theme.textTheme.labelMedium?.copyWith(
              color: scheme.primary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
        if (_submitError != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: scheme.errorContainer.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: scheme.error.withValues(alpha: 0.45),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  _submitError!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.error,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                RealGlassActionButton(
                  prefs: widget.prefs,
                  expandWidth: true,
                  borderRadius: 16,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  onTap: () => _copyFallbackDetails(
                    reporter: maskedReporter,
                    osVersion: osVersion,
                    themeMode: themeMode,
                  ),
                  fallback: OutlinedButton.icon(
                    onPressed: () => _copyFallbackDetails(
                      reporter: maskedReporter,
                      osVersion: osVersion,
                      themeMode: themeMode,
                    ),
                    icon: const Icon(Icons.copy_rounded, size: 16),
                    label: Text(uwu('Részletek másolása')),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.copy_rounded, size: 16, color: scheme.primary),
                      const SizedBox(width: 8),
                      Text(
                        uwu('Részletek másolása'),
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: scheme.onSurface,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 16),
        RealGlassActionButton(
          prefs: widget.prefs,
          expandWidth: true,
          borderRadius: 22,
          tintColor: scheme.primary,
          padding: const EdgeInsets.symmetric(vertical: 15),
          onTap: _isSubmitting
              ? null
              : () => _submit(
                    reporter: maskedReporter,
                    osVersion: osVersion,
                    themeMode: themeMode,
                  ),
          fallback: FilledButton.icon(
            onPressed: _isSubmitting
                ? null
                : () => _submit(
                      reporter: maskedReporter,
                      osVersion: osVersion,
                      themeMode: themeMode,
                    ),
            icon: const Icon(Icons.send_rounded, size: 18),
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 15),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(22),
              ),
            ),
            label: Text(
              uwu('Küldés'),
              style: const TextStyle(fontWeight: FontWeight.w900),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.send_rounded, size: 18, color: scheme.primary),
              const SizedBox(width: 8),
              Text(
                uwu('Küldés'),
                style: TextStyle(
                  fontWeight: FontWeight.w900,
                  color: scheme.onSurface,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildMyTicketsTab({
    required ThemeData theme,
    required ColorScheme scheme,
  }) {
    final borderless =
        OledTheme.isOledBorderlessCardMode(widget.prefs, theme.brightness);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                uwu('Állapotkövetés'),
                style: theme.textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            RealGlassActionButton(
              buttonKey: const ValueKey<String>('bug-tickets-refresh-btn'),
              prefs: widget.prefs,
              borderRadius: 999,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              onTap: _ticketsLoading ? null : _syncTicketsFromServer,
              fallback: TextButton.icon(
                key: const ValueKey<String>('bug-tickets-refresh-btn'),
                onPressed: _ticketsLoading ? null : _syncTicketsFromServer,
                icon: _ticketsLoading
                    ? SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: scheme.primary,
                        ),
                      )
                    : const Icon(Icons.refresh_rounded, size: 16),
                label: Text(
                  uwu(_ticketsLoading ? 'Frissítés...' : 'Frissítés'),
                  style: const TextStyle(fontSize: 12.5),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_ticketsLoading)
                    SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: scheme.primary,
                      ),
                    )
                  else
                    Icon(Icons.refresh_rounded, size: 16, color: scheme.primary),
                  const SizedBox(width: 6),
                  Text(
                    uwu(_ticketsLoading ? 'Frissítés...' : 'Frissítés'),
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurface,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        if (_ticketsSyncNote != null) ...[
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.cloud_off_rounded,
                  size: 15,
                  color: OledTheme.mutedMetadataColor(scheme, theme.brightness),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    uwu(_ticketsSyncNote!),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: OledTheme.mutedMetadataColor(
                        scheme,
                        theme.brightness,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        SizedBox(
          height: 360,
          child: RefreshIndicator(
            onRefresh: _syncTicketsFromServer,
            child: _ticketsLoading && _tickets.isEmpty
                ? ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: [
                      const SizedBox(height: 110),
                      Center(
                        child: CircularProgressIndicator(
                          color: scheme.primary,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Center(
                        child: Text(
                          uwu('Hibajegyek betöltése...'),
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: OledTheme.mutedMetadataColor(
                              scheme,
                              theme.brightness,
                            ),
                          ),
                        ),
                      ),
                    ],
                  )
                : _tickets.isEmpty
                    ? ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        children: [
                          const SizedBox(height: 82),
                          Center(
                            child: Container(
                              width: 54,
                              height: 54,
                              decoration: BoxDecoration(
                                color: OledTheme.neutralBadgeSurface(
                                  scheme,
                                  theme.brightness,
                                ),
                                borderRadius: BorderRadius.circular(18),
                              ),
                              child: Icon(
                                Icons.inbox_outlined,
                                size: 26,
                                color: OledTheme.neutralBadgeGlyph(
                                  scheme,
                                  theme.brightness,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            uwu('Még nincs beküldött hibajegyed'),
                            textAlign: TextAlign.center,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            uwu(
                              'Az erről az eszközről elküldött hibajelentések és azok állapota itt jelenik meg.',
                            ),
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: OledTheme.mutedMetadataColor(
                                scheme,
                                theme.brightness,
                              ),
                            ),
                          ),
                        ],
                      )
                    : ListView.separated(
                        physics: const AlwaysScrollableScrollPhysics(),
                        itemCount: _tickets.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (ctx, index) => _buildTicketCard(
                          theme: theme,
                          scheme: scheme,
                          ticket: _tickets[index],
                          borderless: borderless,
                        ),
                      ),
          ),
        ),
      ],
    );
  }

  Widget _buildTicketCard({
    required ThemeData theme,
    required ColorScheme scheme,
    required BugTicket ticket,
    required bool borderless,
  }) {
    final muted = OledTheme.mutedMetadataColor(scheme, theme.brightness);
    return InkWell(
      key: ValueKey<String>('bug-ticket-card-${ticket.id}'),
      borderRadius: BorderRadius.circular(18),
      onTap: () => _openTicketDetailModal(ticket),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(18),
          border: borderless
              ? null
              : Border.all(
                  color: scheme.outlineVariant.withValues(alpha: 0.65),
                ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    ticket.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: OledTheme.cardTitleColor(scheme, theme.brightness),
                    ),
                  ),
                  const SizedBox(height: 5),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        _formatTimestamp(ticket.createdAt),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: muted,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      if (ticket.hasAttachments)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.attach_file_rounded,
                              size: 13,
                              color: muted,
                            ),
                            const SizedBox(width: 2),
                            Text(
                              '${ticket.attachments.length}',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: muted,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      if (ticket.hasAdminReply)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.mark_chat_read_outlined,
                              size: 13,
                              color: scheme.primary,
                            ),
                            const SizedBox(width: 3),
                            Text(
                              uwu('Válasz'),
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: scheme.primary,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                  if (ticket.hasAdminReply) ...[
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.primary.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: scheme.primary.withValues(alpha: 0.28),
                        ),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.support_agent_rounded,
                            size: 14,
                            color: scheme.primary,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Válasz: ${ticket.adminReply!}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                height: 1.32,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                _buildStatusPill(theme, ticket),
                const SizedBox(height: 6),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: muted,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatusPill(ThemeData theme, BugTicket ticket) {
    final status = ticket.status;
    final color = status.badgeColor(theme.brightness);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(
          alpha: theme.brightness == Brightness.dark ? 0.18 : 0.13,
        ),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(status.icon, size: 12, color: color),
          const SizedBox(width: 4),
          Text(
            uwu(ticket.displayStatusLabel),
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTicketAttachmentTile(
    ThemeData theme,
    ColorScheme scheme,
    BugTicketAttachment att,
  ) {
    final localFile =
        att.localPath != null && att.localPath!.isNotEmpty
            ? File(att.localPath!)
            : null;
    final hasLocalFile = localFile != null && localFile.existsSync();

    final Widget preview;
    if (!att.isVideo && hasLocalFile) {
      preview = Image.file(
        localFile,
        width: 56,
        height: 56,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) =>
            _mediaFallbackThumb(scheme, isVideo: att.isVideo),
      );
    } else if (!att.isVideo &&
        att.url != null &&
        att.url!.startsWith('https://')) {
      preview = Image.network(
        att.url!,
        width: 56,
        height: 56,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) =>
            _mediaFallbackThumb(scheme, isVideo: att.isVideo),
      );
    } else {
      preview = _mediaFallbackThumb(scheme, isVideo: att.isVideo);
    }

    return Container(
      width: 170,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(9),
            child: SizedBox(width: 50, height: 50, child: preview),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  att.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (att.formattedSizeMb != null)
                  Text(
                    att.formattedSizeMb!,
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontSize: 10,
                      color: OledTheme.mutedMetadataColor(
                        scheme,
                        theme.brightness,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _formatTimestamp(DateTime dt) {
    final local = dt.toLocal();
    String p2(int n) => n.toString().padLeft(2, '0');
    return '${local.year}. ${p2(local.month)}. ${p2(local.day)}. ${p2(local.hour)}:${p2(local.minute)}';
  }

  Widget _metaChip(ColorScheme scheme, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.6)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: scheme.onSurface.withValues(alpha: 0.86),
        ),
      ),
    );
  }

  Widget _buildAttachmentPreviewChip(
    ThemeData theme,
    ColorScheme scheme,
    BugAttachment attachment, {
    required int index,
  }) {
    final file = File(attachment.path);
    return Container(
      key: ValueKey<String>('bug-attachment-item-$index'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: !attachment.isVideo && file.existsSync()
                ? Image.file(
                    file,
                    width: 40,
                    height: 40,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => _mediaFallbackThumb(
                      scheme,
                      isVideo: attachment.isVideo,
                    ),
                  )
                : _mediaFallbackThumb(scheme, isVideo: attachment.isVideo),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  attachment.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  '${attachment.isVideo ? 'Videó' : 'Kép'} • ${attachment.formattedSizeMb}',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.onSurface.withValues(alpha: 0.65),
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            key: ValueKey<String>('bug-attachment-remove-$index'),
            tooltip: uwuLabel('Csatolmány eltávolítása'),
            onPressed: _isSubmitting
                ? null
                : () => setState(() {
                      _attachments.removeAt(index);
                      _attachmentError = null;
                    }),
            icon: const Icon(Icons.close_rounded, size: 18),
          ),
        ],
      ),
    );
  }

  Widget _mediaFallbackThumb(ColorScheme scheme, {required bool isVideo}) {
    return Container(
      width: 40,
      height: 40,
      alignment: Alignment.center,
      color: scheme.primary.withValues(alpha: 0.16),
      child: Icon(
        isVideo ? Icons.videocam_rounded : Icons.image_rounded,
        color: scheme.primary,
        size: 20,
      ),
    );
  }
}
