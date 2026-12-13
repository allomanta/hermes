// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';

import 'package:hermes/l10n/l10n.dart';
import 'package:hermes/pages/chat_search/chat_search_message_tab.dart';
import 'package:hermes/pages/chat_search/search_footer.dart';
import 'package:hermes/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:hermes/utils/search_index/message_search_index.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

class ChatListMessageSearch extends StatefulWidget {
  final Client client;
  final String query;

  const ChatListMessageSearch({
    required this.client,
    required this.query,
    super.key,
  });

  @override
  State<ChatListMessageSearch> createState() => _ChatListMessageSearchState();
}

class _ChatListMessageSearchState extends State<ChatListMessageSearch> {
  static const _pageSize = 50;

  Timer? _debounce;
  int _generation = 0;
  int _visibleCount = _pageSize;
  ({int ts, int id})? _cursor;
  List<Event> _events = [];
  bool _hasMore = false;
  bool _isLoading = false;
  bool _failed = false;

  MessageSearchIndex? get _index =>
      MessageSearchIndex.forClient(widget.client.clientName);

  void _restartSearch() {
    _debounce?.cancel();
    final generation = ++_generation;
    setState(() {
      _events = [];
      _hasMore = false;
      _visibleCount = _pageSize;
      _cursor = null;
      _failed = false;
      _isLoading = widget.query.trim().isNotEmpty;
    });
    if (!_isLoading) return;
    _debounce = Timer(
      Duration(milliseconds: _index == null ? 300 : 150),
      () => _search(generation),
    );
  }

  Future<void> _search(int generation) async {
    final index = _index;
    if (index == null) return _scanStoredEvents(generation);
    final client = widget.client;
    try {
      final hits = await index.search(
        widget.query,
        limit: _pageSize + 1,
        after: _cursor,
      );
      if (!mounted || generation != _generation) return;
      final page = hits.take(_pageSize).toList();
      final seen = {
        for (final event in _events) (event.room.id, event.eventId),
      };
      final events = <Event>[
        for (final hit in page)
          if (client.getRoomById(RoomId(hit.roomId)) case final room?
              when !room.isSpace &&
                  room.membership == Membership.join &&
                  seen.add((RoomId(hit.roomId), EventId(hit.eventId))))
            hit.toEvent(room),
      ];
      setState(() {
        if (page.isNotEmpty) {
          _cursor = (ts: page.last.originServerTs, id: page.last.id);
        }
        _events = [..._events, ...events];
        _hasMore = hits.length > _pageSize;
        _isLoading = false;
      });
    } catch (e, s) {
      if (!mounted || generation != _generation) return;
      Logs().w('Unable to search the message index', e, s);
      setState(() {
        _isLoading = false;
        _failed = true;
      });
    }
  }

  void _showMore() {
    if (_index == null) {
      setState(() {
        _visibleCount += _pageSize;
        _hasMore = _events.length > _visibleCount;
      });
      return;
    }
    setState(() => _isLoading = true);
    _search(_generation);
  }

  Future<void> _scanStoredEvents(int generation) async {
    final client = widget.client;
    final query = widget.query.trim().toLowerCase();
    final events = <Event>[];
    final eventIds = <(String, String)>{};
    final rooms = client.rooms
        .where((room) => !room.isSpace && room.membership == Membership.join)
        .toList();
    try {
      for (final room in rooms) {
        var start = 0;
        while (true) {
          // searchEvents also downloads history. Only read the local timeline.
          final page = await client.database.getEventList(
            room,
            start: start,
            limit: 500,
          );
          if (!mounted || generation != _generation) return;
          if (page.isEmpty) break;
          start += 500;
          events.addAll(
            page.where(
              (event) =>
                  event.type == EventTypes.Message &&
                  !event.redacted &&
                  event.plaintextBody.toLowerCase().contains(query) &&
                  eventIds.add((room.id, event.eventId)),
            ),
          );
        }
      }
      events.sort((a, b) => b.originServerTs.compareTo(a.originServerTs));
      if (!mounted || generation != _generation) return;
      setState(() {
        _events = events;
        _hasMore = events.length > _visibleCount;
        _isLoading = false;
      });
    } catch (e, s) {
      if (!mounted || generation != _generation) return;
      Logs().w('Unable to search local messages', e, s);
      setState(() {
        _isLoading = false;
        _failed = true;
      });
    }
  }

  @override
  void initState() {
    super.initState();
    _restartSearch();
  }

  @override
  void didUpdateWidget(covariant ChatListMessageSearch oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.client, widget.client) ||
        oldWidget.query != widget.query) {
      _restartSearch();
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _generation++;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final theme = Theme.of(context);
    final count = _index != null || _events.length < _visibleCount
        ? _events.length
        : _visibleCount;
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Text(l10n.messages, style: theme.textTheme.titleSmall),
          ),
        ),
        SliverList.builder(
          itemCount: count + 1,
          itemBuilder: (context, i) {
            if (i == count) {
              if (_hasMore && !_failed) {
                return LoadMoreTrigger(
                  key: ValueKey(count),
                  onLoadMore: _isLoading ? null : _showMore,
                );
              }
              return Padding(
                padding: const EdgeInsets.all(16),
                child: Center(
                  child: _isLoading
                      ? const CircularProgressIndicator.adaptive()
                      : _failed
                      ? Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(l10n.oopsSomethingWentWrong),
                            TextButton(
                              onPressed: _restartSearch,
                              child: Text(l10n.tryAgain),
                            ),
                          ],
                        )
                      : _events.isEmpty
                      ? Text(l10n.nothingFound)
                      : const SizedBox.shrink(),
                ),
              );
            }
            final event = _events[i];
            final sender = event.senderFromMemoryOrFallback;
            return MessageSearchResultListTile(
              sender: sender,
              displayname: sender.calcDisplayname(i18n: MatrixLocals(l10n)),
              event: event,
              room: event.room,
              showRoomName: true,
            );
          },
        ),
      ],
    );
  }
}
