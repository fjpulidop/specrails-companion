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
  if (v['problem'] is String && v['outcome'] is String && v['readings'] is Map) {
    return 'intent-draft';
  }
  if (v['restated'] is Map &&
      v['alternative'] is Map &&
      v['discriminator'] is String) {
    return 'problem-frame';
  }
  if (v['title'] is String &&
      v['description'] is String &&
      ['acceptanceCriteria', 'labels', 'priority'].any(v.containsKey)) {
    return 'spec-draft';
  }
  if (v['project'] is Map && v['repositories'] is List && !v.containsKey('ticketIds')) {
    return 'workspace-plan';
  }
  if (v['idea'] is String &&
      !v.containsKey('description') &&
      (v['ticketId'] is num || v['reason'] is String || v.containsKey('recommended'))) {
    return 'flow-offer';
  }
  if ((v['ticketIds'] ?? v['specs'] ?? v['tickets']) is List &&
      [
        'railIndex',
        'newRail',
        'mode',
        'loopId',
        'aiEngine',
        'railName',
      ].any(v.containsKey)) {
    return 'rail-launch';
  }
  return null;
}

bool _valid(String kind, Map<String, dynamic> v) {
  switch (kind) {
    case 'intent-draft':
      final r = v['readings'];
      if (r is! Map) return false;
      final restated = cardString(r['restated']).trim(), alternative = cardString(r['alternative']).trim();
      return cardString(v['problem']).trim().isNotEmpty &&
          cardString(v['outcome']).trim().isNotEmpty &&
          restated.isNotEmpty &&
          alternative.isNotEmpty &&
          restated != alternative &&
          cardString(r['discriminator']).trim().isNotEmpty;
    case 'flow-offer':
      return cardString(v['idea']).trim().isNotEmpty;
    case 'workspace-plan':
      return v['project'] is Map && v['repositories'] is List;
    case 'problem-frame':
      final a = v['restated'], b = v['alternative'];
      return a is Map &&
          b is Map &&
          cardString(a['reading']).trim().isNotEmpty &&
          cardString(b['reading']).trim().isNotEmpty &&
          cardString(a['reading']).trim() != cardString(b['reading']).trim() &&
          cardString(v['discriminator']).trim().isNotEmpty;
    case 'spec-draft':
      return cardString(v['title']).trim().isNotEmpty ||
          cardString(v['description']).trim().isNotEmpty;
    case 'rail-launch':
      final tickets = v['ticketIds'] ?? v['specs'] ?? v['tickets'];
      final version = v['version'] ?? v['blueprintVersion'];
      return (version == null || '$version' == '1') &&
          tickets is List &&
          tickets.any(
            (id) => (int.tryParse('$id'.replaceFirst('#', '')) ?? 0) > 0,
          ) &&
          [
            null,
            'implement',
            // Batch was removed; older mission messages may still carry it
            // and are launched as Implement (see normalizeRailLaunchMode).
            'batch',
            'batch-implement',
            'batch_implement',
            // Freestyle is a gallery loop now; older messages fold to Implement.
            'freestyle',
            'ultracode',
            'loop',
          ].contains(v['mode']);
    default:
      return false;
  }
}

/// Normalizes a rail-launch `mode` from a mission message. The Batch mode was
/// removed (Implement runs every spec on the rail in one run), so its legacy
/// spellings map to `implement`. Freestyle (formerly Ultracode) is no longer a
/// built-in mode — Desktop refuses it and folds a stored one to Implement — so
/// both spellings map to `implement` too; the person can still pick a loop.
/// Unknown values fall back to `implement`.
String normalizeRailLaunchMode(Object? mode) {
  final value = (mode is String ? mode : '').trim().replaceAll('_', '-');
  return const ['implement', 'loop'].contains(value) ? value : 'implement';
}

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
    final explicit = [
      'problem-frame',
      'spec-draft',
      'rail-launch',
      'intent-draft',
      'flow-offer',
      'workspace-plan',
    ].contains(tag);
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
        RegExp(r'"(restated|readings|acceptanceCriteria|ticketIds|idea)"\s*:').hasMatch(body);
    if (kind != null || (!closed && live && likely)) {
      flush();
      if (!closed && live) {
        parts.add(const MissionPart('pending'));
      } else if (kind != null &&
          decoded is Map<String, dynamic> &&
          _valid(kind, decoded)) {
        // Framing and draft blocks are snapshots; Desktop uses the last valid.
        if (kind != 'rail-launch') {
          parts.removeWhere((part) => part.kind == kind);
        }
        parts.add(
          MissionPart(
            kind,
            data: decoded,
            proposalIndex: parts.where((p) => p.kind == 'rail-launch').length,
          ),
        );
      } else {
        parts.add(MissionPart('invalid', text: body));
      }
    } else {
      prose.addAll(lines.sublist(i, closed ? end + 1 : end));
    }
    i = end;
  }
  flush();
  return parts;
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
