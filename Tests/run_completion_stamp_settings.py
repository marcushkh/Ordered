"""Run the production completion-preference migration without launching the app."""
from pathlib import Path
import subprocess
import tempfile
root = Path(__file__).resolve().parents[1]
source = (root / "Ordered/View/Common/EventCompletionIcon.swift").read_text()
start = source.index("enum CompletionAnimationStyle")
end = source.index("/// Hold layout", start)
with tempfile.TemporaryDirectory(prefix="ordered-stamp-settings-") as temporary:
    folder = Path(temporary)
    enum = folder / "CompletionAnimationStyle.swift"
    color_start = source.index("enum CompletionStampColor")
    color_end = source.index("    static func apply", color_start)
    enum.write_text("import Foundation\n" + source[start:end] + source[color_start:color_end] + "}\n")
    binary = folder / "tests"
    subprocess.run(["xcrun", "swiftc", str(enum), str(root / "Tests/CompletionStampSettingsTests.swift"), "-o", str(binary)], check=True)
    subprocess.run([str(binary)], check=True)
