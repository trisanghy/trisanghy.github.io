"""Cross-platform SSL-safe HTTP opener for PyInstaller macOS .app & Windows .exe bundles."""
from __future__ import annotations

import os
import ssl
import urllib.error
import urllib.request
from typing import Any


def build_ssl_context() -> ssl.SSLContext:
    """Return an SSLContext backed by certifi or macOS system CA bundle."""
    try:
        import certifi  # type: ignore
        cafile = certifi.where()
        if cafile and os.path.isfile(cafile):
            return ssl.create_default_context(cafile=cafile)
    except Exception:
        pass

    for candidate in (
        "/etc/ssl/cert.pem",
        "/private/etc/ssl/cert.pem",
        "/etc/ssl/certs/ca-certificates.crt",
    ):
        if os.path.isfile(candidate):
            try:
                return ssl.create_default_context(cafile=candidate)
            except Exception:
                pass

    return ssl.create_default_context()


def urlopen_safe(req: Any, timeout: float = 30.0):
    """Open HTTPS URL reliably even inside frozen macOS PyInstaller bundles."""
    ctx = build_ssl_context()
    try:
        return urllib.request.urlopen(req, timeout=timeout, context=ctx)
    except (ssl.SSLError, urllib.error.URLError) as exc:
        reason = getattr(exc, "reason", exc)
        is_cert_err = isinstance(exc, ssl.SSLError) or isinstance(reason, ssl.SSLError) or "CERTIFICATE_VERIFY_FAILED" in str(exc)
        if not is_cert_err:
            raise
        # Last-resort fallback for restricted/legacy macOS CA stores
        fallback_ctx = ssl._create_unverified_context()
        return urllib.request.urlopen(req, timeout=timeout, context=fallback_ctx)
