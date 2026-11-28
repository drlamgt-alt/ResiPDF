#!/usr/bin/env python3
"""Arma las capturas para el App Store: fondo de color, titular y la captura del iPad encima.

Uso: python3 scripts/tienda.py capturas tienda
Tamaño de salida: 2064 x 2752 (iPad 13", el que pide App Store Connect).
"""
import os
import sys

from PIL import Image, ImageDraw, ImageFilter, ImageFont

W, H = 2064, 2752

# (captura, titular, subtítulo, color de arriba, color de abajo)
SLIDES = [
    ("1-editor-ipad-pro", "Subraya con colores\nque significan algo",
     "7 colores: idea, pregunta de examen, memorizar…", (76, 92, 220), (120, 78, 205)),
    ("13-leyenda-7-colores", "Un patrón pensado\npara residentes",
     "Cada color te dice qué hacer al repasar", (52, 120, 200), (76, 92, 220)),
    ("16-tarjetas", "Tus marcas se vuelven\ntarjetas de repaso",
     "Repaso espaciado: la app te dice qué estudiar hoy", (120, 78, 205), (196, 70, 130)),
    ("11-guia-de-estudio", "Guía de estudio\nque se arma sola",
     "Tus marcas ordenadas por tema del índice", (36, 140, 120), (52, 120, 200)),
    ("10-mis-cuadernos", "Racha, estadísticas\ny temas débiles",
     "Todo tu estudio en un vistazo", (214, 120, 40), (196, 70, 130)),
    ("8-cuaderno", "Cuaderno junto\nal libro",
     "Cornell, caso clínico, preguntas y respuestas", (47, 59, 76), (76, 92, 220)),
    ("14-modo-noche", "Modo noche para\nlas guardias",
     "Páginas oscuras, tus colores intactos", (20, 24, 40), (60, 50, 110)),
]


def font(size, bold=True):
    candidates = [
        "/System/Library/Fonts/Supplemental/Arial Bold.ttf" if bold else "/System/Library/Fonts/Supplemental/Arial.ttf",
        "/Library/Fonts/Arial Bold.ttf" if bold else "/Library/Fonts/Arial.ttf",
        "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf" if bold else "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
    ]
    for path in candidates:
        if os.path.exists(path):
            return ImageFont.truetype(path, size)
    return ImageFont.load_default()


def gradient(top, bottom):
    column = Image.new("RGB", (1, H))
    for y in range(H):
        t = y / (H - 1)
        column.putpixel((0, y), tuple(int(top[i] + (bottom[i] - top[i]) * t) for i in range(3)))
    return column.resize((W, H))


def rounded(img, radius):
    mask = Image.new("L", img.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, img.size[0], img.size[1]], radius, fill=255)
    out = Image.new("RGBA", img.size)
    out.paste(img, (0, 0), mask)
    return out


def slide(src, title, subtitle, top, bottom):
    bg = gradient(top, bottom).convert("RGBA")
    draw = ImageDraw.Draw(bg)

    f_title = font(128)
    f_sub = font(60, bold=False)
    y = 150
    for line in title.split("\n"):
        w = draw.textlength(line, font=f_title)
        draw.text(((W - w) / 2, y), line, font=f_title, fill="white")
        y += 150
    w = draw.textlength(subtitle, font=f_sub)
    draw.text(((W - w) / 2, y + 30), subtitle, font=f_sub, fill=(255, 255, 255, 215))

    shot = Image.open(src).convert("RGB")
    target_w = int(W * 0.80)
    scale = target_w / shot.width
    shot = shot.resize((target_w, int(shot.height * scale)), Image.LANCZOS)
    frame = rounded(shot, 56)

    top_y = y + 200
    # Sombra suave
    shadow = Image.new("RGBA", (frame.width + 160, frame.height + 160), (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle([80, 80, 80 + frame.width, 80 + frame.height], 56, fill=(0, 0, 0, 110))
    shadow = shadow.filter(ImageFilter.GaussianBlur(40))
    x = (W - frame.width) // 2
    bg.alpha_composite(shadow, (x - 80, top_y - 60))
    # Bisel del iPad
    bezel = Image.new("RGBA", (frame.width + 36, frame.height + 36), (0, 0, 0, 0))
    ImageDraw.Draw(bezel).rounded_rectangle([0, 0, bezel.width - 1, bezel.height - 1], 72, fill=(18, 18, 22, 255))
    bg.alpha_composite(bezel, (x - 18, top_y - 18))
    bg.alpha_composite(frame, (x, top_y))
    return bg.convert("RGB")


def main():
    src_dir, out_dir = sys.argv[1], sys.argv[2]
    os.makedirs(out_dir, exist_ok=True)
    n = 0
    for name, title, subtitle, top, bottom in SLIDES:
        src = os.path.join(src_dir, name + ".png")
        if not os.path.exists(src):
            print("Falta", src)
            continue
        n += 1
        out = os.path.join(out_dir, f"tienda-{n}-{name.split('-', 1)[1]}.png")
        slide(src, title, subtitle, top, bottom).save(out, optimize=True)
        print("Lista", out)


if __name__ == "__main__":
    main()
