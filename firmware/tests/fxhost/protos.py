# Делает прототипы функций верхнего уровня из .ino, как это делает Arduino IDE перед сборкой
import re, sys
out = []
for path in sys.argv[1:]:
    src = open(path, encoding='utf-8').read().replace('\r', '')
    depth = 0
    lines = src.split('\n')
    # убираем комментарии /* */ грубо
    src2 = re.sub(r'/\*.*?\*/', lambda m: '\n' * m.group(0).count('\n'), src, flags=re.S)
    lines = src2.split('\n')
    cond = []
    for i, line in enumerate(lines):
        s = re.sub(r'//.*', '', line)
        if depth == 0:
            m = re.match(r'^\s*((?:static\s+|inline\s+)*(?:unsigned\s+|signed\s+)?[A-Za-z_][\w:<>]*[\s\*&]+)([A-Za-z_]\w*)\s*\(([^;{]*)\)\s*(\{.*)?$', s)
            if m and m.group(2) not in ('if', 'while', 'for', 'switch', 'return') and not m.group(1).strip().startswith(('return', 'else')):
                # тело на этой или следующей строке
                nxt = s if m.group(4) else (re.sub(r'//.*', '', lines[i + 1]) if i + 1 < len(lines) else '')
                if '{' in s or nxt.strip().startswith('{'):
                    args = re.sub(r'=\s*[^,]+', '', m.group(3))
                    out.append('%s%s(%s);' % (m.group(1), m.group(2), args))
        depth += s.count('{') - s.count('}')
print('\n'.join(dict.fromkeys(out)))
