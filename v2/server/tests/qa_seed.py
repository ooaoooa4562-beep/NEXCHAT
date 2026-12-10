"""Seed a disposable local CI database. Never run against a production URL."""
import os
import sys
from pathlib import Path
from urllib.parse import urlparse

dsn = os.environ["NEXCHAT_TEST_DATABASE_URL"]
parsed = urlparse(dsn)
if parsed.hostname not in ("localhost", "127.0.0.1") or parsed.path != "/nexchat_qa":
    raise RuntimeError("Refusing to seed anything except local nexchat_qa")
os.environ["DATABASE_URL"] = dsn
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import main

with main.db() as conn:
    for migration in sorted((Path(__file__).resolve().parents[1] / "migrations").glob("*.sql")):
        conn.execute(migration.read_text())
    for user in ("qa_alice", "qa_bob", "qa_perf_a", "qa_perf_b"):
        conn.execute("INSERT INTO users(email,username,password_hash,email_verified) VALUES (%s,%s,%s,true)",
                     (user+"@example.org",user,main.ph.hash("QA-only-password-2026!")))
print("QA database migrated and two synthetic accounts seeded")
