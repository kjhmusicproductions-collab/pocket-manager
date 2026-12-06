import 'dart:js_interop';

@JS('pocketManagerLaunch')
external _BrowserLaunch? get _browserLaunch;

extension type _BrowserLaunch(JSObject _) implements JSObject {
  external String action();
  external String url();
  external void openChrome();
  external JSPromise<JSString> install();
}

String get browserLaunchAction => _browserLaunch?.action() ?? '';
String get browserLaunchUrl => _browserLaunch?.url() ?? '';
void openInChrome() => _browserLaunch?.openChrome();
Future<String> requestAppInstallation() async =>
    (await _browserLaunch?.install().toDart)?.toDart ?? 'unavailable';
