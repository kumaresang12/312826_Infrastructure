"""
JSON file storage adapter — the single module that touches the filesystem for app data.

This is the future migration seam for S3, DynamoDB, or another hosted store.

IMPORTANT: This store is NOT safe for concurrent writers. The application MUST run
with a single Uvicorn worker (--workers 1). If horizontal scaling is required,
migrate to a proper database or use an external lock (e.g., DynamoDB conditional writes).
"""

from __future__ import annotations

import asyncio
import json
import os
import tempfile
import threading
import time
from pathlib import Path
from typing import Any

from ..config import settings

_write_lock = threading.Lock()


def _data_path(filename: str) -> Path:
    """Resolve a data file path relative to the configured data directory."""
    return settings.data_dir / filename


def read_json(filename: str) -> Any:
    """Read and parse a JSON data file. Retry once on transient error."""
    path = _data_path(filename)
    for attempt in range(2):
        try:
            text = path.read_text(encoding="utf-8")
            return json.loads(text)
        except (OSError, json.JSONDecodeError):
            if attempt == 0:
                time.sleep(0.05)
            else:
                raise
    return None  # unreachable but satisfies type checker


def write_json(filename: str, data: Any) -> None:
    """Atomically write JSON data to a file using temp-file + os.replace."""
    path = _data_path(filename)
    path.parent.mkdir(parents=True, exist_ok=True)

    with _write_lock:
        fd, tmp_path = tempfile.mkstemp(
            dir=str(path.parent), suffix=".tmp", prefix=".write_"
        )
        try:
            with os.fdopen(fd, "w", encoding="utf-8") as f:
                json.dump(data, f, indent=2, ensure_ascii=False)
                f.flush()
                os.fsync(f.fileno())
            os.replace(tmp_path, str(path))
        except Exception:
            # Clean up temp file on failure
            try:
                os.unlink(tmp_path)
            except OSError:
                pass
            raise

    # Invalidate summary cache on any data write
    try:
        from .status_service import invalidate_summary_cache
        invalidate_summary_cache()
    except ImportError:
        pass


async def read_json_async(filename: str) -> Any:
    """Async wrapper — runs read_json in a thread pool."""
    return await asyncio.to_thread(read_json, filename)


async def write_json_async(filename: str, data: Any) -> None:
    """Async wrapper — runs write_json in a thread pool."""
    await asyncio.to_thread(write_json, filename, data)
