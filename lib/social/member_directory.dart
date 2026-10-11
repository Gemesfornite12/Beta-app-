import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';

import '../chat/chat_repository.dart';

const _memberDirectoryRoot = 'social_test/memberDirectory';
const _memberDirectoryOptInField = 'memberDirectoryOptIn';

/// Normalizes an exact directory handle. Only ASCII letters/digits/underscore
/// are allowed; no transliteration, partial matching, or fuzzy lookup occurs.
String normalizeMemberHandle(String input) {
  final trimmed = input.trim();
  if (trimmed.codeUnits.any((unit) => unit > 0x7f)) {
    throw const MemberDirectoryException(
      'invalid_handle',
      'Usa solo caracteres ASCII: letras, números o guion bajo.',
    );
  }
  final normalized = trimmed.toLowerCase();
  if (!RegExp(r'^[a-z0-9_]{3,20}$').hasMatch(normalized)) {
    throw const MemberDirectoryException(
      'invalid_handle',
      'Usa entre 3 y 20 caracteres: letras, números o guion bajo.',
    );
  }
  return normalized;
}

class MemberDirectoryEntry {
  const MemberDirectoryEntry({required this.uid, required this.handle});

  final String uid;
  final String handle;
}

class MemberDirectoryException implements Exception {
  const MemberDirectoryException(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => message;
}

/// Narrow path-level adapter. Every read is a single exact child read; there
/// are deliberately no parent reads, queries, profile scans, or email lookups.
abstract interface class MemberDirectoryStore {
  String? get currentUid;
  Future<bool> hasOwnedProfile(String uid);
  Future<bool> readOptIn(String uid);
  Future<void> writeOptIn(String uid, bool enabled);
  Future<String?> readReservation(String uid);
  Future<void> createReservation(String uid, String handle);
  Future<void> deleteReservation(String uid);
  Future<MemberDirectoryEntry?> readExact(String handle);
  Future<void> createEntry(String handle, String uid);
  Future<void> deleteEntry(String handle);
}

/// Opt-in exact-handle registration and point lookup over the candidate RTDB
/// rules. The UID is always obtained from [store.currentUid], never a UI field.
class MemberDirectoryService {
  const MemberDirectoryService(this.store);

  final MemberDirectoryStore store;

  String _signedInUid() {
    final uid = store.currentUid;
    if (uid == null || uid.isEmpty) {
      throw const MemberDirectoryException(
        'signed_out',
        'Inicia sesión para usar la búsqueda por nombre.',
      );
    }
    return uid;
  }

  Future<MemberDirectoryEntry?> lookup(String input) async {
    _signedInUid();
    final handle = normalizeMemberHandle(input);
    final entry = await store.readExact(handle);
    if (entry == null || entry.handle != handle || entry.uid.isEmpty) return null;
    return MemberDirectoryEntry(uid: entry.uid, handle: handle);
  }

  Future<bool> isOptedIn() async {
    final uid = _signedInUid();
    return store.readOptIn(uid);
  }

  /// Requires an explicit confirmation in the UI for this exact handle.
  /// Repairs stale private reservations left by an interrupted two-step write.
  Future<void> register(String input, {required bool consentConfirmed}) async {
    final uid = _signedInUid();
    if (!consentConfirmed) {
      throw const MemberDirectoryException(
        'consent_required',
        'Confirma la autorización antes de registrar el nombre.',
      );
    }
    final handle = normalizeMemberHandle(input);
    if (!await store.hasOwnedProfile(uid)) {
      throw const MemberDirectoryException(
        'profile_required',
        'No existe un perfil Social válido para esta cuenta. No se creó ningún perfil.',
      );
    }

    final wasOptedIn = await store.readOptIn(uid);
    await store.writeOptIn(uid, true);
    try {
      final reserved = await store.readReservation(uid);
      if (reserved != null) {
        final previousHandle = _normalizeStoredHandle(reserved);
        final previousEntry = previousHandle == null
            ? null
            : await store.readExact(previousHandle);
        final previousIsOwned = previousEntry?.uid == uid &&
            previousEntry?.handle == previousHandle;

        if (previousHandle == handle && previousIsOwned) {
          // Idempotent retry after a prior registration completed.
          return;
        }
        if (previousIsOwned && previousHandle != handle) {
          throw const MemberDirectoryException(
            'handle_already_reserved',
            'Ya tienes otro nombre registrado. Desactívalo antes de cambiarlo.',
          );
        }
        // A missing, malformed, or foreign public record makes this reverse
        // pointer stale. Candidate rules permit deleting it only after the
        // matching public mapping is absent or belongs to a different UID.
        await store.deleteReservation(uid);
      }

      final target = await store.readExact(handle);
      if (target != null) {
        if (target.uid == uid && target.handle == handle) {
          // A public half-record can result from interrupted client state. It
          // is safe to remove only our own exact record, then rebuild in order.
          await store.deleteEntry(handle);
        } else {
          throw const MemberDirectoryException(
            'handle_taken',
            'Ese nombre ya está registrado. Prueba otro nombre exacto.',
          );
        }
      }

      // Candidate rules intentionally require this order: reserve the private
      // UID -> handle pointer first, then publish the canonical handle record.
      await store.createReservation(uid, handle);
      try {
        await store.createEntry(handle, uid);
      } catch (error) {
        // A competing reservation may win between the exact read and the
        // public write. Re-read the exact key; retain a completed write if the
        // response was lost, otherwise release our stale private reservation.
        final current = await store.readExact(handle);
        if (current?.uid == uid && current?.handle == handle) return;
        final reservation = await store.readReservation(uid);
        if (reservation == handle) {
          try {
            await store.deleteReservation(uid);
          } catch (_) {
            // Leave the private reservation for the next explicit retry to
            // recover; never delete a record that may still be publicly owned.
          }
        }
        if (current != null) {
          throw const MemberDirectoryException(
            'handle_taken',
            'Ese nombre ya está registrado. Prueba otro nombre exacto.',
          );
        }
        rethrow;
      }
    } catch (_) {
      // If registration did not complete, don't retain consent as active,
      // unless this account already has a different valid reservation. A
      // competing public claim is never removed here.
      try {
        final publicEntry = await store.readExact(handle);
        final registrationCompleted = publicEntry?.uid == uid &&
            publicEntry?.handle == handle;
        if (!registrationCompleted) {
          await store.writeOptIn(uid, wasOptedIn);
        }
      } catch (_) {
        // Preserve the original failure; a later explicit retry can reconcile.
      }
      rethrow;
    }
  }

  /// Revokes discovery in safe order: public exact mapping, private pointer,
  /// then the private preference. It never changes group membership.
  Future<void> revoke() async {
    final uid = _signedInUid();
    final reserved = await store.readReservation(uid);
    if (reserved != null) {
      final handle = _normalizeStoredHandle(reserved);
      if (handle != null) {
        final entry = await store.readExact(handle);
        if (entry?.uid == uid && entry?.handle == handle) {
          await store.deleteEntry(handle);
        }
      }
      await store.deleteReservation(uid);
    }
    await store.writeOptIn(uid, false);
  }

  String? _normalizeStoredHandle(String value) {
    try {
      final normalized = normalizeMemberHandle(value);
      return normalized == value ? normalized : null;
    } on MemberDirectoryException {
      return null;
    }
  }
}

/// Firebase implementation against the explicitly namespaced test path.
/// Candidate RTDB rules do not enforce consent; the app stores the user's
/// private preference here, but this is a client-side gate only.
class FirebaseMemberDirectoryStore implements MemberDirectoryStore {
  FirebaseMemberDirectoryStore({
    FirebaseAuth? auth,
    FirebaseDatabase? realtimeDatabase,
  })  : _auth = auth ?? FirebaseAuth.instance,
        _database = realtimeDatabase ??
            FirebaseDatabase.instanceFor(
              app: (auth ?? FirebaseAuth.instance).app,
              databaseURL: omniRealtimeDatabaseUrl,
            );

  final FirebaseAuth _auth;
  final FirebaseDatabase _database;

  @override
  String? get currentUid => _auth.currentUser?.uid;

  DatabaseReference _ownedRef(String path, String uid) {
    if (currentUid == null || currentUid != uid) {
      throw const MemberDirectoryException(
        'session_changed',
        'La sesión cambió. Vuelve a intentarlo.',
      );
    }
    return _database.ref(path);
  }

  @override
  Future<bool> hasOwnedProfile(String uid) async {
    final snapshot = await _ownedRef('social_test/profiles/$uid', uid).get();
    final value = snapshot.value;
    return value is Map && value['uid'] == uid;
  }

  @override
  Future<bool> readOptIn(String uid) async {
    final value = (await _ownedRef(
      'social_test/preferences/$uid/$_memberDirectoryOptInField',
      uid,
    ).get()).value;
    return value == true;
  }

  @override
  Future<void> writeOptIn(String uid, bool enabled) => _ownedRef(
        'social_test/preferences/$uid/$_memberDirectoryOptInField',
        uid,
      ).set(enabled);

  @override
  Future<String?> readReservation(String uid) async {
    final value = (await _ownedRef('$_memberDirectoryRoot/byUid/$uid', uid).get()).value;
    return value is String ? value : null;
  }

  @override
  Future<void> createReservation(String uid, String handle) => _ownedRef(
        '$_memberDirectoryRoot/byUid/$uid',
        uid,
      ).set(handle);

  @override
  Future<void> deleteReservation(String uid) =>
      _ownedRef('$_memberDirectoryRoot/byUid/$uid', uid).remove();

  @override
  Future<MemberDirectoryEntry?> readExact(String handle) async {
    final value = (await _database.ref('$_memberDirectoryRoot/byHandle/$handle').get()).value;
    if (value is! Map) return null;
    final uid = value['uid'];
    final storedHandle = value['handle'];
    if (uid is! String || storedHandle is! String) return null;
    return MemberDirectoryEntry(uid: uid, handle: storedHandle);
  }

  @override
  Future<void> createEntry(String handle, String uid) =>
      _ownedRef('$_memberDirectoryRoot/byHandle/$handle', uid)
          .set({'uid': uid, 'handle': handle});

  @override
  Future<void> deleteEntry(String handle) async {
    final uid = currentUid;
    if (uid == null || uid.isEmpty) {
      throw const MemberDirectoryException('signed_out', 'Inicia sesión de nuevo.');
    }
    await _ownedRef('$_memberDirectoryRoot/byHandle/$handle', uid).remove();
  }
}

class MemberDirectoryScreen extends StatefulWidget {
  const MemberDirectoryScreen({super.key, this.service});

  final MemberDirectoryService? service;

  @override
  State<MemberDirectoryScreen> createState() => _MemberDirectoryScreenState();
}

class _MemberDirectoryScreenState extends State<MemberDirectoryScreen> {
  late final MemberDirectoryService _service = widget.service ??
      MemberDirectoryService(FirebaseMemberDirectoryStore());
  final TextEditingController _handleController = TextEditingController();
  bool _consentChecked = false;
  bool _busy = false;
  bool _optedIn = false;
  String? _status;
  MemberDirectoryEntry? _result;

  @override
  void initState() {
    super.initState();
    _refreshOptIn();
  }

  @override
  void dispose() {
    _handleController.dispose();
    super.dispose();
  }

  Future<void> _refreshOptIn() async {
    try {
      final enabled = await _service.isOptedIn();
      if (mounted) setState(() => _optedIn = enabled);
    } catch (_) {
      // The feature remains usable for an explicit exact lookup if preference
      // state cannot be loaded; never infer that registration was approved.
    }
  }

  Future<void> _lookup() async {
    setState(() {
      _busy = true;
      _status = null;
      _result = null;
    });
    try {
      final entry = await _service.lookup(_handleController.text);
      if (!mounted) return;
      setState(() {
        _result = entry;
        _status = entry == null ? 'No se encontró ese nombre exacto.' : null;
      });
    } catch (error) {
      if (mounted) setState(() => _status = _message(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _register() async {
    if (!_consentChecked) return;
    String handle;
    try {
      handle = normalizeMemberHandle(_handleController.text);
    } catch (error) {
      setState(() => _status = _message(error));
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Confirmar búsqueda por nombre'),
        content: Text(
          '¿Permites que otras personas consulten exactamente “$handle”? '
          'Quienes estén autenticados podrán comprobar si está registrado y '
          'el resultado técnico contiene solo este nombre y su UID. No comparte '
          'correo/teléfono ni agrega a nadie a un grupo. Los nombres predecibles '
          'pueden probarse uno por uno.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Confirmar')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _busy = true;
      _status = null;
      _result = null;
    });
    try {
      await _service.register(handle, consentConfirmed: true);
      if (mounted) {
        setState(() {
          _optedIn = true;
          _consentChecked = false;
          _status = 'El nombre exacto quedó registrado para búsqueda.';
        });
      }
    } catch (error) {
      if (mounted) setState(() => _status = _message(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _revoke() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Desactivar búsqueda'),
        content: const Text(
          'Se quitará tu registro de búsqueda por nombre. Esto no cambia '
          'ningún chat ni grupo existente.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Desactivar')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _busy = true;
      _status = null;
    });
    try {
      await _service.revoke();
      if (mounted) {
        setState(() {
          _optedIn = false;
          _status = 'La búsqueda por tu nombre quedó desactivada.';
        });
      }
    } catch (error) {
      if (mounted) setState(() => _status = _message(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _message(Object error) => error is MemberDirectoryException
      ? error.message
      : 'No se pudo completar la operación. Comprueba la conexión e inténtalo de nuevo.';

  @override
  Widget build(BuildContext context) => ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text('Búsqueda exacta por nombre',
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          const Text(
            'Esta prueba solo busca nombres exactos optados. No busca perfiles, '
            'correos ni teléfonos; encontrar una cuenta no envía invitaciones '
            'ni la añade a un grupo. Los chats antiguos no se modifican.',
            style: TextStyle(color: Colors.white70, height: 1.45),
          ),
          const SizedBox(height: 16),
          TextField(
            key: const ValueKey('member-directory-handle'),
            controller: _handleController,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _busy ? null : _lookup(),
            decoration: const InputDecoration(
              labelText: 'Nombre exacto',
              prefixText: '@',
              hintText: 'entre 3 y 20 caracteres',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            key: const ValueKey('member-directory-lookup'),
            onPressed: _busy ? null : _lookup,
            icon: const Icon(Icons.search),
            label: const Text('Buscar este nombre exacto'),
          ),
          if (_result != null) ...[
            const SizedBox(height: 12),
            Card(
              child: ListTile(
                leading: const Icon(Icons.person_search_outlined),
                title: Text('@${_result!.handle}'),
                subtitle: const Text('Nombre exacto encontrado · sin invitación ni acceso a grupos'),
              ),
            ),
          ],
          const SizedBox(height: 16),
          const Divider(),
          const SizedBox(height: 8),
          Text(_optedIn ? 'La búsqueda por tu nombre está activada.' : '¿Quieres permitir que te encuentren?'),
          CheckboxListTile(
            key: const ValueKey('member-directory-consent'),
            contentPadding: EdgeInsets.zero,
            value: _consentChecked,
            onChanged: _busy ? null : (value) => setState(() => _consentChecked = value == true),
            title: const Text('Acepto registrar el nombre exacto indicado para que se consulte por UID.'),
            subtitle: const Text(
              'Solo el nombre y el UID se guardan en el índice. Esta preferencia se guarda de forma privada; '
              'la regla candidata no obliga a otros clientes a respetar este consentimiento.',
            ),
            controlAffinity: ListTileControlAffinity.leading,
          ),
          FilledButton.icon(
            key: const ValueKey('member-directory-register'),
            onPressed: _busy || !_consentChecked ? null : _register,
            icon: const Icon(Icons.person_add_alt_1),
            label: const Text('Confirmar y registrar este nombre'),
          ),
          if (_optedIn) ...[
            const SizedBox(height: 8),
            TextButton.icon(
              key: const ValueKey('member-directory-revoke'),
              onPressed: _busy ? null : _revoke,
              icon: const Icon(Icons.person_off_outlined),
              label: const Text('Desactivar mi búsqueda por nombre'),
            ),
          ],
          if (_status != null) ...[
            const SizedBox(height: 12),
            Text(_status!, key: const ValueKey('member-directory-status')),
          ],
          if (_busy) const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator()),
          ),
          const SizedBox(height: 12),
          const Text(
            'Aviso de prueba: el índice candidato permite lecturas autenticadas de un nombre exacto y no ofrece listados, '
            'pero permite enumerar nombres predecibles. La casilla se verifica en esta app, no en las reglas RTDB; '
            'no se debe considerar consentimiento impuesto por el servidor.',
            style: TextStyle(color: Colors.orangeAccent, fontSize: 12, height: 1.4),
          ),
        ],
      );
}
