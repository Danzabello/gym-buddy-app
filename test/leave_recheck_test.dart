import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/services/handshake_service.dart';

void main() {
  test('leave re-checks my streaks after leave_workout', () async {
    final calls = <String>[];
    await HandshakeService(rpc: (fn, p) async {
      calls.add(fn);
      return <String, dynamic>{};
    }).leave('w1');
    expect(calls, ['leave_workout', 'reconcile_my_streaks']);
  });

  test('leave still succeeds when the server has no reconcile_my_streaks yet', () async {
    final r = await HandshakeService(rpc: (fn, p) async {
      if (fn == 'reconcile_my_streaks') throw Exception('PGRST202 function not found');
      return <String, dynamic>{'left': true};
    }).leave('w1');
    expect(r, {'left': true});
  });
}
