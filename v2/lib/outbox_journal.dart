import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

import 'e2ee.dart';

typedef _Row = Map<String,dynamic>;

/// SQLite handles atomic replacement and recovery. Only the random message ID
/// and insertion order are indexed. Each stored record is authenticated.
class OutboxJournal {
  const OutboxJournal._(this.path,this.scope,this.key);
  final String path,scope;
  final List<int> key;

  static Future<OutboxJournal> open(NexE2ee core,{Directory? directory,bool media=false})async{
    final root=directory??await getApplicationSupportDirectory();
    final scope=core.userId;
    final dir=Directory('${root.path}/outbox/${base64Url.encode(utf8.encode(scope))}');
    await dir.create(recursive:true);
    final identity=await core.identity();
    final secret=await Hkdf(hmac:Hmac.sha256(),outputLength:32).deriveKey(
      secretKey:SecretKey(await identity.extractPrivateKeyBytes()),
      nonce:utf8.encode(scope),info:utf8.encode(media?'NEXCHAT/media-outbox/v1':'NEXCHAT/local-outbox/v1'));
    return OutboxJournal._(media?'${dir.path}/media.sqlite':'${dir.path}/queue.sqlite',scope,await secret.extractBytes());
  }
  Future<List<_Row>> load()=>_onWorker(path,scope,key,null,[]);
  Future<void> commit(List<_Row> writes,List<String> deletes)async{
    if(writes.isNotEmpty||deletes.isNotEmpty)await _onWorker(path,scope,key,writes,deletes);
  }
}

// The isolate receives values only. It cannot retain the UI, an open HTTP
// client or the platform storage channel while the filesystem is syncing.
Future<List<_Row>> _onWorker(String path,String scope,List<int> bytes,
    List<_Row>? writes,List<String> deletes)=>Isolate.run(()async{
  final db=sqlite3.open(path);
  try{
    db.execute('PRAGMA busy_timeout=5000');
    db.execute('PRAGMA synchronous=FULL');
    db.execute('CREATE TABLE IF NOT EXISTS pending(id TEXT UNIQUE NOT NULL, sealed BLOB NOT NULL)');
    final aes=AesGcm.with256bits(),key=SecretKey(bytes);
    List<int> aad(String id)=>utf8.encode(jsonEncode(['NEXCHAT/outbox/v1',scope,id]));
    if(writes==null){
      final result=<_Row>[];
      for(final row in db.select('SELECT id,sealed FROM pending ORDER BY rowid')){
        final id=row['id'] as String;
        final box=SecretBox.fromConcatenation(row['sealed'] as Uint8List,nonceLength:12,macLength:16);
        final plain=await aes.decrypt(box,secretKey:key,aad:aad(id));
        final item=jsonDecode(utf8.decode(plain)) as _Row;
        if(item['id']!=id)throw const FormatException('Некорректная запись очереди');
        result.add(item);
      }
      return result;
    }
    final sealed=<String,Uint8List>{};
    for(final row in writes){
      final id=row['id'] as String;
      final box=await aes.encrypt(utf8.encode(jsonEncode(row)),secretKey:key,aad:aad(id));
      sealed[id]=box.concatenation();
    }
    db.execute('BEGIN IMMEDIATE');
    try{
      for(final id in deletes){db.execute('DELETE FROM pending WHERE id=?',[id]);}
      for(final entry in sealed.entries){
        db.execute('INSERT INTO pending(id,sealed) VALUES (?,?) ON CONFLICT(id) DO UPDATE SET sealed=excluded.sealed',
            [entry.key,entry.value]);
      }
      db.execute('COMMIT');
    }catch(_){db.execute('ROLLBACK');rethrow;}
    return <_Row>[];
  }finally{db.dispose();}
});
