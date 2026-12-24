"""Offline checks for the repository's Markdown, public artwork and GitHub forms."""

import re
from pathlib import Path
from urllib.parse import unquote, urlsplit
from xml.etree import ElementTree

import yaml

ROOT = Path(__file__).resolve().parents[1]
DOCS = ROOT / "docs"
PRIVATE = (ROOT / "hosts/adsb-station/community.json").exists()
LINKS = re.compile(r"""\]\(\s*<?([^)<>\s]+)>?|(?:srcset|src|href)=["']([^"'\s]+)""")
FENCES = re.compile(r"^ *```.*?^ *``` *$", re.DOTALL | re.MULTILINE)


def headings(text):
    for title in re.findall(r"^#{1,6}\s+(.+)$", text, re.MULTILINE):
        yield re.sub(r"[^\w -]", "", title.strip().lower()).replace(" ", "-")


def documents():
    paths = [*ROOT.glob("*.md"), *DOCS.rglob("*.md"), *ROOT.glob("*/README.md")]
    paths.extend((ROOT / ".github").glob("*.md"))
    return {file: FENCES.sub("", file.read_text()) for file in sorted(set(paths))}


def check_links(errors):
    pages = documents()
    anchors = {path: set(headings(text)) for path, text in pages.items()}
    images = set()
    total = 0
    for source, text in pages.items():
        for match in LINKS.finditer(text):
            raw = match[1] or match[2]
            url = urlsplit(raw)
            if url.scheme in {"mailto", "https", "http"}:
                continue
            total += 1
            target = (
                (source.parent / unquote(url.path)).resolve() if url.path else source
            )
            if PRIVATE and target.is_relative_to(ROOT / ".github"):
                # Independent stations omit upstream GitHub workflows.
                continue
            anchor = unquote(url.fragment)
            if (
                url.scheme
                or url.netloc
                or not target.is_relative_to(ROOT)
                or not target.exists()
                or (anchor and anchor not in anchors.get(target, set()))
            ):
                errors.append(
                    f"{source.relative_to(ROOT)} has an invalid local link: {raw}"
                )
            if source == DOCS / "GALLERY.md" and target.suffix == ".png":
                images.add(target)
    for picture in (DOCS / "screenshots").glob("*.png"):
        if picture not in images:
            errors.append(f"Screenshot missing from the gallery: {picture.name}")
        with picture.open("rb") as stream:
            if stream.read(16) != b"\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR":
                errors.append(f"Invalid PNG header: {picture.name}")
    print(
        f"Checked {total} local links in {len(pages)} documents and {len(images)} images."
    )


def check_art(errors):
    for file in (DOCS / "media").glob("*.svg"):
        root = ElementTree.parse(file).getroot()
        ids = {node.get("id") for node in root.iter() if node.get("id")}
        if not root.get("viewBox") or not {"title", "desc"} <= ids:
            errors.append(f"Missing viewBox, title or description in {file.name}")
        for node in root.iter():
            if node.tag.rsplit("}", 1)[-1] in {"script", "image", "foreignObject"}:
                errors.append(f"Unexpected content in {file.name}")
            for name, value in node.attrib.items():
                if name.startswith("on") or (
                    name.endswith("href")
                    and not (value.startswith("#") and value[1:] in ids)
                ):
                    errors.append(f"Unexpected reference in {file.name}")


def check_forms(errors):
    github = ROOT / ".github"
    if PRIVATE and not github.is_dir():
        return
    forms = set()
    for file in github.rglob("*.yml"):
        data = yaml.safe_load(file.read_text())
        if file.parent.name != "ISSUE_TEMPLATE" or file.name == "config.yml":
            continue
        forms.add(file.stem)
        if not data.get("name") or not data.get("description") or not data.get("body"):
            errors.append(f"Incomplete issue form: {file.name}")
        seen = set()
        for entry in data["body"]:
            if entry["type"] == "markdown":
                continue
            key = entry.get("id", "")
            if key in seen or not re.fullmatch("[a-zA-Z0-9_-]+", key):
                errors.append(f"Check form field IDs in {file.name}")
            seen.add(key)
        if "privacy" not in seen:
            errors.append(f"Missing privacy reminder in {file.name}")
    if not {"bug", "docs", "feature", "setup"} <= forms:
        errors.append("Missing a public issue form.")


if __name__ == "__main__":
    problems = []
    check_links(problems)
    check_art(problems)
    check_forms(problems)
    if problems:
        raise SystemExit("\n".join(problems))
    print("Documentation, SVGs and forms passed.")
