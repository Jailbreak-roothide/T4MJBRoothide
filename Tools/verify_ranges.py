#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Bản port Python của đúng thuật toán trong Shared/Shared.swift + CallDirectoryHandler.swift.
Dùng để kiểm tra phần tính dải số / cắt slice mà không cần Mac + Xcode.

    python3 Tools/verify_ranges.py

Nếu file này pass thì thuật toán chia tải đúng: không trùng, không thiếu số,
mỗi extension không vượt perExt.
"""
import sys

COUNTRY = "84"


# ---------- port của Rules.normalize ----------
def normalize(raw, country=COUNTRY):
    d = "".join(ch for ch in raw if ch.isdigit())
    has_plus = raw.strip().startswith("+")
    if d.startswith("00"):
        d = d[2:]
    if has_plus:
        if d.startswith("0"):
            d = d[1:]
    elif d.startswith("0"):
        d = country + d[1:]
    return d


# ---------- port của Rules.range ----------
def ran(digits, total):
    if not digits or len(digits) >= total:
        return None
    if not (9 <= total <= 15) or len(digits) > 15:
        return None
    base = int(digits)
    p = 10 ** (total - len(digits))
    lo = base * p
    hi = lo + p - 1
    if hi <= lo or hi > 9_999_999_999_999_999:
        return None
    return (lo, hi)


# ---------- port của Rules.intervals ----------
def intervals(numbers, prefixes):
    lst = []
    for n in numbers:
        if n.isdigit():
            lst.append((int(n), int(n)))
    for d, total in prefixes:
        r = ran(d, total)
        if r:
            lst.append(r)
    lst.sort()
    merged = []
    for lo, hi in lst:
        if merged and lo <= merged[-1][1] + 1:
            merged[-1] = (merged[-1][0], max(merged[-1][1], hi))
        else:
            merged.append((lo, hi))
    return merged


def total_count(numbers, prefixes):
    return sum(hi - lo + 1 for lo, hi in intervals(numbers, prefixes))


# ---------- port của Rules.slice ----------
def slice_ranges(numbers, prefixes, start, count):
    out = []
    skipped = 0
    left = count
    if start < 0 or left <= 0:
        return out
    for lo, hi in intervals(numbers, prefixes):
        if left <= 0:
            break
        ln = hi - lo + 1
        if skipped + ln <= start:
            skipped += ln
            continue
        off = max(0, start - skipped)
        take = min(ln - off, left)
        if take > 0:
            out.append((lo + off, lo + off + take - 1))
        left -= take
        skipped += ln
    return out


# ---------- bộ test ----------
fails = []


def eq(name, got, want):
    if got != want:
        fails.append(f"{name}: got {got!r}, want {want!r}")


def check(name, cond, detail=""):
    if not cond:
        fails.append(f"{name} {detail}")


# 1. normalize
eq("normalize(0961234567)", normalize("0961234567"), "84961234567")
eq("normalize(+84961234567)", normalize("+84961234567"), "84961234567")
eq("normalize(096 123 4567)", normalize("096 123 4567"), "84961234567")
eq("normalize(0084961234567)", normalize("0084961234567"), "84961234567")
eq("normalize(02439999999)", normalize("02439999999"), "842439999999")   # máy bàn HN, 12 số
eq("normalize(1900)", normalize("1900"), "1900")

# 2. range: VN di động 11 số
r = ran("8496", 11)
eq("range(8496,11)", r, (84960000000, 84969999999))
eq("range count", r[1] - r[0] + 1, 10_000_000)
check("range 11 chữ số", len(str(r[1])) == 11, r)

# 3. range: máy bàn HN 024 = 12 số
r2 = ran("8424", 12)
eq("range(8424,12)", r2, (842400000000, 842499999999))
eq("range 024 count", r2[1] - r2[0] + 1, 100_000_000)

# 4. range không hợp lệ
eq("range rỗng", ran("", 11), None)
eq("range dài bằng total", ran("84961234567", 11), None)
eq("range dài hơn total", ran("849612345678", 11), None)
eq("range 9 số (chặn 100 số)", ran("849612345", 11), (84961234500, 84961234599))
eq("range total 14 (>15 ký tự?)", ran("9999999999999999", 15), None)

# 5. gộp trùng / chồng
iv = intervals(["84961234567", "84961234567"], [("8496", 11)])
eq("gộp số trùng + đầu số", iv, [(84960000000, 84969999999)])

iv = intervals([], [("8424", 12), ("8428", 12)])
eq("2 đầu số rời", iv, [(842400000000, 842499999999), (842800000000, 842899999999)])

iv = intervals([], [("8496", 11), ("849612", 11)])
eq("chồng nhau", iv, [(84960000000, 84969999999)])

# 6. slice phủ đủ, không trùng, không vượt perExt
def check_tiling(label, prefixes, per_ext, ext_count):
    total = total_count([], prefixes)
    covered = []
    for i in range(ext_count):
        part = slice_ranges([], prefixes, i * per_ext, per_ext)
        n = sum(h - l + 1 for l, h in part)
        check(f"{label} ext{i+1} <= perExt", n <= per_ext, f"{n} > {per_ext}")
        covered.extend(part)
    cov = sum(h - l + 1 for l, h in covered)
    eq(f"{label} tổng phủ", cov, min(total, per_ext * ext_count))
    # không trùng: kiểm tra bằng tập hợp khoảng sau khi gộp
    merged = []
    for lo, hi in sorted(covered):
        if merged and lo <= merged[-1][1]:
            merged[-1] = (merged[-1][0], max(merged[-1][1], hi))
        else:
            merged.append((lo, hi))
    if per_ext * ext_count >= total:
        eq(f"{label} gộp lại = toàn bộ", merged, intervals([], prefixes))
    # phần đầu mỗi slice phải bắt đầu đúng vị trí start
    for i in range(ext_count):
        part = slice_ranges([], prefixes, i * per_ext, per_ext)
        if i * per_ext < total:
            check(f"{label} ext{i+1} có dữ liệu", len(part) > 0)


check_tiling("đầu số 1900", [("1900", 11)], 1_500_000, 5)
check_tiling("2 đầu số", [("8490", 11), ("8491", 11)], 1_500_000, 5)
check_tiling("dải nhỏ", [("849612", 11)], 1000, 5)
check_tiling("máy bàn 024", [("8424", 12)], 1_500_000, 5)

# 7. slice ngoài phạm vi trả rỗng (không crash)
eq("slice ngoài range", slice_ranges([], [("849612", 11)], 999_999_999, 1000), [])

# 8. tổng hợp: 1 đầu số di động 6 số (10 triệu số) cần bao nhiêu extension
need = ran("849612", 11)
cnt = need[1] - need[0] + 1
print(f"[info] 1 đầu số 84 96 12xx = {cnt:,} số "
      f"→ cần {-(-cnt // 1_500_000)} extension với CBPerExt=1.500.000")
print(f"[info] đầu số 024 (máy bàn HN) = 100.000.000 số "
      f"→ cần {-(-100_000_000 // 1_500_000)} extension (không khả thi)")

if fails:
    print("\nFAIL:")
    for f in fails:
        print("  -", f)
    sys.exit(1)

print("\nOK — toàn bộ test logic chia dải PASS")
