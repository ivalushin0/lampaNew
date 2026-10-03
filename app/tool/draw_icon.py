#!/usr/bin/env python3
# Иконка приложения в духе Material 3 (вариант «тёмная с сиянием»): адаптивная иконка Android.
#   передний слой  - светящийся плафон-цилиндр с ореолом и подставка (mipmap-*/ic_launcher_foreground.png);
#   фон            - тёмный цвет (values/ic_launcher_background.xml);
#   одноцветный    - силуэт лампы для тематических значков Android 13+ (mipmap-*/ic_launcher_monochrome.png);
#   обычная        - готовая иконка для Android 7 и старше (mipmap-*/ic_launcher.png).
# Запуск из корня репозитория: python app/tool/draw_icon.py   (нужен Pillow: pip install pillow)
import os
from PIL import Image, ImageDraw, ImageFilter

RES = os.path.join(os.path.dirname(__file__), '..', 'android', 'app', 'src', 'main', 'res')
N = 1080                     # холст 108 dp x 10; видимая часть адаптивной иконки - круг ~66 dp в центре
C = N // 2
BACKGROUND = (29, 27, 32)    # тёмная поверхность Material 3
TUBE_W, TUBE_H, TOP_R, BASE_H, BASE_INSET = 300, 480, 70, 70, 20


def lerp(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(len(a)))


def vertical_gradient(stops):
    im = Image.new('RGBA', (N, N))
    px = im.load()
    for y in range(N):
        t = y / (N - 1)
        for i in range(len(stops) - 1):
            if stops[i][0] <= t <= stops[i + 1][0]:
                c = lerp(stops[i][1], stops[i + 1][1], (t - stops[i][0]) / (stops[i + 1][0] - stops[i][0]))
                break
        for x in range(N):
            px[x, y] = c
    return im


def shapes():
    """Маски плафона (скруглённый верх) и подставки."""
    x0 = C - TUBE_W // 2
    y0 = C - (TUBE_H + BASE_H) // 2
    tube = Image.new('L', (N, N), 0)
    d = ImageDraw.Draw(tube)
    d.rounded_rectangle([x0, y0, x0 + TUBE_W, y0 + TUBE_H + TOP_R], radius=TOP_R, fill=255)
    d.rectangle([x0, y0 + TUBE_H, x0 + TUBE_W, y0 + TUBE_H + TOP_R], fill=0)
    base = Image.new('L', (N, N), 0)
    ImageDraw.Draw(base).rounded_rectangle(
        [x0 + BASE_INSET, y0 + TUBE_H, x0 + TUBE_W - BASE_INSET, y0 + TUBE_H + BASE_H], radius=BASE_H // 2, fill=255)
    return tube, base


def foreground():
    tube, base = shapes()
    im = Image.new('RGBA', (N, N), (0, 0, 0, 0))
    glow = Image.new('RGBA', (N, N), (190, 120, 255, 0))
    glow.putalpha(tube.filter(ImageFilter.GaussianBlur(70)).point(lambda v: int(v * 0.9)))
    im = Image.alpha_composite(im, glow)
    body = vertical_gradient([(0, (120, 90, 255, 255)), (0.5, (200, 120, 230, 255)), (0.8, (255, 150, 90, 255)), (1, (255, 220, 140, 255))])
    im.paste(body, (0, 0), tube)
    im.paste((60, 56, 70, 255), (0, 0), base)
    return im


def monochrome():
    tube, base = shapes()
    im = Image.new('RGBA', (N, N), (255, 255, 255, 0))
    alpha = Image.new('L', (N, N), 0)
    alpha.paste(255, (0, 0), tube)
    alpha.paste(255, (0, 0), base)
    # зазор между плафоном и подставкой: в одном цвете они иначе сливаются
    x0, y0 = C - TUBE_W // 2, C - (TUBE_H + BASE_H) // 2
    ImageDraw.Draw(alpha).rectangle([x0, y0 + TUBE_H, x0 + TUBE_W, y0 + TUBE_H + 18], fill=0)
    im.putalpha(alpha)
    return im


def legacy():
    """Готовая иконка: фон + передний слой, скруглённый квадрат по видимой части."""
    full = Image.new('RGBA', (N, N), BACKGROUND + (255,))
    full = Image.alpha_composite(full, foreground())
    s = N * 72 // 108
    o = (N - s) // 2
    full = full.crop((o, o, o + s, o + s))
    mask = Image.new('L', (s, s), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, s - 1, s - 1], radius=int(s * 0.28), fill=255)
    out = Image.new('RGBA', (s, s), (0, 0, 0, 0))
    out.paste(full, (0, 0), mask)
    return out


DENSITIES = {'mdpi': 1, 'hdpi': 1.5, 'xhdpi': 2, 'xxhdpi': 3, 'xxxhdpi': 4}


def main():
    fg, mono, leg = foreground(), monochrome(), legacy()
    for name, k in DENSITIES.items():
        folder = os.path.join(RES, 'mipmap-' + name)
        os.makedirs(folder, exist_ok=True)
        layer = int(108 * k)
        fg.resize((layer, layer), Image.LANCZOS).save(os.path.join(folder, 'ic_launcher_foreground.png'))
        mono.resize((layer, layer), Image.LANCZOS).save(os.path.join(folder, 'ic_launcher_monochrome.png'))
        leg.resize((int(48 * k), int(48 * k)), Image.LANCZOS).save(os.path.join(folder, 'ic_launcher.png'))
    anydpi = os.path.join(RES, 'mipmap-anydpi-v26')
    os.makedirs(anydpi, exist_ok=True)
    with open(os.path.join(anydpi, 'ic_launcher.xml'), 'w', encoding='utf-8', newline='\n') as f:
        f.write('<?xml version="1.0" encoding="utf-8"?>\n'
                '<!-- Адаптивная иконка: рисует app/tool/draw_icon.py -->\n'
                '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
                '    <background android:drawable="@color/ic_launcher_background"/>\n'
                '    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>\n'
                '    <monochrome android:drawable="@mipmap/ic_launcher_monochrome"/>\n'
                '</adaptive-icon>\n')
    with open(os.path.join(RES, 'values', 'ic_launcher_background.xml'), 'w', encoding='utf-8', newline='\n') as f:
        f.write('<?xml version="1.0" encoding="utf-8"?>\n<resources>\n'
                '    <color name="ic_launcher_background">#%02X%02X%02X</color>\n</resources>\n' % BACKGROUND)


if __name__ == '__main__':
    main()
