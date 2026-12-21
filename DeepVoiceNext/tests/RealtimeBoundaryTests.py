#!/usr/bin/env python3
from pathlib import Path
import re

source = Path("DeepVoiceNext/src/DVNVoiceEngine.cpp").read_text(encoding="utf-8")
marker = 'extern "C" int32_t DVN_ProcessMonoFloat32('
start = source.find(marker)
if start < 0:
    raise SystemExit("DVN_ProcessMonoFloat32 not found")

brace = source.find("{", start)
if brace < 0:
    raise SystemExit("process function opening brace not found")

depth = 0
end = None
for index in range(brace, len(source)):
    if source[index] == "{":
        depth += 1
    elif source[index] == "}":
        depth -= 1
        if depth == 0:
            end = index + 1
            break

if end is None:
    raise SystemExit("process function braces are unbalanced")

body = source[start:end]
forbidden = [
    r"\bnew\b", r"\bdelete\b", r"\bmalloc\s*\(", r"\bcalloc\s*\(",
    r"\brealloc\s*\(", r"\bfree\s*\(", r"std::vector", r"std::mutex",
    r"std::lock_guard", r"std::unique_lock", r"objc_msgSend",
    r"\bNSLog\s*\(", r"\bdispatch_sync\s*\(", r"\bdispatch_async\s*\(",
    r"\bstd::this_thread\b", r"\bfopen\s*\(", r"\bwrite\s*\(",
]
for pattern in forbidden:
    if re.search(pattern, body):
        raise SystemExit(f"real-time boundary violation in adapter: {pattern}")

required = [
    "engine->stretcher.feed(",
    "engine->stretcher.read(",
    "engine->output",
    "DVN_VOICE_ENGINE_MAX_CALLBACK_FRAMES",
    "engine->faultCode.store(1",
]
for token in required:
    if token not in body:
        raise SystemExit(f"required fail-closed/process invariant missing: {token}")

print("PASS: adapter render function contains no explicit allocation, lock, I/O, or Objective-C operation")
