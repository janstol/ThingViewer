import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/semantics.dart';

import '../../api/thingspeak_api.dart';
import '../../backup/backup_service.dart';
import '../../entry_age.dart';
import '../../l10n/app_localizations.dart';
import '../../models/channel.dart';
import '../../models/channel_snapshot.dart';
import '../../models/field.dart';
import '../../storage/channel_snapshot_storage.dart';
import '../../storage/channel_storage.dart';
import '../../storage/field_settings_storage.dart';
import '../../storage/pinned_fields_storage.dart';
import '../../widgets/motion.dart';
import '../../widgets/section_header.dart';
import '../channel_add/channel_add_screen.dart';
import '../channel_detail/channel_detail_screen.dart';
import '../field_chart/field_chart_screen.dart';
import '../pinned_edit/pinned_edit_screen.dart';
import '../recovery/recovery_screen.dart';
import '../settings/import_flow.dart';
import '../settings/settings_notifier.dart';
import '../settings/settings_screen.dart';
import 'channel_list_notifier.dart';
import 'pinned_notifier.dart';
import 'pinned_section.dart';

const _kTabletBreakpoint = 600.0;

// ReorderableListView, unlike ListView, does not auto-pad itself with
// MediaQuery.padding, and Scaffold floats the FAB over the list's trailing
// edge. Clear both so the last row's drag handle stays tappable.
const _kFabClearance = 56.0 + kFloatingActionButtonMargin * 2;

class ChannelListScreen extends StatefulWidget {
  final ThingSpeakApi api;
  final ChannelStorage channelStorage;
  final SettingsNotifier settings;
  final FieldSettingsStorage fieldSettingsStorage;
  final PinnedFieldsStorage pinnedFieldsStorage;
  final ChannelSnapshotStorage channelSnapshotStorage;
  final BackupService backupService;

  const ChannelListScreen({
    super.key,
    required this.api,
    required this.channelStorage,
    required this.settings,
    required this.fieldSettingsStorage,
    required this.pinnedFieldsStorage,
    required this.channelSnapshotStorage,
    required this.backupService,
  });

  @override
  State<ChannelListScreen> createState() => _ChannelListScreenState();
}

class _ChannelListScreenState extends State<ChannelListScreen> {
  late final ChannelListNotifier _notifier;
  late final PinnedNotifier _pinnedNotifier;
  Channel? _selectedChannel;
  Channel? _pendingStartChannel;
  DateTime _now = DateTime.now();
  Timer? _ageTicker;
  bool _issueBannerDismissed = false;

  List<Channel> get _channels => switch (_notifier.state) {
    ChannelListLoaded(:final channels) => channels,
    _ => const <Channel>[],
  };

  /// Whether some store other than (or in addition to) a fully-corrupted
  /// channel list has unreadable data. `ChannelListCorrupted` already gets
  /// its own blocking body, so the banner only covers the remaining cases.
  bool get _issueBannerVisible =>
      !_issueBannerDismissed &&
      _notifier.state is ChannelListLoaded &&
      (widget.channelStorage.issue != null ||
          widget.pinnedFieldsStorage.issue != null ||
          widget.fieldSettingsStorage.issue != null ||
          widget.channelSnapshotStorage.issue != null);

  void _dismissIssueBanner() => setState(() => _issueBannerDismissed = true);

  void _openRecovery() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => RecoveryScreen(
          channelStorage: widget.channelStorage,
          pinnedFieldsStorage: widget.pinnedFieldsStorage,
          fieldSettingsStorage: widget.fieldSettingsStorage,
          channelSnapshotStorage: widget.channelSnapshotStorage,
          backupService: widget.backupService,
          settings: widget.settings,
          onChanged: _onImported,
        ),
      ),
    ).then((_) => setState(() {}));
  }

  @override
  void initState() {
    super.initState();
    _notifier = ChannelListNotifier(
      widget.channelStorage,
      onFailure: (error) {
        if (!mounted) return;
        final l10n = AppLocalizations.of(context)!;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is RollbackIncomplete
                  ? l10n.rollbackFailed
                  : l10n.storageFailed,
            ),
          ),
        );
      },
    );
    _pinnedNotifier = PinnedNotifier(
      widget.api,
      widget.pinnedFieldsStorage,
      widget.channelSnapshotStorage,
      _channels,
    );
    _pinnedNotifier.addListener(_syncAgeTicker);
    widget.channelSnapshotStorage.addListener(_syncAgeTicker);
    _syncAgeTicker();
    final startChannel = widget.settings.startChannel(_channels);
    _selectedChannel = startChannel;
    _pendingStartChannel = startChannel;
  }

  /// Whether anything on screen shows a relative age that needs ticking —
  /// a pinned field, or a channel row with a cached snapshot.
  bool get _hasAgingContent =>
      _pinnedNotifier.entries.isNotEmpty ||
      _channels.any(
        (c) => widget.channelSnapshotStorage.snapshotFor(c) != null,
      );

  void _syncAgeTicker() {
    final hasAgingContent = _hasAgingContent;
    if (hasAgingContent && _ageTicker == null) {
      _ageTicker = Timer.periodic(const Duration(seconds: 60), (_) {
        if (mounted) setState(() => _now = DateTime.now());
      });
    } else if (!hasAgingContent && _ageTicker != null) {
      _ageTicker!.cancel();
      _ageTicker = null;
    }
  }

  void _refreshPinned() => _pinnedNotifier.setChannels(_channels);

  Future<void> _removeChannel(Channel channel) async {
    _pinnedNotifier.invalidate();
    final removed = await _notifier.removeChannel(
      channel,
      write: () => widget.channelSnapshotStorage.remove(channel),
      reload: widget.channelSnapshotStorage.reload,
    );
    if (!mounted) return;
    if (removed && _selectedChannel == channel) {
      setState(() => _selectedChannel = null);
    }
    _refreshPinned();
  }

  void _openPinnedEdit() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PinnedEditScreen(
          api: widget.api,
          pinnedFieldsStorage: widget.pinnedFieldsStorage,
          channels: _channels,
        ),
      ),
    );
    _refreshPinned();
  }

  void _openPinnedField(PinnedEntry entry) {
    // The entry's channel is a copy from its last fetch; channel settings may
    // have been edited since.
    final channel = _channels.firstWhere(
      (c) => c == entry.channel,
      orElse: () => entry.channel,
    );
    if (entry.state is PinnedEntryError) {
      _openChannel(channel);
      return;
    }
    final snapshot = entry.snapshot;
    final value = snapshot?.value;
    final valueAt = snapshot?.valueAt;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => FieldChartScreen(
          channel: channel,
          // Seed the field with its cached snapshot value so the chart's
          // default range anchors to it, not to now() — otherwise a field
          // that hasn't reported in a while opens on an empty window even
          // though older data exists (see FieldChartNotifier._defaultRange).
          field: Field(
            id: entry.pin.fieldId,
            label: snapshot?.label,
            values: value != null && valueAt != null
                ? [FieldValue(createdAt: valueAt, value: value)]
                : const [],
          ),
          api: widget.api,
          settings: widget.settings,
          fieldSettingsStorage: widget.fieldSettingsStorage,
          pinnedFieldsStorage: widget.pinnedFieldsStorage,
          onPinnedChanged: _refreshPinned,
        ),
      ),
    ).then((_) => _refreshPinned());
  }

  @override
  void dispose() {
    _ageTicker?.cancel();
    _pinnedNotifier.removeListener(_syncAgeTicker);
    widget.channelSnapshotStorage.removeListener(_syncAgeTicker);
    _pinnedNotifier.dispose();
    _notifier.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return ListenableBuilder(
      listenable: _pinnedNotifier,
      builder: (context, _) {
        return LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= _kTabletBreakpoint;
            // Consume the pending start channel once, on the first layout pass,
            // regardless of width - this prevents a later rotation from firing
            // a stray push on the narrow layout.
            final pending = _pendingStartChannel;
            if (pending != null) {
              _pendingStartChannel = null;
              if (!isWide) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) _openChannel(pending);
                });
              }
            }
            return isWide
                ? _WideLayout(
                    notifier: _notifier,
                    api: widget.api,
                    settings: widget.settings,
                    channelStorage: widget.channelStorage,
                    fieldSettingsStorage: widget.fieldSettingsStorage,
                    pinnedFieldsStorage: widget.pinnedFieldsStorage,
                    channelSnapshotStorage: widget.channelSnapshotStorage,
                    backupService: widget.backupService,
                    onImported: _onImported,
                    selectedChannel: _selectedChannel,
                    onChannelSelected: (c) =>
                        setState(() => _selectedChannel = c),
                    onChannelRemoved: _removeChannel,
                    onChannelEdited: _onChannelEdited,
                    onAddChannel: _openAddChannel,
                    onPinnedChanged: _refreshPinned,
                    pinnedEntries: _pinnedNotifier.entries,
                    now: _now,
                    onEditPinned: _openPinnedEdit,
                    onTapPinned: _openPinnedField,
                    onPinnedRefresh: _pinnedNotifier.refresh,
                    issueBannerVisible: _issueBannerVisible,
                    onDismissIssueBanner: _dismissIssueBanner,
                    onOpenRecovery: _openRecovery,
                    l10n: l10n,
                  )
                : _NarrowLayout(
                    notifier: _notifier,
                    api: widget.api,
                    settings: widget.settings,
                    channelStorage: widget.channelStorage,
                    fieldSettingsStorage: widget.fieldSettingsStorage,
                    pinnedFieldsStorage: widget.pinnedFieldsStorage,
                    channelSnapshotStorage: widget.channelSnapshotStorage,
                    backupService: widget.backupService,
                    onImported: _onImported,
                    onOpenChannel: _openChannel,
                    onDeleteChannel: _removeChannel,
                    onAddChannel: _openAddChannel,
                    pinnedEntries: _pinnedNotifier.entries,
                    now: _now,
                    onEditPinned: _openPinnedEdit,
                    onTapPinned: _openPinnedField,
                    onPinnedRefresh: _pinnedNotifier.refresh,
                    issueBannerVisible: _issueBannerVisible,
                    onDismissIssueBanner: _dismissIssueBanner,
                    onOpenRecovery: _openRecovery,
                    l10n: l10n,
                  );
          },
        );
      },
    );
  }

  void _openChannel(Channel channel) {
    final existing = _channels;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ChannelDetailScreen(
          channel: channel,
          api: widget.api,
          settings: widget.settings,
          fieldSettingsStorage: widget.fieldSettingsStorage,
          pinnedFieldsStorage: widget.pinnedFieldsStorage,
          channelSnapshotStorage: widget.channelSnapshotStorage,
          existingChannels: existing,
          onChannelUpdated: _notifier.updateChannel,
          onChannelEdited: _onChannelEdited,
          onPinnedChanged: _refreshPinned,
        ),
      ),
    ).then((_) => _refreshPinned());
  }

  Future<void> _onChannelEdited(Channel original, Channel updated) async {
    final changed = original != updated;
    if (changed) _pinnedNotifier.invalidate();
    final saved = await _notifier.replaceChannel(
      original,
      updated,
      write: !changed
          ? null
          : () async {
              await widget.fieldSettingsStorage.migrateChannel(
                original,
                updated,
              );
              await widget.pinnedFieldsStorage.migrateChannel(
                original,
                updated,
              );
              await widget.channelSnapshotStorage.migrateChannel(
                original,
                updated,
              );
              if (widget.settings.isStartChannel(original)) {
                await widget.settings.setStartChannel(
                  updated,
                  propagateFailure: true,
                );
              }
            },
      reload: () {
        widget.fieldSettingsStorage.reload();
        widget.pinnedFieldsStorage.reload();
        widget.channelSnapshotStorage.reload();
        widget.settings.reload();
      },
    );
    if (!saved) {
      if (mounted && changed) _refreshPinned();
      throw StateError('Channel edit failed');
    }
    if (!mounted) return;
    if (_selectedChannel == original) {
      setState(() => _selectedChannel = updated);
    }
    _refreshPinned();
  }

  void _openAddChannel() async {
    final existing = _channels;
    final channel = await Navigator.push<Channel>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            ChannelAddScreen(api: widget.api, existingChannels: existing),
      ),
    );
    if (channel != null && mounted) await _notifier.addChannel(channel);
  }

  void _onImported() {
    _notifier.reload();
    widget.settings.reload();
    widget.fieldSettingsStorage.reload();
    widget.pinnedFieldsStorage.reload();
    setState(() => _selectedChannel = widget.settings.startChannel(_channels));
    _refreshPinned();
  }
}

// ── Narrow (phone) layout ────────────────────────────────────────────────────

class _NarrowLayout extends StatelessWidget {
  final ChannelListNotifier notifier;
  final ThingSpeakApi api;
  final SettingsNotifier settings;
  final ChannelStorage channelStorage;
  final FieldSettingsStorage fieldSettingsStorage;
  final PinnedFieldsStorage pinnedFieldsStorage;
  final ChannelSnapshotStorage channelSnapshotStorage;
  final BackupService backupService;
  final VoidCallback onImported;
  final ValueChanged<Channel> onOpenChannel;
  final ValueChanged<Channel> onDeleteChannel;
  final VoidCallback onAddChannel;
  final List<PinnedEntry> pinnedEntries;
  final DateTime now;
  final VoidCallback onEditPinned;
  final ValueChanged<PinnedEntry> onTapPinned;
  final Future<void> Function() onPinnedRefresh;
  final bool issueBannerVisible;
  final VoidCallback onDismissIssueBanner;
  final VoidCallback onOpenRecovery;
  final AppLocalizations l10n;

  const _NarrowLayout({
    required this.notifier,
    required this.api,
    required this.settings,
    required this.channelStorage,
    required this.fieldSettingsStorage,
    required this.pinnedFieldsStorage,
    required this.channelSnapshotStorage,
    required this.backupService,
    required this.onImported,
    required this.onOpenChannel,
    required this.onDeleteChannel,
    required this.onAddChannel,
    required this.pinnedEntries,
    required this.now,
    required this.onEditPinned,
    required this.onTapPinned,
    required this.onPinnedRefresh,
    required this.issueBannerVisible,
    required this.onDismissIssueBanner,
    required this.onOpenRecovery,
    required this.l10n,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('ThingViewer'),
        actions: [
          _SettingsButton(
            api: api,
            settings: settings,
            notifier: notifier,
            channelStorage: channelStorage,
            fieldSettingsStorage: fieldSettingsStorage,
            pinnedFieldsStorage: pinnedFieldsStorage,
            channelSnapshotStorage: channelSnapshotStorage,
            backupService: backupService,
            onImported: onImported,
          ),
        ],
      ),
      body: _ChannelListBody(
        notifier: notifier,
        l10n: l10n,
        channelStorage: channelStorage,
        channelSnapshotStorage: channelSnapshotStorage,
        backupService: backupService,
        settings: settings,
        onImported: onImported,
        issueBannerVisible: issueBannerVisible,
        onDismissIssueBanner: onDismissIssueBanner,
        onOpenRecovery: onOpenRecovery,
        onTap: onOpenChannel,
        onDelete: onDeleteChannel,
        pinnedEntries: pinnedEntries,
        now: now,
        onEditPinned: onEditPinned,
        onTapPinned: onTapPinned,
        onPinnedRefresh: onPinnedRefresh,
        fabClearance: true,
      ),
      floatingActionButton: FloatingActionButton(
        tooltip: l10n.addChannelTooltip,
        onPressed: onAddChannel,
        child: const Icon(Icons.add),
      ),
    );
  }
}

// ── Wide (tablet) layout ─────────────────────────────────────────────────────

class _WideLayout extends StatelessWidget {
  final ChannelListNotifier notifier;
  final ThingSpeakApi api;
  final SettingsNotifier settings;
  final ChannelStorage channelStorage;
  final FieldSettingsStorage fieldSettingsStorage;
  final PinnedFieldsStorage pinnedFieldsStorage;
  final ChannelSnapshotStorage channelSnapshotStorage;
  final BackupService backupService;
  final VoidCallback onImported;
  final Channel? selectedChannel;
  final ValueChanged<Channel> onChannelSelected;
  final ValueChanged<Channel> onChannelRemoved;
  final Future<void> Function(Channel original, Channel updated)
  onChannelEdited;
  final VoidCallback onAddChannel;
  final VoidCallback onPinnedChanged;
  final List<PinnedEntry> pinnedEntries;
  final DateTime now;
  final VoidCallback onEditPinned;
  final ValueChanged<PinnedEntry> onTapPinned;
  final Future<void> Function() onPinnedRefresh;
  final bool issueBannerVisible;
  final VoidCallback onDismissIssueBanner;
  final VoidCallback onOpenRecovery;
  final AppLocalizations l10n;

  const _WideLayout({
    required this.notifier,
    required this.api,
    required this.settings,
    required this.channelStorage,
    required this.fieldSettingsStorage,
    required this.pinnedFieldsStorage,
    required this.channelSnapshotStorage,
    required this.backupService,
    required this.onImported,
    required this.selectedChannel,
    required this.onChannelSelected,
    required this.onChannelRemoved,
    required this.onChannelEdited,
    required this.onAddChannel,
    required this.onPinnedChanged,
    required this.pinnedEntries,
    required this.now,
    required this.onEditPinned,
    required this.onTapPinned,
    required this.onPinnedRefresh,
    required this.issueBannerVisible,
    required this.onDismissIssueBanner,
    required this.onOpenRecovery,
    required this.l10n,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('ThingViewer'),
        actions: [
          _SettingsButton(
            api: api,
            settings: settings,
            notifier: notifier,
            channelStorage: channelStorage,
            fieldSettingsStorage: fieldSettingsStorage,
            pinnedFieldsStorage: pinnedFieldsStorage,
            channelSnapshotStorage: channelSnapshotStorage,
            backupService: backupService,
            onImported: onImported,
          ),
        ],
      ),
      body: Row(
        children: [
          // Left panel: channel list. The add button lives in this panel rather than in the Scaffold, which would float it over the detail panel's content.
          SizedBox(
            width: 320,
            child: Stack(
              children: [
                Positioned.fill(
                  child: _ChannelListBody(
                    notifier: notifier,
                    l10n: l10n,
                    channelStorage: channelStorage,
                    channelSnapshotStorage: channelSnapshotStorage,
                    backupService: backupService,
                    settings: settings,
                    onImported: onImported,
                    issueBannerVisible: issueBannerVisible,
                    onDismissIssueBanner: onDismissIssueBanner,
                    onOpenRecovery: onOpenRecovery,
                    selectedChannel: selectedChannel,
                    onTap: onChannelSelected,
                    onDelete: onChannelRemoved,
                    pinnedEntries: pinnedEntries,
                    now: now,
                    onEditPinned: onEditPinned,
                    onTapPinned: onTapPinned,
                    onPinnedRefresh: onPinnedRefresh,
                    fabClearance: true,
                  ),
                ),
                Positioned(
                  right: kFloatingActionButtonMargin,
                  bottom:
                      kFloatingActionButtonMargin +
                      MediaQuery.paddingOf(context).bottom,
                  child: FloatingActionButton(
                    tooltip: l10n.addChannelTooltip,
                    onPressed: onAddChannel,
                    child: const Icon(Icons.add),
                  ),
                ),
              ],
            ),
          ),
          const VerticalDivider(width: 1),
          // Right panel: detail or placeholder
          Expanded(
            child: selectedChannel != null
                ? ChannelDetailScreen(
                    key: ValueKey(selectedChannel),
                    channel: selectedChannel!,
                    api: api,
                    settings: settings,
                    fieldSettingsStorage: fieldSettingsStorage,
                    pinnedFieldsStorage: pinnedFieldsStorage,
                    channelSnapshotStorage: channelSnapshotStorage,
                    existingChannels: switch (notifier.state) {
                      ChannelListLoaded(:final channels) => channels,
                      _ => const <Channel>[],
                    },
                    onChannelUpdated: notifier.updateChannel,
                    onChannelEdited: onChannelEdited,
                    onPinnedChanged: onPinnedChanged,
                  )
                : Center(
                    child: Text(
                      l10n.channelListSelectHint,
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

// ── Shared widgets ────────────────────────────────────────────────────────────

class _SettingsButton extends StatelessWidget {
  final ThingSpeakApi api;
  final SettingsNotifier settings;
  final ChannelListNotifier notifier;
  final ChannelStorage channelStorage;
  final FieldSettingsStorage fieldSettingsStorage;
  final PinnedFieldsStorage pinnedFieldsStorage;
  final ChannelSnapshotStorage channelSnapshotStorage;
  final BackupService backupService;
  final VoidCallback onImported;

  const _SettingsButton({
    required this.api,
    required this.settings,
    required this.notifier,
    required this.channelStorage,
    required this.fieldSettingsStorage,
    required this.pinnedFieldsStorage,
    required this.channelSnapshotStorage,
    required this.backupService,
    required this.onImported,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return IconButton(
      icon: const Icon(Icons.settings_outlined),
      tooltip: l10n.settingsTooltip,
      onPressed: () {
        final channels = switch (notifier.state) {
          ChannelListLoaded(:final channels) => channels,
          _ => const <Channel>[],
        };
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => SettingsScreen(
              api: api,
              settings: settings,
              channels: channels,
              channelStorage: channelStorage,
              fieldSettingsStorage: fieldSettingsStorage,
              pinnedFieldsStorage: pinnedFieldsStorage,
              channelSnapshotStorage: channelSnapshotStorage,
              backupService: backupService,
              onImported: onImported,
            ),
          ),
        );
      },
    );
  }
}

Future<bool?> _confirmDelete(BuildContext context, Channel channel) {
  final l10n = AppLocalizations.of(context)!;
  return showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(l10n.removeChannelTitle),
      content: Text(l10n.removeChannelText(channel.displayName)),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(l10n.labelCancel),
        ),
        TextButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(
            l10n.labelDelete,
            style: TextStyle(color: Theme.of(ctx).colorScheme.error),
          ),
        ),
      ],
    ),
  );
}

class _ChannelListBody extends StatelessWidget {
  final ChannelListNotifier notifier;
  final AppLocalizations l10n;
  final ChannelStorage channelStorage;
  final ChannelSnapshotStorage channelSnapshotStorage;
  final BackupService backupService;
  final SettingsNotifier settings;
  final VoidCallback onImported;
  final bool issueBannerVisible;
  final VoidCallback onDismissIssueBanner;
  final VoidCallback onOpenRecovery;
  final Channel? selectedChannel;
  final ValueChanged<Channel> onTap;
  final ValueChanged<Channel> onDelete;
  final List<PinnedEntry> pinnedEntries;
  final DateTime now;
  final VoidCallback onEditPinned;
  final ValueChanged<PinnedEntry> onTapPinned;
  final Future<void> Function() onPinnedRefresh;
  final bool fabClearance;

  const _ChannelListBody({
    required this.notifier,
    required this.l10n,
    required this.channelStorage,
    required this.channelSnapshotStorage,
    required this.backupService,
    required this.settings,
    required this.onImported,
    required this.issueBannerVisible,
    required this.onDismissIssueBanner,
    required this.onOpenRecovery,
    required this.onTap,
    required this.onDelete,
    required this.pinnedEntries,
    required this.now,
    required this.onEditPinned,
    required this.onTapPinned,
    required this.onPinnedRefresh,
    required this.fabClearance,
    this.selectedChannel,
  });

  @override
  Widget build(BuildContext context) {
    // The snapshot storage's own listenable wraps the notifier's — a
    // snapshot save (channel detail screen, pinned refresh) rebuilds the
    // rows without going through any navigation callback.
    return ListenableBuilder(
      listenable: channelSnapshotStorage,
      builder: (context, _) => ListenableBuilder(
        listenable: notifier,
        builder: (context, _) {
          final Widget body = MotionSwitcher(
            child: switch (notifier.state) {
              ChannelListLoading() => Center(
                key: const ValueKey('loading'),
                child: CircularProgressIndicator(
                  semanticsLabel: l10n.labelLoading,
                ),
              ),
              ChannelListError(:final message) => Center(
                key: const ValueKey('error'),
                child: Text(message),
              ),
              ChannelListCorrupted() => _CorruptedBody(
                key: const ValueKey('corrupted'),
                channelStorage: channelStorage,
                backupService: backupService,
                settings: settings,
                onChanged: onImported,
              ),
              ChannelListLoaded(:final channels) =>
                channels.isEmpty
                    ? Center(
                        key: const ValueKey('empty'),
                        child: Text(l10n.channelListEmpty),
                      )
                    : ReorderableListView.builder(
                        key: const ValueKey('loaded'),
                        padding: EdgeInsets.only(
                          bottom:
                              MediaQuery.paddingOf(context).bottom +
                              (fabClearance ? _kFabClearance : 0),
                        ),
                        header: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (pinnedEntries.isNotEmpty)
                              PinnedSection(
                                entries: pinnedEntries,
                                now: now,
                                onEdit: onEditPinned,
                                onTap: onTapPinned,
                              ),
                            SectionHeader(title: l10n.channelListSectionTitle),
                          ],
                        ),
                        // The default desktop handle is drawn on top of the
                        // tile's own trailing icon, so desktop and web showed
                        // two. The drag listeners are added by hand below.
                        buildDefaultDragHandles: false,
                        itemCount: channels.length,
                        onReorderItem: notifier.reorderChannels,
                        itemBuilder: (context, index) {
                          final channel = channels[index];
                          final dragsByHandle = _dragsByHandle(
                            Theme.of(context).platform,
                          );
                          final item = Dismissible(
                            key: ValueKey(channel),
                            direction: DismissDirection.endToStart,
                            confirmDismiss: (_) async {
                              if (await _confirmDelete(context, channel) ==
                                  true) {
                                onDelete(channel);
                              }
                              // The committed list removes the row. A failed save leaves it in place.
                              return false;
                            },
                            background: Container(
                              color: Theme.of(context).colorScheme.error,
                              alignment: Alignment.centerRight,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 20,
                              ),
                              child: ExcludeSemantics(
                                child: Icon(
                                  Icons.delete_outline,
                                  color: Theme.of(context).colorScheme.onError,
                                ),
                              ),
                            ),
                            child: Semantics(
                              customSemanticsActions: {
                                CustomSemanticsAction(
                                  label: l10n.channelListDeleteSemantics,
                                ): () async {
                                  if (await _confirmDelete(context, channel) ==
                                      true) {
                                    onDelete(channel);
                                  }
                                },
                              },
                              child: _ChannelTile(
                                index: index,
                                dragsByHandle: dragsByHandle,
                                channel: channel,
                                snapshot: channelSnapshotStorage.snapshotFor(
                                  channel,
                                ),
                                now: now,
                                isSelected: channel == selectedChannel,
                                onTap: () => onTap(channel),
                              ),
                            ),
                          );
                          // Same split as the default handles: desktop (and
                          // web on a desktop OS) drags from the handle right
                          // away, touch platforms long-press the whole row.
                          return dragsByHandle
                              ? item
                              : ReorderableDelayedDragStartListener(
                                  key: ValueKey(channel),
                                  index: index,
                                  child: item,
                                );
                        },
                      ),
            },
          );
          final content = pinnedEntries.isEmpty
              ? body
              : RefreshIndicator(
                  onRefresh: onPinnedRefresh,
                  semanticsLabel: l10n.pinnedSectionTitle,
                  child: body,
                );
          if (!issueBannerVisible) return content;
          return Column(
            children: [
              MaterialBanner(
                leading: ExcludeSemantics(
                  child: Icon(
                    Icons.warning_amber_rounded,
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
                content: Text(l10n.channelListIssueBannerText),
                actions: [
                  TextButton(
                    onPressed: onDismissIssueBanner,
                    child: Text(l10n.channelListIssueBannerDismiss),
                  ),
                  TextButton(
                    onPressed: onOpenRecovery,
                    child: Text(l10n.channelListIssueBannerAction),
                  ),
                ],
              ),
              Expanded(child: content),
            ],
          );
        },
      ),
    );
  }
}

/// Blocking body shown instead of the channel list when the saved channels
/// could not be read at all. The original data is kept (see [ChannelStorage]),
/// so this offers the same recovery actions as [RecoveryScreen] without
/// forcing a navigation away from the (still live) AppBar and FAB.
class _CorruptedBody extends StatelessWidget {
  final ChannelStorage channelStorage;
  final BackupService backupService;
  final SettingsNotifier settings;
  final VoidCallback onChanged;

  const _CorruptedBody({
    super.key,
    required this.channelStorage,
    required this.backupService,
    required this.settings,
    required this.onChanged,
  });

  Future<void> _import(BuildContext context) async {
    if (await runBackupImport(context, backupService, settings)) onChanged();
  }

  Future<void> _save(BuildContext context) async {
    final raw = channelStorage.corruptRaw;
    if (raw == null) return;
    await saveCorruptRaw(context, 'channels', raw);
  }

  Future<void> _discard(BuildContext context) async {
    final l10n = AppLocalizations.of(context)!;
    if (!await confirmDiscard(context, l10n.recoveryStoreChannels)) return;
    if (!context.mounted ||
        !await discardWithFeedback(context, channelStorage.discardCorrupt)) {
      return;
    }
    onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final errorColor = Theme.of(context).colorScheme.error;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ExcludeSemantics(
              child: Icon(
                Icons.warning_amber_rounded,
                size: 48,
                color: errorColor,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              l10n.channelListCorruptedTitle,
              style: Theme.of(context).textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(l10n.channelListCorruptedText, textAlign: TextAlign.center),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: () => _import(context),
              icon: const Icon(Icons.download_outlined),
              label: Text(l10n.recoveryImportBackup),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => _save(context),
              icon: const Icon(Icons.save_alt_outlined),
              label: Text(l10n.channelListCorruptedSave),
            ),
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: () => _discard(context),
              icon: Icon(Icons.delete_outline, color: errorColor),
              label: Text(
                l10n.channelListCorruptedDiscard,
                style: TextStyle(color: errorColor),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The newest reading time across [snapshot]'s valued fields, or null if it
/// has none — a snapshot can hold fields recovered without a value (see
/// [ChannelSnapshot.mergedWith]), which don't count towards freshness.
DateTime? _newestValueAt(ChannelSnapshot? snapshot) {
  DateTime? newest;
  for (final f in snapshot?.fields ?? const <FieldSnapshot>[]) {
    final at = f.valueAt;
    if (f.value == null || at == null) continue;
    if (newest == null || at.isAfter(newest)) newest = at;
  }
  return newest;
}

bool _dragsByHandle(TargetPlatform platform) => switch (platform) {
  TargetPlatform.linux ||
  TargetPlatform.windows ||
  TargetPlatform.macOS => true,
  TargetPlatform.android ||
  TargetPlatform.iOS ||
  TargetPlatform.fuchsia => false,
};

class _ChannelTile extends StatelessWidget {
  final int index;

  /// Whether the trailing icon starts a drag (desktop) rather than being
  /// decorative (touch, where the whole row is long-pressed instead).
  final bool dragsByHandle;
  final Channel channel;
  final ChannelSnapshot? snapshot;
  final DateTime now;
  final bool isSelected;
  final VoidCallback onTap;

  const _ChannelTile({
    required this.index,
    required this.dragsByHandle,
    required this.channel,
    required this.snapshot,
    required this.now,
    required this.onTap,
    this.isSelected = false,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final errorColor = Theme.of(context).colorScheme.error;
    final newestValueAt = _newestValueAt(snapshot);
    final hasDataLine = newestValueAt != null;
    final identityStyle = Theme.of(context).textTheme.bodySmall?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    final handle = ExcludeSemantics(
      child: Icon(
        Icons.drag_handle,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    );

    return MergeSemantics(
      child: ListTile(
        leading: Icon(
          channel.isPublic ? Icons.lock_open_outlined : Icons.lock_outline,
          semanticLabel: channel.isPublic
              ? l10n.channelListPublicSemantics
              : l10n.channelListPrivateSemantics,
        ),
        title: Text(channel.displayName),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (hasDataLine)
              Text(formatEntryAge(l10n, now.difference(newestValueAt))),
            Text('${channel.serverUrl} · ${channel.id}', style: identityStyle),
            if (channel.authError ||
                (!channel.isPublic && (channel.apiKey?.isEmpty ?? true)))
              Row(
                children: [
                  Icon(Icons.error_outline, size: 14, color: errorColor),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      !channel.isPublic && (channel.apiKey?.isEmpty ?? true)
                          ? l10n.importPreviewNeedsApiKey
                          : l10n.channelListAuthError,
                      style: TextStyle(color: errorColor),
                    ),
                  ),
                ],
              ),
          ],
        ),
        isThreeLine: hasDataLine || channel.authError,
        selected: isSelected,
        // ListTile.selected defaults its text/icon colour to colorScheme.primary
        // (brandGreen), which is only 2.43:1 on white — fails WCAG AA. Selection
        // is already conveyed by selectedTileColor, so keep the foreground plain.
        selectedColor: Theme.of(context).colorScheme.onSurface,
        selectedTileColor: Theme.of(
          context,
        ).colorScheme.secondaryContainer.withValues(alpha: 0.4),
        onTap: onTap,
        trailing: dragsByHandle
            ? ReorderableDragStartListener(
                index: index,
                child: MouseRegion(
                  cursor: SystemMouseCursors.grab,
                  child: handle,
                ),
              )
            : handle,
      ),
    );
  }
}
