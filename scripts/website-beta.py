"""Package the Cloudflare landing site with the approved group's Apple invitation."""
from pathlib import Path
import argparse
import re
import zipfile

root = Path(__file__).resolve().parents[1]
site = root / 'showcase'
parser = argparse.ArgumentParser(description=__doc__)
mode = parser.add_mutually_exclusive_group(required=True)
mode.add_argument('--pending', action='store_true')
mode.add_argument('link', nargs='?')
args = parser.parse_args()
if not args.pending and not re.fullmatch(r'https://testflight[.]apple[.]com/join/[A-Za-z0-9]+', args.link):
    parser.error('Expected an HTTPS invitation from TestFlight')
notice = site/'privacy.html'
if not notice.is_file() or notice.is_symlink() or not notice.read_text(encoding='utf-8').strip():
    parser.error('Include the reviewed beta privacy notice before packaging')
html = (site/'index.html').read_text()
cta = '<a class="pill large" href="screens.html">See how it works</a>'
copy = 'The free iPhone beta is waiting for Apple’s approval. Come back here to join through TestFlight.'
anchor = 'href="#join"'
if (html.count(cta) != 1 or html.count(copy) != 1 or html.count(anchor) != 2
        or 'subject=NextBubble%20beta' in html or 'testflight.apple.com/join/' in html):
    parser.error('Review the changed signup section before packaging')
if not args.pending:
    html = html.replace(anchor, f'href="{args.link}"')
    html = html.replace(cta, f'<a class="pill large" href="{args.link}">Join the iPhone beta</a>')
    html = html.replace(copy, 'Open this link on your iPhone, install TestFlight and join the free beta while places are available.')
out = root/'build'/('website-pending.zip' if args.pending else 'website-beta.zip')
out.parent.mkdir(exist_ok=True)
with zipfile.ZipFile(out, 'w', zipfile.ZIP_DEFLATED) as archive:
    archive.writestr('index.html', html)
    for name in ['gallery.js','icon.svg','landing.css','landing.js','screens.html','screens.js','style.css']:
        archive.write(site/name, name)
    for path in sorted((site/'screens').rglob('*.webp')):
        archive.write(path, path.relative_to(site).as_posix())
    archive.write(notice, 'privacy.html')
print(out)
