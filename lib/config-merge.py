#!/usr/bin/python3
# SPDX-License-Identifier: GPL-2.0-only
"""Conflict-aware additions to SDDM PAM and libinput quirks."""
import pathlib
import re
import sys

PAM_LINE = 'auth sufficient pam_fprintd.so max-tries=1 timeout=10'
QUIRK_NAME = 'keyd internal keyboard'
QUIRK_VALUES = {
    'MatchUdevType': 'keyboard',
    'MatchName': 'keyd virtual keyboard',
    'AttrKeyboardIntegration': 'internal',
}
QUIRK = '[' + QUIRK_NAME + ']\n' + ''.join(f'{k}={v}\n' for k, v in QUIRK_VALUES.items())


def merge_pam(text):
    lines = text.splitlines(keepends=True)
    includes = [i for i, line in enumerate(lines) if line.strip() == '@include common-auth']
    if len(includes) != 1:
        raise ValueError('SDDM must have exactly one @include common-auth; merge manually')
    fingerprints = [i for i, line in enumerate(lines)
                    if 'pam_fprintd.so' in line.split('#', 1)[0]]
    if fingerprints:
        if fingerprints == [includes[0] - 1] and lines[fingerprints[0]].strip() == PAM_LINE:
            return text
        raise ValueError('Existing SDDM fingerprint authentication differs; merge manually')
    # A sufficient fingerprint rule returns early, so access checks must precede it.
    late_checks = [line for line in lines[includes[0] + 1:]
                   if re.search(r'\bpam_(nologin|succeed_if|listfile|access|shells|faillock)\.so\b',
                                line.split('#', 1)[0])]
    if late_checks:
        raise ValueError('SDDM has access checks after @include common-auth; merge manually')
    lines.insert(includes[0], PAM_LINE + '\n')
    return ''.join(lines)


def merge_quirks(text):
    section = None
    found = 0
    values = {}
    for line in text.splitlines():
        stripped = line.split('#', 1)[0].strip()
        match = re.fullmatch(r'\[([^]]+)\]', stripped)
        if match:
            section = match[1]
            if section == QUIRK_NAME:
                found += 1
        elif section == QUIRK_NAME and stripped:
            key, separator, value = stripped.partition('=')
            key, value = key.strip(), value.strip()
            if not separator or key in values:
                raise ValueError('Ambiguous keyd libinput quirk; resolve manually')
            values[key] = value
    if found:
        if found == 1 and values == QUIRK_VALUES:
            return text
        raise ValueError('Existing keyd internal keyboard quirk differs; resolve manually')
    return text + ('\n' if text.endswith('\n') else '\n\n' if text else '') + QUIRK


def main():
    kind, source_name, destination = sys.argv[1:]
    source = pathlib.Path(source_name)
    if source.is_symlink():
        raise SystemExit(f'Refusing a symlink at managed file {source}')
    try:
        if kind == 'pam' and not source.is_file():
            raise ValueError('SDDM PAM file missing; install SDDM before opting in')
        text = source.read_bytes().decode('utf-8') if source.exists() else ''
        merged = {'pam': merge_pam, 'quirks': merge_quirks}[kind](text)
        if destination == '--check':
            print(f'{kind}: unchanged' if merged == text else f'Would merge {kind}; unrelated settings preserved')
        else:
            pathlib.Path(destination).write_bytes(merged.encode('utf-8'))
    except ValueError as error:
        raise SystemExit(str(error)) from error


if __name__ == '__main__':
    main()
