"""Helper: Validate a workflow file for common GitHub Actions issues."""
import re
import sys
from pathlib import Path

WORKFLOW = Path(".github") / "workflows" / "all_aws_check_availability.yml"

with open(WORKFLOW, encoding="utf-8") as f:
    content = f.read()

errors = []

# 1. BOM check
if content and content[0] == "\ufeff":
    errors.append("File has Unicode BOM")

# 2. Tab characters
for i, line in enumerate(content.splitlines(), 1):
    if "\t" in line:
        errors.append(f"Line {i}: Tab character found")

# 3. Check all ${{...}} expressions
expr_pat = re.compile(r"\$\{\{(.*?)\}\}", re.DOTALL)
for m in expr_pat.finditer(content):
    expr = m.group(1).strip()
    lineno = content[: m.start()].count("\n") + 1

    # Unbalanced parens/brackets
    if expr.count("(") != expr.count(")"):
        errors.append(f"Line {lineno}: Unbalanced parens in: {expr}")
    if expr.count("[") != expr.count("]"):
        errors.append(f"Line {lineno}: Unbalanced brackets in: {expr}")
    # Single quotes must be balanced
    if expr.count("'") % 2 != 0:
        errors.append(f"Line {lineno}: Unbalanced single quotes in: {expr}")

# 4. Check for lines > 500 chars (GitHub may have issues)
for i, line in enumerate(content.splitlines(), 1):
    if len(line) > 500:
        errors.append(f"Line {i}: Very long line ({len(line)} chars)")

# 5. Check trailing whitespace issues with YAML multiline blocks
lines = content.splitlines()
for i, line in enumerate(lines):
    # Check for carriage return (Windows line endings in YAML)
    if line.endswith("\r"):
        errors.append(f"Line {i+1}: Windows carriage return found")

# 6. Verify no duplicate step IDs
import yaml
data = yaml.safe_load(content)
for job_name, job in data.get("jobs", {}).items():
    step_ids = []
    for step in job.get("steps", []):
        sid = step.get("id")
        if sid:
            if sid in step_ids:
                errors.append(f"Job '{job_name}': Duplicate step id '{sid}'")
            step_ids.append(sid)

# 7. Check for specific expression issues
for m in expr_pat.finditer(content):
    expr = m.group(1).strip()
    lineno = content[: m.start()].count("\n") + 1
    
    # Check for format() calls - must have matching parens
    if "format(" in expr:
        pass  # Already checked parens above
    
    # Check for invalid || usage (e.g., || without right operand)
    if expr.endswith("||") or expr.endswith("|"):
        errors.append(f"Line {lineno}: Expression ends with ||: {expr}")

if errors:
    print(f"FOUND {len(errors)} issue(s):")
    for e in errors:
        print(f"  - {e}")
    sys.exit(1)
else:
    print("No issues found in workflow file.")
    
    # Print total expressions count for reference
    all_exprs = expr_pat.findall(content)
    print(f"Total expressions: {len(all_exprs)}")
    print(f"Total lines: {len(lines)}")
