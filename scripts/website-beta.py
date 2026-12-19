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
copy = 'Open the invite on your iPhone. TestFlight will walk you through installing NextBubble.'
note = 'Join the beta with Apple’s TestFlight app.'
screens = (site/'screens.html').read_text()
if (html.count(anchor) != 3 or html.count(copy) != 1 or html.count(note) != 1
        or html.count(anchor + '>Try it free') != 2 or screens.count(anchor) != 1
        or 'subject=NextBubble%20beta' in html):
    parser.error('Review the changed signup section before packaging')
if args.pending:
    html = html.replace(anchor + '>Try it free', 'href="#join">Beta status')
    html = html.replace(anchor + '>Join on TestFlight</a>', 'href="screens.html">See the screens</a>')
    html = html.replace('Get NextBubble on your iPhone', 'Beta enrollment is paused')
    html = html.replace(copy, 'Explore the demo while you wait for a spot.').replace(note, 'Beta enrollment is paused.')
    screens = screens.replace(anchor + '>Try it free', 'href="./#join">Beta status')
    if default_link in html or default_link in screens:
        parser.error('A TestFlight link remains while enrollment is paused')
else:
    html = html.replace(anchor, f'href="{args.link}"')
    screens = screens.replace(anchor, f'href="{args.link}"')
out = root/'build'/('website-pending.zip' if args.pending else 'website-beta.zip')
out.parent.mkdir(exist_ok=True)
with zipfile.ZipFile(out, 'w', zipfile.ZIP_DEFLATED) as archive:
    archive.writestr('index.html', html)
    archive.writestr('screens.html', screens)
    for name in ['_headers','_redirects','print.html','print.js','print.css','og-bubbleprint.png',
                 '.well-known/apple-app-site-association',
                 'gallery.js','icon.svg','landing.css','landing.js','screens.js','style.css']:
        archive.write(site/name, name)
    for path in sorted((site/'screens').rglob('*.webp')):
        archive.write(path, path.relative_to(site).as_posix())
    archive.write(notice, 'privacy.html')
print(out)
