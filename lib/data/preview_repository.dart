import 'rpc_channel.dart';

/// Local URLs a running mission process announced (Desktop derives them from
/// the process logs).
class PreviewTarget {
  final String processId;
  final List<String> urls;
  const PreviewTarget({required this.processId, required this.urls});
  factory PreviewTarget.fromJson(Map<String, dynamic> json) => PreviewTarget(
    processId: '${json['processId'] ?? ''}',
    urls: (json['urls'] is List ? json['urls'] as List : const [])
        .whereType<String>()
        .toList(),
  );
}

/// A device-owned browser session on Desktop and the DataChannel streaming it.
class PreviewSessionInfo {
  final String sessionId, channel;
  const PreviewSessionInfo({required this.sessionId, required this.channel});
  factory PreviewSessionInfo.fromJson(Map<String, dynamic> json) =>
      PreviewSessionInfo(
        sessionId: '${json['sessionId'] ?? ''}',
        channel: '${json['channel'] ?? ''}',
      );
}

class PreviewException implements Exception {
  final int status;

  /// Stable Desktop code (`preview_limit`, `preview_target_gone`, …) or
  /// `offline` when the link is down.
  final String code;
  final String message;
  const PreviewException(this.status, this.code, this.message);
  bool get sessionGone =>
      code == 'preview_session_closed' || code == 'preview_target_gone';
  @override
  String toString() => message;
}

/// `/v1` preview routes over the mission RPC channel. Responses are never
/// cached: a preview is live state.
class PreviewRepository {
  final RpcChannel _rpc;
  PreviewRepository(this._rpc);

  String _project(String pid) => '/v1/projects/${Uri.encodeComponent(pid)}';

  Future<Map<String, dynamic>> _call(
    String method,
    String path, [
    Object? body,
  ]) async {
    final result = await _rpc.request(method, path, body: body);
    if (!result.ok) {
      final map = result.map;
      throw PreviewException(
        result.status,
        '${map['code'] ?? (result.status == 0 ? 'offline' : 'preview_failed')}',
        '${map['error'] ?? 'Desktop request failed (${result.status})'}',
      );
    }
    return result.map;
  }

  Future<List<PreviewTarget>> targets(String pid, String cid) async {
    final json = await _call(
      'GET',
      '${_project(pid)}/missions/${Uri.encodeComponent(cid)}/preview-targets',
    );
    final rows = json['targets'] is List ? json['targets'] as List : const [];
    return rows
        .whereType<Map<String, dynamic>>()
        .map(PreviewTarget.fromJson)
        .where((target) => target.urls.isNotEmpty)
        .toList();
  }

  Future<PreviewSessionInfo> open(
    String pid, {
    required String missionId,
    required String processId,
    required String url,
    required ({double width, double height, double deviceScaleFactor}) viewport,
  }) async => PreviewSessionInfo.fromJson(
    await _call('POST', '${_project(pid)}/preview-sessions', {
      'missionId': missionId,
      'processId': processId,
      'url': url,
      'viewport': {
        'width': viewport.width,
        'height': viewport.height,
        'deviceScaleFactor': viewport.deviceScaleFactor,
      },
    }),
  );

  Future<PreviewSessionInfo> attach(
    String pid,
    String sessionId,
  ) async => PreviewSessionInfo.fromJson(
    await _call(
      'POST',
      '${_project(pid)}/preview-sessions/${Uri.encodeComponent(sessionId)}/attach',
    ),
  );

  Future<void> close(String pid, String sessionId) => _call(
    'DELETE',
    '${_project(pid)}/preview-sessions/${Uri.encodeComponent(sessionId)}',
  );
}
