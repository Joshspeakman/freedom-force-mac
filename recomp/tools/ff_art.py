#!/usr/bin/env python3
"""ff_art.py <game folder> <work folder>

The launch window's art, from the player's own copy of Freedom Force (install.sh), written to a work folder that
tools/ff_art.m then composes into <data>/art (and a copy in the app). Nothing from the game is stored in this project.
  menu/char_1..6.tga   the main menu's heroes, six 256x256 tiles (3 x 2, with transparency): Data/art.ff
  menu/back_1..6.tga   the main menu's pink nebula behind them
  blue/back_1..6.tga   the blue nebula of the Load Game screen: the window's background
  menu/ff_logo_01..02  the game's logo, two tiles side by side
  keyart.jpg           GOG Galaxy's banner for the game (the team charging, 2560x670), when the GOG installer left
                       its web cache in app/webcache.zip (the store page's, faded to grey at the foot)
  keyart-hd.jpg        Freedom Force: the same banner in full colour from GOG's catalog (Galaxy's background), the
                       one the window shows; skipped without a connection or with --offline
  steam_logo.png       the logo from the game's Steam store page (app 8880; 8890 for Freedom Force vs the 3rd Reich,
                       whose art.ff has no menu tiles of this kind, so its window shows GOG's banner and this logo),
                       sharper than the game's own; skipped without a connection or with --offline
  menu3r/*.dds         Freedom Force vs the 3rd Reich: its main menu's layers (mg_ff_team_main: the sky, the skyline,
                       the heroes as cut-outs), composed by ff_art.m into the window's banner as the game's menu has them
  blue/back_1..6.dds   its Load Game nebula (the same picture as the first game's, in DDS)
  card.jpg             a screenshot from the game's GOG store page: the launch window's card for the game (GOG's are
                       larger than the Steam store's 600x450: 1920x1080 for Freedom Force, 710x533 for the 3rd Reich)
Whatever is missing is left out: the window falls back to the next art, then to a drawn title. Standard library only.
"""
import json, os, sys, urllib.request, zipfile

SCENES = 'Art\\library\\interface_scenes\\'
TILES = [('menu', 'mg_ff_team_main', ['char_%d' % k for k in range(1, 7)] + ['back_%d' % k for k in range(1, 7)]
          + ['ff_logo_01', 'ff_logo_02']),
         ('blue', 'mg_space_blue', ['back_%d' % k for k in range(1, 7)])]
STEAM_LOGO = 'https://cdn.cloudflare.steamstatic.com/steam/apps/%d/logo.png'
# the card's screenshot: a street fight in Patriot City; the Allies in the street (host/ff_launcher.m has the same)
CARD_SHOT = {8880: 'https://images.gog-statics.com/c1bca433497368129b3971b509165cf19e3675d09f581576efe9eadf56bc874e.jpg',
             8890: 'https://images.gog-statics.com/6bc9e8fab399db051fcdd41a5acebf4becf3a8915d0760e463231d5e38b6422b.jpg'}
# Freedom Force's banner in full colour (GOG Galaxy's background; the 3rd Reich's catalog entry has none)
KEYART_HD = {8880: 'https://images.gog-statics.com/4d10c4671bfb85590bae23a4e221ac2f3be3586c73ba6e353567a1c2c4c02f8b.jpg'}
SCENES3 = 'art/library/interface_scenes/'
MENU3 = ['00_back2', 'city2', 'blitzkrieg', 'sky_king', 'eldiablo', 'manowar', 'supercollider2', 'law2', 'eve2', 'microwave', 'logo']


def find(folder, name):
    """a file in the game folder, its case as GOG or Steam spelled it"""
    path = folder
    for part in name.split('/'):
        try:
            hit = next((e for e in os.listdir(path) if e.lower() == part.lower()), None)
        except OSError:
            return None
        if hit is None: return None
        path = os.path.join(path, hit)
    return path


def tiles(game, out):
    art = find(game, 'Data/art.ff')
    if not art: return []
    got = []
    with zipfile.ZipFile(art) as z:
        names = {n.lower(): n for n in z.namelist()}
        for sub, scene, files in TILES:
            os.makedirs(os.path.join(out, sub), exist_ok=True)
            for f in files:
                n = names.get((SCENES + scene + '\\textures\\' + f + '.tga').lower())
                if not n: continue
                with open(os.path.join(out, sub, f + '.tga'), 'wb') as o: o.write(z.read(n))
                got.append(sub + '/' + f)
    return got


def tiles3(game, out):
    """the 3rd Reich's art.ff: DDS textures under art/library/interface_scenes"""
    art = find(game, 'Data/art.ff')
    if not art: return []
    got = []
    with zipfile.ZipFile(art) as z:
        names = {n.lower(): n for n in z.namelist()}
        for sub, scene, files in (('menu3r', 'mg_ff_team_main', MENU3), ('blue', 'mg_space_blue', ['back_%d' % k for k in range(1, 7)])):
            os.makedirs(os.path.join(out, sub), exist_ok=True)
            for f in files:
                n = names.get((SCENES3 + scene + '/textures/' + f + '.dds').lower())
                if not n: continue
                with open(os.path.join(out, sub, f + '.dds'), 'wb') as o: o.write(z.read(n))
                got.append(sub + '/' + f)
    return got


def keyart(game, out):
    cache = find(game, 'app/webcache.zip')
    if not cache: return False
    try:
        with zipfile.ZipFile(cache) as z:
            name = json.loads(z.read('resources.json')).get('images\\background')
            data = z.read(name) if name else b''
    except (KeyError, ValueError, zipfile.BadZipFile, OSError):
        return False
    if not data.startswith(b'\xff\xd8\xff') or len(data) < 50000: return False
    with open(os.path.join(out, 'keyart.jpg'), 'wb') as o: o.write(data)
    return True


def store_jpg(out, url, name):
    if not url: return False
    try:
        with urllib.request.urlopen(url, timeout=20) as r: data = r.read()
    except Exception:
        return False
    if not data.startswith(b'\xff\xd8\xff') or len(data) < 50000: return False
    with open(os.path.join(out, name), 'wb') as o: o.write(data)
    return True


def steam_logo(out, app):
    try:
        with urllib.request.urlopen(STEAM_LOGO % app, timeout=20) as r: data = r.read()
    except Exception:
        return False
    if not data.startswith(b'\x89PNG') or len(data) < 20000: return False
    with open(os.path.join(out, 'steam_logo.png'), 'wb') as o: o.write(data)
    return True


def main():
    args = [a for a in sys.argv[1:] if a != '--offline']
    if len(args) != 2: sys.exit(__doc__)
    game, out = args; os.makedirs(out, exist_ok=True)
    reich = bool(find(game, 'ffvt3r.exe'))                     # vs the 3rd Reich, else Freedom Force
    got = tiles3(game, out) if reich else tiles(game, out)
    print('art: %d tiles from art.ff' % len(got))
    print('art: GOG key art %s' % ('found' if keyart(game, out) else 'not in this copy'))
    app = 8890 if reich else 8880
    if '--offline' not in sys.argv:
        print('art: Steam logo %s' % ('downloaded' if steam_logo(out, app) else 'not reached'))
        print('art: GOG screenshot %s' % ('downloaded' if store_jpg(out, CARD_SHOT[app], 'card.jpg') else 'not reached'))
        if app in KEYART_HD:
            print('art: GOG Galaxy banner %s' % ('downloaded' if store_jpg(out, KEYART_HD[app], 'keyart-hd.jpg') else 'not reached'))


if __name__ == '__main__':
    main()
