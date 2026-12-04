"""Persistent state and quota reservation for the M2 Azure English path."""
import hashlib
import re
import secrets
import sqlite3
import time
from contextlib import closing, contextmanager
from datetime import datetime, timedelta, timezone
from uuid import uuid4

from transcript_result import MAXIMUM_BYTES, validate_saved_transcript


CHINA = timezone(timedelta(hours=8))
RETENTION_SECONDS = 7 * 24 * 60 * 60


class QuotaExceeded(Exception):
    pass


class TranscriptionJobs:
    def __init__(self, path):
        self.path = path
        with self.transaction() as db:
            db.execute("""
                CREATE TABLE IF NOT EXISTS transcription_job (
                    id TEXT PRIMARY KEY,
                    owner TEXT NOT NULL,
                    fingerprint TEXT NOT NULL,
                    duration_ms INTEGER NOT NULL,
                    quota_month TEXT NOT NULL,
                    state TEXT NOT NULL,
                    result BLOB,
                    digest TEXT,
                    expires_at INTEGER,
                    bilingual INTEGER NOT NULL DEFAULT 0,
                    UNIQUE (owner, fingerprint)
                )
            """)
            columns = {row["name"] for row in db.execute("PRAGMA table_info(transcription_job)")}
            if "bilingual" not in columns:
                db.execute("ALTER TABLE transcription_job ADD COLUMN bilingual INTEGER NOT NULL DEFAULT 0")

            db.execute("""
                CREATE TABLE IF NOT EXISTS queued_audio (
                    task_id TEXT PRIMARY KEY,
                    media_duration_ms INTEGER NOT NULL,
                    wav BLOB NOT NULL
                )
            """)
            db.execute("""
                CREATE TABLE IF NOT EXISTS translation_usage (
                    month TEXT PRIMARY KEY,
                    characters INTEGER NOT NULL
                )
            """)

            db.execute("""
                CREATE TABLE IF NOT EXISTS device_binding (
                    digest TEXT PRIMARY KEY,
                    expires_at INTEGER NOT NULL
                )
            """)
            db.execute("""
                CREATE TABLE IF NOT EXISTS transcription_device (
                    id TEXT PRIMARY KEY,
                    digest TEXT NOT NULL UNIQUE,
                    revoked INTEGER NOT NULL DEFAULT 0
                )
            """)

            db.execute("""
                CREATE TABLE IF NOT EXISTS push_device (
                    owner TEXT PRIMARY KEY,
                    token TEXT NOT NULL UNIQUE
                )
            """)
            db.execute("""
                CREATE TABLE IF NOT EXISTS push_delivery (
                    task_id TEXT PRIMARY KEY,
                    state TEXT NOT NULL
                )
            """)

    def issue_binding(self, now=None):
        """Create a short-lived, single-use code from the trusted server console."""
        now = int(time.time()) if now is None else now
        code = secrets.token_urlsafe(16)
        digest = hashlib.sha256(code.encode()).hexdigest()
        with self.transaction() as db:
            db.execute("DELETE FROM device_binding WHERE expires_at <= ?", (now,))
            db.execute("INSERT INTO device_binding VALUES (?, ?)", (digest, now + 600))
        return code

    def bind(self, code, now=None):
        """Exchange a binding code for a high-entropy device credential."""
        now = int(time.time()) if now is None else now
        code_digest = hashlib.sha256(code.encode()).hexdigest()
        device_id = uuid4().hex
        token = secrets.token_urlsafe(32)
        token_digest = hashlib.sha256(token.encode()).hexdigest()
        with self.transaction() as db:
            used = db.execute(
                "DELETE FROM device_binding WHERE digest = ? AND expires_at > ?", (code_digest, now)
            ).rowcount
            if used != 1:
                raise LookupError("Invalid or expired binding code")
            db.execute("INSERT INTO transcription_device (id, digest) VALUES (?, ?)", (device_id, token_digest))
        return device_id, token

    def authenticate(self, token):
        digest = hashlib.sha256(token.encode()).hexdigest()
        with self.transaction() as db:
            device = db.execute(
                "SELECT id FROM transcription_device WHERE digest = ? AND revoked = 0", (digest,)
            ).fetchone()
            if device is None:
                raise LookupError("Invalid device credential")
            return device["id"]

    def revoke_device(self, device_id):
        with self.transaction() as db:
            db.execute("UPDATE transcription_device SET revoked = 1 WHERE id = ?", (device_id,))
            db.execute("DELETE FROM push_device WHERE owner = ?", (device_id,))

    @contextmanager
    def transaction(self):
        with closing(sqlite3.connect(self.path, isolation_level=None)) as db:
            db.row_factory = sqlite3.Row
            db.execute("PRAGMA secure_delete = ON")
            db.execute("BEGIN IMMEDIATE")
            with db:
                yield db

    def reserve(self, owner, fingerprint, duration_ms, quota_ms, now=None, *, audio=None, bilingual=False):
        """Reserve free Speech duration and create or return the same media job."""
        if not owner or not re.fullmatch(r"[a-f0-9]{64}", fingerprint):
            raise ValueError("Invalid job owner or media fingerprint")
        if type(duration_ms) is not int or duration_ms <= 0 or type(quota_ms) is not int or quota_ms < 0:
            raise ValueError("Invalid audio duration or quota")
        now = int(time.time()) if now is None else now
        month = datetime.fromtimestamp(now, CHINA).strftime("%Y-%m")
        with self.transaction() as db:
            existing = db.execute(
                "SELECT id, duration_ms, state FROM transcription_job WHERE owner = ? AND fingerprint = ?",
                (owner, fingerprint),
            ).fetchone()
            if existing:
                if existing["duration_ms"] != duration_ms:
                    raise ValueError("Duration does not match the existing media job")
                task_id = existing["id"]
            else:
                reserved = db.execute(
                    "SELECT COALESCE(SUM(duration_ms), 0) FROM transcription_job WHERE quota_month = ?",
                    (month,),
                ).fetchone()[0]
                if reserved + duration_ms > quota_ms:
                    raise QuotaExceeded("Azure Speech quota is insufficient")
                task_id = uuid4().hex
                db.execute("""
                    INSERT INTO transcription_job (id, owner, fingerprint, duration_ms, quota_month, state, bilingual)
                    VALUES (?, ?, ?, ?, ?, 'queued', ?)
                """, (task_id, owner, fingerprint, duration_ms, month, bilingual))
            if audio is not None and (existing is None or existing["state"] == "queued"):
                db.execute("INSERT OR IGNORE INTO queued_audio VALUES (?, ?, ?)", (task_id, *audio))
            return task_id

    def set_push_token(self, owner, token):
        with self.transaction() as db:
            active = db.execute("SELECT 1 FROM transcription_device WHERE id = ? AND revoked = 0", (owner,))
            if active.fetchone() is None:
                raise LookupError("Invalid device")
            if not token:
                db.execute("DELETE FROM push_device WHERE owner = ?", (owner,))
                return
            db.execute("DELETE FROM push_device WHERE token = ? AND owner != ?", (token, owner))
            db.execute("""
                INSERT INTO push_device (owner, token) VALUES (?, ?)
                ON CONFLICT(owner) DO UPDATE SET token = excluded.token
            """, (owner, token))

    def claim_notice(self, now=None):
        now = int(time.time()) if now is None else now
        with self.transaction() as db:
            notice = db.execute("""
                SELECT j.id AS task_id, j.owner, j.fingerprint, j.expires_at, p.token
                FROM transcription_job AS j
                JOIN push_device AS p ON p.owner = j.owner
                JOIN transcription_device AS d ON d.id = j.owner AND d.revoked = 0
                LEFT JOIN push_delivery AS n ON n.task_id = j.id
                WHERE j.state = 'ready' AND j.expires_at > ? AND n.task_id IS NULL
                ORDER BY j.rowid LIMIT 1
            """, (now,)).fetchone()
            if notice is None:
                return None
            # An interrupted send may have reached APNs. Preserve its claim after a restart.
            db.execute("INSERT INTO push_delivery (task_id, state) VALUES (?, 'attempted')", (notice["task_id"],))
            return dict(notice)

    def finish_notice(self, notice, state):
        with self.transaction() as db:
            updated = db.execute("""
                UPDATE push_delivery SET state = ? WHERE task_id = ? AND state = 'attempted'
            """, (state, notice["task_id"])).rowcount
            if updated and state == "invalid_token":
                db.execute("DELETE FROM push_device WHERE owner = ? AND token = ?", (notice["owner"], notice["token"]))

    def reserve_translation(self, characters, quota, now=None):
        if type(characters) is not int or characters <= 0 or type(quota) is not int or quota < 0:
            raise ValueError("Invalid Translator character reservation")
        now = int(time.time()) if now is None else now
        month = datetime.fromtimestamp(now, CHINA).strftime("%Y-%m")
        with self.transaction() as db:
            row = db.execute("SELECT characters FROM translation_usage WHERE month = ?", (month,)).fetchone()
            used = row["characters"] if row is not None else 0
            if used + characters > quota:
                raise QuotaExceeded("Azure Translator quota is insufficient")
            db.execute("""
                INSERT INTO translation_usage (month, characters) VALUES (?, ?)
                ON CONFLICT(month) DO UPDATE SET characters = excluded.characters
            """, (month, used + characters))

    def claim(self, now=None, *, with_audio=False):
        """Claim at most one Azure session across workers."""
        now = int(time.time()) if now is None else now
        month = datetime.fromtimestamp(now, CHINA).strftime("%Y-%m")
        with self.transaction() as db:
            if db.execute("SELECT 1 FROM transcription_job WHERE state IN ('running', 'unknown')").fetchone():
                return None
            db.execute("UPDATE transcription_job SET state = 'quota_review' "
                       "WHERE state = 'queued' AND quota_month != ?", (month,))
            db.execute("DELETE FROM queued_audio WHERE task_id IN "
                       "(SELECT id FROM transcription_job WHERE state = 'quota_review')")
            row = db.execute("""
                SELECT id, owner, fingerprint, duration_ms, bilingual FROM transcription_job
                WHERE state = 'queued' AND (? = 0 OR id IN (SELECT task_id FROM queued_audio))
                ORDER BY rowid LIMIT 1
            """, (with_audio,)).fetchone()
            if row is None:
                return None
            job = dict(row)
            if not with_audio:
                job.pop("bilingual")
            db.execute("UPDATE transcription_job SET state = 'running' WHERE id = ?", (job["id"],))
            audio = db.execute(
                "SELECT media_duration_ms, wav FROM queued_audio WHERE task_id = ?", (job["id"],),
            ).fetchone()
            if audio is not None:
                job.update(audio)
                db.execute("DELETE FROM queued_audio WHERE task_id = ?", (job["id"],))
            return job

    def recover_running(self):
        """Keep saved English results and flag unfinished recognition after a restart."""
        with self.transaction() as db:
            db.execute("""
                UPDATE transcription_job SET state = CASE WHEN result IS NULL THEN 'unknown' ELSE 'ready' END
                WHERE state = 'running'
            """)

    def mark_unknown(self, task_id):
        """Preserve complete English when an attempt cannot finish."""
        with self.transaction() as db:
            db.execute("""
                UPDATE transcription_job SET state = CASE WHEN result IS NULL THEN 'unknown' ELSE 'ready' END
                WHERE id = ? AND state = 'running'
            """, (task_id,))

    def finish(self, task_id, result, now=None, *, pending_translation=False):
        """Store complete subtitles, waiting to publish when Chinese was requested."""
        if type(result) is not bytes or not 0 < len(result) <= MAXIMUM_BYTES:
            raise ValueError("Invalid transcript payload")
        now = int(time.time()) if now is None else now
        digest = hashlib.sha256(result).hexdigest()
        with self.transaction() as db:
            job = db.execute("""
                SELECT fingerprint, duration_ms FROM transcription_job
                WHERE id = ? AND state IN ('running', 'unknown')
            """, (task_id,)).fetchone()
            if job is None:
                raise LookupError("No active job for this result")
            validate_saved_transcript(result, job["fingerprint"], job["duration_ms"])
            db.execute("""
                UPDATE transcription_job SET state = ?, result = ?, digest = ?, expires_at = ?
                WHERE id = ? AND state IN ('running', 'unknown')
            """, ("running" if pending_translation else "ready", result, digest, now + RETENTION_SECONDS, task_id))
        return digest

    def expire(self, now=None):
        now = int(time.time()) if now is None else now
        with self.transaction() as db:
            self.expire_ready(db, now)

    @staticmethod
    def expire_ready(db, now):
        db.execute("""
            UPDATE transcription_job SET result = NULL, state = 'expired'
            WHERE state = 'ready' AND expires_at <= ?
        """, (now,))

    def task_for_media(self, owner, fingerprint):
        with self.transaction() as db:
            row = db.execute(
                "SELECT id FROM transcription_job WHERE owner = ? AND fingerprint = ?",
                (owner, fingerprint),
            ).fetchone()
            return row["id"] if row is not None else None

    def read(self, owner, task_id, now=None):
        now = int(time.time()) if now is None else now
        with self.transaction() as db:
            self.expire_ready(db, now)
            job = db.execute("""
                SELECT state, digest, result FROM transcription_job WHERE owner = ? AND id = ?
            """, (owner, task_id)).fetchone()
            if job is None:
                raise LookupError("No such task")
            return dict(job)

    def acknowledge(self, owner, task_id, digest, now=None):
        """Accept the saved result's exact digest, including a repeated receipt."""
        now = int(time.time()) if now is None else now
        with self.transaction() as db:
            self.expire_ready(db, now)
            count = db.execute("""
                UPDATE transcription_job SET result = NULL, state = 'delivered'
                WHERE owner = ? AND id = ? AND digest = ? AND state IN ('ready', 'delivered')
            """, (owner, task_id, digest)).rowcount
        return count == 1
