import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/chat/chat_media_message.dart';
import 'package:omnistudio_flutter_prototype/network/satellite_data_mode.dart';

void main() {
  Widget host(Widget child) => MaterialApp(home: Scaffold(body: child));

  tearDown(() {
    SatelliteDataMode.isConstrained.value = false;
  });

  testWidgets('renders an image attachment with its network preview', (tester) async {
    await tester.pumpWidget(host(const ChatMediaMessage(
      mediaType: 'image',
      mediaUrl: 'https://cdn.example/image.jpg',
      fileName: 'image.jpg',
    )));
    expect(find.byKey(const ValueKey('chat-media-image')), findsOneWidget);
  });

  testWidgets('renders GIF as an image attachment', (tester) async {
    await tester.pumpWidget(host(const ChatMediaMessage(
      mediaType: 'gif',
      mediaUrl: 'https://cdn.example/reaction.gif',
      fileName: 'reaction.gif',
    )));
    expect(find.byKey(const ValueKey('chat-media-image')), findsOneWidget);
  });

  testWidgets('defers image download on constrained networks until requested', (tester) async {
    SatelliteDataMode.isConstrained.value = true;
    await tester.pumpWidget(host(const ChatMediaMessage(
      mediaType: 'image',
      mediaUrl: 'https://cdn.example/large.jpg',
      fileName: 'large.jpg',
    )));
    expect(find.byKey(const ValueKey('chat-media-image')), findsNothing);
    expect(find.text('Cargar imagen'), findsOneWidget);

    await tester.tap(find.text('Cargar imagen'));
    await tester.pump();
    expect(find.byKey(const ValueKey('chat-media-image')), findsOneWidget);
  });

  testWidgets('does not download video thumbnails on constrained networks', (tester) async {
    SatelliteDataMode.isConstrained.value = true;
    await tester.pumpWidget(host(const ChatMediaMessage(
      mediaType: 'video',
      mediaUrl: 'https://cdn.example/clip.mp4',
      thumbnailUrl: 'https://cdn.example/clip.jpg',
      fileName: 'clip.mp4',
    )));
    expect(find.byKey(const ValueKey('chat-media-video')), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-video-thumbnail')), findsNothing);
    expect(find.text('Video: descarga bajo demanda'), findsOneWidget);
  });

  testWidgets('renders a video preview and play affordance', (tester) async {
    await tester.pumpWidget(host(const ChatMediaMessage(
      mediaType: 'video',
      mediaUrl: 'https://cdn.example/clip.mp4',
      thumbnailUrl: 'https://cdn.example/clip.jpg',
      fileName: 'clip.mp4',
    )));
    expect(find.byKey(const ValueKey('chat-media-video')), findsOneWidget);
    expect(find.byIcon(Icons.play_circle_fill), findsOneWidget);
  });

  testWidgets('renders a downloadable document label', (tester) async {
    await tester.pumpWidget(host(const ChatMediaMessage(
      mediaType: 'document',
      mediaUrl: 'https://cdn.example/report.pdf',
      fileName: 'report.pdf',
    )));
    expect(find.text('report.pdf'), findsOneWidget);
    expect(find.byIcon(Icons.download_outlined), findsOneWidget);
  });

  testWidgets('renders remote audio player and duration', (tester) async {
    await tester.pumpWidget(host(const ChatMediaMessage(
      mediaType: 'audio',
      mediaUrl: 'https://cdn.example/voice.ogg',
      fileName: 'voice.ogg',
      audioDurationMs: 4200,
      audioWaveform: [0.1, 0.4, 0.8],
    )));
    expect(find.byKey(const ValueKey('chat-remote-voice-player')), findsOneWidget);
    expect(find.text('00:04'), findsOneWidget);
  });
}
