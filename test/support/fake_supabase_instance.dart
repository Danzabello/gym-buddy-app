import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// [Supabase.instance] on fake HTTP, for pages that build their services
/// inline. The instance is a process-wide singleton: [init] once (setUpAll),
/// then swap [reply] and clear [calls] per test.
class FakeSupabaseInstance {
  static final calls = <http.Request>[];
  static Object? Function(http.Request) reply = (_) => [];

  /// The table or RPC name of each request so far.
  static List<String> get targets => [for (final c in calls) c.url.pathSegments.last];

  static Future<void> init(String userId) async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey: 'anon',
      debug: false,
      httpClient: MockClient((req) async {
        calls.add(req);
        var r = reply(req);
        if (r is Future) r = await r; // a test holding a reply
        if (r is http.Response) return r; // an error reply
        return http.Response(jsonEncode(r), 200,
            request: req, headers: {'content-type': 'application/json; charset=utf-8'});
      }),
      authOptions: FlutterAuthClientOptions(
        localStorage: const EmptyLocalStorage(),
        pkceAsyncStorage: _MemoryStorage(),
        detectSessionInUri: false,
        autoRefreshToken: false,
      ),
    );
    String part(Map<String, dynamic> m) =>
        base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
    final token =
        '${part({'alg': 'HS256', 'typ': 'JWT'})}.${part({'sub': userId, 'exp': 4102444800, 'role': 'authenticated'})}.x';
    await Supabase.instance.client.auth.recoverSession(jsonEncode({
      'access_token': token,
      'token_type': 'bearer',
      'expires_in': 3600,
      'refresh_token': 'r',
      'user': {
        'id': userId,
        'aud': 'authenticated',
        'app_metadata': <String, dynamic>{},
        'user_metadata': <String, dynamic>{},
        'created_at': '2026-01-01T00:00:00Z',
      },
    }));
  }
}

class _MemoryStorage extends GotrueAsyncStorage {
  final _m = <String, String>{};
  @override
  Future<String?> getItem({required String key}) async => _m[key];
  @override
  Future<void> removeItem({required String key}) async => _m.remove(key);
  @override
  Future<void> setItem({required String key, required String value}) async => _m[key] = value;
}
