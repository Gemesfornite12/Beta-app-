import 'dart:async';
import 'package:flutter/material.dart';
import 'group_chat.dart';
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
  Stream<Map<String, GroupMemberPermissions>>? _permissions;
  final _name = TextEditingController();
  final _inviteQuery = TextEditingController();
  late final SocialRepository _socialRepository = widget.socialRepository ?? FirebaseSocialRepository();
  Timer? _searchDebounce;
  List<SocialUser> _searchResults = const [];
  SocialUser? _selectedInvitee;
  bool _searchingUsers = false;
  final _message = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _groups = widget.repository.watchGroups(widget.uid);
    _invitations = widget.repository.watchInvitations(widget.uid);
  }

  @override
  void dispose() {
    if (_selected != null) unawaited(widget.repository.setOffline(uid: widget.uid, groupId: _selected!.id));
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
    try { await widget.repository.invite(uid: widget.uid, groupId: group.id, inviteeUid: _selectedInvitee!.uid); _inviteQuery.clear(); _selectedInvitee = null; _searchResults = const []; }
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
    if (_selected != null) await widget.repository.setOffline(uid: widget.uid, groupId: _selected!.id);
    setState(() {
      _selected = group;
      _messages = widget.repository.watchMessages(uid: widget.uid, groupId: group.id);
      _presence = widget.repository.watchPresence(uid: widget.uid, groupId: group.id);
      _permissions = widget.repository.watchPermissions(uid: widget.uid, groupId: group.id);
      _error = null;
    });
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

  Future<void> _send() async {
    final group = _selected;
    if (_busy || group == null || _message.text.trim().isEmpty) return;
    setState(() { _busy = true; _error = null; });
    try { await widget.repository.sendMessage(uid: widget.uid, groupId: group.id, text: _message.text); _message.clear(); }
    catch (e) { _error = e.toString(); }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(_selected?.name ?? 'Grupos')),
    body: _selected == null ? _buildGroupList() : _buildConversation(),
  );

  Widget _buildGroupList() => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      TextField(controller: _name, maxLength: 80, decoration: const InputDecoration(labelText: 'Nombre del grupo')),
      Align(alignment: Alignment.centerRight, child: FilledButton.icon(onPressed: _busy ? null : _create, icon: const Icon(Icons.group_add), label: const Text('Crear grupo'))),
      const SizedBox(height: 16),
      const Text('Invitaciones recibidas', style: TextStyle(fontWeight: FontWeight.bold)),
      StreamBuilder<List<GroupInvitation>>(stream: _invitations, builder: (context, snap) {
        if (snap.hasError) return const Text('No se pudieron cargar las invitaciones.');
        if (!snap.hasData) return const LinearProgressIndicator();
        if (snap.data!.isEmpty) return const Text('No tienes invitaciones pendientes.');
        return Column(children: snap.data!.map((inv) => Card(child: ListTile(
          title: Text('Grupo ${inv.groupId}'), subtitle: Text('Invita: ${inv.inviterUid}'),
          trailing: Wrap(children: [
            IconButton(tooltip: 'Aceptar', onPressed: _busy ? null : () async { setState(() => _busy = true); try { await widget.repository.respondToInvitation(uid: widget.uid, invitation: inv, accept: true); } catch(e) { _error=e.toString(); } if(mounted)setState(()=>_busy=false); }, icon: const Icon(Icons.check)),
            IconButton(tooltip: 'Rechazar', onPressed: _busy ? null : () async { setState(() => _busy = true); try { await widget.repository.respondToInvitation(uid: widget.uid, invitation: inv, accept: false); } catch(e) { _error=e.toString(); } if(mounted)setState(()=>_busy=false); }, icon: const Icon(Icons.close)),
          ]),
        ))).toList());
      }),
      const SizedBox(height: 16),
      const Text('Mis grupos', style: TextStyle(fontWeight: FontWeight.bold)),
      StreamBuilder<List<GroupChat>>(stream: _groups, builder: (context, snap) {
        if (snap.hasError) return const Text('No se pudieron cargar tus grupos.');
        if (!snap.hasData) return const LinearProgressIndicator();
        if (snap.data!.isEmpty) return const Text('Todavía no perteneces a grupos.');
        return Column(children: snap.data!.map((g) => Card(child: ListTile(
          leading: const CircleAvatar(child: Icon(Icons.groups)),
          title: Text(g.name), subtitle: Text('${g.memberUids.length} ${g.memberUids.length == 1 ? 'miembro' : 'miembros'}'),
          onTap: () => _select(g),
        ))).toList());
      }),
      if (_error != null) Text(_error!, style: const TextStyle(color: Colors.red)),
    ],
  );

  Widget _buildConversation() => Column(children: [
    Align(alignment: Alignment.centerLeft, child: TextButton.icon(onPressed: () async {
      await widget.repository.setOffline(uid: widget.uid, groupId: _selected!.id);
      setState(() => _selected = null);
    }, icon: const Icon(Icons.arrow_back), label: const Text('Todos los grupos'))),
    StreamBuilder<Map<String, GroupMemberPermissions>>(stream: _permissions, builder: (context, snapshot) {
      final own = snapshot.data?[widget.uid] ?? const GroupMemberPermissions();
      return Column(children: [
        if (_selected!.creatorUid == widget.uid || own.addUsers)
          Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Column(children: [
            TextField(controller: _inviteQuery, onChanged: _searchGroupUsers,
              decoration: const InputDecoration(labelText: 'Buscar usuario por nombre o @usuario', prefixIcon: Icon(Icons.search))),
            if (_searchingUsers) const LinearProgressIndicator(),
            if (_searchResults.isNotEmpty) SizedBox(height: 160, child: ListView(
              shrinkWrap: true,
              children: _searchResults.map((user) => ListTile(
                dense: true, leading: CircleAvatar(child: Text(user.displayName.isEmpty ? '?' : user.displayName[0].toUpperCase())),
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
    StreamBuilder<Map<String, ChatPresence>>(stream: _presence, builder: (context, snap) {
      final p = snap.data ?? const <String, ChatPresence>{};
      return Padding(padding: const EdgeInsets.all(8), child: Wrap(spacing: 8, children: _selected!.memberUids.map((uid) {
        final online = p[uid]?.online == true;
        return ActionChip(
          avatar: Icon(Icons.circle, size: 10, color: online ? Colors.green : Colors.grey),
          label: Text(uid == widget.uid ? 'Tú' : uid),
          onPressed: uid == widget.uid ? null : () => _showMemberActions(uid),
        );
      }).toList()));
    }),
    Expanded(child: StreamBuilder<List<GroupChatMessage>>(stream: _messages, builder: (context, snap) {
      if (snap.hasError) return const Center(child: Text('No se pudieron cargar los mensajes.'));
      if (!snap.hasData) return const Center(child: CircularProgressIndicator());
      if (snap.data!.isEmpty) return const Center(child: Text('Envía el primer mensaje del grupo.'));
      return ListView(children: snap.data!.map((m) => ListTile(
        title: Text(m.senderUid == widget.uid ? 'Tú' : m.senderUid),
        subtitle: Text(m.text), isThreeLine: false,
      )).toList());
    })),
    if (_error != null) Text(_error!, style: const TextStyle(color: Colors.red)),
    SafeArea(child: Row(children: [
      Expanded(child: TextField(controller: _message, decoration: const InputDecoration(hintText: 'Mensaje del grupo'), onChanged: (_) => setState(() {}))),
      IconButton(onPressed: _busy || _message.text.trim().isEmpty ? null : _send, icon: const Icon(Icons.send)),
    ])),
  ]);
}
