"""Bounded temporary storage for encrypted upload frames. Offsets are byte offsets."""
from tempfile import TemporaryFile
from threading import Lock, Timer
from fastapi import HTTPException

CHUNK = 512 * 1024
_lock = Lock()
_parts = {}


def _expire(key, stream):
    with _lock:
        item = _parts.get(key)
        if item and item[0] is stream:
            del _parts[key]
            stream.close()


def append(key, offset, total, data):
    with _lock:
        entry = _parts.get(key)
        if entry is None:
            if offset:
                raise HTTPException(410, "Transfer expired")
            if len(_parts) >= 12 or sum(k[0] == key[0] for k in _parts) >= 2:
                raise HTTPException(429, "Transfer capacity reached")
            stream = TemporaryFile()
            timer = Timer(600, _expire, args=(key, stream))
            timer.daemon = True
            timer.start()
            entry = _parts[key] = (stream, total, timer)
        stream, expected, timer = entry
        end = stream.seek(0, 2)
        if total != expected or offset > end:
            raise HTTPException(409, "Offset mismatch")
        if offset < end:
            stream.seek(offset)
            if stream.read(len(data)) != data:
                raise HTTPException(409, "Part mismatch")
        else:
            stream.write(data)
            end += len(data)
        if end < total:
            return end, None
        del _parts[key]
        timer.cancel()
        with stream:
            stream.seek(0)
            return end, stream.read()
