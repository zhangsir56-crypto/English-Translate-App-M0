"""Persistent state and quota reservation for the M2 Azure English path."""
import hashlib
import logging
import re
import secrets
import sqlite3
import time
from contextlib import closing, contextmanager
from datetime import datetime, timedelta, timezone
from pathlib import Path
from uuid import uuid4

from transcript_result import MAXIMUM_BYTES, validate_saved_transcript


CHINA = timezone(timedelta(hours=8))
RETENTION_SECONDS = 7 * 24 * 60 * 60
F0_MONTHLY_CHARACTERS = 2_000_000


def read_translation_meter(path, now=None, *, quota=None):
    """Report this backend's observed usage on its existing China-time month boundary."""
    now = int(time.time()) if now is None else now
    month = datetime.fromtimestamp(now, CHINA).strftime("%Y-%m")
    uri = Path(path).absolute().as_uri() + "?mode=ro"
    with closing(sqlite3.connect(uri, uri=True)) as db:
        db.execute("BEGIN")
        if quota is not None:
            if type(quota) is not int or quota < 0:
                raise ValueError("Invalid project allowance")
            usage = db.execute("SELECT characters FROM translation_usage WHERE month = ?", (month,)).fetchone()
            reserved = usage[0] if usage else 0
        row = db.execute("""
            SELECT characters, unmetered_responses FROM translation_metered_usage WHERE month = ?
        """, (month,)).fetchone()
    characters, unmetered = row or (0, 0)
    report = {
        "month": month,
        "metered_chars": characters,
        "unmetered_responses": unmetered,
        "estimated_f0_remaining_chars": max(0, F0_MONTHLY_CHARACTERS - characters),
    }
    if quota is not None:
        report.update(project_limit=quota, project_reserved=reserved,
                      project_remaining=max(0, quota - reserved),
                      reserved_minus_metered=reserved - characters)
    return report


class QuotaExceeded(Exception):
    pass


class RetryUnavailable(Exception):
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
            db.execute("""CREATE INDEX IF NOT EXISTS ready_expiry
                          ON transcription_job(expires_at) WHERE state = 'ready'""")
            columns = {row["name"] for row in db.execute("PRAGMA table_info(transcription_job)")}
            if "bilingual" not in columns:
                db.execute("ALTER TABLE transcription_job ADD COLUMN bilingual INTEGER NOT NULL DEFAULT 0")
            if "retry_no" not in columns:
                db.execute("ALTER TABLE transcription_job ADD COLUMN retry_no INTEGER NOT NULL DEFAULT 0")
            db.execute("""
                CREATE TABLE IF NOT EXISTS transcription_retry (
                    task_id TEXT NOT NULL,
                    retry_no INTEGER NOT NULL,
                    provider TEXT NOT NULL,
                    quota_month TEXT NOT NULL,
                    duration_ms INTEGER NOT NULL,
                    media_duration_ms INTEGER NOT NULL,
                    remote_id TEXT,
                    poll_after INTEGER,
                    PRIMARY KEY (task_id, retry_no)
                )
            """)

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
                CREATE TABLE IF NOT EXISTS youdao_text_usage (
                    month TEXT PRIMARY KEY,
                    characters INTEGER NOT NULL
                )
            """)
            db.execute("""
                CREATE TABLE IF NOT EXISTS translation_metered_usage (
                    month TEXT PRIMARY KEY,
                    characters INTEGER NOT NULL,
                    unmetered_responses INTEGER NOT NULL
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
        with self.snapshot() as db:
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
    def snapshot(self):
        with closing(sqlite3.connect(self.path, isolation_level=None, timeout=5)) as db:
            db.row_factory = sqlite3.Row
            db.execute("PRAGMA query_only = ON")
            db.execute("BEGIN")
            with db:
                yield db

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
                reserved = self.reserved_speech(db, "azure", month)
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

    @staticmethod
    def reserved_speech(db, provider, month):
        retries = db.execute("""
            SELECT COALESCE(SUM(duration_ms), 0) FROM transcription_retry
            WHERE provider = ? AND quota_month = ?
        """, (provider, month)).fetchone()[0]
        if provider != "azure":
            return retries
        return retries + db.execute("""
            SELECT COALESCE(SUM(duration_ms), 0) FROM transcription_job WHERE quota_month = ?
        """, (month,)).fetchone()[0]

    def reserve_retry(self, owner, task_id, fingerprint, previous, provider, quota_ms,
                      duration_ms, audio, now=None):
        """Serialize a deliberate full-media retry with duplicate requests and result delivery."""
        month = datetime.fromtimestamp(time.time() if now is None else now, CHINA).strftime("%Y-%m")
        with self.transaction() as db:
            job = db.execute("""
                SELECT state, result, duration_ms, retry_no FROM transcription_job
                WHERE owner = ? AND id = ? AND fingerprint = ?
            """, (owner, task_id, fingerprint)).fetchone()
            if job is None:
                raise LookupError("No such media task")
            if job["result"] is not None or job["state"] in ("delivered", "expired"):
                return task_id
            current = job["retry_no"]
            if previous < current:
                return task_id
            if previous != current or job["state"] != "interrupted":
                raise RetryUnavailable("The original task has not confirmed an interruption")
            if provider not in ("azure", "youdao") or quota_ms is None:
                raise RetryUnavailable("The selected provider is disabled")
            if duration_ms != job["duration_ms"]:
                raise ValueError("Duration does not match the original media")
            if self.reserved_speech(db, provider, month) + duration_ms > quota_ms:
                raise QuotaExceeded("Selected provider quota is insufficient")
            db.execute("""
                INSERT INTO transcription_retry (task_id, retry_no, provider, quota_month, duration_ms, media_duration_ms)
                VALUES (?, ?, ?, ?, ?, ?)
            """, (task_id, current + 1, provider, month, duration_ms, audio[0]))
            db.execute("UPDATE transcription_job SET state = 'retry_queued', retry_no = ? WHERE id = ?",
                       (current + 1, task_id))
            db.execute("INSERT INTO queued_audio VALUES (?, ?, ?)", (task_id, *audio))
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

    def reserve_translation(self, characters, quota, now=None, *, youdao_text=False):
        if type(characters) is not int or characters <= 0 or type(quota) is not int or quota < 0:
            raise ValueError("Invalid Translator character reservation")
        now = int(time.time()) if now is None else now
        month = datetime.fromtimestamp(now, CHINA).strftime("%Y-%m")
        with self.transaction() as db:
            table = "youdao_text_usage" if youdao_text else "translation_usage"
            row = db.execute(f"SELECT characters FROM {table} WHERE month = ?", (month,)).fetchone()
            used = row["characters"] if row is not None else 0
            if used + characters > quota:
                raise QuotaExceeded("Translation quota is insufficient")
            db.execute(f"""
                INSERT INTO {table} (month, characters) VALUES (?, ?)
                ON CONFLICT(month) DO UPDATE SET characters = excluded.characters
            """, (month, used + characters))

    def record_translation_usage(self, characters, now=None):
        now = int(time.time()) if now is None else now
        month = datetime.fromtimestamp(now, CHINA).strftime("%Y-%m")
        try:
            with self.transaction() as db:
                db.execute("""
                    INSERT INTO translation_metered_usage (month, characters, unmetered_responses)
                    VALUES (?, ?, ?)
                    ON CONFLICT(month) DO UPDATE SET
                        characters = translation_metered_usage.characters + excluded.characters,
                        unmetered_responses = translation_metered_usage.unmetered_responses + excluded.unmetered_responses
                """, (month, characters or 0, int(characters is None)))
        except sqlite3.Error:
            logging.exception("Could not record Azure Translator metered usage")

    def next_poll(self):
        with closing(sqlite3.connect(self.path)) as db:
            return db.execute("""
                SELECT MIN(r.poll_after) FROM transcription_job j
                JOIN transcription_retry r ON r.task_id = j.id AND r.retry_no = j.retry_no
                WHERE j.state = 'polling' AND r.provider = 'youdao'
            """).fetchone()[0]

    def claim(self, now=None, *, with_audio=False, allow_youdao=False,
              azure_limit=None, youdao_limit=None):
        """Claim queued media or one due poll of an already-submitted Youdao task."""
        now = int(time.time()) if now is None else now
        month = datetime.fromtimestamp(now, CHINA).strftime("%Y-%m")
        with self.transaction() as db:
            self.expire_ready(db, now)
            if db.execute("SELECT 1 FROM transcription_job WHERE state = 'running'").fetchone():
                return None
            db.execute("UPDATE transcription_job SET state = 'quota_review' "
                       "WHERE state IN ('queued', 'retry_queued') AND COALESCE((SELECT quota_month FROM transcription_retry "
                       "WHERE task_id = transcription_job.id AND retry_no = transcription_job.retry_no), "
                       "quota_month) != ?", (month,))
            db.execute("DELETE FROM queued_audio WHERE task_id IN "
                       "(SELECT id FROM transcription_job WHERE state = 'quota_review')")
            # Unknown attempts stay fully charged. Only advance independent reservations
            # when the current provider budget covers the entire ledger.
            azure_ok = youdao_ok = True
            if db.execute("SELECT 1 FROM transcription_job WHERE state = 'unknown' LIMIT 1").fetchone():
                azure_ok = azure_limit is not None and self.reserved_speech(db, "azure", month) <= azure_limit
                youdao_ok = youdao_limit is not None and self.reserved_speech(db, "youdao", month) <= youdao_limit
            row = db.execute("""
                SELECT j.id, j.owner, j.fingerprint, j.duration_ms, j.bilingual, j.retry_no,
                       COALESCE(r.provider, 'azure') AS provider, r.remote_id, r.media_duration_ms
                FROM transcription_job AS j
                LEFT JOIN transcription_retry AS r ON r.task_id = j.id AND r.retry_no = j.retry_no
                WHERE (j.state = 'polling' AND ? AND r.poll_after <= ?)
                  OR (j.state IN ('queued', 'retry_queued') AND (? = 0 OR j.id IN (SELECT task_id FROM queued_audio))
                      AND (? OR r.provider IS NULL OR r.provider = 'azure')
                      AND CASE WHEN r.provider = 'youdao' THEN ? ELSE ? END)
                ORDER BY j.rowid LIMIT 1
            """, (allow_youdao, now, with_audio, allow_youdao, youdao_ok, azure_ok)).fetchone()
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
                UPDATE transcription_job SET state = CASE
                    WHEN result IS NOT NULL THEN 'ready'
                    WHEN EXISTS (SELECT 1 FROM transcription_retry AS r WHERE r.task_id = transcription_job.id
                        AND r.retry_no = transcription_job.retry_no AND r.remote_id IS NOT NULL) THEN 'polling'
                    ELSE 'unknown' END
                WHERE state = 'running'
            """)

    def mark_interrupted(self, task_id, retry_no):
        with self.transaction() as db:
            db.execute("""
                UPDATE transcription_job SET state = CASE WHEN result IS NULL THEN 'interrupted' ELSE 'ready' END
                WHERE id = ? AND retry_no = ? AND state = 'running'
            """, (task_id, retry_no))

    def remember_youdao_task(self, task_id, retry_no, remote_id, poll_after):
        with self.transaction() as db:
            updated = db.execute("""
                UPDATE transcription_retry SET remote_id = ?, poll_after = ?
                WHERE task_id = ? AND retry_no = ? AND provider = 'youdao' AND remote_id IS NULL
            """, (remote_id, poll_after, task_id, retry_no)).rowcount
            if updated != 1:
                raise LookupError("No active Youdao submission")

    def defer_youdao_poll(self, task_id, retry_no, poll_after):
        with self.transaction() as db:
            updated = db.execute("""
                UPDATE transcription_retry SET poll_after = ?
                WHERE task_id = ? AND retry_no = ? AND provider = 'youdao' AND remote_id IS NOT NULL
            """, (poll_after, task_id, retry_no)).rowcount
            if updated:
                db.execute("""
                    UPDATE transcription_job SET state = 'polling'
                    WHERE id = ? AND retry_no = ? AND state = 'running' AND result IS NULL
                """, (task_id, retry_no))
            return updated == 1

    def mark_unknown(self, task_id, retry_no=0):
        """Preserve complete English when an attempt cannot finish."""
        with self.transaction() as db:
            db.execute("""
                UPDATE transcription_job SET state = CASE WHEN result IS NULL THEN 'unknown' ELSE 'ready' END
                WHERE id = ? AND retry_no = ? AND state = 'running'
            """, (task_id, retry_no))

    def finish(self, task_id, result, now=None, *, pending_translation=False, retry_no=0):
        """Store complete subtitles, waiting to publish when Chinese was requested."""
        if type(result) is not bytes or not 0 < len(result) <= MAXIMUM_BYTES:
            raise ValueError("Invalid transcript payload")
        now = int(time.time()) if now is None else now
        digest = hashlib.sha256(result).hexdigest()
        with self.transaction() as db:
            job = db.execute("""
                SELECT fingerprint, duration_ms, state, retry_no FROM transcription_job
                WHERE id = ? AND ((retry_no = ? AND state IN ('running', 'unknown', 'interrupted'))
                    OR (retry_no = ? AND state = 'retry_queued'))
            """, (task_id, retry_no, retry_no + 1)).fetchone()
            if job is None:
                raise LookupError("No active job for this result")
            validate_saved_transcript(result, job["fingerprint"], job["duration_ms"])
            if job["state"] == "retry_queued":
                db.execute("DELETE FROM queued_audio WHERE task_id = ?", (task_id,))
                db.execute("DELETE FROM transcription_retry WHERE task_id = ? AND retry_no = ?",
                           (task_id, job["retry_no"]))
                pending_translation = False
            db.execute("""
                UPDATE transcription_job SET state = ?, result = ?, digest = ?, expires_at = ?
                WHERE id = ?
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

    def reusable_upload(self, owner, fingerprint, retry_task, previous):
        """Only bypass conversion for a verified body that needs no new reservation."""
        with self.snapshot() as db:
            job = db.execute("""
                SELECT j.id, j.state, j.retry_no, a.task_id AS audio
                FROM transcription_job j LEFT JOIN queued_audio a ON a.task_id = j.id
                WHERE j.owner = ? AND j.fingerprint = ?
            """, (owner, fingerprint)).fetchone()
        if retry_task is not None:
            if job is None or job["id"] != retry_task:
                raise LookupError("No such media task")
            if previous < job["retry_no"] or job["state"] in ("ready", "expired", "delivered"):
                return retry_task
            return None
        if job is None or (job["state"] == "queued" and job["audio"] is None):
            return None
        return job["id"]

    def task_for_media(self, owner, fingerprint):
        with self.snapshot() as db:
            row = db.execute(
                "SELECT id FROM transcription_job WHERE owner = ? AND fingerprint = ?",
                (owner, fingerprint),
            ).fetchone()
            return row["id"] if row is not None else None

    def read(self, owner, task_id, now=None):
        now = int(time.time()) if now is None else now
        with self.snapshot() as db:
            job = db.execute("""
                SELECT CASE WHEN state = 'ready' AND expires_at <= ? THEN 'expired' ELSE state END AS state,
                       digest, CASE WHEN state = 'ready' AND expires_at <= ? THEN NULL ELSE result END AS result
                FROM transcription_job WHERE owner = ? AND id = ?
            """, (now, now, owner, task_id)).fetchone()
            if job is None:
                raise LookupError("No such task")
            return dict(job)

    def status(self, owner, task_id, azure_quota, youdao_quota, now=None):
        now = int(time.time()) if now is None else now
        month = datetime.fromtimestamp(now, CHINA).strftime("%Y-%m")
        with self.snapshot() as db:
            job = db.execute("""
                SELECT j.state, j.expires_at, j.retry_no, j.duration_ms, COALESCE(r.provider, 'azure') AS provider
                FROM transcription_job AS j
                LEFT JOIN transcription_retry AS r ON r.task_id = j.id AND r.retry_no = j.retry_no
                WHERE j.owner = ? AND j.id = ?
            """, (owner, task_id)).fetchone()
            if job is None:
                raise LookupError("No such task")
            state = job["state"]
            if state == "ready" and job["expires_at"] <= now:
                state = "expired"
            status = {"state": "queued" if state == "retry_queued" else state}
            if job["provider"] == "youdao":
                status["provider"] = "youdao"
            if state == "interrupted":
                status["retry"] = dict(
                    number=job["retry_no"], durationMs=job["duration_ms"],
                    azureUsedMs=self.reserved_speech(db, "azure", month),
                    azureQuotaMs=azure_quota, youdaoEnabled=youdao_quota is not None,
                )
            return status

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
