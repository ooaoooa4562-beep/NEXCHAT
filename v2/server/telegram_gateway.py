"""Telegram Gateway transport. Disabled unless an operator explicitly configures it."""
import os
import re
import requests
from fastapi import HTTPException

def enabled():
    return bool(os.getenv("TELEGRAM_GATEWAY_TOKEN") and (
        re.fullmatch(r"\+[1-9][0-9]{7,14}",os.getenv("TELEGRAM_GATEWAY_TEST_PHONE",""))
        or os.getenv("TELEGRAM_GATEWAY_ALLOW_PAID")=="true"))

def allowed_phone(phone):
    if not enabled():
        raise HTTPException(503,"Telegram Gateway not configured")
    if os.getenv("TELEGRAM_GATEWAY_ALLOW_PAID")!="true" and phone!=os.getenv("TELEGRAM_GATEWAY_TEST_PHONE"):
        raise HTTPException(503,"Telegram Gateway test mode")

def send(phone,code):
    allowed_phone(phone)
    try:
        r=requests.post("https://gatewayapi.telegram.org/sendVerificationMessage",
            headers={"Authorization":"Bearer "+os.environ["TELEGRAM_GATEWAY_TOKEN"]},
            json={"phone_number":phone,"code":code,"ttl":300},timeout=(5,20),allow_redirects=False)
        data=r.json()
        result=data.get("result")
        if r.status_code!=200 or data.get("ok") is not True or not isinstance(result,dict) or result.get("phone_number")!=phone or not isinstance(result.get("request_id"),str):
            raise ValueError("Gateway rejected request")
        return result["request_id"]
    except Exception:
        raise HTTPException(503,"Telegram code delivery unavailable") from None
