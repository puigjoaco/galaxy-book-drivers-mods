#!/usr/bin/python3
# SPDX-License-Identifier: GPL-2.0-only
"""Merge the Galaxy Book binding without changing unrelated keyd settings."""
import pathlib
import re
import sys

BINDING = 'f24 = command(/usr/local/bin/galaxybook-touchpad-toggle)'
SECTION = 'control+meta'


def merge(text):
    if not text.strip():
        return '[ids]\n0001:0001\n\n[main]\n\n[control+meta]\n' + BINDING + '\n'
    lines = text.splitlines(keepends=True)
    section = None
    ids = []
    sections = []
    bindings = []
    for i, line in enumerate(lines):
        stripped = line.split('#', 1)[0].strip()
        match = re.fullmatch(r'\[([^]]+)\]', stripped)
        if match:
            section = match[1]
            if section == SECTION:
                sections.append(i)
        elif section == 'ids' and stripped:
            ids.append(stripped)
        elif section == SECTION and re.match(r'f24\s*=', stripped, re.I):
            bindings.append(stripped)
    if not any(x in ('*', '0001:0001') for x in ids) or '-0001:0001' in ids:
        raise ValueError('default.conf does not match the internal 0001:0001 keyboard; merge manually')
    if len(sections) > 1 or len(bindings) > 1:
        raise ValueError('Ambiguous duplicate keyd section/binding; resolve manually')
    if bindings:
        if re.sub(r'\s+', '', bindings[0]) != re.sub(r'\s+', '', BINDING):
            raise ValueError('Existing control+meta f24 binding conflicts; no file changed')
        return text
    if sections:
        if not lines[sections[0]].endswith('\n'):
            lines[sections[0]] += '\n'
        lines.insert(sections[0] + 1, BINDING + '\n')
        return ''.join(lines)
    return text.rstrip('\n') + '\n\n[control+meta]\n' + BINDING + '\n'


def main():
    source = pathlib.Path(sys.argv[1])
    destination = sys.argv[2]
    try:
        text = source.read_text() if source.exists() else ''
        merged = merge(text)
        if destination == '--check':
            print('Keyd binding unchanged' if merged == text else 'Would add keyd F24 binding; unrelated settings preserved')
        else:
            pathlib.Path(destination).write_text(merged)
    except ValueError as error:
        raise SystemExit(str(error)) from error


if __name__ == '__main__':
    main()
