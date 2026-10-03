#!/usr/bin/env python3
"""Генерирует lib/core/effect_catalog.dart из реестра эффектов в прошивке (Constants.h).
Запуск из корня репозитория: python3 app/tool/gen_catalog.py"""
import re, io
SRC = 'firmware/gunner47_v2.87in1/Constants.h'
OUT = 'app/lib/core/effect_catalog.dart'

# В названиях прошивки часть кириллических букв заменена похожими латинскими - возвращаем кириллицу.
LAT = {'a':'а','c':'с','e':'е','o':'о','p':'р','x':'х','y':'у','B':'В','C':'С','E':'Е','H':'Н','K':'К','M':'М','O':'О','P':'Р','T':'Т','3':'З'}
def fix(word):
    if word == 'c': return 'с'
    if word == 'co': return 'со'
    if not re.search('[А-Яа-яЁё]', word) and not re.match(r'^3[А-Яа-яa-z]', word):
        return word
    return ''.join(LAT.get(ch, ch) for ch in word)

text = open(SRC, encoding='utf8').read()
entries = re.findall(r'String\("(\d+)\. ([^,]+),(\d+),(\d+),(\d+),(\d+),(\d);"\)', text)
assert len(entries) == 93, len(entries)

# Категории (по номерам эффектов прошивки)
def cat(i):
    if i in (0, 1, 2): return 'color'
    if i in (85, 86, 87, 89, 90): return 'calm'
    if i in (18,19,39,40,41,42,43,44,45,46,61,62,10): return 'fire'
    if i in (37,47,48,49,73,74,75,76,77,78,11,20,69): return 'weather'
    if i in (3,4,5,6,7,8,9,21,32,33,34,35,36,28,31,66,67,68,30,29,16,17): return 'smooth'
    if i in (50,51,52,53,71): return 'pulse'
    if i in (12,13,14,15,22,23,24,25,26,27,54,55,56,57,58,59,60,63,64,65,79,80,81,82,83,84,88,38,70,72): return 'motion'
    return 'other'

lines = ["// СГЕНЕРИРОВАНО app/tool/gen_catalog.py из firmware/gunner47_v2.87in1/Constants.h. Не править вручную.",
         "import 'effect_info.dart';", "", "const List<EffectInfo> effectCatalog = ["]
for n, name, smin, smax, cmin, cmax, color in entries:
    n = int(n)
    nm = ' '.join(fix(w) for w in name.split(' '))
    lines.append("  EffectInfo(%d, '%s', %s, %s, %s, %s, %s, EffectCategory.%s)," % (
        n, nm.replace("'", "\\'"), smin, smax, cmin, cmax, 'true' if color == '1' else 'false', cat(n)))
lines.append("];")
open(OUT, 'w', encoding='utf8').write('\n'.join(lines) + '\n')
print(len(entries), 'эффектов')
