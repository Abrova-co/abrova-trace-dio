import 'dart:convert';
import 'dart:typed_data';

import 'package:abrova_trace_dio/abrova_trace_dio.dart';
import 'package:abrova_trace_flutter_sdk/abrova_trace_flutter_sdk.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart' as http_testing;

/// Answers every request with [status], or throws a connection error when [status] is null.
class _FakeAdapter implements HttpClientAdapter {
  final int? status;
  _FakeAdapter(this.status);

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream,
      Future<void>? cancelFuture) async {
    if (status == null) {
      throw DioException.connectionError(requestOptions: options, reason: 'offline');
    }
    return ResponseBody.fromString('{"ok":true}', status!,
        headers: {Headers.contentTypeHeader: ['application/json']});
  }

  @override
  void close({bool force = false}) {}
}

Dio _dio(int? status, {AbrovaTraceDioInterceptor? interceptor}) {
  final dio = Dio()..httpClientAdapter = _FakeAdapter(status);
  if (interceptor != null) {
    dio.interceptors.add(interceptor);
  } else {
    dio.addAbrovaTrace();
  }
  return dio;
}

void main() {
  setUp(AbrovaTraceBreadcrumbs.clear);

  test('a successful request adds one http breadcrumb', () async {
    await _dio(200).get('https://api.example.com/users');
    final crumbs = AbrovaTraceBreadcrumbs.getBreadcrumbs();
    expect(crumbs, hasLength(1));
    expect(crumbs.single.type, BreadcrumbType.http);
    expect(crumbs.single.data!['method'], 'GET');
    expect(crumbs.single.data!['status_code'], 200);
  });

  test('a 500 answer adds an http breadcrumb and a Server Error breadcrumb', () async {
    await expectLater(_dio(500).post('https://api.example.com/orders'), throwsA(isA<DioException>()));
    final crumbs = AbrovaTraceBreadcrumbs.getBreadcrumbs();
    expect(crumbs.map((c) => c.type), [BreadcrumbType.http, BreadcrumbType.error]);
    expect(crumbs.last.message, 'HTTP Server Error: POST https://api.example.com/orders');
    expect(crumbs.last.data!['status_code'], 500);
  });

  test('a 404 with captureErrors off adds only the http breadcrumb', () async {
    final dio = _dio(404, interceptor: AbrovaTraceDioInterceptor(captureErrors: false));
    await expectLater(dio.get('https://api.example.com/missing'), throwsA(isA<DioException>()));
    expect(AbrovaTraceBreadcrumbs.getBreadcrumbs().map((c) => c.type), [BreadcrumbType.http]);
  });

  test('a request with no answer adds a Request Failed breadcrumb', () async {
    await expectLater(_dio(null).get('https://api.example.com/ping'), throwsA(isA<DioException>()));
    final crumbs = AbrovaTraceBreadcrumbs.getBreadcrumbs();
    expect(crumbs, hasLength(1));
    expect(crumbs.single.type, BreadcrumbType.error);
    expect(crumbs.single.message, 'HTTP Request Failed: GET https://api.example.com/ping');
  });

  test('secret query values are hidden in breadcrumbs', () async {
    await _dio(200).get('https://api.example.com/me', queryParameters: {'token': 'SECRET', 'page': '1'});
    final url = AbrovaTraceBreadcrumbs.getBreadcrumbs().single.data!['url'] as String;
    expect(url, isNot(contains('SECRET')));
    expect(url, contains('page=1'));
  });

  test('excluded hosts and the Trace server are not recorded', () async {
    final dio = _dio(200, interceptor: AbrovaTraceDioInterceptor(excludedHosts: {'cdn.example.com'}));
    await dio.get('https://cdn.example.com/a.png');
    await dio.get('https://trace.abrova.ir/api/logs');
    expect(AbrovaTraceBreadcrumbs.getBreadcrumbs(), isEmpty);
  });

  test('with performance on, timings are sent to Trace without secrets', () async {
    final sent = <String>[];
    final reporter = HttpSpanReporter(
      apiKey: 'k',
      apiUrl: 'https://trace.abrova.ir',
      sender: http_testing.MockClient((req) async {
        sent.add(req.body);
        return http.Response('{}', 200);
      }),
    );
    final dio = _dio(503, interceptor: AbrovaTraceDioInterceptor(performance: true, reporter: reporter));
    await expectLater(dio.get('https://api.example.com/pay?api_key=SECRET'), throwsA(isA<DioException>()));
    await reporter.dispose();

    final span = ((jsonDecode(sent.single) as Map)['spans'] as List).single as Map;
    expect(span['http_method'], 'GET');
    expect(span['http_status_code'], 503);
    expect(span['http_url'], isNot(contains('SECRET')));
    expect(span['status'], isNot('ok'));
  });

  group('failedRequestDetails', () {
    test('off by default: nothing extra on the error breadcrumb', () async {
      await expectLater(_dio(500).post('https://api.example.com/orders', data: {'sku': 'A1'}),
          throwsA(isA<DioException>()));
      final d = AbrovaTraceBreadcrumbs.getBreadcrumbs().last.data!;
      expect(d.containsKey('request'), isFalse);
      expect(d.containsKey('response'), isFalse);
    });

    test('on: cleaned request and response are on the error breadcrumb', () async {
      final dio = _dio(500, interceptor: AbrovaTraceDioInterceptor(failedRequestDetails: true));
      await expectLater(
          dio.post('https://api.example.com/orders',
              data: {'sku': 'A1', 'password': 'p'},
              options: Options(headers: {'Authorization': 'Bearer abc', 'X-App': 'shop'})),
          throwsA(isA<DioException>()));
      final d = AbrovaTraceBreadcrumbs.getBreadcrumbs().last.data!;
      expect(d['request']['headers']['Authorization'], '[REDACTED]');
      expect(d['request']['headers']['X-App'], 'shop');
      expect(d['request']['body'], '{"sku":"A1","password":"[REDACTED]"}');
      expect(d['response']['body'], '{"ok":true}');
      expect(d['response']['headers']['content-type'], 'application/json');
    });

    test('on: a form body hides secret fields; a successful request records nothing extra', () async {
      final dio = _dio(null, interceptor: AbrovaTraceDioInterceptor(failedRequestDetails: true));
      await expectLater(
          dio.post('https://api.example.com/login', data: FormData.fromMap({'user': 'ali', 'otp': '4444'})),
          throwsA(isA<DioException>()));
      expect(AbrovaTraceBreadcrumbs.getBreadcrumbs().last.data!['request']['body'], 'user=ali&otp=[REDACTED]');

      AbrovaTraceBreadcrumbs.clear();
      final ok = _dio(200, interceptor: AbrovaTraceDioInterceptor(failedRequestDetails: true));
      await ok.get('https://api.example.com/users');
      expect(AbrovaTraceBreadcrumbs.getBreadcrumbs().single.data!.containsKey('response'), isFalse);
    });
  });
}
