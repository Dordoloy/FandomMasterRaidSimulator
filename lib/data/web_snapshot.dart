import 'dart:async';
import 'dart:js_interop';
import 'package:web/web.dart' as web;

const _store = 'library';
const _key = 'snapshot';

Future<web.IDBDatabase> _open() {
  final completer = Completer<web.IDBDatabase>();
  final request = web.window.indexedDB.open('raid-simulator', 1);
  request.onupgradeneeded = ((web.Event event) {
    (request.result as web.IDBDatabase).createObjectStore(_store);
  }).toJS;
  request.onsuccess = ((web.Event event) {
    completer.complete(request.result as web.IDBDatabase);
  }).toJS;
  request.onerror = ((web.Event event) {
    completer.completeError(
      StateError(
        'Impossible d’ouvrir le stockage local : ${request.error?.message}',
      ),
    );
  }).toJS;
  return completer.future;
}

Future<String?> readSnapshot() async {
  final db = await _open();
  final result = Completer<String?>();
  final transaction = db.transaction(_store.toJS, 'readonly');
  final request = transaction.objectStore(_store).get(_key.toJS);
  request.onsuccess = ((web.Event event) {
    final value = request.result;
    result.complete(value == null ? null : (value as JSString).toDart);
  }).toJS;
  request.onerror = ((web.Event event) {
    result.completeError(
      StateError(
        'Impossible de lire la sauvegarde : ${request.error?.message}',
      ),
    );
  }).toJS;
  try {
    return await result.future;
  } finally {
    db.close();
  }
}

Future<void> writeSnapshot(String value) async {
  final db = await _open();
  final result = Completer<void>();
  final transaction = db.transaction(_store.toJS, 'readwrite');
  transaction.oncomplete = ((web.Event event) {
    result.complete();
  }).toJS;
  transaction.onabort = ((web.Event event) {
    result.completeError(
      StateError(
        'Impossible d’enregistrer la sauvegarde : ${transaction.error?.message}',
      ),
    );
  }).toJS;
  transaction.objectStore(_store).put(value.toJS, _key.toJS);
  try {
    await result.future;
  } finally {
    db.close();
  }
}
