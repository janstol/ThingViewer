import 'package:material_ui/material_ui.dart';

import '../../models/channel.dart';
import '../../storage/channel_storage.dart';
import '../../storage/storage_recovery.dart';

sealed class ChannelListState {}

class ChannelListLoading extends ChannelListState {}

class ChannelListLoaded extends ChannelListState {
  final List<Channel> channels;

  /// Set when the channel list itself was only partially readable — some
  /// entries were dropped. `null` means a fully clean read.
  final StorageIssue? issue;

  ChannelListLoaded(this.channels, {this.issue});
}

/// The stored channel list could not be decoded at all — as opposed to
/// [ChannelListLoaded], which covers both a clean read and a partial salvage.
class ChannelListCorrupted extends ChannelListState {
  final StorageIssue issue;
  ChannelListCorrupted(this.issue);
}

class ChannelListError extends ChannelListState {
  final String message;
  ChannelListError(this.message);
}

class ChannelListNotifier extends ChangeNotifier {
  final ChannelStorage _storage;

  ChannelListState _state = ChannelListLoading();
  ChannelListState get state => _state;

  List<Channel> _channels = [];
  StorageIssue? _issue;

  final void Function(Object error)? onFailure;
  bool _disposed = false;

  ChannelListNotifier(this._storage, {this.onFailure}) {
    _loadChannels();
  }

  /// Re-reads the channel list from storage, e.g. after a backup restore.
  void reload() => _loadChannels();

  void _loadChannels() {
    try {
      final outcome = _storage.load();
      _channels = outcome.value;
      _issue = outcome.issue;
      _state = _issue?.total == true
          ? ChannelListCorrupted(_issue!)
          : ChannelListLoaded(List.unmodifiable(_channels), issue: _issue);
    } catch (e) {
      _state = ChannelListError(e.toString());
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  Future<bool> _save(
    List<Channel> Function(List<Channel>) change, {
    Set<String> dependentKeys = const {},
    Future<void> Function()? write,
    void Function()? reload,
  }) async {
    try {
      await _storage.mutate(
        change,
        dependentKeys: dependentKeys,
        write: write,
        reload: reload,
      );
    } catch (error) {
      if (!_disposed) onFailure?.call(error);
      return false;
    }
    if (!_disposed) _loadChannels();
    return true;
  }

  Future<bool> addChannel(Channel channel) =>
      _save((rows) => rows..add(channel));

  Future<bool> removeChannel(
    Channel channel, {
    Future<void> Function()? write,
    void Function()? reload,
  }) => _save(
    (rows) => rows..remove(channel),
    dependentKeys: {'channelSnapshots'},
    write: write,
    reload: reload,
  );

  Future<bool> updateChannel(Channel channel) => _save((rows) {
    final index = rows.indexOf(channel);
    if (index >= 0) {
      final current = rows[index];
      if (current.isPublic == channel.isPublic &&
          current.apiKey == channel.apiKey) {
        rows[index] = channel;
      }
    }
    return rows;
  });

  Future<bool> replaceChannel(
    Channel original,
    Channel updated, {
    Future<void> Function()? write,
    void Function()? reload,
  }) => _save(
    (rows) {
      final index = rows.indexOf(original);
      if (index < 0 ||
          rows[index].apiKey != original.apiKey ||
          rows[index].isPublic != original.isPublic) {
        throw StateError('Stale channel edit');
      }
      rows[index] = updated;
      return rows;
    },
    dependentKeys: const {
      'channelSnapshots',
      'fieldChartSettings',
      'pinnedFields',
      'startChannelId',
      'startChannelServerUrl',
    },
    write: write,
    reload: reload,
  );

  Future<bool> reorderChannels(int oldIndex, int newIndex) {
    final channel = _channels[oldIndex];
    return _save((rows) {
      final index = rows.indexOf(channel);
      if (index >= 0) {
        final moved = rows.removeAt(index);
        rows.insert(newIndex.clamp(0, rows.length), moved);
      }
      return rows;
    });
  }
}
