import hashlib
import json
import os
from datetime import datetime, timezone
from urllib.parse import quote

from cryptography.fernet import Fernet
from fastapi import HTTPException
from google.oauth2 import service_account
from google.auth.transport.requests import AuthorizedSession

PACKAGE = "com.nexchat.nexchat"
PRODUCT = "nexus_premium"
BASE_PLAN = "monthly"
SCOPE = "https://www.googleapis.com/auth/androidpublisher"
ROOT = "https://androidpublisher.googleapis.com/androidpublisher/v3/applications/" + PACKAGE

def configured():
    return bool(os.environ.get("GOOGLE_PLAY_SERVICE_ACCOUNT_JSON") and os.environ.get("GOOGLE_PLAY_TOKEN_KEY"))

def account_id(uid):
    return hashlib.sha256(("NEXCHAT/play/v1:" + str(uid)).encode()).hexdigest()

def cipher():
    return Fernet(os.environ["GOOGLE_PLAY_TOKEN_KEY"].encode())

def google_session():
    credentials = service_account.Credentials.from_service_account_info(
        json.loads(os.environ["GOOGLE_PLAY_SERVICE_ACCOUNT_JSON"]), scopes=[SCOPE])
    return AuthorizedSession(credentials)

def inspect_purchase(data, uid):
    if data.get("externalAccountIdentifiers", {}).get("obfuscatedExternalAccountId") != account_id(uid):
        raise HTTPException(403, "Purchase belongs to a different account")
    if "testPurchase" in data and os.environ.get("GOOGLE_PLAY_ALLOW_TEST") != "true":
        raise HTTPException(403, "Test purchase not accepted")
    lines = [line for line in data.get("lineItems", []) if line.get("productId") == PRODUCT
             and line.get("offerDetails", {}).get("basePlanId") == BASE_PLAN]
    if not lines:
        raise HTTPException(422, "Unexpected subscription product")
    try:
        expiry = max(datetime.fromisoformat(line["expiryTime"].replace("Z", "+00:00")) for line in lines)
    except (KeyError, ValueError, TypeError):
        raise HTTPException(422, "Invalid subscription expiry")
    state = data.get("subscriptionState")
    active = state in {"SUBSCRIPTION_STATE_ACTIVE", "SUBSCRIPTION_STATE_IN_GRACE_PERIOD",
                       "SUBSCRIPTION_STATE_CANCELED"} and expiry > datetime.now(timezone.utc)
    return active, expiry

def verify(token, uid):
    if not configured():
        raise HTTPException(503, "Google Play billing not configured")
    try:
        with google_session() as session:
            escaped = quote(token, safe="")
            response = session.get(ROOT + "/purchases/subscriptionsv2/tokens/" + escaped, timeout=15)
            if response.status_code in (404, 410):
                raise HTTPException(404, "Purchase not found")
            if response.status_code != 200:
                raise HTTPException(503, "Google Play verification unavailable")
            data = response.json()
            active, expiry = inspect_purchase(data, uid)
            if active and data.get("acknowledgementState") != "ACKNOWLEDGEMENT_STATE_ACKNOWLEDGED":
                ack = session.post(ROOT + "/purchases/subscriptions/" + PRODUCT + "/tokens/" + escaped + ":acknowledge", json={}, timeout=15)
                if ack.status_code not in (200, 204):
                    raise HTTPException(503, "Purchase acknowledgment unavailable")
            return active, expiry
    except HTTPException:
        raise
    except Exception:
        # Never surface HTTP exception URLs, raw tokens or credentials in logs.
        raise HTTPException(503, "Google Play verification unavailable") from None

def update_entitlement(conn, uid):
    conn.execute("""UPDATE users SET premium_until=(SELECT max(expires_at) FROM google_play_subscriptions
        WHERE user_id=%s AND active AND checked_at>now()-interval '24 hours') WHERE id=%s""", (uid,uid))

def store_verified(conn, uid, token, active, expiry):
    key = hashlib.sha256(token.encode()).hexdigest()
    row = conn.execute("""INSERT INTO google_play_subscriptions(token_hash,user_id,token_cipher,expires_at,active)
        VALUES (%s,%s,%s,%s,%s) ON CONFLICT(token_hash) DO UPDATE SET expires_at=excluded.expires_at,
        active=excluded.active,checked_at=now() WHERE google_play_subscriptions.user_id=excluded.user_id
        RETURNING user_id""", (key,uid,cipher().encrypt(token.encode()),expiry,active)).fetchone()
    if not row:
        raise HTTPException(409, "Purchase already associated")
    update_entitlement(conn,uid)
