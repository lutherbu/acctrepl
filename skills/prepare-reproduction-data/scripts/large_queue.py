"""One project-wide FIFO for live large downloads, with restartable private tickets."""
from contextlib import contextmanager
import fcntl
import hashlib
import json
import time


def _try_lock(file, mode):
    try:
        fcntl.flock(file, mode | fcntl.LOCK_NB)
    except BlockingIOError:
        return False
    return True


def _wait_for(file, mode, check):
    while not _try_lock(file, mode):
        check()
        time.sleep(0.5)


@contextmanager
def download_slot(directory, paper, plan, phase, source, byte_bound, check):
    directory.mkdir(mode=0o700, parents=True, exist_ok=True)
    key = hashlib.sha256(json.dumps([paper, plan, phase, source]).encode()).hexdigest()
    check()
    with (directory / 'admission.lock').open('a+') as admission:
        fcntl.flock(admission, fcntl.LOCK_EX)
        pending = sorted(directory.glob('[0-9]*.json'))
        ticket = next((p for p in pending if p.stem.endswith('-' + key)), None)
        if ticket is None:
            seq = int(pending[-1].name.split('-', 1)[0]) + 1 if pending else 1
            ticket = directory / f'{seq:020d}-{key}.json'
        predecessors = [p for p in pending if p.name < ticket.name]
        lease = ticket.open('a+')
        try:
            if not _try_lock(lease, fcntl.LOCK_EX):
                raise RuntimeError('This download ticket already has an active worker')
            lease.seek(0)
            try:
                enqueued = json.load(lease)['enqueued_at']
            except (ValueError, KeyError):
                enqueued = int(time.time())
            lease.seek(0)
            lease.truncate()
            json.dump(dict(paper_id=paper, plan=plan, phase=phase, source=source,
                           projected_bytes=byte_bound, enqueued_at=enqueued), lease)
            lease.flush()
        except BaseException:
            lease.close()
            raise
    try:
        # Each live predecessor owns its ticket even while waiting. A dead worker
        # releases its OS locks automatically; its next invocation can reuse its ticket.
        for earlier in predecessors:
            try:
                predecessor = earlier.open()
            except FileNotFoundError:
                continue
            with predecessor:
                _wait_for(predecessor, fcntl.LOCK_SH, check)
        with (directory / 'transfer.lock').open('a+') as active:
            _wait_for(active, fcntl.LOCK_EX, check)
            check()
            active.seek(0)
            active.truncate()
            active.write(ticket.name)
            active.flush()
            yield
    finally:
        with (directory / 'admission.lock').open('a+') as admission:
            fcntl.flock(admission, fcntl.LOCK_EX)
            ticket.unlink(missing_ok=True)
            lease.close()


def queue_status(directory):
    if not (directory / 'admission.lock').exists():
        return []
    with (directory / 'admission.lock').open() as admission:
        fcntl.flock(admission, fcntl.LOCK_SH)
        current = None
        active_path = directory / 'transfer.lock'
        if active_path.exists():
            with active_path.open() as active:
                if not _try_lock(active, fcntl.LOCK_SH):
                    current = active.read()
        result = []
        for ticket in sorted(directory.glob('[0-9]*.json')):
            with ticket.open() as lease:
                live = not _try_lock(lease, fcntl.LOCK_SH)
                try:
                    details = json.load(lease)
                except ValueError:
                    # A process may die before finishing its first ticket write.
                    if live:
                        raise
                    continue
            status = 'running' if live and ticket.name == current else 'waiting' if live else 'interrupted'
            result.append({**details, 'status': status})
        return result
