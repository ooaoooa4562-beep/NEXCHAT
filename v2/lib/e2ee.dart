import 'dart:convert';
import 'dart:typed_data';
import 'dart:math';
import 'package:cryptography/cryptography.dart';
import 'secure_store.dart';

/// Experimental single-device core. Peer keys MUST be verified out of band.
/// Not a Double Ratchet implementation.
class NexE2ee {
  final _random = Random.secure();
  final _storage = const SecureStore();
  final _exchange = X25519();
  final _cipher = AesGcm.with256bits();
  final _kdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
  final String userId;
  NexE2ee(this.userId);
  Future<SimpleKeyPair>? _identity;
  Future<SimpleKeyPair> identity() => _identity ??= _loadIdentity();
  Future<SimpleKeyPair> _loadIdentity() async {
    final name = 'nexchat.e2ee.v1.$userId';
    final stored = await _storage.read(key: name);
    if (stored != null) {
      return _exchange.newKeyPairFromSeed(base64Decode(stored));
    }
    final seed = List<int>.generate(32, (_) => _random.nextInt(256));
    final pair = await _exchange.newKeyPairFromSeed(seed);
    await _storage.write(key: name, value: base64Encode(seed));
    return pair;
  }
  Future<String> publicKey(SimpleKeyPair pair) async =>
      base64Encode((await pair.extractPublicKey()).bytes);
  final _shared = Expando<Map<String,SecretKey>>('device shared secrets');
  Future<SecretKey> chatKey(SimpleKeyPair own, String verifiedPeerKey, String chatId) async {
    final cache=_shared[own]??=<String,SecretKey>{};
    var shared=cache[verifiedPeerKey];
    if(shared==null){
      final peer=base64Decode(verifiedPeerKey);
      if(peer.length!=32)throw const FormatException('Invalid peer key');
      shared=await _exchange.sharedSecretKey(keyPair:own,
        remotePublicKey:SimplePublicKey(peer,type:KeyPairType.x25519));
      if((await shared.extractBytes()).every((b)=>b==0))throw StateError('Invalid shared secret');
      if(cache.length>=24)cache.remove(cache.keys.first);
      cache[verifiedPeerKey]=shared;
    }
    return _kdf.deriveKey(secretKey:shared,
      nonce: utf8.encode(chatId), info: utf8.encode('NEXCHAT/E2EE/v1'));
  }
  Future<String> openLegacy(String envelope,String chat,String peerId,String sender) async {
    if(sender!=userId && sender!=peerId)throw StateError('Unknown legacy sender');
    final key=await pinned(peerId);
    if(key==null)throw StateError('Previously verified legacy key unavailable');
    return decrypt(envelope,await chatKey(await identity(),key,chat),chat,sender);
  }
  Future<String> fingerprint(String chatId,String peerId,String ownKey,String peerKey) async {
    final entries = [ [userId,ownKey], [peerId,peerKey] ]..sort((a,b)=>a[0].compareTo(b[0]));
    final hash=await Sha256().hash(utf8.encode(jsonEncode(['NEXCHAT/verify/v1',chatId,entries])));
    final hex=hash.bytes.map((v)=>v.toRadixString(16).padLeft(2,'0')).join().toUpperCase();
    return List.generate(16,(i)=>hex.substring(i*4,i*4+4)).join(' ');
  }
  String _pinName(String peerId)=>'nexchat.e2ee.pin.v1.$userId.$peerId';
  Future<String?> pinned(String peerId)=>_storage.read(key:_pinName(peerId));
  Future<void> pin(String peerId,String peerKey) async {
    final old=await pinned(peerId);
    if(old!=null&&old!=peerKey)throw StateError('Peer key changed');
    await _storage.write(key:_pinName(peerId),value:peerKey);
  }
  List<int> aad(String chatId, String senderId) =>
      utf8.encode(jsonEncode(['NEXCHAT/E2EE/v1', chatId, senderId]));
  Future<String> encrypt(String text, SecretKey key, String chatId, String senderId) async {
    final box = await _cipher.encrypt(utf8.encode(text), secretKey: key,
      nonce: _cipher.newNonce(), aad: aad(chatId, senderId));
    return jsonEncode({'v':1,'n':base64Encode(box.nonce),
      'c':base64Encode(box.cipherText),'t':base64Encode(box.mac.bytes)});
  }
  Future<String> decrypt(String envelope, SecretKey key, String chatId, String senderId) async {
    final data = jsonDecode(envelope) as Map<String,dynamic>;
    if (data['v'] != 1) throw FormatException('Unsupported version');
    final nonce = base64Decode(data['n'] as String);
    final tag = base64Decode(data['t'] as String);
    if (nonce.length != 12 || tag.length != 16) throw FormatException('Invalid envelope');
    final clear = await _cipher.decrypt(SecretBox(base64Decode(data['c'] as String),
      nonce: nonce, mac: Mac(tag)), secretKey: key, aad: aad(chatId, senderId));
    return utf8.decode(Uint8List.fromList(clear));
  }
}
