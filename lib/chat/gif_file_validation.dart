/// Checks the GIF87a/GIF89a file signature without decoding or rewriting frames.
bool hasValidGifSignature(List<int> bytes) {
  if (bytes.length < 6) return false;
  const gif87a = <int>[0x47, 0x49, 0x46, 0x38, 0x37, 0x61];
  const gif89a = <int>[0x47, 0x49, 0x46, 0x38, 0x39, 0x61];
  for (var index = 0; index < 6; index++) {
    if (bytes[index] != gif87a[index]) break;
    if (index == 5) return true;
  }
  for (var index = 0; index < 6; index++) {
    if (bytes[index] != gif89a[index]) return false;
  }
  return true;
}
