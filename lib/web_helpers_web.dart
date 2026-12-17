import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

@JS('window')
external _JSWindow get _window;

@JS('document')
external _JSDocument get _document;

@JS('URL')
external _JSUrl get _url;

extension type _JSWindow._(JSObject _) implements JSObject {
  external _JSHistory get history;
  external _JSLocation get location;
}

extension type _JSHistory._(JSObject _) implements JSObject {
  external void replaceState(JSAny? data, String unused, String url);
}

extension type _JSLocation._(JSObject _) implements JSObject {
  external String get pathname;
  external String get search;
  external String get hash;
}

extension type _JSDocument._(JSObject _) implements JSObject {
  external _JSElement? get head;
  external _JSElement? get body;
  external _JSElement? get documentElement;
  external _JSElement? querySelector(String selectors);
  external _JSElement createElement(String tagName);
}

extension type _JSElement._(JSObject _) implements JSObject {
  external _JSStyle get style;
  external void setAttribute(String name, String value);
  external void appendChild(_JSElement child);
  external void remove();
  external void click();
}

extension type _JSStyle._(JSObject _) implements JSObject {
  external set backgroundColor(String value);
  external set colorScheme(String value);
  external set display(String value);
}

extension type _JSUrl._(JSObject _) implements JSObject {
  external String createObjectURL(_JSBlob blob);
  external void revokeObjectURL(String url);
}

@JS('Blob')
extension type _JSBlob._(JSObject _) implements JSObject {
  external factory _JSBlob(JSArray<JSAny> parts, _JSBlobOptions options);
}

extension type _JSBlobOptions._(JSObject _) implements JSObject {
  external factory _JSBlobOptions({String type});
}

void replaceWebPath(String path) {
  try {
    final loc = _window.location;
    if (loc.pathname != path || loc.search.isNotEmpty || loc.hash.isNotEmpty) {
      _window.history.replaceState(null, '', path);
    }
  } catch (_) {
    // Ignore history restrictions in embedded frames.
  }
}

void syncWebThemeColor(bool dark) {
  try {
    final color = dark ? '#0B0F0D' : '#F5F6F2';
    final head = _document.head;
    if (head != null) {
      var meta = _document.querySelector('meta#abonman-theme-color');
      if (meta == null) {
        meta = _document.createElement('meta');
        meta.setAttribute('id', 'abonman-theme-color');
        meta.setAttribute('name', 'theme-color');
        head.appendChild(meta);
      }
      meta.setAttribute('content', color);
    }
    _document.documentElement?.style.colorScheme = dark ? 'dark' : 'light';
    _document.body?.style.backgroundColor = color;
  } catch (_) {
    // Ignore DOM access failures.
  }
}

bool downloadBytesWeb(
  Uint8List bytes,
  String filename, {
  String mimeType = 'application/octet-stream',
}) {
  try {
    final blob = _JSBlob([bytes.toJS].toJS, _JSBlobOptions(type: mimeType));
    final objectUrl = _url.createObjectURL(blob);
    final anchor = _document.createElement('a');
    anchor.setAttribute('href', objectUrl);
    anchor.setAttribute('download', filename);
    anchor.style.display = 'none';
    _document.body?.appendChild(anchor);
    anchor.click();
    anchor.remove();
    _url.revokeObjectURL(objectUrl);
    return true;
  } catch (_) {
    return false;
  }
}

bool downloadTextWeb(
  String text,
  String filename, {
  String mimeType = 'text/plain;charset=utf-8',
}) => downloadBytesWeb(
  Uint8List.fromList(utf8.encode(text)),
  filename,
  mimeType: mimeType,
);
