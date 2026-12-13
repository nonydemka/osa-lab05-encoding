#!/usr/bin/env bash
# Lab 5 -- encoding forensics.
#
#   fix.sh diagnose <file>
#       Prints what `file` says, the first 16 bytes in hex, BOM and line endings.
#       Run this BEFORE converting: the diagnosis is the lab.
#
#   fix.sh convert <from-encoding> <input> <output> [--bom]
#       Converts <input> from <from-encoding> to UTF-8 with LF line endings.
#       --bom adds a UTF-8 byte order mark so that Excel detects UTF-8.
#       Example: fix.sh convert CP1251 staff-broken.csv staff-fixed.csv --bom
set -euo pipefail

trap 'echo "fix.sh: failed at line $LINENO" >&2' ERR

usage() {
    cat >&2 <<'EOF'
usage: fix.sh diagnose <file>
       fix.sh convert <from-encoding> <input> <output> [--bom]
       (list encodings with: iconv -l)
EOF
    exit 2
}

die() {
    echo "fix.sh: $*" >&2
    exit 1
}

need_file() {
    [[ -f "$1" ]] || die "no such file: $1"
}

diagnose() {
    local f="$1"
    need_file "$f"

    echo "\$ file $f"
    file "$f"
    echo
    echo "\$ head -c 16 $f | xxd"
    head -c 16 "$f" | xxd
    echo

    local first3 first2
    first3="$(head -c 3 "$f" | xxd -p)"
    first2="$(head -c 2 "$f" | xxd -p)"
    case "$first3" in
        efbbbf) echo "BOM: UTF-8 (EF BB BF)" ;;
        *)
            case "$first2" in
                fffe) echo "BOM: UTF-16 LE (FF FE)" ;;
                feff) echo "BOM: UTF-16 BE (FE FF)" ;;
                *) echo "BOM: none" ;;
            esac
            ;;
    esac

    local crlf lf cr
    # count CR LF byte pairs; od keeps bytes aligned, unlike grep on text
    crlf="$(od -An -tx1 -v "$f" | tr -s ' \n' '  ' | grep -o '0d 0a' | wc -l || true)"
    lf="$(wc -l < "$f")"
    cr="$(tr -cd '\r' < "$f" | wc -c)"
    echo "lines (LF): $lf   lines ending CRLF: $crlf   CR bytes: $cr"
    if [[ "$crlf" -gt 0 && "$crlf" -eq "$lf" ]]; then
        echo "line endings: CRLF (Windows)"
    elif [[ "$crlf" -eq 0 && "$cr" -gt 0 ]]; then
        echo "line endings: CR only (classic Mac)"
    elif [[ "$crlf" -eq 0 ]]; then
        echo "line endings: LF (Unix)"
    else
        echo "line endings: mixed"
    fi
}

convert() {
    local from="$1" in="$2" out="$3" bom="${4:-}"
    need_file "$in"
    [[ "$in" != "$out" ]] || die "input and output must differ"
    local known
    known="$(iconv -l | tr -s ', ' '\n')"
    grep -qix -- "$from" <<< "$known" || \
        die "iconv does not know encoding '$from' (see: iconv -l)"

    local tmp
    tmp="$(mktemp)"
    # iconv fails loudly on bytes that are invalid in the source encoding --
    # that is a wrong diagnosis, not something to suppress with -c.
    iconv -f "$from" -t UTF-8 "$in" > "$tmp"
    # drop a BOM that was carried over, normalise CRLF/CR to LF
    sed -i -e '1s/^\xEF\xBB\xBF//' -e 's/\r$//' "$tmp"
    tr '\r' '\n' < "$tmp" > "$tmp.lf" && mv "$tmp.lf" "$tmp"

    if [[ "$bom" == "--bom" ]]; then
        { printf '\xEF\xBB\xBF'; cat "$tmp"; } > "$out"
    else
        cp "$tmp" "$out"
    fi
    rm -f "$tmp"
    echo "converted $in ($from) -> $out (UTF-8, LF${bom:+, BOM})"
}

[[ $# -ge 1 ]] || usage
case "$1" in
    diagnose)
        [[ $# -eq 2 ]] || usage
        diagnose "$2"
        ;;
    convert)
        [[ $# -eq 4 || $# -eq 5 ]] || usage
        if [[ $# -eq 5 && "$5" != "--bom" ]]; then usage; fi
        convert "$2" "$3" "$4" "${5:-}"
        ;;
    *) usage ;;
esac
