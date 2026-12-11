import SwiftUI

/// Stegene i gjennomgangen som vises første gang appen åpnes, i rekkefølge.
enum TourStep: Int, CaseIterable {
    case sidebar, toolbar, statusBar, canvas, help

    var title: String {
        switch self {
        case .sidebar: "Sidepanelet"
        case .toolbar: "Toppmenyen"
        case .statusBar: "Statuslinjen"
        case .canvas: "Tegneområdet"
        case .help: "Hjelp"
        }
    }

    var text: String {
        switch self {
        case .sidebar:
            "Her ligger alt om mønsteret: Dokument med navn og størrelse, Verktøy som Tegn, Fyll inn, Visk og Marker, Palett og Teknikk, og Utskrift. Knappen øverst til venstre viser eller skjuler panelet. På iPhone tar pilen øverst til venstre deg hit."
        case .toolbar:
            "Til venstre zoomer du inn og ut. Til høyre ligger Angre, Gjør om, Ny, Lagre og Åpne. Under Åpne finner du også ferdige eksempelmønstre å begynne med."
        case .statusBar:
            "Nederst ser du hva appen nettopp gjorde, hvor mange ruter som er markert, og koordinatene til ruten du sist rørte."
        case .canvas:
            "Her tegner du mønsteret. Velg et verktøy og en farge i sidepanelet, og trykk eller dra over rutene. Klyp for å zoome."
        case .help:
            "Lurer du på noe, trykker du ? øverst til høyre (på iPhone under •••). Der finner du Kom i gang og en forklaring av alle knappene, og du kan starte denne gjennomgangen på nytt."
        }
    }
}

extension View {
    /// Rapporterer visningens plassering på skjermen, så gjennomgangen kan utheve den.
    func tourFrame(_ step: TourStep, in frames: Binding<[TourStep: CGRect]>) -> some View {
        onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frames.wrappedValue[step] = $0 }
    }
}

/// Mørklegger skjermen og sparer ut feltet rundt gjeldende steg, med en kort forklaring og Neste/Hopp over.
struct TourOverlay: View {
    @Binding var step: TourStep?
    var frames: [TourStep: CGRect]

    private let cardWidth: CGFloat = 340

    var body: some View {
        if let step {
            GeometryReader { proxy in
                let origin = proxy.frame(in: .global).origin
                // Uten kjent plassering (f.eks. sidepanelet på iPhone) vises kortet midt på uten utsparing.
                let hole = frames[step]
                    .map { $0.offsetBy(dx: -origin.x, dy: -origin.y) }
                    .flatMap { CGRect(origin: .zero, size: proxy.size).intersects($0) && $0.width > 1 ? $0.insetBy(dx: -6, dy: -6) : nil }
                ZStack {
                    Path { path in
                        path.addRect(CGRect(origin: .zero, size: proxy.size))
                        if let hole {
                            path.addRoundedRect(in: hole, cornerSize: CGSize(width: 12, height: 12))
                        }
                    }
                    .fill(Color.black.opacity(0.6), style: FillStyle(eoFill: true))
                    // Fanger trykk også i utsparingen, så appen ikke brukes mens gjennomgangen vises.
                    .contentShape(Rectangle())

                    if let hole {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(Color.white, lineWidth: 2)
                            .frame(width: hole.width, height: hole.height)
                            .position(x: hole.midX, y: hole.midY)
                    }

                    card(for: step)
                        .frame(width: min(cardWidth, proxy.size.width - 32))
                        .modifier(CardPlacement(hole: hole, size: proxy.size, cardWidth: min(cardWidth, proxy.size.width - 32)))
                }
            }
            .ignoresSafeArea()
            .animation(.easeInOut(duration: 0.25), value: step)
            .transition(.opacity)
        }
    }

    private func card(for step: TourStep) -> some View {
        let isLast = step == TourStep.allCases.last
        return VStack(alignment: .leading, spacing: 10) {
            Text("\(step.rawValue + 1) av \(TourStep.allCases.count)")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(step.title)
                .font(.headline)
            Text(step.text)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                if !isLast {
                    Button("Hopp over") { self.step = nil }
                }
                Spacer()
                Button(isLast ? "Ferdig" : "Neste") {
                    self.step = TourStep(rawValue: step.rawValue + 1)
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(.top, 4)
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// Plasserer kortet ved siden av, under eller over utsparingen, avhengig av hvor det er plass.
private struct CardPlacement: ViewModifier {
    var hole: CGRect?
    var size: CGSize
    var cardWidth: CGFloat

    func body(content: Content) -> some View {
        guard let hole else {
            return AnyView(content.frame(maxWidth: .infinity, maxHeight: .infinity))
        }
        let leading = min(max(16, hole.midX - cardWidth / 2), size.width - cardWidth - 16)
        if hole.height > size.height * 0.6 {
            if size.width - hole.maxX >= cardWidth + 48 {
                return AnyView(content
                    .padding(.leading, hole.maxX + 24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading))
            }
            return AnyView(content.position(x: hole.midX, y: hole.midY))
        }
        if hole.midY < size.height / 2 {
            return AnyView(content
                .padding(.leading, leading)
                .padding(.top, hole.maxY + 16)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading))
        }
        return AnyView(content
            .padding(.leading, leading)
            .padding(.bottom, size.height - hole.minY + 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading))
    }
}
