"""Offline guard for the first-party API transport and embedded browser policy.

No TLS interception, network connection, account or device is involved.
Run with: python tool/check_network_trust.py
"""
import re
from pathlib import Path


def main() -> None:
    lib = Path(__file__).resolve().parents[1] / "lib"
    errors = []
    # These factories are the actual API/gRPC routing points, including
    # HTTP/1 fallback and the configurable HTTP/2 CONNECT proxy.
    for file in ("main.dart", "http/init.dart"):
        source = (lib / file).read_text(encoding="utf-8")
        if re.search(r"(?:badCertificateCallback|onBadCertificate)\s*=", source):
            errors.append(f"{file}: must leave server certificate decisions to the TLS stack")
    for file in ("utils/storage_pref.dart", "pages/setting/models/extra_settings.dart"):
        if "badCertificateCallback" in (lib / file).read_text(encoding="utf-8"):
            errors.append(f"{file}: obsolete trust-bypass preference is exposed")
    for file in ("pages/webview/view.dart", "pages/login/geetest/geetest_webview_dialog.dart"):
        source = (lib / file).read_text(encoding="utf-8")
        if not re.search(r"mixedContentMode:\s*(?:MixedContentMode)?\.MIXED_CONTENT_NEVER_ALLOW", source):
            errors.append(f"{file}: HTTPS pages must not load cleartext subresources")
        if re.search(r"ServerTrustAuthResponseAction\s*\.\s*PROCEED", source, re.I):
            errors.append(f"{file}: server trust failure must not be ignored")
    if errors:
        raise SystemExit("\n".join(errors))
    print("PASS: API trust defaults, retired legacy bypass, HTTPS WebView mixed-content policy")


if __name__ == "__main__":
    main()
