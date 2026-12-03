import 'dart:async';
import 'dart:convert';

import 'package:dartvex/dartvex.dart' as cx;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:opengym/data/convex_client.dart';
import 'package:opengym/data/convex_codec.dart';
import 'package:opengym/data/switchable_convex_client.dart';
import 'package:opengym/models.dart';

import 'support/fake_convex_client.dart';

class _Caller implements cx.ConvexFunctionCaller {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('the websocket must not be used');
}

DartvexConvexClient _client(http.Client h,
        {Duration timeout = const Duration(seconds: 8)}) =>
    DartvexConvexClient(
      caller: _Caller(),
      token: 'tok',
      connectionStates: const Stream<ConvexLink>.empty(),
      url: 'https://x.convex.cloud',
      httpClient: h,
      httpTimeout: timeout,
    );

void main() {
  test('read: POST /api/query with path, token and request id', () async {
    http.Request? seen;
    final DartvexConvexClient c = _client(MockClient((http.Request r) async {
      seen = r;
      return http.Response(
          jsonEncode(<String, dynamic>{'status': 'success', 'value': null}),
          200);
    }));
    expect(await c.readStartRequest('r1'), isNull);
    expect(seen!.method, 'POST');
    expect(seen!.url.toString(), 'https://x.convex.cloud/api/query');
    expect(jsonDecode(seen!.body), <String, dynamic>{
      'path': 'queries/start:request',
      'args': <String, dynamic>{'token': 'tok', 'requestId': 'r1'},
      'format': 'json',
    });
  });

  test('read: a ready answer with whole numbers decodes', () async {
    final DartvexConvexClient c =
        _client(MockClient((http.Request r) async => http.Response(
            jsonEncode(<String, dynamic>{
              'status': 'success',
              'value': <String, dynamic>{
                'requestId': 'r1',
                'status': 'ready',
                'proposal': <String, dynamic>{
                  'kind': 'gym',
                  'type': 'Gym',
                  'focus': 'Legs',
                  'plan': <String, dynamic>{
                    'id': 'p',
                    'focus': 'Legs',
                    'createdAt': 1,
                    'source': 'ai',
                    'rationale': 'x',
                    'exercises': <Map<String, dynamic>>[
                      <String, dynamic>{
                        'name': 'Squat',
                        'sets': <Map<String, dynamic>>[
                          <String, dynamic>{'reps': 8, 'kg': 60},
                        ],
                      },
                      <String, dynamic>{
                        'name': 'Run',
                        'sets': <Map<String, dynamic>>[
                          <String, dynamic>{'minutes': 20},
                        ],
                      },
                    ],
                  },
                },
              },
            }),
            200)));
    final StartRequest? r = await c.readStartRequest('r1');
    expect(r!.status, 'ready');
    final PlanSet s = r.proposal!.plan!.exercises.first.sets.first;
    expect(s.reps, 8);
    expect(s.kg, 60.0);
    expect(r.proposal!.plan!.exercises.last.sets.first.minutes, 20.0);
  });

  test('decodeStartRequest takes whole numbers like doubles', () {
    final StartRequest? a = decodeStartRequest(<String, dynamic>{
      'requestId': 'r',
      'status': 'ready',
      'proposal': <String, dynamic>{
        'kind': 'gym',
        'type': 'Gym',
        'focus': 'F',
        'plan': <String, dynamic>{
          'id': 'p',
          'focus': 'F',
          'createdAt': 1,
          'source': 'ai',
          'rationale': '',
          'exercises': <Map<String, dynamic>>[
            <String, dynamic>{
              'name': 'A',
              'sets': <Map<String, dynamic>>[
                <String, dynamic>{'reps': 10, 'kg': 20, 'minutes': 5},
              ],
            },
          ],
        },
      },
    });
    final PlanSet s = a!.proposal!.plan!.exercises.first.sets.first;
    expect((s.reps, s.kg, s.minutes), (10, 20.0, 5.0));
  });

  test('read: error status, non-200, bad JSON all throw ConvexCallException',
      () async {
    for (final http.Response r in <http.Response>[
      http.Response(
          jsonEncode(
              <String, dynamic>{'status': 'error', 'errorMessage': 'boom'}),
          200),
      http.Response(
          jsonEncode(<String, dynamic>{
            'status': 'error',
            'errorData': 'unauthorized'
          }),
          200),
      http.Response('no', 500),
      http.Response('not json', 200),
    ]) {
      final DartvexConvexClient c =
          _client(MockClient((http.Request _) async => r));
      await expectLater(
          c.readStartRequest('r1'), throwsA(isA<ConvexCallException>()));
    }
  });

  test('read: a hanging server times out with ConvexCallException', () async {
    final DartvexConvexClient c = _client(
        MockClient((http.Request _) => Completer<http.Response>().future),
        timeout: const Duration(milliseconds: 20));
    await expectLater(
        c.readStartRequest('r1'), throwsA(isA<ConvexCallException>()));
  });

  test('send: POST /api/mutation with the same args plus token', () async {
    http.Request? seen;
    final DartvexConvexClient c = _client(MockClient((http.Request r) async {
      seen = r;
      return http.Response(
          jsonEncode(<String, dynamic>{'status': 'success', 'value': 'r1'}),
          200);
    }));
    await c.requestStartOverHttp(
        requestId: 'r1',
        name: 'Gym',
        feedback: 'less',
        previousRequestId: 'r0');
    expect(seen!.url.toString(), 'https://x.convex.cloud/api/mutation');
    expect(jsonDecode(seen!.body), <String, dynamic>{
      'path': 'commands/start:request',
      'args': <String, dynamic>{
        'token': 'tok',
        'requestId': 'r1',
        'name': 'Gym',
        'feedback': 'less',
        'previousRequestId': 'r0',
      },
      'format': 'json',
    });
  });

  test('send: a refused request throws', () async {
    final DartvexConvexClient c = _client(MockClient((http.Request _) async =>
        http.Response(
            jsonEncode(
                <String, dynamic>{'status': 'error', 'errorData': 'bad'}),
            200)));
    await expectLater(c.requestStartOverHttp(requestId: 'r1', name: 'Gym'),
        throwsA(isA<ConvexCallException>()));
  });

  test('the switchable client sends over https through the current client',
      () async {
    final FakeConvexClient fake = FakeConvexClient();
    final SwitchableConvexClient s =
        SwitchableConvexClient((String url, String token) => fake);
    await expectLater(s.requestStartOverHttp(requestId: 'r', name: 'Gym'),
        throwsA(isA<ConvexCallException>()));
    await s.configure('https://a.convex.cloud', 't');
    await s.requestStartOverHttp(requestId: 'r', name: 'Gym');
    expect(fake.startHttpSent, <String>['r']);
  });
}
