import 'package:web/web.dart' as web;

/// A user-initiated external page; never transmits a preset or device data.
void openExternalPage(String url) {
  final anchor = web.document.createElement('a') as web.HTMLAnchorElement;
  anchor.href = url;
  anchor.target = '_blank';
  anchor.rel = 'noopener noreferrer';
  anchor.click();
}
