#!/usr/bin/env python3
"""Redact credentials from Codemagic and Xcode text logs before archiving."""

from pathlib import Path
import re
from typing import Iterable

_REDACTED = "[REDACTED]"
_PATTERNS = (
    re.compile(r"(?im)(authorization\\s*:\\s*(?:bearer|basic)\\s+)\\S+"),
    re.compile(r"(?im)([A-Z0-9_.-]*(?:TOKEN|SECRET|PASSWORD|API[_-]?KEY|PRIVATE[_-]?KEY)\\s*[=:]\\s*)[^\\s,;]+"),
    re.compile(r"-----BEGIN [A-Z ]*PRIVATE KEY-----.*?-----END [A-Z ]*PRIVATE KEY-----", re.S),
)


def redact_file(path: Path, secrets: Iterable[str]) -> None:
    """Redact known environment secrets and common credential patterns in a log."""
    path = Path(path)
    try:
        content = path.read_text(encoding="utf-8", errors="replace")
    except (OSError, UnicodeError):
        return

    for secret in sorted({value for value in secrets if value and len(value) >= 6}, key=len, reverse=True):
        content = content.replace(secret, _REDACTED)
    for pattern in _PATTERNS:
        content = pattern.sub(lambda match: (match.group(1) if match.lastindex else "") + _REDACTED, content)
    try:
        path.write_text(content, encoding="utf-8")
    except OSError:
        pass


if __name__ == "__main__":
    import os
    import sys

    secret_values = [
        value
        for key, value in os.environ.items()
        if re.search(r"(TOKEN|SECRET|PASSWORD|PRIVATE_KEY|API_KEY)", key, re.I)
    ]
    for argument in sys.argv[1:]:
        candidate = Path(argument)
        if candidate.is_file():
            redact_file(candidate, secret_values)
        elif candidate.is_dir():
            for log_path in candidate.rglob("*.log"):
                redact_file(log_path, secret_values)
