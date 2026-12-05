"""Wake same-process chat readers after commit. Other workers periodically reconcile."""
import asyncio
import threading
from contextlib import contextmanager

_lock = threading.Lock()
_watchers = {}

@contextmanager
def watch(chat):
    loop = asyncio.get_running_loop()
    event = asyncio.Event()
    entry = (loop, event)
    with _lock:
        _watchers.setdefault(chat, set()).add(entry)
    try:
        yield event
    finally:
        with _lock:
            entries = _watchers[chat]
            entries.discard(entry)
            if not entries:
                del _watchers[chat]

def changed(chat):
    with _lock:
        for loop, event in _watchers.get(chat, ()):
            if not loop.is_closed():
                loop.call_soon_threadsafe(event.set)
