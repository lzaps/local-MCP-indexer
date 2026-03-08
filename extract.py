#!/usr/bin/env python3
"""
Extract text from PDF, PPTX, DOCX, and XLSX files into Markdown files.
Used as a pre-processing step before directory-indexer indexing.

Usage:
  python3 extract.py /path/to/workspace [/path/to/other] [--force] [--clean]
"""

import argparse
import datetime
import os
import sys

EXTENSIONS = {".pdf", ".pptx", ".docx", ".xlsx"}
DEFAULT_OUTPUT = os.path.expanduser("~/.local-mcp-indexer/extracted")


def find_files(directories: list[str]) -> list[str]:
    """Recursively find all extractable files in the given directories."""
    files = []
    for d in directories:
        for root, _, names in os.walk(d):
            for name in names:
                if os.path.splitext(name)[1].lower() in EXTENSIONS:
                    files.append(os.path.join(root, name))
    return files


def output_path(source: str, output_dir: str) -> str:
    """Mirror the full source path under the output directory, adding .md."""
    # Strip leading / so os.path.join works correctly
    relative = source.lstrip("/")
    return os.path.join(output_dir, relative + ".md")


def needs_extraction(source: str, output: str, force: bool) -> bool:
    if force:
        return True
    if not os.path.exists(output):
        return True
    return os.path.getmtime(source) > os.path.getmtime(output)


# ── Extractors ───────────────────────────────────────────────────────────────


def extract_pdf(path: str) -> str:
    import fitz

    doc = fitz.open(path)
    pages = []
    for i, page in enumerate(doc, 1):
        text = page.get_text().strip()
        if text:
            pages.append(f"<!-- Page {i} -->\n{text}")
    doc.close()
    return "\n\n".join(pages)


def extract_docx(path: str) -> str:
    import docx

    doc = docx.Document(path)
    paragraphs = [p.text for p in doc.paragraphs if p.text.strip()]
    return "\n\n".join(paragraphs)


def extract_pptx(path: str) -> str:
    from pptx import Presentation

    prs = Presentation(path)
    slides = []
    for i, slide in enumerate(prs.slides, 1):
        texts = []
        for shape in slide.shapes:
            if shape.has_text_frame:
                for paragraph in shape.text_frame.paragraphs:
                    text = paragraph.text.strip()
                    if text:
                        texts.append(text)
        if texts:
            slides.append(f"## Slide {i}\n\n" + "\n\n".join(texts))
    return "\n\n".join(slides)


def extract_xlsx(path: str) -> str:
    from openpyxl import load_workbook

    wb = load_workbook(path, read_only=True, data_only=True)
    sheets = []
    for name in wb.sheetnames:
        ws = wb[name]
        rows = []
        for row in ws.iter_rows(values_only=True):
            cells = [str(c) if c is not None else "" for c in row]
            if any(cells):
                rows.append("| " + " | ".join(cells) + " |")
        if rows:
            sheets.append(f"## {name}\n\n" + "\n".join(rows))
    wb.close()
    return "\n\n".join(sheets)


EXTRACTORS = {
    ".pdf": extract_pdf,
    ".pptx": extract_pptx,
    ".docx": extract_docx,
    ".xlsx": extract_xlsx,
}


# ── Output ───────────────────────────────────────────────────────────────────


def write_markdown(source: str, text: str, output: str) -> None:
    """Write extracted text as a Markdown file with front-matter."""
    os.makedirs(os.path.dirname(output), exist_ok=True)
    timestamp = datetime.datetime.now().isoformat(timespec="seconds")
    filename = os.path.basename(source)
    with open(output, "w", encoding="utf-8") as f:
        f.write(f"---\nsource: {source}\nextracted_at: {timestamp}\n---\n\n")
        f.write(f"# {filename}\n\n")
        f.write(text)
        f.write("\n")


# ── Cleanup ──────────────────────────────────────────────────────────────────


def cleanup_stale(output_dir: str) -> int:
    """Remove extracted .md files whose source no longer exists."""
    removed = 0
    for root, _, names in os.walk(output_dir, topdown=False):
        for name in names:
            md_path = os.path.join(root, name)
            # Reconstruct source path: strip output_dir prefix and .md suffix
            relative = os.path.relpath(md_path, output_dir)
            if relative.endswith(".md"):
                source = "/" + relative[:-3]  # restore leading / and remove .md
                if not os.path.exists(source):
                    os.remove(md_path)
                    removed += 1
        # Remove empty directories
        if not os.listdir(root) and root != output_dir:
            os.rmdir(root)
    return removed


# ── Main ─────────────────────────────────────────────────────────────────────


def main():
    parser = argparse.ArgumentParser(description="Extract text from PDF/PPTX/DOCX/XLSX files.")
    parser.add_argument("directories", nargs="+", help="Directories to scan")
    parser.add_argument("--output-dir", default=DEFAULT_OUTPUT, help="Output directory for extracted .md files")
    parser.add_argument("--force", action="store_true", help="Re-extract all files, ignoring mtime check")
    parser.add_argument("--clean", action="store_true", help="Remove stale extractions whose source no longer exists")
    args = parser.parse_args()

    files = find_files(args.directories)
    if not files:
        print("No extractable files found.", file=sys.stderr)
        return

    extracted = 0
    skipped = 0
    errors = 0

    for source in files:
        ext = os.path.splitext(source)[1].lower()
        out = output_path(source, args.output_dir)

        if not needs_extraction(source, out, args.force):
            skipped += 1
            continue

        try:
            text = EXTRACTORS[ext](source)
            if text.strip():
                write_markdown(source, text, out)
                extracted += 1
                print(f"  ✓ {os.path.basename(source)}", file=sys.stderr)
            else:
                skipped += 1
                print(f"  ⚠ Empty content: {os.path.basename(source)}", file=sys.stderr)
        except Exception as e:
            errors += 1
            print(f"  ✗ {os.path.basename(source)}: {e}", file=sys.stderr)

    if args.clean:
        removed = cleanup_stale(args.output_dir)
        if removed:
            print(f"  Cleaned {removed} stale file(s)", file=sys.stderr)

    print(f"\nExtraction: {extracted} extracted, {skipped} skipped, {errors} errors", file=sys.stderr)


if __name__ == "__main__":
    main()
