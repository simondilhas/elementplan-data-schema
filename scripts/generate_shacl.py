"""Compile requirement YAML to plain W3C SHACL Turtle via pattern templates.

    python scripts/generate_shacl.py
    python scripts/generate_shacl.py examples/requirements/fr-wh-01-tragende-treppenhauswaende.yaml

Writes shacl/generated/<slug>.ttl for every requirement that names a pattern.
Requirements with a hand-written shacl path are copied as-is when the path
exists under shacl/.
"""

from __future__ import annotations

import shutil
import sys
from pathlib import Path

import yaml
from jinja2 import Environment, FileSystemLoader, select_autoescape

ROOT = Path(__file__).resolve().parent.parent
REQUIREMENTS = ROOT / "examples" / "requirements"
PATTERNS = ROOT / "shacl" / "patterns"
OUT = ROOT / "shacl" / "generated"


def slug(requirement_id: str) -> str:
    return requirement_id.rsplit("/", 1)[-1]


def load_pattern(pattern_id: str) -> dict:
    meta = PATTERNS / f"{pattern_id}.json"
    if not meta.exists():
        raise SystemExit(f"unknown pattern {pattern_id!r} (missing {meta})")
    return yaml.safe_load(meta.read_text(encoding="utf-8"))


def render(requirement: dict) -> str:
    pattern_id = requirement.get("pattern")
    if not pattern_id:
        raise SystemExit(f"{requirement['id']}: no pattern (use shacl escape hatch instead)")
    meta = load_pattern(pattern_id)
    env = Environment(
        loader=FileSystemLoader(str(PATTERNS)),
        autoescape=select_autoescape(enabled_extensions=()),
        trim_blocks=True,
        lstrip_blocks=True,
    )
    template = env.get_template(meta["template"])
    return template.render(requirement=requirement, requirement_slug=slug(requirement["id"]))


def write_requirement(path: Path) -> Path:
    requirement = yaml.safe_load(path.read_text(encoding="utf-8"))
    out = OUT / f"{slug(requirement['id'])}.ttl"
    OUT.mkdir(parents=True, exist_ok=True)
    if requirement.get("shacl") and not requirement.get("pattern"):
        src = ROOT / requirement["shacl"]
        if not src.exists():
            raise SystemExit(f"{requirement['id']}: shacl file {src} not found")
        shutil.copy(src, out)
    else:
        out.write_text(render(requirement), encoding="utf-8")
    return out


def main(argv: list[str]) -> int:
    paths = [Path(a) for a in argv] if argv else sorted(REQUIREMENTS.glob("*.yaml"))
    if not paths:
        print("no requirement files found")
        return 1
    for path in paths:
        requirement = yaml.safe_load(path.read_text(encoding="utf-8"))
        if not requirement.get("pattern") and not requirement.get("shacl"):
            # Spatial / recipe requirements (e.g. minimum sizes) are checked
            # from their typed target, not from a SHACL shape.
            print(f"skipped {path.relative_to(ROOT)} (no pattern or shacl)")
            continue
        out = write_requirement(path)
        print(f"wrote {out.relative_to(ROOT)}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
