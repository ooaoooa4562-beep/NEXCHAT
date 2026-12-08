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


# Ephemeral presence, deliberately separate from message-history wakeups.
# No draft contents or database writes. Subscribers have bounded queues.
_typing_watchers = {}

@contextmanager
def watch_typing(chat):
    loop = asyncio.get_running_loop()
    queue = asyncio.Queue(maxsize=16)
    entry = (loop, queue)
    with _lock:
        _typing_watchers.setdefault(chat, set()).add(entry)
    try:
        yield queue
    finally:
        with _lock:
            entries = _typing_watchers[chat]
            entries.discard(entry)
            if not entries:
                del _typing_watchers[chat]

def _offer_typing(queue, event):
    if queue.full():
        queue.get_nowait()
    queue.put_nowait(event)

def typing(chat, uid, active):
    with _lock:
        for loop, queue in _typing_watchers.get(chat, ()):
            if not loop.is_closed():
                loop.call_soon_threadsafe(_offer_typing, queue, (uid, active))
