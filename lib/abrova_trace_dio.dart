/// Abrova Trace for Dio.
///
/// ```dart
/// final dio = Dio()..addAbrovaTrace();
/// ```
library;

import 'dart:convert';

import 'package:abrova_trace_flutter_sdk/abrova_trace_flutter_sdk.dart';
import 'package:dio/dio.dart';

const _startKey = 'abrova_trace_start';

/// A Dio interceptor that records every request as a breadcrumb, marks failed requests
/// (4xx/5xx or no answer) with an error breadcrumb, and, with [performance], reports request
/// timings to Trace.
///
/// Requests to the Trace server and to [excludedHosts] are not recorded. Secret query values
/// (token, key, password, ...) are hidden before anything is stored or sent.
class AbrovaTraceDioInterceptor extends Interceptor {
  /// Whether 4xx/5xx answers add an error breadcrumb (default `true`).
  final bool captureErrors;

  /// Hosts that are never recorded.
  final Set<String> excludedHosts;

  /// Whether request timings are reported to Trace (`http` spans). Needs `AbrovaTrace.init`
  /// to have run. Default `false`.
  final bool performance;

  /// Requests faster than this are not reported as timings (default 0).
  final double minDurationMs;

  /// For failed requests (4xx/5xx or no answer), also record the request and response headers
  /// and bodies, with secrets hidden and bodies shortened to [maxBodyLength] characters. Off by
  /// default: bodies can hold personal data.
  final bool failedRequestDetails;

  /// Longest body kept when [failedRequestDetails] is on (default 2048 characters).
  final int maxBodyLength;

  HttpSpanReporter? _reporter;

  AbrovaTraceDioInterceptor({
    this.captureErrors = true,
    Set<String>? excludedHosts,
    this.performance = false,
    this.minDurationMs = 0,
    this.failedRequestDetails = false,
    this.maxBodyLength = 2048,
    HttpSpanReporter? reporter,
  })  : excludedHosts = excludedHosts ?? const {},
        _reporter = reporter;

  HttpSpanReporter? get _spans {
    if (!performance) return null;
    try {
      return _reporter ??= AbrovaTrace.createHttpSpanReporter(minDurationMs: minDurationMs);
    } catch (_) {
      return null; // AbrovaTrace.init has not run yet.
    }
  }

  bool _tracked(RequestOptions o) =>
      AbrovaTraceNetwork.shouldTrack(o.uri, excludedHosts: excludedHosts);

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    if (_tracked(options)) {
      options.extra[_startKey] = DateTime.now();
    }
    handler.next(options);
  }

  @override
  void onResponse(Response response, ResponseInterceptorHandler handler) {
    _finish(response.requestOptions, statusCode: response.statusCode, response: response);
    handler.next(response);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    _finish(
      err.requestOptions,
      statusCode: err.response?.statusCode,
      error: err.response == null ? (err.message ?? err.type.name) : null,
      response: err.response,
    );
    handler.next(err);
  }

  RequestDetails _details(RequestOptions options, Response<dynamic>? response) =>
      _detailsFor(options, response, maxBodyLength);

  void _finish(RequestOptions options, {int? statusCode, Object? error, Response<dynamic>? response}) {
    final start = options.extra.remove(_startKey);
    if (start is! DateTime) return; // Not tracked.
    final durationMs = DateTime.now().difference(start).inMilliseconds;
    final failed = statusCode == null || statusCode >= 400;

    AbrovaTraceNetwork.recordRequest(
      method: options.method,
      url: options.uri,
      statusCode: statusCode,
      durationMs: durationMs,
      error: error ?? (statusCode == null ? 'Request failed' : null),
      captureErrors: captureErrors,
      details: AbrovaTraceNetwork.detailsFor(failedRequestDetails) && failed ? _details(options, response) : null,
    );

    _spans?.report(
      method: options.method.toUpperCase(),
      url: AbrovaTraceNetwork.sanitizeUrl(options.uri.toString()),
      startTime: start,
      durationMs: durationMs.toDouble(),
      statusCode: statusCode,
      errorMessage: statusCode != null && statusCode >= 400
          ? 'HTTP $statusCode'
          : (statusCode == null ? (error?.toString() ?? 'Request failed') : null),
    );
  }
}

RequestDetails _detailsFor(RequestOptions options, Response<dynamic>? response, int maxBodyLength) {
  return RequestDetails.redacted(
    requestHeaders: {for (final e in options.headers.entries) e.key: '${e.value}'},
    requestBody: _bodyText(options.data),
    responseHeaders: response == null
        ? null
        : {for (final e in response.headers.map.entries) e.key: e.value.join(', ')},
    responseBody: response == null ? null : _bodyText(response.data),
    maxBodyLength: maxBodyLength,
  );
}

String? _bodyText(Object? data) {
  if (data == null) return null;
  if (data is String) return data;
  if (data is FormData) {
    final fields = data.fields.map((f) => '${Uri.encodeQueryComponent(f.key)}=${Uri.encodeQueryComponent(f.value)}');
    final files = data.files.map((f) => '${f.key}=[file]');
    return [...fields, ...files].join('&');
  }
  if (data is List<int>) return AbrovaTraceNetwork.bodyText(data);
  if (data is Map || data is List) {
    try {
      return jsonEncode(data);
    } catch (_) {
      return data.toString();
    }
  }
  if (data is Stream || data is ResponseBody) return '[stream]';
  return data.toString();
}

/// Adds Abrova Trace to a Dio instance.
extension AbrovaTraceDio on Dio {
  /// Adds an [AbrovaTraceDioInterceptor]. Add it last, after interceptors that change the
  /// request (for example ones that add auth headers or retry), so it sees the final result.
  void addAbrovaTrace({
    bool captureErrors = true,
    Set<String>? excludedHosts,
    bool performance = false,
    double minDurationMs = 0,
    bool failedRequestDetails = false,
    int maxBodyLength = 2048,
  }) {
    interceptors.add(AbrovaTraceDioInterceptor(
      captureErrors: captureErrors,
      excludedHosts: excludedHosts,
      performance: performance,
      minDurationMs: minDurationMs,
      failedRequestDetails: failedRequestDetails,
      maxBodyLength: maxBodyLength,
    ));
  }
}
