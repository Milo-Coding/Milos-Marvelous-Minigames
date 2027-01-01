import SwiftUI

/// Where a game's permanent upgrades are bought, on its start screen.
struct Workshop: View {
    let shop: UpgradeShop
    let title: String
    let currency: String
    let icon: String
    let tint: Color

    var body: some View {
        let p = shop.progress
        VStack(spacing: 10) {
            HStack {
                Text(title).font(.system(.headline, design: .rounded, weight: .heavy))
                Spacer()
                Label(p.balance.formatted(), systemImage: icon)
                    .font(.system(.headline, design: .rounded, weight: .heavy).monospacedDigit())
                    .contentTransition(.numericText())
                    .padding(.horizontal, 12).padding(.vertical, 5)
                    .background(.primary.opacity(0.1), in: Capsule())
                    .accessibilityLabel("\(p.balance) \(currency)")
            }
            ForEach(shop.upgrades) { row($0, p) }
            HStack {
                Text("Every run earns \(currency), and upgrades last for good.").font(.footnote).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                if p.spent > 0 {
                    Button("Refund All") { withAnimation { shop.refundAll() }; Sound.whoosh.play() }
                        .font(.system(.footnote, design: .rounded, weight: .bold))
                        .tint(tint)
                        .accessibilityHint("Gives back \(p.spent) \(currency)")
                }
            }
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
    }

    private func row(_ u: PermanentUpgrade, _ p: UpgradeProgress) -> some View {
        let level = p.level(u.id), cost = p.nextCost(u), canBuy = p.canBuy(u)
        return HStack(spacing: 12) {
            Image(systemName: u.iconSystemName).font(.headline).foregroundStyle(.white)
                .frame(width: 38, height: 38)
                .background((level > 0 ? tint : .gray).gradient, in: RoundedRectangle(cornerRadius: 11))
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(u.title).font(.system(.subheadline, design: .rounded, weight: .bold)).lineLimit(1)
                    HStack(spacing: 3) {
                        ForEach(0..<u.maxLevel, id: \.self) { i in Capsule().fill(i < level ? AnyShapeStyle(tint) : AnyShapeStyle(.primary.opacity(0.18))).frame(width: 9, height: 6) }
                    }
                }
                Text(u.effect(max(1, level))).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
            }
            Spacer(minLength: 0)
            Button { withAnimation { shop.buy(u) }; Sound.buy.play() } label: {
                Group {
                    if let cost { Label("\(cost)", systemImage: icon).labelStyle(.titleAndIcon) } else { Text("Full") }
                }
                .font(.system(.subheadline, design: .rounded, weight: .heavy).monospacedDigit())
                .lineLimit(1).fixedSize()
                .frame(width: 76, height: 36)
            }
            .buttonStyle(KeyButtonStyle(isLit: canBuy, tint: tint))
            .disabled(!canBuy)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(u.title), level \(level) of \(u.maxLevel). \(u.effect(max(1, level)))")
        .accessibilityValue(cost.map { "Next level costs \($0) \(currency)" } ?? "Full")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { shop.buy(u) }
    }
}
