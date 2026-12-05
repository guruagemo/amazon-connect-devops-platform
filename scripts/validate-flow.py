import json
import sys
from pathlib import Path

path = Path(sys.argv[1] if len(sys.argv) > 1 else "contact-flows/inbound/main-inbound-flow.json")
flow = json.loads(path.read_text(encoding="utf-8"))
assert flow.get("Version") == "2019-10-30"
actions = flow.get("Actions", [])
ids = [a["Identifier"] for a in actions]
assert len(ids) == len(set(ids)), "Duplicate action identifiers"
assert flow.get("StartAction") in ids, "StartAction is not in Actions"
for action in actions:
    transitions = action.get("Transitions", {})
    targets = []
    if transitions.get("NextAction"):
        targets.append(transitions["NextAction"])
    targets.extend(c.get("NextAction") for c in transitions.get("Conditions", []))
    targets.extend(e.get("NextAction") for e in transitions.get("Errors", []))
    for target in targets:
        if target:
            assert target in ids, f"{action['Identifier']} references missing action {target}"
print(f"Flow JSON structure OK: {len(actions)} actions. AWS semantic validation still occurs at deployment/runtime.")
