import argparse
import json
import os
from datetime import datetime, timezone
from typing import Dict, Any, List


def load_component_result(path: str, component: str) -> Dict[str, Any]:
  """Load a single component result JSON, falling back to a failure status if missing/invalid."""
  if not os.path.isfile(path):
    return {
      "status": "failure",
      "duration": 0,
      "notes": "Result JSON missing for component",
    }

  try:
    with open(path, "r", encoding="utf-8") as f:
      data = json.load(f)
  except Exception:
    return {
      "status": "failure",
      "duration": 0,
      "notes": "Result JSON could not be parsed",
    }

  # Normalise fields we care about
  status = str(data.get("status", "failure"))
  try:
    duration = int(data.get("duration", 0))
  except (TypeError, ValueError):
    duration = 0

  notes = str(data.get("notes", "")) if data.get("notes") is not None else ""

  return {
    "status": status,
    "duration": duration,
    "notes": notes,
  }


def build_summary(
  results_dir: str,
  environment: str,
  region: str,
  components: List[str],
) -> Dict[str, Any]:
  """Merge per-component result JSON files into the consolidated summary structure."""
  components_obj: Dict[str, Any] = {}

  for component in components:
    path = os.path.join(results_dir, f"{component}.json")
    components_obj[component] = load_component_result(path, component)

  timestamp = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")

  return {
    "environment": environment,
    "region": region,
    "timestamp": timestamp,
    "components": components_obj,
  }


def main() -> None:
  parser = argparse.ArgumentParser(description="Merge per-component sanity results into summary.json")
  parser.add_argument("--results-dir", required=True, help="Directory containing <component>.json result files")
  parser.add_argument("--environment", required=True, help="Target environment name")
  parser.add_argument("--region", required=True, help="AWS region")
  parser.add_argument(
    "--components",
    nargs="+",
    required=True,
    help="List of components to include (e.g. opa temporal keycloak milvus aurora)",
  )
  parser.add_argument("--output", required=True, help="Path to write consolidated summary.json")

  args = parser.parse_args()

  summary = build_summary(
    results_dir=args.results_dir,
    environment=args.environment,
    region=args.region,
    components=args.components,
  )

  # Print diagnostic output for CI logs
  for comp, result in summary.get("components", {}).items():
    status = result.get("status", "unknown")
    notes = result.get("notes", "")
    icon = {"success": "✅", "failure": "❌", "skipped": "⏭️"}.get(status, "❓")
    detail = f" — {notes}" if notes else ""
    print(f"  {icon} {comp}: {status}{detail}")

  os.makedirs(os.path.dirname(args.output), exist_ok=True)
  with open(args.output, "w", encoding="utf-8") as f:
    json.dump(summary, f, indent=2)

  print(f"\n📄 Written consolidated summary to {args.output}")


if __name__ == "__main__":
  main()

