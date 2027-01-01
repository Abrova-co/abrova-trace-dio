# abrova_trace_dio

Abrova Trace for [Dio](https://pub.dev/packages/dio). Every request becomes a breadcrumb, so an error report shows the
requests that came before it. Failed requests (4xx/5xx or no answer) get an error breadcrumb, and request timings can
be reported to Trace's performance pages.

Secret query values (token, key, password, session, ...) are hidden before anything is stored or sent. Requests to the
Trace server itself are never recorded.

## Install

```yaml
dependencies:
  abrova_trace_flutter_sdk:
    hosted: https://center.abrova.ir/api/packages/abrova/pub
    version: ^0.5.0
  abrova_trace_dio:
    hosted: https://center.abrova.ir/api/packages/abrova/pub
    version: ^0.1.0
```

## Use

Call `AbrovaTrace.init(...)` first, then add Trace to your Dio instance, after the interceptors that change requests
(auth headers, retries):

```dart
import 'package:abrova_trace_dio/abrova_trace_dio.dart';

final dio = Dio()..addAbrovaTrace();
```

Options:

| Option | Default | What it does |
| --- | --- | --- |
| `captureErrors` | `true` | Add an error breadcrumb for 4xx/5xx answers |
| `excludedHosts` | none | Hosts that are never recorded |
| `performance` | `false` | Report request timings to Trace |
| `minDurationMs` | `0` | Don't report timings for faster requests |
| `failedRequestDetails` | `false` | For failed requests, also record headers and bodies (secrets hidden) |
| `maxBodyLength` | `2048` | Longest body kept |

```dart
dio.addAbrovaTrace(
  excludedHosts: {'cdn.example.com'},
  performance: true,
);
```

Or add the interceptor yourself: `dio.interceptors.add(AbrovaTraceDioInterceptor())`.

With `failedRequestDetails`, a failed request's breadcrumb holds its headers and bodies. Authorization, cookies, keys and
tokens are hidden in headers; passwords, tokens, PINs, one-time codes, card and IBAN numbers are hidden in bodies. In
the Console, open the breadcrumb and copy the request as a cURL command.

Docs: https://abrova.ir/docs/trace/flutter-sdk
