import 'dart:convert';

class MissionPart {
  final String kind, text;
  final int proposalIndex;
  final Map<String, dynamic> data;
  const MissionPart(
    this.kind, {
    this.text = '',
    this.data = const {},
    this.proposalIndex = 0,
  });
}

String cardString(dynamic value) => value is String ? value : '';
List<String> cardStrings(dynamic value) =>
    value is List ? value.whereType<String>().toList() : [];

String? _shape(dynamic v) {
  if (v is! Map<String, dynamic>) return null;
  // Same order as Desktop's agent-fence-promotion.ts.
  if (v['project'] is Map && v['repositories'] is List && !v.containsKey('ticketIds')) {
    return 'workspace-plan';
  }
  if (v['specs'] is List && v['at'] is String) return 'schedule-plan';
  return null;
}

bool _valid(String kind, Map<String, dynamic> v) => switch (kind) {
  'workspace-plan' => v['project'] is Map && v['repositories'] is List,
  'schedule-plan' => v['specs'] is List,
  _ => false,
};

/// Fences are scanned as Markdown blocks, so quoted/long code examples are not
/// accidentally promoted. Generic JSON is promoted only for a recognized shape.
List<MissionPart> parseMissionProtocol(String content, {bool live = false}) {
  final parts = <MissionPart>[];
  final lines = content.split('\n');
  final prose = <String>[];
  void flush() {
    if (prose.join('\n').trim().isNotEmpty) {
      parts.add(MissionPart('markdown', text: prose.join('\n')));
    }
    prose.clear();
  }

  for (var i = 0; i < lines.length; i++) {
    final opening = RegExp(
      r'^ {0,3}(`{3,}|~{3,})([^\s]*)\s*$',
    ).firstMatch(lines[i]);
    if (opening == null) {
      prose.add(lines[i]);
      continue;
    }
    final marker = opening[1]!, tag = opening[2]!;
    var end = i + 1;
    final close = RegExp(
      '^ {0,3}${RegExp.escape(marker[0])}{${marker.length},}\\s*\$',
    );
    while (end < lines.length && !close.hasMatch(lines[end])) {
      end++;
    }
    final closed = end < lines.length;
    final body = lines.sublist(i + 1, end).join('\n');
    final explicit = tag == 'workspace-plan' || tag == 'schedule-plan';
    final generic = ['', 'json', 'jsonc', 'JSON'].contains(tag);
    dynamic decoded;
    if (marker == '```' && (explicit || generic)) {
      try {
        decoded = jsonDecode(body);
      } catch (_) {
        /* Streaming or malformed. */
      }
    }
    final kind = marker == '```'
        ? (explicit
              ? tag
              : generic
              ? _shape(decoded)
              : null)
        : null;
    // While a generic protocol payload streams, only suppress it once its
    // distinctive root keys are visible; ordinary code remains ordinary code.
    final likely =
        marker == '```' &&
        generic &&
        RegExp(r'"(project|repositories|specs)"\s*:').hasMatch(body);
    if (kind != null || (!closed && live && likely)) {
      flush();
      if (!closed && live) {
        parts.add(const MissionPart('pending'));
      } else if (kind != null &&
          decoded is Map<String, dynamic> &&
          _valid(kind, decoded)) {
        // The block of a workspace is a snapshot; Desktop uses the last valid. Of what is left for an hour, each stands by itself.
        if (kind == 'workspace-plan') parts.removeWhere((part) => part.kind == kind);
        parts.add(MissionPart(kind, data: decoded));
      } else {
        parts.add(MissionPart('invalid', text: body, data: {'of': kind}));
      }
    } else {
      prose.addAll(lines.sublist(i, closed ? end + 1 : end));
    }
    i = end;
  }
  flush();
  return numbered(parts);
}

/// Each proposal to leave Specs for an hour with its number in the message, as Desktop counts them: one that cannot be read has its own.
List<MissionPart> numbered(List<MissionPart> parts) {
  var at = -1;
  return [
    for (final part in parts)
      // The same one while its number is: what is drawn of it is not made again.
      if ((part.kind != 'schedule-plan' && part.data['of'] != 'schedule-plan') || part.proposalIndex == ++at) part else MissionPart(part.kind, text: part.text, data: part.data, proposalIndex: at),
  ];
}

/// The live text to show after a fresh snapshot: [sinceRequest] holds the
/// stream deltas received while the snapshot was being fetched; any prefix of
/// it that [snapshotText] already ends with is dropped, so a delta is never
/// shown twice and one emitted after the snapshot is never lost.
String liveTextAfterSnapshot(String snapshotText, String sinceRequest) {
  for (var k = sinceRequest.length; k > 0; k--) {
    if (snapshotText.endsWith(sinceRequest.substring(0, k))) {
      return sinceRequest.substring(k);
    }
  }
  return sinceRequest;
}
