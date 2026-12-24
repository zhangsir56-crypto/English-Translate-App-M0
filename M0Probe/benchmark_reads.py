"""Count SQL statement types on synthetic read paths without logging values."""
import sqlite3
from collections import Counter
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch

from transcription_jobs import TranscriptionJobs


def measure(jobs_class=TranscriptionJobs, rounds=100):
    counts = Counter()
    connect = sqlite3.connect

    def trace(sql):
        statement = sql.strip().upper()
        if statement.startswith("BEGIN IMMEDIATE"):
            counts["write_begins"] += 1
        if statement.startswith("UPDATE"):
            counts["updates"] += 1

    def traced(*args, **kwargs):
        db = connect(*args, **kwargs)
        db.set_trace_callback(trace)
        return db

    with TemporaryDirectory() as root:
        jobs = jobs_class(Path(root) / "queue.db")
        owner, token = jobs.bind(jobs.issue_binding())
        task = jobs.reserve(owner, "a" * 64, 250, 500)
        with patch.object(sqlite3, "connect", side_effect=traced):
            for _ in range(rounds):
                jobs.authenticate(token)
                jobs.task_for_media(owner, "a" * 64)
                jobs.status(owner, task, 500, None)
                jobs.read(owner, task)
    return counts["write_begins"], counts["updates"]


if __name__ == "__main__":
    print("100 rounds: BEGIN IMMEDIATE=%d UPDATE=%d" % measure())
