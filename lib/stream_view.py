#!/usr/bin/env python3
"""Render Antigravity `agy --output-format stream-json` NDJSON lines in real time."""

import argparse
from datetime import datetime
import json
import os
import sys


def _now() -> str:
    return datetime.now().strftime("%H:%M:%S")


def _extract_preview(params: object) -> str:
    if not isinstance(params, dict) or not params:
        return ""
    for key in ("CommandLine", "Path", "TargetFile", "Query", "Pattern", "DirectoryPath", "Url"):
        val = params.get(key)
        if val is not None:
            s = str(val).replace("\n", " ").strip()
            return s[:97] + "..." if len(s) > 100 else s
    first_val = next(iter(params.values()))
    s = str(first_val).replace("\n", " ").strip()
    return s[:97] + "..." if len(s) > 100 else s


def main() -> int:
    parser = argparse.ArgumentParser(description="Live stream viewer for agy stream-json output.")
    parser.add_argument("--role", default="worker", help="Role label prefix")
    parser.add_argument("--log", default="", help="Optional raw NDJSON log file path")
    args = parser.parse_args()

    log_fp = None
    if args.log:
        log_dir = os.path.dirname(os.path.abspath(args.log))
        if log_dir:
            os.makedirs(log_dir, exist_ok=True)
        log_fp = open(args.log, "w", encoding="utf-8")

    saw_result = False
    saw_success = True
    in_text_stream = False

    try:
        for raw_line in sys.stdin:
            if log_fp is not None:
                log_fp.write(raw_line)
                log_fp.flush()

            line = raw_line.strip()
            if not line:
                continue

            try:
                obj = json.loads(line)
            except ValueError:
                if in_text_stream:
                    sys.stdout.write("\n")
                    in_text_stream = False
                sys.stdout.write(raw_line)
                sys.stdout.flush()
                continue

            if not isinstance(obj, dict):
                continue

            event = obj.get("event")
            if event == "init":
                init_info = obj.get("init") or {}
                model = init_info.get("model", "unknown")
                cwd = init_info.get("cwd", "")
                if in_text_stream:
                    sys.stdout.write("\n")
                    in_text_stream = False
                print(f"[{_now()}] [{args.role}] start model={model} cwd={cwd}", flush=True)

            elif event == "step_update":
                upd = obj.get("step_update") or {}
                step_type = upd.get("step_type")
                state = upd.get("state")

                if step_type == "tool":
                    tool_name = upd.get("tool_name", "tool")
                    tool_info = upd.get("tool_info") or {}
                    if state == "ACTIVE":
                        preview = _extract_preview(tool_info.get("parameters"))
                        if in_text_stream:
                            sys.stdout.write("\n")
                            in_text_stream = False
                        suffix = f": {preview}" if preview else ""
                        print(f"\n[{_now()}] [{args.role}] > {tool_name}{suffix}", flush=True)
                    elif state == "DONE":
                        dur = upd.get("duration_seconds")
                        dur_str = f" ({float(dur):.1f}s)" if dur is not None else ""
                        print(f"[{_now()}] [{args.role}] ok {tool_name}{dur_str}", flush=True)

                elif step_type == "agent_response":
                    delta = upd.get("text_delta")
                    if delta:
                        sys.stdout.write(delta)
                        sys.stdout.flush()
                        in_text_stream = not delta.endswith("\n")

            elif event == "result":
                res = obj.get("result") or {}
                status = res.get("status", "UNKNOWN")
                turns = res.get("num_turns", "?")
                dur = res.get("duration_seconds")
                dur_str = f"{float(dur):.1f}s" if dur is not None else "?"
                usage = res.get("usage") or {}
                tokens = usage.get("total_tokens", "?")
                saw_result = True
                saw_success = (status == "SUCCESS")
                if in_text_stream:
                    sys.stdout.write("\n")
                    in_text_stream = False
                print(
                    f"\n[{_now()}] [{args.role}] RESULT status={status} turns={turns} duration={dur_str} tokens={tokens}",
                    flush=True,
                )
    finally:
        if log_fp is not None:
            log_fp.close()

    if saw_result and not saw_success:
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
