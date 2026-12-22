"""Contraste local del encuadre inicial. Recibe referencia, PNG anterior y PNG actual."""
import argparse
import base64
import io
from pathlib import Path
from PIL import Image, ImageChops, ImageCms, ImageStat


def read(path):
    with Image.open(path) as src:
        if src.width * 982 != src.height * 1512:
            raise ValueError(f'Proporción inesperada en {path}')
        profile = src.info.get('icc_profile')
        image = src.convert('RGB')
        if profile:
            image = ImageCms.profileToProfile(image, ImageCms.ImageCmsProfile(io.BytesIO(profile)),
                                              ImageCms.createProfile('sRGB'), outputMode='RGB')
        return image.resize((1512, 982), Image.Resampling.LANCZOS)


def compare(reference, candidate):
    # Excluir bandas con el HUD. La marca roja central queda dentro de la medición.
    diff = ImageChops.difference(reference, candidate)
    return [sum(ImageStat.Stat(area).mean) / 3 for area in
            (diff.crop((196, 162, 1316, 770)), diff)]


def report(out, paths, errors):
    # No se necesitan servidores ni permisos de lectura entre carpetas en Safari.
    images = ['data:image/png;base64,' + base64.b64encode(p.read_bytes()).decode() for p in paths]
    html = """<!doctype html><html lang="es"><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>El último otoño · Comparación de inicio</title>
<style>
*{box-sizing:border-box}body{background:#0b141e;color:#ddeaf3;font:16px/1.5 system-ui;margin:0 auto;
max-width:min(1460px,130vh);padding:1rem}h1{font:500 clamp(20px,3vw,34px) Georgia;margin:.4rem 0}
p{margin:.5rem 0;color:#a8bed0}section{display:flex;align-items:center;justify-content:space-between;gap:12px;flex-wrap:wrap}
select{font:inherit;background:#173248;color:white;border:1px solid #618093;padding:.3em;border-radius:6px}
figure{margin:.8rem 0;position:relative;overflow:hidden;--split:50%}img{width:100%;display:block}
#game,img.old{position:absolute;inset:0}#game{clip-path:inset(0 calc(100% - var(--split)) 0 0)}
i{position:absolute;inset:0 auto 0 var(--split);width:2px;background:#ffe4a3;pointer-events:none}
input{width:100%;accent-color:#ffe4a3;margin:0;cursor:ew-resize}small{color:#9db6c7}
figure{touch-action:pan-y;cursor:ew-resize;user-select:none}img{pointer-events:none}
</style><section><h1>El último otoño · 07:00</h1>
<label>Editor <select id="edition"><option>0.14.0</option><option>0.13.0</option></select></label></section>
<p>Arrastra la línea para comparar el juego a la izquierda con FrostEditor a la derecha.</p>
<figure><img alt="FrostEditor 0.14.0" src="NEW_IMAGE"><img alt="FrostEditor 0.13.0" class="old" src="OLD_IMAGE" style="visibility:hidden">
<img id="game" alt="Frostpunk, día 1" src="GAME_IMAGE"><i></i></figure>
<input id="position" aria-label="Porción visible de la referencia" type="range" min="0" max="100" step="0.1" value="50">
<section><b>Frostpunk 1.6.1</b><b>FrostEditor</b></section>
<p>El error medio absoluto por canal en la zona central pasó de OLD_SCORE a NEW_SCORE sobre 255.</p>
<small>Ambas versiones se comparan con la misma captura del juego en sRGB. La zona central excluye los paneles superior e inferior. La señal roja sigue visible. Esta medida solo describe la cámara de inicio.</small>
<script>
const panel=document.querySelector('figure'),slider=document.querySelector('#position'),edition=document.querySelector('#edition');
const show=()=>panel.style.setProperty('--split',slider.value+'%');
slider.oninput=show;
edition.onchange=()=>document.querySelector('.old').style.visibility=edition.selectedIndex?'visible':'hidden';
function move(e){const rect=panel.getBoundingClientRect();slider.value=100*(e.clientX-rect.left)/rect.width;show()}
panel.onpointerdown=e=>{panel.setPointerCapture(e.pointerId);move(e)};
panel.onpointermove=e=>{if(panel.hasPointerCapture(e.pointerId))move(e)};
show();edition.onchange();
</script></html>"""
    for name, value in zip(('OLD_SCORE', 'NEW_SCORE'), errors):
        html = html.replace(name, f'{value[0]:.2f}'.replace('.', ','))
    for name, value in zip(('GAME_IMAGE', 'OLD_IMAGE', 'NEW_IMAGE'), images):
        html = html.replace(name, value)
    out.write_text(html, encoding='utf-8')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('images', type=Path, nargs=3)
    parser.add_argument('--html', type=Path)
    args = parser.parse_args()
    ref, old, new = map(read, args.images)
    errors = [compare(ref, im) for im in (old, new)]
    for path, (center, full) in zip(args.images[1:], errors):
        print(path, f'centro {center:.4f}, cuadro completo {full:.4f}')
    if args.html:
        report(args.html, args.images, errors)
