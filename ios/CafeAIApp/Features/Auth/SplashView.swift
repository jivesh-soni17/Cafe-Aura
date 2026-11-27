import SwiftUI

struct SplashView: View {
    @ObservedObject var configStore: AppConfigStore

    @State private var heroZoom: CGFloat = 1.0
    @State private var badgeScale: CGFloat = 0.65
    @State private var badgeOpacity: Double = 0
    @State private var lettersRevealed = false
    @State private var dividerWidth: CGFloat = 0
    @State private var taglineOpacity: Double = 0
    @State private var taglineOffset: CGFloat = 14
    @State private var glowPulse: CGFloat = 0.92
    @State private var shimmerOffset: CGFloat = -220
    @State private var progressWidth: CGFloat = 0.12

    private var displayTitle: String {
        let name = configStore.cafeName.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "Cafe Aura" : name
    }

    var body: some View {
        ZStack {
            Image("SplashHero")
                .resizable()
                .scaledToFill()
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                .scaleEffect(heroZoom)
                .ignoresSafeArea()

            LinearGradient(
                colors: [
                    Color.black.opacity(0.72),
                    Color.black.opacity(0.22),
                    Color(red: 0.12, green: 0.05, blue: 0.02).opacity(0.94)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 16) {
                Spacer()
                    .frame(height: 54)

                ZStack {
                    Circle()
                        .stroke(Color.orange.opacity(0.5), lineWidth: 2)
                        .frame(width: 84, height: 84)
                        .scaleEffect(glowPulse)

                    Circle()
                        .fill(.ultraThinMaterial)
                        .frame(width: 68, height: 68)
                        .overlay(
                            Circle().stroke(Color.white.opacity(0.38), lineWidth: 1.2)
                        )

                    Image(systemName: "cup.and.saucer.fill")
                        .font(.system(size: 28))
                        .foregroundStyle(.white)
                }
                .scaleEffect(badgeScale)
                .opacity(badgeOpacity)

                HStack(spacing: 1.5) {
                    ForEach(Array(displayTitle.enumerated()), id: \.offset) { index, ch in
                        Text(String(ch))
                            .font(.system(size: 40, weight: .heavy, design: .rounded))
                            .foregroundStyle(
                                LinearGradient(
                                    colors: [.white, Color(red: 1.0, green: 0.87, blue: 0.62)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .shadow(color: .black.opacity(0.45), radius: 8, y: 4)
                            .offset(y: lettersRevealed ? 0 : 22)
                            .scaleEffect(lettersRevealed ? 1.0 : 0.72)
                            .opacity(lettersRevealed ? 1.0 : 0.0)
                            .animation(
                                .spring(response: 0.5, dampingFraction: 0.7)
                                    .delay(0.15 + Double(index) * 0.055),
                                value: lettersRevealed
                            )
                    }
                }
                .overlay(
                    LinearGradient(
                        colors: [.clear, Color.white.opacity(0.75), .clear],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: 90)
                    .offset(x: shimmerOffset)
                    .mask(
                        Text(displayTitle)
                            .font(.system(size: 40, weight: .heavy, design: .rounded))
                    )
                )

                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [.clear, Color(red: 1.0, green: 0.82, blue: 0.45), .clear],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: dividerWidth, height: 3)

                Text(configStore.cafeTagline.isEmpty ? "Artisan Coffee • Voice AI • Express Delivery" : configStore.cafeTagline)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.white.opacity(0.9))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
                    .offset(y: taglineOffset)
                    .opacity(taglineOpacity)

                Spacer()

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.white.opacity(0.2))
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [Color.orange, Color(red: 1.0, green: 0.82, blue: 0.45)],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: geo.size.width * progressWidth)
                    }
                }
                .frame(width: 180, height: 5)
                .padding(.bottom, 54)
            }
        }
        .onAppear {
            withAnimation(.spring(response: 0.65, dampingFraction: 0.72)) {
                badgeScale = 1.0
                badgeOpacity = 1.0
            }
            lettersRevealed = true

            withAnimation(.easeOut(duration: 0.7).delay(0.65)) {
                dividerWidth = 110
            }
            withAnimation(.spring(response: 0.6, dampingFraction: 0.8).delay(0.75)) {
                taglineOpacity = 1.0
                taglineOffset = 0
            }
            withAnimation(.easeOut(duration: 2.5)) {
                heroZoom = 1.08
                progressWidth = 1.0
            }
            withAnimation(.easeInOut(duration: 1.3).repeatForever(autoreverses: true)) {
                glowPulse = 1.13
            }
            withAnimation(.linear(duration: 1.6).delay(0.6).repeatForever(autoreverses: false)) {
                shimmerOffset = 220
            }
        }
    }
}
