#!/usr/bin/env python3
"""Check every indexed file, using indexed ignore rules; never print secret values.

Both --staged (default) and --tracked audit the complete current index. Unstaged
edits are deliberately excluded because they are not part of the next commit.
This detects common leaks; it cannot establish that arbitrary content is public.
"""

import argparse
import os
from pathlib import Path, PurePosixPath
import re
import subprocess
import sys
import tempfile


def git(*args, input=None, cwd=None, allowed=(0,)):
    result = subprocess.run(["git", *args], input=input, cwd=cwd,
                            capture_output=True)
    if result.returncode not in allowed:
        # Git diagnostics can include content or credential-bearing paths.
        raise RuntimeError("Git could not complete the privacy audit.")
    return result


def placeholder(value):
    original = value.strip()
    value = original.lower()
    return (any(marker in value for marker in ("${", "$(", "{{", "<", ">"))
            or value.startswith("$")
            or (value.startswith("__") and value.endswith("__"))
            # Script Property/environment key names are symbolic configuration.
            or re.fullmatch(r"[A-Z][A-Z0-9]*_(?:[A-Z0-9]+_)*"
                            r"(?:PASSWORD|PASSWD|SECRET|TOKEN|API_KEY|SECRET_KEY)", original) is not None
            or re.fullmatch(r"(?:your|example|sample|placeholder|configure|replace|redacted)"
                            r"(?:[_-][a-z0-9]+)*", value) is not None
            or value in {"password", "passwd", "secret", "token", "api_key",
                         "api-key", "client_secret", "changeme", "username"})


PATTERNS = (
    ("database dump", re.compile(r"^-- PostgreSQL database dump\b"), None),
    ("private key", re.compile(r"-----BEGIN (?:[A-Z0-9]+ )*PRIVATE KEY-----"), None),
    ("provider token", re.compile(
        r"\b(?:AKIA[0-9A-Z]{16}|gh[pousr]_[A-Za-z0-9]{20,}|"
        r"github_pat_[A-Za-z0-9_]{20,}|AIza[0-9A-Za-z_-]{30,}|"
        r"xox[baprs]-[A-Za-z0-9-]{15,}|sk-(?:proj-|svcacct-)?[A-Za-z0-9_-]{32,})\b"), None),
    ("credential in URL", re.compile(
        r"\b[a-z][a-z0-9+.-]*://[^\s/:@]+:([^\s/@]+)@", re.I), 1),
    ("literal authorization credential", re.compile(
        r"\bauthorization[\s\"':=]+(?:basic|bearer)\s+([A-Za-z0-9_./+=$-]{12,})",
        re.I), 1),
    ("literal secret/password assignment", re.compile(
        r"(?<![\w-])[\"']?(?:password|passwd|pwd|h_pass|token|secret|"
        r"[A-Za-z_][A-Za-z0-9_]*(?:password|passwd|secret|token)|"
        r"(?:api|secret)[_-]?key)[\"']?\s*[:=]\s*"
        r"([\"'])([^\"'\r\n]+)\1", re.I), 2),
    ("literal SQL role password", re.compile(
        r"\b(?:CREATE|ALTER)\s+(?:ROLE|USER)\b[^\r\n;]*?"
        r"\bPASSWORD\s+'([^']+)'", re.I), 1),
)


def content_findings(data):
    text = data.decode("utf-8", errors="replace")
    for number, line in enumerate(text.splitlines(), 1):
        for category, pattern, group in PATTERNS:
            for match in pattern.finditer(line):
                # psql :'name' substitutes a variable populated with \\getenv;
                # the quoted variable name is not a literal role password.
                if (category == "literal secret/password assignment"
                        and re.search(r"\b(?:CREATE|ALTER)\s+(?:ROLE|USER)\b",
                                      line[:match.start()], re.I)
                        and re.fullmatch(r"PASSWORD\s+:'[A-Za-z_][A-Za-z0-9_]*'",
                                         match.group(), re.I)):
                    continue
                if group is None or not placeholder(match.group(group)):
                    yield number, category
                    break


def indexed_files(root):
    entries = []
    for record in git("ls-files", "--stage", "-z", cwd=root).stdout.split(b"\0"):
        if not record:
            continue
        metadata, raw_path = record.split(b"\t", 1)
        mode, oid, stage = metadata.split()
        path = os.fsdecode(raw_path)
        if stage != b"0":
            raise RuntimeError("Resolve the Git index conflicts before auditing.")
        if PurePosixPath(path).is_absolute() or ".." in PurePosixPath(path).parts:
            raise RuntimeError("Unexpected unsafe path in the Git index.")
        entries.append((mode, oid, path))
    if not entries:
        return []
    payload = b"".join(oid + b"\n" for _, oid, _ in entries)
    output = git("cat-file", "--batch", input=payload, cwd=root).stdout
    offset = 0
    files = []
    for mode, _, path in entries:
        end = output.find(b"\n", offset)
        header = output[offset:end].split()
        if len(header) != 3 or header[1] != b"blob":
            raise RuntimeError("An indexed object is missing or is not a regular file.")
        size = int(header[2])
        data = output[end + 1:end + 1 + size]
        if len(data) != size:
            raise RuntimeError("An indexed file could not be read completely.")
        offset = end + size + 2
        files.append((mode, path, data))
    return files


def ignored_paths(root, files):
    if not files:
        return set()
    git_dir = os.fsdecode(git("rev-parse", "--absolute-git-dir", cwd=root).stdout).strip()
    with tempfile.TemporaryDirectory(prefix="alfred-index-policy-") as temporary:
        for mode, path, data in files:
            if mode in (b"100644", b"100755") and PurePosixPath(path).name == ".gitignore":
                target = Path(temporary, path)
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_bytes(data)
        paths = b"".join(os.fsencode(path) + b"\0" for _, path, _ in files)
        result = git("--git-dir", git_dir, "--work-tree", temporary,
                     "check-ignore", "--no-index", "-z", "--stdin",
                     input=paths, cwd=temporary, allowed=(0, 1))
        return {os.fsdecode(path) for path in result.stdout.split(b"\0") if path}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--staged", action="store_true", help="audit the complete index (default)")
    parser.add_argument("--tracked", action="store_true", help="alias for the complete index audit")
    parser.parse_args()
    root = os.fsdecode(git("rev-parse", "--show-toplevel").stdout).strip()
    files = indexed_files(root)
    ignored = ignored_paths(root, files)
    findings = []
    for mode, path, data in files:
        if mode not in (b"100644", b"100755"):
            findings.append((path, 0, "symlink or unsupported Git object"))
        if path in ignored:
            findings.append((path, 0, "private/generated path excluded by ignore policy"))
        for line, category in content_findings(data):
            findings.append((path, line, category))
    if findings:
        print("Commit blocked by privacy guard (matched values are hidden):", file=sys.stderr)
        for path, line, category in findings:
            location = f"{path!r}" + (f":{line}" if line else "")
            print(f"  {location}: {category}", file=sys.stderr)
        print("Remove private files from the index or replace literals with managed configuration.",
              file=sys.stderr)
        return 1
    print(f"Privacy guard passed: {len(files)} indexed files checked.")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, ValueError, RuntimeError) as error:
        print(f"Privacy audit failed: {error}", file=sys.stderr)
        sys.exit(2)
