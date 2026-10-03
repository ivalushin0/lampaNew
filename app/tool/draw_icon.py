#!/usr/bin/env python3
# Рисует иконку лампы-цилиндра (PNG без зависимостей): python3 app/tool/draw_icon.py <размер> <файл>
import zlib, struct, math, sys
# Иконка лампы-цилиндра: матовый плафон со светом снизу (огонь), тёмная подставка, мягкое свечение вокруг.
S=int(sys.argv[1]) if len(sys.argv)>1 else 144
out=sys.argv[2] if len(sys.argv)>2 else 'lamp-icon.png'
k=S/144
tw, th = 58*k, 104*k                 # плафон
bx0, bx1 = 72*k-tw/2, 72*k+tw/2
ty0 = 14*k; ty1 = ty0+th
bh = 12*k                            # подставка
def lerp(a,b,t): return a+(b-a)*t
pix=bytearray()
for y in range(S):
    pix.append(0)
    for x in range(S):
        R=G=B=A=0.0
        fx=x+0.5; fy=y+0.5
        # свечение вокруг плафона
        dx=max(bx0-fx,0,fx-bx1); dy=max(ty0-fy,0,fy-ty1)
        d=math.hypot(dx,dy)
        if d>0:
            g=max(0,1-d/(18*k))**2*0.55
            R,G,B,A=255,120,190,g
        # плафон со скруглённым верхом
        inside = bx0<=fx<=bx1 and ty0<=fy<=ty1
        rr=9*k
        if inside and fy<ty0+rr:
            cxr = bx0+rr if fx<bx0+rr else (bx1-rr if fx>bx1-rr else None)
            if cxr is not None:
                dc=math.hypot(fx-cxr, fy-(ty0+rr))-rr
                if dc>0:
                    inside=False
                    g=max(0,1-dc/(18*k))**2*0.55          # свечение и в скруглённых углах
                    R,G,B,A=255,120,190,g
        if inside:
            u=(fx-bx0)/tw                      # 0..1 по ширине
            v=(fy-ty0)/th                      # 0 сверху .. 1 снизу
            shade=math.sin(u*math.pi)**0.6     # цилиндр темнеет к краям
            # фиолетово-синий верх, тёплый пламенный низ
            fire=max(0,(v-0.45)/0.55)**1.4
            core=math.exp(-((u-0.5)/0.22)**2)*fire
            r=lerp(110,255,fire)+60*core
            gg=lerp(40,90,fire)+150*core
            b=lerp(230,200,fire)+90*core
            haze=0.08                          # матовое стекло
            R=min(255,(r*shade)+255*haze); G=min(255,(gg*shade)+255*haze); B=min(255,(b*shade)+255*haze); A=1.0
        # подставка
        if bx0+2*k<=fx<=bx1-2*k and ty1<=fy<=ty1+bh:
            t=(fy-ty1)/bh
            R,G,B=lerp(120,40,t),lerp(70,36,t),lerp(140,48,t); A=1.0
            if fy>ty1+bh-3*k and (fx<bx0+5*k or fx>bx1-5*k):  # скругление низа
                cx=bx0+5*k if fx<bx0+5*k else bx1-5*k
                if math.hypot(fx-cx, fy-(ty1+bh-3*k))>3*k: A=0
        pix+=bytes([int(max(0,min(255,R))),int(max(0,min(255,G))),int(max(0,min(255,B))),int(max(0,min(255,A*255)))])
def chunk(t,d): return struct.pack('>I',len(d))+t+d+struct.pack('>I',zlib.crc32(t+d)&0xffffffff)
png=b'\x89PNG\r\n\x1a\n'+chunk(b'IHDR',struct.pack('>IIBBBBB',S,S,8,6,0,0,0))+chunk(b'IDAT',zlib.compress(bytes(pix),9))+chunk(b'IEND',b'')
open(out,'wb').write(png)
