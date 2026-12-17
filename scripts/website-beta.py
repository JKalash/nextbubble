"""Package the Cloudflare landing site with the approved group's Apple invitation."""
from pathlib import Path
import argparse
import re
import zipfile

root = Path(__file__).resolve().parents[1]
site = root / 'showcase'
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('link')
args = parser.parse_args()
if not re.fullmatch(r'https://testflight[.]apple[.]com/join/[A-Za-z0-9]+', args.link):
    parser.error('Expected an HTTPS invitation from TestFlight')
html = (site/'index.html').read_text()
old = 'mailto:hello@pinklinkservices.uk?subject=NextBubble%20TestFlight%20invite'
copy = 'NextBubble is in a small iPhone pilot, free while it lasts. Pricing comes later. Ask for a TestFlight invite and we’ll send one.'
if html.count(old) != 1 or html.count(copy) != 1:
    parser.error('Review the changed signup section before packaging')
html = html.replace(old, args.link).replace('Request an invite', 'Join the iPhone beta')
html = html.replace(copy, 'Open this link on an iPhone with iOS 17 or later. Install TestFlight and join while spaces are available. Sign in with Apple for free daily AI requests. No OpenAI account or API key needed.')
out = root/'build/website-beta.zip'
out.parent.mkdir(exist_ok=True)
with zipfile.ZipFile(out, 'w', zipfile.ZIP_DEFLATED) as archive:
    archive.writestr('index.html', html)
    for name in ['gallery.js','icon.svg','landing.css','landing.js','screens.html','screens.js','style.css']:
        archive.write(site/name, name)
    for path in sorted((site/'screens').rglob('*.webp')):
        archive.write(path, path.relative_to(site).as_posix())
    if (site/'privacy.html').is_file():
        archive.write(site/'privacy.html','privacy.html')
print(out)
