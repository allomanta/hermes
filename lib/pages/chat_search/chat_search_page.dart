// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';

import 'package:hermes/pages/chat_search/chat_search_history.dart';
import 'package:hermes/pages/chat_search/chat_search_view.dart';
import 'package:hermes/utils/matrix_sdk_extensions/event_links_extension.dart';
import 'package:hermes/utils/matrix_sdk_extensions/event_video_extension.dart';
import 'package:hermes/utils/search_index/message_search_index.dart';
import 'package:hermes/utils/search_index/message_search_indexer.dart';
import 'package:hermes/widgets/matrix.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:provider/provider.dart';

class ChatSearchPage extends StatefulWidget {
  final String roomId;
  final int initialTab;
  const ChatSearchPage({required this.roomId, this.initialTab = 0, super.key});

  static const tabNames = [
    'messages',
    'gallery',
    'files',
    'links',
    'gifs',
    'stickers',
  ];

  @override
  ChatSearchController createState() => ChatSearchController();
}

class ChatSearchState {
  final List<Event> events = [];
  final eventIds = <String>{};
  ChatSearchHistory? history;
  int localOffset = 0;
  int indexOffset = 0;
  final indexedLinks = <String, List<({String url, String name})>>{};
  bool localLoaded = false;
  String? nextBatch;
  DateTime? searchedUntil;
  bool initialized = false;
  bool endReached = false;
  bool isLoading = false;
  bool hasError = false;
  final visitedCursors = <String>{};
  int generation = 0;
  Completer<void>? cancellation;

  void cancel() {
    generation++;
    if (cancellation?.isCompleted == false) cancellation!.complete();
    cancellation = null;
    isLoading = false;
  }
}

typedef _IndexPage = ({
  List<Event> events,
  List<MessageSearchLink> links,
  int count,
  bool hasMore,
  DateTime? searchedUntil,
});

class ChatSearchController extends State<ChatSearchPage>
    with SingleTickerProviderStateMixin {
  static const resultsPerPage = 20;
  static const maxRemotePages = 5;
  static const maxLocalPages = 20;
  static const maxSearchDuration = Duration(seconds: 30);
  Room? get room =>
      Matrix.of(context).client.getRoomById(RoomId(widget.roomId));

  final TextEditingController searchController = TextEditingController();
  late final TabController tabController;
  final searches = List.generate(
    ChatSearchPage.tabNames.length,
    (_) => ChatSearchState(),
  );
  String searchQuery = '';
  Timer? _debounce;
  ChatSearchHistory? _history;
  Room? _observedRoom;

  List<Event> get messages => searches[0].events;
  List<Event> get images => searches[1].events;
  List<Event> get files => searches[2].events;
  List<Event> get links => searches[3].events;
  List<Event> get gifs => searches[4].events;
  List<Event> get stickers => searches[5].events;

  static const searchableTabs = {0, 2, 3};

  void restartSearch({bool debounce = false}) {
    _debounce?.cancel();
    final query = searchController.text.trim();
    final tab = tabController.index;
    if (!searchableTabs.contains(tab)) return;
    if (query == searchQuery && searches[tab].initialized) return;
    setState(() {
      searchQuery = query;
      for (final index in searchableTabs) {
        searches[index].cancel();
        searches[index] = ChatSearchState();
      }
    });
    if (tab == 0 && query.isEmpty) return;
    if (debounce) {
      _debounce = Timer(const Duration(milliseconds: 300), () {
        if (!searches[tab].initialized) startSearch(tab);
      });
    } else {
      startSearch(tab);
    }
  }

  bool _isCurrent(
    int index,
    ChatSearchState state,
    Room searchRoom,
    int generation,
  ) =>
      mounted &&
      identical(searches[index], state) &&
      state.generation == generation &&
      identical(room, searchRoom);

  bool _hasIndex(Room room) =>
      MessageSearchIndex.forClient(room.client.clientName) != null;

  Object? autoLoadKey(int index) {
    final room = this.room;
    final state = searches[index];
    if (room == null ||
        !_hasIndex(room) ||
        !state.initialized ||
        state.localLoaded ||
        state.endReached ||
        state.hasError) {
      return null;
    }
    return state.indexOffset;
  }

  bool localExhausted(int index) {
    final room = this.room;
    final state = searches[index];
    return room != null &&
        _hasIndex(room) &&
        state.localLoaded &&
        !state.endReached;
  }

  void stopSearch(int index, {bool hasError = false}) {
    setState(() {
      searches[index].cancel();
      searches[index].hasError = hasError;
    });
  }

  void _appendResults(
    ChatSearchState state,
    Iterable<Event> events,
    int index,
    String query,
  ) {
    final words = query
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty);
    bool matches(String text) {
      final lower = text.toLowerCase();
      return words.every(lower.contains);
    }

    final stickerUrls = index == 5
        ? {for (final event in state.events) _stickerKey(event)}
        : const <String>{};
    _addResults(
      state,
      events.where((event) {
        if (event.redacted) return false;
        if (event.type == EventTypes.Sticker) {
          return index == 5 && stickerUrls.add(_stickerKey(event));
        }
        if (event.type != EventTypes.Message) return false;
        return switch (index) {
          0 => matches(event.plaintextBody),
          1 =>
            {
                  MessageTypes.Image,
                  MessageTypes.Video,
                }.contains(event.messageType) &&
                !event.isGif,
          4 => event.isGif,
          2 =>
            (event.messageType == MessageTypes.File ||
                    (event.messageType == MessageTypes.Audio &&
                        !event.content.containsKey(
                          'org.matrix.msc3245.voice',
                        ))) &&
                matches(
                  '${event.body} ${event.content.tryGet<String>('filename') ?? ''}',
                ),
          3 =>
            event.sharedLinks.isNotEmpty &&
                matches(
                  '${event.plaintextBody} ${event.sharedLinks.map((link) => '${link.url} ${link.name}').join(' ')}',
                ),
          _ => false,
        };
      }),
    );
  }

  static String _stickerKey(Event event) =>
      event.content.tryGet<String>('url') ??
      event.content.tryGetMap<String, Object?>('file')?.tryGet<String>('url') ??
      event.eventId;

  void _addResults(ChatSearchState state, Iterable<Event> events) {
    setState(() {
      state.events.addAll(
        events.where((event) => state.eventIds.add(event.eventId)),
      );
      state.events.sort((a, b) => b.originServerTs.compareTo(a.originServerTs));
    });
  }

  Future<_IndexPage> _loadIndexPage(
    MessageSearchIndex searchIndex,
    int tab,
    int offset,
    Room room,
    String query,
  ) async {
    const limit = resultsPerPage + 1;
    if (tab == 3) {
      final links = await searchIndex.links(
        roomId: room.id,
        query: query,
        offset: offset,
        limit: limit,
      );
      final page = links.take(resultsPerPage).toList();
      final eventIds = <String>{};
      return (
        events: [
          for (final link in page)
            if (eventIds.add(link.eventId))
              Event(
                content: {'msgtype': MessageTypes.Text, 'body': link.url},
                type: EventTypes.Message,
                eventId: EventId(link.eventId),
                senderId: UserId(link.sender),
                originServerTs: DateTime.fromMillisecondsSinceEpoch(
                  link.originServerTs,
                ),
                room: room,
              ),
        ],
        links: page,
        count: page.length,
        hasMore: links.length > resultsPerPage,
        searchedUntil: page.isEmpty
            ? null
            : DateTime.fromMillisecondsSinceEpoch(page.last.originServerTs),
      );
    }
    final hits = await switch (tab) {
      0 => searchIndex.search(
        query,
        roomId: room.id,
        offset: offset,
        limit: limit,
      ),
      1 || 4 => searchIndex.messagesOfType(
        {MessageTypes.Image, MessageTypes.Video},
        roomId: room.id,
        gifs: tab == 4,
        offset: offset,
        limit: limit,
      ),
      5 => searchIndex.messagesOfType(
        {MessageTypes.Sticker},
        roomId: room.id,
        distinctUrls: true,
        offset: offset,
        limit: limit,
      ),
      _ => searchIndex.messagesOfType(
        {MessageTypes.File, MessageTypes.Audio},
        roomId: room.id,
        includeVoice: false,
        query: query,
        offset: offset,
        limit: limit,
      ),
    };
    final page = hits.take(resultsPerPage).toList();
    return (
      events: [for (final hit in page) hit.toEvent(room)],
      links: const <MessageSearchLink>[],
      count: page.length,
      hasMore: hits.length > resultsPerPage,
      searchedUntil: page.isEmpty
          ? null
          : DateTime.fromMillisecondsSinceEpoch(page.last.originServerTs),
    );
  }

  Future<void> startSearch([int? tab]) async {
    final index = tab ?? tabController.index;
    final state = searches[index];
    final searchRoom = room;
    final query = searchQuery;
    if (searchRoom == null ||
        state.isLoading ||
        state.endReached ||
        (index == 0 && query.isEmpty)) {
      return;
    }
    setState(() {
      state.initialized = state.isLoading = true;
      state.hasError = false;
    });
    final generation = ++state.generation;
    final cancellation = state.cancellation = Completer<void>();
    final timeout = Timer(maxSearchDuration, () {
      if (_isCurrent(index, state, searchRoom, generation)) {
        stopSearch(index, hasError: true);
      }
    });
    final previousCount = state.events.length;
    try {
      if (state.history == null) {
        state.history = _history ??= ChatSearchHistory(searchRoom);
        state.nextBatch = state.history!.initialCursor;
      }
      final searchIndex = MessageSearchIndex.forClient(
        searchRoom.client.clientName,
      );
      if (searchIndex != null && !state.localLoaded) {
        final page = await Future.any<_IndexPage?>([
          _loadIndexPage(
            searchIndex,
            index,
            state.indexOffset,
            searchRoom,
            query,
          ),
          cancellation.future.then((_) => null),
        ]);
        if (page == null || !_isCurrent(index, state, searchRoom, generation)) {
          return;
        }
        state.indexOffset += page.count;
        state.localLoaded = !page.hasMore;
        state.endReached = state.localLoaded && state.nextBatch == null;
        state.searchedUntil = page.searchedUntil ?? state.searchedUntil;
        for (final link in page.links) {
          (state.indexedLinks[link.eventId] ??= []).add((
            url: link.url,
            name: link.name,
          ));
        }
        _addResults(state, page.events);
        return;
      }
      for (
        var page = 0;
        !state.localLoaded &&
            page < maxLocalPages &&
            state.events.length - previousCount < resultsPerPage;
        page++
      ) {
        final events = await Future.any<List<Event>>([
          state.history!.loadLocal(state.localOffset),
          cancellation.future.then((_) => <Event>[]),
        ]);
        if (!_isCurrent(index, state, searchRoom, generation)) return;
        state.localOffset += ChatSearchHistory.localBatchSize;
        state.localLoaded =
            events.isEmpty || events.last.type == EventTypes.RoomCreate;
        state.endReached =
            state.localLoaded &&
            (state.nextBatch == null ||
                events.lastOrNull?.type == EventTypes.RoomCreate);
        state.searchedUntil =
            events.lastOrNull?.originServerTs ?? state.searchedUntil;
        _appendResults(state, events, index, query);
        // Yield between cached batches so cancel and timeout timers can run.
        await Future<void>.delayed(Duration.zero);
        if (!_isCurrent(index, state, searchRoom, generation)) return;
      }
      if (!state.localLoaded || state.endReached) return;
      for (
        var page = 0;
        page < maxRemotePages &&
            !state.endReached &&
            state.events.length - previousCount < resultsPerPage;
        page++
      ) {
        final cursor = state.nextBatch!;
        final result = await Future.any<ChatSearchBatch>([
          state.history!.loadRemote(cursor),
          cancellation.future.then(
            (_) => (
              events: <Event>[],
              nextBatch: null,
              searchedUntil: null,
              hasUndecryptedEvents: false,
            ),
          ),
        ]);
        if (!_isCurrent(index, state, searchRoom, generation)) return;
        final indexer = MessageSearchIndexer.of(searchRoom.client);
        if (indexer != null) result.events.forEach(indexer.add);
        _appendResults(state, result.events, index, query);
        state.visitedCursors.add(cursor);
        final next = result.nextBatch;
        setState(() {
          state.searchedUntil = result.searchedUntil ?? state.searchedUntil;
          if (next != null && state.visitedCursors.contains(next)) {
            state.hasError = true;
          } else {
            state.nextBatch = next;
            state.endReached = next == null;
          }
        });
        if (state.hasError) {
          state.history!.invalidateRemote();
          break;
        }
      }
    } catch (e, s) {
      if (!_isCurrent(index, state, searchRoom, generation)) return;
      Logs().w('Unable to search chat history', e, s);
      setState(() => state.hasError = true);
    } finally {
      timeout.cancel();
      if (_isCurrent(index, state, searchRoom, generation)) {
        state.cancellation = null;
        setState(() => state.isLoading = false);
      }
    }
  }

  void _onTabChanged() {
    if (tabController.indexIsChanging) return;
    setState(() {});
    if (!searches[tabController.index].initialized) {
      startSearch();
    }
  }

  void _updateRoom(Room? current) {
    if (identical(current, _observedRoom)) return;
    _observedRoom = current;
    _debounce?.cancel();
    _history?.dispose();
    _history = null;
    for (var i = 0; i < searches.length; i++) {
      searches[i].cancel();
      searches[i] = ChatSearchState();
    }
    if (searchQuery.isNotEmpty || tabController.index != 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) startSearch();
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _updateRoom(
      Provider.of<MatrixState>(context).client.getRoomById(RoomId(widget.roomId)),
    );
  }

  @override
  void didUpdateWidget(covariant ChatSearchPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.roomId != widget.roomId) _updateRoom(room);
  }

  @override
  void initState() {
    super.initState();
    tabController = TabController(
      initialIndex: widget.initialTab,
      length: ChatSearchPage.tabNames.length,
      vsync: this,
    );
    tabController.addListener(_onTabChanged);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    for (final state in searches) {
      state.cancel();
    }
    _history?.dispose();
    tabController.removeListener(_onTabChanged);
    searchController.dispose();
    tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ChatSearchView(this);
}
