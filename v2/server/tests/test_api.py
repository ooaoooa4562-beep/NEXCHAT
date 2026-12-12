"""Exercise the HTTP and WebSocket contracts using a disposable PostgreSQL schema."""
import base64
import json
import os
import sys
from contextlib import nullcontext
from pathlib import Path
from uuid import uuid4

import psycopg
import pytest
from cryptography.hazmat.primitives.asymmetric import ed25519, x25519
from fastapi.testclient import TestClient
from psycopg import sql

SERVER = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(SERVER))
import main


@pytest.fixture()
def api(monkeypatch):
    # Never fall back to the application's DATABASE_URL.
    dsn = os.environ["NEXCHAT_TEST_DATABASE_URL"]
    schema = "nex_test_" + uuid4().hex
    with psycopg.connect(dsn, autocommit=True) as admin:
        admin.execute(sql.SQL("CREATE SCHEMA {}").format(sql.Identifier(schema)))
        def connect():
            return psycopg.connect(dsn, options=f"-csearch_path={schema}")
        try:
            with connect() as conn:
                migrations = sorted((SERVER / "migrations").glob("*.sql"))
                for migration in migrations:
                    conn.execute(migration.read_text())
                conn.execute(migrations[-1].read_text())
            # Exercise the production pool against the disposable schema.
            with main.make_db_pool(dsn, options=f"-csearch_path={schema}") as pool:
                monkeypatch.setattr(main, "db", pool.connection)
                # Independent tests have independent limiter state.
                main.limits.clear()
                with TestClient(main.app) as client:
                    yield client
        finally:
            admin.execute(sql.SQL("DROP SCHEMA {} CASCADE").format(sql.Identifier(schema)))


def account(name):
    with main.db() as conn:
        uid = conn.execute("INSERT INTO users(email,username,password_hash,email_verified) "
                           "VALUES (%s,%s,%s,true) RETURNING id",
                           (name+"@example.org",name,main.DUMMY_HASH)).fetchone()[0]
        token = main.session(conn, uid)["access_token"]
    return str(uid), token


def auth(token):
    return {"Authorization": "Bearer " + token}


def b64(raw):
    return base64.b64encode(raw).decode()


def signature(key, parts):
    return b64(key.sign(main.canonical(parts).encode()))


def device(api, token):
    enc = b64(x25519.X25519PrivateKey.generate().public_key().public_bytes_raw())
    key = ed25519.Ed25519PrivateKey.generate()
    sig = b64(key.public_key().public_bytes_raw())
    proof = signature(key, ["NEXCHAT/device/register/v2",main.digest(token),enc,sig])
    response = api.put("/e2ee/device", headers=auth(token), json={
        "encryption_key":enc,"signing_key":sig,"signature":proof,"label":"Test client"})
    assert response.status_code == 200, response.text
    return response.json(), key


def test_registration_verification_login_and_sessions(api, monkeypatch):
    mail = []
    def accept_mail(req, timeout):
        assert req.full_url == "https://api.resend.com/emails"
        payload = json.loads(req.data)
        assert payload["to"] == ["user@example.org"]
        mail.append(payload["text"].split()[-1])
        return nullcontext(type("Accepted", (), {"status":200})())
    monkeypatch.setenv("RESEND_API_KEY", "local-test")
    monkeypatch.setattr("urllib.request.urlopen", accept_mail)
    password = "testing a local account"
    credentials = {"email":"user@example.org","password":password}
    assert api.get("/health").json()["database"] == "connected"
    assert api.post("/auth/register",json={**credentials,"username":"local_user"}).status_code == 201
    assert api.post("/auth/login",json=credentials).status_code == 403
    assert api.post("/auth/resend",json=credentials).is_success
    assert api.post("/auth/verify",json={"token":mail[0]}).status_code == 400
    assert api.post("/auth/verify",json={"token":mail[1]}).is_success
    a = auth(api.post("/auth/login",json=credentials).json()["access_token"])
    b = auth(api.post("/auth/login",json=credentials).json()["access_token"])
    sessions = api.get("/sessions",headers=a).json()
    other = next(s["id"] for s in sessions if not s["current"])
    assert api.delete(f"/sessions/{other}",headers=a).is_success
    assert api.get("/auth/me",headers=b).status_code == 401
    assert api.put("/auth/cloud-password",headers=a,json={
        "password":password,"new_cloud":"a distinct second password"}).is_success
    assert api.post("/auth/login",json=credentials).json()["cloud_password_required"]
    c = auth(api.post("/auth/login",json={**credentials,"cloud_password":"a distinct second password"}).json()["access_token"])
    assert api.delete("/sessions/others",headers=a).is_success
    assert api.get("/auth/me",headers=c).status_code == 401
    assert api.post("/auth/logout",headers=a).is_success
    assert api.get("/auth/me",headers=a).status_code == 401


def test_private_chat_lifecycle(api):
    aid, at = account("alice")
    bid, bt = account("bravo")
    _, ct = account("charlie")
    a, b = auth(at), auth(bt)
    alice, key = device(api, at)
    bob, _ = device(api, bt)
    device(api, ct)
    chat = api.post("/chats",headers=a,json={"username":"bravo"}).json()["id"]
    path = f"/chats/{chat}/messages"
    roster = api.get(f"/chats/{chat}/devices",headers=a).json()
    assert {r["user_id"] for r in roster} == {aid,bid}
    assert api.get(path,headers=auth(ct)).status_code == 404
    # The Flutter tests exercise authenticated encryption; the API only sees bytes.
    box = json.dumps({"v":1,"n":b64(os.urandom(12)),"t":b64(os.urandom(16)),"c":b64(os.urandom(20))})
    payload = main.canonical({"id":str(uuid4()),"sender":alice["id"],"boxes":{r["id"]:box for r in roster}})
    body = {"body":main.canonical({"v":2,"payload":payload,"sig":signature(key,["NEXCHAT/message/v2",chat,payload])})}
    def action(who, verb):
        return api.put(f"{path}/{mid}",headers=who,json={"action":verb})
    assert api.post(path,headers=a,json={"body":"plaintext"}).status_code == 422
    sent = api.post(path,headers=a,json=body)
    assert sent.status_code == 201, sent.text
    mid = sent.json()["id"]
    assert api.get(path,headers=b,params={"before":mid}).json() == []
    with api.websocket_connect(f"/ws/chats/{chat}") as socket:
        socket.send_json({"token":bt})
        assert socket.receive_json()[0]["body"] == body["body"]
    content = os.urandom(40)
    file_payload = json.loads(payload)
    file_payload["id"] = str(uuid4())
    file_payload = main.canonical(file_payload)
    envelope = main.canonical({"v":2,"payload":file_payload,
        "sig": signature(key,["NEXCHAT/message/v2",chat,file_payload])}).encode()
    frame = len(envelope).to_bytes(4,"big")+envelope+content
    upload = api.post(f"/chats/{chat}/attachments",headers={**a,"Content-Type":"application/octet-stream"},content=frame)
    assert upload.status_code == 201, upload.text
    file_id = upload.json()["id"]
    download = f"{path}/{file_id}/attachment"
    part = api.get(download,headers={**b,"Range":"bytes=15-"})
    assert part.status_code == 206 and part.content == content[15:]
    assert part.headers["Content-Range"] == "bytes 15-39/40"
    assert api.get(download,headers={**b,"Range":"bytes=50-"}).status_code == 416
    assert api.get(download,headers=b).content == content
    assert api.get(download,headers=auth(ct)).status_code == 404
    transfer = uuid4()
    obj = json.loads(file_payload)
    obj["id"] = str(transfer)
    inner = main.canonical(obj)
    signed = main.canonical({"v":2,"payload":inner,"sig":signature(key,["NEXCHAT/message/v2",chat,inner])}).encode()
    blob = os.urandom(600000)
    packet = len(signed).to_bytes(4,"big")+signed+blob
    def put_part(user, start):
        return api.put(f"/chats/{chat}/attachments/{transfer}",params={"offset":start,"total":len(packet)},
                       headers={**user,"Content-Type":"application/octet-stream"},content=packet[start:start+524288])
    assert put_part(a,0).json()=={"offset":524288}
    assert put_part(a,0).json()=={"offset":524288}
    assert put_part(b,524288).status_code==410
    result = put_part(a,524288).json()
    assert api.get(f"{path}/{result['id']}/attachment",headers=b).content==blob
    assert put_part(a,0).is_success and put_part(a,524288).json()==result
    assert api.put(f"{path}/{result['id']}",headers=a,json={"action":"remove"}).is_success
    assert api.put(f"{path}/{file_id}",headers=b,json={"action":"hide"}).is_success
    assert api.get(download,headers=b).status_code == 404
    assert api.get(download,headers=a).content == content
    assert api.put(f"{path}/{file_id}",headers=a,json={"action":"remove"}).is_success
    assert api.get(download,headers=a).status_code == 404
    assert action(b,"remove").status_code == 403
    assert action(auth(ct),"pin").status_code == 404
    assert action(b,"save").is_success
    assert api.get(path,headers=b,params={"saved":True}).json()[0]["saved"]
    assert api.get(path,headers=a,params={"saved":True}).json() == []
    assert action(b,"pin").is_success
    assert api.get(path,headers=a,params={"pinned":True}).json()[0]["pinned"]
    assert action(b,"hide").is_success
    assert api.get(path,headers=b).json() == []
    assert len(api.get(path,headers=a).json()) == 1
    assert action(a,"remove").is_success
    assert api.get(path,headers=a).json() == []
    assert api.post(path,headers=a,json=body).status_code == 409
    assert api.put("/profile/me",headers=b,json={"username":"bravo","first_name":"B","last_name":"","bio":"profile"}).is_success
    assert api.get("/chats",headers=a).json()[0]["bio"] == "profile"
    privacy = api.get("/privacy",headers=b).json()
    assert api.put("/privacy",headers=b,json={**privacy,"bio_visibility":"none","message_permission":"none"}).is_success
    assert api.get("/chats",headers=a).json()[0]["bio"] is None
    assert api.post(path,headers=a,json=body).status_code == 403
    assert api.put("/privacy/blocked/alice",headers=b).is_success
    assert api.get("/privacy/blocked",headers=b).json()[0]["id"] == aid
    assert api.post("/chats",headers=a,json={"username":"bravo"}).status_code == 403
    assert api.delete(f"/privacy/blocked/{aid}",headers=b).is_success
    legacy = b64(x25519.X25519PrivateKey.generate().public_key().public_bytes_raw())
    assert api.put("/keys/me",headers=a,json={"key":legacy}).is_success
    assert api.get(f"/chats/{chat}/key",headers=b).json()["key"] == legacy


def test_new_device_can_send_without_approval_and_revocation_still_works(api):
    uid, first = account("primary")
    _, peer = account("friend")
    actor, key = device(api, first)
    recipient, _ = device(api, peer)
    chat = api.post("/chats",headers=auth(first),json={"username":"friend"}).json()["id"]
    path = f"/chats/{chat}/messages"
    with main.db() as conn:
        second = main.session(conn, uid)["access_token"]
    newcomer, new_key = device(api, second)
    assert newcomer["state"] == "active"
    assert api.get(path,headers=auth(second)).status_code == 200
    roster = api.get(f"/chats/{chat}/devices",headers=auth(second)).json()
    assert {r["id"] for r in roster} == {actor["id"],recipient["id"],newcomer["id"]}
    logical = str(uuid4())
    box = main.canonical({"v":1,"n":b64(os.urandom(12)),"t":b64(os.urandom(16)),"c":b64(os.urandom(8))})
    payload = main.canonical({"id":logical,"sender":newcomer["id"],"boxes":{r["id"]:box for r in roster}})
    envelope = main.canonical({"v":2,"payload":payload,"sig":signature(new_key,["NEXCHAT/message/v2",chat,payload])})
    response = api.post(path,headers=auth(second),json={"body":envelope,"retry_id":logical})
    assert response.status_code == 201,response.text
    rows = api.get("/e2ee/devices",headers=auth(first)).json()
    target = next(d for d in rows if d["id"] == newcomer["id"])
    # Simulate an older application's pending device, then register again.
    with main.db() as conn:
        conn.execute("UPDATE e2ee_devices SET state='pending' WHERE id=%s",(target["id"],))
    assert api.get(path,headers=auth(second)).status_code == 403
    proof = signature(new_key,["NEXCHAT/device/register/v2",main.digest(second),target["encryption_key"],target["signing_key"]])
    registration={"encryption_key":target["encryption_key"],"signing_key":target["signing_key"],"signature":proof,"label":"QA"}
    assert api.put("/e2ee/device",headers=auth(second),json=registration).json()["state"] == "active"
    parts = ["NEXCHAT/device/action/v2",main.digest(first),"revoke",actor["id"],
             target["id"],target["encryption_key"],target["signing_key"]]
    assert api.post(f"/e2ee/devices/{target['id']}/revoke",headers=auth(first),json={"signature":signature(key,parts)}).is_success
    assert api.get(path,headers=auth(second)).status_code == 401
    with main.db() as conn:
        third = main.session(conn,uid)["access_token"]
    registration["signature"]=signature(new_key,["NEXCHAT/device/register/v2",main.digest(third),target["encryption_key"],target["signing_key"]])
    assert api.put("/e2ee/device",headers=auth(third),json=registration).status_code == 409


def test_session_maintenance_only_expires_elapsed_sessions(api):
    uid, active = account("session_owner")
    with main.db() as conn:
        stale = main.session(conn, uid)["access_token"]
        conn.execute("UPDATE sessions SET expires_at=now()-interval '1 hour' WHERE token_hash=%s",
                     (main.digest(stale),))
    main.purge_expired_sessions()
    with main.db() as conn:
        assert conn.execute("SELECT count(*) FROM sessions WHERE user_id=%s",(uid,)).fetchone() == (1,)
    assert api.get("/auth/me",headers=auth(active)).is_success


def test_contact_profile_and_music_permissions(api):
    alice, at=account("music_alice")
    bob, bt=account("music_bob")
    _, stranger=account("music_stranger")
    chat=api.post("/chats",headers=auth(at),json={"username":"music_bob"}).json()["id"]
    sample=b"ID3"+b"test sample"
    uploaded=api.post("/profile/music",params={"title":"Test","artist":"Artist"},headers=auth(at),content=sample)
    assert uploaded.status_code==201,uploaded.text
    track=uploaded.json()["id"]
    assert api.get(f"/profile/music/{track}/audio",headers=auth(stranger)).status_code==404
    assert api.get(f"/profile/music/{track}/audio",headers=auth(bt)).content==sample
    p=api.get(f"/chats/{chat}/contact",headers=auth(bt)).json()
    assert p["username"]=="music_alice" and p["tracks"][0]["id"]==track
    assert api.put(f"/chats/{chat}/contact",headers=auth(bt),json={"alias":"Friend","muted":True}).status_code==200
    assert api.get(f"/chats/{chat}/contact",headers=auth(bt)).json()["alias"]=="Friend"
    assert api.get(f"/chats/{chat}/contact",headers=auth(stranger)).status_code==404
    assert api.post(f"/profile/music/{track}/copy",headers=auth(bt)).status_code==201
    assert len(api.get("/profile/music",headers=auth(bt)).json())==1
    assert api.post(f"/chats/{chat}/report",headers=auth(bt),json={"reason":"spam"}).status_code==201
    assert api.put("/privacy/blocked/music_bob",headers=auth(at),json={}).status_code==200
    assert api.get(f"/profile/music/{track}/audio",headers=auth(bt)).status_code==404
    assert api.get(f"/chats/{chat}/contact",headers=auth(bt)).json()["tracks"]==[]
    assert api.delete(f"/profile/music/{track}",headers=auth(bt)).status_code==200
    assert len(api.get("/profile/music",headers=auth(at)).json())==1
    assert api.delete(f"/profile/music/{track}",headers=auth(at)).status_code==200
    assert api.get("/profile/music",headers=auth(at)).json()==[]


def test_premium_limits_expiration_and_reply_cooldown(api):
    uid,at=account("premium_alice")
    _,bt=account("premium_bob")
    a,b=auth(at),auth(bt)
    alice,key=device(api,at)
    bob,bkey=device(api,bt)
    chat=api.post("/chats",headers=a,json={"username":"premium_bob"}).json()["id"]
    roster=api.get(f"/chats/{chat}/devices",headers=a).json()
    path=f"/chats/{chat}/messages"
    def body(sender,signer,size):
        box=json.dumps({"v":1,"n":b64(os.urandom(12)),"t":b64(os.urandom(16)),"c":b64(os.urandom(size))})
        payload=main.canonical({"id":str(uuid4()),"sender":sender["id"],"boxes":{r["id"]:box for r in roster}})
        return {"body":main.canonical({"v":2,"payload":payload,"sig":signature(signer,["NEXCHAT/message/v2",chat,payload])})}
    status=api.get("/premium",headers=a).json()
    assert status["active"] is False and status["price_usd_cents"]==99
    assert api.post(path,headers=a,json=body(alice,key,3000)).status_code==413
    incoming=api.post(path,headers=b,json=body(bob,bkey,20)).json()["id"]
    claim=f"/chats/{chat}/premium/auto-reply"
    assert api.post(claim,headers=a,json={"message_id":incoming}).status_code==403
    with main.db() as conn:
        conn.execute("UPDATE users SET premium_until=now()+interval '1 day' WHERE id=%s",(uid,))
    assert api.get("/premium",headers=a).json()["text_bytes"]==5600
    assert api.post(path,headers=a,json=body(alice,key,5600)).status_code==201
    assert api.post(path,headers=a,json=body(alice,key,5601)).status_code==413
    assert api.post(claim,headers=a,json={"message_id":incoming}).json()["claimed"] is True
    assert api.post(claim,headers=a,json={"message_id":incoming}).json()["claimed"] is False
    with main.db() as conn:
        conn.execute("UPDATE users SET premium_until=now()-interval '1 second' WHERE id=%s",(uid,))
    assert api.get("/premium",headers=a).json()["active"] is False
    assert api.post(path,headers=a,json=body(alice,key,3000)).status_code==413


def test_google_play_entitlement(api, monkeypatch):
    from cryptography.fernet import Fernet
    from datetime import datetime, timedelta, timezone
    import play_billing as play
    uid,token=account("play_alice")
    other,other_token=account("play_bob")
    monkeypatch.setenv("GOOGLE_PLAY_TOKEN_KEY",Fernet.generate_key().decode())
    expiry=datetime.now(timezone.utc)+timedelta(days=30)
    data={"externalAccountIdentifiers":{"obfuscatedExternalAccountId":play.account_id(uid)},
          "subscriptionState":"SUBSCRIPTION_STATE_ACTIVE",
          "lineItems":[{"productId":play.PRODUCT,"offerDetails":{"basePlanId":play.BASE_PLAN},"expiryTime":expiry.isoformat()}]}
    monkeypatch.setattr(play,"verify",lambda purchase,owner:play.inspect_purchase(data,owner))
    body={"purchase_token":"test_purchase_token_123"}
    path="/premium/google-play/verify"
    assert api.post(path,headers=auth(other_token),json=body).status_code==403
    assert api.post(path,headers=auth(token),json=body).json()["active"] is True
    assert api.get("/premium",headers=auth(token)).json()["active"] is True
    assert api.post(path,headers=auth(token),json=body).status_code==200
    with main.db() as conn:
        row=conn.execute("SELECT token_cipher FROM google_play_subscriptions WHERE user_id=%s",(uid,)).fetchone()
        assert body["purchase_token"].encode() not in bytes(row[0])
    data["subscriptionState"]="SUBSCRIPTION_STATE_ON_HOLD"
    assert api.post(path,headers=auth(token),json=body).json()["active"] is False
    assert api.get("/premium",headers=auth(token)).json()["active"] is False


def test_stories_visibility_expiry_reactions_and_owner_controls(api):
    aid,at=account("story_alice")
    bid,bt=account("story_bob")
    _,ct=account("story_stranger")
    a,b,c=auth(at),auth(bt),auth(ct)
    assert api.post("/chats",headers=a,json={"username":"story_bob"}).status_code==200
    def publish(audience):
        response=api.post("/stories",params={"kind":"text","audience":audience},
                          headers={**a,"X-Story-Caption":b64("Привет".encode())},content=b"")
        assert response.status_code==201,response.text
        return response.json()["id"]
    private=publish("self")
    shared=publish("chats")
    assert {s["id"] for s in api.get("/stories",headers=a).json()}=={private,shared}
    assert [s["id"] for s in api.get("/stories",headers=b).json()]==[shared]
    assert api.get("/stories",headers=c).json()==[]
    path=f"/stories/{shared}"
    assert api.post(f"/stories/{private}/view",headers=b).status_code==404
    assert api.post(path+"/view",headers=c).status_code==404
    assert api.get(path+"/media",headers=c).status_code==404
    assert api.post(path+"/view",headers=b).status_code==200
    assert api.post(path+"/view",headers=b).status_code==200
    assert api.put(path+"/reaction",headers=b,json={"reaction":"🔥"}).status_code==200
    views=api.get(path+"/views",headers=a).json()
    assert views["count"]==1 and views["viewers"][0]["reaction"]=="🔥"
    assert api.get(path+"/views",headers=b).status_code==404
    assert api.delete(path,headers=b).status_code==404
    assert api.post(path+"/report",headers=b,json={"reason":"spam"}).status_code==201
    assert api.put("/privacy/blocked/story_bob",headers=a,json={}).status_code==200
    assert api.get("/stories",headers=b).json()==[]
    assert api.post(path+"/view",headers=b).status_code==404
    with main.db() as conn:
        conn.execute("UPDATE stories SET expires_at=now()-interval '1 second' WHERE id=%s",(shared,))
    assert api.get(path+"/views",headers=a).status_code==404
    main.purge_expired_stories()
    with main.db() as conn:
        assert conn.execute("SELECT count(*) FROM stories WHERE id=%s",(shared,)).fetchone()[0]==0
    assert api.delete(f"/stories/{private}",headers=a).status_code==200


def test_close_friends_status_and_story_polls(api):
    aid,at=account("close_alice")
    bid,bt=account("close_bob")
    cid,ct=account("close_charlie")
    a,b,c=auth(at),auth(bt),auth(ct)
    assert api.post("/chats",headers=a,json={"username":"close_bob"}).status_code==200
    assert api.post("/chats",headers=a,json={"username":"close_charlie"}).status_code==200
    assert api.get("/profile/status",headers=a).json()["nex_id"]==aid
    assert api.put("/profile/status",headers=a,json={"emoji":"🔥"}).status_code==200
    assert api.get("/profile/status",headers=a).json()["emoji"]=="🔥"
    assert api.put("/stories/close-friends",headers=a,json={"ids":[aid]}).status_code==422
    assert api.put("/stories/close-friends",headers=a,json={"ids":[bid]}).status_code==200
    r=api.post("/stories",headers={**a,"X-Story-Caption":b64(b"Hello")},params={"kind":"text","audience":"close"},content=b"")
    assert r.status_code==201,r.text
    story=r.json()["id"]
    assert [s["id"] for s in api.get("/stories",headers=b).json()]==[story]
    assert api.get("/stories",headers=c).json()==[]
    path=f"/stories/{story}"
    data={"question":"Choose","options":["A","B"]}
    assert api.put(path+"/poll",headers=b,json=data).status_code==404
    assert api.put(path+"/poll",headers=a,json=data).status_code==200
    assert api.get(path+"/poll",headers=c).status_code==404
    assert api.get(path+"/poll",headers=b).json()["poll"]["counts"] is None
    assert api.put(path+"/vote",headers=b,json={"choice":3}).status_code==422
    assert api.put(path+"/vote",headers=b,json={"choice":0}).status_code==200
    assert api.put(path+"/vote",headers=b,json={"choice":1}).status_code==200
    assert api.get(path+"/poll",headers=a).json()["poll"]["counts"]==[0,1]
    assert api.put("/stories/close-friends",headers=a,json={"ids":[]}).status_code==200
    assert api.get(path+"/poll",headers=b).status_code==404


def test_story_retention_questions_and_birthday(api):
    aid,at=account("retain_alice")
    bid,bt=account("retain_bob")
    _,ct=account("retain_charlie")
    a,b,c=auth(at),auth(bt),auth(ct)
    chat=api.post("/chats",headers=a,json={"username":"retain_bob"}).json()["id"]
    assert api.put("/profile/birthday",headers=a,json={"month_day":"02-30","shared":True}).status_code==422
    assert api.put("/profile/birthday",headers=a,json={"month_day":"02-29","shared":False}).status_code==200
    assert api.get(f"/chats/{chat}/contact",headers=b).json()["birthday_md"] is None
    assert api.put("/profile/birthday",headers=a,json={"month_day":"02-29","shared":True}).status_code==200
    assert api.get(f"/chats/{chat}/contact",headers=b).json()["birthday_md"]=="02-29"
    r=api.post("/stories",headers={**a,"X-Story-Caption":b64(b"Retain")},params={"kind":"text","audience":"chats"},content=b"")
    assert r.status_code==201,r.text
    story=r.json()["id"]
    path=f"/stories/{story}"
    assert api.put(path+"/question",headers=a,json={"prompt":"What do you think?"}).status_code==200
    assert api.put(path+"/answer",headers=b,json={"answer":"Hello"}).status_code==200
    assert api.get(path+"/question",headers=a).json()["answers"][0]["answer"]=="Hello"
    assert api.get(path+"/question",headers=c).status_code==404
    assert api.put(path+"/retention",headers=b,json={"archived":True,"featured":False}).status_code==404
    assert api.put(path+"/retention",headers=a,json={"archived":True,"featured":False}).status_code==200
    with main.db() as conn:
        conn.execute("UPDATE stories SET expires_at=now()-interval '1 second' WHERE id=%s",(story,))
    main.purge_expired_stories()
    assert api.get(path+"/question",headers=b).status_code==404
    assert len(api.get("/stories",headers=a,params={"mode":"archive"}).json())==1
    assert api.get("/stories",headers=b,params={"mode":"archive","owner":aid}).json()==[]
    assert api.put(path+"/retention",headers=a,json={"archived":True,"featured":True}).status_code==200
    assert api.get("/stories",headers=b).json()==[]
    assert len(api.get("/stories",headers=b,params={"mode":"featured","owner":aid}).json())==1
    assert api.get("/stories",headers=c,params={"mode":"featured","owner":aid}).json()==[]
    assert api.put(path+"/retention",headers=a,json={"archived":False,"featured":False}).status_code==200
    main.purge_expired_stories()
    assert api.get(path+"/question",headers=a).status_code==404
    assert api.get("/auth/login-events",headers=a).status_code==200


def test_nex_ai_explicit_consent_and_provider_contract(api,monkeypatch):
    import requests
    _,token=account("ai_alice")
    a=auth(token)
    monkeypatch.delenv("NEX_AI_API_KEY",raising=False)
    monkeypatch.delenv("NEX_AI_MODEL",raising=False)
    data={"text":"Превет","mode":"grammar","consent":True}
    assert api.get("/nex-ai/status",headers=a).json()["configured"] is False
    assert api.post("/nex-ai/rewrite",headers=a,json=data).status_code==503
    assert api.post("/nex-ai/rewrite",headers=a,json={**data,"consent":False}).status_code==422
    monkeypatch.setenv("NEX_AI_API_KEY","mock-only")
    monkeypatch.setenv("NEX_AI_MODEL","mock-model")
    class Reply:
        status_code=200
        def json(self):
            return {"status":"completed","output":[{"type":"message","content":[{"type":"output_text","text":"Привет"}]}]}
    def fake(url,**kwargs):
        assert url=="https://api.openai.com/v1/responses"
        assert kwargs["json"]["input"]=="Превет"
        assert kwargs["json"]["store"] is False
        assert kwargs["allow_redirects"] is False
        return Reply()
    monkeypatch.setattr(requests,"post",fake)
    assert api.post("/nex-ai/rewrite",headers=a,json=data).json()["text"]=="Привет"

def test_personal_channel_and_live_access(api):
    from PIL import Image
    from io import BytesIO
    aid,at=account("live_alice")
    bid,bt=account("live_bob")
    _,ct=account("live_charlie")
    a,b,c=auth(at),auth(bt),auth(ct)
    assert api.post("/chats",headers=a,json={"username":"live_bob"}).status_code==200
    assert api.put("/stories/close-friends",headers=a,json={"ids":[bid]}).status_code==200
    channel=f"/profile/channel/{aid}"
    assert api.put("/profile/channel",headers=a,json={"title":"News","audience":"close"}).status_code==200
    post=api.post("/profile/channel/posts",headers=a,json={"body":"First post"})
    assert post.status_code==201,post.text
    pid=post.json()["id"]
    assert api.get(channel,headers=b).json()["posts"][0]["body"]=="First post"
    assert api.get(channel,headers=c).json()["channel"] is None
    assert api.delete(f"/profile/channel/posts/{pid}",headers=b).status_code==404
    r=api.post("/live",headers=a,json={"title":"Camera","audience":"close"})
    assert r.status_code==201,r.text
    room=r.json()["id"]
    path=f"/live/{room}"
    try:
        assert api.get("/live",headers=b).json()[0]["id"]==room
        assert api.get("/live",headers=c).json()==[]
        assert api.get(path+"/frame",headers=b).status_code==204
        jpg=BytesIO()
        Image.new("RGB",(64,64),(50,100,150)).save(jpg,format="JPEG")
        assert api.put(path+"/frame",headers=b,content=jpg.getvalue()).status_code==404
        assert api.put(path+"/frame",headers=a,content=jpg.getvalue()).status_code==200
        assert api.get(path+"/frame",headers=b).headers["content-type"]=="image/jpeg"
        assert api.get(path+"/frame",headers=c).status_code==404
        assert api.delete(path,headers=b).status_code==404
        assert api.put("/stories/close-friends",headers=a,json={"ids":[]}).status_code==200
        assert api.get(path+"/frame",headers=b).status_code==404
        assert api.get(channel,headers=b).json()["channel"] is None
        assert api.delete(f"/profile/channel/posts/{pid}",headers=a).status_code==200
    finally:
        assert api.delete(path,headers=a).status_code==200
    assert api.get(path+"/frame",headers=a).status_code==404


def test_google_mail_registration(api, monkeypatch):
    import hashlib, hmac, requests
    secret = "test-only-secret-" + "x"*32
    monkeypatch.setenv("MAIL_PROVIDER","google")
    monkeypatch.setenv("GOOGLE_MAIL_SECRET",secret)
    monkeypatch.setenv("GOOGLE_MAIL_WEBAPP_URL","https://script.google.com/macros/s/test_deployment/exec")
    mail=[]
    class Reply:
        status_code=200
        def json(self): return {"ok":True}
    def send(url, **kwargs):
        assert kwargs["allow_redirects"] is False
        data=kwargs["json"]
        assert hmac.compare_digest(data["signature"],hmac.new(secret.encode(),data["payload"].encode(),hashlib.sha256).hexdigest())
        payload=json.loads(data["payload"])
        assert payload["email"]=="google_test@example.org"
        mail.append(payload["token"])
        return Reply()
    monkeypatch.setattr(requests,"post",send)
    creds={"email":"google_test@example.org","password":"test-only-password"}
    assert api.post("/auth/register",json={**creds,"username":"google_test"}).status_code==201
    assert api.post("/auth/login",json=creds).status_code==403
    assert api.post("/auth/verify",json={"token":mail[0]}).is_success
    assert api.post("/auth/login",json=creds).is_success


def test_restart_unverified_registration(api,monkeypatch):
    mail=[]
    monkeypatch.setenv("MAIL_PROVIDER","google")
    import mail_bridge
    def send(email,token):
        mail.append((email,token))
    monkeypatch.setattr(mail_bridge,"send",send)
    old={"email":"retry@example.org","username":"retry_old","password":"original password 123"}
    new={"email":"retry@example.org","username":"retry_new","password":"replacement password 456"}
    assert api.post("/auth/register",json=old).status_code==201
    assert api.post("/auth/login",json=old).status_code==403
    assert api.post("/auth/register",json=new).status_code==201
    assert len(mail)==2
    assert api.post("/auth/verify",json={"token":mail[0][1]}).status_code==400
    assert api.post("/auth/login",json=old).status_code==401
    assert api.post("/auth/login",json=new).status_code==403
    # Failed delivery must roll back changes and preserve the last usable code.
    def reject(email,token):
        raise main.HTTPException(503,"Email delivery unavailable")
    monkeypatch.setattr(mail_bridge,"send",reject)
    assert api.post("/auth/register",json=old).status_code==503
    assert api.post("/auth/verify",json={"token":mail[1][1]}).status_code==200
    assert api.post("/auth/verify",json={"token":mail[1][1]}).status_code==400
    assert api.post("/auth/register",json=old).status_code==409
    # Start a fresh test rate-limit window before checking both passwords.
    main.limits.clear()
    assert api.post("/auth/login",json=old).status_code==401
    result=api.post("/auth/login",json=new)
    assert result.status_code==200,result.text
    assert api.get("/auth/me",headers=auth(result.json()["access_token"])).json()["username"]=="retry_new"
    with main.db() as conn:
        assert conn.execute("SELECT count(*) FROM users WHERE email=%s",(new["email"],)).fetchone()[0]==1

def test_registration_email_rate_limit(api,monkeypatch):
    import mail_bridge
    monkeypatch.setenv("MAIL_PROVIDER","google")
    sent=[]
    monkeypatch.setattr(mail_bridge,"send",lambda email,token:sent.append(token))
    data={"email":"limited@example.org","username":"limited_user","password":"valid test password"}
    for _ in range(5):
        assert api.post("/auth/register",json=data).status_code==201
    assert api.post("/auth/register",json=data).status_code==429
    assert api.post("/auth/resend",json=data).status_code==429
    assert len(sent)==5


def test_registration_email_identity_and_bound_verification(api,monkeypatch):
    import mail_bridge
    monkeypatch.setenv("MAIL_PROVIDER","google")
    codes=[]
    monkeypatch.setattr(mail_bridge,"send",lambda email,token:codes.append((email,token)))
    data={"email":"TestUser@EXAMPLE.org","username":"email_identity","password":"long test password"}
    assert api.post("/auth/register",json=data).status_code==201
    assert codes[0][0]=="testuser@example.org"
    verification={"token":codes[0][1],"email":"testuser@example.org","password":data["password"]}
    assert api.post("/auth/verify",json={**verification,"email":"wrong@example.org"}).status_code==400
    assert api.post("/auth/verify",json={**verification,"password":"wrong test password"}).status_code==400
    assert api.post("/auth/verify",json=verification).status_code==200
    duplicate=api.post("/auth/register",json={**data,"email":"testuser@example.org"})
    assert duplicate.status_code==409 and duplicate.json()["detail"]=="Email already verified"
    result=api.post("/auth/resend",json=data)
    assert result.status_code==200 and result.json()["already_verified"] is True
    assert len(codes)==1
    collision=api.post("/auth/register",json={**data,"email":"different@example.org"})
    assert collision.status_code==409 and collision.json()["detail"]=="Username already taken"
    assert api.post("/auth/login",json=data).status_code==200
    with main.db() as conn:
        assert conn.execute("SELECT count(*) FROM users WHERE email=%s",("testuser@example.org",)).fetchone()[0]==1


def test_recovery_is_separate_single_use_and_preserves_cloud_password(api,monkeypatch):
    import mail_bridge
    uid, token=account("recoverer")
    monkeypatch.setenv("MAIL_PROVIDER","google")
    mail=[]
    monkeypatch.setattr(mail_bridge,"send",lambda email,token,purpose:mail.append((email,token,purpose)))
    cloud="cloud-password-that-stays"
    with main.db() as conn:
        conn.execute("UPDATE users SET cloud_password_hash=%s WHERE id=%s",(main.ph.hash(cloud),uid))
    email="recoverer@example.org"
    for address in ("absent@example.org",email,email):
        r=api.post("/auth/password-reset/request",json={"email":address})
        assert r.status_code==202 and r.json()=={"accepted":True}
    assert len(mail)==2 and mail[-1][2]=="reset"
    payload={"email":email,"new_password":"changed password for testing"}
    def confirm(code):
        return api.post("/auth/password-reset/confirm",json={**payload,"token":code})
    assert confirm(mail[0][1]).status_code==400
    assert confirm(mail[1][1]).is_success
    assert confirm(mail[1][1]).status_code==400
    assert api.get("/auth/me",headers=auth(token)).status_code==401
    creds={"email":email,"password":payload["new_password"]}
    assert api.post("/auth/login",json=creds).json()=={"cloud_password_required":True}
    assert "access_token" in api.post("/auth/login",json={**creds,"cloud_password":cloud}).json()


def test_self_deletion_preserves_other_account_and_messages(api):
    uid,token=account("departing")
    _,other=account("remaining")
    password="correct password for deletion"
    chat=api.post("/chats",headers=auth(token),json={"username":"remaining"}).json()["id"]
    with main.db() as conn:
        conn.execute("UPDATE users SET password_hash=%s WHERE id=%s",(main.ph.hash(password),uid))
        conn.execute("INSERT INTO messages(chat_id,sender_id,body) SELECT %s,id,'legacy' FROM users",(chat,))
    body={"password":"wrong","confirmation":"DELETE"}
    assert api.post("/auth/account/delete",headers=auth(token),json=body).status_code==401
    assert api.get("/auth/me",headers=auth(token)).is_success
    assert api.post("/auth/account/delete",headers=auth(token),json={**body,"password":password}).is_success
    assert api.get("/auth/me",headers=auth(token)).status_code==401
    assert api.get("/auth/me",headers=auth(other)).is_success
    with main.db() as conn:
        assert conn.execute("SELECT count(*) FROM messages WHERE chat_id=%s",(chat,)).fetchone()==(1,)
        assert conn.execute("SELECT count(*) FROM users WHERE id=%s",(uid,)).fetchone()==(0,)


def test_nex_ai_editor_styles_languages_and_privacy(api,monkeypatch):
    import requests
    _,token=account("ai_editor")
    a=auth(token)
    monkeypatch.setenv("NEX_AI_API_KEY","mock-only")
    monkeypatch.setenv("NEX_AI_MODEL","mock-model")
    calls=[]
    class Reply:
        status_code=200
        def json(self):
            return {"status":"completed","output":[{"type":"message","content":[{"type":"output_text","text":"Edited text"}]}]}
    def fake(url,**kwargs):
        calls.append(kwargs["json"])
        assert kwargs["json"]["store"] is False
        assert kwargs["json"]["input"]=="Selected draft only"
        return Reply()
    monkeypatch.setattr(requests,"post",fake)
    data={"text":"Selected draft only","consent":True}
    for mode in ("viking","corp","short","biblical","create"):
        assert api.post("/nex-ai/rewrite",headers=a,json={**data,"mode":mode}).status_code==200
    assert api.post("/nex-ai/rewrite",headers=a,json={**data,"mode":"translate","target":"sq","emoji":True}).status_code==200
    assert "Albanian" in calls[-1]["instructions"]
    assert "relevant emojis" in calls[-1]["instructions"]
    assert api.post("/nex-ai/rewrite",headers=a,json={**data,"mode":"custom","style":"Friendly and concise"}).status_code==200
    assert "Friendly and concise" in calls[-1]["instructions"]
    assert api.post("/nex-ai/rewrite",headers=a,json={**data,"mode":"grammar","consent":False}).status_code==422
    assert len(calls)==7


def test_secret_chat_auto_delete_expired_attachment(api):
    _,at=account("timer_alice")
    _,bt=account("timer_bob")
    _,ct=account("timer_stranger")
    a,b,c=auth(at),auth(bt),auth(ct)
    alice,key=device(api,at)
    device(api,bt)
    device(api,ct)
    chat=api.post("/chats",headers=a,json={"username":"timer_bob"}).json()["id"]
    timer=f"/chats/{chat}/auto-delete"
    assert api.put(timer,headers=c,json={"seconds":86400}).status_code==404
    assert api.put(timer,headers=a,json={"seconds":12}).status_code==422
    assert api.put(timer,headers=a,json={"seconds":86400}).is_success
    assert api.get(f"/chats/{chat}/contact",headers=b).json()["auto_delete_seconds"]==86400
    roster=api.get(f"/chats/{chat}/devices",headers=a).json()
    box=json.dumps({"v":1,"n":b64(os.urandom(12)),"t":b64(os.urandom(16)),"c":b64(os.urandom(20))})
    payload=main.canonical({"id":str(uuid4()),"sender":alice["id"],"boxes":{r["id"]:box for r in roster}})
    envelope=main.canonical({"v":2,"payload":payload,"sig":signature(key,["NEXCHAT/message/v2",chat,payload])}).encode()
    content=os.urandom(40)
    sent=api.post(f"/chats/{chat}/attachments",headers={**a,"Content-Type":"application/octet-stream"},content=len(envelope).to_bytes(4,"big")+envelope+content)
    assert sent.status_code==201,sent.text
    mid=sent.json()["id"]
    path=f"/chats/{chat}/messages"
    attachment=f"{path}/{mid}/attachment"
    assert api.get(attachment,headers=b).content==content
    with main.db() as conn:
        assert conn.execute("SELECT expires_at IS NOT NULL FROM messages WHERE id=%s",(mid,)).fetchone()[0]
        conn.execute("UPDATE messages SET expires_at=now()-interval '1 second' WHERE id=%s",(mid,))
    # Do not depend on the background cleanup running at the exact expiry.
    assert api.get(path,headers=b).json()==[]
    assert api.get(attachment,headers=b).status_code==404
    assert api.get(attachment,headers=a).status_code==404
    assert api.put(f"{path}/{mid}",headers=b,json={"action":"save"}).status_code==404
    main.purge_expired_messages()
    with main.db() as conn:
        assert conn.execute("SELECT body FROM messages WHERE id=%s",(mid,)).fetchone()[0]=="0"
        assert conn.execute("SELECT count(*) FROM message_attachments WHERE message_id=%s",(mid,)).fetchone()[0]==0
    assert api.put(timer,headers=b,json={"seconds":0}).is_success


def test_ordinary_and_secret_chats_keep_distinct_history(api):
    _, at = account("alpha")
    _, bt = account("bravo")
    device(api, at)
    a = auth(at)
    ordinary = api.post("/chats",headers=a,json={"username":"bravo"}).json()
    secret = api.post("/chats/secret",headers=a,json={"username":"bravo"}).json()
    assert ordinary["id"] != secret["id"]
    assert not ordinary["secret"] and secret["secret"]
    assert api.post("/chats",headers=auth(bt),json={"username":"alpha","secret":True}).json()["id"] == secret["id"]
    assert {c["secret"] for c in api.get("/chats",headers=a).json()} == {True,False}
    assert api.get(f"/chats/{secret['id']}/devices",headers=a).json()[0]["chat_secret"]


def test_delta_sync_delivery_and_idempotent_retransmission(api):
    _, at = account("alpha")
    _, bt = account("bravo")
    a,b = auth(at),auth(bt)
    sender,key = device(api,at)
    receiver,_ = device(api,bt)
    chat=api.post("/chats",headers=a,json={"username":"bravo"}).json()["id"]
    path=f"/chats/{chat}/messages"
    logical=str(uuid4())
    box=main.canonical({"v":1,"n":b64(os.urandom(12)),"t":b64(os.urandom(16)),"c":b64(os.urandom(8))})
    payload=main.canonical({"id":logical,"sender":sender["id"],"boxes":{d["id"]:box for d in (sender,receiver)}})
    body={"body":main.canonical({"v":2,"payload":payload,"sig":signature(key,["NEXCHAT/message/v2",chat,payload])}),"retry_id":logical}
    with api.websocket_connect(f"/ws/chats/{chat}") as sock:
        sock.send_json({"token":bt,"sync":2})
        initial=sock.receive_json()
        assert initial["ids"]==[]
        entries=api.get(f"/chats/{chat}/devices",headers=b).json()
        client_form=["NEXCHAT/roster/v2",chat,*[[d[k] for k in ("id","user_id","encryption_key","signing_key")] for d in entries]]
        assert initial["keys"]==main.digest(main.canonical(client_form))
        posted=api.post(path,headers=a,json=body)
        assert posted.status_code==201
        mid=posted.json()["id"]
        event=sock.receive_json()
        assert event["ids"]==[mid] and not event["upserts"][0]["delivered"]
        assert api.post(path,headers=a,json=body).json()=={"id":mid}
        assert len(api.get(path,headers=a).json())==1
        assert api.post(f"/chats/{chat}/delivered",headers=a,json={"ids":[mid]}).is_success
        assert not api.get(path,headers=a).json()[0]["delivered"]
        assert api.post(f"/chats/{chat}/delivered",headers=b,json={"ids":[mid]}).is_success
        assert sock.receive_json()["upserts"][0]["delivered"]
        assert api.put(f"{path}/{mid}",headers=b,json={"action":"hide"}).is_success
        assert sock.receive_json()["ids"]==[]


def test_connection_pool_reuses_connection_and_rolls_back():
    # A separate single-slot pool makes reuse deterministic; never use production.
    dsn = os.environ["NEXCHAT_TEST_DATABASE_URL"]
    with main.make_db_pool(dsn, max_size=1) as pool:
        with pool.connection() as conn:
            pid = conn.execute("SELECT pg_backend_pid()").fetchone()[0]
        with pytest.raises(RuntimeError):
            with pool.connection() as conn:
                assert conn.execute("SELECT pg_backend_pid()").fetchone()[0] == pid
                conn.execute("CREATE TEMP TABLE pool_rollback_probe (id integer)")
                raise RuntimeError("rollback probe")
        with pool.connection() as conn:
            assert conn.execute("SELECT pg_backend_pid()").fetchone()[0] == pid
            assert conn.execute("SELECT to_regclass('pg_temp.pool_rollback_probe')").fetchone()[0] is None


def test_history_access_keeps_status_codes_and_revocation(api):
    _, at = account("alice")
    _, bt = account("bravo")
    _, ct = account("charlie")
    chat = api.post("/chats", headers=auth(at), json={"username":"bravo"}).json()["id"]
    path = f"/chats/{chat}/messages"
    assert api.get(path, headers=auth("invalid-token")).status_code == 401
    assert api.get(path, headers=auth(ct)).status_code == 404
    assert api.get(path, headers=auth(bt)).status_code == 403
    device(api, bt)
    assert api.get(path, headers=auth(bt)).status_code == 200
    with main.db() as conn:
        conn.execute("UPDATE sessions SET expires_at=now()-interval '1 second' WHERE token_hash=%s",
                     (main.digest(bt),))
    assert api.get(path, headers=auth(bt)).status_code == 401


def test_standalone_ai_chat_allowlist_and_consent(api, monkeypatch):
    _, token = account("ai_user")
    headers = auth(token)
    path = "/nex-ai/chat"
    monkeypatch.delenv("NEX_AI_FREE_ENABLED", raising=False)
    monkeypatch.delenv("GROQ_API_KEY", raising=False)
    assert api.get(path+"/models").status_code in (401, 403)
    models = api.get(path+"/models", headers=headers).json()
    assert models["configured"] is False
    assert [m["id"] for m in models["models"]] == ["fast", "smart", "qwen"]
    payload = {"model": "fast", "consent": True, "messages": [{"role": "user", "content": "hello"}]}
    assert api.post(path, headers=headers, json=payload).status_code == 503
    monkeypatch.setenv("NEX_AI_FREE_ENABLED", "1")
    monkeypatch.setenv("GROQ_API_KEY", "mock-test-key")
    calls = []
    class Answer:
        status_code = 200
        def json(self):
            return {"choices": [{"message": {"content": "Test answer"}}]}
    def post(url, **kwargs):
        calls.append((url, kwargs))
        return Answer()
    monkeypatch.setattr("requests.post", post)
    assert api.post(path, headers=headers, json={**payload, "consent": False}).status_code == 422
    assert api.post(path, headers=headers, json={**payload, "model":"paid-model"}).status_code == 422
    assert api.post(path, headers=headers, json={**payload, "messages":[{"role":"system","content":"hidden"}]}).status_code == 422
    assert api.post(path, headers=headers, json={**payload, "messages":[{"role":"assistant","content":"bad"}]}).status_code == 422
    assert not calls
    for alias, (model_id, name) in main.NEX_AI_CHAT_MODELS.items():
        r = api.post(path, headers=headers, json={**payload, "model":alias})
        assert r.status_code == 200, r.text
        assert r.json() == {"text":"Test answer", "model":alias, "name":name}
        url, options = calls[-1]
        assert url == "https://api.groq.com/openai/v1/chat/completions"
        assert options["allow_redirects"] is False
        assert options["json"]["model"] == model_id
        assert options["json"]["messages"][1:] == payload["messages"]
        assert options["json"]["stream"] is False
    # A provider quota error must not invoke a different (potentially paid) model.
    class Limited:
        status_code = 429
    monkeypatch.setattr("requests.post", lambda *a, **kw: Limited())
    assert api.post(path, headers=headers, json=payload).status_code == 429


def test_account_socket_multiplex_and_membership(api):
    _, at = account("muxalice")
    _, bt = account("muxbob")
    _, ct = account("muxcarol")
    for token in (at, bt, ct):
        device(api, token)
    ab = api.post("/chats", headers=auth(at), json={"username":"muxbob"}).json()["id"]
    ac = api.post("/chats", headers=auth(at), json={"username":"muxcarol"}).json()["id"]
    bc = api.post("/chats", headers=auth(bt), json={"username":"muxcarol"}).json()["id"]
    with api.websocket_connect("/ws/account") as sock:
        sock.send_json({"token": at, "sync": 3})
        assert sock.receive_json() == {"type":"ready","probe":True}
        sock.send_json({"op":"ping"})
        assert sock.receive_json()=={"type":"pong"}
        for sid, chat in [(1, ab), (2, ac), (3, bc)]:
            sock.send_json({"op":"subscribe", "id":sid, "chat":chat})
        frames = {frame["subscription"]:frame for frame in (sock.receive_json() for _ in range(3))}
        for sid, chat in [(1, ab), (2, ac)]:
            assert frames[sid]["type"] == "window"
            assert frames[sid]["chat"] == chat and frames[sid]["ids"] == []
        assert frames[3] == {"type":"error","subscription":3,"status":404}
        sock.send_json({"op":"unsubscribe","id":1})
        sock.send_json({"op":"subscribe","id":4,"chat":ab})
        frame = sock.receive_json()
        assert frame["subscription"] == 4 and frame["chat"] == ab


def test_account_delta_resume_rechecks_delivery_and_hidden_rows(api):
    _, at = account("resumealice")
    _, bt = account("resumebob")
    a,b = auth(at),auth(bt)
    sender,key = device(api,at)
    receiver,_ = device(api,bt)
    chat = api.post("/chats",headers=a,json={"username":"resumebob"}).json()["id"]
    path = f"/chats/{chat}/messages"
    def send():
        logical = str(uuid4())
        box = main.canonical({"v":1,"n":b64(os.urandom(12)),"t":b64(os.urandom(16)),"c":b64(os.urandom(8))})
        payload = main.canonical({"id":logical,"sender":sender["id"],"boxes":{d["id"]:box for d in (sender,receiver)}})
        result = api.post(path,headers=a,json={"body":main.canonical({"v":2,"payload":payload,"sig":signature(key,["NEXCHAT/message/v2",chat,payload])}),"retry_id":logical})
        assert result.status_code == 201, result.text
        return result.json()["id"]
    first,second = send(),send()
    page, stamps, fingerprint = main.history(bt, chat, sync=True, checkpoint=(None, {}))
    assert len(page)==2 and all(row["body"] for row in page)
    unchanged, again, keys = main.history(bt, chat, sync=True, checkpoint=(fingerprint, stamps))
    assert not unchanged and again == stamps and keys == fingerprint
    assert main.history(bt, chat, sync=True, checkpoint=("stale", stamps))[0] == page
    assert main.history(bt,chat)==page
    def subscribe(sock, hint=None):
        sock.send_json({"token":bt,"sync":3})
        assert sock.receive_json() == {"type":"ready","probe":True}
        sock.send_json({"op":"ping"})
        assert sock.receive_json()=={"type":"pong"}
        command = {"op":"subscribe","id":1,"chat":chat}
        if hint is not None:
            command["resume"] = hint
        sock.send_json(command)
        return sock.receive_json()
    with api.websocket_connect("/ws/account") as sock:
        snapshot = subscribe(sock)
        assert set(snapshot["ids"]) == {first,second}
        assert len(snapshot["upserts"]) == 2
        hint = {"keys":snapshot["keys"],"versions":snapshot["versions"]}
    with api.websocket_connect("/ws/account") as sock:
        same = subscribe(sock,hint)
        assert same["ids"] == snapshot["ids"]
        assert same["upserts"] == [] and same["versions"] == {}
    assert api.post(f"/chats/{chat}/delivered",headers=b,json={"ids":[first]}).is_success
    assert api.put(f"{path}/{second}",headers=b,json={"action":"hide"}).is_success
    third = send()
    with api.websocket_connect("/ws/account") as sock:
        changed = subscribe(sock,hint)
        assert set(changed["ids"]) == {first,third}
        assert {row["id"] for row in changed["upserts"]} == {first,third}
        assert next(row for row in changed["upserts"] if row["id"] == first)["delivered"]
        assert changed["versions"][first] != hint["versions"][first]
    with api.websocket_connect("/ws/account") as sock:
        reset = subscribe(sock,{**hint,"keys":"0"*64})
        assert len(reset["upserts"]) == 2
    # A resume hint never bypasses membership or device authorization.
    with main.db() as conn:
        conn.execute("UPDATE sessions SET expires_at=now()-interval '1 second' WHERE token_hash=%s",
                     (main.digest(bt),))
    with api.websocket_connect("/ws/account") as sock:
        sock.send_json({"token":bt,"sync":3})
        assert sock.receive()["type"] == "websocket.close"


def test_ephemeral_typing_only_for_authorized_peer(api):
    _, at = account("typingalice")
    _, bt = account("typingbob")
    _, ct = account("typingcarol")
    for token in (at, bt, ct):
        device(api, token)
    chat = api.post("/chats", headers=auth(at), json={"username":"typingbob"}).json()["id"]
    def subscribe(sock, token):
        sock.send_json({"token":token,"sync":3,"typing":True})
        assert sock.receive_json() == {"type":"ready","probe":True,"typing":True}
        sock.send_json({"op":"subscribe","id":1,"chat":chat})
        return sock.receive_json()
    with api.websocket_connect("/ws/account") as alice, api.websocket_connect("/ws/account") as bob:
        assert subscribe(alice,at)["type"] == "window"
        assert subscribe(bob,bt)["type"] == "window"
        with api.websocket_connect("/ws/account") as outsider:
            assert subscribe(outsider,ct)["status"] == 404
        alice.send_json({"op":"typing","id":1,"active":True})
        assert bob.receive_json() == {"type":"typing","subscription":1,"chat":chat,"active":True}
        alice.send_json({"op":"typing","id":1,"active":False})
        assert bob.receive_json() == {"type":"typing","subscription":1,"chat":chat,"active":False}
        assert api.get(f"/chats/{chat}/messages",headers=auth(bt)).json() == []


def test_saved_chat_is_unique_private_and_supports_single_device_ciphertext(api):
    owner, token = account("savedowner")
    other, outsider = account("savedother")
    sender, key = device(api, token)
    device(api, outsider)
    headers = auth(token)
    assert api.get("/chats", headers=headers).json() == []
    rows = api.get("/chats?include_saved=true", headers=headers).json()
    assert len(rows) == 1 and rows[0]["saved_chat"] and rows[0]["peer_id"] == owner
    chat = rows[0]["id"]
    assert api.get("/chats?include_saved=true", headers=headers).json()[0]["id"] == chat
    assert api.get("/chats", headers=headers).json() == []
    assert api.get("/chats?include_saved=true", headers=auth(outsider)).json()[0]["id"] != chat
    path = f"/chats/{chat}"
    roster = api.get(path+"/devices", headers=headers).json()
    assert len(roster) == 1 and roster[0]["chat_saved"] and roster[0]["user_id"] == owner
    assert api.get(path+"/devices", headers=auth(outsider)).status_code == 404
    logical = str(uuid4())
    box = main.canonical({"v":1,"n":b64(os.urandom(12)),"t":b64(os.urandom(16)),"c":b64(os.urandom(8))})
    payload = main.canonical({"id":logical,"sender":sender["id"],"boxes":{sender["id"]:box}})
    envelope = main.canonical({"v":2,"payload":payload,"sig":signature(key,["NEXCHAT/message/v2",chat,payload])})
    body = {"body":envelope,"retry_id":logical}
    sent = api.post(path+"/messages",headers=headers,json=body)
    assert sent.status_code == 201, sent.text
    assert api.post(path+"/messages",headers=headers,json=body).json() == sent.json()
    assert api.get(path+"/messages",headers=headers).json()[0]["body"] == envelope
    assert api.get(path+"/messages",headers=auth(outsider)).status_code == 404
    assert api.post(path+"/messages",headers=auth(outsider),json=body).status_code == 404
    with api.websocket_connect("/ws/account") as ws:
        ws.send_json({"token":token,"sync":3})
        assert ws.receive_json()["type"] == "ready"
        ws.send_json({"op":"subscribe","id":1,"chat":chat})
        assert ws.receive_json()["ids"] == [sent.json()["id"]]
