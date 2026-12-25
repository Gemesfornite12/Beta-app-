import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as legacy;
import 'package:stream_webrtc_flutter/stream_webrtc_flutter.dart' as stream;

void main() {
  test('Metered compatibility import resolves to Stream WebRTC renderer type', () {
    expect(legacy.RTCVideoRenderer, same(stream.RTCVideoRenderer));
  });

  test('Metered compatibility import resolves to Stream WebRTC media types', () {
    expect(legacy.MediaStream, same(stream.MediaStream));
    expect(legacy.MediaStreamTrack, same(stream.MediaStreamTrack));
    expect(legacy.RTCPeerConnection, same(stream.RTCPeerConnection));
  });
}
