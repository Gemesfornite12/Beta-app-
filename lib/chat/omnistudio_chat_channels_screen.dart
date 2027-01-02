import 'package:flutter/material.dart';
import 'package:stream_chat_flutter/stream_chat_flutter.dart';

/// Inbox for the current Firebase-authenticated Stream Chat user.
class OmniStudioChatChannelsScreen extends StatefulWidget {
  const OmniStudioChatChannelsScreen({
    super.key,
    required this.client,
    this.title = 'Chat',
    this.onOpenLegacy,
  });
  final StreamChatClient client;
  final String title;
  final VoidCallback? onOpenLegacy;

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
          appBar: AppBar(
            title: Text(widget.title),
            actions: [
              if (widget.onOpenLegacy != null)
                IconButton(
                  key: const ValueKey('open-firebase-chat'),
                  tooltip: 'Abrir chat anterior (Firebase)',
                  icon: const Icon(Icons.history),
                  onPressed: widget.onOpenLegacy,
                ),
            ],
          ),
          body: StreamChannelListView(
            controller: _channels,
            padding: const EdgeInsets.symmetric(vertical: 6),
            itemBuilder: (context, channels, index, defaultTile) {
              final colors = Theme.of(context).colorScheme;
              return Container(
                margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: colors.outlineVariant.withValues(alpha: .45)),
                ),
                clipBehavior: Clip.antiAlias,
                child: defaultTile,
              );
            },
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

