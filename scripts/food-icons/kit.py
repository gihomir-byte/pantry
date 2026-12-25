"""재료 그림을 그리는 공통 도구예요.

규칙(사용자 결정 2026-12-25)
- 96x96 칸, 바탕색 없음, 테두리 선 없음.
- 한 가지 색을 세 단계로: 밝은 곳은 왼쪽 위, 어두운 곳은 오른쪽 아래.
- 목록에서는 40px 로 보여요. 작게 봐도 무엇인지 알 수 있게 크고 단순하게 그려요.
"""
import math, os

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'icons', 'food')
DRAWN = []
_n = 0


def save(name, *parts):
    """그림 하나를 icons/food/이름.svg 로 저장해요."""
    global _n
    _n = 0
    body = ''.join(parts)
    with open(os.path.join(OUT, name + '.svg'), 'w') as f:
        f.write('<svg xmlns="http://www.w3.org/2000/svg" width="96" height="96" viewBox="0 0 96 96">' + body + '</svg>\n')
    DRAWN.append(name)


def n(v):
    return f'{v:.1f}'.rstrip('0').rstrip('.')


# ---- 모양(path) ----
def el(x, y, rx, ry=None):
    ry = rx if ry is None else ry
    return f'M{n(x-rx)} {n(y)}a{n(rx)} {n(ry)} 0 1 1 {n(2*rx)} 0a{n(rx)} {n(ry)} 0 1 1 {n(-2*rx)} 0Z'


def rr(x, y, w, h, r=4):
    return f'M{n(x+r)} {n(y)}h{n(w-2*r)}a{n(r)} {n(r)} 0 0 1 {n(r)} {n(r)}v{n(h-2*r)}a{n(r)} {n(r)} 0 0 1 {n(-r)} {n(r)}h{n(2*r-w)}a{n(r)} {n(r)} 0 0 1 {n(-r)} {n(-r)}v{n(2*r-h)}a{n(r)} {n(r)} 0 0 1 {n(r)} {n(-r)}Z'


# ---- 칠하기 ----
def F(d, c):
    return f'<path d="{d}" fill="{c}"/>'


def L(d, c, w=3):
    return f'<path d="{d}" fill="none" stroke="{c}" stroke-width="{n(w)}" stroke-linecap="round" stroke-linejoin="round"/>'


def clip(d, inner):
    global _n
    _n += 1
    return f'<clipPath id="c{_n}"><path d="{d}"/></clipPath><g clip-path="url(#c{_n})">{inner}</g>'


def S(d, base, dark, inner='', dx=-4, dy=-3):
    """모양을 칠하고 오른쪽 아래를 어둡게 해요. inner 는 모양 안쪽에만 보여요."""
    return F(d, dark) + clip(d, f'<path d="{d}" transform="translate({dx} {dy})" fill="{base}"/>' + inner)


def H(x, y, rx, ry, r, c):
    """반짝이는 밝은 점"""
    return f'<ellipse cx="{n(x)}" cy="{n(y)}" rx="{n(rx)}" ry="{n(ry)}" transform="rotate({n(r)} {n(x)} {n(y)})" fill="{c}"/>'


def G(t, *parts):
    return f'<g transform="{t}">' + ''.join(parts) + '</g>'


def R(a, *parts):
    return G(f'rotate({n(a)} 48 48)', *parts)


def dots(pts, r, c):
    return ''.join(F(el(x, y, r), c) for x, y in pts)


# ---- 자주 쓰는 모양 ----
def leaf(x, y, l, w, r, base, dark, vein=None):
    """(x, y)에서 r도 방향으로 자란 잎"""
    half = f'M0 0C{n(w)} {n(-l*.25)} {n(w)} {n(-l*.75)} 0 {n(-l)}'
    d = half + f'C{n(-w)} {n(-l*.75)} {n(-w)} {n(-l*.25)} 0 0Z'
    v = L(f'M0 {n(-l*.08)}V{n(-l*.8)}', vein, max(1.6, w * .13)) if vein else ''
    return G(f'translate({n(x)} {n(y)}) rotate({n(r)})', F(d, base), F(half + 'Z', dark), v)


def bowl(food, color='#F3F5F8', dark='#C9D2DC', stripe=None, y=48):
    """앞에서 본 그릇. food 는 그릇 위로 보이는 음식이에요."""
    d = f'M8 {y}H88C88 {y+22} 74 {y+38} 60 {y+38}H36C22 {y+38} 8 {y+22} 8 {y}Z'
    s = L(f'M4 {y+9}H92', stripe, 5) if stripe else ''
    return food + S(d, color, dark, s, dx=-7, dy=-4)


def fish(body, belly, dark, extra='', fin=None, eye='#22303C'):
    """왼쪽을 보는 생선"""
    fin = fin or dark
    d = 'M5 50C14 32 34 25 52 30C62 33 70 40 76 46L91 32C93 31 94 33 93 35C89 44 89 54 93 63C94 65 93 67 91 66L76 54C68 63 54 70 40 69C23 68 11 60 5 50Z'
    return (F('M38 30C44 19 54 18 62 22C58 26 58 31 60 36Z', fin) + F('M42 66C44 74 50 78 56 77C55 73 56 68 58 64Z', fin)
            + F(d, body) + clip(d, F('M0 56C20 60 44 62 78 50L96 80H0Z', belly) + extra
            + F('M76 40L96 24V74L76 60C80 54 80 46 76 40Z', fin))
            + L('M29 37C34 45 34 55 29 63', dark, 2.6) + F(el(18, 46, 3.6), '#fff') + F(el(17.4, 46, 2.2), eye))


def bottle(body, dark, cap, capd, label=None, mark='', neck=16, top=6, w=36, shoulder=34):
    """양념병. neck 은 목 너비, w 는 몸 너비예요."""
    a, b = 48 - neck / 2, 48 + neck / 2
    l, r = 48 - w / 2, 48 + w / 2
    d = f'M{n(a)} {top+8}H{n(b)}V{shoulder-10}C{n(b)} {shoulder-3} {n(r)} {shoulder} {n(r)} {shoulder+12}V84a7 7 0 0 1-7 7H{n(l+7)}a7 7 0 0 1-7-7V{shoulder+12}C{n(l)} {shoulder} {n(a)} {shoulder-3} {n(a)} {shoulder-10}Z'
    lab = (F(f'M{n(l)} 50H{n(r)}V80H{n(l)}Z', label)) if label else ''
    return S(d, body, dark, lab, dx=-5, dy=0) + S(rr(a - 2, top, neck + 4, 12, 3), cap, capd, dx=-4, dy=0) + mark


def squeeze(body, dark, cap, capd, mark='', hl=None):
    """짜서 쓰는 소스 통"""
    d = 'M34 30H62C70 32 72 40 72 48V82a8 8 0 0 1-8 8H32a8 8 0 0 1-8-8V48C24 40 26 32 34 30Z'
    return (S('M44 5h8l3 15H41Z', cap, capd, dx=-3, dy=0) + S(rr(33, 18, 30, 14, 3), cap, capd, dx=-5, dy=0)
            + S(d, body, dark, dx=-6, dy=-2) + (L('M31 46V60', hl, 4) if hl else '') + mark)


def jar(body, dark, lid, lidd, inner='', label=''):
    d = rr(20, 28, 56, 62, 11)
    return S(d, body, dark, inner, dx=-6, dy=-3) + label + S(rr(23, 12, 50, 18, 5), lid, lidd, dx=-6, dy=-2)


def pouch(body, dark, mark='', top='#fff'):
    d = 'M22 12H74L78 84a6 6 0 0 1-6 6H24a6 6 0 0 1-6-6Z'
    return S(d, body, dark, F('M10 10H90V22H10Z', top), dx=-6, dy=-3) + mark


def carton(face, side, roof, roofd, cap, wave=None, waved=None, mark=''):
    """우유갑"""
    a = 'M20 36H58V90H24a4 4 0 0 1-4-4Z'
    b = 'M58 36 77 31V81a4 4 0 0 1-3 3.900L58 90Z'
    w = (F('M20 66c7-6 12-6 19 0s12 6 19 0V90H24a4 4 0 0 1-4-4Z', wave) + F('M58 66c6-6 12-9 19-7V81a4 4 0 0 1-3 3.900L58 90Z', waved)) if wave else ''
    return (F(a, face) + F(b, side) + F('M30 17H64L58 36H20Z', roof) + F('M64 17 77 31 58 36Z', roofd)
            + F(rr(29, 6, 36, 12, 2.5), roofd) + F(rr(29, 6, 36, 5, 2.5), cap) + w + mark)


def glass(liquid, dark, level=32, extra=''):
    d = 'M20 14H76L70 84a7 7 0 0 1-7 6H33a7 7 0 0 1-7-6Z'
    return S(d, '#E3EEF6', '#C3D5E3', F(f'M0 {level}H96V84H0Z', dark) + F(f'M0 {level}H64L60 84H0Z', liquid), dx=-6, dy=0) + L('M31 42L34 74', '#fff', 3.4).replace('/>', ' opacity=".55"/>') + extra
