"""Structural checks only; Xcode in CI remains the native compiler/test gate."""
from pathlib import Path
import json, re, plistlib, xml.etree.ElementTree as ET
root = Path(__file__).resolve().parents[1]
for source in (root / 'YueJi').glob('*.swift'):
    contents = source.read_text(encoding='utf-8')
    assert not re.search(r'"[^"\n]*\?{3,}[^"\n]*"', contents), f'Corrupted question-mark text in {source.name}'
    assert '\ufffd' not in contents, f'Unicode replacement character in {source.name}'
print('PASS: app source contains no corrupted question-mark strings or Unicode replacement characters.')
text = (root / 'YueJi.xcodeproj/project.pbxproj').read_text()
tokens = re.findall(r'"(?:\\.|[^"\\])*"|[{}()=;,]|\d+', text.split('\n', 1)[1])
pos = 0

def take(wanted=None):
    global pos
    token = tokens[pos]; pos += 1
    if wanted is not None:
        assert token == wanted, (wanted, token)
    return token

def value():
    token = take()
    if token == '{':
        result = {}
        while tokens[pos] != '}':
            key = json.loads(take()); take('='); result[key] = value(); take(';')
        take('}'); return result
    if token == '(':
        result = []
        while tokens[pos] != ')':
            result.append(value()); take(',')
        take(')'); return result
    return json.loads(token)

project = value(); assert pos == len(tokens)
objects = project['objects']
assert objects[project['rootObject']]['isa'] == 'PBXProject'
for obj in objects.values():
    for key in ('fileRef', 'productReference', 'mainGroup', 'productRefGroup', 'buildConfigurationList', 'targetProxy', 'target'):
        if key in obj: assert obj[key] in objects, (key, obj[key])
    for key in ('children', 'files', 'buildPhases', 'targets', 'dependencies', 'buildConfigurations'):
        for ref in obj.get(key, []): assert ref in objects, (key, ref)
app = next(o for o in objects.values() if o['isa'] == 'PBXNativeTarget' and o['name'] == 'YueJi')
phases = [objects[i] for i in app['buildPhases']]
source_phase = next(o for o in phases if o['isa'] == 'PBXSourcesBuildPhase')
compiled = {objects[objects[i]['fileRef']]['path'] for i in source_phase['files']}
assert compiled == {p.name for p in (root / 'YueJi').glob('*.swift')}
resource_phase = next(o for o in phases if o['isa'] == 'PBXResourcesBuildPhase')
resources = {objects[objects[i]['fileRef']]['path'] for i in resource_phase['files']}
assert {'Assets.xcassets', 'Localizable.xcstrings', 'AppLanguageTemplates.json'} <= resources
templates = json.loads((root / 'YueJi/AppLanguageTemplates.json').read_text(encoding='utf-8'))
assert len(templates) > 1800 and templates == sorted(set(templates))
assert all(isinstance(item, str) and item.strip() for item in templates)
info = plistlib.loads((root / 'YueJi/Info.plist').read_bytes())
scheme = ET.parse(root / 'YueJi.xcodeproj/xcshareddata/xcschemes/YueJi.xcscheme')
testables = {ref.attrib['BlueprintName'] for ref in scheme.findall('.//TestableReference/BuildableReference')}
for name in ('YueJiTests', 'YueJiUITests'):
    assert name in testables, f'Missing test target in shared scheme: {name}'
    target = next(o for o in objects.values() if o['isa'] == 'PBXNativeTarget' and o['name'] == name)
    sources = next(objects[i] for i in target['buildPhases'] if objects[i]['isa'] == 'PBXSourcesBuildPhase')
    compiled_tests = {objects[objects[i]['fileRef']]['path'] for i in sources['files']}
    assert compiled_tests == {p.name for p in (root / name).glob('*.swift')}, f'Missing compiled test file: {name}'
catalog = json.loads((root / 'YueJi/Localizable.xcstrings').read_text())
assert all({'en', 'ms'} <= set(v['localizations']) for v in catalog['strings'].values())
# What the phone itself asks and says: permission questions and Shortcuts texts speak all three languages.
import re
assert 'InfoPlist.xcstrings' in resources
questions = json.loads((root / 'YueJi/InfoPlist.xcstrings').read_text(encoding='utf-8'))['strings']
assert set(questions) == {key for key in info if key.endswith('UsageDescription')}, 'A permission question has no translation'
assert all({'zh-Hans', 'en', 'ms'} <= set(v['localizations']) for v in questions.values())
assert all(info[key] == v['localizations']['zh-Hans']['stringUnit']['value'] for key, v in questions.items())
spoken = re.compile(r'(?:LocalizedStringResource\s*=|TypeDisplayRepresentation\s*=|IntentDescription\(|@Parameter\(title:|dialog:|shortTitle:)\s*"((?:[^"\\]|\\.)*)"')
for folder in ('YueJi', 'YueJiWidgets'):
    known = json.loads((root / folder / 'Localizable.xcstrings').read_text(encoding='utf-8'))['strings']
    said = {text for file in (root / folder).glob('*.swift') for text in spoken.findall(file.read_text(encoding='utf-8'))}
    assert said <= set(known), f'No translation in {folder}: {sorted(said - set(known))}'
print(f'PASS: {len(compiled)} app Swift files in build, localized resources, references, Info.plist and shared scheme.')

# Brand resources must reach the existing asset catalog build phase.
import struct, wave
icon = root / 'YueJi/Assets.xcassets/AppIcon.appiconset/Icon.png'
header = icon.read_bytes()[:33]
assert header[:8] == b'\x89PNG\r\n\x1a\n'
assert struct.unpack('>II', header[16:24]) == (1024, 1024)
assert header[25] == 2, 'App icon must be opaque RGB'
logo_asset = root / 'YueJi/Assets.xcassets/YueJiLogo.imageset'
logo_metadata = json.loads((logo_asset / 'Contents.json').read_text())
logo = logo_asset / logo_metadata['images'][0]['filename']
assert logo_metadata['images'][0]['idiom'] == 'universal'
assert logo.read_bytes() == icon.read_bytes(), 'Opening logo must use the app brand image'
dark_logo = [item for item in logo_metadata['images'] if {'appearance': 'luminosity', 'value': 'dark'} in item.get('appearances', [])]
assert len(dark_logo) == 1, 'In-app logo needs the dark icon as its dark appearance'
assert (logo_asset / dark_logo[0]['filename']).read_bytes() == (icon.parent / 'Icon-dark.png').read_bytes(), 'Dark in-app logo must be the dark app icon'
# Every static in-app image name must resolve to a bundled imageset. AppIcon is not a normal Image asset.
for source in (root / 'YueJi').glob('*.swift'):
    for name in re.findall(r'\bImage\("([^"\\]+)"\)', source.read_text()):
        asset = root / 'YueJi/Assets.xcassets' / (name + '.imageset')
        assert (asset / 'Contents.json').is_file(), f'Missing image asset: {source.name} / {name}'
        metadata = json.loads((asset / 'Contents.json').read_text())
        filenames = [item['filename'] for item in metadata['images'] if 'filename' in item]
        assert filenames and all((asset / name).is_file() for name in filenames), f'Missing bundled image: {source.name} / {name}'
print('PASS: static SwiftUI image names resolve to bundled image assets.')
launch_color_name = info['UILaunchScreen']['UIColorName']
launch_color = json.loads((root / 'YueJi/Assets.xcassets' / (launch_color_name + '.colorset') / 'Contents.json').read_text())
assert any(not color.get('appearances') for color in launch_color['colors']), 'Launch background needs a default appearance'
assert any({'appearance': 'luminosity', 'value': 'dark'} in color.get('appearances', []) for color in launch_color['colors']), 'Launch background needs a dark appearance'
assert all(float(color['color']['components']['alpha']) == 1 for color in launch_color['colors']), 'Launch background must be opaque'
print('PASS: launch screen background resolves to bundled, opaque light and dark colors.')
cues = re.findall(r'case ([^\n]+)', re.search(r'enum Cue: String.*?\n        static', (root / 'YueJi/Feedback.swift').read_text(encoding='utf-8'), re.S).group(0))
cues = re.findall(r'= "(\w+)"', ' '.join(cues))
assert len(cues) == 24, cues
for name in cues:
    asset = root / 'YueJi/Assets.xcassets' / (name + '.dataset')
    metadata = json.loads((asset / 'Contents.json').read_text())
    audio = asset / metadata['data'][0]['filename']
    with wave.open(str(audio)) as wav:
        assert wav.getnchannels() == 1 and wav.getsampwidth() == 2
        assert 0.15 < wav.getnframes() / wav.getframerate() < {'LaunchChime': 1.7, 'BreezeCue': 2.4}.get(name, 1.2)
        samples = struct.unpack('<' + 'h' * wav.getnframes(), wav.readframes(wav.getnframes()))
        peak = max(abs(x) for x in samples)
        assert 1000 < peak < 16000, 'Missing sound or excessive peak'
print('PASS: 1024px opaque icon, dedicated opening logo and 24 decodable PCM sound assets.')

# AltStore and other sideloading tools read the loose CFBundleIconFiles icons.
def png_header(path):
    data = path.read_bytes()[:33]
    assert data[:8] == b'\x89PNG\r\n\x1a\n', f'Not a PNG: {path.name}'
    return struct.unpack('>II', data[16:24]), data[25]
for scale in (2, 3):
    name = f'YueJiIcon@{scale}x.png'
    assert name in resources, f'Missing icon fallback resource: {name}'
    assert png_header(root / 'YueJi' / name) == ((60 * scale, 60 * scale), 2), f'Icon fallback must be opaque {60 * scale}px: {name}'
# The icons to choose from in Settings: each is built in, declared to iOS, and has its small picture for the app.
choices = re.findall(r'return "(AppIcon\w+)"', (root / 'YueJi/AppIconViews.swift').read_text(encoding='utf-8'))
assert len(choices) == len(set(choices)) >= 3, 'Icon choices missing'
for key in ('CFBundleIcons', 'CFBundleIcons~ipad'):
    declared = info[key]['CFBundleAlternateIcons']
    assert sorted(declared) == sorted(choices), f'{key} must declare every icon choice'
    assert all(entry['CFBundleIconName'] == name for name, entry in declared.items())
assert (root / 'YueJi.xcodeproj/project.pbxproj').read_text().count('"ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES" = "' + ' '.join(choices) + '";') == 2, 'Both configurations must build the icon choices'
for name in choices:
    folder = root / f'YueJi/Assets.xcassets/{name}.appiconset'
    entries = json.loads((folder / 'Contents.json').read_text())['images']
    assert [entry.get('appearances', [{}])[0].get('value') for entry in entries] == [None, 'dark', 'tinted'], f'{name} needs all three appearances'
    for entry in entries:
        assert png_header(folder / entry['filename']) == ((1024, 1024), 2), f'{name} must be opaque 1024px: {entry["filename"]}'
    picture = name.replace('AppIcon', 'Icon')
    folder = root / f'YueJi/Assets.xcassets/{picture}.imageset'
    for entry in json.loads((folder / 'Contents.json').read_text())['images']:
        assert png_header(folder / entry['filename']) == ((240, 240), 2), f'{picture} must be opaque 240px'
# The same icons in layers, for iOS 26 and later. Every picture a layer names is there, and none that no layer uses.
layered = ['AppIcon', *[name for name in choices if name != 'AppIconClassic']]
assert sorted(p.stem for p in (root / 'YueJi/Icons').glob('*.icon')) == sorted(layered)
for name in layered:
    folder = root / f'YueJi/Icons/{name}.icon'
    assert f'Icons/{name}.icon' in resources, f'{name} in layers is not built in'
    document = json.loads((folder / 'icon.json').read_text(encoding='utf-8'))
    assert 1 <= len(document['groups']) <= 4, f'{name}: an icon has one to four groups'
    used = {entry['image-name'] for group in document['groups'] for entry in group['layers']}
    assert used == {p.name for p in (folder / 'Assets').iterdir()}, f'{name}: pictures and layers differ'
    for picture in used: assert png_header(folder / 'Assets' / picture) == ((1024, 1024), 6), f'{name} needs see-through 1024px layers: {picture}'
print('PASS: every icon choice is built in, declared and pictured, the new ones also in layers.')
notifications = (root / 'YueJi/LedgerNotifications.swift').read_text()
for source in (root / 'YueJi').rglob('*.swift'):
    text = source.read_text(encoding='utf-8')
    assert 'UNNotificationAttachment' not in text, f'Unexpected notification attachment in {source.name}'
    assert 'attachThumbnail' not in text, f'Removed thumbnail API still referenced in {source.name}'
reminder = (root / 'YueJi/MoonReminder.swift').read_text(encoding='utf-8')
assert 'static let prefix = "yueji.daily-reminder"' in reminder and 'hasPrefix(MoonReminder.prefix)' in reminder, 'The repeating reminder of older versions must make way for the planned ones.'
print('PASS: IPA/AltStore icon fallbacks are bundled; notification thumbnails are disabled.')

# Regression from build 53: overview still referenced removed deletion state.
for source in (root / 'YueJi').glob('*.swift'):
    assert 'removingExpenseIDs' not in source.read_text(), f'Stale deletion state in {source.name}'
print('PASS: no references to removed delayed-deletion state.')

# System notification sounds must be standalone resources, not catalog-only data.
assert 'YueJiMoonDrop.wav' in resources
with wave.open(str(root / 'YueJi/YueJiMoonDrop.wav')) as wav:
    assert wav.getnchannels() == 1 and wav.getsampwidth() == 2 and wav.getframerate() == 44100
    assert 1.0 <= wav.getnframes() / wav.getframerate() <= 1.2
    pcm = struct.unpack('<' + 'h' * wav.getnframes(), wav.readframes(wav.getnframes()))
    assert max(abs(v) for v in pcm) == 12000
    assert pcm[0] == 0 and pcm[-1] == 0
print('PASS: bundled original notification sound, PCM format, duration, peak and silent endpoints.')

# Catch invalid Swift Unicode escapes before launching an expensive Xcode build.
for source in (root / 'YueJi').glob('*.swift'):
    assert re.search(r'(?<!\\)\\u(?!\{)', source.read_text()) is None, f'Invalid Swift Unicode escape: {source.name}'
print('PASS: app Swift Unicode escapes use braces.')

# These system-provided environment values are get-only in the supported Apple SDK.
# Writing them with .environment requires a WritableKeyPath and prevents the app compiling.
read_only_environment = ('colorSchemeContrast', 'accessibilityReduceMotion', 'accessibilityReduceTransparency')
for source in (root / 'YueJi').glob('*.swift'):
    writes = re.findall(r'\.\s*(?:environment|transformEnvironment)\s*\(\s*\\\.\s*(\w+)', source.read_text())
    invalid = set(writes).intersection(read_only_environment)
    assert not invalid, f'Read-only SwiftUI environment write in {source.name}: {sorted(invalid)}'
print('PASS: no writes to read-only SwiftUI contrast or accessibility environment values.')

# Screens read \.yuejiReduceMotion, which also follows the app's own Animations setting. Only these read the system
# value alone: the shared value itself, the banner's UIKit bridge, and two files that check the setting themselves.
system_motion_readers = {'ElegantStyle.swift', 'NotificationBanners.swift', 'OpeningAnimation.swift', 'CloudAccount.swift'}
for source in (root / 'YueJi').glob('*.swift'):
    if source.name not in system_motion_readers:
        assert '\\.accessibilityReduceMotion' not in source.read_text(encoding='utf-8'), f'Use \\.yuejiReduceMotion in {source.name}'
# A view that reads reduceMotion must declare it: only the Mac build would notice otherwise.
for source in sorted((root / 'YueJi').glob('*.swift')):
    lines = source.read_text(encoding='utf-8').split('\n')
    starts = [i for i, line in enumerate(lines) if re.match(r'(?:@\w+(?:\([^)]*\))? )*(?:private |fileprivate |final )*(?:struct|class|enum|extension|actor) ', line)]
    for start, end in zip(starts, starts[1:] + [len(lines)]):
        block = '\n'.join(line.split('//')[0] for line in lines[start:end])
        if lines[start].startswith('extension ') or not re.search(r'(?<![\w.\\$])reduceMotion\b(?!\s*:)', block):
            continue
        assert re.search(r'\b(?:var|let) reduceMotion\b|\breduceMotion: Bool\b', block), f'{source.name}:{start + 1} uses reduceMotion without declaring it'
print('PASS: every view that reads reduceMotion declares it.')
print('PASS: every screen follows both Reduce Motion and the Animations setting.')

# Direction sounds must be standalone bundle resources, distinct and short PCM.
direction_audio = []
for stem in ('YueJiIncoming', 'YueJiOutgoing'):
    assert stem + '.wav' in resources, f'Missing bundle resource: {stem}'
    path = root / 'YueJi' / (stem + '.wav')
    with wave.open(str(path), 'rb') as wav:
        assert wav.getnchannels() == 1 and wav.getsampwidth() == 2 and wav.getframerate() == 44100
        assert 0.7 < wav.getnframes() / wav.getframerate() < 1.2
        raw = wav.readframes(wav.getnframes())
        pcm = struct.unpack('<' + 'h' * (len(raw) // 2), raw)
        assert max(map(abs, pcm)) == 11000
        assert pcm[0] == pcm[-1] == 0
        direction_audio.append(raw)
assert direction_audio[0] != direction_audio[1]
print('PASS: two distinct incoming/outgoing PCM system sounds are in the app resource phase.')

# The parking Live Activity lives in an app extension that must be built, embedded and versioned with the app.
widget = next(o for o in objects.values() if o['isa'] == 'PBXNativeTarget' and o['name'] == 'YueJiWidgets')
assert widget['productType'] == 'com.apple.product-type.app-extension'
widget_sources = next(objects[i] for i in widget['buildPhases'] if objects[i]['isa'] == 'PBXSourcesBuildPhase')
widget_compiled = {objects[objects[i]['fileRef']]['path'] for i in widget_sources['files']}
shared_with_widget = {'ParkingActivity.swift', 'WidgetSnapshot.swift', 'MoonDrawing.swift', 'DayNumbers.swift', 'JarDrawing.swift'}
assert widget_compiled == shared_with_widget | {p.name for p in (root / 'YueJiWidgets').glob('*.swift')}, widget_compiled
assert shared_with_widget <= compiled, 'The app must compile the files it shares with the widget extension too'
embed = [p for p in phases if p['isa'] == 'PBXCopyFilesBuildPhase' and p['dstSubfolderSpec'] == 13]
assert len(embed) == 1 and [objects[objects[i]['fileRef']]['path'] for i in embed[0]['files']] == ['YueJiWidgets.appex'], 'Widget extension must be embedded'
assert any(objects[objects[d]['targetProxy']]['remoteGlobalIDString'] == next(k for k, v in objects.items() if v is widget) for d in app['dependencies'])
widget_info = plistlib.loads((root / 'YueJiWidgets/Info.plist').read_bytes())
assert widget_info['NSExtension']['NSExtensionPointIdentifier'] == 'com.apple.widgetkit-extension'
for key in ('CFBundleShortVersionString', 'CFBundleVersion'):
    assert widget_info[key] == info[key], f'Widget extension {key} must match the app'
assert info.get('NSSupportsLiveActivities') is True
for config in (objects[c] for c in objects[widget['buildConfigurationList']]['buildConfigurations']):
    assert config['buildSettings']['PRODUCT_BUNDLE_IDENTIFIER'].startswith('com.yueji.personal.ledger.')
    assert config['buildSettings']['APPLICATION_EXTENSION_API_ONLY'] == 'YES'
print('PASS: parking Live Activity extension is built, embedded, versioned with the app and shares its attributes.')
# The budget widget reads the app's totals from an App Group. CI ad-hoc signs both bundles with it for AltStore, and
# both Info.plists name it under ALTAppGroups, which AltStore rewrites with the signer's team ID.
group = 'group.com.yueji.personal.ledger'
for name in ('YueJi', 'YueJiWidgets'):
    entitlements = plistlib.loads((root / 'Signing' / (name + '.entitlements')).read_bytes())
    assert entitlements['com.apple.security.application-groups'] == [group], name
assert info.get('ALTAppGroups') == [group] and widget_info.get('ALTAppGroups') == [group], 'Both Info.plists must list the App Group'
assert any('yueji' in t.get('CFBundleURLSchemes', []) for t in info['CFBundleURLTypes']), 'The widget opens yueji://add'
workflow = (root / '.github/workflows/build-ios.yml').read_text(encoding='utf-8')
assert 'Signing/YueJi.entitlements' in workflow and 'Signing/YueJiWidgets.entitlements' in workflow, 'CI must sign the App Group in'
print('PASS: budget widget shares an App Group with the app (entitlements, ALTAppGroups, CI signing, yueji:// link).')
