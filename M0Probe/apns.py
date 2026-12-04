"""APNs completion messages for the M2 iPhone app."""
import base64
import json
import re
from pathlib import Path
from time import time
from uuid import UUID


TOPIC = "com.irvinbrooks.englishtranslate"
HOSTS = {
    "production": "https://api.push.apple.com",
    "sandbox": "https://api.sandbox.push.apple.com",
}


def completion_message(notice):
    task_id = notice["task_id"]
    headers = {
        "apns-topic": TOPIC,
        "apns-push-type": "alert",
        "apns-priority": "10",
        "apns-id": str(UUID(hex=task_id)),
        "apns-collapse-id": task_id,
        "apns-expiration": str(notice["expires_at"]),
    }
    payload = {
        "aps": {"alert": {"title": "字幕已就绪", "body": "打开课程查看字幕。"}, "sound": "default"},
        "taskId": task_id,
        "mediaSHA256": notice["fingerprint"],
    }
    return headers, payload


def base64url(data):
    return base64.urlsafe_b64encode(data).rstrip(b"=")


class ProviderToken:
    def __init__(self, key_file, key_id, team_id):
        from cryptography.hazmat.primitives import serialization
        from cryptography.hazmat.primitives.asymmetric import ec

        if not all(re.fullmatch(r"[A-Z0-9]{10}", value or "") for value in (key_id, team_id)):
            raise ValueError("Invalid APNs key or team ID")
        self.key = serialization.load_pem_private_key(Path(key_file).read_bytes(), password=None)
        if not isinstance(self.key, ec.EllipticCurvePrivateKey) or not isinstance(self.key.curve, ec.SECP256R1):
            raise ValueError("APNs requires a P-256 private key")
        self.header = base64url(json.dumps({"alg": "ES256", "kid": key_id}).encode())
        self.team_id = team_id
        self.cached = None
        self.issued_at = 0

    def authorization(self, now=None):
        from cryptography.hazmat.primitives import hashes
        from cryptography.hazmat.primitives.asymmetric import ec, utils

        now = int(time()) if now is None else now
        if self.cached is None or now < self.issued_at or now - self.issued_at >= 45 * 60:
            claims = base64url(json.dumps({"iss": self.team_id, "iat": now}).encode())
            message = self.header + b"." + claims
            signature = self.key.sign(message, ec.ECDSA(hashes.SHA256()))
            r, s = utils.decode_dss_signature(signature)
            wire_signature = r.to_bytes(32, "big") + s.to_bytes(32, "big")
            self.cached = (message + b"." + base64url(wire_signature)).decode("ascii")
            self.issued_at = now
        return "bearer " + self.cached


class APNsProvider:
    def __init__(self, key_file, key_id, team_id, environment):
        import httpx

        if environment not in HOSTS:
            raise ValueError("Choose the APNs production or sandbox environment")
        self.host = HOSTS[environment]
        self.token = ProviderToken(key_file, key_id, team_id)
        self.client = httpx.Client(http2=True, http1=False, trust_env=False, timeout=10)

    def __call__(self, notice):
        headers, payload = completion_message(notice)
        headers["authorization"] = self.token.authorization()
        reply = self.client.post(self.host + "/3/device/" + notice["token"], headers=headers, json=payload)
        if reply.status_code == 200:
            return 200, None
        try:
            details = reply.json()
        except ValueError:
            details = None
        return reply.status_code, details.get("reason") if isinstance(details, dict) else None

