#!/usr/bin/env python3
"""Fabrique les tutos de l'appli (`Help.json`) à partir de ceux du site.

Le site garde l'ordre et les textes (`src/pages/help`, `src/i18n/locales`).
Sans argument, le fichier est réécrit ; avec `--check`, le script échoue s'il
n'est plus à jour.
"""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PAGES = ROOT / "src/pages/help"
OUT = ROOT / "app-ios/MovixPhone/Help.json"
TEXTS = {lang: json.loads((ROOT / f"src/i18n/locales/{lang}.json").read_text("utf-8")) for lang in ("fr", "en")}
COMMUNITY = (ROOT / "src/config/community.ts").read_text("utf-8")
CONSTANTS = dict(re.findall(r"(\w+_URL)\s*=\s*'([^']+)'", COMMUNITY + "".join(
    p.read_text("utf-8") for p in (ROOT / "src/config").glob("*.ts"))))
# Rôle de chaque clé dans la page : titre, paragraphe, étape, ligne de tableau.
TOKEN = re.compile(
    r"kind: '(?P<kind>\w+)'|(?P<role>titleKey|bodyKey|introKey|noteKey|captionKey): '(?P<key>[\w.]+)'"
    r"|stepKeys: \[(?P<steps>.*?)\]|headerKeys: \[(?P<header>.*?)\]|rowKeys: \[(?P<rows>.*?)\],\s*(?:noteKey|\})"
    r"|labelKey: '(?P<label>[\w.]+)',\s*href: (?P<href>[^,}\n]+)|render: (?P<render>\w+)", re.S)
LINK = re.compile(r"(\d+): \(?\s*(?:<a\s+href=(?P<a>\"[^\"]+\"|\{[^}]+\})|(?P<call>\w+)\('(?P<url>[^']+)'\))")
KEY = re.compile(r"'([\w.]+\.[\w.]+)'")
# France TV n'existe que sur le site : ses phrases ne vont pas dans l'appli.
SITE_ONLY = [
    (", et France TV (toutes les chaînes France Télévisions + replay). France TV exige un compte VIP ; les autres sont ouvertes à tous.", ". Elles sont ouvertes à tous."),
    (", and France TV (all France Télévisions channels + replay). France TV requires a VIP account; the others are open to everyone.", ". They are open to everyone."),
]


def text(lang, key):
    value = TEXTS[lang]
    for part in key.split("."):
        value = value[part]
    return value


def address(raw):
    """Adresse écrite telle quelle, ou constante du site ; `None` si elle change d'une installation à l'autre."""
    raw = raw.strip().strip("{}").strip()
    if raw[:1] in "'\"":
        return raw.strip("'\"")
    if raw == "telegramUrl" or "VITE_SUPPORT" in raw:
        return CONSTANTS["IX_MATRIX_URL"]
    return CONSTANTS.get(raw)


def plain(value, links):
    """`<1>mot</1>` devient un lien Markdown, ou le mot seul (bulle d'aide, icône)."""
    def tag(match):
        url = links.get(match[1])
        return f"[{match[2]}]({url})" if url else match[2]
    value = re.sub(r"<(\d+)>(.*?)</\1>", tag, value, flags=re.S)
    return re.sub(r"\s*<\d+\s*/>\s*", " ", value).replace("*", "\\*").replace("_", "\\_") if "](" not in value else value


def dns_page(name, source):
    """Les deux blocs dessinés à la main de la page DNS."""
    if name == "renderInstallGrid":
        for target in re.findall(r"key: '(\w+)',(.*?)\n  \}", source, re.S):
            yield "title", f"helpDns.install{target[0]}", None
            yield "text", f"helpDns.install{target[0]}Body", None
            store = re.search(r"storeUrl:\s*'([^']+)'.*?storeLabel: '([^']+)'", target[1], re.S)
            if store:
                yield "link", "=" + store[2], store[1]
    else:
        listed = source[:source.index("INSTALL_TARGETS")]
        for label, href in re.findall(r"labelKey: '([\w.]+)',\s*href: ([^}]+?),?\s*\}", listed, re.S):
            yield "link", label, address(href)


def blocks(page):
    source = (PAGES / f"{page}.tsx").read_text("utf-8")
    body = source[source.index("sections: TutoSection[]"):]
    marks = [m.start() for m in re.finditer(r"kind: '", body)] + [len(body)]
    for start, end in zip(marks, marks[1:]):
        section = body[start:end]
        links = {m[1]: address(m["a"]) if m["a"] else m["url"] for m in LINK.finditer(section)}
        for name in re.findall(r"components: (\w+)", section):
            # Liens partagés par plusieurs sections, déclarés plus haut dans la page.
            shared = re.search(rf"const {name}\b.*?\n  \}};", source, re.S)
            links |= {m[1]: address(m["a"]) if m["a"] else m["url"] for m in LINK.finditer(shared[0])} if shared else {}
        for m in TOKEN.finditer(section):
            if m["role"]:
                yield ("title" if m["role"] == "titleKey" else "text"), m["key"], links
            elif m["steps"] is not None:
                for key in KEY.findall(m["steps"]):
                    yield "step", key, links
            elif m["header"] is not None:
                yield "row", KEY.findall(m["header"]), links
            elif m["rows"] is not None:
                keys = KEY.findall(m["rows"])
                yield from (("row", list(pair), links) for pair in zip(keys[::2], keys[1::2]))
                note = re.search(r"noteKey: '([\w.]+)'", section)
                if note:
                    yield "text", note[1], links
            elif m["label"]:
                yield "link", m["label"], address(m["href"])
            elif m["render"]:
                yield from dns_page(m["render"], source)


def build():
    registry = (PAGES / "tutoRegistry.tsx").read_text("utf-8")
    entries = re.findall(r"slug: '([\w-]+)',\s*component: (\w+),\s*titleKey: '([\w.]+)',\s*subKey: '([\w.]+)'", registry)
    out = {}
    for lang in TEXTS:
        out[lang] = []
        for slug, page, title, sub in entries:
            parts = []
            for kind, key, extra in blocks(page):
                if kind == "link":
                    if extra:
                        parts.append({"kind": kind, "text": key[1:] if key[0] == "=" else text(lang, key), "url": extra})
                elif kind == "row":
                    parts.append({"kind": kind, "text": plain(text(lang, key[0]), extra or {}), "more": plain(text(lang, key[1]), extra or {})})
                else:
                    parts.append({"kind": kind, "text": plain(text(lang, key), extra or {})})
            assert parts, page
            out[lang].append({"slug": slug, "title": text(lang, title), "detail": text(lang, sub), "parts": parts})
    made = json.dumps(out, ensure_ascii=False, indent=1) + "\n"
    for theirs, ours in SITE_ONLY:
        made = made.replace(theirs, ours)
    assert "France TV" not in made, "Phrase du site sur France TV à ajouter dans SITE_ONLY"
    return made


made = build()
if "--check" in sys.argv:
    if not OUT.exists() or OUT.read_text("utf-8") != made:
        sys.exit("Help.json n'est plus à jour : lancer python3 app-ios/scripts/build-help.py")
else:
    OUT.write_text(made, "utf-8")
