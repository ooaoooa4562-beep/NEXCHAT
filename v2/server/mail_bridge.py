import hashlib
import hmac
import json
import os
import re
import secrets
import time
from urllib.parse import urlparse

import requests
from fastapi import HTTPException

def send(email, token, purpose="verify"):
    url = os.getenv("GOOGLE_MAIL_WEBAPP_URL", "")
    secret = os.getenv("GOOGLE_MAIL_SECRET", "")
    if not re.fullmatch(r"https://script\.google\.com/macros/s/[A-Za-z0-9_-]+/exec", url) or len(secret) < 32:
        raise HTTPException(503, "Email service not configured")
    payload = json.dumps({"email": str(email), "token": token, "ts": int(time.time()),
                          "purpose":purpose, "nonce": secrets.token_hex(16)}, separators=(",", ":"))
    signature = hmac.new(secret.encode(), payload.encode(), hashlib.sha256).hexdigest()
    try:
        response = requests.post(url, json={"payload": payload, "signature": signature},
                                 timeout=(5, 25), allow_redirects=False)
        if response.status_code in (302, 303):
            dest = response.headers.get("Location", "")
            parsed = urlparse(dest)
            if parsed.scheme != "https" or parsed.netloc != "script.googleusercontent.com":
                raise ValueError("Unexpected redirect")
            response = requests.get(dest, timeout=(5, 15), allow_redirects=False)
        if response.status_code != 200 or response.json().get("ok") is not True:
            raise ValueError("Mail bridge rejected")
    except Exception:
        raise HTTPException(503, "Email delivery unavailable") from None
