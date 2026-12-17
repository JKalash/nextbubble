"""Check the free hosted app bundle before beta upload. Does not publish."""
import argparse
from pathlib import Path
from archive_review import pilot_allowance, validate


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("app", nargs="?", type=Path)
    parser.add_argument("--print-allowance", action="store_true", help="Print the private pilot build setting only")
    parser.add_argument("--revision", help="Reviewed full Git commit of the exported build")
    parser.add_argument("--build", help="Reviewed TestFlight build number")
    parser.add_argument("--sponsored-practice", action="store_true", help="Expect separately approved sponsored practice")
    parser.add_argument("--external-beta", action="store_true", help="Require the free preview and Continue free controls")
    parser.add_argument("--fixture",action="store_true",help="Allow synthetic endpoint names in CI")
    parser.add_argument("--team",help="Expected Apple team ID of the signed archive")
    parser.add_argument("--service-host",help="Reviewed EU staging hostname")
    parser.add_argument("--bundle-id",help="Apple bundle ID configured on the service")
    parser.add_argument("--privacy-url",help="Reviewed HTTPS privacy notice")
    args = parser.parse_args()
    distribution = (args.team, args.service_host, args.bundle_id, args.privacy_url, args.revision, args.build)
    reviewing = any(v is not None for v in distribution) or args.sponsored_practice
    if args.print_allowance:
        if args.app or args.fixture or reviewing or args.external_beta:
            parser.error("--print-allowance runs separately from export validation")
        print(pilot_allowance())
        parser.exit()
    if not args.app:
        parser.error("Specify the exported NextBubble.app")
    if args.fixture and reviewing:
        parser.error("Use --fixture only for unsigned test bundles without distribution options")
    errors = validate(args.app, args.fixture, *distribution, sponsored_practice=args.sponsored_practice,
                      external_beta=args.external_beta)
    if errors:
        raise SystemExit("Bundle checks failed\n" + "\n".join(errors))
    print("Hosted fixture structure passed" if args.fixture else "Hosted bundle structure passed")
