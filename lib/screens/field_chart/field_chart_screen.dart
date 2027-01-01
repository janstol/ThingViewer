import 'dart:convert';
import 'dart:math' show max;

import 'package:clock/clock.dart';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../api/thingspeak_api.dart';
import '../api_error_message.dart';
import '../../export/csv_export.dart';
import '../../entry_age.dart';
import '../../l10n/app_localizations.dart';
import '../../models/channel.dart';
import '../../models/field.dart';
import '../../models/field_chart_settings.dart';
import '../../models/field_stats.dart';
import '../../models/range_preset.dart';
import '../../storage/field_settings_storage.dart';
import '../../storage/pinned_fields_storage.dart';
import '../../widgets/motion.dart';
import '../../widgets/scale_with_text.dart';
import '../field_settings/field_settings_screen.dart';
import '../settings/settings_notifier.dart';
import 'field_chart.dart';
import 'field_chart_notifier.dart';
import 'field_table.dart';
import 'filter_sheet.dart';
import 'range_selector.dart';
import '../../widgets/content_width.dart';

/// Least height for the chart or table at the default text size. It grows with the text. When the window leaves less than this, as on a small phone in landscape with large text, the whole body scrolls instead.
const _minContentHeight = 100.0;

class FieldChartScreen extends StatefulWidget {
  final Channel channel;
  final Field field;
  final ThingSpeakApi api;
  final SettingsNotifier settings;
  final FieldSettingsStorage fieldSettingsStorage;
  final PinnedFieldsStorage pinnedFieldsStorage;
  final VoidCallback? onPinnedChanged;
  // Field-label Hero flight tag from the row that opened this screen. Only
  // the channel detail screen's field rows pass one (see
  // FieldLabelHero) — left null for entries opened from the channel list's
  // pinned section, since that section and an embedded ChannelDetailScreen
  // can be co-mounted in the wide/tablet layout, and two Heroes sharing a
  // tag in one subtree is a hard assertion.
  final String? heroTag;

  const FieldChartScreen({
    super.key,
    required this.channel,
    required this.field,
    required this.api,
    required this.settings,
    required this.fieldSettingsStorage,
    required this.pinnedFieldsStorage,
    this.onPinnedChanged,
    this.heroTag,
  });

  @override
  State<FieldChartScreen> createState() => _FieldChartScreenState();
}

class _FieldChartScreenState extends State<FieldChartScreen> {
  late final FieldChartNotifier _notifier;
  late FieldChartSettings _chartSettings;
  late bool _pinned;
  bool _showTable = false;

  @override
  void initState() {
    super.initState();
    _chartSettings = widget.fieldSettingsStorage.settingsFor(
      widget.channel,
      widget.field.id,
    );
    final remembered = widget.channel.settings.rememberRange
        ? widget.settings.rememberedRange(widget.channel)
        : null;
    _notifier = FieldChartNotifier(
      widget.api,
      widget.channel,
      widget.field,
      initialPreset: remembered == null ? _defaultRange : remembered.preset,
      initialRange: remembered?.preset == null ? remembered?.range : null,
    );
    _pinned = widget.pinnedFieldsStorage.isPinned(
      widget.channel,
      widget.field.id,
    );
  }

  @override
  void dispose() {
    _notifier.dispose();
    super.dispose();
  }

  /// The field's own default range, else the channel's. Null leaves it to
  /// the notifier's built-in default.
  RangePreset? get _defaultRange =>
      _chartSettings.defaultRange ?? widget.channel.settings.defaultRange;

  /// Records the range the notifier just switched to. The notifier sets its
  /// range synchronously before fetching, so this can run right after the
  /// apply call without awaiting it.
  void _rememberRange() {
    if (!widget.channel.settings.rememberRange) return;
    widget.settings.recordRange(widget.channel, (
      preset: _notifier.activePreset,
      range: _notifier.range,
    ));
  }

  void _applyPreset(RangePreset preset) {
    _notifier.applyPreset(preset);
    _rememberRange();
  }

  void _showLastReading() {
    _notifier.showLastReading();
    _rememberRange();
  }

  Future<void> _togglePin() async {
    await widget.pinnedFieldsStorage.toggle(widget.channel, widget.field.id);
    if (!mounted) return;
    setState(() => _pinned = !_pinned);
    widget.onPinnedChanged?.call();
  }

  void _openSettings() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => FieldSettingsScreen(
          channel: widget.channel,
          field: widget.field,
          settings: _chartSettings,
          onChanged: (next) {
            widget.fieldSettingsStorage.save(
              widget.channel,
              widget.field.id,
              next,
            );
            final rangeChanged =
                next.defaultRange != _chartSettings.defaultRange;
            setState(() => _chartSettings = next);
            if (rangeChanged) _notifier.applyDefault(_defaultRange);
          },
        ),
      ),
    );
  }

  /// The series currently shown for [values] — delta-adjusted if
  /// [FieldChartSettings.showDelta] is on, unchanged otherwise. The single
  /// place that decision is made outside `FieldChart`'s own
  /// `_recomputeDisplayValues`, so CSV export and the stats bar can't drift
  /// from what the chart and table actually display.
  List<FieldValue> _seriesFor(List<FieldValue> values) =>
      _chartSettings.showDelta ? deltaValues(values) : values;

  /// The values currently shown in the table, delta-adjusted if
  /// [FieldChartSettings.showDelta] is on — the same series the table
  /// itself displays, just not reversed to newest-first. Null when there
  /// is nothing to export (loading, empty, or no cached data on error).
  List<FieldValue>? _exportableValues() {
    final values = switch (_notifier.state) {
      FieldChartLoaded(:final values) => values,
      FieldChartError(:final cachedValues) => cachedValues,
      FieldChartEmpty() => null,
      FieldChartLoading() => null,
    };
    if (values == null || values.isEmpty) return null;
    return _seriesFor(values);
  }

  Future<void> _exportCsv(BuildContext context) async {
    final values = _exportableValues();
    if (values == null) return;

    final mode = await showDialog<CsvExportMode>(
      context: context,
      builder: (_) => const _CsvExportDialog(),
    );
    if (mode == null || !context.mounted) return;

    final l10n = AppLocalizations.of(context)!;
    final csv = buildFieldCsv(
      values,
      mode: mode,
      formatTimestamp: widget.settings.formatDateTime,
      decimals: _chartSettings.decimals,
    );
    final bytes = Uint8List.fromList(utf8.encode(csv));
    final fileName =
        'thingviewer-${widget.channel.id}-field${widget.field.id}-'
        '${DateFormat('yyyy-MM-dd').format(clock.now())}.csv';

    final Uri? uri;
    try {
      uri = await FilePicker.saveFile(
        fileName: fileName,
        bytes: bytes,
        mimeType: 'text/csv',
      );
    } on PlatformException {
      if (!context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.backupErrorFilePicker)));
      return;
    }
    if (uri == null || !context.mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(l10n.csvExportSuccess)));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final chartTitle = _chartSettings.title ?? widget.field.displayLabel;
    // Skip the flight for a custom chart title: morphing one string into a
    // different one reads as a glitch, not a transition. The condition
    // lives only on this end deliberately — an orphaned source Hero with
    // no partner is harmless, so the two ends can never drift out of
    // agreement with each other.
    final heroTag = widget.heroTag;
    final title = heroTag != null && chartTitle == widget.field.displayLabel
        ? FieldLabelHero(
            tag: heroTag,
            label: chartTitle,
            style: theme.textTheme.titleLarge!.copyWith(
              color: theme.appBarTheme.foregroundColor,
            ),
          )
        : Text(chartTitle);
    return Scaffold(
      appBar: AppBar(
        title: title,
        actions: [
          IconButton(
            icon: Icon(_pinned ? Icons.push_pin : Icons.push_pin_outlined),
            tooltip: _pinned ? l10n.unpinFieldTooltip : l10n.pinFieldTooltip,
            onPressed: _togglePin,
          ),
          IconButton(
            icon: Icon(_showTable ? Icons.show_chart : Icons.table_rows),
            tooltip: _showTable
                ? l10n.fieldChartTooltip
                : l10n.fieldTableTooltip,
            onPressed: () => setState(() => _showTable = !_showTable),
          ),
          if (_showTable)
            IconButton(
              icon: const Icon(Icons.download_outlined),
              tooltip: l10n.csvExportTooltip,
              onPressed: () => _exportCsv(context),
            ),
          IconButton(
            icon: const Icon(Icons.tune),
            tooltip: l10n.fieldSettingsTooltip,
            onPressed: _openSettings,
          ),
        ],
      ),
      // The chart's time axis is the bottom-most content, so the body has to clear the system navigation bar (three-button mode especially) itself.
      body: SafeArea(
        top: false,
        child: ListenableBuilder(
          listenable: _notifier,
          builder: (context, _) => CustomScrollView(
            // The table's list and scrollbar use the primary controller.
            primary: false,
            slivers: [
              SliverToBoxAdapter(
                child: RangeSelector(
                  range: _notifier.range,
                  activePreset: _notifier.activePreset,
                  settings: widget.settings,
                  onPreset: _applyPreset,
                  onCustom: () => _showFilterSheet(context),
                ),
              ),
              SliverToBoxAdapter(child: _buildStats(l10n)),
              SliverLayoutBuilder(
                builder: (context, constraints) {
                  // An error message takes up to half of the area below a cached chart.
                  final minHeight = scaleWithText(
                    context,
                    _notifier.state is FieldChartError
                        ? _minContentHeight * 2
                        : _minContentHeight,
                    fontSize: 14,
                  );
                  // Rounded down so that a body that fits never becomes scrollable by a rounding error.
                  final remaining =
                      (constraints.viewportMainAxisExtent -
                              constraints.precedingScrollExtent)
                          .floorToDouble();
                  return SliverToBoxAdapter(
                    child: SizedBox(
                      height: max(remaining, minHeight),
                      child: _buildBody(context, l10n, chartTitle),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Stats bar and truncation warning for the values on screen, empty while there are none.
  Widget _buildStats(AppLocalizations l10n) {
    final (values, truncated) = switch (_notifier.state) {
      FieldChartLoaded(:final values, :final truncated) => (values, truncated),
      FieldChartError(:final cachedValues) => (cachedValues, false),
      FieldChartEmpty() || FieldChartLoading() => (const <FieldValue>[], false),
    };
    if (values.isEmpty) return const SizedBox.shrink();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: _StatsBar(
            count: values.length,
            stats: computeFieldStats(_seriesFor(values)),
            chartSettings: _chartSettings,
          ),
        ),
        if (truncated)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Text(
              l10n.fieldChartTruncated,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Theme.of(context).colorScheme.error,
                fontSize: 12,
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildBody(
    BuildContext context,
    AppLocalizations l10n,
    String chartTitle,
  ) {
    return MotionSwitcher(
      child: switch (_notifier.state) {
        FieldChartLoading() => Center(
          key: const ValueKey('loading'),
          child: CircularProgressIndicator(semanticsLabel: l10n.labelLoading),
        ),
        FieldChartEmpty(:final range) => _EmptyState(
          key: const ValueKey('empty'),
          range: range,
          lastReading: _notifier.lastReading,
          onShowLastReading: _showLastReading,
        ),
        FieldChartError(
          :final cachedValues,
          :final errorCode,
          :final serverMessage,
        ) =>
          LayoutBuilder(
            key: const ValueKey('error'),
            builder: (context, constraints) {
              final l10n = AppLocalizations.of(context)!;
              final message = apiErrorMessage(
                context,
                widget.channel,
                errorCode,
                serverMessage: serverMessage,
              );
              final failure = SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      message,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                    TextButton(
                      onPressed: _notifier.retry,
                      child: Text(l10n.retry),
                    ),
                  ],
                ),
              );
              if (cachedValues.isEmpty) return Center(child: failure);
              return Column(
                children: [
                  Expanded(
                    child: MotionSwitcher(
                      child: _showTable
                          ? ContentWidth(
                              key: const ValueKey('table'),
                              child: FieldTable(
                                values: cachedValues,
                                settings: widget.settings,
                                chartSettings: _chartSettings,
                              ),
                            )
                          : FieldChart(
                              key: const ValueKey('chart'),
                              values: cachedValues,
                              invalidAt: const [],
                              settings: widget.settings,
                              chartSettings: _chartSettings,
                              title: chartTitle,
                            ),
                    ),
                  ),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: constraints.maxHeight / 2,
                    ),
                    child: failure,
                  ),
                ],
              );
            },
          ),
        FieldChartLoaded(:final values, :final invalidAt) => MotionSwitcher(
          key: const ValueKey('loaded'),
          child: _showTable
              ? ContentWidth(
                  key: const ValueKey('table'),
                  child: FieldTable(
                    values: values,
                    settings: widget.settings,
                    chartSettings: _chartSettings,
                  ),
                )
              : FieldChart(
                  key: const ValueKey('chart'),
                  values: values,
                  invalidAt: invalidAt,
                  settings: widget.settings,
                  chartSettings: _chartSettings,
                  title: chartTitle,
                ),
        ),
      },
    );
  }

  Future<void> _showFilterSheet(BuildContext context) async {
    final range = await showModalBottomSheet<DateTimeRange>(
      context: context,
      // Large text sizes can push the sheet past the default 9/16 height
      // cap, clipping Cancel/Apply.
      isScrollControlled: true,
      builder: (context) =>
          FilterSheet(initialRange: _notifier.range, settings: widget.settings),
    );

    if (range != null) {
      _notifier.applyFilter(range);
      _rememberRange();
    }
  }
}

/// Empty-window message. When the field's newest reading is older than the
/// window (it stopped reporting), says how long ago that was and offers a
/// way to it, instead of leaving the user to guess a wider range.
class _EmptyState extends StatelessWidget {
  final DateTimeRange range;
  final DateTime? lastReading;
  final VoidCallback onShowLastReading;

  const _EmptyState({
    super.key,
    required this.range,
    required this.lastReading,
    required this.onShowLastReading,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final lastReading = this.lastReading;
    final stale = lastReading != null && lastReading.isBefore(range.start);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(l10n.fieldChartNoValues, textAlign: TextAlign.center),
            if (stale) ...[
              const SizedBox(height: 4),
              Text(
                l10n.fieldChartLastReading(
                  formatEntryAge(l10n, clock.now().difference(lastReading)),
                ),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: onShowLastReading,
                child: Text(l10n.fieldChartShowLastReading),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Aggregate stats strip shown above the chart/table content (and above the
/// truncation warning, when present). [stats] is computed over the series
/// currently on screen — the delta series when
/// [FieldChartSettings.showDelta] is on, same as the chart and table — so a
/// sum over a counter field reads as "pulses in this window" rather than the
/// raw counter total. [count] stays the raw number of readings loaded,
/// unaffected by [FieldChartSettings.showDelta], matching what this row
/// replaced, and is always shown — only the sum/average/min/max entries are
/// individually toggleable, via [FieldChartSettings.showSum] and friends.
///
/// In auto mode ([FieldChartSettings.decimals] unset), min/max always carry
/// the field's real reading precision — sum, being just an addition of the
/// same readings, naturally shares it too, but average is a division and
/// almost never terminates that early. Left to trim independently (as
/// [formatFieldValue] does everywhere else), the average reads as
/// oddly over-precise next to the rest of the row, so this widget rounds
/// the whole row to whatever min/max need instead of trimming each entry on
/// its own. A fixed [FieldChartSettings.decimals] override already forces
/// one shared count for every entry, so this only applies in auto mode.
///
/// "Avg"/"Min"/"Max" are compact abbreviations kept short so the row fits
/// several entries per line — fine to read, but with no guaranteed TTS
/// pronunciation. Each entry that abbreviates carries its own spoken label
/// ("Average"/"Minimum"/"Maximum") via `Semantics.excludeSemantics`, the
/// same visible-vs-spoken split `FieldChart` already uses for its own summary.
///
/// Uses [Wrap] rather than a fixed-width [Row] so the strip doesn't clip at
/// large system text sizes — it wraps onto more lines instead. Each
/// label/value pair is a single [Text], wrapped in [MergeSemantics] so it
/// announces as one node.
class _StatsBar extends StatelessWidget {
  final int count;
  final FieldStats? stats;
  final FieldChartSettings chartSettings;

  const _StatsBar({
    required this.count,
    required this.stats,
    required this.chartSettings,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final style = Theme.of(context).textTheme.bodySmall;
    final stats = this.stats;
    final rowDecimals = stats == null
        ? chartSettings.decimals
        : sharedDecimals(stats, chartSettings.decimals);
    String valueText(double value) =>
        formatFieldValue(value, decimals: rowDecimals);

    Widget entry(String text, {String? spokenLabel}) => Semantics(
      label: spokenLabel ?? text,
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Text(text, style: style),
      ),
    );

    return Wrap(
      alignment: WrapAlignment.center,
      runSpacing: 2,
      children: [
        entry(l10n.fieldChartShowingValues(count)),
        if (stats != null) ...[
          if (chartSettings.showSum)
            entry('${l10n.fieldChartStatSum} ${valueText(stats.sum)}'),
          if (chartSettings.showAverage)
            entry(
              '${l10n.fieldChartStatAverage} ${valueText(stats.average)}',
              spokenLabel:
                  '${l10n.fieldChartStatAverageSpoken} ${valueText(stats.average)}',
            ),
          if (chartSettings.showMin)
            entry(
              '${l10n.fieldChartStatMin} ${valueText(stats.min)}',
              spokenLabel:
                  '${l10n.fieldChartStatMinSpoken} ${valueText(stats.min)}',
            ),
          if (chartSettings.showMax)
            entry(
              '${l10n.fieldChartStatMax} ${valueText(stats.max)}',
              spokenLabel:
                  '${l10n.fieldChartStatMaxSpoken} ${valueText(stats.max)}',
            ),
        ],
      ],
    );
  }
}

class _CsvExportDialog extends StatefulWidget {
  const _CsvExportDialog();

  @override
  State<_CsvExportDialog> createState() => _CsvExportDialogState();
}

class _CsvExportDialogState extends State<_CsvExportDialog> {
  CsvExportMode _selected = CsvExportMode.raw;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return AlertDialog(
      title: Text(l10n.csvExportTitle),
      content: SingleChildScrollView(
        child: RadioGroup<CsvExportMode>(
          groupValue: _selected,
          onChanged: (v) => setState(() => _selected = v!),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              RadioListTile<CsvExportMode>(
                value: CsvExportMode.raw,
                title: Text(l10n.csvExportModeRaw),
                subtitle: Text(l10n.csvExportModeRawSubtitle),
              ),
              RadioListTile<CsvExportMode>(
                value: CsvExportMode.formatted,
                title: Text(l10n.csvExportModeFormatted),
                subtitle: Text(l10n.csvExportModeFormattedSubtitle),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.labelCancel),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, _selected),
          child: Text(l10n.csvExportAction),
        ),
      ],
    );
  }
}
