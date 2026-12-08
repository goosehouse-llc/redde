#!/usr/bin/env python3
"""Push the store copy and screenshots kept in this repository to App Store Connect.

    scripts/app-store-push.py check                  the copy's lengths and the pictures, without signing in
    scripts/app-store-push.py status                 what App Store Connect has now
    scripts/app-store-push.py copy [--dry-run]       promotional text, keywords, description, What's New
    scripts/app-store-push.py screenshots [--dry-run]  the iPhone and iPad sets; only pictures that differ are sent
    scripts/app-store-push.py notes [--dry-run]      the notes for App Review, with the test key put in
    scripts/app-store-push.py previews [--dry-run]   the App Preview videos (made by design/video, not in git)
    scripts/app-store-push.py all [--dry-run]        copy and screenshots (not the notes)
    scripts/app-store-push.py attach [--dry-run]     attach the uploaded build to the version, nothing sent to App Review
    scripts/app-store-push.py submit [--dry-run]     attach the uploaded build and send the version to App Review

    --mac with any of them: the Mac app's version instead (platform MAC_OS, the ReddeMac target's
    version and build in project.yml, docs/app-store-listing-mac.md, docs/app-review-notes-mac.md,
    the pictures in design/screenshots/mac). One App Store record holds both (universal purchase).

The copy is read from docs/app-store-listing.md (the sections named for those four fields, the
What's New being the one for the version in project.yml) and the pictures from
design/screenshots/, in the order listed below. The version has to be editable in App Store
Connect; one that isn't there yet is made.

The review notes are the block in docs/app-review-notes.md with its <<REVIEW KEY>> replaced by
the test key: ASC_REVIEW_KEY if that is set (environment or tmp/asc.env), or else the key in the
newest notes App Store Connect holds that have one. The key is never printed. (Found 2026-10-13:
the notes of every version from 1.1 to 1.7.1 had gone in with the placeholder still in them.)

`submit` takes the build numbered in project.yml once App Store Connect has finished processing
it (it says so and stops while it hasn't), attaches it to the version and submits the version
for review. The upload itself is Xcode's (Organizer, or xcodebuild -exportArchive).

It needs an App Store Connect API key with the App Manager role: ASC_KEY_ID, ASC_ISSUER_ID and
ASC_KEY_PATH (the .p8 file), in the environment or as KEY=value lines in tmp/asc.env, which
.gitignore lists. The key is only read to sign a token; nothing here stores or prints it.

First run for real on 2026-10-13, for 1.8: `status`, then `copy` (which made the version and
sent three fields), then `screenshots` (which sent the one picture that had changed and left
the other eighteen alone). `status` changes nothing and says what a push would do. Not yet run:
a set of a different length from the one in App Store Connect, which is deleted and sent whole.
"""
import base64, hashlib, json, os, re, subprocess, sys, time, urllib.error, urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BUNDLE = 'com.goosehouse.echo'
API = 'https://api.appstoreconnect.apple.com'
LOCALE = 'en-US'
# Folder, the display type App Store Connect files it under, and the upload order.
SETS = [
    # 2.7 (2026-11-24, his "make sure the screenshots all depict good proactive use cases"): what
    # you're up to, typed or said; follow-through; leave on time; goals; lists; watches; the inbox;
    # approvals (design/screenshots/compose.py and pano.py).
    # 2.8 (2026-12-08): 02-today (Today with Due Today) after the panorama; 05-goals retaken (Trail).
    ('iphone-6.9', 'APP_IPHONE_67', ['pano-01a', 'pano-01b', '02-today', '03-follow', '04-leave', '05-goals', '06-lists',
                                    '07-watch', '08-inbox', '09-approve']),
    ('ipad-13', 'APP_IPAD_PRO_3GEN_129', ['pano-01a', 'pano-01b', '02-ipad-today', '03-ipad-follow', '04-ipad-leave', '05-ipad-goals',
                                          '06-ipad-lists', '07-ipad-watch', '08-ipad-inbox', '09-ipad-approve']),
]
LIMITS = {'promotionalText': 170, 'keywords': 100, 'description': 4000, 'whatsNew': 4000}
# The App Preview videos, by the type App Store Connect files them under: each file (rendered by
# design/video/make_preview.py, not kept in git) and the frame shown before it plays.
# 2.3.1 (2026-11-02, his pick): the lighter "A day with Redde" cuts (make_day23.py store-light [ipad]),
# full frame, 29.4 s; the forecast card (9 s in) is the frame shown before they play.
# 2.7 (2026-11-22): the iPhone's is the agents cut (design/video/make_27.py), full frame, 29.4 s,
# Claude Code's approval (15 s in) shown before it plays; the iPad keeps the day cut.
# 2.7 (2026-11-24): both are the proactive cut (design/video/make_27_proactive.py [ipad]), full
# frame, 29.4 s, ending on the film list; the Montreal plan card (6 s in) is shown before they play.
# 2.8 (2026-12-08, his pick): the iPhone's is 2.8's cut (design/video/make_28_new.py store), "Your day,
# in four places", full frame, 29.4 s; the iPad keeps 2.7's proactive cut.
PREVIEWS = [('IPHONE_67', [('design/redde-28-app-preview-iphone.mp4', '00:00:06:00')]),
            ('IPAD_PRO_3GEN_129', [('design/redde-27-proactive-app-preview-ipad.mp4', '00:00:06:00')])]
# The Mac's (`--mac`): 2880 × 1800, App Store Connect's largest 16:10 size, made by
# design/screenshots/mac.py.
MAC = '--mac' in sys.argv
PLATFORM = 'MAC_OS' if MAC else 'IOS'
if MAC:
    # 2.7 (2026-11-24, his pick): the proactive four first, then the five from 2.3 (design/screenshots/mac.py).
    SETS = [('mac', 'APP_DESKTOP', ['01-mac-plan', '02-mac-follow', '03-mac-goals', '04-mac-lists',
                                    '05-mac', '06-mac-bots', '07-mac-crew', '08-mac-rich', '09-mac-backend'])]
    PREVIEWS = []
LISTING = 'app-store-listing-mac.md' if MAC else 'app-store-listing.md'
NOTES = 'app-review-notes-mac.md' if MAC else 'app-review-notes.md'


def credentials():
    found = {k: os.environ.get(k) for k in ('ASC_KEY_ID', 'ASC_ISSUER_ID', 'ASC_KEY_PATH')}
    path = os.path.join(ROOT, 'tmp', 'asc.env')
    if os.path.exists(path):
        for line in open(path):
            if '=' in line and not line.lstrip().startswith('#'):
                key, value = line.split('=', 1)
                key = key.replace('export', '').strip()
                if key in found and not found[key]:
                    found[key] = value.strip().strip('"\'')
    missing = [k for k, v in found.items() if not v]
    if missing:
        sys.exit(f"Missing {', '.join(missing)}: set them in the environment or in tmp/asc.env (see the top of this script).")
    found['ASC_KEY_PATH'] = os.path.expanduser(found['ASC_KEY_PATH'])
    if not os.path.exists(found['ASC_KEY_PATH']):
        sys.exit(f"No key file at {found['ASC_KEY_PATH']}")
    return found


def b64url(data):
    return base64.urlsafe_b64encode(data).rstrip(b'=').decode()


_token = {'value': None, 'until': 0}


def token():
    """An ES256 token good for twenty minutes, signed by openssl so no Python package is needed."""
    if _token['value'] and time.time() < _token['until'] - 60:
        return _token['value']
    c = credentials()
    now = int(time.time())
    head = b64url(json.dumps({'alg': 'ES256', 'kid': c['ASC_KEY_ID'], 'typ': 'JWT'}).encode())
    body = b64url(json.dumps({'iss': c['ASC_ISSUER_ID'], 'iat': now, 'exp': now + 1200, 'aud': 'appstoreconnect-v1'}).encode())
    signing = f'{head}.{body}'.encode()
    der = subprocess.run(['openssl', 'dgst', '-sha256', '-sign', c['ASC_KEY_PATH']], input=signing, capture_output=True, check=True).stdout
    # openssl answers in DER (a sequence of two integers); a token wants the two as 32 bytes each.
    def integer(at):
        assert der[at] == 0x02
        length = der[at + 1]
        return int.from_bytes(der[at + 2: at + 2 + length], 'big'), at + 2 + length
    start = 2 if der[1] < 0x80 else 2 + (der[1] & 0x7f)
    r, after = integer(start)
    s, _ = integer(after)
    _token.update(value=f'{head}.{body}.{b64url(r.to_bytes(32, "big") + s.to_bytes(32, "big"))}', until=now + 1200)
    return _token['value']


def api(method, path, body=None):
    url = path if path.startswith('http') else API + path
    data = json.dumps(body).encode() if body is not None else None
    request = urllib.request.Request(url, data=data, method=method, headers={'Authorization': f'Bearer {token()}', 'Content-Type': 'application/json'})
    try:
        with urllib.request.urlopen(request, timeout=60) as response:
            raw = response.read()
            return json.loads(raw) if raw else {}
    except urllib.error.HTTPError as error:
        detail = error.read().decode(errors='replace')
        try:
            detail = '; '.join(f"{e.get('title')}: {e.get('detail')}" for e in json.loads(detail).get('errors', []))
        except Exception:
            pass
        sys.exit(f'{method} {url.replace(API, "")} failed ({error.code}): {detail}')


def every(path):
    """All pages of a list."""
    out, page = [], api('GET', path)
    while True:
        out += page.get('data', [])
        following = page.get('links', {}).get('next')
        if not following:
            return out
        page = api('GET', following)


def project_text():
    """project.yml, or with --mac its ReddeMac target when that target has a version and build of
    its own (the Mac's 2.3 had; from 2.3.1 both platforms share the project's)."""
    text = open(os.path.join(ROOT, 'project.yml')).read()
    if MAC:
        start = text.index('\n  ReddeMac:\n')
        following = re.search(r'^  [A-Za-z]+:$', text[start + 2:], re.M)
        target = text[start: start + 2 + following.start()] if following else text[start:]
        if re.search(r'^ *MARKETING_VERSION:', target, re.M):
            return target
    return text


def project_version():
    return re.search(r'MARKETING_VERSION:\s*"?([0-9.]+)"?', project_text()).group(1)


def copy_fields(version):
    text = open(os.path.join(ROOT, 'docs', LISTING)).read()
    heads = [(m.start(), m.end(), m.group(1)) for m in re.finditer(r'^## (.*)$', text, re.M)]
    def section(starts_with):
        for i, (start, end, title) in enumerate(heads):
            if title.startswith(starts_with):
                stop = heads[i + 1][0] if i + 1 < len(heads) else len(text)
                return text[end:stop].strip()
        sys.exit(f'docs/{LISTING} has no section "{starts_with}"')
    fields = {
        'promotionalText': section('Promotional text'),
        'keywords': section('Keywords'),
        'description': section('Description'),
        'whatsNew': section(f"What's New in {version} "),
    }
    if MAC and not fields['whatsNew'].strip():
        # A platform's first version takes no What's New (App Store Connect refuses the field).
        del fields['whatsNew']
    for name, value in fields.items():
        if len(value) > LIMITS[name]:
            sys.exit(f'{name} is {len(value)} characters, over the limit of {LIMITS[name]}')
    return fields


def app_id():
    found = api('GET', f'/v1/apps?filter[bundleId]={BUNDLE}&fields[apps]=name,bundleId')['data']
    if not found:
        sys.exit(f'This key sees no app with the bundle id {BUNDLE}')
    return found[0]['id']


def versions(app):
    return every(f'/v1/apps/{app}/appStoreVersions?filter[platform]={PLATFORM}&limit=20&fields[appStoreVersions]=versionString,appStoreState,appVersionState,createdDate')


def state(version):
    a = version['attributes']
    return a.get('appVersionState') or a.get('appStoreState')


def editable_version(app, wanted, make):
    for v in versions(app):
        if v['attributes']['versionString'] == wanted:
            return v
    if not make:
        return None
    print(f'No {wanted} in App Store Connect yet: making it')
    body = {'data': {'type': 'appStoreVersions', 'attributes': {'platform': PLATFORM, 'versionString': wanted},
                     'relationships': {'app': {'data': {'type': 'apps', 'id': app}}}}}
    return api('POST', '/v1/appStoreVersions', body)['data']


def localization(version):
    for loc in every(f"/v1/appStoreVersions/{version['id']}/appStoreVersionLocalizations"):
        if loc['attributes']['locale'] == LOCALE:
            return loc
    sys.exit(f'The version has no {LOCALE} localization')


def push_copy(loc, fields, dry):
    now = loc['attributes']
    changed = {k: v for k, v in fields.items() if (now.get(k) or '') != v}
    for name in fields:
        print(f"  {name}: {len(fields[name])} of {LIMITS[name]} characters, {'changes' if name in changed else 'already there'}")
    if changed and not dry:
        api('PATCH', f"/v1/appStoreVersionLocalizations/{loc['id']}",
            {'data': {'type': 'appStoreVersionLocalizations', 'id': loc['id'], 'attributes': changed}})
        print('  sent')


def png_size(path):
    with open(path, 'rb') as f:
        head = f.read(26)
    return int.from_bytes(head[16:20], 'big'), int.from_bytes(head[20:24], 'big'), head[25]


def pictures(folder, names):
    """The set's files in upload order, each checked for what App Store Connect refuses."""
    paths = [os.path.join(ROOT, 'design', 'screenshots', folder, f'{n}.png') for n in names]
    sizes = set()
    for p in paths:
        if not os.path.exists(p):
            sys.exit(f'Missing {os.path.relpath(p, ROOT)}')
        width, height, colour = png_size(p)
        sizes.add((width, height))
        if colour in (4, 6):
            sys.exit(f'{os.path.relpath(p, ROOT)} has an alpha channel, which App Store Connect refuses')
    if len(sizes) != 1:
        sys.exit(f'{folder} holds pictures of different sizes: {sorted(sizes)}')
    if len(paths) > 10:
        sys.exit(f'{folder} lists {len(paths)} pictures; a set takes ten')
    return paths, sizes.pop()


def send_screenshot(set_id, path):
    data = open(path, 'rb').read()
    made = api('POST', '/v1/appScreenshots', {'data': {'type': 'appScreenshots', 'attributes': {'fileName': os.path.basename(path), 'fileSize': len(data)},
               'relationships': {'appScreenshotSet': {'data': {'type': 'appScreenshotSets', 'id': set_id}}}}})['data']
    for part in made['attributes']['uploadOperations']:
        chunk = data[part['offset']: part['offset'] + part['length']]
        request = urllib.request.Request(part['url'], data=chunk, method=part['method'],
                                         headers={h['name']: h['value'] for h in part['requestHeaders']})
        urllib.request.urlopen(request, timeout=300).read()
    api('PATCH', f"/v1/appScreenshots/{made['id']}", {'data': {'type': 'appScreenshots', 'id': made['id'],
        'attributes': {'uploaded': True, 'sourceFileChecksum': hashlib.md5(data).hexdigest()}}})
    return made['id']


def push_screenshots(loc, dry):
    """Makes each set in App Store Connect the one in the repository. A picture that is there
    already, in its place (told by its checksum), is left alone: a new version starts with the
    last one's pictures, and usually only a few have changed."""
    sets = {s['attributes']['screenshotDisplayType']: s for s in every(f"/v1/appStoreVersionLocalizations/{loc['id']}/appScreenshotSets")}
    for folder, kind, names in SETS:
        paths, size = pictures(folder, names)
        sums = [hashlib.md5(open(p, 'rb').read()).hexdigest() for p in paths]
        current = sets.get(kind)
        held = every(f"/v1/appScreenshotSets/{current['id']}/appScreenshots") if current else []
        there = [h['attributes'].get('sourceFileChecksum') for h in held]
        # In step with the repository: the same number of pictures, so each has its place.
        in_step = len(held) == len(paths)
        to_send = [i for i in range(len(paths)) if not in_step or there[i] != sums[i]]
        what = 'already there' if not to_send else f"{len(to_send)} to send ({', '.join(os.path.basename(paths[i]) for i in to_send)})"
        print(f'  {folder}: {len(paths)} pictures of {size[0]}×{size[1]} as {kind}, {what}')
        if dry or not to_send:
            continue
        if current is None:
            current = api('POST', '/v1/appScreenshotSets', {'data': {'type': 'appScreenshotSets', 'attributes': {'screenshotDisplayType': kind},
                          'relationships': {'appStoreVersionLocalization': {'data': {'type': 'appStoreVersionLocalizations', 'id': loc['id']}}}}})['data']
        ids = [h['id'] for h in held] if in_step else [None] * len(paths)
        for old in (held if not in_step else [held[i] for i in to_send]):
            api('DELETE', f"/v1/appScreenshots/{old['id']}")
        for i in to_send:
            ids[i] = send_screenshot(current['id'], paths[i])
            print(f'    {os.path.basename(paths[i])}')
        api('PATCH', f"/v1/appScreenshotSets/{current['id']}/relationships/appScreenshots",
            {'data': [{'type': 'appScreenshots', 'id': i} for i in ids]})


RELEASED = {'READY_FOR_SALE', 'READY_FOR_DISTRIBUTION', 'REPLACED_WITH_NEW_VERSION', 'REMOVED_FROM_SALE', 'DEVELOPER_REMOVED_FROM_SALE'}
PLACEHOLDER = '<<REVIEW KEY>>'
# A key's own length and letters: notes that say "the API key as typed" hold no key (2026-11-24).
KEY_IN_NOTES = re.compile(r'API key:?\s*`?([A-Za-z0-9_\-]{20,})')


def review_detail(version):
    return api('GET', f"/v1/appStoreVersions/{version['id']}/appStoreReviewDetail").get('data')


def review_key(app):
    given = os.environ.get('ASC_REVIEW_KEY')
    path = os.path.join(ROOT, 'tmp', 'asc.env')
    if not given and os.path.exists(path):
        for line in open(path):
            if line.replace('export', '').strip().startswith('ASC_REVIEW_KEY='):
                given = line.split('=', 1)[1].strip().strip('"\'')
    if given:
        return given, 'the one given'
    for v in versions(app):
        found = KEY_IN_NOTES.search(((review_detail(v) or {}).get('attributes') or {}).get('notes') or '')
        if found and not found.group(1).startswith('<<'):
            return found.group(1), f"the one in {v['attributes']['versionString']}'s notes"
    sys.exit('No test key: set ASC_REVIEW_KEY, or put one into the notes in App Store Connect once.')


def push_previews(loc, dry):
    """Makes each preview set in App Store Connect the videos listed in PREVIEWS, told by their
    checksums; a type whose videos aren't rendered here is left as it is."""
    sets = {s['attributes']['previewType']: s for s in every(f"/v1/appStoreVersionLocalizations/{loc['id']}/appPreviewSets")}
    for kind, files in PREVIEWS:
        paths = [os.path.join(ROOT, f) for f, _ in files]
        if not all(os.path.exists(p) for p in paths):
            print(f'  {kind} previews: not rendered here, left as they are')
            continue
        sums = [hashlib.md5(open(p, 'rb').read()).hexdigest() for p in paths]
        current = sets.get(kind)
        held = every(f"/v1/appPreviewSets/{current['id']}/appPreviews") if current else []
        if [h['attributes'].get('sourceFileChecksum') for h in held] == sums:
            print(f'  {kind} previews: already there')
            continue
        print(f"  {kind} previews: {', '.join(os.path.basename(p) for p in paths)} to send")
        if dry:
            continue
        if current is None:
            current = api('POST', '/v1/appPreviewSets', {'data': {'type': 'appPreviewSets', 'attributes': {'previewType': kind},
                          'relationships': {'appStoreVersionLocalization': {'data': {'type': 'appStoreVersionLocalizations', 'id': loc['id']}}}}})['data']
        for old in held:
            api('DELETE', f"/v1/appPreviews/{old['id']}")
        for (path, frame), digest in zip([(p, f) for p, (_, f) in zip(paths, files)], sums):
            data = open(path, 'rb').read()
            made = api('POST', '/v1/appPreviews', {'data': {'type': 'appPreviews',
                       'attributes': {'fileName': os.path.basename(path), 'fileSize': len(data), 'mimeType': 'video/mp4', 'previewFrameTimeCode': frame},
                       'relationships': {'appPreviewSet': {'data': {'type': 'appPreviewSets', 'id': current['id']}}}}})['data']
            for part in made['attributes']['uploadOperations']:
                request = urllib.request.Request(part['url'], data=data[part['offset']: part['offset'] + part['length']], method=part['method'],
                                                 headers={h['name']: h['value'] for h in part['requestHeaders']})
                urllib.request.urlopen(request, timeout=600).read()
            api('PATCH', f"/v1/appPreviews/{made['id']}", {'data': {'type': 'appPreviews', 'id': made['id'],
                'attributes': {'uploaded': True, 'sourceFileChecksum': digest}}})
            print(f'    {os.path.basename(path)}')


def push_notes(app, version, dry):
    text = open(os.path.join(ROOT, 'docs', NOTES)).read()
    start = text.index('```text\n') + len('```text\n')
    notes = text[start:text.index('\n```', start)]
    if PLACEHOLDER not in notes:
        sys.exit(f'docs/{NOTES} has no {PLACEHOLDER} for the key to go in')
    key, where = review_key(app)
    notes = notes.replace(PLACEHOLDER, key)
    if len(notes) > 4000:
        sys.exit(f'The review notes are {len(notes)} characters with the key in, over the limit of 4000')
    detail = review_detail(version)
    if detail is None:
        sys.exit('This version has no App Review information yet: open its page in App Store Connect once, so the contact details are there.')
    same = (detail['attributes'].get('notes') or '') == notes
    print(f"  review notes: {len(notes)} of 4000 characters, test key: {where}, {'already there' if same else 'changes'}")
    if not same and not dry:
        api('PATCH', f"/v1/appStoreReviewDetails/{detail['id']}",
            {'data': {'type': 'appStoreReviewDetails', 'id': detail['id'], 'attributes': {'notes': notes}}})
        print('  sent')


def project_build():
    return re.search(r'CURRENT_PROJECT_VERSION:\s*"?([0-9]+)"?', project_text()).group(1)


def submit(app, version, wanted, dry, attach_only=False):
    """Attaches the build in project.yml to the version and sends the version to App Review, once
    the build has finished processing; `attach_only` (the `attach` command), the build alone."""
    # BUILD=<n> for another build than project.yml's (the Mac's, when its last upload was earlier).
    number = os.environ.get('BUILD') or project_build()
    builds = api('GET', f'/v1/builds?filter[app]={app}&filter[version]={number}&filter[preReleaseVersion.version]={wanted}&filter[preReleaseVersion.platform]={PLATFORM}'
                        '&fields[builds]=version,processingState,usesNonExemptEncryption,expired')['data']
    if not builds:
        print(f'  build {number}: not in App Store Connect yet')
        return False
    build = builds[0]
    a = build['attributes']
    print(f"  build {number}: {a['processingState']}, uses non-exempt encryption: {a.get('usesNonExemptEncryption')}")
    if a['processingState'] != 'VALID':
        return False
    attached = api('GET', f"/v1/appStoreVersions/{version['id']}/relationships/build").get('data')
    print(f"  attached: {'this build' if attached and attached['id'] == build['id'] else 'another build' if attached else 'none'}")
    detail = api('GET', f"/v1/appStoreVersions/{version['id']}?fields[appStoreVersions]=releaseType,earliestReleaseDate")['data']['attributes']
    print(f"  release: {detail.get('releaseType')}")
    if dry:
        return True
    if not attached or attached['id'] != build['id']:
        api('PATCH', f"/v1/appStoreVersions/{version['id']}/relationships/build", {'data': {'type': 'builds', 'id': build['id']}})
        print('  build attached')
    if attach_only:
        return True
    # A rejected version goes back through the review that rejected it (UNRESOLVED_ISSUES): its
    # item is marked resolved and the same submission sent again (the Mac's 2.7, 2026-11-24).
    open_ones = api('GET', f'/v1/reviewSubmissions?filter[app]={app}&filter[platform]={PLATFORM}&filter[state]=READY_FOR_REVIEW,UNRESOLVED_ISSUES')['data']
    submission = open_ones[0] if open_ones else api('POST', '/v1/reviewSubmissions', {'data': {'type': 'reviewSubmissions',
        'attributes': {'platform': PLATFORM}, 'relationships': {'app': {'data': {'type': 'apps', 'id': app}}}}})['data']
    print(f"  review submission: {submission['attributes'].get('state') or 'new'}")
    items = every(f"/v1/reviewSubmissions/{submission['id']}/items?fields[reviewSubmissionItems]=state,appStoreVersion&include=appStoreVersion")
    for item in items:
        if (item['attributes'] or {}).get('state') == 'REJECTED':
            api('PATCH', f"/v1/reviewSubmissionItems/{item['id']}", {'data': {'type': 'reviewSubmissionItems', 'id': item['id'],
                'attributes': {'resolved': True}}})
            print('  rejected item marked resolved')
    if not any((i.get('relationships', {}).get('appStoreVersion', {}).get('data') or {}).get('id') == version['id'] for i in items):
        api('POST', '/v1/reviewSubmissionItems', {'data': {'type': 'reviewSubmissionItems', 'relationships': {
            'reviewSubmission': {'data': {'type': 'reviewSubmissions', 'id': submission['id']}},
            'appStoreVersion': {'data': {'type': 'appStoreVersions', 'id': version['id']}}}}})
    done = api('PATCH', f"/v1/reviewSubmissions/{submission['id']}", {'data': {'type': 'reviewSubmissions', 'id': submission['id'],
        'attributes': {'submitted': True}}})['data']
    print(f"  submitted for review: {done['attributes'].get('state')}")
    return True


def main():
    args = [a for a in sys.argv[1:] if not a.startswith('-')]
    dry = '--dry-run' in sys.argv
    what = args[0] if args else ''
    if what not in ('check', 'status', 'copy', 'screenshots', 'notes', 'previews', 'all', 'attach', 'submit'):
        sys.exit(__doc__)
    wanted = project_version()
    fields = copy_fields(wanted)
    if what == 'check':
        print(f'Version {wanted}')
        for name, value in fields.items():
            print(f'  {name}: {len(value)} of {LIMITS[name]} characters')
        for folder, kind, names in SETS:
            paths, size = pictures(folder, names)
            print(f'  {folder}: {len(paths)} pictures of {size[0]}×{size[1]} as {kind}')
        return
    app = app_id()
    if 'whatsNew' in fields and not any(state(v) in RELEASED for v in versions(app)):
        # Never out on this platform yet (the Mac, 2026-11-24): its first version takes no What's
        # New, and App Store Connect refuses the whole change with it in (409).
        print("  whatsNew: left out, this platform's first version takes none")
        del fields['whatsNew']
    if what == 'status':
        for v in versions(app)[:6]:
            print(f"  {v['attributes']['versionString']}: {state(v)}")
        version = editable_version(app, wanted, make=False)
        if version is None:
            print(f'No {wanted} yet; a push would make it.')
            return
        loc = localization(version)
        push_copy(loc, fields, dry=True)
        push_screenshots(loc, dry=True)
        push_previews(loc, dry=True)
        push_notes(app, version, dry=True)
        return
    version = editable_version(app, wanted, make=not dry)
    if version is None:
        print(f'No {wanted} in App Store Connect yet; without --dry-run it would be made.')
        return
    print(f"Version {wanted}: {state(version)}")
    loc = localization(version)
    if what in ('copy', 'all'):
        push_copy(loc, fields, dry)
    if what in ('screenshots', 'all'):
        push_screenshots(loc, dry)
    if what == 'notes':
        push_notes(app, version, dry)
    if what == 'previews':
        push_previews(loc, dry)
    if what in ('attach', 'submit') and not submit(app, version, wanted, dry, attach_only=what == 'attach'):
        sys.exit(1)


if __name__ == '__main__':
    main()
