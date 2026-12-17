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
old = 'mailto:hello@pinklinkservices.uk?subject=NextBubble%20beta%20invite&body=Please%20email%20me%20the%20NextBubble%20TestFlight%20link%20when%20testing%20opens.'
copy = 'The free iPhone beta opens soon. Send us an email to request the NextBubble invitation, or come back here when testing opens. You’ll need the invitation to install NextBubble through TestFlight.'
if html.count(old) != 1 or html.count(copy) != 1:
    parser.error('Review the changed signup section before packaging')
if not args.pending:
    html = html.replace(old, args.link).replace('Request an invite', 'Join the iPhone beta')
    html = html.replace(copy, 'Open this link on an iPhone with iOS 17 or later. Install TestFlight and join while spaces are available. Sign in with Apple for free daily AI requests. No OpenAI account or API key needed.')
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
