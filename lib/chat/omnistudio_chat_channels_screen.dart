import 'package:flutter/material.dart';
import 'package:stream_chat_flutter/stream_chat_flutter.dart';

/// Inbox for the current Firebase-authenticated Stream Chat user.
class OmniStudioChatChannelsScreen extends StatefulWidget {
  const OmniStudioChatChannelsScreen({
    super.key,
    required this.client,
    this.title = 'Mensajes',
  });
  final StreamChatClient client;
  final String title;

  @override
  State<OmniStudioChatChannelsScreen> createState() =>
      _OmniStudioChatChannelsScreenState();
}

class _OmniStudioChatChannelsScreenState
    extends State<OmniStudioChatChannelsScreen> {
  late final StreamChannelListController _channels;

  @override
  void initState() {
    super.initState();
    final currentUser = widget.client.state.currentUser;
    if (currentUser == null) {
      throw StateError('Conecta Stream antes de abrir la bandeja.');
    }
    _channels = StreamChannelListController(
      client: widget.client,
      filter: Filter.in_('members', [currentUser.id]),
      channelStateSort: const [
        SortOption<ChannelState>.desc('last_message_at'),
      ],
    );
  }

  @override
  void dispose() {
    _channels.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => StreamChat(
        client: widget.client,
        child: Scaffold(
          appBar: AppBar(title: Text(widget.title)),
          body: StreamChannelListView(
            controller: _channels,
            onChannelTap: (channel) {
              Navigator.of(context).push<void>(MaterialPageRoute(
                builder: (_) => StreamChat(
                  client: widget.client,
                  child: StreamChannel(
                    channel: channel,
                    child: const StreamChannelPage(),
                  ),
                ),
              ));
            },
          ),
        ),
      );
}
