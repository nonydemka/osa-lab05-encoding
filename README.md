# Lab 5 -- Encoding forensics

Pair: <Surname> / <Partner>  Driver first half: <Surname>
Date: 14.12.2026 · Tools: Git Bash on the host laptop (`file`, `xxd`, `iconv`), Excel
(ru-RU locale), LibreOffice Calc 26.8, `cat` in the Ubuntu guest `osarch-ubuntu`

## What I received

`staff-broken.csv` from the Lab 5 assignment in Canvas, 852 bytes, sha256
`fecc66e3…e41f`, copied untouched to [evidence/staff-broken.csv](evidence/staff-broken.csv)
and marked read-only. Opened everywhere, saved nowhere
([evidence/what-i-received.png](evidence/what-i-received.png)):

- **Excel, double-click:** columns split correctly, Russian names correct, but every
  Kazakh letter wrong -- `Јбдірахманова`, `Ќасымов`, `Нўрлан`, `Ґскемен`. Excel read
  the bytes as Windows-1251, the ANSI code page of a ru-RU Windows.
- **LibreOffice Calc:** the import dialog's default *Character set* was "- Automatic -",
  and it guessed **Cyrillic (Windows-1251)** -- the same wrong letters as Excel. The
  separator was detected as `;`.
- **`cat` in the Ubuntu guest:** nothing readable but the digits and `;` -- the terminal
  expects UTF-8, and single bytes C0-FF are not valid UTF-8, so each letter became `�` or an empty box.

Three programs, three different kinds of broken: Excel and LibreOffice were *almost*
right, which is the trap.

## Diagnosis (made before the fix)

All of it is in [evidence/file-before.txt](evidence/file-before.txt),
[evidence/hexdump-before.txt](evidence/hexdump-before.txt) and
[evidence/diagnosis.txt](evidence/diagnosis.txt).

- **`file` said:** `Non-ISO extended-ASCII text, with CRLF line terminators` -- one byte
  per letter, a legacy code page; `file` cannot say which one.
- **First 16 bytes:** `49 44 3B D4 E0 EC E8 EB E8 FF 3B C8 EC FF 3B CE` = `ID;Фамилия;Имя;О`
  in Windows-1251 order (Ф = D4, а = E0, я = FF). No `EF BB BF`, no `FF FE`.
- **Encoding: KZ-1048** (Kazakh Windows code page, `RK1048` in iconv) -- because every
  Cyrillic letter is **one byte**, the Russian letters sit exactly where Windows-1251
  puts them, and the Kazakh letters are single bytes in the 80-BF range that
  Windows-1251 uses for *other* letters: row 101 starts `A3 E1 E4 B3 F0…` -- `A3` is
  **Ә** in KZ-1048 (Ј in 1251) and `B3` is **і**; row 103 has `8D` = **Қ** (Ќ in 1251)
  and `A2` = **ұ** (ў in 1251). Decoding the same file both ways
  (`iconv -f WINDOWS-1251` and `iconv -f RK1048`) shows it: only RK1048 gets
  *every* name right -- Russian and Kazakh.
- **Line ending: CRLF** -- every line ends `0D 0A` (16 lines, 16 `0D 0A` pairs, no lone CR).
- **BOM: no** -- the file starts with `49 44` ("ID"), which is data, not a mark.
- **Separator:** `;` (what a ru-RU Excel writes and expects).

## Fix

One command, with the script that is in the repo ([scripts/fix.sh](scripts/fix.sh)):

```bash
bash scripts/fix.sh convert RK1048 evidence/staff-broken.csv evidence/staff-fixed.csv --bom
```

Inside it is `iconv -f RK1048 -t UTF-8`, then CRLF -> LF, then the three BOM bytes in
front. iconv was not run with `-c`: a wrong encoding name must fail loudly, not drop
letters. PowerShell's `fix.ps1` cannot do this file -- .NET has no KZ-1048 at all,
which is why the fix runs in Git Bash.

My two decisions:

- **BOM: yes.** The brief says the file must open correctly everywhere, *including
  Excel by double-click*. Without a BOM a ru-RU Excel reads a CSV as Windows-1251 --
  exactly the broken view above. With `EF BB BF` it switches to UTF-8. The cost: tools
  that do not expect a BOM see it as part of the first field (see below).
- **Line ending: LF.** Excel and LibreOffice open LF files without any difference, and
  LF is what the Linux tools and scripts expect (a CR left at line ends turns into
  `$'\r'` errors and `^M` in `cat -A`).

## Verification

[evidence/file-after.txt](evidence/file-after.txt): `file` now says
`Unicode text, UTF-8 (with BOM) text`; no CR bytes left; the Kazakh **Ә** of row 101,
one byte `A3` before, is now the UTF-8 pair `D3 98`, and Cyrillic letters are
`D0 xx` / `D1 xx` pairs. The original's sha256 is unchanged.

[evidence/opens-correctly.png](evidence/opens-correctly.png) -- the fixed file in all
three, every name correct (Әбдірахманова, Қасымов, Нұрлан, Өмірзақова, Үміт,
Шәріпова, Өскемен, Қарағанды):

1. **Excel**, opened as by double-click: UTF-8 recognised from the BOM, each field in
   its own column (the `;` separator matches the ru-RU list separator).
2. **LibreOffice Calc**: the import dialog picked **Unicode (UTF-8)** by itself this
   time, separator `;`.
3. **`cat staff-fixed.csv`** in the Ubuntu guest.

## What did not work the first time

- **Windows-1251 looked like the answer.** Decoding as Windows-1251 -- what Excel,
  LibreOffice and the first guess all do -- gave every Russian name right, so it is
  easy to stop there. Only the Kazakh names (`Јбдірахманова`, `Ќасымов`) showed it was
  the Kazakh code page KZ-1048, whose Russian half is identical to 1251.
- **The BOM is visible in the terminal.** In the Windows console the first line of
  `cat staff-fixed.csv` reads `I D;Фамилия…`: the console draws the invisible
  `EF BB BF` as an extra cell. That is the BOM cost from step 4 -- a script that does
  `cut -d';' -f1` would get "﻿ID", not "ID". Kept anyway, because the file's
  readers open it in Excel.
- **LibreOffice's first start hung** on "Ожидание подключения принтера..." (waiting for
  a printer) for a few minutes before the import dialog appeared -- the laptop has
  no printer; it went on by itself.
- **Earlier, testing the script on a synthetic file,** the line-ending counter
  reported 3 CRLF lines in a file with **no CR bytes at all**: Git Bash's `grep`
  matched `\r$` in text mode. The script counts `0d 0a` byte pairs from `od` instead,
  which reads bytes, not lines.

## Evidence

- [x] [evidence/staff-broken.csv](evidence/staff-broken.csv) -- original, untouched (sha256 in `diagnosis.txt` and `file-after.txt`)
- [x] [evidence/staff-fixed.csv](evidence/staff-fixed.csv)
- [x] [evidence/file-before.txt](evidence/file-before.txt) / [file-after.txt](evidence/file-after.txt) -- each command above its output
- [x] [evidence/hexdump-before.txt](evidence/hexdump-before.txt), [evidence/diagnosis.txt](evidence/diagnosis.txt) -- bytes, BOM, line endings, the 1251-vs-RK1048 test
- [x] [evidence/what-i-received.png](evidence/what-i-received.png) -- the original in Excel, LibreOffice, `cat`
- [x] [evidence/opens-correctly.png](evidence/opens-correctly.png) -- the fixed file in Excel, LibreOffice, `cat`
- [x] [scripts/fix.sh](scripts/fix.sh) (used), [scripts/fix.ps1](scripts/fix.ps1) (for UTF-16 / 1251 sources; .NET has no KZ-1048)
