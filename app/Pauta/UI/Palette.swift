import SwiftUI

/// Paleta por categorias. Os itens agem sobre a seleção, como as paletas do MuseScore.
enum PaletteCategory: String, CaseIterable, Identifiable {
    case figures, accidentals, lines, dynamics, articulations, edit
    var id: String { rawValue }
    var title: String {
        switch self {
        case .figures: return "Figuras"
        case .accidentals: return "Acidentes"
        case .lines: return "Ligaduras"
        case .dynamics: return "Dinâmicas"
        case .articulations: return "Articulações"
        case .edit: return "Editar"
        }
    }

    @MainActor
    var items: [PaletteItem] {
        switch self {
        case .figures:
            return [
                PaletteItem(id: "d1", glyph: 1, name: "Semibreve") { $0.setDuration(1) },
                PaletteItem(id: "d2", glyph: 2, name: "Mínima") { $0.setDuration(2) },
                PaletteItem(id: "d4", glyph: 4, name: "Semínima") { $0.setDuration(4) },
                PaletteItem(id: "d8", glyph: 8, name: "Colcheia") { $0.setDuration(8) },
                PaletteItem(id: "d16", glyph: 16, name: "Semicolcheia") { $0.setDuration(16) },
                PaletteItem(id: "dot", text: "•", name: "Ponto de aumento") { $0.toggleDot() },
                PaletteItem(id: "rest", glyph: 0, name: "Pausa") { $0.toggleRest() },
            ]
        case .accidentals:
            return [
                PaletteItem(id: "sharp", text: "♯", name: "Sustenido") { $0.accidental(1) },
                PaletteItem(id: "flat", text: "♭", name: "Bemol") { $0.accidental(2) },
                PaletteItem(id: "natural", text: "♮", name: "Bequadro") { $0.accidental(0) },
                PaletteItem(id: "dsharp", text: "×", name: "Dobrado sustenido") { $0.accidental(3) },
                PaletteItem(id: "dflat", text: "♭♭", name: "Dobrado bemol") { $0.accidental(4) },
            ]
        case .lines:
            return [
                PaletteItem(id: "tie", text: "‿", name: "Ligadura de valor") { $0.toggleTie() },
                PaletteItem(id: "slur", text: "⌒", name: "Ligadura de expressão") { $0.expression("slur") },
                PaletteItem(id: "tuplet", text: "3", name: "Tercina") { $0.addTuplet() },
            ]
        case .dynamics:
            return ["pp", "p", "mp", "mf", "f", "ff", "sfz"].map { d in
                PaletteItem(id: "dyn-\(d)", text: d, name: "Dinâmica \(d)", italic: true) { $0.expression(d) }
            } + [
                PaletteItem(id: "cresc", text: "<", name: "Crescendo") { $0.expression("crescendo") },
                PaletteItem(id: "decresc", text: ">", name: "Diminuendo") { $0.expression("decrescendo") },
            ]
        case .articulations:
            return [
                PaletteItem(id: "staccato", text: "·", name: "Staccato") { $0.expression("staccato") },
                PaletteItem(id: "accent", text: ">", name: "Acento") { $0.expression("accent") },
                PaletteItem(id: "tenuto", text: "–", name: "Tenuto") { $0.expression("tenuto") },
                PaletteItem(id: "marcato", text: "^", name: "Marcato") { $0.expression("marcato") },
                PaletteItem(id: "fermata", text: "◠", name: "Fermata") { $0.expression("fermata") },
            ]
        case .edit:
            return [
                PaletteItem(id: "up", systemImage: "arrow.up", name: "Subir nota") { $0.pitchUp() },
                PaletteItem(id: "down", systemImage: "arrow.down", name: "Descer nota") { $0.pitchDown() },
                PaletteItem(id: "delete", systemImage: "delete.left", name: "Apagar seleção") { $0.deleteSelection() },
                PaletteItem(id: "input", systemImage: "music.note", name: "Entrada de notas por toque") { $0.toggleNoteInput() },
                PaletteItem(id: "measure", systemImage: "plus.rectangle", name: "Acrescentar compasso") { $0.addMeasures(1) },
                PaletteItem(id: "clear", systemImage: "xmark.circle", name: "Tirar seleção") { $0.clearSelection() },
            ]
        }
    }
}

struct PaletteItem: Identifiable {
    let id: String
    var text: String?
    var systemImage: String?
    var name: String
    var italic = false
    var action: @MainActor (ScoreStore) -> Void

    init(id: String, text: String, name: String, italic: Bool = false, action: @escaping @MainActor (ScoreStore) -> Void) {
        self.id = id; self.text = text; self.name = name; self.italic = italic; self.action = action
    }

    init(id: String, systemImage: String, name: String, action: @escaping @MainActor (ScoreStore) -> Void) {
        self.id = id; self.systemImage = systemImage; self.name = name; self.action = action
    }

    /// Figura desenhada (1, 2, 4, 8, 16; 0 = pausa de semínima).
    var glyph: Int?
    init(id: String, glyph: Int, name: String, action: @escaping @MainActor (ScoreStore) -> Void) {
        self.id = id; self.glyph = glyph; self.name = name; self.action = action
    }
}

/// Figuras musicais desenhadas com traços: as fontes do iPad não têm todos os símbolos.
struct NoteGlyph: View {
    var code: Int
    var body: some View {
        Canvas { ctx, size in
            let s = min(size.width, size.height)
            let ink = GraphicsContext.Shading.color(.primary)
            if code == 0 {
                // Pausa de semínima: zigue-zague.
                var p = Path()
                let pts: [(CGFloat, CGFloat)] = [(0.42, 0.12), (0.62, 0.34), (0.44, 0.52), (0.62, 0.7), (0.46, 0.68), (0.56, 0.9)]
                p.move(to: CGPoint(x: pts[0].0 * s, y: pts[0].1 * s))
                for q in pts.dropFirst() { p.addLine(to: CGPoint(x: q.0 * s, y: q.1 * s)) }
                ctx.stroke(p, with: ink, style: StrokeStyle(lineWidth: s * 0.07, lineCap: .round, lineJoin: .round))
                return
            }
            let head = CGRect(x: s * 0.3, y: s * 0.66, width: s * 0.3, height: s * 0.21)
            var oval = Path(ellipseIn: head)
            oval = oval.applying(CGAffineTransform(translationX: -head.midX, y: -head.midY)
                .concatenating(CGAffineTransform(rotationAngle: -0.35))
                .concatenating(CGAffineTransform(translationX: head.midX, y: head.midY)))
            if code <= 2 {
                ctx.stroke(oval, with: ink, lineWidth: s * 0.06)
            } else {
                ctx.fill(oval, with: ink)
            }
            guard code >= 2 else { return }
            let x = head.maxX - s * 0.02
            var stem = Path()
            stem.move(to: CGPoint(x: x, y: head.midY)); stem.addLine(to: CGPoint(x: x, y: s * 0.12))
            ctx.stroke(stem, with: ink, lineWidth: s * 0.05)
            let flags = code >= 16 ? 2 : code >= 8 ? 1 : 0
            for f in 0..<flags {
                let y0 = s * (0.12 + 0.16 * CGFloat(f))
                var fl = Path()
                fl.move(to: CGPoint(x: x, y: y0))
                fl.addQuadCurve(to: CGPoint(x: x + s * 0.2, y: y0 + s * 0.3), control: CGPoint(x: x + s * 0.22, y: y0 + s * 0.1))
                ctx.stroke(fl, with: ink, lineWidth: s * 0.05)
            }
        }
        .frame(width: 32, height: 32)
    }
}

struct PaletteButton: View {
    let item: PaletteItem
    @ObservedObject var store: ScoreStore

    var body: some View {
        Button { item.action(store) } label: {
            Group {
                if let g = item.glyph {
                    NoteGlyph(code: g)
                } else if let s = item.systemImage {
                    Image(systemName: s).font(.title3)
                } else {
                    // A fonte padrão não tem os símbolos musicais (𝅝 𝄽 𝄐…); a "Apple Symbols" tem.
                    Text(item.text ?? "")
                        .font(item.italic ? .title3.italic().weight(.semibold) : .custom("Apple Symbols", size: 30))
                }
            }
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.name)
    }
}

/// Linha de paleta: escolhe a categoria e mostra os itens; "Mais" abre tudo.
struct PaletteRow: View {
    @ObservedObject var store: ScoreStore
    @Binding var category: PaletteCategory
    @Binding var showAll: Bool
    var compact: Bool

    var body: some View {
        HStack(spacing: 6) {
            Menu {
                ForEach(PaletteCategory.allCases) { c in
                    Button(c.title) { category = c }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(category.title).font(.subheadline.weight(.semibold))
                    Image(systemName: "chevron.up.chevron.down").font(.caption)
                }
                .frame(minWidth: compact ? 80 : 120, minHeight: 44)
            }
            .accessibilityLabel("Categoria da paleta")
            Divider().frame(height: 28)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    ForEach(category.items) { item in PaletteButton(item: item, store: store) }
                }
            }
            Divider().frame(height: 28)
            Button { showAll = true } label: {
                Text("Mais").font(.subheadline.weight(.semibold)).frame(minWidth: 52, minHeight: 44)
            }
            .accessibilityIdentifier("paletteMore")
        }
        .padding(.horizontal, 10)
        .frame(height: 52)
        .background(.bar)
    }
}

struct PaletteSheet: View {
    @ObservedObject var store: ScoreStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(PaletteCategory.allCases) { c in
                    Section(c.title) {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 56))], spacing: 6) {
                            ForEach(c.items) { item in
                                VStack(spacing: 2) {
                                    PaletteButton(item: item, store: store)
                                    Text(item.name).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .navigationTitle("Paleta")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fechar") { dismiss() } } }
        }
    }
}
