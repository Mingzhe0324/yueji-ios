"""Posts the user walkthrough (WALK| lines of build-test.log) as GitHub notices, readable without signing in.

GitHub keeps about 4 KB of an annotation and ten notices a step, so the walk is cut into small parts and the
workflow calls this once per batch: report_walkthrough.py <batch>, counting from 0. Batch 0 also posts the summary.
"""
import sys
from pathlib import Path

PART_BYTES = 3600
LINE_CHARS = 1100
PARTS_PER_BATCH = 9


def escape(value):
    return value.replace('%', '%25').replace('\r', '%0D').replace('\n', '%0A')


def parts(lines):
    result, part, size = [], [], 0
    for line in lines:
        line = line[:LINE_CHARS]
        length = len(line.encode('utf-8')) + 1
        if part and size + length > PART_BYTES:
            result.append(part)
            part, size = [], 0
        part.append(line)
        size += length
    if part:
        result.append(part)
    return result


def main():
    batch = int(sys.argv[1]) if len(sys.argv) > 1 else 0
    log = Path(sys.argv[2] if len(sys.argv) > 2 else 'build-test.log')
    if not log.exists():
        return
    lines = [line.strip()[5:] for line in log.read_text(encoding='utf-8', errors='replace').splitlines()
             if line.strip().startswith('WALK|')]
    summary = [line for line in lines if line.startswith('summary|')]
    if batch == 0 and summary:
        print('::notice title=User walkthrough summary::' + escape(summary[-1]))
    chunks = parts([line for line in lines if not line.startswith('summary|')])
    first = batch * PARTS_PER_BATCH
    for index, part in enumerate(chunks[first:first + PARTS_PER_BATCH], first + 1):
        print(f'::notice title=User walkthrough {index} of {len(chunks)}::' + escape('\n'.join(part)))


if __name__ == '__main__':
    sys.stdout.reconfigure(encoding='utf-8')
    main()
