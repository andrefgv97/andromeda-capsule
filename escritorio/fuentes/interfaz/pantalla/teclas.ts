// Las teclas de un teclado de PC por su lugar físico (KeyboardEvent.code) y su código de siempre (juego 1). Las que en
// el teclado llevan el prefijo E0 van con el bit alto encendido, como las espera QEMU.

const E0 = 0x80;
export const codigos: Record<string, number> = {
  Escape: 0x01, F1: 0x3b, F2: 0x3c, F3: 0x3d, F4: 0x3e, F5: 0x3f, F6: 0x40, F7: 0x41, F8: 0x42, F9: 0x43, F10: 0x44, F11: 0x57, F12: 0x58,
  PrintScreen: 0x54, ScrollLock: 0x46, Pause: E0 | 0x46,
  Backquote: 0x29, Minus: 0x0c, Equal: 0x0d, Backspace: 0x0e,
  Tab: 0x0f, BracketLeft: 0x1a, BracketRight: 0x1b, Backslash: 0x2b,
  CapsLock: 0x3a, Semicolon: 0x27, Quote: 0x28, Enter: 0x1c,
  ShiftLeft: 0x2a, IntlBackslash: 0x56, Comma: 0x33, Period: 0x34, Slash: 0x35, IntlRo: 0x73, IntlYen: 0x7d, ShiftRight: 0x36,
  ControlLeft: 0x1d, MetaLeft: E0 | 0x5b, AltLeft: 0x38, Space: 0x39, AltRight: E0 | 0x38, MetaRight: E0 | 0x5c, ContextMenu: E0 | 0x5d, ControlRight: E0 | 0x1d,
  Convert: 0x79, NonConvert: 0x7b, KanaMode: 0x70, Lang1: 0x72, Lang2: 0x71,
  Insert: E0 | 0x52, Delete: E0 | 0x53, Home: E0 | 0x47, End: E0 | 0x4f, PageUp: E0 | 0x49, PageDown: E0 | 0x51,
  ArrowUp: E0 | 0x48, ArrowLeft: E0 | 0x4b, ArrowDown: E0 | 0x50, ArrowRight: E0 | 0x4d,
  NumLock: 0x45, NumpadDivide: E0 | 0x35, NumpadMultiply: 0x37, NumpadSubtract: 0x4a, NumpadAdd: 0x4e, NumpadEnter: E0 | 0x1c, NumpadDecimal: 0x53, NumpadComma: 0x7e, NumpadEqual: 0x59,
  Numpad7: 0x47, Numpad8: 0x48, Numpad9: 0x49, Numpad4: 0x4b, Numpad5: 0x4c, Numpad6: 0x4d, Numpad1: 0x4f, Numpad2: 0x50, Numpad3: 0x51, Numpad0: 0x52,
  AudioVolumeMute: E0 | 0x20, AudioVolumeDown: E0 | 0x2e, AudioVolumeUp: E0 | 0x30,
  MediaPlayPause: E0 | 0x22, MediaStop: E0 | 0x24, MediaTrackPrevious: E0 | 0x10, MediaTrackNext: E0 | 0x19,
};
[..."1234567890"].forEach((x, i) => (codigos[`Digit${x}`] = 0x02 + i));
[..."QWERTYUIOP"].forEach((x, i) => (codigos[`Key${x}`] = 0x10 + i));
[..."ASDFGHJKL"].forEach((x, i) => (codigos[`Key${x}`] = 0x1e + i));
[..."ZXCVBNM"].forEach((x, i) => (codigos[`Key${x}`] = 0x2c + i));

/** Combinaciones que la computadora se queda para ella: se mandan desde el menú Teclas. */
export interface Combinacion {
  nombre: { es: string; en: string };
  teclas: string[];
}

export const combinaciones: Combinacion[] = [
  { nombre: { es: "Ctrl + Alt + Supr", en: "Ctrl + Alt + Del" }, teclas: ["ControlLeft", "AltLeft", "Delete"] },
  { nombre: { es: "Tecla Super (Windows)", en: "Super (Windows) key" }, teclas: ["MetaLeft"] },
  { nombre: { es: "Alt + Tab", en: "Alt + Tab" }, teclas: ["AltLeft", "Tab"] },
  { nombre: { es: "Alt + F4", en: "Alt + F4" }, teclas: ["AltLeft", "F4"] },
  { nombre: { es: "Impr Pant", en: "Print Screen" }, teclas: ["PrintScreen"] },
  { nombre: { es: "Ctrl + Alt + F1 (escritorio)", en: "Ctrl + Alt + F1 (desktop)" }, teclas: ["ControlLeft", "AltLeft", "F1"] },
  { nombre: { es: "Ctrl + Alt + F3 (consola)", en: "Ctrl + Alt + F3 (console)" }, teclas: ["ControlLeft", "AltLeft", "F3"] },
];
