#!/bin/bash
# Optimiza los vídeos de NOOVA Designs.
#   - Reencoda a 720p (portrait 720x1280 / landscape 1280x720)
#   - CRF 28-29, sin pista de audio (ninguno tiene), +faststart para streaming
#   - Cap a 30 fps solo si el original va por encima
#   - Es idempotente: si un vídeo ya está optimizado, lo salta
#   - Mueve a _borradores/ los vídeos que no referencia ninguna página
set -u
cd "$(dirname "$0")/.." || exit 1

mkdir -p _originales_video _borradores

# OJO: los nombres llevan espacios. Se leen línea a línea; un `for f in $LISTA`
# partiría "Tienda de Ropa.mp4" en tres trozos.
USADOS="Bano.mp4
Bano1.mp4
Cocina.mp4
Comedor.mp4
Gimnasio.mp4
Gym.mp4
Nina.mp4
Sala.mp4
Sala2.mp4
Tienda de Ropa.mp4
Vestier.mp4
entrada espacio interior3.mp4
iluminacion y controles.mp4
luxury_loop.mp4
piscina2.mp4
techo_tv.mp4
techo_tv2.mp4"

NO_USADOS="Video sala pixel seg17 .mp4
scene_lower_01.mp4"

printf "%-40s %9s %9s %8s\n" "VIDEO" "ANTES" "DESPUES" "AHORRO"
printf -- "------------------------------------------------------------------------\n"

tot_a=0; tot_d=0

procesar() {
    f="$1"
    src="assets/video/$f"
    [ -f "$src" ] || { printf "%-40s (no existe)\n" "$f"; return; }

    cp -n "$src" "_originales_video/$f" 2>/dev/null
    respaldo="_originales_video/$f"
    a=$(stat -f%z "$src")

    # ya optimizado antes -> no volver a tocarlo
    if [ -f "$respaldo" ] && [ "$(stat -f%z "$respaldo")" -gt 0 ] \
       && [ "$a" -lt $(( $(stat -f%z "$respaldo") * 60 / 100 )) ]; then
        printf "%-40s %8.1fMB      ya optimizado\n" "$f" "$(echo "scale=2;$a/1048576"|bc)"
        tot_a=$((tot_a+a)); tot_d=$((tot_d+a)); return
    fi

    dims=$(ffprobe -v error -select_streams v:0 -show_entries stream=width,height -of csv=p=0:s=x "$src" 2>/dev/null | head -1 | tr -d '\r')
    w=$(printf '%s' "$dims" | cut -dx -f1 | tr -cd '0-9')
    h=$(printf '%s' "$dims" | cut -dx -f2 | tr -cd '0-9')
    # algunos contenedores devuelven "1280x720x": hay que quedarse solo con los dígitos
    if [ -z "$w" ] || [ -z "$h" ]; then
        printf "%-40s no se pudo leer la resolución (%s)\n" "$f" "$dims"; return
    fi
    fps=$(ffprobe -v error -select_streams v:0 -show_entries stream=r_frame_rate -of csv=p=0 "$src" 2>/dev/null | head -1 | tr -d '\r')

    if [ "$h" -gt "$w" ]; then vf="scale=720:1280"; crf=28; else vf="scale=1280:720"; crf=29; fi

    # bash 3.2 de macOS no admite expandir un array vacío con set -u: variable simple
    fpsarg=""
    case "$fps" in
        60/1|50/1|120/1|60000/1001|50000/1001) fpsarg="-r 30" ;;
    esac

    # -nostdin es OBLIGATORIO: sin él ffmpeg se come los bytes del stdin del bucle
    # y el bucle `while read` empieza a leer nombres de archivo truncados.
    if ! ffmpeg -nostdin -v error -y -i "$src" -c:v libx264 -crf $crf -preset slow $fpsarg \
            -vf "$vf" -pix_fmt yuv420p -profile:v high -level 4.0 -an \
            -movflags +faststart /tmp/noova_enc.mp4; then
        printf "%-40s FALLO al codificar\n" "$f"; return
    fi

    d=$(stat -f%z /tmp/noova_enc.mp4)
    if [ "$d" -lt "$a" ]; then mv /tmp/noova_enc.mp4 "$src"; else rm -f /tmp/noova_enc.mp4; d=$a; fi

    tot_a=$((tot_a+a)); tot_d=$((tot_d+d))
    printf "%-40s %7.1fMB %8.1fMB %7d%%\n" "$f" \
        "$(echo "scale=2;$a/1048576"|bc)" "$(echo "scale=2;$d/1048576"|bc)" \
        "$(echo "100-100*$d/$a"|bc)"
}

printf '%s\n' "$USADOS" | while IFS= read -r f; do
    [ -n "$f" ] && procesar "$f"
done

printf '%s\n' "$NO_USADOS" | while IFS= read -r f; do
    if [ -n "$f" ] && [ -f "assets/video/$f" ]; then
        mv "assets/video/$f" "_borradores/$f"
        printf "%-40s -> movido a _borradores (sin usar)\n" "$f"
    fi
done

printf -- "------------------------------------------------------------------------\n"
echo "=== assets/video ahora ==="
du -sh assets/video
echo "respaldos originales: $(du -sh _originales_video | cut -f1)"
echo "LISTO"
