import os, hashlib, secrets
from datetime import datetime, timedelta, timezone
import psycopg
from psycopg.errors import UniqueViolation
from fastapi import FastAPI, HTTPException, Depends
from fastapi.security import HTTPBearer
from pydantic import BaseModel, EmailStr, Field
from argon2 import PasswordHasher
from argon2.exceptions import VerificationError

app = FastAPI(title="NEXCHAT API")
ph = PasswordHasher()
bearer = HTTPBearer()
def db():
    return psycopg.connect(os.environ["DATABASE_URL"], connect_timeout=10)
def digest(token):
    return hashlib.sha256(token.encode()).hexdigest()
class Register(BaseModel):
    email: EmailStr
    username: str = Field(pattern=r"^[a-z0-9_]{3,32}$")
    password: str = Field(min_length=12,max_length=128)
class Login(BaseModel):
    email: EmailStr
    password: str = Field(max_length=128)
def session(conn, uid):
    token = secrets.token_urlsafe(48)
    conn.execute("INSERT INTO sessions(token_hash,user_id,expires_at) VALUES (%s,%s,%s)",(digest(token),uid,datetime.now(timezone.utc)+timedelta(days=7)))
    return {"access_token":token,"token_type":"bearer"}
@app.get("/health")
def health():
    with db() as conn:
        conn.execute("SELECT 1").fetchone()
    return {"status":"ok","database":"connected"}
@app.post("/auth/register",status_code=201)
def register(data:Register):
    try:
        with db() as conn:
            uid=conn.execute("INSERT INTO users(email,username,password_hash) VALUES (%s,%s,%s) RETURNING id",(data.email.lower(),data.username,ph.hash(data.password))).fetchone()[0]
            return session(conn,uid)
    except UniqueViolation:
        raise HTTPException(409,"Account already exists")
@app.post("/auth/login")
def login(data:Login):
    with db() as conn:
        row=conn.execute("SELECT id,password_hash FROM users WHERE email=%s",(data.email.lower(),)).fetchone()
        if not row:
            raise HTTPException(401,"Invalid credentials")
        try:
            ph.verify(row[1],data.password)
        except VerificationError:
            raise HTTPException(401,"Invalid credentials")
        return session(conn,row[0])
@app.get("/auth/me")
def me(credentials=Depends(bearer)):
    with db() as conn:
        row=conn.execute("SELECT u.id,u.username,u.email FROM users u JOIN sessions s ON s.user_id=u.id WHERE s.token_hash=%s AND s.expires_at>now()",(digest(credentials.credentials),)).fetchone()
        if not row:
            raise HTTPException(401,"Invalid session")
        return {"id":str(row[0]),"username":row[1],"email":row[2]}
@app.post("/auth/logout")
def logout(credentials=Depends(bearer)):
    with db() as conn:
        conn.execute("DELETE FROM sessions WHERE token_hash=%s",(digest(credentials.credentials),))
    return {"ok":True}

from fastapi import WebSocket, WebSocketDisconnect
from uuid import UUID
import asyncio
from psycopg.rows import dict_row

def identify(conn, token):
    row=conn.execute("SELECT user_id FROM sessions WHERE token_hash=%s AND expires_at>now()",(digest(token),)).fetchone()
    if not row: raise HTTPException(401,"Invalid session")
    return row[0]
def member(conn, uid, chat):
    if not conn.execute("SELECT 1 FROM chat_members WHERE chat_id=%s AND user_id=%s",(chat,uid)).fetchone():
        raise HTTPException(404,"Chat not found")
class Direct(BaseModel):
    username: str = Field(pattern=r"^[a-z0-9_]{3,32}$")
class Message(BaseModel):
    body: str = Field(min_length=1,max_length=10000)
@app.post("/chats")
def direct(data:Direct, credentials=Depends(bearer)):
    with db() as conn:
        uid=identify(conn,credentials.credentials)
        target=conn.execute("SELECT id FROM users WHERE username=%s",(data.username,)).fetchone()
        if not target or target[0]==uid: raise HTTPException(404,"User not found")
        other=target[0]
        pair=":".join(sorted([str(uid),str(other)]))
        conn.execute("SELECT pg_advisory_xact_lock(hashtextextended(%s,0))",(pair,))
        existing=conn.execute("SELECT chat_id FROM chat_members GROUP BY chat_id HAVING count(*)=2 AND count(*) FILTER (WHERE user_id IN (%s,%s))=2",(uid,other)).fetchone()
        if existing: return {"id":str(existing[0])}
        chat=conn.execute("INSERT INTO chats DEFAULT VALUES RETURNING id").fetchone()[0]
        conn.execute("INSERT INTO chat_members(chat_id,user_id) VALUES (%s,%s),(%s,%s)",(chat,uid,chat,other))
        return {"id":str(chat)}
@app.get("/chats")
def chats(credentials=Depends(bearer)):
    with db() as conn:
        uid=identify(conn,credentials.credentials)
        with conn.cursor(row_factory=dict_row) as cur:
            return cur.execute("SELECT c.id,coalesce(c.title,u.username,'Chat') AS title FROM chats c JOIN chat_members m ON m.chat_id=c.id LEFT JOIN chat_members o ON o.chat_id=c.id AND o.user_id<>m.user_id LEFT JOIN users u ON u.id=o.user_id WHERE m.user_id=%s ORDER BY c.created_at DESC",(uid,)).fetchall()
def history(token,chat):
    with db() as conn:
        uid=identify(conn,token)
        member(conn,uid,chat)
        with conn.cursor(row_factory=dict_row) as cur:
            rows=cur.execute("SELECT id,sender_id,body,created_at FROM messages WHERE chat_id=%s ORDER BY created_at DESC,id DESC LIMIT 100",(chat,)).fetchall()
            return [{"id":str(r["id"]),"sender_id":str(r["sender_id"]),"body":r["body"],"created_at":r["created_at"].isoformat()} for r in reversed(rows)]
@app.get("/chats/{chat}/messages")
def messages(chat:UUID,credentials=Depends(bearer)):
    return history(credentials.credentials,chat)
@app.post("/chats/{chat}/messages",status_code=201)
def send(chat:UUID,data:Message,credentials=Depends(bearer)):
    with db() as conn:
        uid=identify(conn,credentials.credentials)
        member(conn,uid,chat)
        row=conn.execute("INSERT INTO messages(chat_id,sender_id,body) VALUES (%s,%s,%s) RETURNING id",(chat,uid,data.body)).fetchone()
        return {"id":str(row[0])}
@app.websocket("/ws/chats/{chat}")
async def realtime(ws:WebSocket,chat:UUID):
    await ws.accept()
    try:
        auth=await asyncio.wait_for(ws.receive_json(),timeout=10)
        token=auth.get("token","")
        previous=None
        while True:
            rows=await asyncio.to_thread(history,token,chat)
            if rows!=previous:
                await ws.send_json(rows)
                previous=rows
            await asyncio.sleep(1)
    except (HTTPException, asyncio.TimeoutError):
        await ws.close(code=1008)
    except WebSocketDisconnect:
        pass
