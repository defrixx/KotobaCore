#!/usr/bin/env python3
"""Screen all regular files and symlinks in an app for local path exposure.

This limited check does not prove privacy, inspect remote artifacts, decode
compressed content or validate signatures. It prints counts, never matched
paths or file contents. Review any findings and all distributed artifacts.
"""
import argparse
import json
import os
import re
import stat
from collections import Counter
from pathlib import Path

PATTERNS = {
    'home_directory_path': re.compile(rb'/Users/[^/\x00\s]{1,}/', re.I),
    'temporary_directory_path': re.compile(rb'/(?:private/)?tmp/[^\x00\s]+', re.I),
    'macos_temporary_path': re.compile(rb'/(?:private/)?var/folders/[^\x00\s]+', re.I),
}


def audit(app):
    app = app.resolve(strict=True)
    if not app.is_dir() or app.suffix != '.app':
        raise ValueError('expected an existing app bundle directory')
    counts = Counter(regular_files=0, symlinks=0)
    def raise_walk_error(error):
        raise error

    for root, dirs, files in os.walk(app, followlinks=False, onerror=raise_walk_error):
        for name in dirs + files:
            path = Path(root) / name
            info = path.lstat()
            if stat.S_ISLNK(info.st_mode):
                counts['symlinks'] += 1
                try:
                    if os.path.isabs(os.readlink(path)):
                        raise ValueError('absolute symlink')
                    path.resolve(strict=True).relative_to(app)
                except (ValueError, FileNotFoundError, RuntimeError):
                    counts['unsafe_symlink'] += 1
                continue
            if stat.S_ISDIR(info.st_mode):
                continue
            if not stat.S_ISREG(info.st_mode):
                counts['non_regular_entry'] += 1
                continue
            counts['regular_files'] += 1
            data = path.read_bytes()
            for label, pattern in PATTERNS.items():
                if pattern.search(data):
                    counts[label] += 1
    if counts['regular_files'] == 0:
        raise ValueError('app bundle contains no regular files')
    return {'counts': dict(sorted(counts.items())),
            'limitations': ['no_complete_privacy_or_secret_clearance', 'compressed_content_not_decoded',
                            'no_signature_or_remote_artifact_check']}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('app', type=Path)
    args = parser.parse_args()
    result = audit(args.app)
    print(json.dumps(result, indent=2))
    return int(any(result['counts'].get(key, 0) for key in (*PATTERNS, 'unsafe_symlink', 'non_regular_entry')))


if __name__ == '__main__':
    raise SystemExit(main())
