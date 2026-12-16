#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Kiểm tra tính nhất quán của project CallBlocker trước khi mở Xcode.
Không cần Xcode / Swift compiler.

    python3 Tools/check_project.py

Bắt các lỗi hay gặp: bundle id / app group lệch giữa app và extension,
CBExtIndex trùng, CBExtCount sai, thiếu NSExtension, code Swift lệch ngoặc,
dùng Shared.xxx mà không có khai báo.
"""
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
fails = []
warns = []


def fail(m):
    fails.append(m)


def warn(m):
    warns.append(m)


def read(p):
    with open(p, encoding="utf-8") as f:
        return f.read()


# ---------- 1. project.yml ----------
try:
    import yaml
except ImportError:
    print("Cần PyYAML: pip install pyyaml")
    sys.exit(2)

spec = yaml.safe_load(read(os.path.join(ROOT, "project.yml")))
targets = spec.get("targets", {})
apps = [n for n, t in targets.items() if t.get("type") == "application"]
exts = [n for n, t in targets.items() if t.get("type") == "app-extension"]

if len(apps) != 1:
    fail(f"phải có đúng 1 app target, đang có {apps}")
app = apps[0]
app_t = targets[app]
app_bid = app_t.get("settings", {}).get("base", {}).get("PRODUCT_BUNDLE_IDENTIFIER", "")
app_info = app_t.get("info", {}).get("properties", {})
app_ent = app_t.get("entitlements", {}).get("properties", {})

if not app_bid:
    fail("app thiếu PRODUCT_BUNDLE_IDENTIFIER")

if app_info.get("CBAppBundleID") != app_bid:
    fail(f"CBAppBundleID ({app_info.get('CBAppBundleID')}) != PRODUCT_BUNDLE_IDENTIFIER ({app_bid})")

grp = app_info.get("CBAppGroup")
if not grp:
    fail("app thiếu CBAppGroup")
if grp not in (app_ent.get("com.apple.security.application-groups") or []):
    fail("CBAppGroup không khớp entitlements của app")

ext_count = app_info.get("CBExtCount")
if ext_count != len(exts):
    fail(f"CBExtCount={ext_count} nhưng có {len(exts)} extension target")

per_ext = app_info.get("CBPerExt")
if not isinstance(per_ext, int) or per_ext <= 0:
    fail(f"CBPerExt không hợp lệ: {per_ext!r}")
elif per_ext > 2_000_000:
    warn(f"CBPerExt={per_ext:,} — trên ~2 triệu/extension rất dễ bị iOS kill vì hết bộ nhớ")

deps = set()
for d in app_t.get("dependencies", []):
    if isinstance(d, dict) and "target" in d:
        deps.add(d["target"])
for e in exts:
    if e not in deps:
        fail(f"app chưa phụ thuộc (dependencies) vào {e} → extension sẽ không được nhúng")

info_paths, ent_paths, idx_seen = [], [], {}
for e in sorted(exts):
    t = targets[e]
    base = t.get("settings", {}).get("base", {})
    bid = base.get("PRODUCT_BUNDLE_IDENTIFIER", "")
    info = t.get("info", {})
    props = info.get("properties", {})
    ent = t.get("entitlements", {}).get("properties", {})

    if props.get("CBAppBundleID") != app_bid:
        fail(f"{e}: CBAppBundleID lệch app ({props.get('CBAppBundleID')})")
    if props.get("CBAppGroup") != grp:
        fail(f"{e}: CBAppGroup lệch app ({props.get('CBAppGroup')})")
    if props.get("CBExtCount") != ext_count:
        fail(f"{e}: CBExtCount lệch app ({props.get('CBExtCount')})")
    if props.get("CBPerExt") != per_ext:
        fail(f"{e}: CBPerExt lệch app ({props.get('CBPerExt')})")
    if grp not in (ent.get("com.apple.security.application-groups") or []):
        fail(f"{e}: entitlements thiếu app group {grp}")

    idx = props.get("CBExtIndex")
    if not isinstance(idx, int) or idx < 1:
        fail(f"{e}: CBExtIndex không hợp lệ ({idx!r})")
    else:
        if idx in idx_seen:
            fail(f"{e}: CBExtIndex {idx} trùng với {idx_seen[idx]}")
        idx_seen[idx] = e
        want = f"{app_bid}.CallExt{idx}"
        if bid != want:
            fail(f"{e}: bundle id '{bid}' phải là '{want}' (đuôi số phải khớp CBExtIndex)")

    ne = props.get("NSExtension") or {}
    if ne.get("NSExtensionPointIdentifier") != "com.apple.callkit.call-directory":
        fail(f"{e}: thiếu/sai NSExtensionPointIdentifier")
    if not str(ne.get("NSExtensionPrincipalClass", "")).endswith("CallDirectoryHandler"):
        fail(f"{e}: NSExtensionPrincipalClass phải trỏ tới CallDirectoryHandler")

    if info.get("path"):
        info_paths.append(info["path"])
    if t.get("entitlements", {}).get("path"):
        ent_paths.append(t["entitlements"]["path"])

if len(set(info_paths)) != len(info_paths):
    fail("có 2 target dùng chung 1 Info.plist path")
if len(set(ent_paths)) != len(ent_paths):
    fail("có 2 target dùng chung 1 entitlements path")
if sorted(idx_seen) != list(range(1, len(exts) + 1)):
    fail(f"CBExtIndex phải là 1..{len(exts)}, đang có {sorted(idx_seen)}")

# ---------- 2. file Swift ----------
swift_files = []
for base, _, files in os.walk(ROOT):
    if ".git" in base:
        continue
    for f in files:
        if f.endswith(".swift"):
            swift_files.append(os.path.join(base, f))

if not swift_files:
    fail("không tìm thấy file .swift nào")

for p in swift_files:
    src = read(p)
    name = os.path.relpath(p, ROOT)
    for open_c, close_c in (("{", "}"), ("(", ")"), ("[", "]")):
        if src.count(open_c) != src.count(close_c):
            fail(f"{name}: lệch ngoặc {open_c}{close_c} ({src.count(open_c)} vs {src.count(close_c)})")
    # chuỗi chưa đóng (thô)
    if src.count('"') % 2 != 0:
        warn(f"{name}: số dấu \" là số lẻ — kiểm tra chuỗi chưa đóng")

shared_src = read(os.path.join(ROOT, "Shared", "Shared.swift"))
declared = set(
    re.findall(r"\bstatic\s+(?:var|let|func)\s+(\w+)", shared_src)
    + re.findall(r"\bstruct\s+(\w+)", shared_src)
    + re.findall(r"\bfunc\s+(\w+)", shared_src)
    + re.findall(r"\benum\s+(\w+)", shared_src)
)
declared |= {"Rules", "PrefixRule", "Shared"}

for p in swift_files:
    name = os.path.relpath(p, ROOT)
    src = read(p)
    for m in re.findall(r"\bShared\.(\w+)", src):
        if m not in declared:
            fail(f"{name}: dùng Shared.{m} nhưng Shared.swift không khai báo")
    for m in re.findall(r"\bRules\.(\w+)", src):
        if m == "self":
            continue
        if m not in declared:
            fail(f"{name}: dùng Rules.{m} nhưng chưa khai báo")

# extension handler phải dạy index + perExt, không hardcode "5" hay 25_000_000
handler = read(os.path.join(ROOT, "CallExt", "CallDirectoryHandler.swift"))
if "Shared.extIndex" not in handler and "CBExtIndex" not in handler:
    warn("handler không đọc CBExtIndex — index extension có thể lấy sai")

# app phải khai báo dùng CallKit + import UIKit khi dùng UIApplication
cv = read(os.path.join(ROOT, "App", "ContentView.swift"))
if "UIApplication" in cv and "import UIKit" not in cv:
    fail("ContentView dùng UIApplication nhưng thiếu import UIKit")
if "sharedInstance" not in cv:
    warn("ContentView không gọi CXCallDirectoryManager")

# ---------- 3. kết quả ----------
print(f"targets: app={app}  extensions={len(exts)}  CBPerExt={per_ext:,}  "
      f"tổng tối đa={ext_count * per_ext if isinstance(ext_count, int) and isinstance(per_ext, int) else '?'}")
for w in warns:
    print("WARN:", w)
if fails:
    print("\nFAIL:")
    for f in fails:
        print("  -", f)
    sys.exit(1)
print("\nOK — project.yml + code Swift nhất quán")
