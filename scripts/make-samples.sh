#!/bin/bash
# Creates sample files used for hand testing: several encodings of the same
# Swedish text, line-ending variants, JSON and a tiny binary file.

set -euo pipefail

cd "$(dirname "$0")/.."
rm -rf samples
mkdir -p samples

swedish='Hej, jag heter Åke och kommer från Småland. Kan du träffa mig på tåget imorgon? Mvh, Björn'

# The same text in the common encodings, produced with iconv exactly as the
# earlier scripts did.
printf '%s' "$swedish" | iconv -t UTF-8        > samples/utf-8.txt
printf '%s' "$swedish" | iconv -t WINDOWS-1252 > samples/windows-1252.txt
printf '%s' "$swedish" | iconv -t MACINTOSH    > samples/mac-roman.txt
printf '%s' "$swedish" | iconv -t UTF-16LE     > samples/utf-16-le.txt
printf '%s' "$swedish" | iconv -t UTF-16BE     > samples/utf-16-be.txt
# UTF-8 with a byte order mark.
{ printf '\xEF\xBB\xBF'; printf '%s' "$swedish" | iconv -t UTF-8; } > samples/utf-8-bom.txt
# ASCII only.
printf 'Plain ASCII text.\n' > samples/ascii.txt
# Markdown with Windows line endings in Windows-1252.
printf 'Hej på dig\r\nDet går bra\r\n' | iconv -f UTF-8 -t WINDOWS-1252 > samples/windows-crlf.md
# JSON, UTF-8.
printf '%s' '{"namn": "Björn", "stad": "Småland"}' > samples/data.json
# Tiny PNG fragment: binary, must be skipped.
printf '\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR' > samples/tiny.png
# Empty file.
printf '' > samples/empty.txt

echo "Wrote samples/"
