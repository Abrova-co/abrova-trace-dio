## 0.1.0

- First release: `AbrovaTraceDioInterceptor` and `dio.addAbrovaTrace()`. Requests become breadcrumbs, failed requests
  get an error breadcrumb, secret query values are hidden, and request timings can be reported (`performance: true`). `failedRequestDetails` (off by default) adds the cleaned headers and bodies of failed
  requests; they are also added while detailed capture is switched on for the user in Abrova Trace.
  Needs `abrova_trace_flutter_sdk` 0.5.0 or later.
