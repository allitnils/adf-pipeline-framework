"""
Validates all ADF pipeline and template JSON artefacts before deployment.
Checks: valid JSON, required fields present, no hardcoded secrets.
"""

import json
import re
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).parent.parent
PIPELINE_DIR = REPO_ROOT / "pipelines"
TEMPLATE_DIR = REPO_ROOT / "templates"

SECRET_PATTERNS = [
    re.compile(r'(?i)(password|secret|key|token|credential)\s*[=:]\s*["\'][^"\']{6,}["\']'),
    re.compile(r'[A-Za-z0-9+/]{40,}={0,2}'),  # base64 blob
]

REQUIRED_TOP_LEVEL = {"name", "properties"}
REQUIRED_PROPERTIES = {"type"}

errors = []
warnings = []


def check_file(path: Path) -> None:
    try:
        text = path.read_text()
        data = json.loads(text)
    except json.JSONDecodeError as e:
        errors.append(f"{path.name}: invalid JSON — {e}")
        return

    # Required top-level keys
    for key in REQUIRED_TOP_LEVEL:
        if key not in data:
            errors.append(f"{path.name}: missing top-level field '{key}'")

    if "properties" in data:
        props = data["properties"]
        for key in REQUIRED_PROPERTIES:
            if key not in props:
                errors.append(f"{path.name}: missing properties.{key}")

    # Check for hardcoded secrets
    for pattern in SECRET_PATTERNS:
        matches = pattern.findall(text)
        if matches:
            warnings.append(f"{path.name}: possible hardcoded secret detected — review before deploying")
            break

    # Pipelines must have an 'activities' list
    if path.parent.name == "pipelines":
        if "properties" in data and "activities" not in data.get("properties", {}):
            warnings.append(f"{path.name}: pipeline has no 'activities' — is this intentional?")


def main() -> int:
    all_files = list(PIPELINE_DIR.glob("*.json")) + list(TEMPLATE_DIR.glob("*.json"))

    if not all_files:
        print("No artefact files found.")
        return 1

    print(f"Validating {len(all_files)} artefacts...")
    for f in sorted(all_files):
        check_file(f)

    if warnings:
        print("\nWarnings:")
        for w in warnings:
            print(f"  ⚠  {w}")

    if errors:
        print("\nErrors:")
        for e in errors:
            print(f"  ✗  {e}")
        print(f"\n{len(errors)} error(s) found — fix before deploying.")
        return 1

    print(f"\nAll {len(all_files)} artefacts valid.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
