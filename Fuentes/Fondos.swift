import SwiftUI

/// Generador pseudoaleatorio con semilla (SplitMix64): los fondos se ven igual en cada arranque.
struct Azar {
    private var estado: UInt64

    init(_ semilla: UInt64) {
        estado = semilla &* 0x9E3779B97F4A7C15 &+ 0x632BE59BD9B4E019
    }

    mutating func entero() -> UInt64 {
        estado &+= 0x9E3779B97F4A7C15
        var z = estado
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }

    mutating func real() -> Double {
        Double(entero() >> 11) * (1.0 / 9007199254740992.0)
    }

    mutating func real(_ desde: Double, _ hasta: Double) -> Double {
        desde + (hasta - desde) * real()
    }
}

/// Datos que se calculan una sola vez para los fondos animados.
enum DatosFondo {
    struct Estrella {
        let x: Double
        let y: Double
        let radio: Double
        let fase: Double
        let velocidad: Double
    }

    static let estrellas: [Estrella] = {
        var azar = Azar(11)
        return (0..<170).map { _ in
            Estrella(x: azar.real(), y: azar.real(), radio: azar.real(0.4, 1.6),
                     fase: azar.real(0, 6.283), velocidad: azar.real(0.6, 2.2))
        }
    }()

    struct Columna {
        let velocidad: Double
        let fase: Double
        let largo: Int
        let semilla: Int
    }

    static let columnas: [Columna] = {
        var azar = Azar(23)
        return (0..<180).map { _ in
            Columna(velocidad: azar.real(70, 190), fase: azar.real(0, 2000),
                    largo: Int(azar.real(7, 15)), semilla: Int(azar.entero() % 997))
        }
    }()

    static let glifos: [String] = Array("ｱｲｳｴｵｶｷｸｹｺｻｼｽｾｿﾀﾁﾂﾃﾄﾅﾆﾇﾈﾉ0123456789").map { String($0) }

    struct Petalo {
        let x: Double
        let velocidad: Double
        let fase: Double
        let vaiven: Double
        let giro: Double
        let tamano: Double
    }

    static let petalos: [Petalo] = {
        var azar = Azar(31)
        return (0..<46).map { _ in
            Petalo(x: azar.real(), velocidad: azar.real(26, 62), fase: azar.real(0, 1000),
                   vaiven: azar.real(12, 42), giro: azar.real(0.5, 1.9), tamano: azar.real(7, 13))
        }
    }()

    /// Grietas del kintsugi en coordenadas normalizadas (0…1). Cada rama nace sobre su grieta.
    static let grietas: [[CGPoint]] = {
        var azar = Azar(41)
        var lista: [[CGPoint]] = []
        let inicios: [CGPoint] = [
            CGPoint(x: 0, y: 0.18), CGPoint(x: 0.35, y: 0), CGPoint(x: 1, y: 0.42),
            CGPoint(x: 0.7, y: 1), CGPoint(x: 0, y: 0.74), CGPoint(x: 1, y: 0.08)
        ]
        for inicio in inicios {
            var punto = inicio
            var angulo = atan2(0.5 - inicio.y, 0.5 - inicio.x) + CGFloat(azar.real(-0.5, 0.5))
            var puntos = [punto]
            for _ in 0..<14 {
                angulo += CGFloat(azar.real(-0.6, 0.6))
                let paso = CGFloat(azar.real(0.025, 0.06))
                punto = CGPoint(x: punto.x + cos(angulo) * paso, y: punto.y + sin(angulo) * paso)
                puntos.append(punto)
            }
            lista.append(puntos)

            var rama = [puntos[6]]
            var puntoRama = puntos[6]
            var anguloRama = angulo + 1.1
            for _ in 0..<6 {
                anguloRama += CGFloat(azar.real(-0.5, 0.5))
                let paso = CGFloat(azar.real(0.02, 0.045))
                puntoRama = CGPoint(x: puntoRama.x + cos(anguloRama) * paso, y: puntoRama.y + sin(anguloRama) * paso)
                rama.append(puntoRama)
            }
            lista.append(rama)
        }
        return lista
    }()

    struct Engrane {
        let x: CGFloat
        let y: CGFloat
        let radio: CGFloat
        let dientes: Int
        let sentido: CGFloat
    }

    /// Engranes repartidos en los bordes, sin encimarse.
    static let engranes: [Engrane] = [
        Engrane(x: 0.04, y: 0.12, radio: 0.16, dientes: 16, sentido: 1),
        Engrane(x: 0.97, y: 0.88, radio: 0.20, dientes: 20, sentido: -1),
        Engrane(x: 0.985, y: 0.30, radio: 0.08, dientes: 9, sentido: 1),
        Engrane(x: 0.03, y: 0.82, radio: 0.09, dientes: 10, sentido: -1),
        Engrane(x: 0.60, y: 1.02, radio: 0.12, dientes: 13, sentido: 1),
        Engrane(x: 0.42, y: -0.03, radio: 0.10, dientes: 11, sentido: -1)
    ]
}

/// El fondo de la ventana: un dibujo por tema, animado o quieto.
struct FondoTema: View {
    @EnvironmentObject var ajustes: Ajustes
    /// Cuando se ve la pantalla de una cápsula, el fondo se queda quieto para no gastar procesador.
    var enReposo: Bool

    static let inicio = Date()

    var body: some View {
        let tema = ajustes.tema
        ZStack {
            tema.fondo
            if ajustes.arranqueSeguro {
                // Arranque seguro: sin dibujo de fondo hasta que la persona vuelva a la normalidad.
                EmptyView()
            } else if ajustes.fondoAnimado && !enReposo {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { contexto in
                    LienzoFondo(tema: tema.id, tiempo: max(0, contexto.date.timeIntervalSince(FondoTema.inicio)))
                }
            } else {
                LienzoFondo(tema: tema.id, tiempo: 40)
            }
            TexturaGrano(opacidad: tema.oscuro ? 0.06 : 0.045)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

struct LienzoFondo: View {
    let tema: TemaID
    let tiempo: Double

    var body: some View {
        Canvas { contexto, tamano in
            switch tema {
            case .sala: Fondos.sala(&contexto, tamano, tiempo)
            case .nebulosa: Fondos.nebulosa(&contexto, tamano, tiempo)
            case .codigo: Fondos.codigo(&contexto, tamano, tiempo)
            case .steampunk: Fondos.steampunk(&contexto, tamano, tiempo)
            case .sakura: Fondos.sakura(&contexto, tamano, tiempo)
            case .kintsugi: Fondos.kintsugi(&contexto, tamano, tiempo)
            case .vaporwave: Fondos.vaporwave(&contexto, tamano, tiempo)
            }
        }
    }
}

enum Fondos {
    // MARK: Sala de control: la pantalla mural de seguimiento orbital

    static func sala(_ ctx: inout GraphicsContext, _ tam: CGSize, _ t: Double) {
        let w = tam.width
        let h = tam.height
        let todo = Path(CGRect(origin: .zero, size: tam))
        ctx.fill(todo, with: .linearGradient(
            Gradient(colors: [Color(hex: 0x081114), Color(hex: 0x0B1619), Color(hex: 0x060B0D)]),
            startPoint: .zero, endPoint: CGPoint(x: 0, y: h)))

        let arriba = h * 0.10
        let abajo = h * 0.86
        let alto = abajo - arriba
        let centroY = arriba + alto / 2

        var reticula = Path()
        for i in 0...12 {
            let x = w * CGFloat(i) / 12
            reticula.move(to: CGPoint(x: x, y: arriba))
            reticula.addLine(to: CGPoint(x: x, y: abajo))
        }
        for i in 0...6 {
            let y = arriba + alto * CGFloat(i) / 6
            reticula.move(to: CGPoint(x: 0, y: y))
            reticula.addLine(to: CGPoint(x: w, y: y))
        }
        ctx.stroke(reticula, with: .color(Color(hex: 0x2E6357, opacidad: 0.35)), lineWidth: 1)

        var ecuador = Path()
        ecuador.move(to: CGPoint(x: 0, y: centroY))
        ecuador.addLine(to: CGPoint(x: w, y: centroY))
        ctx.stroke(ecuador, with: .color(Color(hex: 0x3F8A78, opacidad: 0.55)), lineWidth: 1.2)

        let longitudes = ["180", "150W", "120W", "90W", "60W", "30W", "0", "30E", "60E", "90E", "120E", "150E", "180"]
        for (i, texto) in longitudes.enumerated() {
            let x = w * CGFloat(i) / 12
            let rotulo = ctx.resolve(Text(texto)
                .font(.custom("Menlo", size: 10))
                .foregroundColor(Color(hex: 0x58A08D, opacidad: 0.75)))
            ctx.draw(rotulo, at: CGPoint(x: min(max(x, 18), w - 18), y: abajo + 12))
        }

        // Trazas de órbitas anteriores: la Tierra gira debajo y cada vuelta queda corrida al oeste.
        let amplitud = alto * 0.30
        for orbita in 0..<4 {
            let desfase = CGFloat(orbita) * 0.0625
            var traza = Path()
            var x: CGFloat = 0
            var primero = true
            while x <= w {
                let u = x / w + desfase
                let y = centroY - amplitud * sin(2 * .pi * u)
                if primero {
                    traza.move(to: CGPoint(x: x, y: y))
                    primero = false
                } else {
                    traza.addLine(to: CGPoint(x: x, y: y))
                }
                x += 4
            }
            let opacidad = orbita == 0 ? 0.55 : 0.24 - Double(orbita) * 0.04
            ctx.stroke(traza, with: .color(Color(hex: 0x7DF2A6, opacidad: opacidad)),
                       style: StrokeStyle(lineWidth: orbita == 0 ? 1.6 : 1.1, dash: [3, 5]))
        }

        // La cápsula avanza sobre la órbita actual y deja una estela.
        let avance = CGFloat(t * 0.012)
        let fraccion = avance - floor(avance)
        let xCapsula = fraccion * w
        let yCapsula = centroY - amplitud * sin(2 * .pi * fraccion)
        var estela = Path()
        var xEstela = max(0, xCapsula - w * 0.18)
        var primerPunto = true
        while xEstela <= xCapsula {
            let yEstela = centroY - amplitud * sin(2 * .pi * (xEstela / w))
            if primerPunto {
                estela.move(to: CGPoint(x: xEstela, y: yEstela))
                primerPunto = false
            } else {
                estela.addLine(to: CGPoint(x: xEstela, y: yEstela))
            }
            xEstela += 3
        }
        ctx.stroke(estela, with: .color(Color(hex: 0x9FFFC4, opacidad: 0.85)), lineWidth: 2)

        let halos: [(CGFloat, Double)] = [(16, 0.10), (8, 0.28), (3.5, 1.0)]
        for (radio, alfa) in halos {
            let circulo = Path(ellipseIn: CGRect(x: xCapsula - radio, y: yCapsula - radio, width: radio * 2, height: radio * 2))
            ctx.fill(circulo, with: .color(Color(hex: 0xB8FFD3, opacidad: alfa)))
        }
        let marca = ctx.resolve(Text("CAP-1")
            .font(.custom("Menlo-Bold", size: 10))
            .foregroundColor(Color(hex: 0xB8FFD3, opacidad: 0.9)))
        ctx.draw(marca, at: CGPoint(x: xCapsula + 10, y: yCapsula - 12), anchor: .leading)

        // Líneas de barrido del tubo de rayos catódicos.
        var lineas = Path()
        var yLinea: CGFloat = 0
        while yLinea < h {
            lineas.addRect(CGRect(x: 0, y: yLinea, width: w, height: 1))
            yLinea += 3
        }
        ctx.fill(lineas, with: .color(Color.black.opacity(0.18)))

        ctx.fill(todo, with: .radialGradient(
            Gradient(colors: [Color.clear, Color.black.opacity(0.55)]),
            center: CGPoint(x: w / 2, y: h / 2), startRadius: min(w, h) * 0.35, endRadius: max(w, h) * 0.75))
    }

    // MARK: Nebulosa Andromeda

    static func nebulosa(_ ctx: inout GraphicsContext, _ tam: CGSize, _ t: Double) {
        let w = tam.width
        let h = tam.height
        ctx.fill(Path(CGRect(origin: .zero, size: tam)), with: .color(Color(hex: 0x0B0B1E)))

        let nubes: [(UInt32, Double, CGFloat, CGFloat, CGFloat, Double)] = [
            (0x8B5CF6, 0.42, 0.30, 0.35, 0.55, 0.031),
            (0x22D3EE, 0.30, 0.72, 0.62, 0.50, 0.023),
            (0xF472B6, 0.26, 0.55, 0.20, 0.42, 0.041)
        ]
        for (i, nube) in nubes.enumerated() {
            let fase = Double(i) * 2.1
            let cx = w * (nube.2 + 0.06 * CGFloat(sin(t * nube.5 + fase)))
            let cy = h * (nube.3 + 0.05 * CGFloat(cos(t * nube.5 * 1.3 + fase)))
            let radio = max(w, h) * nube.4
            let elipse = Path(ellipseIn: CGRect(x: cx - radio, y: cy - radio, width: radio * 2, height: radio * 2))
            ctx.fill(elipse, with: .radialGradient(
                Gradient(colors: [Color(hex: nube.0, opacidad: nube.1), Color(hex: nube.0, opacidad: 0)]),
                center: CGPoint(x: cx, y: cy), startRadius: 0, endRadius: radio))
        }

        for estrella in DatosFondo.estrellas {
            let brillo = 0.35 + 0.65 * (0.5 + 0.5 * sin(t * estrella.velocidad + estrella.fase))
            let x = CGFloat(estrella.x) * w
            let y = CGFloat(estrella.y) * h
            let r = CGFloat(estrella.radio)
            ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                     with: .color(Color.white.opacity(brillo)))
        }

        // Una estrella fugaz cada nueve segundos.
        let ciclo = 9.0
        let numero = floor(t / ciclo)
        let edad = t - numero * ciclo
        if edad < 0.9 {
            var azar = Azar(UInt64(max(0, numero)) &+ 77)
            let x0 = CGFloat(azar.real(0.1, 0.8)) * w
            let y0 = CGFloat(azar.real(0.05, 0.4)) * h
            let p = CGFloat(edad / 0.9)
            let cabeza = CGPoint(x: x0 + 420 * p, y: y0 + 160 * p)
            let cola = CGPoint(x: cabeza.x - 150, y: cabeza.y - 57)
            var trazo = Path()
            trazo.move(to: cola)
            trazo.addLine(to: cabeza)
            ctx.stroke(trazo, with: .linearGradient(
                Gradient(colors: [Color.white.opacity(0), Color.white.opacity(0.9 * Double(1 - p))]),
                startPoint: cola, endPoint: cabeza), lineWidth: 1.6)
        }
    }

    // MARK: Lluvia de código

    static func codigo(_ ctx: inout GraphicsContext, _ tam: CGSize, _ t: Double) {
        let w = tam.width
        let h = tam.height
        ctx.fill(Path(CGRect(origin: .zero, size: tam)), with: .color(Color(hex: 0x020A04)))
        guard w.isFinite, h.isFinite, w > 0, h > 0, t.isFinite else { return }
        let paso: CGFloat = 18
        let separacion: CGFloat = 21
        let numeroColumnas = min(Int(w / separacion) + 1, DatosFondo.columnas.count)
        let total = DatosFondo.glifos.count
        // Cada glifo se prepara una vez por cuadro: verde para la estela y casi blanco para la cabeza.
        // (Antes eran vistas del lienzo con identificadores repetidos, y eso cerraba la app.)
        var estela: [GraphicsContext.ResolvedText] = []
        var cabezas: [GraphicsContext.ResolvedText] = []
        for glifo in DatosFondo.glifos {
            estela.append(ctx.resolve(Text(glifo).font(.custom("Menlo", size: 15)).foregroundColor(Color(hex: 0x3DFF7E))))
            cabezas.append(ctx.resolve(Text(glifo).font(.custom("Menlo-Bold", size: 15)).foregroundColor(Color(hex: 0xE2FFEA))))
        }
        let avance = Int(max(0, t) * 7)
        for i in 0..<numeroColumnas {
            let columna = DatosFondo.columnas[i]
            let recorrido = Double(h + CGFloat(columna.largo) * paso + 40)
            let cabeza = CGFloat((t * columna.velocidad + columna.fase).truncatingRemainder(dividingBy: recorrido))
            let x = CGFloat(i) * separacion + separacion / 2
            for k in 0..<columna.largo {
                let y = cabeza - CGFloat(k) * paso
                if y < -paso || y > h + paso { continue }
                let indice = (columna.semilla + k * 7 + avance + i) % total
                ctx.opacity = k == 0 ? 1 : 0.85 * (1 - Double(k) / Double(columna.largo))
                ctx.draw(k == 0 ? cabezas[indice] : estela[indice], at: CGPoint(x: x, y: y))
            }
        }
        ctx.opacity = 1
    }

    // MARK: Steampunk

    static func engrane(dientes: Int, radio r: CGFloat) -> (anillo: Path, centro: Path) {
        var anillo = Path()
        let paso = 2 * CGFloat.pi / CGFloat(dientes)
        let raiz = r * 0.84
        let perfil: [(CGFloat, CGFloat)] = [(0, raiz), (0.12, raiz), (0.22, r), (0.48, r), (0.58, raiz)]
        for i in 0..<dientes {
            let base = CGFloat(i) * paso
            for (j, punto) in perfil.enumerated() {
                let angulo = base + punto.0 * paso
                let p = CGPoint(x: cos(angulo) * punto.1, y: sin(angulo) * punto.1)
                if i == 0 && j == 0 {
                    anillo.move(to: p)
                } else {
                    anillo.addLine(to: p)
                }
            }
        }
        anillo.closeSubpath()
        let hueco = r * 0.62
        anillo.addEllipse(in: CGRect(x: -hueco, y: -hueco, width: hueco * 2, height: hueco * 2))

        var centro = Path()
        let cubo = r * 0.2
        centro.addEllipse(in: CGRect(x: -cubo, y: -cubo, width: cubo * 2, height: cubo * 2))
        let rayos = dientes > 10 ? 6 : 4
        for k in 0..<rayos {
            let angulo = CGFloat(k) * 2 * .pi / CGFloat(rayos)
            // Cada rayo va del cubo al anillo y se encima en ambos para que las piezas se toquen.
            let rayo = Path(CGRect(x: 0, y: -r * 0.07, width: hueco + 2, height: r * 0.14))
            centro.addPath(rayo, transform: CGAffineTransform(rotationAngle: angulo))
        }
        return (anillo, centro)
    }

    static func steampunk(_ ctx: inout GraphicsContext, _ tam: CGSize, _ t: Double) {
        let w = tam.width
        let h = tam.height
        ctx.fill(Path(CGRect(origin: .zero, size: tam)), with: .linearGradient(
            Gradient(colors: [Color(hex: 0x2B1C10), Color(hex: 0x1C130B), Color(hex: 0x120C07)]),
            startPoint: .zero, endPoint: CGPoint(x: w * 0.4, y: h)))

        let lado = min(w, h)
        for engrane in DatosFondo.engranes {
            let r = engrane.radio * lado
            let cx = engrane.x * w
            let cy = engrane.y * h
            let angulo = CGFloat(t) * 1.6 / CGFloat(engrane.dientes) * engrane.sentido
            let piezas = Fondos.engrane(dientes: engrane.dientes, radio: r)
            let transformacion = CGAffineTransform(rotationAngle: angulo)
                .concatenating(CGAffineTransform(translationX: cx, y: cy))
            let anillo = piezas.anillo.applying(transformacion)
            let centro = piezas.centro.applying(transformacion)
            let laton = GraphicsContext.Shading.linearGradient(
                Gradient(colors: [Color(hex: 0xE0B565), Color(hex: 0x9A6A2C), Color(hex: 0x5E3D17)]),
                startPoint: CGPoint(x: cx - r, y: cy - r), endPoint: CGPoint(x: cx + r, y: cy + r))
            var capa = ctx
            capa.opacity = 0.62
            capa.fill(anillo, with: laton, style: FillStyle(eoFill: true))
            capa.fill(centro, with: laton)
            capa.stroke(anillo, with: .color(Color(hex: 0x2E1D0B, opacidad: 0.8)), lineWidth: 1.2)
            capa.stroke(centro, with: .color(Color(hex: 0x2E1D0B, opacidad: 0.6)), lineWidth: 1)
        }

        // Vapor que sube desde abajo.
        for i in 0..<8 {
            let periodo = 7.0 + Double(i % 3) * 2.0
            let edad = ((t + Double(i) * 1.7).truncatingRemainder(dividingBy: periodo)) / periodo
            let x = w * (0.08 + 0.12 * CGFloat(i))
            let y = h * (1.05 - 0.55 * CGFloat(edad))
            let r = 30 + 110 * CGFloat(edad)
            let alfa = 0.16 * (1 - edad) * min(1, edad * 6)
            ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .radialGradient(
                Gradient(colors: [Color(hex: 0xFFF6E6, opacidad: alfa), Color(hex: 0xFFF6E6, opacidad: 0)]),
                center: CGPoint(x: x, y: y), startRadius: 0, endRadius: r))
        }
    }

    // MARK: Sakura

    static func bezier(_ p0: CGPoint, _ p1: CGPoint, _ p2: CGPoint, _ p3: CGPoint, _ t: CGFloat) -> CGPoint {
        let u = 1 - t
        let a = u * u * u
        let b = 3 * u * u * t
        let c = 3 * u * t * t
        let d = t * t * t
        return CGPoint(x: a * p0.x + b * p1.x + c * p2.x + d * p3.x,
                       y: a * p0.y + b * p1.y + c * p2.y + d * p3.y)
    }

    static func flor(_ ctx: inout GraphicsContext, en centro: CGPoint, radio r: CGFloat, giro: CGFloat) {
        for k in 0..<5 {
            let angulo = giro + CGFloat(k) * 2 * .pi / 5
            let medio = CGPoint(x: centro.x + cos(angulo) * r * 0.55, y: centro.y + sin(angulo) * r * 0.55)
            // Cada pétalo arranca encima del centro para que la flor quede unida.
            let petalo = Path(ellipseIn: CGRect(x: -r * 0.5, y: -r * 0.36, width: r, height: r * 0.72))
                .applying(CGAffineTransform(rotationAngle: angulo).concatenating(CGAffineTransform(translationX: medio.x, y: medio.y)))
            ctx.fill(petalo, with: .linearGradient(
                Gradient(colors: [Color(hex: 0xFFE3EC), Color(hex: 0xF5A3BF)]),
                startPoint: centro,
                endPoint: CGPoint(x: centro.x + cos(angulo) * r, y: centro.y + sin(angulo) * r)))
        }
        let corazon = Path(ellipseIn: CGRect(x: centro.x - r * 0.18, y: centro.y - r * 0.18, width: r * 0.36, height: r * 0.36))
        ctx.fill(corazon, with: .color(Color(hex: 0xD94F7E)))
    }

    static func sakura(_ ctx: inout GraphicsContext, _ tam: CGSize, _ t: Double) {
        let w = tam.width
        let h = tam.height
        ctx.fill(Path(CGRect(origin: .zero, size: tam)), with: .linearGradient(
            Gradient(colors: [Color(hex: 0xFFF5F8), Color(hex: 0xF8D3E0)]),
            startPoint: .zero, endPoint: CGPoint(x: 0, y: h)))

        // Luces desenfocadas.
        var azar = Azar(5)
        for _ in 0..<10 {
            let x = CGFloat(azar.real()) * w
            let y = CGFloat(azar.real()) * h
            let r = CGFloat(azar.real(40, 120))
            ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .radialGradient(
                Gradient(colors: [Color(hex: 0xFFB7CE, opacidad: 0.25), Color(hex: 0xFFB7CE, opacidad: 0)]),
                center: CGPoint(x: x, y: y), startRadius: 0, endRadius: r))
        }

        // Rama desde la esquina superior izquierda. Las ramitas y las flores salen de puntos de la propia curva.
        let s = min(w, h)
        let p0 = CGPoint(x: -10, y: s * 0.05)
        let p1 = CGPoint(x: s * 0.18, y: s * 0.02)
        let p2 = CGPoint(x: s * 0.38, y: s * 0.20)
        let p3 = CGPoint(x: s * 0.55, y: s * 0.16)
        var rama = Path()
        rama.move(to: p0)
        rama.addCurve(to: p3, control1: p1, control2: p2)
        let corteza = GraphicsContext.Shading.linearGradient(
            Gradient(colors: [Color(hex: 0x5A3532), Color(hex: 0x3B2321)]),
            startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: s * 0.22))
        ctx.stroke(rama, with: corteza, style: StrokeStyle(lineWidth: 9, lineCap: .round))

        let q0 = bezier(p0, p1, p2, p3, 0.55)
        let q1 = CGPoint(x: q0.x + s * 0.02, y: q0.y + s * 0.07)
        let q2 = CGPoint(x: q0.x + s * 0.08, y: q0.y + s * 0.13)
        let q3 = CGPoint(x: q0.x + s * 0.13, y: q0.y + s * 0.17)
        var ramita = Path()
        ramita.move(to: q0)
        ramita.addCurve(to: q3, control1: q1, control2: q2)
        ctx.stroke(ramita, with: corteza, style: StrokeStyle(lineWidth: 4.5, lineCap: .round))

        let flores: [(CGPoint, CGFloat, CGFloat)] = [
            (bezier(p0, p1, p2, p3, 0.30), 13, 0.3),
            (bezier(p0, p1, p2, p3, 0.80), 15, 1.1),
            (bezier(p0, p1, p2, p3, 0.99), 12, 0.7),
            (bezier(q0, q1, q2, q3, 0.55), 11, 0.2),
            (bezier(q0, q1, q2, q3, 1.0), 14, 0.9)
        ]
        for flor in flores {
            Fondos.flor(&ctx, en: flor.0, radio: flor.1, giro: flor.2)
        }

        // Pétalos que caen: forma de gota con la muesca en la punta, como los de cerezo.
        for petalo in DatosFondo.petalos {
            let medida = CGFloat(petalo.tamano)
            let y = CGFloat((t * petalo.velocidad + petalo.fase).truncatingRemainder(dividingBy: Double(h + 40))) - 20
            let x = CGFloat(petalo.x) * w + CGFloat(sin(t * 0.7 + petalo.fase)) * CGFloat(petalo.vaiven)
            var forma = Path()
            forma.move(to: CGPoint(x: 0, y: medida * 0.6))
            forma.addCurve(to: CGPoint(x: -medida * 0.12, y: -medida * 0.55),
                           control1: CGPoint(x: -medida * 0.7, y: medida * 0.2), control2: CGPoint(x: -medida * 0.55, y: -medida * 0.6))
            forma.addLine(to: CGPoint(x: 0, y: -medida * 0.42))
            forma.addLine(to: CGPoint(x: medida * 0.12, y: -medida * 0.55))
            forma.addCurve(to: CGPoint(x: 0, y: medida * 0.6),
                           control1: CGPoint(x: medida * 0.55, y: -medida * 0.6), control2: CGPoint(x: medida * 0.7, y: medida * 0.2))
            forma.closeSubpath()
            let volteo = max(0.25, abs(CGFloat(cos(t * petalo.giro + petalo.fase))))
            let giro = CGFloat(t * petalo.giro * 0.8 + petalo.fase)
            let transformacion = CGAffineTransform(scaleX: volteo, y: 1)
                .concatenating(CGAffineTransform(rotationAngle: giro))
                .concatenating(CGAffineTransform(translationX: x, y: y))
            ctx.fill(forma.applying(transformacion), with: .linearGradient(
                Gradient(colors: [Color(hex: 0xFFD3E2), Color(hex: 0xF49AB9)]),
                startPoint: CGPoint(x: x, y: y - medida), endPoint: CGPoint(x: x, y: y + medida)))
        }
    }

    // MARK: Kintsugi

    static func kintsugi(_ ctx: inout GraphicsContext, _ tam: CGSize, _ t: Double) {
        let w = tam.width
        let h = tam.height
        ctx.fill(Path(CGRect(origin: .zero, size: tam)), with: .radialGradient(
            Gradient(colors: [Color(hex: 0x262523), Color(hex: 0x0D0D0C)]),
            center: CGPoint(x: w * 0.45, y: h * 0.4), startRadius: 0, endRadius: max(w, h) * 0.8))

        let brillo = CGFloat(t * 70).truncatingRemainder(dividingBy: w * 2) - w * 0.5
        let oro = GraphicsContext.Shading.linearGradient(
            Gradient(stops: [
                Gradient.Stop(color: Color(hex: 0x7A5A1A), location: 0),
                Gradient.Stop(color: Color(hex: 0xC9A043), location: 0.42),
                Gradient.Stop(color: Color(hex: 0xFFF0B8), location: 0.5),
                Gradient.Stop(color: Color(hex: 0xC9A043), location: 0.58),
                Gradient.Stop(color: Color(hex: 0x7A5A1A), location: 1)
            ]),
            startPoint: CGPoint(x: brillo - w * 0.4, y: 0), endPoint: CGPoint(x: brillo + w * 0.4, y: h))
        for grieta in DatosFondo.grietas {
            var trazo = Path()
            for (i, p) in grieta.enumerated() {
                let punto = CGPoint(x: p.x * w, y: p.y * h)
                if i == 0 {
                    trazo.move(to: punto)
                } else {
                    trazo.addLine(to: punto)
                }
            }
            ctx.stroke(trazo, with: .color(Color(hex: 0xE7C66E, opacidad: 0.12)),
                       style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
            ctx.stroke(trazo, with: oro, style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
        }
    }

    // MARK: Vaporwave (sin delfín)

    static func vaporwave(_ ctx: inout GraphicsContext, _ tam: CGSize, _ t: Double) {
        let w = tam.width
        let h = tam.height
        let horizonte = h * 0.62
        ctx.fill(Path(CGRect(x: 0, y: 0, width: w, height: horizonte)), with: .linearGradient(
            Gradient(colors: [Color(hex: 0x12051F), Color(hex: 0x4A1468), Color(hex: 0xC23C8E)]),
            startPoint: .zero, endPoint: CGPoint(x: 0, y: horizonte)))

        for estrella in DatosFondo.estrellas.prefix(70) {
            let x = CGFloat(estrella.x) * w
            let y = CGFloat(estrella.y) * horizonte * 0.7
            let r = CGFloat(estrella.radio) * 0.8
            let brillo = 0.3 + 0.5 * (0.5 + 0.5 * sin(t * estrella.velocidad + estrella.fase))
            ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                     with: .color(Color.white.opacity(brillo)))
        }

        // Sol con franjas que se abren hacia abajo.
        let radioSol = min(w, h) * 0.2
        let centroSol = CGPoint(x: w * 0.5, y: horizonte - radioSol * 0.25)
        var franjas = Path()
        franjas.addRect(CGRect(x: centroSol.x - radioSol, y: centroSol.y - radioSol, width: radioSol * 2, height: radioSol * 1.05))
        var yFranja = centroSol.y + radioSol * 0.05
        var indice: CGFloat = 0
        while yFranja < centroSol.y + radioSol {
            let hueco = 2 + indice * 1.6
            let banda = max(4, 14 - indice * 1.5)
            yFranja += hueco
            franjas.addRect(CGRect(x: centroSol.x - radioSol, y: yFranja, width: radioSol * 2, height: banda))
            yFranja += banda
            indice += 1
        }
        var sol = ctx
        sol.clip(to: franjas)
        sol.fill(Path(ellipseIn: CGRect(x: centroSol.x - radioSol, y: centroSol.y - radioSol, width: radioSol * 2, height: radioSol * 2)),
                 with: .linearGradient(Gradient(colors: [Color(hex: 0xFFE66D), Color(hex: 0xFF6AD5)]),
                                       startPoint: CGPoint(x: 0, y: centroSol.y - radioSol),
                                       endPoint: CGPoint(x: 0, y: centroSol.y + radioSol)))

        ctx.fill(Path(CGRect(x: 0, y: horizonte, width: w, height: h - horizonte)), with: .linearGradient(
            Gradient(colors: [Color(hex: 0x1B0430), Color(hex: 0x0B0118)]),
            startPoint: CGPoint(x: 0, y: horizonte), endPoint: CGPoint(x: 0, y: h)))

        var reticula = Path()
        for i in -16...16 {
            let desplazamiento = CGFloat(i)
            reticula.move(to: CGPoint(x: w / 2 + desplazamiento * w * 0.006, y: horizonte))
            reticula.addLine(to: CGPoint(x: w / 2 + desplazamiento * w * 0.09, y: h))
        }
        let fase = CGFloat(t * 0.45).truncatingRemainder(dividingBy: 1)
        for k in 0..<22 {
            let d = (CGFloat(k) + fase) / 22
            let y = horizonte + (h - horizonte) * d * d
            reticula.move(to: CGPoint(x: 0, y: y))
            reticula.addLine(to: CGPoint(x: w, y: y))
        }
        ctx.stroke(reticula, with: .color(Color(hex: 0xFF71CE, opacidad: 0.22)), lineWidth: 4)
        ctx.stroke(reticula, with: .color(Color(hex: 0xFF8BDA, opacidad: 0.85)), lineWidth: 1.1)

        var linea = Path()
        linea.move(to: CGPoint(x: 0, y: horizonte))
        linea.addLine(to: CGPoint(x: w, y: horizonte))
        ctx.stroke(linea, with: .color(Color(hex: 0x01CDFE, opacidad: 0.7)), lineWidth: 1.5)
    }
}
