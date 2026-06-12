import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/desktop_connection.dart';

/// In-memory stand-in for FlutterSecureStorage. Only the three methods the
/// store uses are implemented; everything else falls through to noSuchMethod.
class _FakeSecureStorage implements FlutterSecureStorage {
  final Map<String, String> data;
  _FakeSecureStorage([Map<String, String>? seed]) : data = {...?seed};

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async =>
      data[key];

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (value == null) {
      data.remove(key);
    } else {
      data[key] = value;
    }
  }

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    data.remove(key);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  const newKey = 'specrails-companion.desktop';
  const legacyKey = 'specrails-companion.hub'; // legacy pre-rebrand key

  // FROZEN: persisted field names (hubName, hubInstanceId) — desktop pairing contract
  final sampleJson = jsonEncode({
    'baseUrl': 'https://192.168.1.10:4202',
    'wsUrl': 'wss://192.168.1.10:4202/mws',
    'token': 'tok',
    'fingerprint': 'abcdef',
    'hubName': 'Mac',
    'hubInstanceId': 'hub-1',
    'deviceId': 'dev-1',
  });

  group('DesktopConnectionStore', () {
    test('loads from the new key when present', () async {
      final storage = _FakeSecureStorage({newKey: sampleJson});
      final conn = await DesktopConnectionStore(storage).load();
      expect(conn, isNotNull);
      expect(conn!.hubName, 'Mac');
      expect(conn.hubInstanceId, 'hub-1');
      expect(storage.data.containsKey(legacyKey), isFalse);
    });

    test('migrates a legacy pre-rebrand pairing to the new key', () async {
      final storage = _FakeSecureStorage({legacyKey: sampleJson});
      final conn = await DesktopConnectionStore(storage).load();
      expect(conn, isNotNull, reason: 'a v1 pairing must keep working');
      expect(conn!.token, 'tok');
      expect(storage.data[newKey], sampleJson, reason: 'rewritten under the new key');
      expect(storage.data.containsKey(legacyKey), isFalse, reason: 'legacy entry deleted');
    });

    test('prefers the new key over a stale legacy entry', () async {
      final newer = jsonEncode({
        ...jsonDecode(sampleJson) as Map<String, dynamic>,
        'hubName': 'Mac Studio',
      });
      final storage = _FakeSecureStorage({newKey: newer, legacyKey: sampleJson});
      final conn = await DesktopConnectionStore(storage).load();
      expect(conn!.hubName, 'Mac Studio');
    });

    test('returns null when nothing is stored', () async {
      final conn = await DesktopConnectionStore(_FakeSecureStorage()).load();
      expect(conn, isNull);
    });

    test('returns null on corrupt data', () async {
      final storage = _FakeSecureStorage({newKey: 'not json'});
      expect(await DesktopConnectionStore(storage).load(), isNull);
    });

    test('corrupt JSON under the legacy key does not crash load', () async {
      final storage = _FakeSecureStorage({legacyKey: 'not json'});
      expect(await DesktopConnectionStore(storage).load(), isNull);
      expect(storage.data.containsKey(legacyKey), isFalse,
          reason: 'legacy entry is still dropped during migration');
    });

    test('save writes under the new key, round-trips, and clear removes both keys', () async {
      final storage = _FakeSecureStorage({legacyKey: sampleJson});
      final store = DesktopConnectionStore(storage);
      final conn = DesktopConnection.fromJson(jsonDecode(sampleJson) as Map<String, dynamic>);
      await store.save(conn);
      expect(storage.data.containsKey(newKey), isTrue);
      final loaded = await store.load();
      expect(loaded!.toJson(), conn.toJson());
      await store.clear();
      expect(storage.data, isEmpty);
    });
  });
}
