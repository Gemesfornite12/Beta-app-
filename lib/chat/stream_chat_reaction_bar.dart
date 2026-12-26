import 'package:flutter/material.dart';

import 'stream_chat_bridge.dart';

const chatMessageReactionChoices = <String>['👍', '❤️', '😂', '😍', '😮', '😢', '🙏'];

String toggleChatMessageReaction(String current, String selected) =>
    current == selected ? '' : selected;

class StreamChatReactionBar extends StatelessWidget {
  const StreamChatReactionBar({
    super.key,
    required this.uid,
    required this.channelId,
    required this.messageId,
    this.reactions = '',
    this.reactionByUid = const {},
    this.iconColor,
  });

  final String uid;
  final String channelId;
  final String messageId;
  final String reactions;
  final Map<String, String> reactionByUid;
  final Color? iconColor;

  Future<void> _choose(BuildContext context) async {
    final current = reactionByUid[uid] ?? '';
    final selected = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Wrap(
          alignment: WrapAlignment.spaceEvenly,
          children: [
            for (final emoji in chatMessageReactionChoices)
              IconButton(
                tooltip: 'Reaccionar $emoji',
                onPressed: () => Navigator.pop(context, emoji),
                icon: Text(emoji, style: const TextStyle(fontSize: 28)),
              ),
            TextButton(
              onPressed: () => Navigator.pop(context, ''),
              child: const Text('Quitar reacción'),
            ),
          ],
        ),
      ),
    );
    if (selected == null || !context.mounted) return;
    try {
      await StreamChatBridge.instance.setReaction(
        uid: uid,
        channelId: channelId,
        messageId: messageId,
        reaction: toggleChatMessageReaction(current, selected),
      );
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.toString().replaceFirst('Bad state: ', ''))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (reactions.isEmpty && reactionByUid.isEmpty) {
      return IconButton(
        key: ValueKey('stream-chat-react-$messageId'),
        tooltip: 'Reaccionar',
        visualDensity: VisualDensity.compact,
        onPressed: () => _choose(context),
        icon: Icon(Icons.add_reaction_outlined, size: 18, color: iconColor),
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (reactions.isNotEmpty)
          Flexible(
            child: Text(
              reactions,
              key: ValueKey('stream-chat-reactions-$messageId'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 14),
            ),
          ),
        IconButton(
          key: ValueKey('stream-chat-react-$messageId'),
          tooltip: reactionByUid[uid] == null ? 'Reaccionar' : 'Cambiar reacción',
          visualDensity: VisualDensity.compact,
          onPressed: () => _choose(context),
          icon: Icon(Icons.add_reaction_outlined, size: 18, color: iconColor),
        ),
      ],
    );
  }
}
