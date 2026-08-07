#!/usr/bin/env python3
"""
What: 
    Fix IMDSv2 HttpPutResponseHopLimit on all nodes in an EKS cluster.

Why: 
    EKS managed node groups default to hop limit 1, which blocks
pod→node→IMDS requests and thus borks some add-on updates. Pods (e.g. OTel auto-injected) need hop limit 2.

This script discovers the EC2 instances backing a cluster, reports their
current hop limits, and optionally updates them to 2.

Why not do in TF: 
    The code in fact is there but there is a switch, defaulting to off, to avoid the change
as this is a change to the node group and trigger
pretty much a complete wipedown - see more detail on RIAI-12245. In the short-term
we need ISD-relief. Ultimately of course this switch will be removed.
Usage:

    $ ./eks_fix_imds_hop_limit.py --cluster my-cluster --profile my-aws-profile
    $ ./eks_fix_imds_hop_limit.py --cluster my-cluster --profile my-aws-profile --region eu-west-1
    $ ./eks_fix_imds_hop_limit.py --cluster my-cluster --profile my-aws-profile --dry-run
"""

import argparse
import json
import subprocess
import sys


def run(cmd: list[str]) -> dict:
    result = subprocess.run(cmd, capture_output=True, text=True)
    if result.returncode != 0:
        print(f"ERROR: {' '.join(cmd)}\n{result.stderr.strip()}", file=sys.stderr)
        sys.exit(1)
    return json.loads(result.stdout)


def get_nodes(cluster: str, profile: str, region: str) -> list[dict]:
    data = run([
        "aws", "ec2", "describe-instances",
        "--filters",
        f"Name=tag:aws:eks:cluster-name,Values={cluster}",
        "Name=instance-state-name,Values=running",
        "--query", "Reservations[].Instances[].[InstanceId, PrivateDnsName, MetadataOptions.HttpPutResponseHopLimit]",
        "--output", "json",
        "--profile", profile,
        "--region", region,
    ])
    return [
        {"id": row[0], "name": row[1], "hop_limit": row[2]}
        for row in data
    ]


def set_hop_limit(instance_id: str, profile: str, region: str) -> int:
    data = run([
        "aws", "ec2", "modify-instance-metadata-options",
        "--instance-id", instance_id,
        "--http-put-response-hop-limit", "2",
        "--http-tokens", "required",
        "--output", "json",
        "--profile", profile,
        "--region", region,
    ])
    return data["InstanceMetadataOptions"]["HttpPutResponseHopLimit"]


def main():
    parser = argparse.ArgumentParser(description="Fix IMDS hop limit on EKS cluster nodes")
    parser.add_argument("--cluster", required=True, help="EKS cluster name")
    parser.add_argument("--profile", required=True, help="AWS CLI profile")
    parser.add_argument("--region", default="us-east-1", help="AWS region (default: us-east-1)")
    parser.add_argument("--dry-run", action="store_true", help="Report current state only, make no changes")
    args = parser.parse_args()

    print(f"Cluster : {args.cluster}")
    print(f"Profile : {args.profile}")
    print(f"Region  : {args.region}")
    print(f"Dry-run : {args.dry_run}")
    print()

    nodes = get_nodes(args.cluster, args.profile, args.region)
    if not nodes:
        print("No running nodes found for this cluster.")
        sys.exit(0)

    already_ok = [n for n in nodes if n["hop_limit"] == 2]
    needs_fix  = [n for n in nodes if n["hop_limit"] != 2]

    print(f"{'INSTANCE ID':<22} {'PRIVATE DNS':<55} {'HOP LIMIT':<10} STATUS")
    print("-" * 100)
    for n in nodes:
        status = "ok" if n["hop_limit"] == 2 else ("DRY-RUN: would update" if args.dry_run else "updating...")
        print(f"{n['id']:<22} {n['name']:<55} {n['hop_limit']:<10} {status}")

    print()
    print(f"Nodes at hop limit 2 (no action): {len(already_ok)}")
    print(f"Nodes needing update             : {len(needs_fix)}")

    if not needs_fix:
        print("\nAll nodes already at hop limit 2. Nothing to do.")
        return

    if args.dry_run:
        print("\nDry-run — no changes made.")
        return

    print()
    updated = 0
    for n in needs_fix:
        new_limit = set_hop_limit(n["id"], args.profile, args.region)
        print(f"  {n['id']} → hop limit now {new_limit}")
        updated += 1

    print(f"\nDone. Updated {updated}/{len(needs_fix)} nodes.")


if __name__ == "__main__":
    main()
