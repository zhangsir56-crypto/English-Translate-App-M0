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
                    UNIQUE (owner, fingerprint)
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

    @contextmanager
    def transaction(self):
        with closing(sqlite3.connect(self.path, isolation_level=None)) as db:
            db.row_factory = sqlite3.Row
            db.execute("PRAGMA secure_delete = ON")
            db.execute("BEGIN IMMEDIATE")
            with db:
                yield db

    def reserve(self, owner, fingerprint, duration_ms, quota_ms, now=None, *, audio=None):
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
                    INSERT INTO transcription_job (id, owner, fingerprint, duration_ms, quota_month, state)
                    VALUES (?, ?, ?, ?, ?, 'queued')
                """, (task_id, owner, fingerprint, duration_ms, month))
            if audio is not None and (existing is None or existing["state"] == "queued"):
                db.execute("INSERT OR IGNORE INTO queued_audio VALUES (?, ?, ?)", (task_id, *audio))
            return task_id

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
                SELECT id, owner, fingerprint, duration_ms FROM transcription_job
                WHERE state = 'queued' AND (? = 0 OR id IN (SELECT task_id FROM queued_audio))
                ORDER BY rowid LIMIT 1
            """, (with_audio,)).fetchone()
            if row is None:
                return None
            job = dict(row)
            db.execute("UPDATE transcription_job SET state = 'running' WHERE id = ?", (job["id"],))
            audio = db.execute(
                "SELECT media_duration_ms, wav FROM queued_audio WHERE task_id = ?", (job["id"],),
            ).fetchone()
            if audio is not None:
                job.update(audio)
                db.execute("DELETE FROM queued_audio WHERE task_id = ?", (job["id"],))
            return job

    def recover_running(self):
        """After the serving process exits, any unfinished submission needs review."""
        with self.transaction() as db:
            db.execute("UPDATE transcription_job SET state        position: 135, duration: 985,
            preview: Binding(get: { preview }, set: { preview = $0 }),
            seek: { seeks.append($0) }
        ))
        func label(at time: Double) -> String {
            LessonProgressSlider.timeLabel(position: time, duration: 985, preview: preview)
        }

        XCTAssertEqual(label(at: 0), "00:00 / 16:25")
        XCTAssertEqual(label(at: 135), "02:15 / 16:25")
        XCTAssertEqual(label(at: 985), "16:25 / 16:25")
        coordinator.began(slider)
        XCTAssertEqual(label(at: 135), "拖动到 02:15 / 16:25")
        XCTAssertEqual(label(at: 138), "拖动到 02:15 / 16:25")
        XCTAssertTrue(seeks.isEmpty)
        coordinator.cancelled()
        XCTAssertEqual(label(at: 138), "02:18 / 16:25")
        XCTAssertTrue(seeks.isEmpty)

        coordinator.began(slider)
        slider.value = 140
        coordinator.finished(slider)
        XCTAssertEqual(seeks, [140])
        XCTAssertEqual(label(at: 140), "02:20 / 16:25")
    }

    @MainActor
    func testCaptionHighlightAdvancesAfterSeekWhileSelectionPausesScrolling() {
        let captions = [
            Caption(start: 0.5, end: 1.5, text: "First"),
            Caption(start: 2, end: 3, text: "Seek target"),
            Caption(start: 3, end: 4, text: "Next")
        ]
        let view = UITextView()
        view.isEditable = false
        view.isSelectable = true
        let coordinator = CaptionReader.Coordinator(CaptionReader(
            captions: captions, active: Timeline.activeIndex(at: 2, captions: captions), onSeek: { _ in }
        ))
        coordinator.render(view)

        let targetOffset = ("First\n\n" as NSString).length
        let nextOffset = ("First\n\nSeek target\n\n" as NSString).length
        XCTAssertNotNil(view.textStorage.attribute(.backgroundColor, at: targetOffset, effectiveRange: nil))
        let selection = NSRange(location: targetOffset, length: 4)
        view.selectedRange = selection
        XCTAssertEqual(view.selectedRange, selection)

        coordinator.parent = CaptionReader(
            captions: captions, active: Timeline.activeIndex(at: 3, captions: captions), onSeek: { _ in }
        )
        coordinator.render(view)

        XCTAssertEqual(view.selectedRange, selection)
        XCTAssertNil(view.textStorage.attribute(.backgroundColor, at: targetOffset, effectiveRange: nil))
        XCTAssertNotNil(view.textStorage.attribute(.backgroundColor, at: nextOffset, effectiveRange: nil))
    }
    #endif

    func testSeekClampsBothEndsAndInvalidInputs() {
        XCTAssertEqual(Timeline.clamped(3 - 15, duration: 20), 0)
        XCTAssertEqual(Timeline.clamped(18 + 15, duration: 20), 20)
        XCTAssertEqual(Timeline.clamped(7.5, duration: 20), 7.5)
        XCTAssertEqual(Timeline.clamped(.nan, duration: 20), 0)
        XCTAssertEqual(Timeline.clamped(5, duration: .infinity), 0)
        XCTAssertEqual(Timeline.clamped(5, duration: 0), 0)
    }
    func testFixtureHasOrderedValidRanges() {
        var end = 0.0
        for caption in Timeline.fixture {
            XCTAssertGreaterThanOrEqual(caption.start, end)
            XCTAssertGreaterThan(caption.end, caption.start)
            XCTAssertFalse(caption.text.isEmpty)
            end = caption.end
        }
    }
}

final class MediaFormatTests: XCTestCase {
    func testMP3AndMP4KeepTheirOwnExtension() {
        XCTAssertEqual(MediaFormat(fileExtension: "MP3")?.rawValue, "mp3")
        XCTAssertEqual(MediaFormat(fileExtension: "mp4")?.rawValue, "mp4")
        XCTAssertEqual(MediaFormat(fileExtension: "PDF")?.rawValue, "pdf")
        XCTAssertTrue(MediaFormat.mp3.isMedia)
        XCTAssertTrue(MediaFormat.mp4.isMedia)
        XCTAssertFalse(MediaFormat.pdf.isMedia)
    }

    func testUnsupportedFormatsAreNotSilentlyRenamed() {
        for ext in ["", "txt", "wav", "m4a", ".mp3", "mp3.exe"] {
            XCTAssertNil(MediaFormat(fileExtension: ext))
        }
    }

    #if !SWIFT_PACKAGE
    func testInvalidMP3KeepsOriginalAndCleansTemporaryCopy() async throws {
        let manager = FileManager.default
        let folder = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: folder) }
        let source = folder.appendingPathComponent("broken.mp3")
        let contents = Data("This is text, not MP3 audio.".utf8)
        try contents.write(to: source)
        let imports = manager.temporaryDirectory.appendingPathComponent("M0Imports", isDirectory: true)
        let before = Set((try? manager.contentsOfDirectory(atPath: imports.path)) ?? [])
        do {
            let result = try await ImportFile.copy(source, media: true)
            try? manager.removeItem(at: result.url)
            XCTFail("Text renamed to MP3 must not be imported as audio")
        } catch {
            XCTAssertEqual(try Data(contentsOf: source), contents)
            XCTAssertEqual(Set((try? manager.contentsOfDirectory(atPath: imports.path)) ?? []), before)
        }
    }
    #endif
}
