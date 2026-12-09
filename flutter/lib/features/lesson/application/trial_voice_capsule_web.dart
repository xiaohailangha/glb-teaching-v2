import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import 'trial_voice_capsule_entry.dart';
import 'trial_voice_postcard.dart';

final trialVoiceCapsuleStore = _IndexedCapsuleStore();

class _IndexedCapsuleStore implements TrialVoiceCapsuleStore {
  static const _name = 'snow-speaks-trial-voice-capsule';
  static const _entries = 'entries';
  Future<web.IDBDatabase?>? _opening;

  Future<web.IDBDatabase?> _open() async {
    if (!globalContext.has('indexedDB')) return null;
    final result = Completer<web.IDBDatabase?>();
    try {
      final request = web.window.indexedDB.open(_name, 1);
      request.onupgradeneeded = ((web.Event _) {
        final db = request.result as web.IDBDatabase;
        db
            .createObjectStore(
              _entries,
              web.IDBObjectStoreParameters(autoIncrement: true),
            )
            .createIndex(
              'question',
              'key'.toJS,
              web.IDBIndexParameters(unique: true),
            );
      }).toJS;
      request.onsuccess = ((web.Event _) {
        final db = request.result as web.IDBDatabase;
        if (result.isCompleted) {
          db.close();
          return;
        }
        db.onversionchange = ((web.Event _) {
          db.close();
          _opening = null;
        }).toJS;
        result.complete(db);
      }).toJS;
      void unavailable(web.Event _) {
        if (!result.isCompleted) result.complete(null);
      }

      request.onerror = unavailable.toJS;
      request.onblocked = unavailable.toJS;
      final timeout = Timer(const Duration(seconds: 2), () {
        if (!result.isCompleted) result.complete(null);
      });
      try {
        return await result.future;
      } finally {
        timeout.cancel();
      }
    } catch (_) {
      return null;
    }
  }

  @override
  Future<TrialVoiceCapsuleEntry?> rememberFirst(
    TrialVoiceCapsuleEntry entry,
  ) async {
    final db = await (_opening ??= _open());
    if (db == null) return null;
    final tx = db.transaction(_entries.toJS, 'readwrite');
    final store = tx.objectStore(_entries);
    final done = Completer<TrialVoiceCapsuleEntry?>();
    TrialVoiceCapsuleEntry? previous;
    tx.oncomplete = ((web.Event _) {
      if (!done.isCompleted) done.complete(previous);
    }).toJS;
    void failed(web.Event _) {
      if (!done.isCompleted) done.complete(null);
    }

    tx.onerror = failed.toJS;
    tx.onabort = failed.toJS;

    void insert() {
      final sample = entry.sample;
      final value = JSObject()
        ..setProperty('key'.toJS, entry.key.toJS)
        ..setProperty('text'.toJS, sample.text.toJS)
        ..setProperty('wavBytes'.toJS, sample.wavBytes.toJS)
        ..setProperty('score'.toJS, sample.score.toJS)
        ..setProperty('savedAtMs'.toJS, entry.savedAtMs.toJS);
      store.add(value);
    }

    final lookup = store.index('question').get(entry.key.toJS);
    lookup.onsuccess = ((web.Event _) {
      if (lookup.result case final JSObject existing) {
        try {
          final wav = existing
              .getProperty<JSUint8Array>('wavBytes'.toJS)
              .toDart;
          if (wav.length > 44 &&
              wav.length <= TrialVoiceCapsuleEntry.maxStoredWavBytes) {
            previous = TrialVoiceCapsuleEntry(
              key: entry.key,
              sample: TrialVoicePostcard(
                wav,
                existing.getProperty<JSString>('text'.toJS).toDart,
                existing.getProperty<JSNumber>('score'.toJS).toDartDouble,
              ),
              savedAtMs: existing
                  .getProperty<JSNumber>('savedAtMs'.toJS)
                  .toDartInt,
            );
          }
        } catch (_) {
          // A corrupt entry must not surface as a playable comparison.
        }
        return;
      }
      final count = store.count();
      count.onsuccess = ((web.Event _) {
        if ((count.result as JSNumber).toDartInt <
            TrialVoiceCapsuleEntry.capacity) {
          insert();
          return;
        }
        final oldest = store.openCursor();
        oldest.onsuccess = ((web.Event _) {
          (oldest.result as web.IDBCursorWithValue?)?.delete();
          insert();
        }).toJS;
      }).toJS;
    }).toJS;
    return done.future.timeout(
      const Duration(seconds: 2),
      onTimeout: () {
        try {
          tx.abort();
        } catch (_) {}
        return null;
      },
    );
  }
}
