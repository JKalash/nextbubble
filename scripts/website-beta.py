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
default_link = "https://apps.apple.com/app/id6846670555"
if not args.pending and not args.link:
    args.link = default_link
if not args.pending and not re.fullmatch(r'https://apps[.]apple[.]com/(?:[a-z]{2}/)?app/(?:apple-store/)?id\d+(?:[?][A-Za-z0-9_=&-]+)?', args.link):
    parser.error('Expected an HTTPS App Store URL')
notice = site/'privacy.html'
if not notice.is_file() or notice.is_symlink() or not notice.read_text(encoding='utf-8').strip():
    parser.error('Include the reviewed privacy notice before packaging')
html = (site/'index.html').read_text()
anchor = f'href="{default_link}"'
copy = 'Download NextBubble from the App Store and enable the keyboard in seconds.'
note = 'Free to download on iPhone · iOS 17+'
banner = '<meta name="apple-itunes-app" content="app-id=6846670555">\n'
screens = (site/'screens.html').read_text()
if (html.count(anchor) != 4 or html.count(copy) != 1 or html.count(note) != 1
        or html.count(anchor + '>Try it free') != 2 or html.count(banner) != 1
        or html.count(anchor + '>Get the app</a>') != 1 or screens.count(anchor) != 1
        or 'subject=NextBubble%20beta' in html):
    parser.error('Review the changed signup section before packaging')
if args.pending:
    html = html.replace(anchor + '>Try it free', 'href="#join">App status')
    html = html.replace(anchor + '>Download on the App Store</a>', 'href="screens.html">See the screens</a>')
    html = html.replace(banner, '')
    html = html.replace(anchor + '>Get the app</a>', 'href="#join">App status</a>')
    html = html.replace('Free on iPhone</small>', 'Listing paused</small>')
    html = html.replace('Get NextBubble on your iPhone', 'App Store release paused')
    html = html.replace(copy, 'Explore the demo while we update the listing.').replace(note, 'Listing temporarily paused.')
    screens = screens.replace(anchor + '>Try it free', 'href="./#join">App status')
    if anchor in html or anchor in screens:
        parser.error('An App Store link remains while listing is paused')
else:
    html = html.replace(anchor, f'href="{args.link}"')
    screens = screens.replace(anchor, f'href="{args.link}"')
out = root/'build'/('website-pending.zip' if args.pending else 'website-beta.zip')
out.parent.mkdir(exist_ok=True)
with zipfile.ZipFile(out, 'w', zipfile.ZIP_DEFLATED) as archive:
    archive.writestr('index.html', html)
    archive.writestr('screens.html', screens)
    for name in ['_headers','_redirects','print.html','print.js','print.css','og-bubbleprint.png','og-home.png',
                 '.well-known/apple-app-site-association',
                 'gallery.js','icon.svg','landing.css','landing.js','screens.js','style.css']:
        archive.write(site/name, name)
    for path in sorted((site/'screens').rglob('*.webp')):
        archive.write(path, path.relative_to(site).as_posix())
    archive.write(notice, 'privacy.html')
print(out)
