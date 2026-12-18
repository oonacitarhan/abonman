import 'dart:convert';

import 'package:http/http.dart';

import 'core.dart' show Json;

/// The players the signed-in account has blocked. Only their name, username
/// and photo are hidden; squads, queues and statistics stay as they are.
final blocks = BlockList();

class BlockList {
  static const label = 'Engellenen oyuncu';
  static const _logEntry = 'Engellediğin bir oyuncuyla ilgili kadro hareketi.';

  List<Json> _people = const [];
  Set<String> _ids = const {};

  /// Changes whenever the list does, so loaded pages know they are stale.
  int revision = 0;

  /// Rows of rpc_get_blocked_users: blocked_id, blocked_name, member_ids.
  List<Json> get people => _people;
  bool get isEmpty => _ids.isEmpty;
  bool contains(Object? id) => _ids.contains(id);

  void replace(List<dynamic> rows) {
    if (jsonEncode(rows) == jsonEncode(_people)) return;
    _people = rows.cast<Json>();
    _ids = {
      for (final row in _people) ...[
        row['blocked_id'] as String,
        ...(row['member_ids'] as List).cast<String>(),
      ],
    };
    revision++;
  }

  /// Returns [data] with every blocked player's name and photo hidden. Each
  /// name in a response sits next to the player's ID, or in an embedded
  /// group_members/profiles row below it.
  Object? hide(Object? data, {bool blocked = false}) {
    if (data is List) return [for (final item in data) hide(item)];
    if (data is! Json) return data;
    final hidden =
        blocked ||
        contains(data['id']) ||
        contains(data['member_id']) ||
        contains(data['user_id']);
    return <String, dynamic>{
      for (final MapEntry(:key, :value) in data.entries)
        key: switch (key) {
          'display_name' when hidden => label,
          'username' || 'avatar_url' when hidden => null,
          'member_a_name' when contains(data['member_a_id']) => label,
          'member_b_name' when contains(data['member_b_id']) => label,
          'promoted_display_name' when contains(data['promoted_member_id']) =>
            label,
          'message_tr' => _hideInLog(data),
          'group_members' || 'profiles' => hide(value, blocked: hidden),
          _ => hide(value),
        },
    };
  }

  // Log sentences contain the name at the time of the event. If the player has
  // been renamed since, the whole sentence is replaced.
  String _hideInLog(Json log) {
    final message = log['message_tr'] as String;
    final metadata = log['metadata'];
    final involved = {
      log['actor_member_id'],
      log['target_member_id'],
      if (metadata is Map) ...metadata.values,
    };
    if (!involved.any(contains)) return message;
    var text = message;
    for (final person in _people) {
      final ids = person['member_ids'] as List;
      final name = person['blocked_name'] as String;
      if (ids.any(involved.contains) && name.isNotEmpty) {
        text = text.replaceAll(name, label);
      }
    }
    return text == message ? _logEntry : text;
  }
}

/// Applies [blocks] to every database response, so no screen has to remember
/// to hide a blocked player.
class BlockClient extends BaseClient {
  BlockClient(this._inner);
  final Client _inner;

  @override
  Future<StreamedResponse> send(BaseRequest request) async {
    final response = await _inner.send(request);
    if (blocks.isEmpty ||
        !request.url.path.startsWith('/rest/v1/') ||
        response.headers['content-type']?.contains('json') != true) {
      return response;
    }
    var bytes = await response.stream.toBytes();
    if (bytes.isNotEmpty) {
      bytes = utf8.encode(
        jsonEncode(blocks.hide(jsonDecode(utf8.decode(bytes)))),
      );
    }
    return StreamedResponse(
      Stream.value(bytes),
      response.statusCode,
      contentLength: bytes.length,
      request: response.request,
      headers: {...response.headers}..remove('content-length'),
      isRedirect: response.isRedirect,
      persistentConnection: response.persistentConnection,
      reasonPhrase: response.reasonPhrase,
    );
  }

  @override
  void close() => _inner.close();
}
