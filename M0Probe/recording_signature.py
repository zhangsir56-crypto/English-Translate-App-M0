"""Local Ed25519 pack signing. Only the public key is checked in."""
import hashlib
import json
import os
from pathlib import Path
import subprocess

from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey, Ed25519PublicKey

PUBLIC = Path(__file__).resolve().parent / "App/USRecordings/extension.pub"


def local_key():
    path = Path(os.environ["LOCALAPPDATA"]) / "EnglishTranslateApp" / "recordings.dpapi"
    path.parent.mkdir(parents=True, exist_ok=True)
    def dpapi(operation, data):
        script = ("$ErrorActionPreference='Stop'; $inputBytes=[Convert]::FromBase64String([Console]::ReadLine());"
                  f"$result=[System.Security.Cryptography.ProtectedData]::{operation}($inputBytes,$null,'CurrentUser');"
                  "[Console]::Write([Convert]::ToBase64String($result))")
        import base64
        return base64.b64decode(subprocess.check_output(
            ["pwsh","-NoProfile","-NonInteractive","-Command",script],
            input=base64.b64encode(data)+b"\n"),validate=True)
    if not path.exists():
        if PUBLIC.exists():
            raise RuntimeError("Restore the matching signing key first")
        with path.open("xb") as f:
            f.write(dpapi("Protect",Ed25519PrivateKey.generate().private_bytes_raw()))
    key = Ed25519PrivateKey.from_private_bytes(dpapi("Unprotect",path.read_bytes()))
    public = key.public_key().public_bytes_raw()
    if not PUBLIC.exists():
        PUBLIC.write_bytes(public)
    if PUBLIC.read_bytes() != public:
        raise RuntimeError("Unexpected signing identity")
    return key


def sign(key, version, catalog, folder):
    chunks = []
    entries = []
    for word, info in sorted(catalog.items()):
        content = (folder/(word+".m4a")).read_bytes()
        if not 8 < len(content) <= 500000 or content[4:8] != b"ftyp":
            raise ValueError("Invalid media: "+word)
        if hashlib.sha256(content).hexdigest() != info["sha256"]:
            raise ValueError(word)
        entries.append(dict(info,word=word,size=len(content)))
        chunks.append(content)
    header = json.dumps(dict(version=version,entries=entries),sort_keys=True,
                        separators=(",",":")).encode()
    body = b"USA1"+len(header).to_bytes(4,"big")+header+b"".join(chunks)
    if not entries or version < 1 or len(body)+64 > 67108864 or len(header)>8388608:
        raise ValueError("Invalid pack size or version")
    return key.sign(body)+body


def check(data, public):
    Ed25519PublicKey.from_public_bytes(public).verify(data[:64],data[64:])
    offset = 72+int.from_bytes(data[68:72],"big")
    header = json.loads(data[72:offset])
    if data[64:68]!=b"USA1" or not header["entries"]:
        raise ValueError("bad format")
    for item in header["entries"]:
        end = offset + item["size"]
        if hashlib.sha256(data[offset:end]).hexdigest() != item["sha256"]:
            raise ValueError("invalid payload")
        offset = end
    if offset != len(data):
        raise ValueError("trailing data")
    return header


if __name__ == "__main__":
    local_key()
    print("Public key verified")
