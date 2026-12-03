import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexchat/attachments.dart';

void main() {
  test('File contents are authenticated and bound to their chat', () async {
    final plain = Uint8List.fromList(utf8.encode('private file'));
    final sealed = await PrivateAttachment.seal('../photo.jpg', plain, 'chat');
    final descriptor = PrivateAttachment.parse(await sealed.file.descriptor());
    expect(descriptor.name,'photo.jpg');
    expect(await descriptor.open(sealed.ciphertext, 'chat'),plain);
    expect(sealed.ciphertext.length, plain.length + 28);
    await expectLater(descriptor.open(sealed.ciphertext, 'other'),throwsA(anything));
    sealed.ciphertext[14] ^= 1;
    await expectLater(descriptor.open(sealed.ciphertext, 'chat'),throwsA(anything));
  });

  test('Enforces the file limit as bytes arrive', () async {
    await expectLater(boundedRead(Stream.fromIterable([[1,2],[3]]), 2),throwsFormatException);
  });
}
