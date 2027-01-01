#!/usr/bin/env python3
"""Rewrites the Content-Security-Policy line in docs/index.html.

The page only runs the scripts listed there by hash, so run this after changing any <script>.
With --check it changes nothing and fails if the line is out of date.
"""
import base64
import hashlib
import pathlib
import re
import sys

page = pathlib.Path(__file__).resolve().parent.parent / "docs/index.html"
html = page.read_text(encoding="utf-8")
hashes = [
    "'sha256-%s'" % base64.b64encode(hashlib.sha256(body.encode()).digest()).decode()
    for body in re.findall(r"<script>(.*?)</script>", html, re.S)
]
policy = "; ".join([
    "default-src 'none'",
    "script-src " + " ".join(hashes),
    "style-src 'unsafe-inline'",
    "img-src 'self' blob:",  # blob: Safari draws its own video buttons this way
    "media-src 'self'",
    "font-src 'self'",
    "base-uri 'none'",
    "form-action 'none'",
])
new, count = re.subn(
    r'(<meta http-equiv="Content-Security-Policy" content=")[^"]*(">)',
    lambda m: m[1] + policy + m[2], html)
if count != 1 or not hashes:
    sys.exit("docs/index.html: policy line or scripts not found")
if new == html:
    print("up to date")
elif "--check" in sys.argv:
    sys.exit("out of date: run scripts/make_site_csp.py")
else:
    page.write_text(new, encoding="utf-8")
    print("updated, %d scripts" % len(hashes))
