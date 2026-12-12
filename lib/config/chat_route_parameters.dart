import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

class ChatRouteParameters {
  const ChatRouteParameters._(this._query, this.roomId, this.onTop);

  static final _lastQuery = <String, Map<String, String>>{};

  final Map<String, String> _query;
  final String roomId;
  final bool onTop;

  factory ChatRouteParameters.of(GoRouterState state) {
    final pageKey = state.pageKey.value;
    final chatOnTop = state.topRoute?.path == ':roomid';
    final query = chatOnTop
        ? _lastQuery[pageKey] = state.uri.queryParameters
        : _lastQuery[pageKey] ?? const <String, String>{};
    return ChatRouteParameters._(
      query,
      state.pathParameters['roomid']!,
      chatOnTop,
    );
  }

  String? get eventId => _query['event'];
  String? get action => _query['action'];
  String? get body => onTop ? _query['body'] : null;
  String? get client => _query['client'];

  Key pageKey(String activeClientName) =>
      ValueKey('$roomId|${client ?? activeClientName}');
}
