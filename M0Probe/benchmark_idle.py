"""Run the real idle worker loops with virtual waits, no HTTP or provider calls."""
from transcription_http import TranscriptionServer


class VirtualDay:
    def __init__(self):
        self.seconds = 0
        self.checks = 0

    def is_set(self):
        return self.seconds >= 86400

    def clear(self):
        pass

    def wait(self, timeout):
        assert timeout > 0 and self.checks > 0
        self.seconds += timeout

    def recover_running(self):
        pass

    def claim(self, **kwargs):
        self.checks += 1

    claim_notice = claim


def idle_checks():
    counts = []
    for worker in ("run_worker", "run_notice_worker"):
        day = VirtualDay()
        with TranscriptionServer(0, day) as server:
            if worker == "run_worker":
                server.work_event = day
            else:
                server.notice_event = day
            getattr(server, worker)(day, None)
        counts.append(day.checks)
    return counts


if __name__ == "__main__":
    counts = idle_checks()
    print("virtual 24h idle claims: speech=%d notices=%d total=%d" % (*counts, sum(counts)))
