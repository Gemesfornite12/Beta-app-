import 'dart:async';
import 'package:flutter/material.dart';
import 'group_chat.dart';

class GroupChatScreen extends StatefulWidget {
  const GroupChatScreen({super.key, required this.uid, required this.repository});
  final String uid;
  final GroupChatRepository repository;
  @override
  State<GroupChatScreen> createState() => _GroupChatScreenState();
}

class _GroupChatScreenState extends State<GroupChatScreen> {
  late Stream<List<GroupChat>> _groups;
  late Stream<List<GroupInvitation>> _invitations;
  GroupChat? _selected;
  Stream<List<GroupChatMessage>>? _messages;
  Stream<Map<String, ChatPresence>>? _presence;
  final _name = TextEditingController();
  final _inviteUid = TextEditingController();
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
    _name.dispose(); _inviteUid.dispose(); _message.dispose();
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
    if (_busy || group == null) return;
    setState(() { _busy = true; _error = null; });
    try { await widget.repository.invite(uid: widget.uid, groupId: group.id, inviteeUid: _inviteUid.text); _inviteUid.clear(); }
    catch (e) { _error = e.toString(); }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _select(GroupChat group) async {
    if (_selected != null) await widget.repository.setOffline(uid: widget.uid, groupId: _selected!.id);
    setState(() {
      _selected = group;
      _messages = widget.repository.watchMessages(uid: widget.uid, groupId: group.id);
      _presence = widget.repository.watchPresence(uid: widget.uid, groupId: group.id);
      _error = null;
    });
    try { await widget.repository.setOnline(uid: widget.uid, groupId: group.id); }
    catch (e) { if (mounted) setState(() => _error = e.toString()); }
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
          title: Text(g.name), subtitle: Text('${g.memberUids.length} miembros'),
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
    Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Row(children: [
      Expanded(child: TextField(controller: _inviteUid, decoration: const InputDecoration(labelText: 'UID del usuario a invitar'))),
      IconButton(onPressed: _busy ? null : _invite, tooltip: 'Invitar', icon: const Icon(Icons.person_add)),
    ])),
    StreamBuilder<Map<String, ChatPresence>>(stream: _presence, builder: (context, snap) {
      final p = snap.data ?? const <String, ChatPresence>{};
      return Padding(padding: const EdgeInsets.all(8), child: Wrap(spacing: 8, children: _selected!.memberUids.map((uid) {
        final online = p[uid]?.online == true;
        return Chip(avatar: Icon(Icons.circle, size: 10, color: online ? Colors.green : Colors.grey), label: Text(uid == widget.uid ? 'Tú' : uid));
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
