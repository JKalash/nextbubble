"""Package the Cloudflare landing site with the Website Beta group's Apple invitation."""
from pathlib import Path
import argparse
import re
import zipfile

root = Path(__file__).resolve().parents[1]
site = root / 'showcase'
parser = argparse.ArgumentParser(description=__doc__)
mode = parser.add_mutually_exclusive_group()
mode.add_argument('--pending', action='store_true')
mode.add_argument('link', nargs='?')
args = parser.parse_args()
default_link = "https://testflight.apple.com/join/SfjNaedV"
if not args.pending and not args.link:
    args.link = default_link
if not args.pending and not re.fullmatch(r'https://testflight[.]apple[.]com/join/[A-Za-z0-9]+', args.link):
    parser.error('Expected an HTTPS invitation from TestFlight')
notice = site/'privacy.html'
if not notice.is_file() or notice.is_symlink() or not notice.read_text(encoding='utf-8').strip():
    parser.error('Include the reviewed beta privacy notice before packaging')
html = (site/'index.html').read_text()
anchor = f'href="{default_link}"'
copy = 'Open TestFlight on your iPhone. You can join for free once Apple approves a build and while places are available.'
if html.count(anchor) != 3 or html.count(copy) != 1 or 'subject=NextBubble%20beta' in html:
    parser.error('Review the changed signup section before packaging')
if args.pending:
    html = html.replace(anchor, 'href="#join"').replace(copy, 'Beta enrollment is paused. Explore the demo in the meantime.')
    html = html.replace('href="#join">Join on TestFlight</a>', 'href="screens.html">See how it works</a>')
    html = html.replace('Free through TestFlight · Subject to Apple approval and availability', 'Beta enrollment is paused.')
else:
    html = html.replace(anchor, f'href="{args.link}"')
out = root/'build'/('website-pending.zip' if args.pending else 'website-beta.zip')
out.parent.mkdir(exist_ok=True)
with zipfile.ZipFile(out, 'w', zipfile.ZIP_DEFLATED) as archive:
    archive.writestr('index.html', html)
    for name in ['_headers','_redirects','print.html','print.js','print.css',
                 'gallery.js','icon.svg','landing.css','landing.js','screens.html','screens.js','style.css']:
        archive.write(site/name, name)
    for path in sorted((site/'screens').rglob('*.webp')):
        archive.write(path, path.relative_to(site).as_posix())
    archive.write(notice, 'privacy.html')
print(out)
