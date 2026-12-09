"""Structural checks for Amazon Connect Flow language files.

Usage:
  python scripts/validate-flow.py              # every *.json under contact-flows/
  python scripts/validate-flow.py <file> ...   # specific files

Checks (no AWS access needed):
  - valid JSON, Version 2019-10-30
  - unique action identifiers, StartAction exists
  - every NextAction (success, condition, error) points to an existing action
  - no hard-coded AWS ARNs: environment-specific values must be ${placeholders}
    filled in by Terraform templatefile()
AWS still performs semantic validation when Terraform deploys the flow.
"""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ARN = re.compile(r'"arn:aws:[a-z0-9-]+:[^"]*"')
PLACEHOLDER = re.compile(r"\$\{([a-z0-9_]+)\}")


def check(path: Path) -> list[str]:
    errors = []
    text = path.read_text(encoding="utf-8")
    try:
        flow = json.loads(text)
    except json.JSONDecodeError as exc:
        return [f"invalid JSON: {exc}"]

    if flow.get("Version") != "2019-10-30":
        errors.append("Version must be 2019-10-30")

    actions = flow.get("Actions", [])
    ids = [a.get("Identifier") for a in actions]
    dupes = {i for i in ids if ids.count(i) > 1}
    if dupes:
        errors.append(f"duplicate action identifiers: {sorted(dupes)}")
    if flow.get("StartAction") not in ids:
        errors.append(f"StartAction {flow.get('StartAction')!r} is not an action")

    for action in actions:
        t = action.get("Transitions", {})
        targets = [t.get("NextAction")]
        targets += [c.get("NextAction") for c in t.get("Conditions", [])]
        targets += [e.get("NextAction") for e in t.get("Errors", [])]
        for target in filter(None, targets):
            if target not in ids:
                errors.append(f"{action.get('Identifier')!r} -> missing action {target!r}")

    for arn in sorted(set(ARN.findall(text))):
        errors.append(f"hard-coded ARN {arn} - replace it with a ${{placeholder}}")

    return errors


def main() -> int:
    files = [Path(p) for p in sys.argv[1:]] or sorted((ROOT / "contact-flows").rglob("*.json"))
    if not files:
        print("No flow files found.")
        return 1
    failed = False
    for f in files:
        errs = check(f)
        try:
            rel = f.resolve().relative_to(ROOT)
        except ValueError:
            rel = f
        if errs:
            failed = True
            print(f"FAIL {rel}")
            for e in errs:
                print(f"   - {e}")
        else:
            flow = json.loads(f.read_text(encoding="utf-8"))
            ph = sorted(set(PLACEHOLDER.findall(f.read_text(encoding="utf-8"))))
            print(f"OK   {rel}: {len(flow['Actions'])} actions; placeholders: {', '.join(ph) or 'none'}")
    print("AWS semantic validation still occurs when Terraform deploys the flows.")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
