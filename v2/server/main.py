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
