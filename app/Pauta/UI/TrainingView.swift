import SwiftUI
import UIKit

/// Área de desenho do treino: uma pauta e a tinta.
final class TrainingPadView: UIView {
    let background = StaffBackgroundView()
    let ink = InkView()
    var geometry = PranchetaGeometry(staves: 1, size: .zero)
    var onChange: (([InkStroke]) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        addSubview(background); addSubview(ink)
        background.showNextZone = false
        ink.lineWidth = 2.4
        ink.fingerDraws = true
        ink.toModel = { [weak self] p in self?.geometry.toModel(p) ?? p }
        ink.toView = { [weak self] p in self?.geometry.toView(p) ?? p }
        ink.onStroke = { [weak self] s in
            guard let self else { return }
            self.ink.strokes.append(s)
            self.onChange?(self.ink.strokes)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) não usado") }

    override func layoutSubviews() {
        super.layoutSubviews()
        background.frame = bounds; ink.frame = bounds
        geometry.size = bounds.size
        background.geometry = geometry
        ink.setNeedsDisplay()
    }
}

struct TrainingPad: UIViewRepresentable {
    @Binding var strokes: [InkStroke]
    var fingerDraws: Bool

    func makeUIView(context: Context) -> TrainingPadView {
        let v = TrainingPadView()
        v.onChange = { s in strokes = s }
        return v
    }

    func updateUIView(_ v: TrainingPadView, context: Context) {
        if v.ink.strokes.map(\.id) != strokes.map(\.id) { v.ink.strokes = strokes }
        v.ink.fingerDraws = fingerDraws
    }
}

/// Um pedido do teste e como conferir a resposta.
struct TrainingPrompt: Identifiable {
    let id = UUID()
    var group: RecognitionGroup
    var text: String
    var check: (ParseResult) -> Bool

    static let all: [TrainingPrompt] = [
        TrainingPrompt(group: .notes, text: "Uma semínima") { r in r.events.count == 1 && r.events[0].durationCode == 4 && !r.events[0].isRest && r.events[0].dots == 0 },
        TrainingPrompt(group: .notes, text: "Uma mínima") { r in r.events.count == 1 && r.events[0].durationCode == 2 && !r.events[0].isRest },
        TrainingPrompt(group: .notes, text: "Uma semibreve") { r in r.events.count == 1 && r.events[0].durationCode == 1 && !r.events[0].isRest },
        TrainingPrompt(group: .notes, text: "Uma colcheia com bandeirinha") { r in r.events.count == 1 && r.events[0].durationCode == 8 },
        TrainingPrompt(group: .notes, text: "Uma semicolcheia com bandeirinhas") { r in r.events.count == 1 && r.events[0].durationCode == 16 },
        TrainingPrompt(group: .notes, text: "Quatro colcheias com barra") { r in r.events.count == 4 && r.events.allSatisfy { $0.durationCode == 8 } },
        TrainingPrompt(group: .notes, text: "Duas semicolcheias com barra dupla") { r in r.events.count == 2 && r.events.allSatisfy { $0.durationCode == 16 } },
        TrainingPrompt(group: .notes, text: "Uma mínima pontuada") { r in r.events.count == 1 && r.events[0].durationCode == 2 && r.events[0].dots == 1 },
        TrainingPrompt(group: .notes, text: "Um acorde de três notas (semínima)") { r in r.events.count == 1 && r.events[0].heads.count == 3 && r.events[0].durationCode == 4 },
        TrainingPrompt(group: .accidentals, text: "Semínima com sustenido") { r in r.events.count == 1 && r.events[0].heads.first?.accidental == .sharp },
        TrainingPrompt(group: .accidentals, text: "Semínima com bemol") { r in r.events.count == 1 && r.events[0].heads.first?.accidental == .flat },
        TrainingPrompt(group: .accidentals, text: "Semínima com bequadro") { r in r.events.count == 1 && r.events[0].heads.first?.accidental == .natural },
        TrainingPrompt(group: .ties, text: "Duas semínimas na mesma nota, com ligadura de valor") { r in r.events.count == 2 && r.events[0].tieToNext },
        TrainingPrompt(group: .ties, text: "Três semínimas em notas diferentes, com ligadura de expressão") { r in r.events.count == 3 && r.spans.contains { $0.kind == .slur } },
        TrainingPrompt(group: .tuplets, text: "Tercina: três colcheias com barra e um 3 em cima") { r in r.events.count == 3 && r.events.allSatisfy { $0.tupletGroup != nil } },
        TrainingPrompt(group: .rests, text: "Pausa de semínima") { r in r.events.count == 1 && r.events[0].isRest && r.events[0].durationCode == 4 },
        TrainingPrompt(group: .rests, text: "Pausa de colcheia") { r in r.events.count == 1 && r.events[0].isRest && r.events[0].durationCode == 8 },
        TrainingPrompt(group: .rests, text: "Pausa de mínima (bloco em cima da 3ª linha)") { r in r.events.count == 1 && r.events[0].isRest && r.events[0].durationCode == 2 },
        TrainingPrompt(group: .rests, text: "Pausa de semibreve (bloco pendurado na 4ª linha)") { r in r.events.count == 1 && r.events[0].isRest && r.events[0].durationCode == 1 },
        TrainingPrompt(group: .dynamics, text: "Semínima com mf embaixo") { r in r.events.count == 1 && r.events[0].dynamic == "mf" },
        TrainingPrompt(group: .dynamics, text: "Semínima com p embaixo") { r in r.events.count == 1 && r.events[0].dynamic == "p" },
        TrainingPrompt(group: .dynamics, text: "Semínima com ff embaixo") { r in r.events.count == 1 && r.events[0].dynamic == "ff" },
        TrainingPrompt(group: .dynamics, text: "Três semínimas com crescendo (<) embaixo") { r in r.events.count == 3 && r.spans.contains { $0.kind == .crescendo } },
        TrainingPrompt(group: .articulations, text: "Semínima com staccato (ponto)") { r in r.events.count == 1 && r.events[0].articulations.contains("staccato") },
        TrainingPrompt(group: .articulations, text: "Semínima com acento (>)") { r in r.events.count == 1 && r.events[0].articulations.contains("accent") },
        TrainingPrompt(group: .articulations, text: "Semínima com tenuto (–)") { r in r.events.count == 1 && r.events[0].articulations.contains("tenuto") },
        TrainingPrompt(group: .articulations, text: "Semínima com fermata") { r in r.events.count == 1 && r.events[0].articulations.contains("fermata") },
    ]
}

/// Descreve em português o que o reconhecimento entendeu.
func describe(_ r: ParseResult) -> String {
    if r.events.isEmpty && r.spans.isEmpty { return "Nada reconhecido" }
    var parts: [String] = []
    for e in r.events {
        var s = e.label
        if e.heads.count > 1 { s += " (acorde de \(e.heads.count))" }
        let acc = e.heads.compactMap { $0.accidental?.label }
        if !acc.isEmpty { s += " " + acc.joined() }
        if !e.articulations.isEmpty { s += " + " + e.articulations.map(articulationName).joined(separator: ", ") }
        if let d = e.dynamic { s += " + \(d)" }
        if e.tieToNext { s += " ligada à seguinte" }
        if e.tupletGroup != nil { s += " (tercina)" }
        parts.append(s)
    }
    for sp in r.spans {
        parts.append(sp.kind == .slur ? "ligadura de expressão" : sp.kind == .crescendo ? "crescendo" : "diminuendo")
    }
    if !r.uncertain.isEmpty { parts.append("\(r.uncertain.count) traço(s) sem certeza") }
    return parts.joined(separator: "; ")
}

private func articulationName(_ a: String) -> String {
    switch a {
    case "staccato": return "staccato"
    case "accent": return "acento"
    case "tenuto": return "tenuto"
    case "marcato": return "marcato"
    case "fermata": return "fermata"
    default: return a
    }
}

struct TrainingView: View {
    @ObservedObject var training: TrainingStore
    var fingerDraws: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var tab = 0
    @State private var symbol: SymbolClass = .sharp
    @State private var strokes: [InkStroke] = []
    @State private var prompt = TrainingPrompt.all[0]
    @State private var answer: String?
    @State private var lastCorrect: Bool?
    static let templateGroups: [RecognitionGroup] = [.accidentals, .rests, .dynamics, .articulations, .tuplets]

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                Picker("", selection: $tab) {
                    Text("Ensinar minha letra").tag(0)
                    Text("Testar o acerto").tag(1)
                    Text("Resultados").tag(2)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)

                switch tab {
                case 0: samplesTab
                case 1: testTab
                default: resultsTab
                }
            }
            .padding(.vertical)
            .navigationTitle("Treino da letra")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fechar") { dismiss() } } }
        }
    }

    private var pad: some View {
        TrainingPad(strokes: $strokes, fingerDraws: fingerDraws)
            .frame(minHeight: 260)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.secondary.opacity(0.3)))
            .padding(.horizontal)
    }

    private var samplesTab: some View {
        VStack(spacing: 12) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(SymbolClass.allCases) { c in
                        Button { symbol = c; strokes = [] } label: {
                            VStack(spacing: 2) {
                                Text(c.displayName).font(.subheadline)
                                Text("\(training.count(of: c)) exemplos").font(.caption2).foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 10)
                            .frame(minHeight: 48)
                            .background(symbol == c ? Color.accentColor.opacity(0.2) : Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal)
            }
            Text("Desenhe um \(symbol.displayName.lowercased()) do seu jeito e toque em Guardar. Uns 5 exemplos de cada já ajudam bastante.")
                .font(.callout).foregroundStyle(.secondary).padding(.horizontal)
            pad
            HStack {
                Button(role: .destructive) { training.removeLast(of: symbol) } label: { Label("Apagar o último", systemImage: "arrow.uturn.backward") }
                    .frame(minHeight: 44)
                Spacer()
                Button { strokes = [] } label: { Label("Limpar", systemImage: "trash") }.frame(minHeight: 44)
                Button {
                    training.add(symbol: symbol, strokes: strokes.map { $0.points.map(\.cg) })
                    strokes = []
                } label: { Label("Guardar exemplo", systemImage: "checkmark") }
                    .buttonStyle(.borderedProminent)
                    .disabled(strokes.isEmpty)
                    .frame(minHeight: 44)
            }
            .padding(.horizontal)
        }
    }

    private var testTab: some View {
        VStack(spacing: 12) {
            Text("Escreva: \(prompt.text)").font(.title3.weight(.semibold)).padding(.horizontal)
            pad
            if let answer {
                HStack {
                    Image(systemName: lastCorrect == true ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .foregroundStyle(lastCorrect == true ? .green : .red)
                    Text("Entendi: \(answer)").font(.callout)
                }
                .padding(.horizontal)
            }
            HStack {
                Button { strokes = [] } label: { Label("Limpar", systemImage: "trash") }.frame(minHeight: 44)
                Spacer()
                Button("Próximo pedido") { nextPrompt() }.frame(minHeight: 44)
                Button {
                    let result = NotationParser(recognizer: training.recognizer).parse(strokes: strokes, staff: StaffFrame(topLines: [4]))
                    let ok = prompt.check(result)
                    answer = describe(result)
                    lastCorrect = ok
                    training.record(TrainingStore.Trial(group: prompt.group, prompt: prompt.text, recognized: answer ?? "", correct: ok))
                } label: { Label("Verificar", systemImage: "checkmark.seal") }
                    .buttonStyle(.borderedProminent)
                    .disabled(strokes.isEmpty)
                    .frame(minHeight: 44)
            }
            .padding(.horizontal)
        }
    }

    private var resultsTab: some View {
        let tests = training.trialAccuracy()
        let loo = training.leaveOneOutAccuracy()
        return List {
            Section("Acerto nos testes (sua letra)") {
                ForEach(RecognitionGroup.allCases) { g in
                    row(g.displayName, tests[g])
                }
            }
            Section("Acerto dos exemplos guardados (cada um reconhecido pelos outros)") {
                ForEach(TrainingView.templateGroups) { g in
                    row(g.displayName, loo[g])
                }
            }
            Section {
                Button("Zerar os testes", role: .destructive) { training.clearTrials() }
            }
        }
    }

    private func row(_ title: String, _ v: (Int, Int)?) -> some View {
        HStack {
            Text(title)
            Spacer()
            if let v, v.1 > 0 {
                Text("\(Int((Double(v.0) / Double(v.1) * 100).rounded()))%  (\(v.0) de \(v.1))")
                    .monospacedDigit().foregroundStyle(.secondary)
            } else {
                Text("sem dados").foregroundStyle(.tertiary)
            }
        }
    }

    private func nextPrompt() {
        strokes = []
        answer = nil
        lastCorrect = nil
        let others = TrainingPrompt.all.filter { $0.text != prompt.text }
        prompt = others.randomElement() ?? prompt
    }
}
