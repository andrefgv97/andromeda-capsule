import * as formato from "../comun/formato.ts";
import { idiomaActual, t } from "./idioma.ts";
import { direccionDe, type Entrada, type RaizCompartida } from "./servidor.ts";

interface Datos {
  capsula: string;
  direccion: string;
  camino: string[];
  soloLectura: boolean;
  raices: RaizCompartida[];
  entradas: Entrada[];
}

const h = (texto: string) => texto.replace(/[&<>"']/g, (x) => `&#${x.charCodeAt(0)};`);

/** La página que se abre dentro de la cápsula, en su navegador, para mover archivos. Se sostiene sola: sin red. */
export function paginaCarpeta(d: Datos): string {
  const enInicio = d.camino.length === 0;
  const puedeSubir = !enInicio && !d.soloLectura;
  const nombre = enInicio ? t("Carga", "Cargo") : d.camino.at(-1)!;
  const migas = [`<a href="/">${h(t("Carga", "Cargo"))}</a>`]
    .concat(d.camino.map((x, i) => (i === d.camino.length - 1
      ? `<span aria-current="page">${h(x)}</span>`
      : `<a href="${direccionDe(d.camino.slice(0, i + 1))}/">${h(x)}</a>`)))
    .join('<span class="barra" aria-hidden="true">/</span>');
  const fecha = new Intl.DateTimeFormat(idiomaActual() === "es" ? "es-MX" : "en-US", { dateStyle: "medium", timeStyle: "short" });

  const filas = enInicio
    ? d.raices.map((r) => fila(`${direccionDe([r.nombre])}/`, r.nombre, true,
        r.soloLectura ? t("Carpeta de la computadora, solo lectura", "Folder on the computer, read-only") : t("Se puede leer y escribir", "Can read and write"), false))
    : d.entradas.map((e) => {
        const carpeta = e.datos.isDirectory();
        const detalle = (carpeta ? t("Carpeta", "Folder") : formato.bytes(e.datos.size)) + " · " + fecha.format(e.datos.mtime);
        return fila(`${encodeURIComponent(e.nombre)}${carpeta ? "/" : ""}`, e.nombre, carpeta, detalle, puedeSubir);
      });

  return `<!DOCTYPE html>
<html lang="${idiomaActual()}">
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${h(nombre)} · ${h(d.capsula)}</title>
<style>
:root { color-scheme: dark; --texto:#eae6d8; --suave:#a9b3ad; --ambar:#ffb23e; --verde:#7df2a6; --rojo:#ff7566 }
* { box-sizing: border-box }
body { margin:0; min-height:100vh; padding:28px 16px 60px; color:var(--texto); font:16px/1.5 "IBM Plex Sans","Noto Sans",Cantarell,Ubuntu,"Segoe UI",sans-serif;
  background: repeating-linear-gradient(0deg,rgba(0,0,0,.16) 0 1px,transparent 1px 3px), radial-gradient(1200px 700px at 50% -10%,#1b2c30,#0c1214 70%) fixed }
main { max-width:820px; margin:0 auto; border-radius:16px; padding:26px 26px 20px; border:1px solid #55635e; border-bottom-color:#1a2220;
  background: repeating-linear-gradient(93deg,rgba(255,255,255,.018) 0 1px,transparent 1px 4px), linear-gradient(#45534e,#333f3b); box-shadow:0 18px 50px rgba(0,0,0,.5), inset 0 1px rgba(255,255,255,.12) }
h1 { margin:0; font:800 32px/1.1 Futura,"Jost","Century Gothic","League Spartan",sans-serif; letter-spacing:.01em; overflow-wrap:anywhere }
.sobre { margin:0 0 4px; color:var(--suave) }
nav { display:flex; flex-wrap:wrap; gap:6px; margin:14px 0 18px }
nav .barra { color:var(--suave) }
a { color:var(--ambar); text-underline-offset:3px }
a:focus-visible, button:focus-visible, input:focus-visible + label { outline:3px solid var(--verde); outline-offset:2px; border-radius:6px }
ul { list-style:none; margin:0; padding:6px; border-radius:12px; background:rgba(8,13,14,.62); box-shadow:inset 0 2px 6px rgba(0,0,0,.5) }
li { display:flex; align-items:center; gap:14px; padding:4px 10px; border-radius:8px }
li + li { border-top:1px solid rgba(255,255,255,.06) }
li:hover { background:rgba(255,255,255,.05) }
li > a { flex:1; min-width:0; padding:9px 0; color:var(--texto); text-decoration:none; overflow-wrap:anywhere }
li > a:hover b { text-decoration:underline }
li b { font-weight:600 }
li small { display:block; color:var(--suave) }
svg { flex:none }
.vacia { padding:22px; color:var(--suave); text-align:center }
button, .boton { font:600 15px/1 inherit; min-height:44px; padding:0 16px; display:inline-flex; align-items:center; border-radius:9px; border:1px solid #0b0f10; cursor:pointer;
  color:var(--texto); background:linear-gradient(#3b4347,#23292c); box-shadow:inset 0 1px rgba(255,255,255,.18) }
.soltar { margin:0 0 18px; padding:20px; border-radius:12px; border:2px dashed #7d8f88; display:flex; flex-wrap:wrap; align-items:center; gap:14px; justify-content:space-between }
.soltar.encima { border-color:var(--verde); background:rgba(125,242,166,.08) }
.soltar p { margin:0 }
.boton.fuerte { color:#1d1406; background:linear-gradient(#ffc566,#f09a1c); }
input[type=file] { position:absolute; width:1px; height:1px; opacity:0 }
#envio { color:var(--verde); min-height:1.5em; margin:0 0 10px }
#envio.mal { color:var(--rojo) }
details { margin-top:20px; color:var(--suave) }
summary { cursor:pointer; padding:8px 0; color:var(--texto) }
code { color:var(--verde); background:rgba(0,0,0,.45); padding:2px 7px; border-radius:6px; overflow-wrap:anywhere }
@media (max-width:560px) { main { padding:20px 14px } }
</style>
<main>
<p class="sobre">Andromeda Capsule · ${h(d.capsula)}</p>
<h1>${h(nombre)}</h1>
${enInicio ? "" : `<nav aria-label="${h(t("Ruta", "Path"))}">${migas}</nav>`}
${puedeSubir ? `<div class="soltar" id="soltar"><p>${h(t("Arrastra archivos aquí para mandarlos a la computadora.", "Drag files here to send them to the computer."))}</p>
<div><input type="file" id="archivos" multiple><label class="boton fuerte" for="archivos">${h(t("Elegir archivos", "Choose files"))}</label></div></div>
<p id="envio" role="status"></p>` : enInicio ? `<p>${h(t("Abre una carpeta para bajar o mandar archivos.", "Open a folder to download or send files."))}</p>` : ""}
${filas.length > 0 ? `<ul>${filas.join("")}</ul>` : `<ul><li class="vacia">${h(t("No hay nada aquí todavía.", "There's nothing here yet."))}</li></ul>`}
<details><summary>${h(t("Abrirla como carpeta", "Open it as a folder"))}</summary>
<p>${h(t("Escribe esto en la barra de direcciones de tu administrador de archivos:", "Type this in your file manager's address bar:"))}</p>
<p>KDE (Dolphin): <code>webdav://${h(d.direccion)}/</code></p>
<p>GNOME (${h(t("Archivos", "Files"))}): <code>dav://${h(d.direccion)}/</code></p></details>
</main>
${puedeSubir ? `<script>
const textos = ${JSON.stringify({
    enviando: t("Enviando", "Sending"),
    listo: t("Llegó todo.", "Everything arrived."),
    mal: t("No se pudo mandar", "Couldn't send"),
    borrar: t("¿Borrar", "Delete"),
  }).replace(/</g, "\\u003c")};
const zona = document.getElementById("soltar"), aviso = document.getElementById("envio");
function subir(archivo, hecho, total) {
  return new Promise((bien, mal) => {
    const x = new XMLHttpRequest();
    x.open("PUT", encodeURIComponent(archivo.name));
    x.setRequestHeader("X-OC-Mtime", String(Math.floor(archivo.lastModified / 1000)));
    x.upload.onprogress = (e) => { aviso.textContent = textos.enviando + " " + archivo.name + " · " + Math.floor((hecho + e.loaded) * 100 / Math.max(1, total)) + " %"; };
    x.onload = () => (x.status < 300 ? bien() : mal(new Error(x.status)));
    x.onerror = () => mal(new Error());
    x.send(archivo);
  });
}
async function mandar(lista) {
  const archivos = [...lista], total = archivos.reduce((s, a) => s + a.size, 0);
  if (!archivos.length) return;
  aviso.className = "";
  let hecho = 0;
  for (const a of archivos) {
    try { await subir(a, hecho, total); hecho += a.size; }
    catch (e) { aviso.className = "mal"; aviso.textContent = textos.mal + " " + a.name + (e.message ? " (" + e.message + ")" : "") + "."; return; }
  }
  aviso.textContent = textos.listo;
  location.reload();
}
document.getElementById("archivos").onchange = (e) => mandar(e.target.files);
for (const t of ["dragenter", "dragover"]) addEventListener(t, (e) => { e.preventDefault(); zona.classList.add("encima"); });
for (const t of ["dragleave", "drop"]) addEventListener(t, (e) => { e.preventDefault(); zona.classList.remove("encima"); });
addEventListener("drop", (e) => mandar(e.dataTransfer.files));
document.querySelectorAll("[data-borrar]").forEach((b) => b.onclick = async () => {
  if (!confirm(textos.borrar + " " + b.dataset.nombre + "?")) return;
  const r = await fetch(b.dataset.borrar, { method: "DELETE" });
  if (r.ok) location.reload();
});
</script>` : ""}
</html>`;
}

function fila(direccion: string, nombre: string, carpeta: boolean, detalle: string, borrable: boolean): string {
  const dibujo = carpeta
    ? '<svg width="26" height="26" viewBox="0 0 26 26" aria-hidden="true"><path d="M2.5 6.5a2 2 0 0 1 2-2h5l2.5 3h9.500a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2h-17a2 2 0 0 1-2-2z" fill="#c98a2b" stroke="#ffd58c" stroke-width="1"/><path d="M2.500 11h21v8.500a2 2 0 0 1-2 2h-17a2 2 0 0 1-2-2z" fill="#ffb23e"/></svg>'
    : '<svg width="26" height="26" viewBox="0 0 26 26" aria-hidden="true"><path d="M6 2.500h9l5.500 5.500v15.500h-14.500z" fill="#dfe5e1" stroke="#7d8a85"/><path d="M15 2.500v5.500h5.500z" fill="#a9b3ad" stroke="#7d8a85"/></svg>';
  const boton = borrable
    ? `<button type="button" data-borrar="${h(direccion)}" data-nombre="${h(nombre)}">${h(t("Borrar", "Delete"))}</button>`
    : "";
  return `<li>${dibujo}<a href="${h(direccion)}"${carpeta ? "" : " download"}><b>${h(nombre)}</b><small>${h(detalle)}</small></a>${boton}</li>`;
}
