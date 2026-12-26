import 'dart:async';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'chat_presentation.dart';
import 'group_chat.dart';
import 'chat_attachment_picker.dart';
import 'chat_voice_note.dart';
import 'chat_media_message.dart';
import 'chat_poll.dart';
import 'stream_chat_bridge.dart';
import 'stream_chat_productivity_widgets.dart';
import 'stream_chat_reaction_bar.dart';
import 'stream_chat_reminders.dart';
import '../social/social_repository.dart';

class GroupChatScreen extends StatefulWidget {
  const GroupChatScreen({super.key, required this.uid, required this.repository, this.socialRepository});
  final String uid;
  final GroupChatRepository repository;
  final SocialRepository? socialRepository;
  @override
  State<GroupChatScreen> createState() => _GroupChatScreenState();
}

class _GroupChatScreenState extends State<GroupChatScreen> {
  late Stream<List<GroupChat>> _groups;
  late Stream<List<GroupInvitation>> _invitations;
  GroupChat? _selected;
  Stream<List<GroupChatMessage>>? _messages;
  Stream<Map<String, ChatPresence>>? _presence;
  Stream<Map<String, GroupChatTyping>>? _typing;
  Stream<Map<String, GroupMemberPermissions>>? _permissions;
  final _name = TextEditingController();
  final _inviteQuery = TextEditingController();
  late final SocialRepository _socialRepository = widget.socialRepository ?? FirebaseSocialRepository();
  Timer? _searchDebounce;
  List<SocialUser> _searchResults = const [];
  SocialUser? _selectedInvitee;
  bool _searchingUsers = false;
  final _message = TextEditingController();
  Timer? _typingHeartbeat;
  Timer? _draftSaveDebounce;
  bool _typingActive = false;
  bool _busy = false;
  final ChatAttachmentPicker _attachmentPicker = DeviceChatAttachmentPicker();
  bool get _supportsMedia => widget.repository is FirebaseGroupChatRepository;
  String? _error;

  Future<void> _restoreGroupDraft(String groupId) async {
    final prefs = await SharedPreferences.getInstance();
    String? draft;
    try {
      draft = await StreamChatBridge.instance.loadDraft(
        uid: widget.uid,
        channelId: groupId,
      );
    } catch (_) {
      // Keep the local draft available when Stream cannot be reached.
    }
    draft ??= prefs.getString('group_chat_draft_${widget.uid}_$groupId');
    if (!mounted || _selected?.id != groupId || draft == null || _message.text.isNotEmpty) return;
    setState(() => _message.text = draft!);
  }

  Future<void> _saveGroupDraft() async {
    final groupId = _selected?.id;
    if (groupId == null) return;
    final prefs = await SharedPreferences.getInstance();
    final key = 'group_chat_draft_${widget.uid}_$groupId';
    final draft = _message.text;
    if (draft.trim().isEmpty) {
      await prefs.remove(key);
    } else {
      await prefs.setString(key, draft);
    }
    try {
      await StreamChatBridge.instance.saveDraft(
        uid: widget.uid,
        channelId: groupId,
        text: draft,
      );
    } catch (_) {
      // Preserve the local composer copy as the offline fallback.
    }
  }

  void _queueGroupDraftSave() {
    _draftSaveDebounce?.cancel();
    _draftSaveDebounce = Timer(
      const Duration(milliseconds: 650),
      () => unawaited(_saveGroupDraft()),
    );
  }

  @override
  void initState() {
    super.initState();
    _groups = widget.repository.watchGroups(widget.uid);
    _invitations = widget.repository.watchInvitations(widget.uid);
  }

  @override
  void dispose() {
    _typingHeartbeat?.cancel();
    _draftSaveDebounce?.cancel();
    unawaited(_saveGroupDraft());
    if (_selected != null) {
      unawaited(widget.repository.setTyping(uid: widget.uid, groupId: _selected!.id, isTyping: false));
      unawaited(widget.repository.setOffline(uid: widget.uid, groupId: _selected!.id));
    }
    _searchDebounce?.cancel(); _name.dispose(); _inviteQuery.dispose(); _message.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      await widget.repository.createGroup(uid: widget.uid, name: _name.text);
      _name.clear();
    } catch (e) { _error = e.toString(); }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _invite() async {
    final group = _selected;
    if (_busy || group == null || _selectedInvitee == null) return;
    setState(() { _busy = true; _error = null; });
    try { await widget.repository.invite(uid: widget.uid, groupId: _selected!.id, inviteeUid: _selectedInvitee!.uid); _inviteQuery.clear(); _selectedInvitee = null; _searchResults = const []; }
    catch (e) { _error = e.toString(); }
    if (mounted) setState(() => _busy = false);
  }

  void _searchGroupUsers(String query) {
    _searchDebounce?.cancel();
    setState(() {
      _selectedInvitee = null;
      _searchResults = const [];
      _searchingUsers = query.trim().isNotEmpty;
    });
    if (query.trim().isEmpty) { setState(() => _searchingUsers = false); return; }
    _searchDebounce = Timer(const Duration(milliseconds: 300), () async {
      try {
        final users = await _socialRepository.searchUsers(widget.uid, query);
        if (!mounted || _inviteQuery.text.trim() != query.trim()) return;
        setState(() { _searchResults = users; _searchingUsers = false; });
      } catch (e) {
        if (!mounted) return;
        setState(() { _searchResults = const []; _searchingUsers = false; _error = 'No se pudieron buscar usuarios: $e'; });
      }
    });
  }

  Future<void> _select(GroupChat group) async {
    if (_selected != null) {
      _typingHeartbeat?.cancel();
      _typingActive = false;
      await widget.repository.setTyping(uid: widget.uid, groupId: _selected!.id, isTyping: false);
      await widget.repository.setOffline(uid: widget.uid, groupId: _selected!.id);
    }
    setState(() {
      _selected = group;
      _messages = widget.repository.watchMessages(uid: widget.uid, groupId: group.id);
      _presence = widget.repository.watchPresence(uid: widget.uid, groupId: group.id);
      _typing = widget.repository.watchTyping(uid: widget.uid, groupId: group.id);
      _permissions = widget.repository.watchPermissions(uid: widget.uid, groupId: group.id);
      _error = null;
    });
    await _restoreGroupDraft(group.id);
    try { await widget.repository.setOnline(uid: widget.uid, groupId: group.id); }
    catch (e) { if (mounted) setState(() => _error = e.toString()); }
  }

  Future<void> _openMemberPermissions() async {
    final group = _selected;
    if (group == null) return;
    final members = group.memberUids.where((id) => id != group.creatorUid && id != widget.uid).toList();
    if (members.isEmpty) {
      setState(() => _error = 'Aún no hay otros miembros a quienes asignar permisos.');
      return;
    }
    await showModalBottomSheet<void>(context: context, builder: (sheetContext) => SafeArea(child: ListView(
      shrinkWrap: true,
      children: members.map((memberUid) => ListTile(
        leading: const Icon(Icons.person), title: Text(memberUid),
        onTap: () { Navigator.pop(sheetContext); _showMemberActions(memberUid); },
      )).toList(),
    )));
  }

  Future<void> _showMemberActions(String memberUid) async {
    final group = _selected;
    if (group == null) return;
    var ownPermissions = const GroupMemberPermissions();
    var current = const GroupMemberPermissions();
    try {
      final permissionMap = await widget.repository.watchPermissions(uid: widget.uid, groupId: group.id).first;
      ownPermissions = permissionMap[widget.uid] ?? const GroupMemberPermissions();
      current = permissionMap[memberUid] ?? const GroupMemberPermissions();
    } catch (_) {}
    final canManage = group.creatorUid == widget.uid || ownPermissions.managePermissions;
    final canRemove = group.creatorUid == widget.uid || ownPermissions.removeMembers;
    if (!canManage && !canRemove) return;
    var addUsers = current.addUsers;
    var removeMembers = current.removeMembers;
    var managePermissions = current.managePermissions;
    if (!mounted) return;
    await showModalBottomSheet<void>(context: context, isScrollControlled: true, builder: (sheetContext) => StatefulBuilder(
      builder: (context, setSheetState) => SafeArea(child: Padding(
        padding: const EdgeInsets.all(20), child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Permisos de $memberUid', style: Theme.of(context).textTheme.titleLarge),
          if (canManage) ...[
            SwitchListTile(value: addUsers, title: const Text('Invitar usuarios'), onChanged: (v) => setSheetState(() => addUsers = v)),
            SwitchListTile(value: removeMembers, title: const Text('Quitar miembros'), onChanged: (v) => setSheetState(() => removeMembers = v)),
            SwitchListTile(value: managePermissions, title: const Text('Administrar permisos'), onChanged: (v) => setSheetState(() => managePermissions = v)),
            Align(alignment: Alignment.centerRight, child: FilledButton(
              onPressed: () async {
                Navigator.of(sheetContext).pop();
                try {
                  await widget.repository.setMemberPermissions(uid: widget.uid, groupId: group.id, memberUid: memberUid,
                    permissions: GroupMemberPermissions(addUsers: addUsers, removeMembers: removeMembers, managePermissions: managePermissions));
                } catch (e) { if (mounted) setState(() => _error = e.toString()); }
              }, child: const Text('Guardar'),
            )),
          ],
          if (canRemove && memberUid != group.creatorUid)
            Align(alignment: Alignment.centerLeft, child: TextButton.icon(
              icon: const Icon(Icons.person_remove), label: const Text('Quitar del grupo'),
              onPressed: () async {
                Navigator.of(sheetContext).pop();
                try {
                  await widget.repository.removeMember(uid: widget.uid, groupId: group.id, memberUid: memberUid);
                } catch (e) { if (mounted) setState(() => _error = e.toString()); }
              },
            )),
        ]),
      )),
    ));
  }

  void _updateGroupTyping(String value) {
    final group = _selected;
    if (group == null) return;
    final active = value.trim().isNotEmpty;
    if (!active) {
      _typingHeartbeat?.cancel();
      _typingHeartbeat = null;
      _typingActive = false;
      unawaited(widget.repository.setTyping(uid: widget.uid, groupId: group.id, isTyping: false).catchError((Object _) {}));
      return;
    }
    if (!_typingActive) {
      _typingActive = true;
      unawaited(widget.repository.setTyping(uid: widget.uid, groupId: group.id, isTyping: true).catchError((Object _) {}));
    }
    _typingHeartbeat ??= Timer.periodic(const Duration(seconds: 3), (_) {
      if (_typingActive && _selected?.id == group.id) {
        unawaited(widget.repository.setTyping(uid: widget.uid, groupId: group.id, isTyping: true).catchError((Object _) {}));
      }
    });
  }


  Future<void> _createGroupPoll() async {
    final group = _selected;
    if (_busy || group == null || !_supportsMedia) return;
    final draft = await showChatPollComposer(context);
    if (draft == null || !mounted || _selected?.id != group.id) return;
    setState(() { _busy = true; _error = null; });
    try {
      await widget.repository.createPoll(
        uid: widget.uid,
        groupId: group.id,
        channelName: group.name,
        draft: draft,
      );
      if (mounted) setState(() => _busy = false);
    } catch (error) {
      if (mounted) setState(() { _busy = false; _error = error.toString(); });
    }
  }

  Future<void> _pickGroupAttachment(String kind) async {
    final selected = _selected;
    if (_busy || selected == null || !_supportsMedia) return;
    LocalChatAttachment? attachment;
    try {
      attachment = switch (kind) {
        'image' => await _attachmentPicker.pickImage(),
        'gif' => await _attachmentPicker.pickGif(),
        'video' => await _attachmentPicker.pickVideo(),
        _ => await _attachmentPicker.pickFile(),
      };
      if (attachment == null || !mounted) return;
      setState(() { _busy = true; _error = null; });
      await (widget.repository as FirebaseGroupChatRepository).sendAttachment(
        uid: widget.uid,
        groupId: selected.id,
        filePath: attachment.filePath,
        fileName: attachment.fileName,
        mimeType: attachment.mimeType,
        mediaType: attachment.mediaType,
        thumbnailPath: attachment.thumbnailPath,
        caption: _message.text,
      );
      if (!mounted) return;
      _message.clear();
      await _saveGroupDraft();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (attachment != null) await _attachmentPicker.deleteTemporaryPreview(attachment);
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sendGroupVoice(ChatVoiceRecording recording) async {
    final selected = _selected;
    if (!_supportsMedia || selected == null) throw StateError('El grupo no está disponible.');
    setState(() { _busy = true; _error = null; });
    try {
      final extension = recording.mimeType.toLowerCase().contains('mp4') ? 'm4a' : 'ogg';
      await (widget.repository as FirebaseGroupChatRepository).sendAttachment(
        uid: widget.uid,
        groupId: selected.id,
        filePath: recording.filePath,
        fileName: 'voice-note.$extension',
        mimeType: recording.mimeType,
        mediaType: 'audio',
        audioDurationMs: recording.durationMs,
        audioWaveform: recording.waveform,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _send() async {
    final group = _selected;
    if (_busy || group == null || _message.text.trim().isEmpty) return;
    _typingHeartbeat?.cancel();
    _typingHeartbeat = null;
    _typingActive = false;
    unawaited(widget.repository.setTyping(uid: widget.uid, groupId: group.id, isTyping: false).catchError((Object _) {}));
    setState(() { _busy = true; _error = null; });
    try { await widget.repository.sendMessage(uid: widget.uid, groupId: group.id, text: _message.text); _message.clear(); await _saveGroupDraft(); }
    catch (e) { _error = e.toString(); }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _openGroupInfo() async {
    final group = _selected;
    if (group == null) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (sheetContext) => SizedBox(
        height: MediaQuery.sizeOf(sheetContext).height * .82,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 12, 16),
              child: Row(
                children: [
                  const Icon(Icons.groups_rounded, size: 28),
                  const SizedBox(width: 12),
                  const Expanded(child: Text('Información del grupo', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700))),
                  IconButton(onPressed: () => Navigator.pop(sheetContext), icon: const Icon(Icons.close)),
                ],
              ),
            ),
            CircleAvatar(
              radius: 38,
              child: Text(chatInitials(group.name), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
            ),
            const SizedBox(height: 12),
            Text(group.name, style: Theme.of(sheetContext).textTheme.headlineSmall, textAlign: TextAlign.center),
            const SizedBox(height: 4),
            Text('${group.memberUids.length} miembros', style: Theme.of(sheetContext).textTheme.bodyMedium),
            const SizedBox(height: 20),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.people_outline),
              title: const Text('Miembros'),
              subtitle: const Text('Estado de conexión y administración'),
            ),
            Expanded(
              child: StreamBuilder<Map<String, ChatPresence>>(
                stream: _presence,
                builder: (context, snapshot) {
                  final presence = snapshot.data ?? const <String, ChatPresence>{};
                  return ListView(
                    children: group.memberUids.map((memberUid) {
                      final online = presence[memberUid]?.online == true;
                      final isCreator = memberUid == group.creatorUid;
                      return ListTile(
                        leading: CircleAvatar(
                          child: Text(chatInitials(memberUid)),
                        ),
                        title: Text(memberUid == widget.uid ? 'Tú' : memberUid, maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text(isCreator ? 'Administrador del grupo' : (online ? 'En línea' : 'Desconectado')),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.circle, size: 9, color: online ? Colors.green : Colors.grey),
                            if (memberUid != widget.uid && !isCreator)
                              IconButton(
                                tooltip: 'Administrar miembro',
                                onPressed: () => _showMemberActions(memberUid),
                                icon: const Icon(Icons.more_vert),
                              ),
                          ],
                        ),
                      );
                    }).toList(),
                  );
                },
              ),
            ),
            if (group.creatorUid == widget.uid)
              Padding(
                padding: const EdgeInsets.all(16),
                child: OutlinedButton.icon(
                  onPressed: () {
                    Navigator.pop(sheetContext);
                    _openMemberPermissions();
                  },
                  icon: const Icon(Icons.manage_accounts_outlined),
                  label: const Text('Administrar permisos'),
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final group = _selected;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: InkWell(
          onTap: group == null ? null : _openGroupInfo,
          borderRadius: BorderRadius.circular(12),
          child: Row(
            children: [
              CircleAvatar(
                radius: 19,
                child: Icon(group == null ? Icons.forum_outlined : Icons.groups_rounded, size: 21),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(group?.name ?? 'Chats grupales', maxLines: 1, overflow: TextOverflow.ellipsis),
                    Text(
                      group == null ? 'Tus conversaciones' : '${group.memberUids.length} miembros · Información del grupo',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          if (group != null)
            IconButton(
              key: const ValueKey('group-chat-reminders'),
              tooltip: 'Guardados y recordatorios',
              onPressed: () => showStreamChatReminders(context: context, uid: widget.uid),
              icon: const Icon(Icons.bookmarks_outlined),
            ),
          if (group != null)
            IconButton(
              key: const ValueKey('group-chat-search'),
              tooltip: 'Buscar mensajes en Stream',
              onPressed: () => showStreamChatMessageSearch(
                context: context,
                uid: widget.uid,
                channelId: group.id,
              ),
              icon: const Icon(Icons.search),
            ),
            IconButton(
              key: const ValueKey('group-chat-info'),
              tooltip: 'Información del grupo',
              onPressed: _openGroupInfo,
              icon: const Icon(Icons.info_outline),
            ),
        ],
      ),
      body: group == null ? _buildGroupList() : _buildConversation(),
    );
  }

  Widget _buildGroupList() => ListView(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
    children: [
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Crear un grupo', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 10),
            TextField(
              controller: _name,
              maxLength: 80,
              decoration: const InputDecoration(
                labelText: 'Nombre del grupo',
                prefixIcon: Icon(Icons.groups_outlined),
                border: OutlineInputBorder(),
                counterText: '',
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _busy ? null : _create,
                icon: const Icon(Icons.group_add),
                label: const Text('Crear grupo'),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 22),
      Text('Invitaciones recibidas', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
      const SizedBox(height: 8),
      StreamBuilder<List<GroupInvitation>>(stream: _invitations, builder: (context, snap) {
        if (snap.hasError) return const Text('No se pudieron cargar las invitaciones.');
        if (!snap.hasData) return const LinearProgressIndicator();
        if (snap.data!.isEmpty) return const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Text('No tienes invitaciones pendientes.'));
        return Column(children: snap.data!.map((inv) => Card(
          clipBehavior: Clip.antiAlias,
          child: ListTile(
            leading: const CircleAvatar(child: Icon(Icons.mail_outline)),
            title: Text('Grupo ${inv.groupId}', maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text('Invita: ${inv.inviterUid}'),
            trailing: Wrap(children: [
              IconButton(tooltip: 'Aceptar', onPressed: _busy ? null : () async { setState(() => _busy = true); try { await widget.repository.respondToInvitation(uid: widget.uid, invitation: inv, accept: true); } catch(e) { _error=e.toString(); } if(mounted)setState(()=>_busy=false); }, icon: const Icon(Icons.check_circle_outline)),
              IconButton(tooltip: 'Rechazar', onPressed: _busy ? null : () async { setState(() => _busy = true); try { await widget.repository.respondToInvitation(uid: widget.uid, invitation: inv, accept: false); } catch(e) { _error=e.toString(); } if(mounted)setState(()=>_busy=false); }, icon: const Icon(Icons.cancel_outlined)),
            ]),
          ),
        )).toList());
      }),
      const SizedBox(height: 22),
      Text('Mis grupos', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
      const SizedBox(height: 8),
      StreamBuilder<List<GroupChat>>(stream: _groups, builder: (context, snap) {
        if (snap.hasError) return const Text('No se pudieron cargar tus grupos.');
        if (!snap.hasData) return const Center(child: Padding(padding: EdgeInsets.all(18), child: CircularProgressIndicator()));
        if (snap.data!.isEmpty) return const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Text('Todavía no perteneces a grupos.'));
        return Column(children: snap.data!.map((g) => Card(
          clipBehavior: Clip.antiAlias,
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
            leading: CircleAvatar(child: Text(chatInitials(g.name))),
            title: Text(g.name, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text('${g.memberUids.length} ${g.memberUids.length == 1 ? 'miembro' : 'miembros'}'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _select(g),
          ),
        )).toList());
      }),
      if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
    ],
  );

  Widget _buildConversation() => Column(children: [
    StreamBuilder<Map<String, ChatPresence>>(stream: _presence, builder: (context, snap) {
      final p = snap.data ?? const <String, ChatPresence>{};
      final online = p.values.where((value) => value.online).length;
      return Material(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              Expanded(child: Text('$online en línea · ${_selected!.memberUids.length} miembros', style: Theme.of(context).textTheme.labelMedium)),
              TextButton.icon(
                onPressed: _openGroupInfo,
                icon: const Icon(Icons.people_outline, size: 18),
                label: const Text('Ver grupo'),
              ),
            ],
          ),
        ),
      );
    }),
    StreamBuilder<Map<String, GroupChatTyping>>(stream: _typing, builder: (context, snapshot) {
      final typing = snapshot.data ?? const <String, GroupChatTyping>{};
      final names = typing.keys.where((uid) => uid != widget.uid).toList();
      if (names.isEmpty) return const SizedBox.shrink();
      final label = names.length == 1 ? '${names.first} está escribiendo…' : '${names.length} personas están escribiendo…';
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
        child: Align(alignment: Alignment.centerLeft, child: Text(label,
          key: const ValueKey('group-typing-indicator'),
          style: TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: Theme.of(context).colorScheme.primary))),
      );
    }),
    StreamBuilder<Map<String, GroupMemberPermissions>>(stream: _permissions, builder: (context, snapshot) {
      final own = snapshot.data?[widget.uid] ?? const GroupMemberPermissions();
      return Column(children: [
        if (_selected!.creatorUid == widget.uid || own.addUsers)
          Padding(padding: const EdgeInsets.fromLTRB(12, 8, 12, 2), child: Column(children: [
            TextField(controller: _inviteQuery, onChanged: _searchGroupUsers,
              decoration: InputDecoration(
                hintText: 'Buscar usuario para invitar',
                prefixIcon: const Icon(Icons.person_add_alt_1),
                filled: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
              )),
            if (_searchingUsers) const LinearProgressIndicator(),
            if (_searchResults.isNotEmpty) SizedBox(height: 150, child: ListView(
              shrinkWrap: true,
              children: _searchResults.map((user) => ListTile(
                dense: true, leading: CircleAvatar(child: Text(chatInitials(user.displayName))),
                title: Text(user.displayName), subtitle: Text('@${user.username}'),
                onTap: () => setState(() { _selectedInvitee = user; _searchResults = const []; _inviteQuery.text = '${user.displayName} (@${user.username})'; }),
              )).toList(),
            )),
            if (_selectedInvitee != null) Row(children: [
              Expanded(child: Text('Invitar a ${_selectedInvitee!.displayName} (@${_selectedInvitee!.username})')),
              IconButton(onPressed: _busy ? null : _invite, tooltip: 'Enviar invitación', icon: const Icon(Icons.person_add)),
            ]),
            if (!_searchingUsers && _inviteQuery.text.trim().length >= 2 && _selectedInvitee == null && _searchResults.isEmpty)
              const Align(alignment: Alignment.centerLeft, child: Text('No se encontraron usuarios públicos.')),
          ])),
        if (_selected!.creatorUid == widget.uid || own.managePermissions)
          Align(alignment: Alignment.centerRight, child: TextButton.icon(
            onPressed: _openMemberPermissions, icon: const Icon(Icons.manage_accounts), label: const Text('Permisos de miembros'),
          )),
      ]);
    }),
    Expanded(child: StreamBuilder<List<GroupChatMessage>>(stream: _messages, builder: (context, snap) {
      if (snap.hasError) return const Center(child: Text('No se pudieron cargar los mensajes.'));
      if (!snap.hasData) return const Center(child: CircularProgressIndicator());
      final messages = snap.data!;
      if (messages.isEmpty) return Center(child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.forum_outlined, size: 48),
          const SizedBox(height: 12),
          Text('Este grupo está listo', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          const Text('Envía el primer mensaje para iniciar la conversación.', textAlign: TextAlign.center),
        ]),
      ));
      return ListView.builder(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 16),
        itemCount: messages.length,
        itemBuilder: (context, index) {
          final message = messages[index];
          final mine = message.senderUid == widget.uid;
          final date = DateTime.fromMillisecondsSinceEpoch(message.timestamp).toLocal();
          final previous = index == 0 ? null : DateTime.fromMillisecondsSinceEpoch(messages[index - 1].timestamp).toLocal();
          final newDay = previous == null || previous.year != date.year || previous.month != date.month || previous.day != date.day;
          return Column(children: [
            if (newDay)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: DecoratedBox(
                  decoration: BoxDecoration(color: Theme.of(context).colorScheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(18)),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    child: Text(chatDayLabel(date), style: Theme.of(context).textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w700, letterSpacing: .6)),
                  ),
                ),
              ),
            Align(
              alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
              child: Container(
                constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .8),
                margin: const EdgeInsets.symmetric(vertical: 3),
                padding: const EdgeInsets.fromLTRB(13, 9, 11, 7),
                decoration: BoxDecoration(
                  color: mine ? Theme.of(context).colorScheme.primary : Theme.of(context).colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.only(
                    topLeft: const Radius.circular(18), topRight: const Radius.circular(18),
                    bottomLeft: Radius.circular(mine ? 18 : 5), bottomRight: Radius.circular(mine ? 5 : 18),
                  ),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  if (!mine) Align(alignment: Alignment.centerLeft, child: Text(message.senderUid, style: Theme.of(context).textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w700, color: Theme.of(context).colorScheme.primary))),
                  if (message.poll != null)
                    ChatPollMessage(
                      poll: message.poll!,
                      onVote: (option) => widget.repository.castPollVote(
                        uid: widget.uid,
                        groupId: _selected!.id,
                        messageId: message.id,
                        pollId: message.poll!.id,
                        optionId: option.id ?? '',
                      ),
                    ),
                  if (message.mediaType.isNotEmpty)
                    ChatMediaMessage(
                      mediaType: message.mediaType,
                      mediaUrl: message.mediaUrl,
                      thumbnailUrl: message.mediaThumbnail,
                      fileName: message.fileName,
                      audioDurationMs: message.audioDurationMs,
                      audioWaveform: message.audioWaveform,
                    ),
                  if (message.text.trim().isNotEmpty)
                    Align(alignment: Alignment.centerLeft, child: Text(message.text, style: TextStyle(color: mine ? Theme.of(context).colorScheme.onPrimary : Theme.of(context).colorScheme.onSurface, height: 1.3))),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(chatTimeLabel(date), style: Theme.of(context).textTheme.labelSmall?.copyWith(color: mine ? Theme.of(context).colorScheme.onPrimary.withValues(alpha: .75) : Theme.of(context).colorScheme.onSurfaceVariant)),
                      StreamChatReactionBar(
                        uid: widget.uid,
                        channelId: _selected!.id,
                        messageId: message.id,
                        reactions: message.reactions,
                        reactionByUid: message.reactionByUid,
                        iconColor: mine ? Theme.of(context).colorScheme.onPrimary : Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                      StreamChatMessageActions(
                        uid: widget.uid,
                        channelId: _selected!.id,
                        messageId: message.id,
                        messageText: message.text,
                        senderUserId: message.senderUid,
                        iconColor: mine
                            ? Theme.of(context).colorScheme.onPrimary.withValues(alpha: .75)
                            : Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ],
                  ),
                ]),
              ),
            ),
          ]);
        },
      );
    })),
    if (_error != null) Padding(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4), child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
    SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.fromLTRB(12, 8, 12, 10),
        padding: const EdgeInsets.fromLTRB(14, 4, 6, 4),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: .6)),
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            if (_supportsMedia)
              IconButton(
                tooltip: 'Crear encuesta',
                onPressed: _busy || _selected == null ? null : _createGroupPoll,
                icon: const Icon(Icons.poll_outlined),
              ),
              PopupMenuButton<String>(
                tooltip: 'Adjuntar archivo',
                enabled: !_busy,
                onSelected: _pickGroupAttachment,
                itemBuilder: (context) => const [
                  PopupMenuItem(value: 'image', child: Text('Galería / imagen')),
                  PopupMenuItem(value: 'gif', child: Text('GIF')),
                  PopupMenuItem(value: 'video', child: Text('Video')),
                  PopupMenuItem(value: 'document', child: Text('Documento')),
                ],
                icon: const Icon(Icons.attach_file),
              ),
          Expanded(child: TextField(
            key: const ValueKey('group-chat-composer'),
            controller: _message,
            minLines: 1,
            maxLines: 5,
            maxLength: 4000,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(hintText: 'Escribe un mensaje', border: InputBorder.none, counterText: ''),
            onChanged: (value) { _updateGroupTyping(value); _queueGroupDraftSave(); setState(() {}); },
            onSubmitted: (_) => _send(),
          )),
          IconButton.filled(
            key: const ValueKey('group-chat-send'),
            tooltip: 'Enviar mensaje',
            onPressed: _busy || _message.text.trim().isEmpty ? null : _send,
            icon: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.send_rounded),
          ),
          ]),
          if (_supportsMedia)
            Align(
              alignment: Alignment.centerRight,
              child: ChatVoiceNoteComposer(
                enabled: !_busy,
                busy: _busy,
                onSend: _sendGroupVoice,
              ),
            ),
        ]),
      ),
    ),
  ]);

}
