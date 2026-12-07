"""Offline source guard for known authenticated-network diagnostics sinks."""
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1] / "lib"
SINKS = {
    "http/init.dart": [r"\bLogInterceptor\s*\("],
    "utils/accounts/account_manager/account_mgr.dart": [
        r"ApiInterceptor: \$url", r"showToast\(res \+ url\)", r"\$\{error\.error\}"],
    "pages/login/controller.dart": [r"返回内容：\$\{res", r"\$\{preCaptureRes\['data'\]\}"],
    "pages/login/geetest/geetest_webview_dialog.dart": [r"debugPrint\(['\"]geetest [^\n]*\$"],
    "utils/url_utils.dart": [r"debugPrint\('redirectUrl:"],
    "utils/video_utils.dart": [r"debugPrint\('unknown cdn type: \$url"],
    "plugin/pl_player/controller.dart": [
        r"debugPrint\(log\.toString\(\)\)", r"reportError\(event\)", r"\$\{log\.text\}"],
    "pages/live_room/controller_mixin/trace.dart": [r"logger\.i\('liveTrace"],
    "main.dart": [r"const ConsoleHandler\(\)"],
    "utils/json_file_handler.dart": [r"report\.toJson\("],
}

bad = [(name, i) for name, patterns in SINKS.items()
       for i, pattern in enumerate(patterns)
       if re.search(pattern, (ROOT / name).read_text(encoding="utf-8"))]
if bad:
    raise SystemExit("Raw diagnostic sinks: " + ", ".join(f"{p}#{i+1}" for p,i in bad))
print("PASS: no known raw account, challenge, playback or crash diagnostic sinks")
