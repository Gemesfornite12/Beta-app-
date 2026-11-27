import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/chat/gif_file_validation.dart';

void main() {
  test('accepts both standard GIF signatures', () {
    expect(hasValidGifSignature([0x47, 0x49, 0x46, 0x38, 0x37, 0x61]), isTrue);
    expect(hasValidGifSignature([0x47, 0x49, 0x46, 0x38, 0x39, 0x61]), isTrue);
  });

  test('rejects non-GIF, truncated, and empty file headers', () {
    expect(hasValidGifSignature([]), isFalse);
    expect(hasValidGifSignature([0x47, 0x49, 0x46, 0x38, 0x39]), isFalse);
    expect(hasValidGifSignature([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A]), isFalse);
  });
}
