import AppKit
import SwiftUI

// MARK: - Görünüm modu

enum AppearanceMode: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return "Sistem"
        case .light: return "Açık"
        case .dark: return "Koyu"
        }
    }

    var icon: String {
        switch self {
        case .system: return "circle.lefthalf.filled"
        case .light: return "sun.max.fill"
        case .dark: return "moon.stars.fill"
        }
    }

    /// NSApp.appearance hem SwiftUI pencerelerini hem de NSAlert / menüleri birlikte değiştirir.
    @MainActor func apply() {
        switch self {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }
}

// MARK: - Hareketli arka plan

/// Camın altında yavaşça akan renkli ağ degrade. Pencere arka plandayken ya da
/// "Hareketi azalt" açıkken durur, böylece boşuna CPU/GPU harcamaz.
struct AnimatedBackground: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.controlActiveState) private var activeState
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        let animate = settings.animatedBackground && !reduceMotion && activeState == .key
        TimelineView(.animation(minimumInterval: 1.0 / 10, paused: !animate)) { ctx in
            MeshGradient(width: 3, height: 3,
                         points: points(ctx.date.timeIntervalSinceReferenceDate),
                         colors: scheme == .dark ? Self.dark : Self.light)
        }
        .ignoresSafeArea()
    }

    private func points(_ t: Double) -> [SIMD2<Float>] {
        func w(_ speed: Double, _ phase: Double, _ amp: Double) -> Float { Float(sin(t * speed + phase) * amp) }
        return [
            [0, 0], [0.5 + w(0.13, 0, 0.18), 0], [1, 0],
            [0, 0.5 + w(0.11, 1, 0.16)], [0.5 + w(0.17, 2, 0.2), 0.5 + w(0.15, 3, 0.2)], [1, 0.5 + w(0.12, 4, 0.16)],
            [0, 1], [0.5 + w(0.14, 5, 0.18), 1], [1, 1],
        ]
    }

    private static let dark: [Color] = [
        .init(red: 0.04, green: 0.07, blue: 0.17), .init(red: 0.04, green: 0.17, blue: 0.24), .init(red: 0.12, green: 0.06, blue: 0.25),
        .init(red: 0.02, green: 0.19, blue: 0.16), .init(red: 0.08, green: 0.10, blue: 0.28), .init(red: 0.18, green: 0.06, blue: 0.22),
        .init(red: 0.03, green: 0.10, blue: 0.15), .init(red: 0.03, green: 0.21, blue: 0.15), .init(red: 0.06, green: 0.08, blue: 0.21),
    ]

    private static let light: [Color] = [
        .init(red: 0.84, green: 0.93, blue: 1.00), .init(red: 0.86, green: 0.97, blue: 0.92), .init(red: 0.93, green: 0.89, blue: 1.00),
        .init(red: 0.80, green: 0.96, blue: 0.91), .init(red: 0.96, green: 0.97, blue: 1.00), .init(red: 0.89, green: 0.91, blue: 1.00),
        .init(red: 0.94, green: 0.88, blue: 0.99), .init(red: 0.82, green: 0.92, blue: 1.00), .init(red: 0.85, green: 0.97, blue: 0.89),
    ]
}

// MARK: - Cam yardımcıları

extension View {
    /// Liquid Glass kart.
    func glassCard(_ radius: CGFloat = 18, tint: Color? = nil, interactive: Bool = false) -> some View {
        glassEffect(.regular.tint(tint).interactive(interactive), in: .rect(cornerRadius: radius))
    }

    /// Listeyi/tabloyu yüzen bir cam panele koyar.
    func glassPanel(_ radius: CGFloat = 22) -> some View {
        self.scrollContentBackground(.hidden)
            .clipShape(.rect(cornerRadius: radius))
            .glassEffect(.regular, in: .rect(cornerRadius: radius))
            .padding(.horizontal, 16)
            .padding(.bottom, 10)
    }

    /// Ekrana gelirken aşağıdan süzülerek belirir. `delay` ile sıralı (kademeli) giriş yapılır.
    func appear(delay: Double = 0) -> some View { modifier(AppearModifier(delay: delay)) }

    /// Fareyle üzerine gelince hafifçe büyür.
    func hoverLift(_ scale: CGFloat = 1.02) -> some View { modifier(HoverLift(scale: scale)) }
}

struct AppearModifier: ViewModifier {
    let delay: Double
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 16)
            .scaleEffect(shown || reduceMotion ? 1 : 0.97)
            .onAppear {
                withAnimation(.spring(response: 0.55, dampingFraction: 0.82).delay(reduceMotion ? 0 : delay)) { shown = true }
            }
    }
}

struct HoverLift: ViewModifier {
    let scale: CGFloat
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .scaleEffect(hovering ? scale : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: hovering)
            .onHover { hovering = $0 }
    }
}

/// Sayıların değişirken kayarak güncellendiği metin.
struct AnimatedBytes: View {
    let value: Int64
    var font: Font = .body

    var body: some View {
        Text(Fmt.bytes(value))
            .font(font.monospacedDigit())
            .contentTransition(.numericText(value: Double(value)))
            .animation(.snappy, value: value)
    }
}
